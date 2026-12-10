import CoreGraphics
import CoreModel
import Foundation
@preconcurrency import Metal
import Testing
import os

@testable import RenderEngine

/// Sân khấu Zoom (TZ.11): đổi khung của chuyển động thành lệnh vẽ, và vẽ thật lên mặt dựng ngoài màn.
@Suite("Sân khấu Zoom")
struct StageSourceTests {
    private func visual(
        _ number: UInt32, _ rect: PixelRect, opacity: Double = 1, brightness: Double = 1, emphasis: Double = 0
    ) -> StageVisual {
        // Khởi tạo của StageVisual là nội bộ của lõi: lấy một khung thật rồi sửa trường.
        var state = StageState()
        state.update(roster: ZoomRoster(participants: [ZoomParticipant(id: number, displayName: "N")]), speaker: nil)
        let frame = StageLayoutSolver.solve(state, in: PixelRect(x: 0, y: 0, width: 1920, height: 1080))
        var visual = StageTransition(resting: frame).sample(at: .zero)[0]
        visual.rect = rect
        visual.opacity = opacity
        visual.brightness = brightness
        visual.emphasis = emphasis
        return visual
    }

    @Test("Khung lỗi số, cỡ không dương hay đã mờ hẳn thì bỏ qua; các khung còn lại giữ thứ tự vẽ")
    func skipsBrokenVisuals() {
        let good = PixelRect(x: 10, y: 10, width: 400, height: 225)
        let visuals = [
            visual(1, good),
            visual(2, PixelRect(x: .nan, y: 0, width: 10, height: 10)),
            visual(3, PixelRect(x: 0, y: 0, width: 0, height: 10)),
            visual(4, good, opacity: 0),
            visual(5, PixelRect(x: 0, y: 0, width: .infinity, height: 10)),
            visual(6, good, opacity: 0.5, brightness: .nan, emphasis: 3),
        ]
        let items = StageDrawPlan.items(visuals, style: .standard) { $0 == .participant(1) }
        #expect(items.map(\.id) == [.participant(1), .participant(6)])
        #expect(items[0].hasImage)
        #expect(!items[1].hasImage)
        #expect(items[1].brightness == 1)
        #expect(items[1].emphasis == 1)
        #expect(items[1].opacity == 0.5)
    }

    @Test("Bo góc theo cạnh ngắn của khung, có trần")
    func cornerRadius() {
        let small = StageDrawPlan.items([visual(1, PixelRect(x: 0, y: 0, width: 160, height: 90))], style: .standard) {
            _ in true
        }
        let large = StageDrawPlan.items([visual(1, PixelRect(x: 0, y: 0, width: 1600, height: 900))], style: .standard)
        {
            _ in true
        }
        #expect(abs(small[0].radius - 3.6) < 0.001)
        #expect(large[0].radius == StageStyle.standard.maxCorner)
    }

    // MARK: Vẽ thật trên GPU

    private static func solidTexture(device: any MTLDevice, bgra: (UInt8, UInt8, UInt8)) -> (any MTLTexture)? {
        let width = 64
        let height = 36
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for index in stride(from: 0, to: bytes.count, by: 4) {
            bytes[index] = bgra.0
            bytes[index + 1] = bgra.1
            bytes[index + 2] = bgra.2
        }
        texture.replace(
            region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
        return texture
    }

    /// Đọc texture riêng của GPU về bộ nhớ chung: BGRA từng điểm ảnh.
    private static func readBack(_ texture: any MTLTexture, device: any MTLDevice) -> [UInt8]? {
        let bytesPerRow = texture.width * 4
        guard let queue = device.makeCommandQueue(),
            let buffer = device.makeBuffer(length: bytesPerRow * texture.height, options: .storageModeShared),
            let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder()
        else { return nil }
        blit.copy(
            from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1), to: buffer,
            destinationOffset: 0, destinationBytesPerRow: bytesPerRow,
            destinationBytesPerImage: bytesPerRow * texture.height)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        let pointer = buffer.contents().bindMemory(to: UInt8.self, capacity: buffer.length)
        return Array(UnsafeBufferPointer(start: pointer, count: buffer.length))
    }

    /// Gọi `latestFrame()` như luồng dựng hình (đồng hồ tiến mỗi lần) tới khi có khung đã dựng xong.
    private static func firstFrame(
        _ source: StageSource, clock: OSAllocatedUnfairLock<Double>, after: Double = -.infinity
    ) -> InputFrame? {
        for _ in 0..<200 {
            clock.withLock { $0 += 0.02 }
            if let frame = source.latestFrame(), frame.timestamp > after { return frame }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return nil
    }

    @Test(
        "Một người có hình: khung hiện đúng màu ở giữa ô; người chưa có hình là ô chờ màu tối; ngoài ô trong suốt",
        .enabled(if: hasMetal))
    func drawsTilesAndPlaceholders() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let red = try #require(Self.solidTexture(device: device, bgra: (0, 0, 255)))
        let clock = OSAllocatedUnfairLock(initialState: 100.0)
        let source = try StageSource(
            width: 320, height: 180,
            frames: { id in id == .participant(1) ? InputFrame(texture: red, timestamp: 0, retain: nil) : nil },
            clock: { clock.withLock { $0 } })
        // Chưa có chuyển động: vẫn có khung (trong suốt), để lõi dựng hình không bỏ qua nguồn lúc dựng cảnh.
        let empty = try #require(Self.firstFrame(source, clock: clock))
        let emptyPixels = try #require(Self.readBack(empty.texture, device: device))
        #expect(emptyPixels.allSatisfy { $0 == 0 }, "Sân khấu trống: trong suốt, lớp dưới lộ ra")

        var state = StageState()
        state.update(
            roster: ZoomRoster(participants: [
                ZoomParticipant(id: 1, displayName: "Một"), ZoomParticipant(id: 2, displayName: "Hai"),
            ]), speaker: nil)
        let frame = StageLayoutSolver.solve(state, in: PixelRect(x: 0, y: 0, width: 320, height: 180))
        source.setTransition(StageTransition(resting: frame))
        let first = try #require(frame.targets.first { $0.id == .participant(1) })
        let second = try #require(frame.targets.first { $0.id == .participant(2) })

        let output = try #require(Self.firstFrame(source, clock: clock, after: clock.withLock { $0 } + 0.02))
        #expect(output.texture.width == 320)
        let pixels = try #require(Self.readBack(output.texture, device: device))
        func pixel(_ x: Double, _ y: Double) -> [UInt8] {
            let index = (Int(y) * 320 + Int(x)) * 4
            return Array(pixels[index..<index + 4])
        }
        let inFirst = pixel(first.rect.x + first.rect.width / 2, first.rect.y + first.rect.height / 2)
        #expect(inFirst[2] > 240 && inFirst[1] < 15 && inFirst[0] < 15 && inFirst[3] > 240)
        let inSecond = pixel(second.rect.x + second.rect.width / 2, second.rect.y + second.rect.height / 2)
        #expect(inSecond[3] > 240 && inSecond[0] < 80 && inSecond[2] < 80, "Ô chờ màu tối, đục")
        #expect(pixel(1, 1)[3] == 0, "Ngoài ô: trong suốt")
    }

    @Test("Nguồn hình không có khung hay chuyển động bị bỏ: không treo, không vỡ", .enabled(if: hasMetal))
    func survivesMissingFrames() throws {
        let clock = OSAllocatedUnfairLock(initialState: 5.0)
        let source = try StageSource(width: 64, height: 36, frames: { _ in nil }, clock: { clock.withLock { $0 } })
        var state = StageState()
        state.update(roster: ZoomRoster(participants: [ZoomParticipant(id: 7, displayName: "Bảy")]), speaker: 7)
        source.setTransition(
            StageTransition(resting: StageLayoutSolver.solve(state, in: PixelRect(x: 0, y: 0, width: 64, height: 36))))
        #expect(Self.firstFrame(source, clock: clock) != nil)
        source.setTransition(nil)
        #expect(Self.firstFrame(source, clock: clock) != nil, "Bỏ chuyển động: vẫn trả khung (trong suốt)")
    }
}
