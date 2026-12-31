import CoreModel
import Metal
import QuartzCore
import os

/// Ô xem sống của trình sửa Nền chuyển động (N7.3): vẽ bằng đúng `generated_fragment` của bộ trộn, 30 khung/giây,
/// nên hình trong hộp sửa giống hình lên LED. Chỉ chạy khi hộp sửa mở (``start()``/``stop()``); lỗi GPU thì ô đen,
/// không ảnh hưởng đầu ra.
@MainActor public final class GeneratedBackgroundPreview {
    /// Lớp để giao diện gắn vào cây lớp (định dạng `rgba16Float` như texture của bộ trộn).
    public let layer: CAMetalLayer
    private let gpu: GPUContext
    private let pipeline: (any MTLRenderPipelineState)?
    private var background: GeneratedBackground?
    private var timer: Timer?
    private var startedAt = CACurrentMediaTime()
    /// Số khung đã gửi GPU mà chưa xong. `nextDrawable()` chạy trên luồng chính và chờ tới 1 giây khi hết drawable
    /// (GPU bận vì đầu ra), nên chỉ xin drawable khi còn dư (dò lỗi 25/12, M28); GPU bận thì bỏ khung xem trước.
    private let inFlight = OSAllocatedUnfairLock(initialState: 0)
    private static let maxInFlight = 2

    init(gpu: GPUContext, pipeline: (any MTLRenderPipelineState)?) {
        self.gpu = gpu
        self.pipeline = pipeline
        let layer = CAMetalLayer()
        layer.device = gpu.device
        layer.pixelFormat = .rgba16Float
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = true
        layer.isOpaque = true
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        layer.contentsGravity = .resizeAspect
        layer.drawableSize = CGSize(width: 960, height: 540)
        layer.maximumDrawableCount = 3
        self.layer = layer
    }

    /// Thông số đang xem; đổi là thấy ở khung kế tiếp.
    public func show(_ background: GeneratedBackground?) {
        self.background = background?.normalized
        if timer == nil { tick() }
    }

    public func start() {
        guard timer == nil else { return }
        startedAt = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard let background, let pipeline, inFlight.withLock({ $0 }) < Self.maxInFlight,
            let drawable = layer.nextDrawable(),
            let buffer = gpu.commandQueue.makeCommandBuffer()
        else { return }
        inFlight.withLock { $0 += 1 }
        let counter = inFlight
        buffer.addCompletedHandler { _ in counter.withLock { $0 -= 1 } }
        // giữ tiếng Việt: nhãn bộ đệm Metal
        buffer.label = "Xem sống Nền chuyển động"
        let time =
            background.isStill
            ? GeneratedBackgroundPool.stillTime
            : background.shaderTime(elapsed: CACurrentMediaTime() - startedAt)
        GeneratedBackgroundPool.encode(
            background, time: time, into: drawable.texture, pipeline: pipeline, buffer: buffer)
        buffer.present(drawable)
        buffer.commit()
    }
}

extension RenderEngine {
    /// Tạo ô xem sống cho trình sửa Nền chuyển động. Mỗi hộp sửa một ô; đóng hộp thì gọi ``GeneratedBackgroundPreview/stop()``.
    public func makeGeneratedBackgroundPreview() -> GeneratedBackgroundPreview {
        GeneratedBackgroundPreview(gpu: gpu, pipeline: videoPool.generated.pipeline)
    }

    /// Thông số mới của Nền chuyển động `media` (trình sửa): đầu ra đang chiếu nền này đổi ngay, không chờ đọc tệp.
    public func updateGeneratedBackground(_ media: MediaID, _ background: GeneratedBackground) {
        videoPool.generated.update(media, background: background)
    }
}
