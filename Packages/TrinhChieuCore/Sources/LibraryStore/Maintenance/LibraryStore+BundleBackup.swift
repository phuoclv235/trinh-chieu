import CoreModel
import Foundation

extension LibraryStore {
    /// Đuôi tệp đang ghi dở của Bản sao lưu chương trình.
    nonisolated static let backupPartialSuffix = ".partial"

    /// Băm ổn định của một chương trình và mọi tài liệu, media gói của nó chứa (TS.4): đổi khi sửa chương trình, một
    /// bài, mẫu, nhịp trang hay media nó dùng; không đổi khi sửa tài liệu khác.
    public func backupFingerprint(of plan: ServicePlan) -> String {
        let selection = planSelection(plan)
        var hasher = Hasher256()
        func add<T: Encodable>(_ value: T) {
            if let data = try? DocumentCoding.encode(value) {
                hasher.update(data)
            }
        }
        add(plan)
        for presentation in selection.presentations { add(presentation) }
        for theme in selection.themes { add(theme) }
        for look in selection.looks { add(look) }
        // Nhịp trang nằm trong gói: ghi lại nhịp thì cần bản sao lưu mới (dò lỗi 25/12, T33).
        for track in selection.pageTimings.sorted(by: { $0.id.uuidString < $1.id.uuidString }) { add(track) }
        for info in selection.media { add(info) }
        return MediaHasher.hex(Array(hasher.finalize().prefix(16)))
    }

    /// Ước lượng dung lượng gói của một chương trình: tổng media + 1 MB. Chương trình không có: 0.
    public func estimatedBundleBytes(planID: UUID) -> Int64 {
        guard let plan = plans[planID] else { return 0 }
        let mediaBytes = planSelection(plan).media.reduce(Int64(0)) { total, info in
            total + Int64(max(0, info.byteCount ?? 0))
        }
        return mediaBytes + 1_024 * 1_024
    }

    /// Xuất an toàn một Bản sao lưu chương trình (TS.4): ghi vào `<tên>.partial`, đọc lại bằng ``inspectBundle(at:)``,
    /// đổi tên thành `<tên>` rồi mới trả. Media mất tệp thì bỏ qua và ghi vào bản ghi. Lỗi hoặc bị huỷ (buổi nhóm bắt
    /// đầu): xoá tệp dở, ném lỗi; bản cũ cùng tên (nếu có) còn nguyên.
    public func exportBackup(planID: UUID, to folder: URL, fileName: String) async throws -> BundleBackupRecord {
        guard let plan = plans[planID] else { throw LibraryStoreError.documentNotFound(planID) }
        let fingerprint = backupFingerprint(of: plan)
        let final = folder.appendingPathComponent(fileName)
        let partial = folder.appendingPathComponent(fileName + Self.backupPartialSuffix)
        do {
            try Task.checkCancellation()
            let missing = try await writeBundle(
                planSelection(plan), kind: .plan, rootIDs: [planID], to: partial, allowMissingMedia: true)
            try Task.checkCancellation()
            let contents = try await readBundleContents(at: partial)
            try await Task.detached { try PortableBundleArchive.verifyMedia(contents, in: partial) }.value
            try Task.checkCancellation()
            // Đổi tên nguyên tử, đè bản cũ cùng tên: không lúc nào thư mục thiếu bản đọc được.
            try AtomicFile.rename(partial, to: final)
            let size = (try? FileManager.default.attributesOfItem(atPath: final.path)[.size] as? NSNumber)?.int64Value
            return BundleBackupRecord(
                planID: planID, planFingerprint: fingerprint, fileName: fileName, finishedAt: configuration.now(),
                byteCount: size ?? 0, missingMedia: missing)
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
    }
}
