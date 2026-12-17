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
