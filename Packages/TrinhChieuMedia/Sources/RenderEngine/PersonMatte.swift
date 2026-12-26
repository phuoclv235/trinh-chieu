import CoreModel
import CoreVideo
import Foundation
import Metal
import QuartzCore
@preconcurrency import Vision
import os

// Bộ tách người (TV.5 PR 2, `plans/giai-doan-3/TV.5-tach-nen-nguoi.md` mục 4): mỗi camera đang được xin tách một hàng
// đợi riêng, lấy khung camera mới nhất (bỏ khung cũ, không xếp hàng), chạy Vision person segmentation ở mức do
// ``CutoutGovernor`` chỉ định, làm mượt mặt nạ theo thời gian rồi chép lên texture một kênh. Lõi dựng hình đọc mặt nạ
// mới nhất qua ``InputFrameHub/latestMatte(for:at:)``: không khoá lâu, không chờ.

/// Một khung camera dạng đệm (cho Vision), cùng mốc giờ với ``InputFrame``.
public struct CameraPixelFrame: @unchecked Sendable {
    public let buffer: CVPixelBuffer
    public let timestamp: CFTimeInterval

    public init(buffer: CVPixelBuffer, timestamp: CFTimeInterval) {
        self.buffer = buffer
        self.timestamp = timestamp
    }
}

/// Nguồn có đệm khung cho bộ tách người (camera).
public protocol PixelBufferFrameSource: AnyObject, Sendable {
    func latestPixelBuffer() -> CameraPixelFrame?
}

/// Phép tính thuần của bộ tách: trộn theo thời gian, mờ dần, ngưỡng viền. Tách riêng để test không cần GPU.
public enum MatteMath {
    /// Trộn mặt nạ mới vào mặt nạ trước, tại chỗ: `previous = previous * (1 - weight) + new * weight`. Cỡ khác nhau thì
    /// lấy mặt nạ mới.
    public static func blend(previous: inout [UInt8], new: [UInt8], weight: Double) {
        guard previous.count == new.count, weight < 1 else {
            previous = new
            return
        }
        let w = UInt32(max(0, min(1, weight)) * 256)
        let keep = 256 - w
        for index in previous.indices {
            previous[index] = UInt8((UInt32(previous[index]) * keep + UInt32(new[index]) * w) >> 8)
        }
    }

    /// Mức trộn mặt nạ ở thời điểm `time`: lên dần từ `since` khi đang tách, xuống dần khi thôi, trong `fade` giây.
    public static func strength(active: Bool, since: CFTimeInterval, time: CFTimeInterval, fade: Double) -> Float {
        let elapsed = max(0, time - since)
        let progress = fade > 0 ? min(1, elapsed / fade) : 1
        return Float(active ? progress : 1 - progress)
    }

    /// Ngưỡng viền trên giá trị mặt nạ, suy từ độ mềm và độ co viền (theo tỉ lệ bề ngang mặt nạ): co viền đẩy tâm
    /// ngưỡng lên trên 0,5, mềm viền nới khoảng giữa hai ngưỡng. Xấp xỉ; chốt số khi có đoạn quay thật.
    public static func edge(tuning: CutoutTuning) -> (lo: Float, hi: Float) {
        let center = min(0.9, 0.5 + tuning.edgeInset * 25)
        let half = max(0.02, min(0.45, tuning.edgeSoftness * 25))
        return (Float(max(0, center - half)), Float(min(1, center + half)))
    }
}

/// Bộ tách người của mọi camera. Bên gắn (``CaptureSourcesController``) đặt nhu cầu và áp lực; luồng vẽ đọc mặt nạ.
public final class PersonMatteEngine: @unchecked Sendable {
    private let device: any MTLDevice
    private let sources: @Sendable (InputSourceID) -> (any PixelBufferFrameSource)?
    private let tuning: CutoutTuning
    private let workers = OSAllocatedUnfairLock<[InputSourceID: PersonMatteWorker]>(initialState: [:])
    private let pressureLock = OSAllocatedUnfairLock<OutputPressure>(initialState: .normal)
    private let logger = Logger(.media, "PersonMatte")
    /// Gọi trên luồng nền khi lời báo của một camera đổi.
    public var onNotice: (@Sendable (InputSourceID, CutoutNotice?) -> Void)?

    public init(
        device: any MTLDevice, tuning: CutoutTuning = .standard,
        sources: @escaping @Sendable (InputSourceID) -> (any PixelBufferFrameSource)?
    ) {
        self.device = device
        self.tuning = tuning
        self.sources = sources
    }

    /// Áp lực đầu ra chính hiện tại (``OutputPressureMeter``).
    public var pressure: OutputPressure {
        get { pressureLock.withLock { $0 } }
        set { pressureLock.withLock { $0 = newValue } }
    }

    /// Camera đang được xin tách (mã thật, ``InputDemand/cutouts(in:)``) và mức trần của từng camera. Camera mới thì
    /// chạy; camera hết nhu cầu thì dừng sau 2 giây (đổi trang qua lại không làm tắt bật liên tục).
    public func setDemand(_ ids: Set<InputSourceID>, ceilings: [InputSourceID: CutoutQuality]) {
        let toStart: [PersonMatteWorker] = workers.withLock { current in
            var started: [PersonMatteWorker] = []
            for id in ids {
                let ceiling = ceilings[id] ?? .balanced
                if let worker = current[id], worker.ceiling == ceiling {
                    worker.keep()
                    continue
                }
                current[id]?.stop()
                let worker = PersonMatteWorker(
                    id: id, ceiling: ceiling, tuning: tuning, device: device, engine: self, logger: logger)
                current[id] = worker
                started.append(worker)
            }
            for (id, worker) in current where !ids.contains(id) {
                worker.release(after: CaptureSupervisor.lingerSeconds)
            }
            return started
        }
        for worker in toStart {
            // Bộ tách mới (camera mới hay đổi mức) bắt đầu lại bộ điều tiết: xoá cảnh báo cũ của camera đó.
            noticeChanged(worker.id, nil)
            worker.start()
        }
    }

    /// Dừng mọi bộ tách (thoát ứng dụng).
    public func stopAll() {
        let all = workers.withLock { current -> [PersonMatteWorker] in
            let all = Array(current.values)
            current = [:]
            return all
        }
        for worker in all {
            worker.stop()
        }
    }

    public func latestMatte(for id: InputSourceID, at time: CFTimeInterval) -> InputMatte? {
        workers.withLock { $0[id] }?.matte(at: time)
    }

    func source(_ id: InputSourceID) -> (any PixelBufferFrameSource)? {
        sources(id)
    }

    func workerStopped(_ worker: PersonMatteWorker) {
        let removed = workers.withLock { current -> Bool in
            guard current[worker.id] === worker else { return false }
            current[worker.id] = nil
            return true
        }
        if removed { noticeChanged(worker.id, nil) }
    }

    func noticeChanged(_ id: InputSourceID, _ notice: CutoutNotice?) {
        if let notice {
            logger.notice("Tách nền \(id.rawValue, privacy: .public): \(notice.rawValue, privacy: .public)")
        }
        onNotice?(id, notice)
    }
}

/// Bộ tách người của một camera: một hàng đợi riêng, nhịp 30 lần mỗi giây, mỗi lúc tối đa một lần gọi Vision.
final class PersonMatteWorker: @unchecked Sendable {
    let id: InputSourceID
    let ceiling: CutoutQuality
    private let tuning: CutoutTuning
    private let device: any MTLDevice
    private weak var engine: PersonMatteEngine?
    private let logger: Logger
    private let queue: DispatchQueue
    /// Bộ hẹn giờ có khoá: `start` và `stop` được gọi từ nhiều luồng (đổi nhu cầu, gỡ camera, thoát app); ghi không khoá
    /// có thể làm văng khi gỡ camera (dò lỗi 25/12, M21).
    private let timer = OSAllocatedUnfairLock<(any DispatchSourceTimer)?>(uncheckedState: nil)

    // Chỉ đọc ghi trên `queue`.
    private var governor: CutoutGovernor
    private var lastFrameTimestamp: CFTimeInterval = -1
    private var tick = 0
    /// Mức đã chạy ít nhất một lần. Lần gọi Vision đầu của mỗi mức nạp mô hình, đo trên Mac mini M4 mất 0,06 đến 1
    /// giây: không tính lần đó vào bộ điều tiết, kẻo vừa bật đã bị hạ mức.
    private var warmed: Set<CutoutQuality> = []
    private var smoothed: [UInt8] = []
    private var smoothedSize = (width: 0, height: 0)
    private var ring: [any MTLTexture] = []
    private var ringIndex = 0
    private var lastNotice: CutoutNotice?
    private let startedAt = CACurrentMediaTime()

    /// `any MTLTexture` không Sendable; chỉ đọc ghi qua `published` (có khoá), và texture đã đăng thì
    /// không bị ghi lại cho tới khi vòng ba texture quay hết, nên đánh dấu không kiểm là an toàn.
    private struct Published: @unchecked Sendable {
        var texture: (any MTLTexture)?
        /// Đang tách (có mặt nạ mới, bậc khác nguyên khung).
        var active = false
        /// Lúc `active` đổi gần nhất, để tính mờ dần.
        var since: CFTimeInterval = 0
        var releaseAt: CFTimeInterval?
    }

    private let published = OSAllocatedUnfairLock<Published>(initialState: Published())
    private let edge: (lo: Float, hi: Float)

    init(
        id: InputSourceID, ceiling: CutoutQuality, tuning: CutoutTuning, device: any MTLDevice,
        engine: PersonMatteEngine, logger: Logger
    ) {
        self.id = id
        self.ceiling = ceiling
        self.tuning = tuning
        self.device = device
        self.engine = engine
        self.logger = logger
        governor = CutoutGovernor(ceiling: ceiling, tuning: tuning)
        edge = MatteMath.edge(tuning: tuning)
        queue = DispatchQueue(label: "app.trinhchieu.matte.\(id.rawValue)", qos: .userInitiated)
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33), leeway: .milliseconds(4))
        timer.setEventHandler { [weak self] in self?.step() }
        let previous = self.timer.withLockUnchecked { current in
            defer { current = timer }
            return current
        }
        previous?.cancel()
        timer.resume()
    }

    func stop() {
        let current = timer.withLockUnchecked { current in
            defer { current = nil }
            return current
        }
        current?.cancel()
    }

    /// Vẫn còn nhu cầu: huỷ hẹn dừng.
    func keep() {
        published.withLock { $0.releaseAt = nil }
    }

    /// Hết nhu cầu: dừng sau `delay` giây nếu không được gọi lại.
    func release(after delay: Double) {
        published.withLock { state in
            if state.releaseAt == nil {
                state.releaseAt = CACurrentMediaTime() + delay
            }
        }
    }

    func matte(at time: CFTimeInterval) -> InputMatte? {
        let state = published.withLock { $0 }
        guard let texture = state.texture else { return nil }
        let strength = MatteMath.strength(
            active: state.active, since: state.since, time: time, fade: tuning.crossfade.inSeconds)
        return InputMatte(texture: texture, strength: strength, edge: edge)
    }

    // MARK: - Trên hàng đợi riêng

    private func step() {
        let now = CACurrentMediaTime()
        if let releaseAt = published.withLock({ $0.releaseAt }), now >= releaseAt {
            stop()
            engine?.workerStopped(self)
            return
        }
        let clock = Duration.seconds(now - startedAt)
        let pressure = engine?.pressure ?? .normal
        tick &+= 1
        let level = governor.level
        guard level.separates, let quality = level.quality else {
            // Nguyên khung: vẫn báo áp lực để bộ điều tiết tự thử lại khi máy rảnh.
            governor.observe(CutoutSample(duration: .zero, pressure: pressure), now: clock)
            setActive(false, at: now)
            publishNotice()
            return
        }
        guard tick % level.frameStride == 0, let frame = engine?.source(id)?.latestPixelBuffer(),
            frame.timestamp != lastFrameTimestamp
        else { return }
        lastFrameTimestamp = frame.timestamp
        let started = CACurrentMediaTime()
        let mask = segment(frame.buffer, quality: quality)
        let finished = CACurrentMediaTime()
        let duration = finished - started
        let failed = mask == nil || duration > 0.1
        if let mask, upload(mask) {
            setActive(true, at: finished)
        }
        let isWarmUp = warmed.insert(quality).inserted && mask != nil
        governor.observe(
            isWarmUp
                ? CutoutSample(duration: .zero, pressure: pressure)
                : CutoutSample(
                    duration: .seconds(duration), maskAge: .seconds(max(0, finished - frame.timestamp)),
                    failed: failed, pressure: pressure),
            now: clock)
        if !governor.level.separates {
            setActive(false, at: finished)
        }
        publishNotice()
    }

    private func setActive(_ active: Bool, at time: CFTimeInterval) {
        published.withLock { state in
            guard state.active != active else { return }
            // Đang mờ dở thì bắt đầu chiều ngược từ đúng mức hiện tại, không nhảy.
            let current = MatteMath.strength(
                active: state.active, since: state.since, time: time, fade: tuning.crossfade.inSeconds)
            let fade = tuning.crossfade.inSeconds
            let remaining = Double(active ? current : 1 - current) * fade
            state.since = time - remaining
            state.active = active
        }
    }

    private func publishNotice() {
        let notice = governor.notice
        guard notice != lastNotice else { return }
        lastNotice = notice
        engine?.noticeChanged(id, notice)
    }

    /// Mặt nạ một kênh (0...255) cỡ do Vision chọn; `nil` khi Vision lỗi.
    private func segment(_ buffer: CVPixelBuffer, quality: CutoutQuality) -> (bytes: [UInt8], width: Int, height: Int)?
    {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = quality == .fast ? .fast : .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, options: [:])
        do {
            try handler.perform([request])
        } catch {
            let reason = error.localizedDescription
            logger.error("Vision lỗi \(self.id.rawValue, privacy: .public): \(reason, privacy: .public)")
            return nil
        }
        guard let observation = request.results?.first else { return nil }
        return Self.bytes(of: observation.pixelBuffer)
    }

    /// Chép đệm một kênh ra mảng liền (bỏ phần đệm cuối dòng).
    static func bytes(of buffer: CVPixelBuffer) -> (bytes: [UInt8], width: Int, height: Int)? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8 else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        guard width > 0, height > 0, width <= 4096, height <= 4096, rowBytes >= width,
            let base = CVPixelBufferGetBaseAddress(buffer)
        else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height)
        let source = base.assumingMemoryBound(to: UInt8.self)
        bytes.withUnsafeMutableBufferPointer { target in
            guard let destination = target.baseAddress else { return }
            for row in 0..<height {
                (destination + row * width).update(from: source + row * rowBytes, count: width)
            }
        }
        return (bytes, width, height)
    }

    /// Trộn với mặt nạ trước rồi chép vào tấm kế của vòng ba texture. `false`: không tạo được texture.
    private func upload(_ mask: (bytes: [UInt8], width: Int, height: Int)) -> Bool {
        if smoothedSize != (mask.width, mask.height) {
            smoothed = mask.bytes
            smoothedSize = (mask.width, mask.height)
            ring = []
        } else {
            MatteMath.blend(previous: &smoothed, new: mask.bytes, weight: 1 - tuning.maskBlend)
        }
        if ring.isEmpty {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .r8Unorm, width: mask.width, height: mask.height, mipmapped: false)
            descriptor.usage = .shaderRead
            descriptor.storageMode = .shared
            ring = (0..<3).compactMap { _ in device.makeTexture(descriptor: descriptor) }
            guard ring.count == 3 else {
                ring = []
                return false
            }
        }
        ringIndex = (ringIndex + 1) % ring.count
        let texture = ring[ringIndex]
        smoothed.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, mask.width, mask.height), mipmapLevel: 0, withBytes: base,
                bytesPerRow: mask.width)
        }
        // `any MTLTexture` không Sendable; khoá vẫn bảo vệ trạng thái nên dùng bản không kiểm.
        published.withLockUnchecked { $0.texture = texture }
        return true
    }
}

extension Duration {
    /// Số giây dạng `Double`.
    var inSeconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
