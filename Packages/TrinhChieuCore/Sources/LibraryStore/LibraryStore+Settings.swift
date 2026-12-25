import CoreModel
import Foundation
import LibraryIndex

extension LibraryStore {
    /// Đổi mẫu mặc định của thư viện (Cài đặt > Thư viện). Ghi `library.json` ngay, rồi phát thay đổi có mã thư
    /// viện, mẫu cũ và mẫu mới, để đệm nội dung dựa vào mẫu mặc định được dựng lại.
    public func setDefaultThemes(presentation: UUID?, scripture: UUID?) async throws {
        var updated = info
        updated.defaultThemeID = presentation
        updated.defaultScriptureThemeID = scripture
        guard updated != info else { return }
        let previous = info
        let path = LibraryLayout.libraryFileName
        // `library.json` trên đĩa không đọc được lúc mở thư viện (dò lỗi 25/12, T24): bản mới hơn thì không ghi đè (mất
        // trường bản mới), bản hỏng thì giữ `.bak` rồi mới ghi.
        if let problem = loadProblems.first(where: { $0.relativePath == path }) {
            if problem.kind == .newerSchema {
                throw LibraryStoreError.writeFailed(
                    path: path, reason: UIText.t("tệp do phiên bản Hệ thống mới hơn ghi, cập nhật Hệ thống rồi đổi lại")
                )
            }
            let url = layout.url(path)
            if let existing = try? Data(contentsOf: url) {
                try LibraryLoader.writeBackup(of: existing, for: url, now: configuration.now())
            }
        }
        try await writeDataNow(try DocumentCoding.encode(updated), to: path)
        clearProblems(at: path, kinds: [.unreadable])
        info = updated
        let ids = [
            updated.id, previous.defaultThemeID, previous.defaultScriptureThemeID, presentation, scripture,
        ]
        emit(LibraryChange(reason: .saved, documentIDs: Set(ids.compactMap { $0 })))
    }

    /// Dựng lại chỉ mục tìm kiếm của thư viện từ đầu (bộ trình chiếu, mẫu, chương trình, media). Câu Kinh Thánh
    /// không đụng tới. Tìm kiếm vẫn chạy trong lúc dựng, kết quả đủ dần (``isIndexing``).
    public func rebuildIndex() {
        enqueueIndex { index in
            for kind in [IndexKind.presentation, .theme, .plan, .media] {
                try await index.removeAll(kind: kind)
            }
        }
        startIndexSynchronization()
    }
}
