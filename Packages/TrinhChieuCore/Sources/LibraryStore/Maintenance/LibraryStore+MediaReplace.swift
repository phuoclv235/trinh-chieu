import CoreModel
import Foundation

/// Phiếu một lần thay media bằng tệp khác, đủ để ``LibraryStore/undoReplaceMedia(_:)`` trả lại như cũ.
public struct MediaReplaceTicket: Sendable {
    public var oldID: MediaID
    public var newID: MediaID
    /// Số tài liệu (bài, chương trình, Cảnh, danh sách phát, Bảng bấm nhanh…) đã đổi sang media mới.
    public var changedCount: Int
    var presentations: [Presentation] = []
    var themes: [Theme] = []
    var plans: [ServicePlan] = []
    var looks: [OutputLook] = []
    var planTemplates: [PlanTemplate] = []
    var macros: [Macro] = []
    var mediaPlaylists: [MediaPlaylist] = []
    var pageTimings: [PageTimingTrack] = []
    var quickBoard: QuickBoard?
    var stagePresets: StagePresetBook?
    var otherMedia: [MediaAssetInfo] = []
    /// Media cũ đã chuyển vào thùng rác media.
    var trash: MediaTrashTicket?
}

/// Thay một media bằng tệp khác nội dung (Phuoc 2026-12-30, phương án A: "Thay bằng tệp khác…").
///
/// Tệp mới có mã media mới (mã là băm nội dung), nên mọi chỗ dùng mã cũ được đổi sang mã mới: bài hát, bộ trình chiếu,
/// Mẫu trình bày, chương trình, chương trình mẫu, Cảnh, Thao tác nhanh, danh sách phát, Nhịp trang, Bảng bấm nhanh,
/// bố cục Sân khấu, "Phát tiếp" của media khác. Thẻ mới giữ ngăn, mốc, Khi phát hết, lệch tiếng, Cảnh đi kèm, nhãn
/// của thẻ cũ; thẻ cũ vào thùng rác media. Hoàn tác (`⌘Z`) trả mọi tài liệu và thẻ cũ.
///
/// Đổi mã theo cùng cách ``MediaReferences`` dò: mã hoá tài liệu ra JSON, thay đúng chuỗi `"<mã cũ>"` bằng
/// `"<mã mới>"`, giải mã lại. Không sót trường mới thêm về sau, không đụng chữ chỉ chứa mã như một phần.
extension LibraryStore {
    public func replaceMedia(_ oldID: MediaID, with url: URL, liveState: ShowState?) async throws -> MediaReplaceTicket
    {
        guard let old = media[oldID] else { throw LibraryStoreError.mediaNotFound(oldID) }
        let fileExtension = url.pathExtension.lowercased()
        guard MediaKind(fileExtension: fileExtension) == old.kind else {
            throw MediaRelinkError.unsupportedType(fileExtension)
        }
        if let liveState, MediaReferences.ids(in: liveState).contains(oldID) {
            throw MediaCleanupError.onScreen([oldID])
        }
        let existed = Set(media.keys)
        var fresh = try await importMedia(from: url)
        var ticket = MediaReplaceTicket(oldID: oldID, newID: fresh.id, changedCount: 0)
        // Cùng nội dung: chỉ là tìm lại tệp, mọi chỗ dùng giữ nguyên.
        guard fresh.id != oldID else { return ticket }
        if !existed.contains(fresh.id) {
            fresh.role = old.role
            fresh.endAction = old.endAction
            fresh.cues = old.cues
            fresh.lookID = old.lookID
            fresh.audioOffsetMilliseconds = old.audioOffsetMilliseconds
            fresh.tags = old.tags
            try await addMediaInfo(fresh)
        }
        let newID = fresh.id
        func swap<T: Codable>(_ value: T) -> T? { Self.remapMedia(value, from: oldID, to: newID) }

        for value in presentations.values {
            if let changed = swap(value) {
                ticket.presentations.append(value)
                save(changed)
            }
        }
        for value in themes.values {
            if let changed = swap(value) {
                ticket.themes.append(value)
                save(changed)
            }
        }
        for value in plans.values {
            if let changed = swap(value) {
                ticket.plans.append(value)
                save(changed)
            }
        }
        for value in looks.values {
            if let changed = swap(value) {
                ticket.looks.append(value)
                save(changed)
            }
        }
        for value in planTemplates.values {
            if let changed = swap(value) {
                ticket.planTemplates.append(value)
                save(changed)
            }
        }
        for value in macros.values {
            if let changed = swap(value) {
                ticket.macros.append(value)
                save(changed)
            }
        }
        for value in mediaPlaylists.values {
            if let changed = swap(value) {
                ticket.mediaPlaylists.append(value)
                save(changed)
            }
        }
        for value in pageTimings.values {
            if let changed = swap(value) {
                ticket.pageTimings.append(value)
                save(changed)
            }
        }
        if let changed = swap(quickBoard) {
            ticket.quickBoard = quickBoard
            save(changed)
        }
        if let changed = swap(stagePresets) {
            ticket.stagePresets = stagePresets
            save(changed)
        }
        for value in media.values where value.id != oldID && value.id != newID {
            if let changed = swap(value) {
                ticket.otherMedia.append(value)
                try await addMediaInfo(changed)
            }
        }
        ticket.changedCount =
            ticket.presentations.count + ticket.themes.count + ticket.plans.count + ticket.looks.count
            + ticket.planTemplates.count + ticket.macros.count + ticket.mediaPlaylists.count + ticket.pageTimings.count
            + (ticket.quickBoard == nil ? 0 : 1) + (ticket.stagePresets == nil ? 0 : 1) + ticket.otherMedia.count
        ticket.trash = try await deleteMedia([oldID], liveState: liveState)
        return ticket
    }

    /// Trả lại như trước lần thay: tài liệu về bản cũ, thẻ cũ ra khỏi thùng rác. Thẻ mới vẫn ở thư viện.
    public func undoReplaceMedia(_ ticket: MediaReplaceTicket) async throws {
        if let trash = ticket.trash { try await restoreMedia(trash) }
        for value in ticket.presentations { save(value) }
        for value in ticket.themes { save(value) }
        for value in ticket.plans { save(value) }
        for value in ticket.looks { save(value) }
        for value in ticket.planTemplates { save(value) }
        for value in ticket.macros { save(value) }
        for value in ticket.mediaPlaylists { save(value) }
        for value in ticket.pageTimings { save(value) }
        if let board = ticket.quickBoard { save(board) }
        if let book = ticket.stagePresets { save(book) }
        for value in ticket.otherMedia { try await addMediaInfo(value) }
    }

    /// `value` với mọi chuỗi đúng bằng mã `old` đổi thành `new`; `nil` khi không có chỗ nào (hay mã hoá lỗi).
    nonisolated static func remapMedia<T: Codable>(_ value: T, from old: MediaID, to new: MediaID) -> T? {
        guard let data = try? DocumentCoding.encode(value) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        let needle = "\"\(old.rawValue)\""
        guard text.contains(needle) else { return nil }
        let replaced = text.replacingOccurrences(of: needle, with: "\"\(new.rawValue)\"")
        return try? DocumentCoding.decode(T.self, from: Data(replaced.utf8))
    }
}
