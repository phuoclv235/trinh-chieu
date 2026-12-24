import CoreGraphics
import CoreModel
import Foundation
import Metal
import Testing

@testable import RenderEngine

/// Khoá màu trong bộ trộn (TV.7 PR 2): shader `source_chroma_fragment` khớp bản tham chiếu `ChromaKey.apply` của lõi.
@Suite("Khoá màu vẽ ra hình", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct ChromaKeyRenderTests {
    private static func texture(_ device: any MTLDevice, _ colors: [RGBA]) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: colors.count, height: 1, mipmapped: false)
        descriptor.usage = [.shaderRead]
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        var bytes = colors.flatMap { [$0.blue, $0.green, $0.red, UInt8(255)] }
        texture.replace(
            region: MTLRegionMake2D(0, 0, colors.count, 1), mipmapLevel: 0, withBytes: &bytes,
            bytesPerRow: colors.count * 4)
        return texture
    }

    /// Vẽ từng màu qua ``Compositor/drawChroma`` lên đích trong suốt, đọc lại alpha (màu đã nhân sẵn alpha).
    private static func render(_ colors: [RGBA], key: ChromaKey) throws -> [RGBA] {
        let gpu = try GPUContext()
        let compositor = try Compositor(gpu: gpu, pixelFormat: .bgra8Unorm)
        let source = try texture(gpu.device, colors)
        let width = colors.count
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: 1, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let target = try #require(gpu.device.makeTexture(descriptor: descriptor))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        let buffer = try #require(gpu.commandQueue.makeCommandBuffer())
        let encoder = try #require(buffer.makeRenderCommandEncoder(descriptor: pass))
        let size = CGSize(width: width, height: 1)
        let drew = compositor.drawChroma(
            encoder, texture: source, matrix: .identity, rotate180: false, chroma: key.parameters,
            rect: CGRect(origin: .zero, size: size), targetSize: size, mask: nil)
        #expect(drew)
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0)
        return (0..<width).map {
            RGBA(red: bytes[$0 * 4 + 2], green: bytes[$0 * 4 + 1], blue: bytes[$0 * 4], alpha: bytes[$0 * 4 + 3])
        }
    }

    @Test("Bố cục ChromaParams 32 byte; viền mềm không bằng 0; kênh trội kẹp 0...2")
    func layout() {
        #expect(MemoryLayout<ChromaParams>.stride == 32)
        var raw = ChromaKey(smoothness: 0).parameters
        raw.dominantChannel = 9
        let params = ChromaParams(raw)
        #expect(params.upper > params.lower && params.dominant == 2)
    }

    @Test("GPU khớp lõi: alpha của phông, da, trắng, đen, xanh nhạt sai số 3/255")
    func matchesCore() throws {
        let key = ChromaKey()
        let colors = [
            ChromaKey.green, RGBA(red: 222, green: 171, blue: 140), .white, .black,
            RGBA(red: 153, green: 230, blue: 153),
            RGBA(red: 26, green: 153, blue: 64),
        ]
        let out = try Self.render(colors, key: key)
        for (color, pixel) in zip(colors, out) {
            let expected = key.apply(
                red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255
            ).alpha
            #expect(abs(Int(pixel.alpha) - Int((expected * 255).rounded())) <= 3, "\(color.hexString)")
        }
        #expect(out[0].alpha <= 5)
        #expect(out[1].alpha >= 250)
    }

    @Test("Hub gắn khoá màu theo danh sách nguồn; tắt khoá thì bỏ")
    func hubAttachesChroma() throws {
        let gpu = try GPUContext()
        let hub = InputFrameHub()
        let id = InputSourceID("camera-chroma")
        let texture = try Self.texture(gpu.device, [RGBA(red: 1, green: 2, blue: 3)])
        hub.register(KeyedSource(id: id, frame: InputFrame(texture: texture, timestamp: 0, retain: nil)))
        #expect(hub.latestTexture(for: id, consumer: .program)?.chroma == nil)
        var source = InputSource(
            id: id, name: "Bục giảng", kind: .application(bundleID: "test.app"), chromaKey: ChromaKey())
        hub.setAdjusts(from: [source])
        #expect(hub.latestTexture(for: id, consumer: .program)?.chroma == ChromaKey().parameters)
        source.chromaKey?.enabled = false
        hub.setAdjusts(from: [source])
        #expect(hub.latestTexture(for: id, consumer: .program)?.chroma == nil)
        hub.setChroma(ChromaKey(color: ChromaKey.blue), for: id)
        #expect(hub.latestTexture(for: id, consumer: .program)?.chroma?.dominantChannel == 2)
    }
}

private final class KeyedSource: InputFrameSource, @unchecked Sendable {
    let id: InputSourceID
    let frame: InputFrame
    init(id: InputSourceID, frame: InputFrame) {
        self.id = id
        self.frame = frame
    }
    func latestFrame() -> InputFrame? { frame }
}
