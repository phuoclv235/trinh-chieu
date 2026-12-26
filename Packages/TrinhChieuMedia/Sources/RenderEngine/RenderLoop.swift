import CoreModel
import Foundation
import Metal
import QuartzCore
import Synchronization
import os

/// Vòng vẽ của một đầu ra (hoặc một bản xem trước) của `RenderEngine`.
///
/// Một `CAMetalDisplayLink` trên luồng riêng ưu tiên cao, tần số do bên tạo chọn (đầu ra tối đa 60 khung/giây).
/// Mỗi đầu ra có `MTLCommandQueue` riêng (cùng `MTLDevice`) và bộ trộn lớp riêng. Chỉ vẽ và present trong
/// nhịp display link. Mỗi khung lấy cảnh mới nhất của vai từ hộp thư; chưa có cảnh thì tô đen.
/// Đầu ra thật vẽ theo nhu cầu dạng giữ ấm (`FramePacer`); bản xem trước vẽ mỗi nhịp (kiêm lớp giữ nhịp), chỉ dựng
/// lại cảnh khi cảnh đổi hoặc đang động như đầu ra.
final class RenderLoop: NSObject, CAMetalDisplayLinkDelegate, @unchecked Sendable {
    let label: String
    let role: OutputRole
    let stats: FrameStats

    private let layer: CAMetalLayer
    private let commandQueue: any MTLCommandQueue
    private let compositor: LayerCompositor
    private let pipelines: Compositor
    private let mailbox: SceneMailbox<RenderScene>
    private let frameRate: Float
    /// `nil`: vẽ mỗi nhịp (bản xem trước).
    private let pacer: FramePacer?
    private let logger = Logger(.render, "RenderLoop")

    private let stopped = OSAllocatedUnfairLock(initialState: false)
    /// Mốc bắt đầu (`CACurrentMediaTime`, dạng bit của `Double`) của lần vẽ đang chạy; 0 khi luồng vẽ rảnh. Luồng vẽ
    /// ghi, bộ canh đứng hình (``RenderStallMonitor``) đọc; số nguyên tử, không thêm khoá vào vòng vẽ (TR.4 mục 3).
    private let callbackStartedBits = Atomic<UInt64>(0)
    /// Mốc nhịp màn gần nhất (`CACurrentMediaTime`, dạng bit); 0 khi chưa có nhịp nào. Ghi mỗi nhịp, kể cả nhịp không vẽ.
    private let lastTickBits = Atomic<UInt64>(0)
    private let finished = DispatchSemaphore(value: 0)
    private var thread: Thread?
    /// Chỉ đọc ghi trên luồng vẽ.
    private var lastRevision: UInt64 = 0
    private var lastTargetSize: CGSize = .zero
    /// Bộ nhận khung của Màn chắn (TR.3). `hasFrameTap` để nhịp không có bộ nhận chỉ đọc một cờ nguyên tử.
    private let frameTap = OSAllocatedUnfairLock<(any OutputFrameTap)?>(initialState: nil)
    private let hasFrameTap = Atomic<Bool>(false)
    /// Một lần chụp đang chờ GPU: lần sau bỏ, không xếp hàng.
    private let captureBusy = Atomic<Bool>(false)
    /// Texture chụp, chỉ luồng vẽ đọc ghi (dùng lại khi cùng cỡ).
    private var captureTexture: (any MTLTexture)?
    /// Kéo góc của màn này (N8.2): `nil` là vẽ thẳng như cũ, không thêm lượt nào. Ghi từ luồng bất kỳ.
    private let warp = OSAllocatedUnfairLock<WarpParams?>(uncheckedState: nil)
    /// Tăng mỗi lần đổi kéo góc, để nhịp sau vẽ lại dù cảnh không đổi.
    private let warpRevision = Atomic<UInt64>(0)
    /// Chỉ đọc ghi trên luồng vẽ.
    private var lastWarpRevision: UInt64 = 0
    /// Texture trung gian cỡ màn của lượt kéo góc; chỉ luồng vẽ đọc ghi.
    private var warpSource: (any MTLTexture)?
    private var warpSourceFailed = false

    /// - Parameters:
    ///   - frameRate: tần số display link (đầu ra: tối đa 60; bản xem trước: 15).
    ///   - audible: đầu ra thật thì `true`; bản xem trước thì `false` để không làm video phát tiếng.
    ///   - onDemand: vẽ theo nhu cầu dạng giữ ấm (đầu ra thật); `false` thì vẽ mỗi nhịp (bản xem trước).
    init(
        label: String,
        role: OutputRole,
        layer: CAMetalLayer,
        gpu: GPUContext,
        pipelines: Compositor,
        cache: TextureCache,
        video: any VideoFrameProvider,
        inputs: any InputFrameProvider = NoInputFrames(),
        mailbox: SceneMailbox<RenderScene>,
        frameRate: Float,
        audible: Bool,
        onDemand: Bool
    ) throws {
        guard let queue = gpu.device.makeCommandQueue() else {
            throw RenderEngineError.commandQueueUnavailable
        }
        queue.label = "TrinhChieu.\(label)"
        self.label = label
        self.role = role
        self.layer = layer
        commandQueue = queue
        compositor = LayerCompositor(
            gpu: gpu,
            pipelines: pipelines,
            cache: cache,
            blocking: false,
            video: video,
            consumer: VideoConsumer(role: role, audible: audible, isPreview: !onDemand),
            inputs: inputs
        )
        self.pipelines = pipelines
        self.mailbox = mailbox
        self.frameRate = max(1, frameRate)
        pacer = onDemand ? FramePacer() : nil
        stats = FrameStats(label: label, nominalPeriod: 1 / Double(max(1, frameRate)))
        super.init()
    }

    /// Bắt đầu vòng vẽ trên luồng riêng.
    func start() {
        guard thread == nil else { return }
        stats.startRecording(at: CACurrentMediaTime())
        let thread = Thread { [self] in
            runLoopBody()
        }
        thread.name = "TrinhChieu.RenderLoop.\(label)"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
    }

    /// Dừng vòng vẽ và chờ luồng vẽ thoát, tối đa 0,2 giây (luồng vẽ thức mỗi 0,1 giây để xét cờ dừng). Hàm này
    /// chạy trên luồng chính khi rút màn: trước đây chờ tới 1 giây, màn điều khiển đứng theo (dò lỗi 25/12, M27).
    /// Quá hạn thì không chờ nữa: luồng vẽ tự thoát ở lần thức sau, vẽ thêm một khung vào lớp đã gỡ là vô hại.
    func stop() {
        let wasStopped = stopped.withLock { value in
            let old = value
            value = true
            return old
        }
        guard !wasStopped, thread != nil else { return }
        if finished.wait(timeout: .now() + .milliseconds(200)) == .timedOut {
            logger.warning("Vòng vẽ \(self.label, privacy: .public) chưa dừng sau 0,2 giây, không chờ nữa")
        }
    }

    private func runLoopBody() {
        let link = CAMetalDisplayLink(metalLayer: layer)
        link.delegate = self
        link.preferredFrameRateRange = CAFrameRateRange(minimum: frameRate, maximum: frameRate, preferred: frameRate)
        link.preferredFrameLatency = 1
        link.add(to: .current, forMode: .default)
        logger.info("Bắt đầu vòng vẽ \(self.label, privacy: .public)")
        while !stopped.withLock({ $0 }) {
            autoreleasepool {
                _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.1))
            }
        }
        link.invalidate()
        logger.info("Dừng vòng vẽ \(self.label, privacy: .public)")
        finished.signal()
    }

    /// Gắn, gỡ bộ nhận khung (gọi từ luồng bất kỳ).
    func setFrameTap(_ tap: (any OutputFrameTap)?) {
        frameTap.withLock { $0 = tap }
        hasFrameTap.store(tap != nil, ordering: .releasing)
    }

    /// Đặt kéo góc và mặt nạ cho màn này (N8.2; gọi từ luồng bất kỳ). `nil`, tắt hay bốn góc mặc định: vẽ thẳng.
    func setWarp(_ value: OutputWarp?) {
        let params = value.flatMap(WarpParams.init)
        warp.withLockUnchecked { $0 = params }
        _ = warpRevision.add(1, ordering: .releasing)
    }

    /// Đã xác nhận một khung đứng yên lên màn (bản xem trước luôn `true`).
    var isSettled: Bool { pacer?.isSettled ?? true }

    /// Lần vẽ đang chạy bắt đầu từ lúc nào (`CACurrentMediaTime`); `nil` khi luồng vẽ rảnh. Đọc từ luồng bất kỳ.
    var callbackStartedAt: CFTimeInterval? {
        let bits = callbackStartedBits.load(ordering: .relaxed)
        return bits == 0 ? nil : Double(bitPattern: bits)
    }

    /// Nhịp màn gần nhất macOS gọi vòng vẽ (`CACurrentMediaTime`); `nil` khi chưa có nhịp nào. Đọc từ luồng bất kỳ.
    var lastTickAt: CFTimeInterval? {
        let bits = lastTickBits.load(ordering: .relaxed)
        return bits == 0 ? nil : Double(bitPattern: bits)
    }

    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        // Luồng vẽ là `Thread` riêng, không có bể tự nhả: drawable, command buffer tự nhả chỉ được nhả khi luồng thoát
        // nếu không bọc mỗi khung trong một bể (dò lỗi 25/12, B4).
        autoreleasepool { drawFrame(update) }
    }

    private func drawFrame(_ update: CAMetalDisplayLink.Update) {
        let callbackTime = CACurrentMediaTime()
        lastTickBits.store(callbackTime.bitPattern, ordering: .relaxed)
        callbackStartedBits.store(callbackTime.bitPattern, ordering: .relaxed)
        defer { callbackStartedBits.store(0, ordering: .relaxed) }
        let targetTime = update.targetPresentationTimestamp
        let drawable = update.drawable
        let texture = drawable.texture
        let targetSize = CGSize(width: texture.width, height: texture.height)

        var postedAt: CFTimeInterval?
        var active = false
        if let entry = mailbox.latest() {
            let sizeChanged = targetSize != lastTargetSize
            lastTargetSize = targetSize
            if entry.revision != lastRevision {
                lastRevision = entry.revision
                postedAt = entry.postedAt
            }
            // Cảnh mới, đổi cỡ, đang hoà tan hay có video, hoặc còn lớp chưa dựng xong (chữ, ảnh, khung video đầu):
            // dựng lại; lớp cũ giữ nguyên tới khi lớp mới xong. Bản xem trước cũng theo luật này (T1.16): vẫn vẽ và
            // present mỗi nhịp (lớp giữ nhịp, `docs/kien-truc.md` mục 4.1) nhưng cảnh đứng yên thì không dựng lại.
            let revision = warpRevision.load(ordering: .acquiring)
            let warpChanged = revision != lastWarpRevision
            lastWarpRevision = revision
            if warpChanged { warpSourceFailed = false }
            let changed = postedAt != nil || sizeChanged || warpChanged
            if changed || compositor.isAnimating || compositor.hasPendingLayers {
                compositor.update(scene: entry.scene, targetSize: targetSize, time: targetTime)
            }
            active = changed || compositor.isAnimating || compositor.hasPendingLayers
        }
        let paced: FramePacer.Frame?
        if let pacer {
            guard let frame = pacer.tick(active: active) else { return }
            paced = frame
        } else {
            paced = nil
        }
        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        commandBuffer.label = "Frame.\(label)"
        let warpParams = warp.withLockUnchecked { $0 }
        let capture: (tap: any OutputFrameTap, texture: any MTLTexture)?
        if let warpParams, let source = warpSourceTexture(matching: texture) {
            // Kéo góc: trộn cảnh vào texture trung gian, rồi một lượt chiếu lên màn. Màn chắn chụp hình sau kéo góc.
            compositor.encode(into: commandBuffer, target: source, time: targetTime)
            pipelines.encodeWarp(into: commandBuffer, from: source, to: texture, params: warpParams)
            capture = encodeCapture(
                commandBuffer, matching: texture, settled: paced?.settled ?? !active, now: callbackTime
            ) { [pipelines] target in
                pipelines.encodeWarp(into: commandBuffer, from: source, to: target, params: warpParams)
            }
        } else {
            compositor.encode(into: commandBuffer, target: texture, time: targetTime)
            capture = encodeCapture(
                commandBuffer, matching: texture, settled: paced?.settled ?? !active, now: callbackTime
            ) { [compositor] target in
                compositor.encode(into: commandBuffer, target: target, time: targetTime)
            }
        }
        let encodeEnd = CACurrentMediaTime()

        let stats = stats
        let pacer = pacer
        let scenePostedAt = postedAt
        drawable.addPresentedHandler { presented in
            let presentedTime = presented.presentedTime
            if let paced, let pacer {
                pacer.presented(paced, presentedTime: presentedTime)
            }
            if paced?.afterGap == true {
                stats.recordPresentedAfterGap(presentedTime, now: CACurrentMediaTime())
            } else {
                stats.recordPresented(presentedTime, now: CACurrentMediaTime())
            }
            stats.recordFrameTiming(callback: callbackTime, target: targetTime, presented: presentedTime)
            if let scenePostedAt, presentedTime > 0 {
                stats.recordSceneLatency(presentedTime - scenePostedAt)
            }
        }
        let captured = capture.map { UncheckedSendableBox($0) }
        commandBuffer.addCompletedHandler { [self] buffer in
            stats.recordGPUTime(buffer.gpuEndTime - buffer.gpuStartTime)
            if let captured {
                if buffer.status == .completed {
                    captured.value.tap.captured(captured.value.texture) { [self] in
                        captureBusy.store(false, ordering: .releasing)
                    }
                } else {
                    captureBusy.store(false, ordering: .releasing)
                }
            }
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
        stats.recordCallback(start: callbackTime, encodeEnd: encodeEnd, end: CACurrentMediaTime())
    }

    /// Nhịp có chụp (TR.3 mục 1.3): dựng khung này thêm một lần vào texture chụp `.shared`. Gọi `encode` hai lần
    /// trong một nhịp cho cùng hình: khung video lấy theo thời điểm (không bị lấy mất), texture hoà tan và làm mờ được
    /// ghi lại theo thứ tự trong cùng command buffer. Không đổi `framebufferOnly` của lớp đầu ra.
    private func encodeCapture(
        _ commandBuffer: any MTLCommandBuffer, matching drawable: any MTLTexture, settled: Bool,
        now: CFTimeInterval, draw: (any MTLTexture) -> Void
    ) -> (tap: any OutputFrameTap, texture: any MTLTexture)? {
        guard hasFrameTap.load(ordering: .acquiring), let tap = frameTap.withLock({ $0 }) else { return nil }
        let busy = captureBusy.load(ordering: .acquiring)
        guard tap.shouldCapture(settled: settled, busy: busy, now: now), !busy else { return nil }
        let texture: any MTLTexture
        if let existing = captureTexture, existing.width == drawable.width, existing.height == drawable.height {
            texture = existing
        } else {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: drawable.width, height: drawable.height, mipmapped: false)
            descriptor.usage = [.renderTarget]
            descriptor.storageMode = .shared
            guard let made = commandQueue.device.makeTexture(descriptor: descriptor) else {
                logger.error("Không tạo được texture chụp cho Màn chắn \(drawable.width)x\(drawable.height)")
                return nil
            }
            made.label = "CurtainCapture.\(label)"
            captureTexture = made
            texture = made
        }
        draw(texture)
        captureBusy.store(true, ordering: .releasing)
        return (tap, texture)
    }

    /// Texture trung gian cho lượt kéo góc, cùng cỡ và định dạng với drawable (dùng lại khi cùng cỡ). Không tạo được
    /// thì `nil`: vẽ thẳng như thường, ghi nhật ký một lần (độ bền, đặc tả N8 mục 4).
    private func warpSourceTexture(matching drawable: any MTLTexture) -> (any MTLTexture)? {
        if let existing = warpSource, existing.width == drawable.width, existing.height == drawable.height,
            existing.pixelFormat == drawable.pixelFormat
        {
            return existing
        }
        guard !warpSourceFailed else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: drawable.pixelFormat, width: drawable.width, height: drawable.height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let made = commandQueue.device.makeTexture(descriptor: descriptor) else {
            warpSourceFailed = true
            logger.error("Không tạo được texture kéo góc \(drawable.width)x\(drawable.height): vẽ thẳng")
            return nil
        }
        made.label = "WarpSource.\(label)"
        warpSource = made
        return made
    }

    /// Số đo của chu kỳ vừa qua, rồi bắt đầu chu kỳ mới (để bộ đếm không phình theo thời gian chạy).
    /// Bỏ số đo đã gom và ghi lại từ đầu. Vòng vẽ của ô xem trước không ai đọc số đo: không bỏ thì mảng số đo lớn
    /// mãi, khoảng 4 đến 9 MB mỗi giờ mỗi ô (dò lỗi 25/12, M7, B1).
    func discardStatistics(now: CFTimeInterval) {
        stats.continueRecording(at: now)
    }

    func takeStatistics(id: OutputID, now: CFTimeInterval) -> OutputStatistics {
        let snapshot = stats.snapshot(now: now)
        stats.continueRecording(at: now)
        return OutputStatistics(
            id: id,
            role: role,
            refreshRate: Double(frameRate),
            framesPresented: snapshot.framesPresented,
            droppedFrames: snapshot.droppedFrames,
            gpuTimeP95: Percentile.value(snapshot.gpuTimes, 0.95),
            pipelineLatencyP99: Percentile.value(snapshot.pipelineLatencies, 0.99),
            sceneLatencyMax: snapshot.sceneLatencies.max(),
            notPresentedFrames: snapshot.framesNotPresented,
            lateFrames: snapshot.lateFrames,
            callbackP50: Percentile.value(snapshot.callbackDurations, 0.5),
            callbackP95: Percentile.value(snapshot.callbackDurations, 0.95)
        )
    }
}
