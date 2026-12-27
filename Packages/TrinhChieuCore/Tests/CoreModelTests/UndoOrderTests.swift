import Testing

@testable import CoreModel

@Suite("G3: ⌘Z hoàn tác bước mới nhất")
struct UndoOrderTests {
    enum Slot: Hashable, Sendable { case media, plan, song }

    @Test("Xoá media rồi sửa chương trình: ⌘Z hoàn tác chương trình trước, rồi media")
    func newestFirst() {
        var order = UndoOrder<Slot>()
        let fallback: [Slot] = [.song, .media, .plan]
        #expect(order.newestFirst(fallback) == fallback)
        order.track(.media, present: true)
        order.note(.plan)
        #expect(order.newestFirst(fallback) == [.plan, .media, .song])
        order.undone(.plan)
        #expect(order.newestFirst(fallback) == [.media, .song, .plan])
        order.track(.media, present: false)
        #expect(order.newestFirst(fallback) == fallback)
    }

    @Test("Sửa chương trình, xoá media, sửa tiếp: thứ tự xen kẽ đúng từng bước")
    func interleaved() {
        var order = UndoOrder<Slot>()
        let fallback: [Slot] = [.media, .plan]
        order.note(.plan)
        order.track(.media, present: true)
        order.note(.plan)
        #expect(order.newestFirst(fallback).first == .plan)
        order.undone(.plan)
        #expect(order.newestFirst(fallback).first == .media)
        order.track(.media, present: false)
        #expect(order.newestFirst(fallback).first == .plan)
        // Bài hát xoá sau cùng thay bước cũ của chính nó.
        order.track(.song, present: true)
        order.track(.song, present: true)
        #expect(order.newestFirst(fallback).first == .song)
        order.undone(.song)
        #expect(order.newestFirst(fallback).first == .plan)
    }

    @Test("Bước kế tiếp cho menu Sửa: nơi mới nhất còn bước, bỏ qua nơi có dấu mà đã hết bước")
    func nextSkipsEmpty() {
        var order = UndoOrder<Slot>()
        let fallback: [Slot] = [.song, .media, .plan]
        #expect(order.next(fallback) { _ in false } == nil)
        #expect(order.next(fallback) { $0 == .plan } == .plan)
        order.track(.media, present: true)
        order.note(.plan)
        #expect(order.next(fallback) { _ in true } == .plan)
        // Chồng của chương trình vừa bị thay (mở chương trình khác) nên hết bước dù còn dấu: tới media.
        #expect(order.next(fallback) { $0 != .plan } == .media)
    }
}
