import CoreModel
import Foundation
import Metal
import Testing

@testable import RenderEngine

/// TH.1 PR 3: "Giữ hình" của Nguồn trang web, mọi đầu ra đứng ở khung lúc bật cho tới khi thả.
@Suite("Giữ hình của nguồn vào", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct InputHoldTests {
    @Test("Giữ thì trả khung lúc bật dù nguồn có khung mới; thả thì về khung mới; chưa có khung thì không giữ")
    func hold() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 2, height: 2, mipmapped: false)
        let first = try #require(device.makeTexture(descriptor: descriptor))
        let second = try #require(device.makeTexture(descriptor: descriptor))
        let id = InputSourceID("web-hold")
        let source = ChangingSource(id: id)
        let hub = InputFrameHub()
        hub.register(source)
        #expect(!hub.setHold(true, for: id))
        #expect(!hub.isHeld(id))
        source.frame = InputFrame(texture: first, timestamp: 1, retain: nil)
        #expect(hub.setHold(true, for: id))
        source.frame = InputFrame(texture: second, timestamp: 2, retain: nil)
        #expect(hub.latestTexture(for: id, consumer: .program)?.timestamp == 1)
        #expect(hub.isHeld(id))
        hub.setHold(false, for: id)
        #expect(hub.latestTexture(for: id, consumer: .program)?.timestamp == 2)
        hub.setHold(true, for: id)
        hub.remove(id)
        #expect(!hub.isHeld(id))
    }
}

private final class ChangingSource: InputFrameSource, @unchecked Sendable {
    let id: InputSourceID
    var frame: InputFrame?
    init(id: InputSourceID) { self.id = id }
    func latestFrame() -> InputFrame? { frame }
}
