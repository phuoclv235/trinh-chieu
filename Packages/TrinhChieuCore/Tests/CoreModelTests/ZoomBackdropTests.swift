import Foundation
import Testing

@testable import CoreModel

/// Phông Zoom (Phuoc 2026-12-16): Zoom trên Màn LED thì Nền, Trang chiếu bên dưới mờ và tối; tắt Zoom là rõ lại.
@MainActor @Suite("SceneResolver: phông Zoom")
struct ZoomBackdropTests {
    static let stage = InputRef(id: .zoomFeed(.stage))

    static func live(settings: ShowSettings = ShowSettings()) -> ResolverHarness {
        let harness = ResolverHarness()
        harness.library.provider.inputs[stage.id] = stage
        harness.controller.updateSettings(settings)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        return harness
    }

    func expectBackdrop(_ layer: RenderLayer?, height: Double = 720) throws {
        let effects = try #require(layer?.effects)
        #expect(abs(effects.blurRadius - ZoomBackdrop.blurRadius1080 * height / 1080) < 0.001)
        #expect(abs(effects.opacity - ZoomBackdrop.brightness) < 0.001)
    }

    @Test("Sân khấu Zoom phủ kín: Nền và Trang chiếu mờ, tối; lớp Zoom giữ nguyên")
    func stageBlursBackgroundAndSlide() throws {
        let harness = Self.live()
        #expect(harness.layer(.background)?.effects == nil)
        #expect(harness.layer(.slide)?.effects == nil)
        harness.controller.send(.setInputLive(Self.stage.id, true))
        try expectBackdrop(harness.layer(.background))
        try expectBackdrop(harness.layer(.slide))
        #expect(harness.layer(.zoom)?.effects == nil)
    }

    @Test("Tắt Zoom thì rõ lại")
    func unpinRestoresSharp() {
        let harness = Self.live()
        harness.controller.send(.setInputLive(Self.stage.id, true))
        harness.controller.send(.setInputLive(Self.stage.id, false))
        #expect(harness.layer(.background)?.effects == nil)
        #expect(harness.layer(.slide)?.effects == nil)
    }

    @Test("Thiết lập tắt: không mờ, không tối")
    func settingOff() {
        let harness = Self.live(settings: ShowSettings(zoomBackdrop: false))
        harness.controller.send(.setInputLive(Self.stage.id, true))
        #expect(harness.layer(.background)?.effects == nil)
        #expect(harness.layer(.slide)?.effects == nil)
    }

    @Test("Cảnh chia đôi (nguồn bên trái): Nền mờ, tối nhưng chữ giữ rõ để đọc")
    func splitKeepsTextSharp() throws {
        let look = OutputLook.BuiltIn.sourceLeft.look(canvas: SceneResolverInputTests.canvas)
        let harness = SceneResolverInputTests.pinned(lookID: look.id)
        try expectBackdrop(harness.layer(.background))
        #expect(harness.layer(.slide)?.effects?.blurRadius ?? 0 == 0)
    }

    @Test("Lớp đã có bộ lọc của Cảnh: mờ lấy mức lớn hơn, độ đục nhân thêm")
    func combinesExistingEffects() {
        var scene = RenderScene(
            canvasSize: PixelSize(width: 1920, height: 1080),
            layers: [
                RenderLayer(
                    kind: .background, contentID: fixedID(1), items: [],
                    effects: LayerEffects(opacity: 0.8, blurRadius: 40)),
                RenderLayer(
                    kind: .zoom, contentID: fixedID(2),
                    items: [.input(Self.stage, frame: PixelRect(x: 0, y: 0, width: 1920, height: 1080), fit: .fill)]),
            ])
        SceneResolver.applyZoomBackdrop(to: &scene, settings: ShowSettings())
        let effects = scene.layers[0].effects
        #expect(effects?.blurRadius == 40)
        #expect(abs((effects?.opacity ?? 0) - 0.8 * ZoomBackdrop.brightness) < 0.001)
    }

    @Test("Thiết lập lưu trước đây thiếu trường: mặc định bật")
    func decodesOldSettings() throws {
        let data = Data(#"{"advanceToNextItem":true}"#.utf8)
        let settings = try JSONDecoder().decode(ShowSettings.self, from: data)
        #expect(settings.zoomBackdrop)
        let encoded = try JSONEncoder().encode(ShowSettings(zoomBackdrop: false))
        #expect(try JSONDecoder().decode(ShowSettings.self, from: encoded).zoomBackdrop == false)
    }
}
