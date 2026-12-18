import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Đồng hồ và chữ động trên Mac (TD.5 PR 2)")
@MainActor
struct TimersPanelTests {
    @Test("Thẻ hợp lệ được nhận ra (tô nền, xoá một lần Backspace); thẻ lạ và \\{{ thì không")
    func tagRanges() {
        let text = "Bắt đầu sau {{countdown}} · {{khong-co}} · \\{{clock}} · {{timer:2}}"
        let ranges = DynamicTagMenu.tagRanges(in: text)
        let found = ranges.map { (text as NSString).substring(with: $0) }
        #expect(found == ["{{countdown}}", "{{timer:2}}"])
        let end = (text as NSString).length
        let last = DynamicTagMenu.tagRange(endingAt: end, in: text).map { (text as NSString).substring(with: $0) }
        #expect(last == "{{timer:2}}")
        #expect(DynamicTagMenu.tagRange(endingAt: end - 1, in: text) == nil)
        // Chuỗi dài toàn ngoặc: không sập.
        #expect(DynamicTagMenu.tagRanges(in: String(repeating: "{", count: 100_000)).isEmpty)
    }

    @Test("Mỗi mục của Chèn giá trị là một thẻ hợp lệ")
    func menuEntriesAreValidTags() {
        for entry in DynamicTagMenu.sections().joined() {
            #expect(DynamicTagMenu.tagRanges(in: DynamicTagMenu.token(entry.tag)).count == 1, "\(entry.tag)")
        }
    }

    @Test("Trạng thái khe: chưa đặt, đang chạy, dưới 2 phút vàng, quá giờ đỏ và đếm âm")
    func status() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(TimersPanel.status(nil, now: now).value == "--:--")
        let running = TimerState(setup: .countdown(duration: 2_100), startedAt: now.addingTimeInterval(-1))
        #expect(TimersPanel.status(running, now: now).value == "34:59")
        let low = TimerState(setup: .countdown(duration: 120), startedAt: now.addingTimeInterval(-48))
        #expect(TimersPanel.status(low, now: now).detail == "còn dưới 2 phút")
        let over = TimerState(setup: .countdown(duration: 60), startedAt: now.addingTimeInterval(-140))
        let status = TimersPanel.status(over, now: now)
        #expect(status.value == "-01:20" && status.detail == "quá giờ")
        let up = TimerState(setup: .countUp, accumulated: 65)
        #expect(TimersPanel.status(up, now: now).detail == "đếm lên · đang dừng")
    }

    @Test("Đọc giờ của Tới giờ…")
    func clockTime() {
        func parts(_ text: String) -> [Int]? {
            TimersPanel.clockTime(text).map { [$0.hour, $0.minute] }
        }
        #expect(parts("10:30") == [10, 30])
        #expect(parts("9h45") == [9, 45])
        #expect(parts("8") == [8, 0])
        #expect(TimersPanel.clockTime("24:00") == nil)
        #expect(TimersPanel.clockTime("abc") == nil)
    }

    @Test("TB.5: cảnh xem trước của bảng Kiểu có nền và khối đếm ngược ở 05:00")
    func countdownPreviewScene() {
        for style in CountdownStyle.builtIns {
            let scene = CountdownStylePanel.previewScene(style)
            #expect(scene.layers.first?.kind == .background)
            #expect(scene.layers.count > 2, "\(style.name)")
            #expect(scene.layers.dropFirst().allSatisfy { $0.motion != nil || $0.key != nil })
        }
    }
}
