import CoreModel
import Foundation
import SwiftUI
import Testing

@testable import TrinhChieu

@Suite("Đồng hồ và chữ động trên Mac (TD.5 PR 2)")
@MainActor
struct TimersPanelTests {
    @Test("Tới giờ… điền sẵn mốc 15 phút kế tiếp, đọc lại được, quay vòng qua nửa đêm")
    func suggestedTargetTime() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: hour, minute: minute))!
        }
        #expect(TimersPanel.suggestedTime(after: at(10, 22), calendar: calendar) == "10:30")
        #expect(TimersPanel.suggestedTime(after: at(10, 30), calendar: calendar) == "10:45")
        #expect(TimersPanel.suggestedTime(after: at(23, 50), calendar: calendar) == "00:00")
        let parsed = TimersPanel.clockTime(TimersPanel.suggestedTime(after: at(9, 5), calendar: calendar))
        #expect(parsed.map { [$0.hour, $0.minute] } == [9, 15])
    }

    @Test("Bảng nổi: Esc trần đóng bảng trừ lúc gõ chữ; cửa sổ có tiêu đề khác nhận phím thì bảng neo đóng (31/12)")
    func floatingPanelPolicy() {
        #expect(FloatingPanelPolicy.isEscape(keyCode: 53, flags: []))
        #expect(FloatingPanelPolicy.isEscape(keyCode: 53, flags: [.capsLock]))
        #expect(!FloatingPanelPolicy.isEscape(keyCode: 53, flags: [.command]))
        #expect(!FloatingPanelPolicy.isEscape(keyCode: 49, flags: []))
        #expect(FloatingPanelPolicy.escapeCloses(isEditingText: false))
        #expect(!FloatingPanelPolicy.escapeCloses(isEditingText: true))
        // Cài đặt (cửa sổ có tiêu đề) nhận phím: bảng neo đóng.
        #expect(
            FloatingPanelPolicy.closesWhenOtherWindowKey(
                isSelf: false, isParent: false, isPanel: false, isTitled: true, isDetached: false))
        // Bảng đã tách: giữ.
        #expect(
            !FloatingPanelPolicy.closesWhenOtherWindowKey(
                isSelf: false, isParent: false, isPanel: false, isTitled: true, isDetached: true))
        // Cửa sổ chính, chính bảng, hộp thoại Tới giờ… hay bảng Kiểu (NSPanel), cửa sổ đầu ra không viền: giữ.
        #expect(
            !FloatingPanelPolicy.closesWhenOtherWindowKey(
                isSelf: false, isParent: true, isPanel: false, isTitled: true, isDetached: false))
        #expect(
            !FloatingPanelPolicy.closesWhenOtherWindowKey(
                isSelf: true, isParent: false, isPanel: true, isTitled: false, isDetached: false))
        #expect(
            !FloatingPanelPolicy.closesWhenOtherWindowKey(
                isSelf: false, isParent: false, isPanel: true, isTitled: true, isDetached: false))
        #expect(
            !FloatingPanelPolicy.closesWhenOtherWindowKey(
                isSelf: false, isParent: false, isPanel: false, isTitled: false, isDetached: false))
    }

    @Test("Chỉ một bảng neo mở một lúc: mở Kiểm tra thì Đồng hồ đang neo đóng; bảng đã tách không tính (31/12)")
    func floatingPanelRegistry() {
        final class Token {}
        let clock = Token()
        let check = Token()
        var closed: [String] = []
        FloatingPanelRegistry.dock(ObjectIdentifier(clock)) { closed.append("clock") }
        let base = FloatingPanelRegistry.dockedCount
        FloatingPanelRegistry.dock(ObjectIdentifier(check)) { closed.append("check") }
        #expect(closed == ["clock"])
        #expect(FloatingPanelRegistry.dockedCount == base)
        // Mở lại chính bảng đang neo: không tự đóng mình.
        FloatingPanelRegistry.dock(ObjectIdentifier(check)) { closed.append("check") }
        #expect(closed == ["clock"])
        // Bảng Kiểm tra tách hay đóng thì gỡ khỏi sổ; mở Đồng hồ không đóng gì nữa.
        FloatingPanelRegistry.undock(ObjectIdentifier(check))
        FloatingPanelRegistry.dock(ObjectIdentifier(clock)) { closed.append("clock") }
        #expect(closed == ["clock"])
        FloatingPanelRegistry.undock(ObjectIdentifier(clock))
    }

    @Test("Bảng nổi Đồng hồ nằm gọn trong cửa sổ, sát dưới nút, kể cả nút sát góc phải ở khổ 1180 (Mac Studio 30/12)")
    func floatingPanelFrame() {
        typealias Panel = FloatingPanelCoordinator<SwiftUI.EmptyView>
        let window = CGRect(x: 100, y: 0, width: 1180, height: 800)
        let size = CGSize(width: 388, height: 260)
        // Nút Đồng hồ cách mép phải cửa sổ khoảng 60 điểm: bảng bị đẩy sang trái, mép phải còn lề 8.
        let corner = CGRect(x: 100 + 1180 - 74, y: 760, width: 28, height: 28)
        let frame = Panel.frame(size: size, below: corner, inside: window)
        #expect(frame.maxX == window.maxX - Panel.margin)
        #expect(frame.maxY == corner.minY - Panel.gap)
        #expect(frame.contains(CGPoint(x: corner.midX, y: frame.midY)))
        // Nút giữa thanh công cụ: bảng canh giữa nút.
        let middle = CGRect(x: 600, y: 760, width: 28, height: 28)
        #expect(Panel.frame(size: size, below: middle, inside: window).midX == middle.midX)
        // Nút sát mép trái: không thò ra trái.
        let left = CGRect(x: 104, y: 760, width: 28, height: 28)
        #expect(Panel.frame(size: size, below: left, inside: window).minX == window.minX + Panel.margin)
        // Cửa sổ hẹp hơn bảng: bám lề trái, không ra số âm lạ.
        let tiny = CGRect(x: 0, y: 0, width: 300, height: 400)
        #expect(Panel.frame(size: size, below: left, inside: tiny).minX == Panel.margin)
    }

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

    @Test("Chèn giá trị tại con trỏ lần cuối, thay chữ đang chọn; không có con trỏ thì nối cuối (E15)")
    func insertAtCaret() {
        let text = "Nhóm lúc  nhé"
        #expect(
            DynamicTagMenu.inserting("{{clock}}", into: text, at: NSRange(location: 9, length: 0))
                == "Nhóm lúc {{clock}} nhé")
        #expect(
            DynamicTagMenu.inserting("{{date}}", into: "Hôm nay XX", at: NSRange(location: 8, length: 2))
                == "Hôm nay {{date}}")
        #expect(DynamicTagMenu.inserting("{{item}}", into: "A", at: nil) == "A{{item}}")
        // Vị trí ngoài chuỗi (chữ đã đổi): nối cuối, không sập; độ dài chọn quá chuỗi thì kẹp.
        #expect(DynamicTagMenu.inserting("{{x}}", into: "AB", at: NSRange(location: 9, length: 0)) == "AB{{x}}")
        #expect(DynamicTagMenu.inserting("{{x}}", into: "AB", at: NSRange(location: 1, length: 50)) == "A{{x}}")
        #expect(
            DynamicTagMenu.inserting("{{x}}", into: "AB", at: NSRange(location: NSNotFound, length: 0)) == "AB{{x}}")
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
