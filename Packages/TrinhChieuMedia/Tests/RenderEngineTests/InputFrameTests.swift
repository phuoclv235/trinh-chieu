import CoreGraphics
import CoreModel
import Testing

@testable import RenderEngine

/// Nguồn vào (TZ.3): đặt khung có vùng cắt, cỡ ra của luồng chụp cửa sổ.
@Suite("Nguồn vào")
struct InputFrameTests {
    private let hd = CGSize(width: 1920, height: 1080)
    private let canvas = CGRect(x: 0, y: 0, width: 3840, height: 2160)

    @Test("Không cắt, phủ kín: texture đúng bằng ô")
    func fullFrameFill() throws {
        let placement = try #require(CroppedPlacement.make(textureSize: hd, crop: .full, rect: canvas, fit: .fill))
        #expect(placement.textureRect == canvas)
        #expect(placement.visibleRect == canvas)
    }

    @Test("Cắt 8% trên, 10% dưới rồi phủ kín: phần cắt phủ ô, thanh trên dưới nằm ngoài vùng thấy")
    func cropTopBottomFill() throws {
        let crop = UnitRect(x: 0, y: 0.08, width: 1, height: 0.82)
        let placement = try #require(CroppedPlacement.make(textureSize: hd, crop: crop, rect: canvas, fit: .fill))
        #expect(placement.visibleRect == canvas)
        // Vùng cắt (cao 0,82) phủ kín ô theo chiều cao lớn hơn: cả texture cao 2160 / 0,82.
        let fullHeight = 2160 / 0.82
        #expect(abs(placement.textureRect.height - fullHeight) < 0.001)
        // Mép trên của vùng cắt nằm ở mép trên của ô (đã căn giữa theo chiều cao).
        #expect(abs(placement.textureRect.minY + fullHeight * 0.08) < 0.5)
    }

    @Test("Vừa khít (fit) với nguồn 4:3: hai bên để trống, vùng thấy hẹp hơn ô")
    func fitPillarbox() throws {
        let placement = try #require(
            CroppedPlacement.make(
                textureSize: CGSize(width: 1440, height: 1080), crop: .full, rect: canvas, fit: .fit))
        #expect(placement.visibleRect.height == 2160)
        #expect(abs(placement.visibleRect.width - 2880) < 0.001)
        #expect(abs(placement.visibleRect.minX - 480) < 0.001)
    }

    @Test("Ô hoặc vùng cắt rỗng: không vẽ")
    func emptyCropOrRect() {
        #expect(
            CroppedPlacement.make(
                textureSize: hd, crop: UnitRect(x: 0, y: 0, width: 0, height: 1), rect: canvas, fit: .fill) == nil)
        #expect(CroppedPlacement.make(textureSize: hd, crop: .full, rect: .zero, fit: .fill) == nil)
    }

    @Test("Cỡ ra luồng chụp: giữ tỉ lệ, không quá 1920×1080, số chẵn")
    func captureOutputSize() {
        #expect(
            WindowCaptureSource.outputSize(windowSize: CGSize(width: 800, height: 450), scale: 2)
                == CGSize(width: 1600, height: 900))
        #expect(
            WindowCaptureSource.outputSize(windowSize: CGSize(width: 1728, height: 1117), scale: 2)
                == CGSize(width: 1670, height: 1080))
        #expect(
            WindowCaptureSource.outputSize(windowSize: CGSize(width: 2560, height: 1080), scale: 1)
                == CGSize(width: 1920, height: 810))
        #expect(WindowCaptureSource.outputSize(windowSize: .zero, scale: 2) == .zero)
    }

    @Test("Không có nguồn: bộ rỗng trả nil")
    func emptyProvider() {
        #expect(NoInputFrames().latestTexture(for: .zoomWindow, consumer: .program) == nil)
        #expect(InputFrameHub().latestTexture(for: .zoomWindow, consumer: .program) == nil)
    }

    @Test("Bộ nguồn nhận mọi nguồn khung: đăng ký, thay cùng mã, bỏ")
    func hubAcceptsAnySource() {
        let hub = InputFrameHub()
        let first = SilentSource(id: InputSourceID("capture-a"))
        hub.register(first)
        hub.register(SilentSource(id: .zoomWindow))
        #expect(hub.registeredIDs == [InputSourceID("capture-a"), .zoomWindow])
        let replacement = SilentSource(id: InputSourceID("capture-a"))
        hub.register(replacement)
        #expect(hub.source(InputSourceID("capture-a")) === replacement)
        hub.remove(.zoomWindow)
        #expect(hub.registeredIDs == [InputSourceID("capture-a")])
        #expect(hub.latestTexture(for: .zoomWindow, consumer: .program) == nil)
    }

    @Test("Lời gọi có thời hạn: xong kịp thì trả kết quả, quá hạn thì báo timedOut ngay, không chờ việc treo")
    func callTimeout() async throws {
        let value = try await ScreenCaptureCall.run(seconds: 5) { 42 }
        #expect(value == 42)
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: ScreenCaptureError.timedOut) {
            try await ScreenCaptureCall.run(seconds: 0.1) {
                // Việc không nhận huỷ (như ScreenCaptureKit): vẫn phải trả về sau 0,1 giây.
                let deadline = ContinuousClock().now + .seconds(3)
                while ContinuousClock().now < deadline {
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }
        #expect(clock.now - start < .seconds(2.5))
    }
}

/// Nguồn khung không có hình, để kiểm bộ nguồn.
private final class SilentSource: InputFrameSource {
    let id: InputSourceID

    init(id: InputSourceID) {
        self.id = id
    }

    func latestFrame() -> InputFrame? { nil }
}
