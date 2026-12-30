import AppKit
import CoreModel
import Foundation
import LibraryStore

/// Chọn nhiều thẻ ở khung Media để xoá một lần (Phuoc 2026-12-30 "Cho phép xóa nhiều tệp ... một lúc", chọn A ở mẫu
/// `design/media-multi-select.html`): nút "Chọn" hay `⌘` bấm một thẻ vào chế độ chọn; trong chế độ này bấm thẻ chỉ
/// đánh dấu, không lên màn. `⇧` bấm chọn cả dãy, `⌘A` chọn hết thẻ đang hiện, `⌫` mở hộp xoá, `Esc` thoát.
@MainActor @Observable final class MediaSelection {
    /// Đang ở chế độ chọn.
    private(set) var isActive = false
    /// Các thẻ đã chọn.
    private(set) var ids: Set<MediaID> = []
    /// Thẻ bấm gần nhất, gốc của `⇧` bấm.
    private(set) var anchor: MediaID?
    /// Hộp xác nhận xoá đang được yêu cầu (nút Xoá hay phím `⌫`); khung Media mở hộp rồi đặt lại.
    var deleteRequested = false

    func begin() {
        isActive = true
    }

    /// Thoát chế độ chọn, bỏ hết dấu chọn.
    func end() {
        isActive = false
        ids = []
        anchor = nil
        deleteRequested = false
    }

    func clear() {
        ids = []
        anchor = nil
    }

    /// Bấm một thẻ khi đang chọn (hay `⌘` bấm, tự vào chế độ chọn). `locked` là thẻ không chọn được (đang trên màn).
    func toggle(_ id: MediaID, locked: Bool) {
        isActive = true
        guard !locked else { return }
        if ids.contains(id) {
            ids.remove(id)
        } else {
            ids.insert(id)
        }
        anchor = id
    }

    /// `⇧` bấm: chọn mọi thẻ từ gốc tới `id` theo thứ tự đang hiện, bỏ thẻ khoá.
    func extend(to id: MediaID, order: [MediaID], locked: Set<MediaID>) {
        isActive = true
        let range = MediaSelectionRules.range(from: anchor, to: id, in: order)
        ids.formUnion(range.filter { !locked.contains($0) })
        anchor = id
    }

    /// `⌘A`, nút "Chọn hết": mọi thẻ đang hiện, trừ thẻ khoá.
    func selectAll(_ order: [MediaID], locked: Set<MediaID>) {
        isActive = true
        ids = Set(order.filter { !locked.contains($0) })
    }

    /// Bỏ dấu của thẻ không còn hiện (đổi danh sách, lọc tệp thiếu, thẻ vừa xoá) hay vừa thành khoá.
    func keep(only visible: [MediaID], locked: Set<MediaID>) {
        let allowed = Set(visible).subtracting(locked)
        guard !ids.isSubset(of: allowed) else { return }
        ids.formIntersection(allowed)
        if let anchor, !allowed.contains(anchor) { self.anchor = nil }
    }

    /// Thứ tự để xoá: theo thứ tự đang hiện.
    func ordered(_ order: [MediaID]) -> [MediaID] {
        order.filter { ids.contains($0) }
    }
}

/// Luật thuần của chọn nhiều (test được).
enum MediaSelectionRules {
    /// Dãy từ `anchor` tới `id` (cả hai đầu) theo `order`. Không có gốc hay gốc không còn hiện: chỉ `id`.
    static func range(from anchor: MediaID?, to id: MediaID, in order: [MediaID]) -> [MediaID] {
        guard let end = order.firstIndex(of: id) else { return [] }
        guard let anchor, let start = order.firstIndex(of: anchor) else { return [id] }
        return Array(order[min(start, end)...max(start, end)])
    }

    /// Dòng tổng dung lượng đã chọn, ví dụ "1,8 GB".
    static func size(_ infos: [MediaAssetInfo]) -> String {
        let total = infos.reduce(Int64(0)) { $0 + Int64($1.byteCount ?? 0) }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }
}

/// Phím của chế độ chọn (Esc, `⌫`, `⌦`, `⌘A`), do bộ nghe phím Trực tiếp hỏi trước mọi phím khác khi cửa sổ chính
/// nhận phím và không gõ chữ. `nil` khi không ở chế độ chọn: phím đi đường cũ (`⌫` bỏ mục chương trình).
@MainActor enum MediaSelectionKeys {
    static var handler: ((UInt16, NSEvent.ModifierFlags) -> Bool)?

    static let escape: UInt16 = 53
    static let backspace: UInt16 = 51
    static let forwardDelete: UInt16 = 117
    static let a: UInt16 = 0

    enum Key: Equatable {
        case leave, delete, selectAll
    }

    static func key(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Key? {
        let held = modifiers.intersection([.command, .option, .control, .shift])
        if held == .command, keyCode == a { return .selectAll }
        guard held.isEmpty else { return nil }
        switch keyCode {
        case escape: return .leave
        case backspace, forwardDelete: return .delete
        default: return nil
        }
    }
}

extension AppEnvironment {
    /// Xoá nhiều media một lần vào thùng rác (một phiếu, `⌘Z` trả hết). Media đang trên màn hay đang Khoá thì không xoá
    /// gì và trả lời báo.
    func deleteMedia(_ ids: [MediaID]) async -> String? {
        guard let library, !ids.isEmpty else { return nil }
        guard ids.allSatisfy({ canDeleteMedia($0) || library.media[$0] == nil }) else {
            return String(localized: "Media đang trên màn hoặc đang Khoá, chưa xoá được.")
        }
        let firstName = ids.first.flatMap { library.media[$0]?.originalName } ?? ""
        do {
            let ticket = try await library.deleteMedia(ids, liveState: show?.state)
            guard !ticket.ids.isEmpty else { return nil }
            mediaDeleteUndo = ticket
            presentationUndo = nil
            templateUndo = nil
            playlistUndo = nil
            mediaRoleUndo = nil
            mediaDeletedNotice = MediaDeleteText.deleted(count: ticket.ids.count, name: firstName)
            return nil
        } catch let error as MediaCleanupError {
            return error.message
        } catch {
            return String(localized: "Hệ thống chưa xoá được media. Bạn thử lại.")
        }
    }

    /// Chỗ đang dùng của các media sắp xoá (quét ở nền một lần).
    func mediaDeleteReferences(_ ids: [MediaID]) async -> [MediaID: [MediaReference]] {
        guard let library else { return [:] }
        return await library.mediaReferences(of: ids)
    }
}

/// Yêu cầu hộp xác nhận xoá nhiều thẻ: mã theo thứ tự đang hiện, tên, số tệp đang được dùng.
struct MediaBulkDelete: Equatable {
    var ids: [MediaID]
    var names: [String]
    var usedCount: Int
}

extension Notification.Name {
    /// `⌘A` khi đang chọn thẻ ở khung Media.
    static let mediaSelectAll = Notification.Name("TrinhChieu.mediaSelectAll")
}
