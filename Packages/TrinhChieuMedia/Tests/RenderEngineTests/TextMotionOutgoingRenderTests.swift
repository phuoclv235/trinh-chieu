import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Metal
import Testing

@testable import RenderEngine

/// Chuyển từ trang không có hiệu ứng chữ sang trang có hiệu ứng (dò lỗi 25/12, M3): trang cũ phải mờ dần ra, không
/// đứng nguyên 100% chồng dưới chữ mới rồi bật mất khi hết hiệu ứng.
@Suite("Hiệu ứng chữ: trang cũ không hiệu ứng mờ dần ra", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct TextMotionOutgoingRenderTests {
    private let size = PixelSize(width: 320, height: 180)

    /// Kênh xanh lá của điểm ảnh (40, 90) ở mỗi khung: trắng 255 là trang cũ đủ, 0 là nền đỏ.
    private final class Samples: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [UInt8] = []

        func add(_ buffer: CVPixelBuffer) {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
            let row = CVPixelBufferGetBytesPerRow(buffer)
            let green = base.advanced(by: 90 * row + 40 * 4 + 1).assumingMemoryBound(to: UInt8.self).pointee
            lock.withLock { values.append(green) }
        }

        var all: [UInt8] { lock.withLock { values } }
    }

    private func slide(id: Int, x: Double, textMotion: TextMotion?) -> RenderLayer {
        RenderLayer(
            kind: .slide, contentID: SceneKit.id(id),
            items: [.color(.white, frame: PixelRect(x: x, y: 0, width: 960, height: 1080))], textMotion: textMotion)
    }

    private func wait(until condition: () -> Bool, timeout: Double = 10) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("Trang cũ (không hiệu ứng) mờ qua các nấc trung gian khi trang mới có hiệu ứng chữ")
    func plainSlideFadesOut() async throws {
        let gpu = try GPUContext()
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(SceneKit.scene([SceneKit.background(SceneKit.red), slide(id: 2, x: 0, textMotion: nil)]))
        let samples = Samples()
        let loop = try SurfaceLoop(
            label: "chu", role: .program, pixelSize: size, frameRate: 60, gpu: gpu, pipelines: Compositor(gpu: gpu),
            cache: TextureCache(device: gpu.device, mediaLocator: NoMediaLocator()), video: StillVideoProvider.empty,
            inputs: NoInputFrames(), mailbox: mailbox, onFrame: { buffer, _ in samples.add(buffer) })
        loop.setActive(true)
        defer { loop.stop() }
        await wait { samples.all.contains(255) }
        let before = samples.all.count

        // Trang mới ở nửa phải, có hiệu ứng chữ: điểm (40, 90) chỉ còn trang cũ đang ra.
        _ = mailbox.post(
            SceneKit.scene([
                SceneKit.background(SceneKit.red), slide(id: 3, x: 960, textMotion: TextMotion(kind: .rise)),
            ]))
        await wait { samples.all.dropFirst(before).contains(0) }
        let after = Array(samples.all.dropFirst(before))
        #expect(after.contains(0), "trang cũ phải ra hết")
        // Trước đây trang cũ đứng 255 tới lúc bật mất (0); nay phải có nấc mờ dần ở giữa.
        #expect(after.contains { $0 > 20 && $0 < 235 }, "mẫu sau khi đổi trang: \(after)")
    }

    @Test("F1 lần hai (cutSerial) đen màn ngay giữa lượt mờ; cảnh cut không liên quan thì lượt mờ chạy tiếp")
    func secondClearCutsNow() async throws {
        let gpu = try GPUContext()
        let mailbox = SceneMailbox<RenderScene>()
        let background = SceneKit.background(SceneKit.red)
        _ = mailbox.post(SceneKit.scene([background, slide(id: 2, x: 0, textMotion: nil)]))
        let samples = Samples()
        let loop = try SurfaceLoop(
            label: "cat", role: .program, pixelSize: size, frameRate: 60, gpu: gpu, pipelines: Compositor(gpu: gpu),
            cache: TextureCache(device: gpu.device, mediaLocator: NoMediaLocator()), video: StillVideoProvider.empty,
            inputs: NoInputFrames(), mailbox: mailbox, onFrame: { buffer, _ in samples.add(buffer) })
        loop.setActive(true)
        defer { loop.stop() }
        await wait { samples.all.contains(255) }

        // Lượt mờ rất dài: chỉ "cắt nốt ngay" mới đưa điểm ảnh về 0 trong thời gian chờ của test.
        var cleared = SceneKit.scene([background])
        cleared.transition = TransitionSpec(kind: .dissolve, duration: 600)
        let started = samples.all.count
        _ = mailbox.post(cleared)
        await wait { samples.all.count >= started + 5 }
        cleared.transition = .cut
        _ = mailbox.post(cleared)
        let before = samples.all.count
        await wait { samples.all.count >= before + 5 }
        #expect((samples.all.last ?? 0) > 200, "cảnh cut không liên quan không được làm đứt lượt mờ")

        cleared.cutSerial = 1
        _ = mailbox.post(cleared)
        await wait { samples.all.last == 0 }
        #expect(samples.all.last == 0, "cắt nốt ngay phải bỏ dở lượt mờ")
    }
}
