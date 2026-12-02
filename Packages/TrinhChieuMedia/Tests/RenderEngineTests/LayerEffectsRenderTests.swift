import CoreModel
import Testing

@testable import RenderEngine

@Suite("Hiệu ứng lớp: bo góc, viền, bóng (TB.3)")
struct LayerEffectsLayoutTests {
    @Test("Bố cục MaskParams (32 byte) và ShapeParams (48 byte) khớp shader")
    func paramsLayout() {
        #expect(MemoryLayout<MaskParams>.stride == 32)
        #expect(MemoryLayout<ShapeParams>.stride == 48)
    }
}

@Suite("Hiệu ứng lớp vẽ ra hình (renderOffscreen)", .enabled(if: hasMetal))
struct LayerEffectsRenderTests {
    static let canvas = PixelSize(width: 200, height: 120)
    static let white = RGBA(red: 255, green: 255, blue: 255)

    @Test("Bo góc cắt góc, viền trắng trong mép, bóng tối dưới lớp, ngoài vùng giữ nền")
    func roundedBorderShadow() async throws {
        let clip = PixelRect(x: 40, y: 20, width: 120, height: 80)
        var layer = RenderLayer(
            kind: .slide, contentID: SceneKit.id(2), items: [.color(SceneKit.red, frame: PixelRect(size: Self.canvas))])
        layer.effects = LayerEffects(
            cornerRadius: 20, clip: clip, border: LayerBorder(width: 4, color: Self.white),
            shadow: LayerShadow(radius: 10, offset: 10, opacity: 1))
        let background = SceneKit.background(SceneKit.navy, canvas: Self.canvas)
        let scene = SceneKit.scene([background, layer], canvas: Self.canvas)
        let image = PixelImage(try await RenderEngine.renderOffscreen(scene, size: Self.canvas, at: 0))
        #expect(image.color(100, 60).isClose(to: SceneKit.red))
        #expect(image.color(100, 21).isClose(to: Self.white, tolerance: 10))
        #expect(!image.color(41, 21).isClose(to: SceneKit.red, tolerance: 60))
        #expect(image.color(10, 60).isClose(to: SceneKit.navy))
        let shadow = image.color(100, 105)
        #expect(Int(shadow.blue) < Int(SceneKit.navy.blue) - 20)
    }

    @Test("Lớp không có gì để vẽ: không vẽ viền, bóng trơ trọi")
    func emptyLayerNoOutline() async throws {
        var layer = RenderLayer(
            kind: .slide, contentID: SceneKit.id(2), items: [.color(.clear, frame: PixelRect(size: Self.canvas))])
        layer.effects = LayerEffects(
            cornerRadius: 20, clip: PixelRect(x: 40, y: 20, width: 120, height: 80),
            border: LayerBorder(width: 4, color: Self.white), shadow: LayerShadow(radius: 10, offset: 10, opacity: 1))
        let background = SceneKit.background(SceneKit.navy, canvas: Self.canvas)
        let scene = SceneKit.scene([background, layer], canvas: Self.canvas)
        let image = PixelImage(try await RenderEngine.renderOffscreen(scene, size: Self.canvas, at: 0))
        #expect(image.color(100, 21).isClose(to: SceneKit.navy))
        #expect(image.color(100, 105).isClose(to: SceneKit.navy))
    }

    @Test("Lớp không hiệu ứng: vẽ như cũ, phủ kín")
    func plainLayer() async throws {
        let layer = RenderLayer(
            kind: .slide, contentID: SceneKit.id(2), items: [.color(SceneKit.red, frame: PixelRect(size: Self.canvas))])
        let background = SceneKit.background(SceneKit.navy, canvas: Self.canvas)
        let scene = SceneKit.scene([background, layer], canvas: Self.canvas)
        let image = PixelImage(try await RenderEngine.renderOffscreen(scene, size: Self.canvas, at: 0))
        #expect(image.color(1, 1).isClose(to: SceneKit.red))
        #expect(image.color(100, 60).isClose(to: SceneKit.red))
    }
}
