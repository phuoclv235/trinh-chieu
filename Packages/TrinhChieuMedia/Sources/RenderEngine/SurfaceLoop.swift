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
    /// Kiểu nền (TX.1): khác ``SharedOutputFill/asOutput`` thì lọc lớp ở lõi và xoá khung trong suốt.
    let fill: SharedOutputFill

    private let commandQueue: any MTLCommandQueue
    private let compositor: LayerCompositor
    private let mailbox: SceneMailbox<RenderScene>
    private let pool: CVPixelBufferPool
    private let textureCache: CVMetalTextureCache
    private let onFrame: @Sendable (CVPixelBuffer, CMTime) -> Void
    /// Báo đợt bỏ nhịp dài vì bên nhận chậm (pool hết đệm) và lúc chạy lại; gọi trên `queue`.
    private let onDropChange: (@Sendable (SurfaceDropWatch.Change) -> Void)?
    /// Chỉ đọc ghi trên `queue`.
    private var dropWatch: SurfaceDropWatch
    private let queue: DispatchQueue
    private let timerLock = NSLock()
    private var timer: (any DispatchSourceTimer)?
    private let logger = Logger(.render, "SurfaceLoop")
    /// Chỉ đọc ghi trên `queue`.
    private var lastRevision: UInt64?
    /// Khung đứng yên vừa vẽ xong (T1.16, TR.7): cảnh không đổi thì giao lại đệm này thay vì dựng lại; chỉ đọc ghi
    /// trên `queue`. Không ghi gì vào đệm sau khi giao, nên bên nhận (Cầu nối Zoom, bộ ghi) đọc lại vẫn đúng hình.
    private var settledFrame: CVPixelBuffer?
    /// Số nhịp đã giao lại `settledFrame` liên tiếp; tới ``refreshEvery`` thì dựng lại một lần cho chắc.
    private var reusedTicks = 0
    /// `TC_DIAG_NO_SURFACE_REUSE=1` (đo T1.16, TR.7): mỗi nhịp đều dựng lại như trước.
    static let reuseSettledFrames = ProcessInfo.processInfo.environment["TC_DIAG_NO_SURFACE_REUSE"] != "1"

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
        fill: SharedOutputFill = .asOutput,
        onDropChange: (@Sendable (SurfaceDropWatch.Change) -> Void)? = nil,
        dropThreshold: TimeInterval = SurfaceDropWatch.defaultThreshold,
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
        self.fill = fill
        self.onFrame = onFrame
        self.onDropChange = onDropChange
        // Test đặt ngưỡng ngắn để không phải chờ đủ một giây bỏ nhịp.
        dropWatch = SurfaceDropWatch(threshold: dropThreshold)
        compositor = LayerCompositor(
            gpu: gpu, pipelines: pipelines, cache: cache, blocking: false, video: video,
            consumer: VideoConsumer(role: role, audible: false), inputs: inputs)
        compositor.transparentClear = fill.isTransparent
        pool = try Self.makePool(pixelSize: pixelSize)
        var cache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, gpu.device, nil, &cache) == kCVReturnSuccess,
            let cache
        else {
            throw RenderEngineError.textureUnavailable
        }
        textureCache = cache
        // Mỗi nhịp một bể tự nhả: command buffer, texture tạm của khung được nhả ngay sau nhịp (dò lỗi 25/12, B4).
        self.queue = DispatchQueue(
            label: "app.trinhchieu.surface.\(label)", qos: .userInitiated, autoreleaseFrequency: .workItem)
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
                queue.async { [weak self] in
                    self?.settledFrame = nil
                }
                logger.info("Dừng vòng vẽ bề mặt \(self.label, privacy: .public)")
            }
        }
    }

    func stop() {
        setActive(false)
        // Chờ nhịp đang chạy (nếu có) xong để không còn `onFrame` sau khi gỡ.
        queue.sync {}
    }

    /// Dựng lại ít nhất mỗi giây một lần kể cả khi đứng yên (số nhịp, theo `frameRate`).
    private var refreshEvery: Int { max(1, Int(frameRate.rounded())) }

    /// Vẽ một khung: cảnh mới nhất → đệm từ pool → chờ GPU → `onFrame`. Chạy trên `queue`.
    ///
    /// Cảnh đứng yên (không đổi, không hoà tan, không video hay nguồn vào, không còn lớp chờ dựng) thì giao lại khung
    /// đã dựng (T1.16 mục 3 "nhịp giữ ấm chỉ đưa lại khung cũ"): bên nhận vẫn được đủ nhịp đều, Hệ thống không tốn GPU
    /// và không chờ GPU. Mỗi giây vẫn dựng lại một lần.
    private func tick() {
        guard isActive else { return }
        let time = CACurrentMediaTime()
        let size = pixelSize.cgSize
        var changed = false
        if let entry = mailbox.latest() {
            if entry.revision != lastRevision || compositor.isAnimating || compositor.hasPendingLayers {
                changed = true
                lastRevision = entry.revision
                compositor.update(scene: entry.scene.filtered(for: fill), targetSize: size, time: time)
            }
        } else {
            changed = true
        }
        if changed {
            settledFrame = nil
        } else if let settledFrame, reusedTicks < refreshEvery {
            reusedTicks += 1
            deliver(settledFrame, at: time)
            return
        }
        var buffer: CVPixelBuffer?
        // Trần số đệm: bên nhận (camera ảo, bộ ghi) nghẽn mà giữ đệm thì pool không cấp thêm, bỏ nhịp này thay vì cấp
        // đệm mới mãi (mỗi đệm 1080p khoảng 8 MB; dò lỗi 25/12, M19). Bên nhận nhả đệm là nhịp sau dựng lại ngay.
        let auxiliary = [kCVPixelBufferPoolAllocationThresholdKey as String: Self.bufferLimit] as CFDictionary
        guard
            CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(kCFAllocatorDefault, pool, auxiliary, &buffer)
                == kCVReturnSuccess,
            let buffer
        else {
            // Pool cạn hay chạm trần (người nhận giữ đệm lâu): bỏ nhịp này, không chặn. Đợt dài thì báo, không im
            // lặng (hình đứng mà không ai biết).
            if let change = dropWatch.drop(at: time) { onDropChange?(change) }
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
        guard commandBuffer.status == .completed, isActive else {
            settledFrame = nil
            return
        }
        // Khung này đã là hình đứng yên (cảnh đã dựng xong, không động): giữ để giao lại ở các nhịp sau.
        let settled = !compositor.isAnimating && !compositor.hasPendingLayers && lastRevision != nil
        settledFrame = settled && Self.reuseSettledFrames ? buffer : nil
        reusedTicks = 0
        deliver(buffer, at: time)
    }

    private func deliver(_ buffer: CVPixelBuffer, at time: CFTimeInterval) {
        if let change = dropWatch.delivered(at: time) { onDropChange?(change) }
        onFrame(buffer, CMClockGetTime(CMClockGetHostTimeClock()))
    }

    /// Số đệm tối đa pool cấp cùng lúc cho bên nhận, tính cả khung đứng yên vòng đang giữ. Đủ rộng cho bộ ghi (tối
    /// đa 4 khung chờ, cộng các khung bộ mã hoá giữ khi nén) và hàng đợi của camera ảo; trần chỉ để bên nhận treo hẳn
    /// không làm bộ nhớ tăng mãi (1080p: khoảng 100 MB).
    static let bufferLimit = 12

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
