import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Metal
import Testing

@testable import RenderEngine

/// Nền trong suốt của Hình chia sẻ (TX.1 PR 2): đầu ra bề mặt lọc lớp theo Kiểu nền và xoá khung bằng alpha 0;
/// đệm là BGRA alpha nhân sẵn; Kiểu nền "Như màn chiếu" vẽ y như trước.
@Suite("Hình chia sẻ: nền trong suốt", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct SharedOutputFillRenderTests {
    private let size = PixelSize(width: 640, height: 360)

    /// Bên nhận giả. Chỉ giữ vài đệm gần nhất như bên nhận thật (camera ảo, bộ ghi): giữ mọi đệm thì pool chạm
    /// ``SurfaceLoop/bufferLimit`` và vòng bỏ nhịp, test đợi cảnh mới mãi (CI-58). `keep` là `nil` thì giữ hết.
    private final class Frames: @unchecked Sendable {
        private let lock = NSLock()
        private let keep: Int?
        private var buffers: [CVPixelBuffer] = []
        private var total = 0

        init(keep: Int? = 3) {
            self.keep = keep
        }

        func add(_ buffer: CVPixelBuffer) {
            lock.withLock {
                total += 1
                buffers.append(buffer)
                if let keep, buffers.count > keep { buffers.removeFirst(buffers.count - keep) }
            }
        }
        /// Số khung đã nhận từ đầu.
        var count: Int { lock.withLock { total } }
        var last: CVPixelBuffer? { lock.withLock { buffers.last } }
        /// Các đệm đang giữ, cũ trước.
        var all: [CVPixelBuffer] { lock.withLock { buffers } }
        /// Số đệm khác nhau đang giữ.
        var distinct: Int { lock.withLock { Set(buffers.map(ObjectIdentifier.init)).count } }
        /// Nhả mọi đệm đang giữ (bên nhận hết nghẽn).
        func releaseAll() { lock.withLock { buffers.removeAll() } }
    }

    private func makeLoop(
        _ mailbox: SceneMailbox<RenderScene>, fill: SharedOutputFill, frames: Frames
    ) throws -> SurfaceLoop {
        let gpu = try GPUContext()
        return try SurfaceLoop(
            label: "chia-se", role: .program, pixelSize: size, frameRate: 30, gpu: gpu,
            pipelines: Compositor(gpu: gpu),
            cache: TextureCache(device: gpu.device, mediaLocator: NoMediaLocator()), video: StillVideoProvider.empty,
            inputs: NoInputFrames(), mailbox: mailbox, fill: fill, onFrame: { buffer, _ in frames.add(buffer) })
    }

    /// Đọc cả đệm thành mảng điểm ảnh RGBA (đã nhân sẵn, đúng như trong đệm).
    private func pixels(_ buffer: CVPixelBuffer) -> [RGBA] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return [] }
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        var result: [RGBA] = []
        result.reserveCapacity(width * height)
        for y in 0..<height {
            let line = base.advanced(by: y * row).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width {
                let p = line.advanced(by: x * 4)
                result.append(RGBA(red: p[2], green: p[1], blue: p[0], alpha: p[3]))
            }
        }
        return result
    }

    private func pixel(_ buffer: CVPixelBuffer, _ x: Int, _ y: Int) -> RGBA {
        pixels(buffer)[y * CVPixelBufferGetWidth(buffer) + x]
    }

    private func wait(until condition: () -> Bool, timeout: Double = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Nền đỏ phủ kín, mảng trắng 50% ở giữa (lớp Trang chiếu), clip xanh ở góc trái trên.
    private func scene() -> RenderScene {
        let box = RenderLayer(
            kind: .slide, contentID: SceneKit.id(2),
            items: [
                .color(
                    RGBA(red: 255, green: 255, blue: 255, alpha: 128),
                    frame: PixelRect(x: 640, y: 360, width: 640, height: 360))
            ])
        let clip = RenderLayer(
            kind: .clip, contentID: SceneKit.id(3),
            items: [.color(SceneKit.blue, frame: PixelRect(x: 0, y: 0, width: 320, height: 180))])
        return SceneKit.scene([SceneKit.background(SceneKit.red), box, clip])
    }

    private func render(_ scene: RenderScene?, fill: SharedOutputFill) async throws -> CVPixelBuffer {
        let mailbox = SceneMailbox<RenderScene>()
        if let scene { _ = mailbox.post(scene) }
        let frames = Frames()
        let loop = try makeLoop(mailbox, fill: fill, frames: frames)
        loop.setActive(true)
        await wait { frames.count >= 3 }
        loop.stop()
        return try #require(frames.last)
    }

    @Test("Chỉ chữ và lớp phủ: bỏ nền và clip, góc trống alpha 0, mảng 50% nhân sẵn đúng")
    func textAndOverlays() async throws {
        let buffer = try await render(scene(), fill: .textAndOverlays)
        #expect(pixel(buffer, 5, 5).alpha == 0)
        #expect(pixel(buffer, 634, 354).alpha == 0)
        let middle = pixel(buffer, 320, 180)
        #expect(abs(Int(middle.alpha) - 128) <= 3)
        #expect(abs(Int(middle.red) - 128) <= 3 && abs(Int(middle.green) - 128) <= 3)
        #expect(pixels(buffer).allSatisfy { $0.red <= $0.alpha && $0.green <= $0.alpha && $0.blue <= $0.alpha })
    }

    @Test("Bỏ nền: giữ clip, bỏ nền đỏ")
    func noBackground() async throws {
        let buffer = try await render(scene(), fill: .noBackground)
        #expect(pixel(buffer, 5, 5).isClose(to: SceneKit.blue))
        #expect(pixel(buffer, 634, 354).alpha == 0)
    }

    @Test("Như màn chiếu: nền đục như đường cũ")
    func asOutput() async throws {
        let buffer = try await render(scene(), fill: .asOutput)
        #expect(pixel(buffer, 634, 354).isClose(to: SceneKit.red))
        #expect(pixel(buffer, 5, 5).isClose(to: SceneKit.blue))
        #expect(pixels(buffer).allSatisfy { $0.alpha == 255 })
    }

    @Test("Chưa có cảnh: kiểu trong suốt ra khung trong suốt, kiểu thường ra đen")
    func noScene() async throws {
        let clear = try await render(nil, fill: .textAndOverlays)
        #expect(pixel(clear, 320, 180).alpha == 0)
        let black = try await render(nil, fill: .asOutput)
        #expect(pixel(black, 320, 180).isClose(to: .black))
    }

    @Test("Chữ trên nền trong suốt: mép chữ không có viền đen (màu không vượt alpha), có điểm đục ở thân chữ")
    func textEdges() async throws {
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(SceneKit.scene([SceneKit.background(SceneKit.red), SceneKit.text("Hội Thánh")]))
        let frames = Frames()
        let loop = try makeLoop(mailbox, fill: .textAndOverlays, frames: frames)
        loop.setActive(true)
        await wait { frames.last.map { pixels($0).contains { $0.alpha == 255 } } ?? false }
        loop.stop()
        let all = pixels(try #require(frames.last))
        #expect(all.contains { $0.alpha == 255 })
        #expect(all.contains { $0.alpha == 0 })
        #expect(all.allSatisfy { $0.red <= $0.alpha && $0.green <= $0.alpha && $0.blue <= $0.alpha })
        // Chữ trắng: điểm bán trong suốt ở mép phải gần xám đều (r ≈ g ≈ b ≈ alpha), không ngả về đỏ của nền đã bỏ.
        let edges = all.filter { $0.alpha > 20 && $0.alpha < 235 }
        #expect(edges.allSatisfy { Int($0.alpha) - Int($0.green) <= 6 && Int($0.red) - Int($0.green) <= 6 })
    }
}
