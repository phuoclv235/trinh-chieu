import Foundation
import Testing

@testable import CoreModel

/// Sân khấu Zoom xếp người theo đúng dáng khối Zoom trên LED (Phuoc 2026-12-28: "to nhỏ nguyên vùng hiển thị Zoom trên
/// màn Led" chưa được).
@Suite("Mặt dựng Sân khấu Zoom theo khối trên LED")
struct ZoomStageCanvasModelTests {
    static let surface = ZoomStageCanvas.surface

    /// Tỉ lệ phần mặt dựng được dùng.
    func aspect(_ canvas: ZoomStageCanvas) -> Double {
        (canvas.crop.width * Self.surface.width) / (canvas.crop.height * Self.surface.height)
    }

    @Test("Khối 16:9 không tràn: dùng cả mặt dựng, xếp người kín, không còn dải trống ở đáy")
    func wideBlock() {
        let frame = PixelRect(x: 100, y: 50, width: 960, height: 540)
        let canvas = ZoomStageCanvas.fitting(frame: frame, safeFrame: frame)
        #expect(canvas.crop == .full)
        #expect(canvas.area == PixelRect(size: Self.surface))
    }

    @Test("Khối gần vuông hay hẹp: phần mặt dựng cùng tỉ lệ khối, giữa ngang, sát mép trên; người xếp trong phần đó")
    func narrowBlock() {
        let frame = PixelRect(x: 1000, y: 40, width: 845, height: 810)
        let canvas = ZoomStageCanvas.fitting(frame: frame, safeFrame: frame)
        #expect(abs(aspect(canvas) - 845.0 / 810.0) < 0.01)
        #expect(canvas.crop.y == 0 && canvas.crop.height == 1)
        #expect(abs(canvas.crop.x + canvas.crop.width / 2 - 0.5) < 0.001)
        #expect(canvas.area.height == Self.surface.height)
        #expect(abs(canvas.area.width - canvas.crop.width * Self.surface.width) <= 1)
    }

    @Test("Khối dải dẹt: cả bề ngang, chiều cao theo tỉ lệ; khối rất dẹt vẫn giữ tối thiểu 120 điểm ảnh")
    func flatBlock() {
        let band = PixelRect(x: 0, y: 0, width: 1766, height: 270)
        let canvas = ZoomStageCanvas.fitting(frame: band, safeFrame: band)
        #expect(canvas.crop.width == 1)
        #expect(abs(canvas.crop.height * Self.surface.height - (1920 * 270 / 1766).rounded()) <= 1)
        let sliver = PixelRect(x: 0, y: 0, width: 1920, height: 10)
        #expect(ZoomStageCanvas.fitting(frame: sliver, safeFrame: sliver).area.height == ZoomStageCanvas.minimumSide)
    }

    @Test("Khối tràn xuống phần khuất: mặt dựng theo cả khối, người chỉ xếp ở phần trong vùng xem chính")
    func bleedingBlock() {
        let frame = PixelRect(x: 0, y: 0, width: 1920, height: 1080)
        let safe = PixelRect(x: 0, y: 0, width: 1920, height: 900)
        let canvas = ZoomStageCanvas.fitting(frame: frame, safeFrame: safe)
        #expect(canvas.crop == .full)
        #expect(canvas.area == PixelRect(x: 0, y: 0, width: 1920, height: 900))
    }

    @Test("Khối hỏng (rỗng, không phải số) thì về mặt dựng như trước")
    func invalidBlock() {
        let empty = PixelRect(x: 0, y: 0, width: 0, height: 100)
        #expect(ZoomStageCanvas.fitting(frame: empty, safeFrame: empty) == .standard)
        let broken = PixelRect(x: .nan, y: 0, width: 100, height: 100)
        #expect(ZoomStageCanvas.fitting(frame: broken, safeFrame: broken) == .standard)
    }
}

@MainActor @Suite("SceneResolver: Sân khấu Zoom theo khối đã kéo")
struct ZoomStageCanvasSceneTests {
    func stageItem(_ scene: RenderScene) -> (InputRef, PixelRect)? {
        for layer in scene.layers where layer.kind == .zoom {
            for case .input(let ref, let frame, _) in layer.items {
                return (ref, frame)
            }
        }
        return nil
    }

    @Test("Kéo khối Zoom hẹp: nguồn Sân khấu cắt đúng tỉ lệ khối; mặt dựng giao cho Mac khớp phần cắt")
    func cropFollowsPlacement() throws {
        let harness = LivePlacementSceneTests.harness()
        let provider = harness.library.provider
        provider.viewingAreas[.program] = .hallLED
        harness.controller.send(.setInputLive(LivePlacementSceneTests.stage.id, true))
        let resolver = SceneResolver()

        // Mặc định: khối là vùng xem chính (5/6 trên), người xếp kín khối, không cắt đầu, không dải trống.
        let (ref, frame) = try #require(stageItem(harness.program))
        let canvas = resolver.zoomStageCanvas(state: harness.controller.state, provider: provider)
        #expect(ref.crop == canvas.crop)
        let cropAspect = (ref.crop.width * 1920) / (ref.crop.height * 1080)
        #expect(abs(cropAspect - frame.width / frame.height) < 0.01)
        #expect(canvas.area.height < 1080)

        LivePlacementSceneTests.place(harness, .zoom, UnitRect(x: 0.52, y: 0.05, width: 0.44, height: 0.9))
        let (placedRef, placedFrame) = try #require(stageItem(harness.program))
        let placed = resolver.zoomStageCanvas(state: harness.controller.state, provider: provider)
        #expect(placedRef.crop == placed.crop)
        let placedAspect = (placed.crop.width * 1920) / (placed.crop.height * 1080)
        #expect(abs(placedAspect - placedFrame.width / placedFrame.height) < 0.01)
        #expect(placed.crop.width < 1)
    }

    @Test("Nguồn khác ở lớp Zoom không bị cắt")
    func otherInputUntouched() throws {
        let harness = LivePlacementSceneTests.harness()
        let speaker = InputRef(id: .zoomFeed(.speaker))
        harness.library.provider.inputs[speaker.id] = speaker
        harness.controller.send(.setInputLive(speaker.id, true))
        let (ref, _) = try #require(stageItem(harness.program))
        #expect(ref.crop == .full)
    }
}
