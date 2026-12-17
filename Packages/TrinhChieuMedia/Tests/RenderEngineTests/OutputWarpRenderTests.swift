import CoreGraphics
import CoreModel
import Foundation
import Metal
import Testing

@testable import RenderEngine

/// Lượt kéo góc và mặt nạ đầu ra (N8.2): chỉ chạy khi có kéo góc; chiếu đúng phối cảnh; che mép, ô che đúng chỗ.
@Suite("Kéo góc vẽ ra hình", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct OutputWarpRenderTests {
    private static let size = 16

    /// Texture `size`x`size` một màu trắng đục.
    private static func white(_ device: any MTLDevice) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        descriptor.usage = [.shaderRead]
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        texture.replace(
            region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: &bytes, bytesPerRow: size * 4)
        return texture
    }

    /// Độ sáng (kênh đỏ) từng điểm ảnh sau lượt kéo góc, theo hàng.
    private static func render(_ warp: OutputWarp) throws -> [[UInt8]] {
        let gpu = try GPUContext()
        let compositor = try Compositor(gpu: gpu, pixelFormat: .bgra8Unorm)
        let params = try #require(WarpParams(warp))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = .shared
        let target = try #require(gpu.device.makeTexture(descriptor: descriptor))
        let buffer = try #require(gpu.commandQueue.makeCommandBuffer())
        compositor.encodeWarp(into: buffer, from: try white(gpu.device), to: target, params: params)
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        target.getBytes(&bytes, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        return (0..<size).map { y in (0..<size).map { x in bytes[(y * size + x) * 4 + 2] } }
    }

    @Test("Bố cục WarpParams 208 byte; tắt hay bốn góc mặc định thì không có lượt vẽ thêm")
    func layoutAndIdentity() {
        #expect(MemoryLayout<WarpParams>.stride == 208)
        #expect(MemoryLayout<WarpParams>.offset(of: \WarpParams.blocks) == 80)
        #expect(WarpParams(.identity) == nil)
        #expect(
            WarpParams(OutputWarp(enabled: false, edgeMask: EdgeInsets(top: 0.1, right: 0, bottom: 0, left: 0))) == nil)
        #expect(WarpParams(OutputWarp(enabled: true)) == nil)
        #expect(
            WarpParams(OutputWarp(enabled: true, edgeMask: EdgeInsets(top: 0.1, right: 0, bottom: 0, left: 0))) != nil)
    }

    @Test("Thu bốn góc vào giữa: ngoài tứ giác đen, trong tứ giác hiện hình")
    func shrink() throws {
        let corners = OutputWarp.Corners(
            topLeft: .init(0.25, 0.25), topRight: .init(0.75, 0.25), bottomRight: .init(0.75, 0.75),
            bottomLeft: .init(0.25, 0.75))
        let image = try Self.render(OutputWarp(enabled: true, corners: corners))
        #expect(image[0][0] == 0)
        #expect(image[15][15] == 0)
        #expect(image[8][8] > 200)
        #expect(image[2][8] == 0)
    }

    @Test("Che mép trái 50% và một ô che góc dưới phải")
    func masks() throws {
        let warp = OutputWarp(
            enabled: true, edgeMask: EdgeInsets(top: 0, right: 0, bottom: 0, left: 0.5),
            blocks: [UnitRect(x: 0.75, y: 0.75, width: 0.25, height: 0.25)])
        let image = try Self.render(warp)
        #expect(image[8][2] == 0)
        #expect(image[4][12] > 200)
        #expect(image[14][14] == 0)
    }
}

extension WarpParams: Equatable {
    static func == (lhs: WarpParams, rhs: WarpParams) -> Bool {
        lhs.h0 == rhs.h0 && lhs.h1 == rhs.h1 && lhs.h2 == rhs.h2 && lhs.edges == rhs.edges
            && lhs.feather == rhs.feather && lhs.blockCount == rhs.blockCount
    }
}
