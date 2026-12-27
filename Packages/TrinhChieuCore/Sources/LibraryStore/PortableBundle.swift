import CoreModel
import Foundation
import ZIPFoundation

/// Đọc ghi tệp ZIP của gói mang đi (`.tcbundle`, `docs/dinh-dang-tep.md` mục 7). Chạy ngoài luồng chính.
enum PortableBundleArchive {
    static let manifestPath = "manifest.json"
    /// Giới hạn kích thước một tệp JSON trong gói, chặn gói hỏng hoặc gói độc giải nén ra quá lớn. Bộ trình chiếu
    /// thật dưới 1 MB; giải nén và đọc 64 MB mất hàng chục giây dưới Thread Sanitizer (TR.6).
    static let maxDocumentSize: UInt64 = 16 << 20
    /// Giới hạn riêng cho `manifest.json` (chỉ là danh sách tệp).
    static let maxManifestSize: UInt64 = 4 << 20

    /// Tệp media đưa vào gói.
    struct MediaFile: Sendable {
        var path: String
        var source: URL
    }

    /// Ghi gói vào `destination` (qua tệp tạm rồi đổi tên, đè tệp cũ nếu có).
    static func write(
        manifest: PortableBundleManifest, documents: [String: Data], mediaFiles: [MediaFile], to destination: URL
    ) throws {
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try writeArchive(manifest: manifest, documents: documents, mediaFiles: mediaFiles, to: temporary)
            try AtomicFile.rename(temporary, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    /// Ghi tệp ZIP; `Archive` được giải phóng (đóng tệp, đẩy hết dữ liệu xuống đĩa) khi hàm trả về.
    private static func writeArchive(
        manifest: PortableBundleManifest, documents: [String: Data], mediaFiles: [MediaFile], to url: URL
    ) throws {
        let archive = try Archive(url: url, accessMode: .create)
        try addData(DocumentCoding.encode(manifest), path: manifestPath, to: archive)
        for path in documents.keys.sorted() {
            if let data = documents[path] {
                try addData(data, path: path, to: archive)
            }
        }
        for file in mediaFiles.sorted(by: { $0.path < $1.path }) {
            // Media đã nén sẵn (JPEG, H.264): lưu nguyên, không nén lại.
            try archive.addEntry(with: file.path, fileURL: file.source, compressionMethod: .none)
        }
    }

    private static func addData(_ data: Data, path: String, to archive: Archive) throws {
        try archive.addEntry(
            with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate
        ) { position, size in
            let start = Int(position)
            return data.subdata(in: start..<min(start + size, data.count))
        }
    }

    /// Nội dung đọc từ gói, chưa đối chiếu với thư viện.
    struct Contents: Sendable {
        var manifest: PortableBundleManifest
        var plans: [ServicePlan] = []
        var presentations: [Presentation] = []
        var themes: [Theme] = []
        /// Cảnh đầu ra, đã sửa cho đúng ràng buộc.
        var looks: [OutputLook] = []
        /// Nhịp trang của các bộ trình chiếu trong gói (TA.6).
        var pageTimings: [PageTimingTrack] = []
        var media: [MediaAssetInfo] = []
        /// Đường dẫn tệp nội dung media trong gói, theo mã.
        var mediaEntries: [MediaID: String] = [:]
    }

    /// Đọc `manifest.json` và mọi tài liệu gói liệt kê. Chỉ đọc đường dẫn đúng cấu trúc thư viện; tệp ngoài cấu
    /// trúc bị bỏ qua, nên gói không thể ghi ra ngoài thư viện.
    static func read(
        from url: URL, migrate: @Sendable (Data, DocumentKind) throws -> (Data, migratedFrom: Int?)
    ) throws -> Contents {
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw LibraryStoreError.invalidBundle(UIText.t("không mở được tệp ZIP."))
        }
        guard let manifestEntry = archive[manifestPath] else {
            throw LibraryStoreError.invalidBundle(UIText.t("thiếu manifest.json."))
        }
        let manifestData = try readEntry(manifestEntry, in: archive, limit: maxManifestSize)
        let manifest: PortableBundleManifest
        do {
            manifest = try DocumentDecoding.decode(
                PortableBundleManifest.self, from: manifestData, kind: .library, migrate: migrate
            )
            .value
        } catch DocumentError.newerSchema(let found, let supported) {
            throw LibraryStoreError.newerBundle(found: found, supported: supported)
        } catch {
            throw LibraryStoreError.invalidBundle(UIText.t("manifest.json không đọc được."))
        }
        var contents = Contents(manifest: manifest)
        // Hai tệp cùng mã (vd. tên UUID chữ hoa và chữ thường) chỉ lấy tệp đầu: mã trùng làm văng hộp Mở gói và ghi
        // hai bản vào thư viện (dò lỗi 25/12, T15).
        var seenDocuments: Set<String> = []
        var seenMedia: Set<MediaID> = []
        for path in Set(manifest.files).sorted() {
            let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2 else { continue }
            let (directory, name) = (parts[0], parts[1])
            if let kind = LibraryDocumentKind.allCases.first(where: { $0.directoryName == directory }) {
                guard let id = LibraryLayout.documentID(fileName: name),
                    seenDocuments.insert("\(directory)/\(id.uuidString)").inserted
                else { continue }
                let data = try readListedEntry(path, in: archive)
                do {
                    switch kind {
                    case .presentation:
                        let value = try decode(Presentation.self, data, kind, migrate)
                        guard value.id == id else {
                            throw LibraryStoreError.invalidBundle(UIText.s("%@ sai mã.", "\(path)"))
                        }
                        contents.presentations.append(value)
                    case .theme:
                        let value = try decode(Theme.self, data, kind, migrate)
                        guard value.id == id else {
                            throw LibraryStoreError.invalidBundle(UIText.s("%@ sai mã.", "\(path)"))
                        }
                        contents.themes.append(value)
                    case .plan:
                        let value = try decode(ServicePlan.self, data, kind, migrate)
                        guard value.id == id else {
                            throw LibraryStoreError.invalidBundle(UIText.s("%@ sai mã.", "\(path)"))
                        }
                        contents.plans.append(value)
                    case .look:
                        let value = try decode(OutputLook.self, data, kind, migrate)
                        guard value.id == id else {
                            throw LibraryStoreError.invalidBundle(UIText.s("%@ sai mã.", "\(path)"))
                        }
                        guard OutputLook.BuiltIn.allCases.allSatisfy({ $0.id != id }) else { continue }
                        contents.looks.append(LibraryStore.libraryLook(value).look)
                    case .pageTiming:
                        let value = try decode(PageTimingTrack.self, data, kind, migrate)
                        guard value.id == id else {
                            throw LibraryStoreError.invalidBundle(UIText.s("%@ sai mã.", "\(path)"))
                        }
                        contents.pageTimings.append(value)
                    case .planTemplate, .macro, .mediaPlaylist:
                        // Mẫu, Thao tác nhanh và danh sách phát là của thư viện, không đi theo gói; gói lạ có thì bỏ qua.
                        continue
                    }
                } catch let error as LibraryStoreError {
                    throw error
                } catch {
                    throw LibraryStoreError.invalidBundle("\(path): \(error)")
                }
            } else if directory == LibraryLayout.mediaDirectory {
                if let id = LibraryLayout.mediaID(infoFileName: name) {
                    guard seenMedia.insert(id).inserted else { continue }
                    let data = try readListedEntry(path, in: archive)
                    let info: MediaAssetInfo
                    do {
                        info = try DocumentDecoding.decode(
                            MediaAssetInfo.self, from: data, kind: .media, migrate: migrate
                        )
                        .value
                    } catch {
                        throw LibraryStoreError.invalidBundle("\(path): \(error)")
                    }
                    guard info.id == id, LibraryLayout.isValidFileExtension(info.fileExtension) else {
                        throw LibraryStoreError.invalidBundle(UIText.s("%@ sai mã hoặc phần mở rộng.", "\(path)"))
                    }
                    contents.media.append(info)
                } else {
                    let pieces = name.split(separator: ".").map(String.init)
                    if pieces.count == 2, LibraryLayout.isValidMediaID(pieces[0]) {
                        contents.mediaEntries[MediaID(pieces[0])] = path
                    }
                }
            }
        }
        for info in contents.media where info.origin.kind == .copied {
            let expected = LibraryLayout.mediaFilePath(info.id, fileExtension: info.fileExtension)
            guard contents.mediaEntries[info.id] == expected, archive[expected] != nil else {
                throw LibraryStoreError.invalidBundle(UIText.s("thiếu tệp media %@.", "\(expected)"))
            }
        }
        contents.plans.sort { $0.id.uuidString < $1.id.uuidString }
        contents.presentations.sort { $0.id.uuidString < $1.id.uuidString }
        contents.themes.sort { $0.id.uuidString < $1.id.uuidString }
        contents.looks.sort { $0.id.uuidString < $1.id.uuidString }
        contents.media.sort { $0.id < $1.id }
        return contents
    }

    private static func decode<Value: VersionedDocument>(
        _ type: Value.Type, _ data: Data, _ kind: LibraryDocumentKind,
        _ migrate: @Sendable (Data, DocumentKind) throws -> (Data, migratedFrom: Int?)
    ) throws -> Value {
        try DocumentDecoding.decode(type, from: data, kind: kind.documentKind, migrate: migrate).value
    }

    private static func readListedEntry(_ path: String, in archive: Archive) throws -> Data {
        guard let entry = archive[path] else {
            throw LibraryStoreError.invalidBundle(UIText.s("thiếu tệp %@.", "\(path)"))
        }
        return try readEntry(entry, in: archive)
    }

    private static func readEntry(_ entry: Entry, in archive: Archive, limit: UInt64 = maxDocumentSize) throws -> Data {
        guard entry.type == .file, entry.uncompressedSize <= limit else {
            throw LibraryStoreError.invalidBundle(UIText.s("tệp %@ quá lớn hoặc không phải tệp.", "\(entry.path)"))
        }
        var data = Data()
        do {
            _ = try archive.extract(entry) { chunk in
                data.append(chunk)
                if UInt64(data.count) > limit {
                    throw LibraryStoreError.invalidBundle(UIText.s("tệp %@ quá lớn.", "\(entry.path)"))
                }
            }
        } catch let error as LibraryStoreError {
            throw error
        } catch {
            throw LibraryStoreError.invalidBundle(UIText.s("tệp %@ bị hỏng.", "\(entry.path)"))
        }
        return data
    }

    /// Trần một tệp media trong gói (64 GB): video dài nhất thực tế còn xa mới tới.
    static let maxMediaSize: UInt64 = 64 * 1_024 * 1_024 * 1_024

    /// Giải nén `entry` ra `destination`, ném ``LibraryStoreError/invalidBundle(_:)`` khi số byte thật vượt `limit`.
    private static func extract(_ entry: Entry, in archive: Archive, to destination: URL, limit: UInt64) throws {
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw LibraryStoreError.invalidBundle(UIText.s("không ghi được tệp %@.", "\(entry.path)"))
        }
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }
        var written: UInt64 = 0
        _ = try archive.extract(entry) { chunk in
            written += UInt64(chunk.count)
            if written > limit {
                throw LibraryStoreError.invalidBundle(UIText.s("tệp %@ lớn hơn cỡ đã khai.", "\(entry.path)"))
            }
            try handle.write(contentsOf: chunk)
        }
    }

    /// Kiểm media của gói vừa ghi (Bản sao lưu, TS.4) theo đúng cách nhập lại sẽ kiểm: mỗi media chép phải có tệp,
    /// Nền chuyển động phải đọc được. Không đọc lại cả video (đắt, mã băm đã tính khi nhập vào thư viện). Dò lỗi
    /// 25/12, T1: bản sao lưu báo tốt vì chỉ liệt kê tệp.
    static func verifyMedia(_ contents: Contents, in url: URL) throws {
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw LibraryStoreError.invalidBundle(UIText.t("không mở được tệp ZIP."))
        }
        for info in contents.media where info.origin.kind == .copied {
            let path = LibraryLayout.mediaFilePath(info.id, fileExtension: info.fileExtension)
            guard let entry = archive[path], entry.type == .file else {
                throw LibraryStoreError.invalidBundle(UIText.s("thiếu tệp media %@.", "\(path)"))
            }
            if info.isGeneratedBackground {
                let data = try readEntry(entry, in: archive, limit: UInt64(LibraryStore.generatedBackgroundMaxBytes))
                guard (try? GeneratedBackground.decode(data)) != nil else {
                    throw LibraryStoreError.invalidBundle(UIText.s("tệp media %@ bị hỏng.", "\(path)"))
                }
            }
        }
    }

    /// Giải nén một tệp media ra `destination` rồi kiểm SHA-256 khớp mã media; sai thì xoá và ném lỗi. Nền chuyển
    /// động (`.tcbg`) có mã ngẫu nhiên, không phải mã băm (người dùng sửa được thông số mà giữ mã), nên chỉ kiểm tệp đọc
    /// được là Nền chuyển động (dò lỗi 25/12, T1: gói có `.tcbg` xuất được mà không nhập lại được).
    ///
    /// Giải nén theo dòng, dừng khi vượt trần: trần là `expectedBytes` (cỡ ghi trong thông tin media) hoặc cỡ khai
    /// trong ZIP, và không quá ``maxMediaSize``. Trước đây `archive.extract` ghi hết rồi mới kiểm băm, gói "bom nén"
    /// làm đầy ổ (dò lỗi 25/12, T27).
    static func extractMedia(
        _ id: MediaID, path: String, generatedBackground: Bool = false, expectedBytes: Int? = nil, from url: URL,
        to destination: URL
    ) throws {
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw LibraryStoreError.invalidBundle(UIText.t("không mở được tệp ZIP."))
        }
        guard let entry = archive[path], entry.type == .file else {
            throw LibraryStoreError.invalidBundle(UIText.s("thiếu tệp media %@.", "\(path)"))
        }
        try? FileManager.default.removeItem(at: destination)
        do {
            if generatedBackground {
                guard entry.uncompressedSize <= UInt64(LibraryStore.generatedBackgroundMaxBytes) else {
                    throw LibraryStoreError.invalidBundle(UIText.s("tệp %@ quá lớn.", "\(path)"))
                }
                _ = try archive.extract(entry, to: destination)
                guard LibraryStore.readGeneratedBackground(at: destination) != nil else {
                    throw LibraryStoreError.invalidBundle(UIText.s("tệp media %@ bị hỏng.", "\(path)"))
                }
                return
            }
            var limit = min(entry.uncompressedSize, maxMediaSize)
            if let expectedBytes, expectedBytes >= 0 { limit = min(limit, UInt64(expectedBytes)) }
            try extract(entry, in: archive, to: destination, limit: limit)
            let digest = try MediaHasher.sha256(of: destination)
            guard digest.hex.hasPrefix(id.rawValue) else {
                throw LibraryStoreError.mediaChecksumMismatch(id)
            }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            if let error = error as? LibraryStoreError {
                throw error
            }
            throw LibraryStoreError.invalidBundle(UIText.s("tệp media %@ bị hỏng.", "\(path)"))
        }
    }
}
