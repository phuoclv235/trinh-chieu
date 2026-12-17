import CoreGraphics
import CoreModel
import Foundation
import Metal
import Testing

@testable import RenderEngine

/// Chỉnh hình nguồn trong bộ trộn (N3a.2): ma trận màu và xoay 180 độ trong cùng một lượt vẽ.
@Suite("Chỉnh hình nguồn vẽ ra hình", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct SourceAdjustRenderTests {
    /// Texture `width`x1 BGRA, mỗi điểm ảnh một màu (r, g, b, 255).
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

    /// Vẽ `source` qua ``Compositor/drawSource`` vào đích `width`x1, đọc lại màu từng điểm ảnh.
    private static func render(_ source: any MTLTexture, adjust: SourceAdjust, width: Int) throws -> [RGBA] {
        let gpu = try GPUContext()
        let compositor = try Compositor(gpu: gpu, pixelFormat: .bgra8Unorm)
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
        compositor.drawSource(
            encoder, texture: source, adjust: adjust, matte: nil, rect: CGRect(origin: .zero, size: size),
            targetSize: size, mask: nil)
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0)
        return (0..<width).map { RGBA(red: bytes[$0 * 4 + 2], green: bytes[$0 * 4 + 1], blue: bytes[$0 * 4]) }
    }

    @Test("Bố cục SourceParams 48 byte; ma trận đơn vị cho ba hàng đơn vị")
    func layout() {
        #expect(MemoryLayout<SourceParams>.stride == 48)
        let identity = SourceParams(.identity)
        #expect(identity.r0 == SIMD4(1, 0, 0, 0))
        #expect(identity.r1 == SIMD4(0, 1, 0, 0))
        #expect(identity.r2 == SIMD4(0, 0, 1, 0))
        // Mảng thiếu số: lấy phần còn lại của ma trận đơn vị, không sập.
        var short = ColorMatrix3x4.identity
        short.values = [2]
        #expect(SourceParams(short).r2 == SIMD4(0, 0, 1, 0))
    }

    @Test("Xoay 180 độ đảo vùng uv cả hai chiều")
    func rotatedUV() {
        #expect(Compositor.rotated180(SIMD4(0, 0, 1, 1)) == SIMD4(1, 1, -1, -1))
        #expect(Compositor.rotated180(SIMD4(0.25, 0, 0.5, 1)) == SIMD4(0.75, 1, -0.5, -1))
    }

    @Test("Xoay 180 độ: trái thành phải, màu giữ nguyên")
    func rotate180() throws {
        let gpu = try GPUContext()
        let red = RGBA(red: 255, green: 0, blue: 0)
        let blue = RGBA(red: 0, green: 0, blue: 255)
        let source = try Self.texture(gpu.device, [red, red, blue, blue])
        let out = try Self.render(source, adjust: SourceAdjust(rotate180: true), width: 4)
        #expect(out[0] == blue)
        #expect(out[3] == red)
    }

    @Test("Ấm hơn: xám thành ngả vàng cam (đỏ > xanh dương); lạnh hơn thì ngược lại")
    func temperature() throws {
        let gpu = try GPUContext()
        let gray = RGBA(red: 128, green: 128, blue: 128)
        let source = try Self.texture(gpu.device, [gray, gray])
        let warm = try Self.render(source, adjust: SourceAdjust(temperature: 1), width: 2)[0]
        let cool = try Self.render(source, adjust: SourceAdjust(temperature: -1), width: 2)[0]
        #expect(Int(warm.red) > Int(warm.blue) + 20)
        #expect(Int(cool.blue) > Int(cool.red) + 20)
    }

    @Test("Ma trận khớp phép tính lõi: màu ra của GPU bằng colorMatrix áp trên CPU, sai số 2/255")
    func matchesCoreMatrix() throws {
        let gpu = try GPUContext()
        let skin = RGBA(red: 224, green: 172, blue: 140)
        let adjust = SourceAdjust(brightness: 0.1, contrast: 1.2, saturation: 0.8, temperature: 0.3, tint: -0.2)
        let source = try Self.texture(gpu.device, [skin, skin])
        let out = try Self.render(source, adjust: adjust, width: 2)[0]
        let v = adjust.colorMatrix.values
        let input = [Double(skin.red), Double(skin.green), Double(skin.blue)].map { $0 / 255 }
        func channel(_ row: Int) -> Int {
            let value = v[row * 4] * input[0] + v[row * 4 + 1] * input[1] + v[row * 4 + 2] * input[2] + v[row * 4 + 3]
            return Int((min(max(value, 0), 1) * 255).rounded())
        }
        #expect(abs(Int(out.red) - channel(0)) <= 2)
        #expect(abs(Int(out.green) - channel(1)) <= 2)
        #expect(abs(Int(out.blue) - channel(2)) <= 2)
    }

    @Test("Hub gắn chỉnh hình theo mã nguồn; không chỉnh gì thì để nil")
    func hubAttachesAdjust() throws {
        let gpu = try GPUContext()
        let hub = InputFrameHub()
        let id = InputSourceID("camera-test")
        let texture = try Self.texture(gpu.device, [RGBA(red: 1, green: 2, blue: 3)])
        hub.register(FixedSource(id: id, frame: InputFrame(texture: texture, timestamp: 0, retain: nil)))
        #expect(hub.latestTexture(for: id, consumer: .program)?.adjust == nil)
        hub.setAdjust(SourceAdjust(temperature: 0.5), for: id)
        #expect(hub.latestTexture(for: id, consumer: .program)?.adjust?.temperature == 0.5)
        hub.setAdjust(.none, for: id)
        #expect(hub.latestTexture(for: id, consumer: .program)?.adjust == nil)
        // Thay cả bảng theo danh sách nguồn: nguồn không có trong danh sách thì về nguyên khung.
        let source = InputSource(
            id: id, name: "Cửa sổ", kind: .application(bundleID: "test.app"), adjust: SourceAdjust(rotate180: true))
        hub.setAdjusts(from: [source])
        #expect(hub.latestTexture(for: id, consumer: .program)?.adjust?.rotate180 == true)
        hub.setAdjusts(from: [])
        #expect(hub.latestTexture(for: id, consumer: .program)?.adjust == nil)
    }
}

private final class FixedSource: InputFrameSource, @unchecked Sendable {
    let id: InputSourceID
    let frame: InputFrame
    init(id: InputSourceID, frame: InputFrame) {
        self.id = id
        self.frame = frame
    }
    func latestFrame() -> InputFrame? { frame }
}
