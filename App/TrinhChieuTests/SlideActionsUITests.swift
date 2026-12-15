import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Hành động theo trang trên Mac (TD.4 PR 2)")
@MainActor
struct SlideActionsUITests {
    private func sequence(actions: [SlideAction]) -> SlideSequence {
        let first = Slide(elements: [.text(TextElement(slot: .body, text: "Thông báo 1"))], actions: actions)
        let second = Slide(elements: [.text(TextElement(slot: .body, text: "Thông báo 2"))])
        let group = SlideGroup(label: GroupLabel(kind: .custom, custom: "Thông báo"), slides: [first, second])
        let arrangement = Arrangement(name: "Mặc định", groupIDs: [group.id])
        let presentation = Presentation(
            kind: .song, title: "Thông báo", createdAt: Date(), modifiedAt: Date(), groups: [group],
            arrangements: [arrangement], activeArrangementID: arrangement.id)
        return SlideSequence(
            presentation: presentation, source: .presentation(id: presentation.id, arrangementID: nil),
            arrangementID: nil, themeID: nil)
    }

    @Test("Thẻ mang số hành động và giây tự sang trang; trang không có hành động thì không có dấu")
    func cardsCarryActions() {
        let cards = SlideCards.make(
            sequence(actions: [.clearLayer(.overlay), .autoAdvance(after: 8, then: .firstSlideOfItem)]),
            theme: .fallback())
        #expect(cards[0].actionCount == 2)
        #expect(cards[0].autoAdvanceAfter == 8)
        #expect(cards[1].actionCount == 0)
        #expect(cards[1].autoAdvanceAfter == nil)
    }

    @Test("Câu trạng thái Tự chạy: đang đếm, tạm dừng, chờ video hết, không có hẹn giờ")
    func autoRunStatus() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let id = UUID()
        #expect(AutoRunText.status(nil, now: now) == nil)
        let running = AutoAdvanceState(slideID: id, dueAt: now.addingTimeInterval(3.2), remaining: 8, then: .next)
        #expect(AutoRunText.status(running, now: now)?.title == "Sang trang sau 4 giây")
        #expect(AutoRunText.status(running, now: now)?.detail == "Rồi sang trang kế")
        let paused = AutoAdvanceState(
            slideID: id, dueAt: nil, remaining: 5, then: .firstSlideOfItem, isPausedByUser: true)
        #expect(AutoRunText.status(paused, now: now)?.title == "Đang tạm dừng, còn 5 giây")
        #expect(AutoRunText.status(paused, now: now)?.detail == "Rồi về lại trang đầu của mục")
        let media = AutoAdvanceState(
            slideID: id, dueAt: now.addingTimeInterval(30), remaining: 30, then: .next, onMediaEnd: true)
        #expect(AutoRunText.status(media, now: now)?.title == "Chờ video hết, chậm nhất 30 giây")
        // Quá hạn mà chưa sang (máy bận): không ra số âm.
        let late = AutoAdvanceState(slideID: id, dueAt: now.addingTimeInterval(-2), remaining: 8, then: .next)
        #expect(AutoRunText.status(late, now: now)?.title == "Sang trang sau 0 giây")
    }

    @Test("Chữ ngắn trên nút Tự chạy theo công tắc tổng và hẹn giờ")
    func autoRunShort() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let running = AutoAdvanceState(slideID: UUID(), dueAt: now.addingTimeInterval(6), remaining: 8, then: .next)
        #expect(AutoRunText.short(running, runsActions: true, now: now) == "6 giây")
        #expect(AutoRunText.short(nil, runsActions: true, now: now) == "Tự chạy")
        #expect(AutoRunText.short(running, runsActions: false, now: now) == "Hành động: tắt")
    }

    @Test("Vòng đếm: giây còn lại theo lúc tới hạn, giữ nguyên khi tạm dừng")
    func countdownRemaining() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let running = SlideCountdown(dueAt: now.addingTimeInterval(2.5), remaining: 8, total: 8)
        #expect(CountdownRing.remaining(running, now: now) == 2.5)
        let paused = SlideCountdown(dueAt: nil, remaining: 4, total: 8)
        #expect(CountdownRing.remaining(paused, now: now) == 4)
    }
}
