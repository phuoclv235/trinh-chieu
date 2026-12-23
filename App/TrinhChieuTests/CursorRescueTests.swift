import CoreGraphics
import Testing

@testable import TrinhChieu

/// Con trỏ khi tắt màn LED (23/12): macOS chọn màn nhắc làm màn chính, con trỏ rơi vào đó và bị ẩn.
@Suite("Đưa con trỏ về màn điều khiển khi đổi màn")
struct CursorRescueTests {
    private let stage = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let control = CGRect(x: 1920, y: 0, width: 1920, height: 1050)

    @Test("Con trỏ rơi vào màn nhắc: về giữa cửa sổ điều khiển")
    func cursorOnOutput() {
        let target = CursorRescue.destination(
            cursor: CGPoint(x: 900, y: 500), outputs: [stage], control: control)
        #expect(target == CGPoint(x: 2880, y: 525))
    }

    @Test("Con trỏ đang ở màn điều khiển, hoặc không có đầu ra nào: để yên")
    func cursorSafe() {
        let cursor = CGPoint(x: 2000, y: 500)
        #expect(CursorRescue.destination(cursor: cursor, outputs: [stage], control: control) == nil)
        #expect(CursorRescue.destination(cursor: CGPoint(x: 9, y: 9), outputs: [], control: control) == nil)
    }

    @Test("Chưa biết cửa sổ điều khiển, hoặc nó cũng nằm dưới đầu ra: không đưa đi đâu")
    func noSafePlace() {
        let cursor = CGPoint(x: 900, y: 500)
        #expect(CursorRescue.destination(cursor: cursor, outputs: [stage], control: nil) == nil)
        #expect(CursorRescue.destination(cursor: cursor, outputs: [stage], control: .zero) == nil)
        #expect(CursorRescue.destination(cursor: cursor, outputs: [stage], control: stage) == nil)
    }

    @Test("Đổi sang toạ độ Quartz theo chiều cao màn chính")
    func quartz() {
        #expect(CursorRescue.quartzPoint(CGPoint(x: 2880, y: 525), primaryHeight: 1080) == CGPoint(x: 2880, y: 555))
    }
}
