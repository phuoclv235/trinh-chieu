import CoreGraphics
import CoreModel
import Foundation
import Metal
import Testing

@testable import RenderEngine

/// Bộ vẽ Sân khấu Zoom (TZ.8 + TZ.12 đợt 1b): phụ trợ không cần GPU.
@Suite("Bộ vẽ Sân khấu: phụ trợ")
struct StageRendererHelperTests {
    @Test("Tên gọn: bỏ khoảng trắng, quá 28 ký tự thì cắt và thêm dấu …")
    func shortensNames() {
        #expect(StageRenderer.shortened("  Mục sư Hùng  ") == "Mục sư Hùng")
        let long = String(repeating: "Ă", count: 40)
        let short = StageRenderer.shortened(long)
        #expect(short.count == StageRenderer.maxNameLength)
        #expect(short.hasSuffix("…"))
        #expect(StageRenderer.shortened("   ").isEmpty)
    }

    @Test("Cỡ chữ theo bậc 2 điểm ảnh, kẹp trong khoảng")
    func bucketsFontSizes() {
        #expect(StageRenderer.bucket(21.2, range: 14...30) == 22)
        #expect(StageRenderer.bucket(3, range: 14...30) == 14)
        #expect(StageRenderer.bucket(99, range: 14...30) == 30)
        #expect(StageRenderer.bucket(.nan, range: 14...30) == 14)
    }

    @Test("Ô tên đủ chứa cả dòng chữ: lề hai đầu cộng chiều cao dòng thật")
    func boxHoldsWholeLine() {
        // Phông hệ thống cao khoảng 1,19 lần cỡ chữ; trước đây ô chỉ chừa 1,15 lần nên tên mất ở cỡ 16 trở lên.
        for size in stride(from: 14, through: 48, by: 2) {
            let padding = (Double(size) * TextRasterizer.paddingRatio).rounded(.up)
            let line = Double(size) * 1.193
            let box = StageRenderer.boxHeight(lineHeight: line, padding: padding)
            #expect(box - padding * 2 >= line, "cỡ \(size)")
        }
        #expect(StageRenderer.boxHeight(lineHeight: .nan, padding: 5) == 11)
    }

    @Test(
        "Tên người dự luôn có chữ, kể cả khi ô thấp hơn dòng chữ (tên có dấu, chữ Hán, emoji)",
        arguments: ["Anh Minh", "Nguyễn Thị Ẩn", "王小明", "Pastor John 🙏"])
    func rasterizesNameInTightBox(_ name: String) {
        for size in [16, 22, 30] {
            // Cách tính ô cũ (1,15 lần cỡ chữ): Core Text bỏ cả dòng, ảnh trống.
            let padding = (Double(size) * TextRasterizer.paddingRatio).rounded(.up)
            let height = Int((Double(size) * 1.15 + padding * 2).rounded(.up))
            let bitmap = TextRasterizer.rasterize(
                name, style: TextStyle(fontSize: CGFloat(size), lineHeightMultiple: 1), width: 600, height: height,
                scale: 1)
            #expect(bitmap.inkRows() != nil, "\(name) cỡ \(size) phải có chữ")
        }
    }

    @Test("Vùng cắt: giao với texture; rỗng hay không hữu hạn thì không vẽ")
    func scissor() throws {
        let size = CGSize(width: 1920, height: 1080)
        let main = try #require(StageRenderer.scissor(PixelRect(x: 0, y: 0, width: 1920, height: 900), in: size))
        #expect(main.x == 0 && main.y == 0 && main.width == 1920 && main.height == 900)
        let spill = try #require(StageRenderer.scissor(PixelRect(x: -50, y: 800, width: 3000, height: 900), in: size))
        #expect(spill.x == 0 && spill.y == 800 && spill.width == 1920 && spill.height == 280)
        #expect(StageRenderer.scissor(PixelRect(x: 0, y: 0, width: 0, height: 10), in: size) == nil)
        #expect(StageRenderer.scissor(PixelRect(x: .infinity, y: 0, width: 10, height: 10), in: size) == nil)
    }
}

/// Bộ vẽ Sân khấu vẽ ra hình thật: đúng chiều, thẻ tên khi chưa có hình, không vẽ vào phần khuất.
@Suite("Bộ vẽ Sân khấu: vẽ ra hình", .enabled(if: hasMetal))
struct StageRendererRenderTests {
    static let width = 400
    static let height = 300
    /// Vùng xem chính: 250 điểm ảnh trên; 50 điểm ảnh dưới là phần khuất.
    static let area = PixelRect(x: 0, y: 0, width: 400, height: 250)

    @Test("Hai người: hình đúng chiều (trên đỏ, dưới xanh), người chưa có hình là thẻ, phần khuất trống")
    func rendersTiles() throws {
        let gpu = try GPUContext()
        let renderer = try StageRenderer(gpu: gpu)
        var state = StageState(rowsNoVideo: false)
        let roster = ZoomRoster(participants: [
            ZoomParticipant(id: 1, displayName: "Anh Minh", hasVideo: true),
            ZoomParticipant(id: 2, displayName: "Chị Lan", hasVideo: false),
        ])
        state.update(roster: roster, speaker: nil)
        let frame = StageLayoutSolver.solve(state, in: Self.area)
        let visuals = StageTransition(resting: frame).sample(at: .zero)
        #expect(visuals.count == 2)
        let video = try #require(Self.twoTone(device: gpu.device))
        let tiles = visuals.map { visual in
            StageRenderer.Tile(
                visual: visual,
                frame: visual.id == .participant(1)
                    ? InputFrame(texture: video, timestamp: 0, retain: nil) : nil,
                name: visual.id == .participant(1) ? "Anh Minh" : "Chị Lan")
        }
        let target = try #require(Self.target(device: gpu.device))
        let buffer = try #require(gpu.commandQueue.makeCommandBuffer())
        renderer.encode(tiles, into: target, clip: Self.area, commandBuffer: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        #expect(buffer.status == .completed)
        let pixels = Self.read(target)

        let first = try #require(visuals.first { $0.id == .participant(1) })
        let midX = Int(first.rect.x + first.rect.width / 2)
        let top = Self.pixel(pixels, midX, Int(first.rect.y + first.rect.height * 0.2))
        let bottom = Self.pixel(pixels, midX, Int(first.rect.y + first.rect.height * 0.8))
        #expect(top.red > 200 && top.blue < 60, "nửa trên của hình phải đỏ: \(top)")
        #expect(bottom.blue > 200 && bottom.red < 60, "nửa dưới của hình phải xanh: \(bottom)")

        let second = try #require(visuals.first { $0.id == .participant(2) })
        let card = Self.pixel(
            pixels, Int(second.rect.x + second.rect.width * 0.12), Int(second.rect.y + second.rect.height * 0.15))
        #expect(card.alpha > 240, "thẻ tên phải kín: \(card)")
        #expect(card.red < 60 && card.blue < 60, "thẻ tên tối: \(card)")

        for x in stride(from: 0, to: Self.width, by: 20) {
            #expect(Self.pixel(pixels, x, 280).alpha == 0, "phần khuất phải trống")
        }
    }

    @Test("Khung trong suốt hẳn hay rỗng thì bỏ qua, không lỗi")
    func skipsInvisibleTiles() throws {
        let gpu = try GPUContext()
        let renderer = try StageRenderer(gpu: gpu)
        let target = try #require(Self.target(device: gpu.device))
        let buffer = try #require(gpu.commandQueue.makeCommandBuffer())
        renderer.encode([], into: target, clip: Self.area, commandBuffer: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        #expect(buffer.status == .completed)
        let pixels = Self.read(target)
        #expect(Self.pixel(pixels, 200, 100).alpha == 0)
    }

    // MARK: Phụ trợ

    struct Pixel: CustomStringConvertible {
        var red: UInt8
        var green: UInt8
        var blue: UInt8
        var alpha: UInt8

        var description: String { "(\(red), \(green), \(blue), \(alpha))" }
    }

    static func target(device: any MTLDevice) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        return device.makeTexture(descriptor: descriptor)
    }

    /// Texture 64 × 64: nửa trên đỏ, nửa dưới xanh dương (hàng 0 là hàng trên cùng).
    static func twoTone(device: any MTLDevice) -> (any MTLTexture)? {
        let size = 64
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let index = (y * size + x) * 4
                let isTop = y < size / 2
                bytes[index] = isTop ? 0 : 255  // B
                bytes[index + 1] = 0  // G
                bytes[index + 2] = isTop ? 255 : 0  // R
            }
        }
        bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: base, bytesPerRow: size * 4)
        }
        return texture
    }

    static func read(_ texture: any MTLTexture) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            texture.getBytes(
                base, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return bytes
    }

    static func pixel(_ bytes: [UInt8], _ x: Int, _ y: Int) -> Pixel {
        let index = (y * width + x) * 4
        return Pixel(red: bytes[index + 2], green: bytes[index + 1], blue: bytes[index], alpha: bytes[index + 3])
    }
}
