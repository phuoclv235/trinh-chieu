import CoreGraphics
import Testing

@testable import TrinhChieu

/// Tắt màn LED làm macOS ngắt màn điều khiển (đo 28/12): cửa sổ điều khiển kẹt dưới màn nhắc.
@Suite("Giữ màn điều khiển khi màn khác tắt")
struct ControlDisplayRescueTests {
    private let stage = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let control = CGRect(x: 1920, y: 0, width: 1920, height: 1050)
    private let home = ControlDisplayRescue.Identity(displayID: 3, uuid: "LCD", vendor: 10, model: 20, serial: 30)
    private var cut: ControlDisplayRescue.Probe {
        ControlDisplayRescue.Probe(
            uuid: "LCD", vendor: 10, model: 20, serial: 30, bounds: control, isOnline: false,
            supportsIndependentOutput: true)
    }

    @Test("Màn bị ngắt mà còn cắm: được bật lại")
    func cutDisplay() {
        #expect(ControlDisplayRescue.isCutButConnected(home, probe: cut))
    }

    @Test("Màn rút thật, màn còn dùng được, hay mã màn đã sang màn khác: không đụng")
    func otherDisplays() {
        var unplugged = cut
        unplugged.uuid = nil
        unplugged.bounds = CGRect(x: -652, y: -2160, width: 1, height: 1)
        #expect(!ControlDisplayRescue.isCutButConnected(home, probe: unplugged))
        var online = cut
        online.isOnline = true
        #expect(!ControlDisplayRescue.isCutButConnected(home, probe: online))
        var other = cut
        other.serial = 31
        #expect(!ControlDisplayRescue.isCutButConnected(home, probe: other))
        var unsupported = cut
        unsupported.supportsIndependentOutput = false
        #expect(!ControlDisplayRescue.isCutButConnected(home, probe: unsupported))
    }

    @Test("Cửa sổ dưới màn nhắc: sang màn điều khiển, giữ chỗ tương đối và không tràn")
    func movesCoveredWindow() {
        let window = CGRect(x: 0, y: 30, width: 1867, height: 1050)
        let moved = ControlDisplayRescue.frame(moving: window, outputs: [stage], to: control)
        #expect(moved == CGRect(x: 1920, y: 0, width: 1867, height: 1050))
        let small = CGRect(x: 100, y: 200, width: 699, height: 421)
        #expect(
            ControlDisplayRescue.frame(moving: small, outputs: [stage], to: control)
                == CGRect(x: 2020, y: 200, width: 699, height: 421))
        let tiny = CGRect(x: 1920, y: 0, width: 800, height: 600)
        #expect(ControlDisplayRescue.frame(moving: window, outputs: [stage], to: tiny) == tiny)
    }

    @Test("Cửa sổ không bị che, hoặc màn đích cũng là đầu ra: để yên")
    func leavesWindow() {
        let visible = CGRect(x: 2000, y: 100, width: 800, height: 600)
        #expect(ControlDisplayRescue.frame(moving: visible, outputs: [stage], to: control) == nil)
        let hidden = CGRect(x: 0, y: 0, width: 800, height: 600)
        #expect(ControlDisplayRescue.frame(moving: hidden, outputs: [stage], to: stage) == nil)
        #expect(ControlDisplayRescue.frame(moving: hidden, outputs: [], to: control) == nil)
    }

    @Test("Chọn màn đích: màn cũ, rồi màn trống đầu tiên; chỉ còn đầu ra thì không có")
    func picksDestination() {
        #expect(
            ControlDisplayRescue.destination(home: "LCD", displays: ["A", "LCD", "S"], outputs: ["S"]) == "LCD")
        #expect(ControlDisplayRescue.destination(home: "LCD", displays: ["S", "A"], outputs: ["S"]) == "A")
        #expect(ControlDisplayRescue.destination(home: "S", displays: ["S", "A"], outputs: ["S"]) == "A")
        #expect(ControlDisplayRescue.destination(home: "LCD", displays: ["S"], outputs: ["S"]) == nil)
    }
}
