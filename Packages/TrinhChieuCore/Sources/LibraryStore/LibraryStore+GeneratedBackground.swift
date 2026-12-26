import CoreModel
import Foundation

/// Nền chuyển động (N7, `plans/giai-doan-2/N7-nen-shader.md` mục 2.3): media loại video có tệp mô tả
/// `media/<mã>.tcbg` thay cho tệp video.
extension LibraryStore {
    /// Tệp `.tcbg` lớn hơn chừng này là hỏng (tệp thật vài trăm byte).
    nonisolated static let generatedBackgroundMaxBytes = 64 * 1024

    /// Đọc một tệp `.tcbg`. `nil`: thiếu, quá lớn, rỗng hay không phải JSON.
    nonisolated static func readGeneratedBackground(at url: URL) -> GeneratedBackground? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            let size = (attributes[.size] as? NSNumber)?.intValue, size <= generatedBackgroundMaxBytes,
            let data = try? Data(contentsOf: url)
        else {
            return nil
        }
        return try? GeneratedBackground.decode(data)
    }

    /// Đọc lại thông số Nền chuyển động `id` từ tệp `.tcbg` vào bộ nhớ (dò lỗi 25/12, T12): nền tới qua đồng bộ, khôi
    /// phục sau Dọn media hay nhập gói trước đây không vào bộ nhớ nên lớp trống tới lần mở app sau. Media không còn là
    /// Nền chuyển động thì bỏ thông số. Đọc không được (tệp chưa tới, đang ghi dở) thì giữ thông số đang có: lớp đang
    /// chiếu không trống vì một lần đọc hụt; lần tệp tới sau sẽ đọc lại. Trả `true` khi bộ nhớ đổi.
    @discardableResult
    func reloadGeneratedBackground(_ id: MediaID) async -> Bool {
        guard let info = media[id], info.isGeneratedBackground else {
            guard generatedBackgrounds[id] != nil else { return false }
            generatedBackgrounds[id] = nil
            return true
        }
        let url = layout.url(LibraryLayout.mediaFilePath(id, fileExtension: info.fileExtension))
        guard let spec = await Task.detached(operation: { Self.readGeneratedBackground(at: url) }).value,
            generatedBackgrounds[id] != spec, media[id]?.isGeneratedBackground == true
        else { return false }
        generatedBackgrounds[id] = spec
        return true
    }

    /// Tạo một Nền chuyển động mới trong thư viện, tên `name`, ngăn Nền. Trả thông tin media vừa tạo.
    @discardableResult
    public func addGeneratedBackground(_ background: GeneratedBackground, name: String) async throws
        -> MediaAssetInfo
    {
        var id = Self.randomMediaID()
        while media[id] != nil {
            id = Self.randomMediaID()
        }
        return try await writeGeneratedBackground(background.normalized, id: id, name: name)
    }

    /// Ghi thông số mới cho Nền chuyển động `id` (trình sửa). Bộ nhớ đệm đổi ngay nên cảnh kế tiếp thấy luôn.
    public func updateGeneratedBackground(id: MediaID, _ background: GeneratedBackground) async throws {
        guard let info = media[id] else { throw LibraryStoreError.mediaNotFound(id) }
        guard info.isGeneratedBackground, info.origin.kind == .copied else {
            throw LibraryStoreError.unsupportedMediaType(info.fileExtension)
        }
        let spec = background.normalized
        let data = try spec.encodedFile()
        try await writeDataNow(data, to: LibraryLayout.mediaFilePath(id, fileExtension: info.fileExtension))
        generatedBackgrounds[id] = spec
        if info.byteCount != data.count {
            var updated = info
            updated.byteCount = data.count
            try await addMediaInfo(updated)
        } else {
            emit(LibraryChange(reason: .saved, mediaIDs: [id]))
        }
    }

    /// Đổi tên hiển thị của Nền chuyển động `id` (hộp sửa N7.3). Tên rỗng hay không đổi thì bỏ qua.
    public func renameGeneratedBackground(id: MediaID, to name: String) async throws {
        guard var info = media[id] else { throw LibraryStoreError.mediaNotFound(id) }
        guard info.isGeneratedBackground else { throw LibraryStoreError.unsupportedMediaType(info.fileExtension) }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != info.originalName else { return }
        info.originalName = trimmed
        try await addMediaInfo(info)
    }

    /// Thêm 6 Nền chuyển động dựng sẵn (``GeneratedBackground/builtIns``) còn thiếu. Không ghi đè tệp đã có (người
    /// dùng có thể đã sửa). Trả mã các nền vừa tạo.
    @discardableResult
    public func seedBuiltInGeneratedBackgrounds() async throws -> [MediaID] {
        var created: [MediaID] = []
        for builtIn in GeneratedBackground.builtIns {
            if let existing = media[builtIn.id], mediaFileExists(existing) {
                continue
            }
            _ = try await writeGeneratedBackground(builtIn.background, id: builtIn.id, name: builtIn.name)
            created.append(builtIn.id)
        }
        return created
    }

    private func writeGeneratedBackground(_ spec: GeneratedBackground, id: MediaID, name: String) async throws
        -> MediaAssetInfo
    {
        let fileExtension = GeneratedBackground.fileExtension
        let data = try spec.encodedFile()
        try await writeDataNow(data, to: LibraryLayout.mediaFilePath(id, fileExtension: fileExtension))
        generatedBackgrounds[id] = spec
        let info = MediaAssetInfo(
            id: id, kind: .video, originalName: name, fileExtension: fileExtension, byteCount: data.count,
            importedAt: configuration.now().wholeSeconds, origin: .copied, hasAudio: false, role: .background)
        try await addMediaInfo(info)
        return info
    }

    /// Mã 12 ký tự hex thường, hợp lệ như mã media chép (``LibraryLayout/isValidMediaID(_:)``).
    nonisolated static func randomMediaID() -> MediaID {
        let hex = UUID().uuidString.lowercased().filter { $0 != "-" }
        return MediaID(String(hex.prefix(12)))
    }
}
