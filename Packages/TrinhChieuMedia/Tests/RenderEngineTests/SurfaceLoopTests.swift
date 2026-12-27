import CoreMedia
import CoreModel
import CoreVideo
import CorruptCorpus
import Foundation
import Metal
import Testing

@testable import RenderEngine

/// Đầu ra bề mặt (TZ.2): vẽ cảnh vào đệm IOSurface theo nhịp hẹn giờ, đúng cỡ, đúng màu, dừng thì im.
@Suite("Đầu ra bề mặt", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct SurfaceLoopTests {
    private let size = PixelSize(width: 640, height: 360)

    /// Bên nhận giả. Chỉ giữ vài đệm gần nhất như bên nhận thật (camera ảo, bộ ghi): giữ mọi đệm thì pool chạm
    /// ``SurfaceLoop/bufferLimit`` và vòng bỏ nhịp, test đợi cảnh mới mãi (CI-58). `keep` là `nil` thì giữ hết.
    private final class Frames: @unchecked Sendable {
        private let lock = NSLock()
        private let keep: Int?
        private let head: Int
        private var buffers: [CVPixelBuffer] = []
        private var firstBuffers: [CVPixelBuffer] = []
        private var total = 0

        /// `head`: giữ thêm chừng này đệm đầu tiên, không trôi theo đệm mới (đọc muộn khi máy tải vẫn đúng các khung đầu).
        init(keep: Int? = 3, head: Int = 0) {
            self.keep = keep
            self.head = head
        }

        func add(_ buffer: CVPixelBuffer) {
            lock.withLock {
                total += 1
                if firstBuffers.count < head { firstBuffers.append(buffer) }
                buffers.append(buffer)
                if let keep, buffers.count > keep { buffers.removeFirst(buffers.count - keep) }
            }
        }
        /// Số khung đã nhận từ đầu.
        var count: Int { lock.withLock { total } }
        var last: CVPixelBuffer? { lock.withLock { buffers.last } }
        /// Các đệm đang giữ, cũ trước.
        var all: [CVPixelBuffer] { lock.withLock { buffers } }
        /// `head` đệm đầu tiên đã nhận.
        var first: [CVPixelBuffer] { lock.withLock { firstBuffers } }
        /// Số đệm khác nhau đang giữ.
        var distinct: Int { lock.withLock { Set(buffers.map(ObjectIdentifier.init)).count } }
        /// Nhả mọi đệm đang giữ (bên nhận hết nghẽn).
        func releaseAll() { lock.withLock { buffers.removeAll() } }
    }

    private func makeLoop(
        _ mailbox: SceneMailbox<RenderScene>, frames: Frames,
        onDropChange: (@Sendable (SurfaceDropWatch.Change) -> Void)? = nil,
        dropThreshold: TimeInterval = SurfaceDropWatch.defaultThreshold
    ) throws -> SurfaceLoop {
        let gpu = try GPUContext()
        return try SurfaceLoop(
            label: "thu", role: .broadcast, pixelSize: size, frameRate: 30, gpu: gpu, pipelines: Compositor(gpu: gpu),
            cache: TextureCache(device: gpu.device, mediaLocator: NoMediaLocator()), video: StillVideoProvider.empty,
            inputs: NoInputFrames(), mailbox: mailbox, onDropChange: onDropChange, dropThreshold: dropThreshold,
            onFrame: { buffer, _ in frames.add(buffer) })
    }

    private final class DropChanges: @unchecked Sendable {
        private let lock = NSLock()
        private var changes: [SurfaceDropWatch.Change] = []
        func add(_ change: SurfaceDropWatch.Change) { lock.withLock { changes.append(change) } }
        var all: [SurfaceDropWatch.Change] { lock.withLock { changes } }
    }

    private func colorScene(_ color: RGBA, id: Int) -> RenderScene {
        let layer = RenderLayer(
            kind: .background, contentID: SceneKit.id(id),
            items: [.color(color, frame: PixelRect(size: SceneKit.canvas))])
        return SceneKit.scene([layer])
    }

    /// Màu BGRA ở (x, y) của đệm.
    private func pixel(_ buffer: CVPixelBuffer, _ x: Int, _ y: Int) -> RGBA {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return RGBA(red: 0, green: 0, blue: 0, alpha: 0) }
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let p = base.advanced(by: y * row + x * 4).assumingMemoryBound(to: UInt8.self)
        return RGBA(red: p[2], green: p[1], blue: p[0], alpha: p[3])
    }

    /// Chờ tới khi điều kiện đúng. Hạn rộng (CI-58): khi cả bộ test chạy song song trên máy tải, khung đầu và khung
    /// của cảnh mới có lúc tới sau hơn 3 giây; điều cần kiểm là khung mới có tới, không phải tới nhanh.
    private func wait(until condition: () -> Bool, timeout: Double = 20) async {
        let deadline = Date().addingTimeInterval(timeout * CorpusBudget.timeFactor)
        while !condition() && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("Khung đúng cỡ, đúng màu ở bốn điểm mẫu")
    func sizeAndColor() async throws {
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(colorScene(SceneKit.red, id: 1))
        let frames = Frames()
        let loop = try makeLoop(mailbox, frames: frames)
        loop.setActive(true)
        await wait { frames.count >= 2 }
        loop.stop()
        let buffer = try #require(frames.last)
        #expect(CVPixelBufferGetWidth(buffer) == 640)
        #expect(CVPixelBufferGetHeight(buffer) == 360)
        #expect(CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA)
        for (x, y) in [(5, 5), (634, 5), (5, 354), (634, 354)] {
            #expect(pixel(buffer, x, y).isClose(to: SceneKit.red))
        }
    }

    @Test("Đổi cảnh: khung kế mang cảnh mới")
    func followsNewScene() async throws {
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(colorScene(SceneKit.red, id: 1))
        let frames = Frames()
        let loop = try makeLoop(mailbox, frames: frames)
        loop.setActive(true)
        await wait { frames.count >= 2 }
        _ = mailbox.post(colorScene(SceneKit.blue, id: 2))
        await wait { frames.last.map { pixel($0, 320, 180).isClose(to: SceneKit.blue) } ?? false }
        loop.stop()
        let buffer = try #require(frames.last)
        #expect(pixel(buffer, 320, 180).isClose(to: SceneKit.blue))
    }

    @Test("Bên nhận giữ mọi đệm: pool dừng cấp ở trần, không tăng mãi; nhả đệm thì cảnh mới lên ngay (M19, CI-58)")
    func boundedPoolRecoversWhenReceiverReleases() async throws {
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(colorScene(SceneKit.red, id: 1))
        let frames = Frames(keep: nil)
        let loop = try makeLoop(mailbox, frames: frames)
        loop.setActive(true)
        await wait { frames.count >= 1 }
        // Mỗi cảnh mới cần một đệm mới; bên nhận không nhả đệm nào.
        for id in 2...(SurfaceLoop.bufferLimit + 8) {
            _ = mailbox.post(colorScene(id.isMultiple(of: 2) ? SceneKit.green : SceneKit.red, id: id))
            try await Task.sleep(for: .milliseconds(60))
        }
        #expect(frames.distinct <= SurfaceLoop.bufferLimit)
        frames.releaseAll()
        _ = mailbox.post(colorScene(SceneKit.blue, id: 999))
        await wait { frames.last.map { pixel($0, 320, 180).isClose(to: SceneKit.blue) } ?? false }
        loop.stop()
        let buffer = try #require(frames.last)
        #expect(pixel(buffer, 320, 180).isClose(to: SceneKit.blue))
    }

    @Test("Bên nhận nghẽn lâu: báo một lần đang bỏ khung, nhả đệm thì báo chạy lại (không im lặng)")
    func reportsLongBackpressure() async throws {
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(colorScene(SceneKit.red, id: 1))
        let frames = Frames(keep: nil)
        let changes = DropChanges()
        // Ngưỡng 0,2 giây thay vì 1 giây: test chậm nhất bộ Media (khoảng 5 giây) chỉ cần chừng ấy để thấy đợt bỏ nhịp.
        let loop = try makeLoop(
            mailbox, frames: frames, onDropChange: { changes.add($0) }, dropThreshold: 0.2)
        loop.setActive(true)
        await wait { frames.count >= 1 }
        // Mỗi nhịp một cảnh mới nên mỗi nhịp cần đệm mới; bên nhận giữ hết tới khi pool chạm trần rồi bỏ nhịp.
        let posting = Task {
            var id = 2
            while !Task.isCancelled {
                _ = mailbox.post(colorScene(id.isMultiple(of: 2) ? SceneKit.green : SceneKit.red, id: id))
                id += 1
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        await wait { changes.all.contains { if case .started = $0 { true } else { false } } }
        frames.releaseAll()
        await wait { changes.all.contains { if case .recovered = $0 { true } else { false } } }
        posting.cancel()
        loop.stop()
        let started = changes.all.filter { if case .started = $0 { true } else { false } }
        #expect(started.count == 1)
        #expect(changes.all.contains { if case .recovered = $0 { true } else { false } })
    }

    @Test("Cảnh đứng yên: vẫn giao đủ nhịp nhưng giao lại đúng đệm đã dựng (T1.16), đổi cảnh thì dựng mới")
    func reusesSettledFrame() async throws {
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(colorScene(SceneKit.red, id: 1))
        let frames = Frames(head: 16)
        let loop = try makeLoop(mailbox, frames: frames)
        loop.setActive(true)
        await wait { frames.count >= 16 }
        // Các khung đầu (cảnh mới, lớp còn chờ dựng) là đệm mới; từ khung đầu tiên đứng yên, các khung sau trong một
        // giây là cùng một đệm. Đọc 16 khung đầu (không phải 12 khung mới nhất): máy tải thì lần đọc tới muộn, cửa sổ
        // khung mới nhất có thể vắt qua lần dựng lại mỗi giây (CI-58).
        let head = frames.first
        #expect(head.count == 16)
        let start = try #require(head.indices.dropLast().first { head[$0] === head[$0 + 1] })
        #expect(start <= 4)
        let settled = Array(head[start...].prefix(8))
        #expect(settled.count == 8)
        let first = try #require(settled.first)
        #expect(settled.allSatisfy { $0 === first })
        #expect(pixel(first, 320, 180).isClose(to: SceneKit.red))
        let before = frames.count
        _ = mailbox.post(colorScene(SceneKit.blue, id: 2))
        await wait { frames.last.map { pixel($0, 320, 180).isClose(to: SceneKit.blue) } ?? false }
        loop.stop()
        let changed = try #require(frames.last)
        #expect(frames.count > before)
        #expect(changed !== first || pixel(changed, 320, 180).isClose(to: SceneKit.blue))
    }

    @Test("Dừng: không còn khung nào sau 100 ms")
    func stopsDelivering() async throws {
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(colorScene(SceneKit.green, id: 1))
        let frames = Frames()
        let loop = try makeLoop(mailbox, frames: frames)
        loop.setActive(true)
        await wait { frames.count >= 2 }
        loop.setActive(false)
        try await Task.sleep(for: .milliseconds(100))
        let countAfterStop = frames.count
        try await Task.sleep(for: .milliseconds(300))
        #expect(frames.count == countAfterStop)
        #expect(!loop.isActive)
    }

    @Test("Chưa bật thì không vẽ")
    func inactiveByDefault() async throws {
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(colorScene(SceneKit.green, id: 1))
        let frames = Frames()
        let loop = try makeLoop(mailbox, frames: frames)
        try await Task.sleep(for: .milliseconds(200))
        #expect(frames.count == 0)
        loop.stop()
    }
}
