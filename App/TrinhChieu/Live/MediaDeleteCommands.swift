import CoreModel
import Foundation
import LibraryStore
import os

private let mediaDeleteLog = Logger(.lib, "MediaDelete")

/// Xoá media khỏi thư viện từ khung Media (Phuoc 2026-12-20 "cho phép xoá media"): chuột phải thẻ, "Xoá khỏi thư
/// viện…", hộp xác nhận báo chỗ đang dùng. Media vào thùng rác media (giữ 30 ngày như Dọn media); `⌘Z` ngay sau đó
/// hoặc Thư viện › Dọn media lấy lại. Media đang trên màn hay đang Khoá thì không xoá được.
extension AppEnvironment {
    /// Xoá được lúc này: thư viện mở, không Khoá, media không ở lớp nào trên màn.
    func canDeleteMedia(_ id: MediaID) -> Bool {
        guard let library, library.media[id] != nil else { return false }
        guard let state = show?.state else { return true }
        return !state.isLocked && !MediaReferences.ids(in: state).contains(id)
    }

    /// Chỗ đang dùng media (quét ở nền), cho hộp xác nhận.
    func mediaDeleteReferences(_ id: MediaID) async -> [MediaReference] {
        guard let library else { return [] }
        return await library.mediaReferences(of: id)
    }

    /// Chuyển media vào thùng rác. Lỗi (đang trên màn, không chuyển được tệp): trả lời báo, không làm gì.
    func deleteMedia(_ id: MediaID) async -> String? {
        guard let library, canDeleteMedia(id) else {
            return String(localized: "Media đang trên màn hoặc đang Khoá, chưa xoá được.")
        }
        let deletedName = library.media[id]?.originalName ?? ""
        do {
            let ticket = try await library.deleteMedia([id], liveState: show?.state)
            guard !ticket.ids.isEmpty else { return nil }
            mediaDeleteUndo = ticket
            presentationUndo = nil
            templateUndo = nil
            playlistUndo = nil
            mediaRoleUndo = nil
            mediaDeletedNotice = MediaDeleteText.deleted(count: 1, name: deletedName)
            mediaDeleteLog.notice("Đã xoá media \(id.rawValue, privacy: .public) vào thùng rác")
            return nil
        } catch let error as MediaCleanupError {
            return error.message
        } catch {
            mediaDeleteLog.error("Không xoá được media: \(String(describing: error), privacy: .public)")
            return String(localized: "Hệ thống chưa xoá được media. Bạn thử lại.")
        }
    }

    /// `⌘Z` ngay sau khi xoá media. Không có gì để hoàn tác thì `false`.
    func undoMediaDelete() -> Bool {
        guard let library, let ticket = mediaDeleteUndo else { return false }
        mediaDeleteUndo = nil
        mediaDeletedNotice = nil
        Task {
            do {
                try await library.restoreMedia(ticket)
            } catch {
                mediaDeleteLog.error(
                    "Không khôi phục được media: \(String(describing: error), privacy: .public)")
            }
        }
        return true
    }

    /// Khôi phục một media đã xoá từ thùng rác (chuột phải thẻ "Đã xoá khỏi thư viện" › Khôi phục từ thùng rác). Không
    /// còn trong thùng rác thì trả lời báo.
    func restoreMediaFromTrash(_ id: MediaID) async -> String? {
        guard let library else { return nil }
        guard let item = await library.trashedMediaItems().first(where: { $0.id == id }) else {
            return String(localized: "Media này không còn trong thùng rác.")
        }
        do {
            try await library.restoreMedia([id], from: item.folder)
            if mediaDeleteUndo?.ids.contains(id) == true { mediaDeleteUndo = nil }
            return nil
        } catch let error as MediaCleanupError {
            return error.message
        } catch {
            mediaDeleteLog.error("Không khôi phục được media: \(String(describing: error), privacy: .public)")
            return String(localized: "Hệ thống chưa khôi phục được media. Bạn thử lại.")
        }
    }
}

/// Lời hộp xác nhận xoá media (thuần, test được).
enum MediaDeleteText {
    static func title(_ name: String) -> String {
        UIText.s("Xoá “%@” khỏi thư viện?", "\(name)")
    }

    /// Chỗ đang dùng (tối đa 3 tên, còn lại đếm) rồi cách lấy lại.
    static func message(references: [MediaReference]) -> String {
        let restore = String(
            localized: "Media vào thùng rác 30 ngày. Bấm ⌘Z ngay sau đó, hoặc mở thùng rác ở khung Media để lấy lại.")
        var names: [String] = []
        for reference in references where !names.contains(reference.title) {
            names.append(reference.title)
        }
        guard !names.isEmpty else { return String(localized: "Không nơi nào đang dùng media này. ") + restore }
        let shown = names.prefix(3).joined(separator: ", ")
        let more = names.count > 3 ? UIText.s(" và %@ chỗ khác", "\(names.count - 3)") : ""
        return UIText.s("Đang dùng ở: %@%@. Những chỗ đó sẽ báo thiếu tệp. ", "\(shown)", "\(more)") + restore
    }

    /// Thông báo sau khi xoá: một tệp ghi tên, nhiều tệp ghi số.
    static func deleted(count: Int, name: String) -> String {
        count == 1
            ? UIText.s("Đã chuyển “%@” vào thùng rác", "\(name)")
            : UIText.s("Đã chuyển %@ tệp vào thùng rác", "\(count)")
    }

    /// Tiêu đề hộp xoá nhiều thẻ.
    static func title(count: Int) -> String {
        UIText.s("Xoá %@ tệp khỏi thư viện?", "\(count)")
    }

    /// Lời hộp xoá nhiều thẻ: tối đa 6 tên, số tệp đang được dùng, cách lấy lại.
    static func message(names: [String], usedCount: Int) -> String {
        let restore = String(
            localized: "Media vào thùng rác 30 ngày. Bấm ⌘Z ngay sau đó, hoặc mở thùng rác ở khung Media để lấy lại.")
        var lines = names.prefix(6).map { "• " + $0 }
        if names.count > 6 {
            lines.append(UIText.s("và %@ tệp khác", "\(names.count - 6)"))
        }
        let used =
            usedCount == 0
            ? String(localized: "Không nơi nào đang dùng các tệp này.")
            : UIText.s("%@ tệp đang được dùng. Những chỗ đó sẽ báo thiếu tệp.", "\(usedCount)")
        return lines.joined(separator: "\n") + "\n\n" + used + " " + restore
    }
}
