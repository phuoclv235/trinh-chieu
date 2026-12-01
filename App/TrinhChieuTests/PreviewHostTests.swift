import AppKit
import Testing

@testable import TrinhChieu

/// Một lớp xem trước chỉ nằm ở một chỗ; chỗ cũ gọi lại hay bị huỷ không làm lớp rơi khỏi cây (T1.12).
@MainActor
@Suite("Chỗ gắn lớp xem trước")
struct PreviewHostTests {
    @Test("Chỗ gắn sau giữ lớp; chỗ cũ gọi lại không giật về")
    func newestHostKeepsLayer() {
        let preview = CALayer()
        let mini = PreviewHostView()
        let rail = PreviewHostView()
        mini.host(preview)
        rail.host(preview)
        #expect(preview.superlayer === rail.layer)
        mini.host(preview)  // updateNSView của chỗ cũ trong lúc chuyển màn
        #expect(preview.superlayer === rail.layer)
        mini.releaseHostedLayer()
        #expect(preview.superlayer === rail.layer)
    }

    @Test("Chỗ đang giữ bị huỷ: lớp về chỗ còn sống")
    func layerReturnsToRemainingHost() {
        let preview = CALayer()
        let rail = PreviewHostView()
        let mini = PreviewHostView()
        rail.host(preview)
        mini.host(preview)
        #expect(preview.superlayer === mini.layer)
        mini.releaseHostedLayer()
        #expect(preview.superlayer === rail.layer)
        rail.releaseHostedLayer()
        #expect(preview.superlayer == nil)
    }
}
