import CoreModel
import Metal
import MetalPerformanceShaders
import Testing

@testable import RenderEngine

@Suite("Hiệu ứng lớp: bo góc, viền, bóng (TB.3)")
struct LayerEffectsLayoutTests {
    @Test("Bố cục MaskParams (48 byte) và ShapeParams (48 byte) khớp shader")
    func paramsLayout() {
        #expect(MemoryLayout<MaskParams>.stride == 48)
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

    @Test("Làm tối và bỏ màu: độ sáng âm nhân tỉ lệ, bão hoà 0 thành xám; ngoài vùng giữ nền")
    func colorAdjust() async throws {
        let clip = PixelRect(x: 40, y: 20, width: 120, height: 80)
        var dark = RenderLayer(
            kind: .slide, contentID: SceneKit.id(2), items: [.color(SceneKit.red, frame: PixelRect(size: Self.canvas))])
        dark.effects = LayerEffects(colorAdjust: ColorAdjust(brightness: -0.5), clip: clip)
        let background = SceneKit.background(SceneKit.navy, canvas: Self.canvas)
        var image = PixelImage(
            try await RenderEngine.renderOffscreen(
                SceneKit.scene([background, dark], canvas: Self.canvas), size: Self.canvas, at: 0))
        let darkened = image.color(100, 60)
        #expect(abs(Int(darkened.red) - Int(SceneKit.red.red) / 2) <= 6)
        #expect(image.color(10, 60).isClose(to: SceneKit.navy))
        var gray = dark
        gray.effects = LayerEffects(colorAdjust: ColorAdjust(saturation: 0), clip: clip)
        image = PixelImage(
            try await RenderEngine.renderOffscreen(
                SceneKit.scene([background, gray], canvas: Self.canvas), size: Self.canvas, at: 0))
        let pixel = image.color(100, 60)
        #expect(abs(Int(pixel.red) - Int(pixel.green)) <= 3)
        #expect(abs(Int(pixel.green) - Int(pixel.blue)) <= 3)
    }

    @Test("Hai lớp cùng loại mang mã vùng khác nhau: vẽ cả hai, lớp sau đè lớp trước")
    func sameKindDistinctKeys() async throws {
        let full = RenderLayer(
            kind: .background, contentID: SceneKit.id(3),
            items: [.color(SceneKit.red, frame: PixelRect(size: Self.canvas))], key: SceneKit.id(30))
        let corner = RenderLayer(
            kind: .background, contentID: SceneKit.id(4),
            items: [.color(Self.white, frame: PixelRect(x: 120, y: 60, width: 60, height: 40))], key: SceneKit.id(31))
        let scene = SceneKit.scene([full, corner], canvas: Self.canvas)
        let image = PixelImage(try await RenderEngine.renderOffscreen(scene, size: Self.canvas, at: 0))
        #expect(image.color(20, 20).isClose(to: SceneKit.red))
        #expect(image.color(150, 80).isClose(to: Self.white))
    }

    @Test("Làm mờ ở độ phân giải giảm: mép đỏ trắng hoà vào nhau, xa mép giữ màu, ngoài vùng giữ nền")
    func blurredLayer() async throws {
        guard let device = MTLCreateSystemDefaultDevice(), MPSSupportsMTLDevice(device) else { return }
        let clip = PixelRect(x: 20, y: 10, width: 160, height: 100)
        var layer = RenderLayer(
            kind: .slide, contentID: SceneKit.id(2),
            items: [
                .color(SceneKit.red, frame: PixelRect(x: 0, y: 0, width: 100, height: 120)),
                .color(Self.white, frame: PixelRect(x: 100, y: 0, width: 100, height: 120)),
            ])
        layer.effects = LayerEffects(blurRadius: 12, clip: clip)
        let background = SceneKit.background(SceneKit.navy, canvas: Self.canvas)
        let scene = SceneKit.scene([background, layer], canvas: Self.canvas)
        let image = PixelImage(try await RenderEngine.renderOffscreen(scene, size: Self.canvas, at: 0))
        let edge = image.color(100, 60)
        #expect(Int(edge.green) > 40 && Int(edge.green) < 215)
        #expect(image.color(40, 60).isClose(to: SceneKit.red, tolerance: 40))
        #expect(image.color(160, 60).isClose(to: Self.white, tolerance: 40))
        #expect(image.color(5, 60).isClose(to: SceneKit.navy))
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
