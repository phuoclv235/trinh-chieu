import CoreModel
import Foundation

extension LibraryStore {
    /// Nhập một tệp media: băm SHA-256 theo luồng trong lúc chép vào `media/<12 ký tự hex đầu>.<đuôi viết thường>`,
    /// ghi `media/<mã>.json`. Nội dung đã có trong thư viện thì trả bản có sẵn, không chép lần hai.
    ///
    /// Kích thước điểm ảnh, thời lượng, ảnh thu nhỏ do `MediaImport` (phía Mac) điền sau.
    public func importMedia(from url: URL) async throws -> MediaAssetInfo {
        let fileExtension = url.pathExtension.lowercased()
        guard LibraryLayout.isValidFileExtension(fileExtension), let kind = MediaKind(fileExtension: fileExtension)
        else {
            throw LibraryStoreError.unsupportedMediaType(fileExtension)
        }
        let mediaDirectory = layout.url(LibraryLayout.mediaDirectory)
        let temporary = mediaDirectory.appendingPathComponent(".import-\(UUID().uuidString).tmp")
        let digest = try await Task.detached { () throws -> (hex: String, byteCount: Int) in
            do {
                return try MediaHasher.sha256(of: url, copyingTo: temporary)
            } catch {
                try? FileManager.default.removeItem(at: temporary)
                throw error
            }
        }
        .value
        let id = MediaID(String(digest.hex.prefix(12)))
        if let existing = media[id], existing.origin.kind == .linked || mediaFileExists(existing) {
            try? FileManager.default.removeItem(at: temporary)
            return existing
        }
        let destination = layout.url(LibraryLayout.mediaFilePath(id, fileExtension: fileExtension))
        do {
            try AtomicFile.rename(temporary, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        var info = MediaAssetInfo(
            id: id, kind: kind, originalName: url.lastPathComponent, fileExtension: fileExtension,
            byteCount: digest.byteCount, importedAt: configuration.now().wholeSeconds, origin: .copied)
        if var kept = media[id] {
            // Đã có mã nhưng mất tệp nội dung: giữ thẻ, ngăn, mốc, Khi phát hết của bạn, chỉ đổi phần tệp (dò lỗi
            // 25/12, T35).
            kept.fileExtension = fileExtension
            kept.byteCount = digest.byteCount
            kept.origin = .copied
            info = kept
        }
        if info.isGeneratedBackground {
            // Nền chuyển động chép từ thư viện khác (N7): nạp thông số ngay; tệp hỏng thì lớp trống khi chiếu.
            let url = destination
            generatedBackgrounds[id] = await Task.detached { Self.readGeneratedBackground(at: url) }.value
        }
        try await addMediaInfo(info)
        return info
    }

    /// Cập nhật thông tin một media đã có (kích thước điểm ảnh, thời lượng do `MediaProbe` đọc được, thẻ). Không đổi
    /// được mã, loại, đuôi tệp hay nguồn: các trường đó giữ như bản trong thư viện.
    public func updateMediaInfo(_ info: MediaAssetInfo) async throws {
        guard let existing = media[info.id] else { throw LibraryStoreError.mediaNotFound(info.id) }
        var updated = info
        updated.kind = existing.kind
        updated.fileExtension = existing.fileExtension
        updated.origin = existing.origin
        updated.importedAt = existing.importedAt
        guard updated != existing else { return }
        try await addMediaInfo(updated)
    }

    /// Xếp media vào ngăn (T1.23): mỗi mục là mã media và ngăn mới (`nil` là trả về ngăn gợi ý). Âm thanh, mã không có
    /// trong thư viện và mục không đổi được bỏ qua. Trả ngăn cũ của các media đã đổi, để Hoàn tác gọi lại hàm này.
    ///
    /// Ghi từng tệp: một tệp ghi hỏng thì dừng và ném lỗi, các tệp đã ghi trước đó giữ ngăn mới.
    @discardableResult
    public func setMediaRoles(_ roles: [MediaID: MediaRole?]) async throws -> [MediaID: MediaRole?] {
        var previous: [MediaID: MediaRole?] = [:]
        for id in roles.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let existing = media[id], existing.kind != .audio, let role = roles[id] else { continue }
            guard existing.role != role else { continue }
            var updated = existing
            updated.role = role
            try await addMediaInfo(updated)
            previous[id] = existing.role
        }
        return previous
    }

    /// Ghi `media/<mã>.json`, cập nhật bộ nhớ, chỉ mục và phát thay đổi.
    ///
    /// Bộ nhớ đổi trước khi chờ ghi: lần sửa kế tiếp (đọc `media` trong lúc lần này còn ghi) dựa trên bản mới, không
    /// đè mất trường vừa đổi (dò lỗi 25/12, T34). Ghi hỏng thì trả bản cũ.
    func addMediaInfo(_ info: MediaAssetInfo) async throws {
        let data = try DocumentCoding.encode(info)
        let previous = media[info.id]
        media[info.id] = info
        do {
            try await writeDataNow(data, to: LibraryLayout.mediaInfoPath(info.id))
        } catch {
            if media[info.id] == info { media[info.id] = previous }
            throw error
        }
        mediaPresence[info.id] = nil
        indexUpsert([IndexEntries.entry(for: info)])
        emit(LibraryChange(reason: .mediaAdded, mediaIDs: [info.id]))
    }

    /// Đường dẫn tệp để phát media. Media chép: `media/<mã>.<đuôi>`; media liên kết: bản tải về trong
    /// `.cache/media/`. `nil` là media không có trong thư viện hoặc tệp không còn trên đĩa.
    ///
    /// Lần kiểm tệp có thật được nhớ (``mediaPresence``): màn điều khiển, bộ dựng cảnh và bảng định vị media gọi hàm
    /// này hàng chục lần mỗi lần nội dung đổi, trên luồng chính; mỗi lần `fileExists` trên ổ ngoài hay NAS chậm làm
    /// đứng màn điều khiển (dò lỗi 25/12, T11, G18). Chỉ nhớ khi tệp có: tệp thiếu thì lần sau kiểm lại (tệp tải về
    /// hay chép lại xong là dùng được ngay). Theo dõi thư mục thấy tệp media đổi, hay ổ tháo, gắn lại thì quên hết.
    public func mediaURL(_ id: MediaID) -> URL? {
        guard let info = media[id] else { return nil }
        let url = layout.url(Self.storedPath(of: info))
        if mediaPresence[id] == true {
            return url
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        mediaPresence[id] = true
        return url
    }

    /// Kiểm ngoài luồng chính tệp nào trong `media` có trên đĩa, để lần mở thư viện trên ổ chậm không kiểm từng tệp trên
    /// luồng chính (dò lỗi 25/12, G18).
    nonisolated static func presentMedia(_ media: [MediaID: MediaAssetInfo], layout: LibraryLayout) -> [MediaID: Bool] {
        var present: [MediaID: Bool] = [:]
        let manager = FileManager.default
        for (id, info) in media where manager.fileExists(atPath: layout.url(storedPath(of: info)).path) {
            present[id] = true
        }
        return present
    }

    /// Quên các lần kiểm tệp media đã nhớ (``mediaURL(_:)``). `id` là `nil` thì quên hết. Trả `true` khi có mục
    /// đã nhớ là tệp có.
    @discardableResult
    func forgetMediaPresence(_ id: MediaID? = nil) -> Bool {
        guard let id else {
            let had = mediaPresence.values.contains(true)
            mediaPresence.removeAll()
            return had
        }
        return mediaPresence.removeValue(forKey: id) == true
    }

    /// Đường dẫn tương đối của tệp nội dung media.
    nonisolated static func storedPath(of info: MediaAssetInfo) -> String {
        switch info.origin.kind {
        case .copied:
            return LibraryLayout.mediaFilePath(info.id, fileExtension: info.fileExtension)
        case .linked:
            return LibraryLayout.cachedMediaPath(info.id, fileExtension: info.fileExtension)
        }
    }

    func mediaFileExists(_ info: MediaAssetInfo) -> Bool {
        FileManager.default.fileExists(atPath: layout.url(Self.storedPath(of: info)).path)
    }
}
