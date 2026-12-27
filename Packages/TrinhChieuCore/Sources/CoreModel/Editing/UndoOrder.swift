import Foundation

/// Thứ tự hoàn tác giữa nhiều nơi giữ bước hoàn tác riêng (G3: xoá media, chuyển ngăn, xoá bài hát, sửa chương
/// trình…). Mỗi bước mới ghi một dấu; `⌘Z` thử nơi có bước mới nhất trước, không theo thứ tự cố định.
///
/// Nơi giữ nhiều bước (chồng hoàn tác của chương trình) dùng `note` / `undone`; nơi giữ một bước (biến `…Undo`)
/// dùng `track` trong `didSet`.
public struct UndoOrder<Slot: Hashable & Sendable>: Sendable {
    /// Số dấu tối đa mỗi nơi, như ``DocumentEditor/maxUndoSteps``.
    public static var maxStamps: Int { 200 }

    private var counter = 0
    private var stamps: [Slot: [Int]] = [:]

    public init() {}

    /// Nơi `slot` vừa có thêm một bước hoàn tác.
    public mutating func note(_ slot: Slot) {
        counter &+= 1
        var list = stamps[slot] ?? []
        list.append(counter)
        if list.count > Self.maxStamps {
            list.removeFirst(list.count - Self.maxStamps)
        }
        stamps[slot] = list
    }

    /// Nơi `slot` vừa hoàn tác bước mới nhất của nó.
    public mutating func undone(_ slot: Slot) {
        guard var list = stamps[slot] else { return }
        list.removeLast()
        stamps[slot] = list.isEmpty ? nil : list
    }

    /// Nơi `slot` không còn bước nào.
    public mutating func clear(_ slot: Slot) {
        stamps[slot] = nil
    }

    /// Nơi giữ một bước: `true` là có bước mới (thay bước cũ), `false` là hết bước.
    public mutating func track(_ slot: Slot, present: Bool) {
        clear(slot)
        if present {
            note(slot)
        }
    }

    /// Các nơi theo thứ tự thử: có dấu thì bước mới nhất trước; chưa có dấu thì giữ thứ tự trong `fallback`, đứng
    /// sau (bước có từ trước khi ghi dấu, vd chồng hoàn tác của chương trình vừa mở).
    public func newestFirst(_ fallback: [Slot]) -> [Slot] {
        let stamped = stamps.compactMap { slot, list in list.last.map { (slot, $0) } }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
        return stamped + fallback.filter { stamps[$0] == nil }
    }

    /// Nơi đầu tiên theo ``newestFirst(_:)`` còn bước hoàn tác (`hasStep`): bước mà `⌘Z` sẽ hoàn tác, để menu Sửa
    /// ghi tên việc (đề xuất 57). `nil` khi không nơi nào còn bước.
    public func next(_ fallback: [Slot], where hasStep: (Slot) -> Bool) -> Slot? {
        newestFirst(fallback).first(where: hasStep)
    }
}
