import Foundation
import Testing

@testable import LiveCaption

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func line(_ text: String, _ id: UUID, at offset: TimeInterval = 0) -> CaptionLine {
    CaptionLine(id: id, text: text, readyAt: t0.addingTimeInterval(offset))
}

@Suite("Dòng gần nhất và nhãn Đã sửa ở bảng Phiên dịch (TP.4m)")
struct CaptionRevisionTrackerTests {
    @Test("Dòng mới không có nhãn; cùng id đổi chữ thì có nhãn, nháy một lần, mất sau 10 giây")
    func revisedLineGetsLabel() {
        var tracker = CaptionRevisionTracker()
        let a = UUID()
        tracker.observe(CaptionFrame(lines: [.english: [line("God so loved", a)]]), at: t0)
        #expect(tracker.entries.count == 1)
        #expect(tracker.entries[0].revisedAt == nil)
        #expect(tracker.entries[0].flashCount == 0)

        let fixedAt = t0.addingTimeInterval(2)
        tracker.observe(CaptionFrame(lines: [.english: [line("For God so loved the world", a)]]), at: fixedAt)
        let entry = tracker.entries[0]
        #expect(entry.text == "For God so loved the world")
        #expect(entry.flashCount == 1)
        #expect(entry.showsRevisedLabel(at: fixedAt.addingTimeInterval(9.9)))
        #expect(!entry.showsRevisedLabel(at: fixedAt.addingTimeInterval(10)))
        #expect(entry.labelExpiry == fixedAt.addingTimeInterval(10))
    }

    @Test("Sửa lần nữa trong 10 giây thì đếm lại; không nháy quá một lần mỗi giây")
    func rapidRevisionsFlashAtMostOncePerSecond() {
        var tracker = CaptionRevisionTracker()
        let a = UUID()
        tracker.observe(CaptionFrame(lines: [.vietnamese: [line("một", a)]]), at: t0)
        tracker.observe(CaptionFrame(lines: [.vietnamese: [line("hai", a)]]), at: t0.addingTimeInterval(1))
        tracker.observe(CaptionFrame(lines: [.vietnamese: [line("ba", a)]]), at: t0.addingTimeInterval(1.4))
        #expect(tracker.entries[0].flashCount == 1)
        #expect(tracker.entries[0].revisedAt == t0.addingTimeInterval(1.4))
        tracker.observe(CaptionFrame(lines: [.vietnamese: [line("bốn", a)]]), at: t0.addingTimeInterval(2.1))
        #expect(tracker.entries[0].flashCount == 2)
        // Khung lặp lại cùng chữ không phải là sửa.
        tracker.observe(CaptionFrame(lines: [.vietnamese: [line("bốn", a)]]), at: t0.addingTimeInterval(5))
        #expect(tracker.entries[0].flashCount == 2)
        #expect(tracker.entries[0].revisedAt == t0.addingTimeInterval(2.1))
    }

    @Test("Giữ tối đa số dòng đã định, xếp theo lúc sẵn sàng, bỏ dòng trắng; reset quên hết")
    func capacityOrderAndReset() {
        var tracker = CaptionRevisionTracker(capacity: 3)
        let ids = (0..<4).map { _ in UUID() }
        let frame = CaptionFrame(lines: [
            .vietnamese: [line("v1", ids[0], at: 1), line("v2", ids[2], at: 3), line("  ", UUID(), at: 4)],
            .english: [line("e1", ids[1], at: 2), line("e2", ids[3], at: 5)],
        ])
        tracker.observe(frame, at: t0)
        #expect(tracker.entries.map(\.text) == ["e1", "v2", "e2"])
        #expect(tracker.entries.map(\.language) == [.english, .vietnamese, .english])
        tracker.reset()
        #expect(tracker.entries.isEmpty)
        // Sau reset, cùng id mang chữ khác không bị coi là sửa.
        tracker.observe(CaptionFrame(lines: [.english: [line("other", ids[3])]]), at: t0)
        #expect(tracker.entries[0].revisedAt == nil)
    }

    @Test("Khung rỗng (tắt, xoá phụ đề) làm bảng trống")
    func emptyFrameClears() {
        var tracker = CaptionRevisionTracker()
        tracker.observe(CaptionFrame(lines: [.english: [line("x", UUID())]]), at: t0)
        tracker.observe(CaptionFrame(), at: t0.addingTimeInterval(1))
        #expect(tracker.entries.isEmpty)
    }
}
