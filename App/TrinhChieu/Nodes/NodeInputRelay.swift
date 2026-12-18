import CoreModel
import CoreVideo
import Foundation
import IOSurface
import Metal
import NodeSync
import QuartzCore
import RenderEngine
import os

/// Chuyển tiếp Nguồn vào (ô Zoom, Sân khấu Zoom, camera, chụp cửa sổ) sang máy con (TM.9, máy chủ). Ngoài luồng chính
/// và ngoài vòng dựng hình: mọi việc chạy trên hàng đợi riêng ``queue`` theo nhịp 30 (hay 15) khung/giây.
///
/// Mỗi nguồn trong kế hoạch (``NodeInputPlanner``, tối đa 4) một ``NodeInputEncoder`` (H.264 phần cứng). Mỗi nhịp đọc
/// `InputFrameHub.source(id)?.latestFrame()` (chỉ đọc dưới khoá của nguồn), khung trùng mốc giờ thì bỏ (đứng hình thì
/// gửi nhịp 2 giây một lần), khung có IOSurface thì bọc thành `CVPixelBuffer` không chép; không có thì chép GPU sang
/// một IOSurface của bể riêng. Không máy con nào mở luồng của nguồn thì không nén. Bản ghi đi qua ``NodeInputFanout``
/// (lõi): mỗi kết nối một hàng chờ, chậm thì bỏ khung. Lỗi bộ nén hay nguồn biến mất chỉ tắt chuyển tiếp nguồn đó;
/// lỗi bộ nén thì thử lại sau ``failureCooldown`` giây. Không đụng đầu ra của máy chủ.
final class NodeInputRelay: @unchecked Sendable {
    /// Thử lại bộ nén của nguồn vừa lỗi sau chừng này giây.
    static let failureCooldown: CFTimeInterval = 30

    let fanout: NodeInputFanout
    private let hub: InputFrameHub
    private let queue = DispatchQueue(label: "app.trinhchieu.node.relay", qos: .userInitiated)
    private let logger = Logger(.node, "InputRelay")
    private let copier = NodeInputSurfaceCopier()

    // Chỉ đọc ghi trên `queue`.
    private var timer: (any DispatchSourceTimer)?
    private var plan: [InputSourceID] = []
    private var adjusts: [InputSourceID: SourceAdjust] = [:]
    private var frameRate = NodeInputBudget.fullFrameRate
    private var streams: [InputSourceID: Stream] = [:]
    private var failedUntil: [InputSourceID: CFTimeInterval] = [:]
    private var lastPTS: UInt64 = 0

    // Đọc từ luồng khác: dưới `lock`.
    private let lock = NSLock()
    private var keyFrameRequests: Set<InputSourceID> = []
    private var published = NodeInputs.none
    private var failures: Set<InputSourceID> = []

    private final class Stream {
        let encoder: NodeInputEncoder
        let sourceWidth: Int
        let sourceHeight: Int
        var lastTimestamp: CFTimeInterval = -1
        var lastSentAt: CFTimeInterval = 0

        init(encoder: NodeInputEncoder, sourceWidth: Int, sourceHeight: Int) {
            self.encoder = encoder
            self.sourceWidth = sourceWidth
            self.sourceHeight = sourceHeight
        }
    }

    init(hub: InputFrameHub) {
        self.hub = hub
        let requests = KeyFrameMailbox()
        fanout = NodeInputFanout(clock: { CACurrentMediaTime() }, onKeyFrameRequest: { requests.add($0) })
        requests.relay = self
    }

    deinit {
        timer?.cancel()
    }

    /// Bắt đầu nhịp. Gọi một lần khi máy chủ của máy con bật.
    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            scheduleTimer()
        }
    }

    /// Dừng hẳn: đóng mọi phiên nén và mọi kết nối của máy con.
    func stop() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
            for stream in streams.values { stream.encoder.invalidate() }
            streams = [:]
            plan = []
            fanout.closeAll()
            lock.withLock {
                published = .none
                failures = []
            }
        }
    }

    /// Kế hoạch mới (nhịp 1 giây của ``NodeBridge``): nguồn cần chuyển tiếp, chỉnh hình theo nguồn, nhịp khung.
    func update(plan next: [InputSourceID], adjusts nextAdjusts: [InputSourceID: SourceAdjust], frameRate nextRate: Int)
    {
        queue.async { [self] in
            plan = next
            adjusts = nextAdjusts
            for id in Array(streams.keys) where !next.contains(id) {
                streams.removeValue(forKey: id)?.encoder.invalidate()
            }
            if nextRate != frameRate {
                frameRate = nextRate
                for stream in streams.values { stream.encoder.setFrameRate(nextRate) }
                scheduleTimer()
            }
        }
    }

    /// Danh sách nguồn đang sẵn sàng (cho sự kiện `inputs`).
    var inputs: NodeInputs { lock.withLock { published } }

    /// Nguồn bộ nén vừa lỗi (cảnh báo nhẹ).
    var failedSources: Set<InputSourceID> { lock.withLock { failures } }

    fileprivate func requestKeyFrame(_ id: InputSourceID) {
        lock.withLock { _ = keyFrameRequests.insert(id) }
    }

    // MARK: - Nhịp (trên `queue`)

    private func scheduleTimer() {
        timer?.cancel()
        let source = DispatchSource.makeTimerSource(queue: queue)
        let interval = 1.0 / Double(max(frameRate, 1))
        source.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(2))
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.resume()
    }

    private func tick() {
        let now = CACurrentMediaTime()
        var items: [NodeInputItem] = []
        for id in plan {
            if let until = failedUntil[id] {
                guard now >= until else { continue }
                failedUntil[id] = nil
                lock.withLock { _ = failures.remove(id) }
            }
            guard let source = hub.source(id) else {
                // Nguồn biến mất (camera rút, Zoom tắt): đóng phiên; có lại thì tự mở lại.
                streams.removeValue(forKey: id)?.encoder.invalidate()
                continue
            }
            guard let frame = source.latestFrame() else {
                if let stream = streams[id] {
                    // Mất hình mà nguồn còn: giữ phiên, giữ đường sống bằng nhịp.
                    heartbeatIfDue(id, stream: stream, now: now)
                    items.append(item(id, stream: stream))
                }
                continue
            }
            guard let stream = stream(for: id, frame: frame, now: now) else { continue }
            items.append(item(id, stream: stream))
            guard fanout.subscriberCount(id) > 0 else { continue }
            if frame.timestamp == stream.lastTimestamp {
                heartbeatIfDue(id, stream: stream, now: now)
                continue
            }
            guard let pixelBuffer = pixelBuffer(of: frame) else { continue }
            stream.lastTimestamp = frame.timestamp
            stream.lastSentAt = now
            let forceKey = lock.withLock { keyFrameRequests.remove(id) != nil }
            stream.encoder.encode(pixelBuffer, pts: nextPTS(), forceKeyFrame: forceKey)
        }
        publish(items.sorted { $0.id < $1.id })
    }

    private func item(_ id: InputSourceID, stream: Stream) -> NodeInputItem {
        NodeInputItem(
            id: id, width: stream.encoder.width, height: stream.encoder.height, fps: frameRate, adjust: adjusts[id])
    }

    private func publish(_ items: [NodeInputItem]) {
        let next = NodeInputs(items: items)
        let changed: Bool = lock.withLock {
            guard next != published else { return false }
            published = next
            return true
        }
        if changed {
            fanout.setAvailable(next.ids)
        }
    }

    private func heartbeatIfDue(_ id: InputSourceID, stream: Stream, now: CFTimeInterval) {
        guard now - stream.lastSentAt >= NodeInputBudget.heartbeatInterval, fanout.subscriberCount(id) > 0 else {
            return
        }
        stream.lastSentAt = now
        fanout.publish(.heartbeat(pts: nextPTS()), source: id)
    }

    /// Mili giây theo đồng hồ máy chủ, tăng dần (bộ nén đòi `pts` tăng).
    private func nextPTS() -> UInt64 {
        let wall = UInt64(max(Date().timeIntervalSince1970 * 1000, 0))
        lastPTS = max(wall, lastPTS + 1)
        return lastPTS
    }

    /// Phiên nén của nguồn, tạo lại khi cỡ nguồn đổi. Tạo lỗi thì tắt nguồn đó một lúc.
    private func stream(for id: InputSourceID, frame: InputFrame, now: CFTimeInterval) -> Stream? {
        let width = frame.texture.width
        let height = frame.texture.height
        if let stream = streams[id], stream.sourceWidth == width, stream.sourceHeight == height {
            return stream
        }
        streams.removeValue(forKey: id)?.encoder.invalidate()
        guard let size = NodeInputBudget.targetSize(width: width, height: height) else { return nil }
        let fanout = fanout
        let encoder = NodeInputEncoder(
            width: size.width, height: size.height, bitRate: NodeInputBudget.bitRate(for: id), frameRate: frameRate,
            onRecord: { record in fanout.publish(record, source: id) },
            onFailure: { [weak self] status in
                self?.queue.async { self?.markFailed(id, status: status) }
            })
        guard let encoder else {
            markFailed(id, status: nil)
            return nil
        }
        let stream = Stream(encoder: encoder, sourceWidth: width, sourceHeight: height)
        streams[id] = stream
        requestKeyFrame(id)
        logger.notice(
            "Chuyển tiếp nguồn \(id.rawValue, privacy: .public): \(size.width, privacy: .public)×\(size.height, privacy: .public)"
        )
        return stream
    }

    private func markFailed(_ id: InputSourceID, status: OSStatus?) {
        streams.removeValue(forKey: id)?.encoder.invalidate()
        failedUntil[id] = CACurrentMediaTime() + Self.failureCooldown
        lock.withLock { _ = failures.insert(id) }
        let code = status.map { String($0) } ?? "không có bộ nén phần cứng"
        logger.warning(
            "Tắt chuyển tiếp nguồn \(id.rawValue, privacy: .public) (\(code, privacy: .public)); thử lại sau 30 giây")
    }

    private func pixelBuffer(of frame: InputFrame) -> CVPixelBuffer? {
        if let surface = frame.texture.iosurface {
            var out: Unmanaged<CVPixelBuffer>?
            guard CVPixelBufferCreateWithIOSurface(kCFAllocatorDefault, surface, nil, &out) == kCVReturnSuccess,
                let buffer = out?.takeRetainedValue()
            else {
                return nil
            }
            return buffer
        }
        return copier.copy(frame.texture)
    }
}

/// Nhận lời xin khung khoá của ``NodeInputFanout`` (gọi từ luồng bất kỳ) trước khi bộ chuyển tiếp dựng xong.
private final class KeyFrameMailbox: @unchecked Sendable {
    weak var relay: NodeInputRelay?

    func add(_ id: InputSourceID) {
        relay?.requestKeyFrame(id)
    }
}

/// Chép GPU một texture không có IOSurface sang `CVPixelBuffer` IOSurface của bể riêng (đường dự phòng; camera, Zoom,
/// chụp cửa sổ thường đã có IOSurface). Chỉ gọi trên hàng đợi của bộ chuyển tiếp; chờ GPU xong ở đó, không ở luồng
/// chính hay vòng dựng hình.
private final class NodeInputSurfaceCopier {
    private let device = MTLCreateSystemDefaultDevice()
    private lazy var commandQueue = device?.makeCommandQueue()
    private var cache: CVMetalTextureCache?
    private var pool: CVPixelBufferPool?
    private var poolSize: (width: Int, height: Int) = (0, 0)

    func copy(_ texture: any MTLTexture) -> CVPixelBuffer? {
        guard texture.pixelFormat == .bgra8Unorm, let device, let commandQueue else { return nil }
        let width = texture.width
        let height = texture.height
        if cache == nil {
            var created: CVMetalTextureCache?
            guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &created) == kCVReturnSuccess
            else {
                return nil
            }
            cache = created
        }
        if pool == nil || poolSize != (width, height) {
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ]
            var created: CVPixelBufferPool?
            guard
                CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &created)
                    == kCVReturnSuccess
            else {
                return nil
            }
            pool = created
            poolSize = (width, height)
        }
        guard let pool, let cache else { return nil }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
            let buffer
        else {
            return nil
        }
        var wrapped: CVMetalTexture?
        guard
            CVMetalTextureCacheCreateTextureFromImage(
                kCFAllocatorDefault, cache, buffer, nil, .bgra8Unorm, width, height, 0, &wrapped) == kCVReturnSuccess,
            let wrapped, let target = CVMetalTextureGetTexture(wrapped),
            let commands = commandQueue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder()
        else {
            return nil
        }
        blit.copy(from: texture, to: target)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return commands.status == .completed ? buffer : nil
    }
}
