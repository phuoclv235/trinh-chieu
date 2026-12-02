import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Metal
import QuartzCore
import os

/// Vòng vẽ không gắn màn hình (TZ.2, camera ảo): vẽ cảnh mới nhất của một vai vào đệm `CVPixelBuffer` (IOSurface,
/// BGRA) theo nhịp hẹn giờ, rồi giao đệm cho `onFrame`.
///
/// Ngoại lệ có chủ ý của quy tắc "chỉ vẽ theo nhịp display link" (`docs/kien-truc.md` mục 4.1): quy tắc đó dành cho
/// đầu ra lên màn. Bề mặt không có màn nên nhịp do `DispatchSourceTimer` trên hàng đợi riêng. Không ai dùng thì dừng
/// hẳn (`setActive(false)`): CPU và GPU về 0.
final class SurfaceLoop: @unchecked Sendable {
    let label: String
    let pixelSize: PixelSize
    let frameRate: Float

    private let commandQueue: any MTLCommandQueue
    private let compositor: LayerCompositor
    private let mailbox: SceneMailbox<RenderScene>
    private let pool: CVPixelBufferPool
    private let textureCache: CVMetalTextureCache
    private let onFrame: @Sendable (CVPixelBuffer, CMTime) -> Void
    private let queue: DispatchQueue
    private let timerLock = NSLock()
    private var timer: (any DispatchSourceTimer)?
    private let logger = Logger(subsystem: "app.trinhchieu.RenderEngine", category: "SurfaceLoop")
    /// Chỉ đọc ghi trên `queue`.
    private var lastRevision: UInt64?

    init(
        label: String,
        role: OutputRole,
        pixelSize: PixelSize,
        frameRate: Float,
        gpu: GPUContext,
        pipelines: Compositor,
        cache: TextureCache,
        video: any VideoFrameProvider,
        inputs: any InputFrameProvider,
        mailbox: SceneMailbox<RenderScene>,
        onFrame: @escaping @Sendable (CVPixelBuffer, CMTime) -> Void
    ) throws {
        guard let queue = gpu.device.makeCommandQueue() else {
            throw RenderEngineError.commandQueueUnavailable
        }
        queue.label = "TrinhChieu.\(label)"
        commandQueue = queue
        self.label = label
        self.pixelSize = pixelSize
        self.frameRate = max(1, frameRate)
        self.mailbox = mailbox
        self.onFrame = onFrame
        compositor = LayerCompositor(
            gpu: gpu, pipelines: pipelines, cache: cache, blocking: false, video: video,
            consumer: VideoConsumer(role: role, audible: false), inputs: inputs)
        pool = try Self.makePool(pixelSize: pixelSize)
        var cache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, gpu.device, nil, &cache) == kCVReturnSuccess,
            let cache
        else {
            throw RenderEngineError.textureUnavailable
        }
        textureCache = cache
        self.queue = DispatchQueue(label: "app.trinhchieu.surface.\(label)", qos: .userInitiated)
    }

    /// Đang chạy nhịp vẽ.
    var isActive: Bool { timerLock.withLock { timer != nil } }

    /// Bật hoặc dừng nhịp vẽ. Dừng thì không còn lần gọi `onFrame` nào sau khi lệnh đang vẽ (nếu có) xong.
    func setActive(_ active: Bool) {
        timerLock.withLock {
            if active {
                guard timer == nil else { return }
                let source = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
                let interval = 1.0 / Double(frameRate)
                source.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(2))
                source.setEventHandler { [weak self] in self?.tick() }
                source.resume()
                timer = source
                logger.info("Bắt đầu vòng vẽ bề mặt \(self.label, privacy: .public)")
            } else {
                guard let source = timer else { return }
                source.cancel()
                timer = nil
                logger.info("Dừng vòng vẽ bề mặt \(self.label, privacy: .public)")
            }
        }
    }

    func stop() {
        setActive(false)
        // Chờ nhịp đang chạy (nếu có) xong để không còn `onFrame` sau khi gỡ.
        queue.sync {}
    }

    /// Vẽ một khung: cảnh mới nhất → đệm từ pool → chờ GPU → `onFrame`. Chạy trên `queue`.
    private func tick() {
        guard isActive else { return }
        let time = CACurrentMediaTime()
        let size = pixelSize.cgSize
        if let entry = mailbox.latest() {
            if entry.revision != lastRevision || compositor.isAnimating || compositor.hasPendingLayers {
                lastRevision = entry.revision
                compositor.update(scene: entry.scene, targetSize: size, time: time)
            }
        }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
            let buffer
        else {
            // Pool cạn (người nhận giữ đệm lâu): bỏ nhịp này, không chặn.
            return
        }
        var cvTexture: CVMetalTexture?
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        guard
            CVMetalTextureCacheCreateTextureFromImage(
                kCFAllocatorDefault, textureCache, buffer, nil, .bgra8Unorm, width, height, 0, &cvTexture)
                == kCVReturnSuccess,
            let cvTexture, let texture = CVMetalTextureGetTexture(cvTexture),
            let commandBuffer = commandQueue.makeCommandBuffer()
        else { return }
        commandBuffer.label = "Surface.\(label)"
        compositor.encode(into: commandBuffer, target: texture, time: time)
        commandBuffer.commit()
        // Hàng đợi riêng của bề mặt: chờ GPU ở đây không chặn luồng chính hay vòng vẽ của màn.
        commandBuffer.waitUntilCompleted()
        withExtendedLifetime(cvTexture) {}
        guard commandBuffer.status == .completed, isActive else { return }
        onFrame(buffer, CMClockGetTime(CMClockGetHostTimeClock()))
    }

    private static func makePool(pixelSize: PixelSize) throws -> CVPixelBufferPool {
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(pixelSize.width),
            kCVPixelBufferHeightKey as String: Int(pixelSize.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        let poolAttributes: [String: Any] = [kCVPixelBufferPoolMinimumBufferCountKey as String: 3]
        var pool: CVPixelBufferPool?
        let status = CVPixelBufferPoolCreate(
            kCFAllocatorDefault, poolAttributes as CFDictionary, attributes as CFDictionary, &pool)
        guard status == kCVReturnSuccess, let pool else {
            throw RenderEngineError.textureUnavailable
        }
        return pool
    }
}
