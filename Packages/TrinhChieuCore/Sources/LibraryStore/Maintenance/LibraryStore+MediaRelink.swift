import CoreModel
import Foundation

/// Kết quả một lần tìm lại tệp media thiếu trong một thư mục.
public struct MediaRelinkReport: Sendable, Equatable {
    /// Media đã gắn lại, kèm tệp tìm thấy.
    public var relinked: [MediaID: URL]
    /// Media còn thiếu sau lần tìm (theo thứ tự đã hỏi).
    public var notFound: [MediaID]
    /// Số tệp đã xem trong thư mục.
    public var scannedFiles: Int
    /// Dừng trước khi xem hết thư mục (bị huỷ hay chạm giới hạn số tệp).
    public var stopped: Bool

    public init(relinked: [MediaID: URL] = [:], notFound: [MediaID] = [], scannedFiles: Int = 0, stopped: Bool = false)
    {
        self.relinked = relinked
        self.notFound = notFound
        self.scannedFiles = scannedFiles
        self.stopped = stopped
    }
}

/// Lỗi khi gắn lại một tệp media.
public enum MediaRelinkError: Error, Sendable, Equatable, CustomStringConvertible {
    /// Tệp chọn có nội dung khác tệp cũ (đã sửa, xuất lại): không gắn được theo nội dung.
    case contentMismatch(MediaID)
    /// Đuôi tệp không phải loại media thư viện nhận.
    case unsupportedType(String)

    public var message: String {
        switch self {
        case .contentMismatch:
            return UIText.t("Tệp này khác nội dung tệp cũ (đã sửa hay xuất lại), nên chưa gắn lại được.")
        case .unsupportedType(let ext):
            return UIText.s("Hệ thống chưa nhận loại tệp .%@.", "\(ext)")
        }
    }

    public var description: String { message }
}

/// Tìm lại tệp media bị thiếu (Phuoc 2026-12-30: "cho phép link lại tệp bị thiếu").
///
/// Mã media là 12 ký tự hex đầu của SHA-256 nội dung tệp, nên một tệp có cùng nội dung là đúng tệp cũ dù đã đổi tên hay
/// dời chỗ: gắn lại chỉ cần chép tệp về `media/<mã>.<đuôi>`, mọi trang, danh sách phát, Bảng bấm nhanh dùng lại ngay,
/// không sửa tài liệu nào. Tệp được chép vào thư viện (kể cả media vốn liên kết NAS) để tháo ổ vẫn chiếu được.
extension LibraryStore {
    /// Các mã trong `ids` đang có trong thư viện mà tệp không còn trên đĩa.
    public func missingMedia(_ ids: [MediaID]) -> [MediaID] {
        ids.filter { media[$0] != nil && mediaURL($0) == nil }
    }

    /// Gắn lại một media thiếu bằng tệp `url` cùng nội dung: băm theo luồng trong lúc chép (ở nền), mã khớp thì đặt
    /// tệp vào thư viện và giữ nguyên thẻ (ngăn, mốc, Khi phát hết, lệch tiếng). Khác nội dung thì ném
    /// ``MediaRelinkError/contentMismatch(_:)``, không đổi gì. Tệp đã có lại thì không làm gì.
    public func relinkMedia(_ id: MediaID, from url: URL) async throws {
        guard var info = media[id] else { throw LibraryStoreError.mediaNotFound(id) }
        guard mediaURL(id) == nil else { return }
        let fileExtension = url.pathExtension.lowercased()
        guard LibraryLayout.isValidFileExtension(fileExtension), MediaKind(fileExtension: fileExtension) == info.kind
        else {
            throw MediaRelinkError.unsupportedType(fileExtension)
        }
        let mediaDirectory = layout.url(LibraryLayout.mediaDirectory)
        try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        let temporary = mediaDirectory.appendingPathComponent(".relink-\(UUID().uuidString).tmp")
        let digest = try await Task.detached { () throws -> (hex: String, byteCount: Int) in
            do {
                return try MediaHasher.sha256(of: url, copyingTo: temporary)
            } catch {
                try? FileManager.default.removeItem(at: temporary)  // im-lang: dọn tệp tạm, lỗi gốc ném tiếp
                throw error
            }
        }
        .value
        guard MediaID(String(digest.hex.prefix(12))) == id else {
            try? FileManager.default.removeItem(at: temporary)  // im-lang: dọn tệp tạm, lỗi gốc ném tiếp
            throw MediaRelinkError.contentMismatch(id)
        }
        let destination = layout.url(LibraryLayout.mediaFilePath(id, fileExtension: fileExtension))
        do {
            try AtomicFile.rename(temporary, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: temporary)  // im-lang: dọn tệp tạm, lỗi gốc ném tiếp
            throw error
        }
        info.fileExtension = fileExtension
        info.byteCount = digest.byteCount
        info.origin = .copied
        if info.isGeneratedBackground {
            let file = destination
            generatedBackgrounds[id] = await Task.detached { Self.readGeneratedBackground(at: file) }.value
        }
        forgetMediaPresence(id)
        try await addMediaInfo(info)
    }

    /// Tìm trong `folder` (cả thư mục con, bỏ tệp ẩn) các tệp cùng nội dung với media thiếu `ids` rồi gắn lại. Chỉ băm
    /// tệp có dung lượng trùng một media cần tìm, nên thư mục lớn vẫn nhanh. Chạy ở nền, huỷ được (huỷ Task gọi hàm);
    /// dừng khi đã thấy đủ hay xem quá `fileLimit` tệp. `progress` báo số tệp đã xem (gọi từ luồng nền).
    public func findMissingMedia(
        _ ids: [MediaID], in folder: URL, fileLimit: Int = 100_000,
        progress: (@Sendable (Int) -> Void)? = nil
    ) async -> MediaRelinkReport {
        let wanted = missingMedia(ids)
        guard !wanted.isEmpty else { return MediaRelinkReport(notFound: []) }
        var bySize: [Int: Set<MediaID>] = [:]
        var anySize: Set<MediaID> = []
        for id in wanted {
            if let size = media[id]?.byteCount {
                bySize[size, default: []].insert(id)
            } else {
                anySize.insert(id)
            }
        }
        let search = Task.detached { () -> (found: [MediaID: URL], scanned: Int, stopped: Bool) in
            Self.scanFolder(
                folder, bySize: bySize, anySize: anySize, fileLimit: fileLimit, progress: progress)
        }
        let scan = await withTaskCancellationHandler {
            await search.value
        } onCancel: {
            search.cancel()
        }
        var report = MediaRelinkReport(scannedFiles: scan.scanned, stopped: scan.stopped)
        for id in wanted {
            guard let url = scan.found[id] else {
                report.notFound.append(id)
                continue
            }
            do {
                try await relinkMedia(id, from: url)
                report.relinked[id] = url
            } catch {
                report.notFound.append(id)
            }
        }
        return report
    }

    /// Duyệt thư mục ở nền, băm tệp có dung lượng trùng. Media chưa biết dung lượng thì băm mọi tệp cùng loại đuôi.
    nonisolated static func scanFolder(
        _ folder: URL, bySize: [Int: Set<MediaID>], anySize: Set<MediaID>, fileLimit: Int,
        progress: (@Sendable (Int) -> Void)?
    ) -> (found: [MediaID: URL], scanned: Int, stopped: Bool) {
        var remaining = Set(bySize.values.flatMap { $0 }).union(anySize)
        var found: [MediaID: URL] = [:]
        var scanned = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard
            let walker = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return ([:], 0, false) }
        while let item = walker.nextObject() as? URL {
            if Task.isCancelled || scanned >= fileLimit { return (found, scanned, true) }
            guard let values = try? item.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else {
                continue
            }
            scanned += 1
            if scanned % 200 == 0 { progress?(scanned) }
            let ext = item.pathExtension.lowercased()
            guard LibraryLayout.isValidFileExtension(ext), MediaKind(fileExtension: ext) != nil else { continue }
            let size = values.fileSize ?? -1
            let candidates = (bySize[size] ?? []).union(anySize).intersection(remaining)
            guard !candidates.isEmpty else { continue }
            guard let digest = try? MediaHasher.sha256(of: item) else { continue }
            let id = MediaID(String(digest.hex.prefix(12)))
            guard candidates.contains(id) else { continue }
            found[id] = item
            remaining.remove(id)
            if remaining.isEmpty { break }
        }
        progress?(scanned)
        return (found, scanned, false)
    }
}
