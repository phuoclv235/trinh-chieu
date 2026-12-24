import CoreModel
import CoreVideo
import Foundation
import NodeSync
import QuartzCore
import RenderEngine
import os

/// Bộ nén thứ hai của mỗi Nguồn vào, cho máy con đường xa (TM.17, máy chủ): HEVC phần cứng tới 1080p, bậc do
/// ``NodeFarInputPlanner`` (lõi) chọn mỗi giây. Tách khỏi ``NodeInputRelay`` với hàng đợi và nhịp riêng: bộ nén đường xa
/// chậm hay lỗi không đụng máy con mạng nội bộ, không đụng đầu ra của máy chủ.
///
/// Chỉ dựng bộ nén khi có kết nối `?profile=far`, đóng sau ``closeDelay`` giây không còn ai. Đổi tốc độ, nhịp trong cùng
/// cỡ thì đặt lại thuộc tính; đổi cỡ hay kiểu nén thì dựng phiên mới ở ``sessionQueue`` có thời hạn, phiên cũ chạy tới khi
/// phiên mới sẵn sàng. Không dựng được, quá hạn hay lỗi 3 khung liền: thôi mời hồ sơ `far` của nguồn đó 30 giây, máy con
/// về hồ sơ mạng nội bộ. HEVC không dựng được thì cả nhóm dùng H.264 một lúc (``isHEVCUnavailable``).
final class NodeFarInputRelay: @unchecked Sendable {
    /// Dựng phiên nén quá chừng này giây là coi như hỏng.
    static let setupDeadline: CFTimeInterval = 5
    static let closeDelay: CFTimeInterval = NodeInputSubscriptions.closeDelay
    static let maxErrors = 3
    static let maxUnanswered = 2
    /// HEVC không dựng được thì thử lại sau chừng này giây.
    static let hevcRetry: CFTimeInterval = 600

    private let hub: InputFrameHub
    private let fanout: NodeInputFanout
    private let keyFrames: NodeFarKeyFrameBox
    private let queue = DispatchQueue(label: "app.trinhchieu.node.relay.far", qos: .userInitiated)
    /// Dựng và huỷ phiên của VideoToolbox: có thể chậm hay treo nên không nằm trên ``queue``.
    private let sessionQueue = DispatchQueue(
        label: "app.trinhchieu.node.relay.far.session", qos: .userInitiated, attributes: .concurrent)
    private let logger = Logger(.node, "FarInputRelay")
    private let copier = NodeInputSurfaceCopier()

    // Chỉ đọc ghi trên `queue`.
    private var timer: (any DispatchSourceTimer)?
    private var offered: Set<InputSourceID> = []
    private var targets: [InputSourceID: NodeInputFar] = [:]
    private var streams: [InputSourceID: Stream] = [:]
    private var setups: [InputSourceID: Setup] = [:]
    /// Lượt dựng chưa trả lời, kể cả đã quá hạn; đủ ``maxUnanswered`` thì không dựng thêm cho nguồn đó.
    private var unanswered: [InputSourceID: Int] = [:]
    private var failedUntil: [InputSourceID: CFTimeInterval] = [:]
    private var hevcBlockedUntil: CFTimeInterval?
    private var lastSetup = 0
    /// Lượt dựng của phiên đang dùng, để lỗi của phiên cũ không tắt phiên mới.
    private var streamTokens: [InputSourceID: Int] = [:]
    private var lastPTS: UInt64 = 0

    // Đọc từ luồng khác: dưới `lock`.
    private let lock = NSLock()
    private var failures: Set<InputSourceID> = []
    private var hevcBlocked = false

    private final class Stream {
        let encoder: NodeInputEncoder
        var bitRate: Int
        var fps: Int
        var lastTimestamp: CFTimeInterval = -1
        var lastSentAt: CFTimeInterval = 0
        var lastHeardAt: CFTimeInterval

        init(encoder: NodeInputEncoder, bitRate: Int, fps: Int, now: CFTimeInterval) {
            self.encoder = encoder
            self.bitRate = bitRate
            self.fps = fps
            lastHeardAt = now
        }

        func matches(_ far: NodeInputFar) -> Bool {
            encoder.width == far.width && encoder.height == far.height && encoder.codec == far.codec
        }

        /// Đổi trong cùng phiên.
        func apply(bitRate nextBitRate: Int, fps nextFPS: Int) {
            if nextBitRate != bitRate, nextBitRate > 0 {
                bitRate = nextBitRate
                encoder.setBitRate(nextBitRate)
            }
            if nextFPS != fps, nextFPS > 0 {
                fps = nextFPS
                encoder.setFrameRate(nextFPS)
            }
        }
    }

    private struct Setup {
        var id: Int
        var far: NodeInputFar
        var startedAt: CFTimeInterval
    }

    init(hub: InputFrameHub, fanout: NodeInputFanout, keyFrames: NodeFarKeyFrameBox) {
        self.hub = hub
        self.fanout = fanout
        self.keyFrames = keyFrames
    }

    deinit {
        timer?.cancel()
    }

    /// Nguồn đang bị giữ lại vì bộ nén `far` vừa lỗi (``NodeFarInputPlanner/step(_:held:lanPixelRate:isReduced:now:)``).
    var failedSources: Set<InputSourceID> { lock.withLock { failures } }

    /// Máy này đang không dựng được bộ nén HEVC: kế hoạch dùng H.264.
    var isHEVCUnavailable: Bool { lock.withLock { hevcBlocked } }

    /// Kế hoạch mới (nhịp 1 giây của ``NodeBridge``).
    func update(_ plan: NodeFarInputPlanner.Plan) {
        queue.async { [self] in
            let now = CACurrentMediaTime()
            expire(now)
            offered = plan.streaming
            targets = plan.far.filter { !$0.value.paused && plan.streaming.contains($0.key) }
            offer()
            for id in Array(streams.keys) where targets[id] == nil {
                close(id, reason: String(localized: "thôi gửi"))
            }
            for id in Array(setups.keys) where targets[id] == nil {
                setups[id] = nil
            }
            if targets.isEmpty {
                timer?.cancel()
                timer = nil
            } else if timer == nil {
                startTimer()
            }
        }
    }

    /// Dừng hẳn. Kết nối của máy con do ``NodeInputRelay/stop()`` đóng.
    func stop() {
        update(NodeFarInputPlanner.Plan())
    }

    // MARK: - Nhịp (trên `queue`)

    private func startTimer() {
        let source = DispatchSource.makeTimerSource(queue: queue)
        let interval = 1.0 / Double(NodeInputBudget.fullFrameRate)
        source.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(2))
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.resume()
    }

    private func expire(_ now: CFTimeInterval) {
        let done = failedUntil.filter { now >= $0.value }.map(\.key)
        for id in done { failedUntil[id] = nil }
        var retriesHEVC = false
        if let until = hevcBlockedUntil, now >= until {
            hevcBlockedUntil = nil
            retriesHEVC = true
        }
        guard !done.isEmpty || retriesHEVC else { return }
        lock.withLock {
            failures.subtract(done)
            if retriesHEVC { hevcBlocked = false }
        }
    }

    /// Nguồn vừa lỗi thì máy con xin `far` nhận `409` ngay, không chờ kế hoạch sau.
    private func offer() {
        fanout.setFarAvailable(offered.subtracting(failedUntil.keys))
    }

    private func tick() {
        let now = CACurrentMediaTime()
        for (id, far) in targets where failedUntil[id] == nil {
            step(id, far: far, now: now)
        }
    }

    private func step(_ id: InputSourceID, far: NodeInputFar, now: CFTimeInterval) {
        if let setup = setups[id], now - setup.startedAt > Self.setupDeadline {
            setups[id] = nil
            if setup.far.codec == .hevc { blockHEVC(now) }
            markFailed(id, reason: String(localized: "dựng bộ nén quá hạn"), now: now)
            return
        }
        guard fanout.subscriberCount(id, profile: .far) > 0 else {
            if let stream = streams[id], now - stream.lastHeardAt >= Self.closeDelay {
                close(id, reason: String(localized: "không còn máy con nhận"))
            }
            return
        }
        streams[id]?.lastHeardAt = now
        prepare(id, far: far, now: now)
        guard let stream = streams[id] else { return }
        guard let frame = hub.source(id)?.latestFrame(), frame.timestamp != stream.lastTimestamp else {
            // Mất hình hay hình đứng: giữ đường sống bằng nhịp.
            if now - stream.lastSentAt >= NodeInputBudget.heartbeatInterval {
                stream.lastSentAt = now
                fanout.publish(.heartbeat(pts: nextPTS()), source: id, profile: .far)
            }
            return
        }
        // Bậc 15 khung/giây: bỏ xen kẽ khung của nhịp 30. Trừ hao độ rung của nhịp.
        guard now - stream.lastSentAt >= 1 / Double(max(stream.fps, 1)) - 0.012 else { return }
        guard let pixelBuffer = nodeInputPixelBuffer(of: frame, copier: copier) else { return }
        stream.lastTimestamp = frame.timestamp
        stream.lastSentAt = now
        stream.encoder.encode(pixelBuffer, pts: nextPTS(), forceKeyFrame: keyFrames.take(id, now: now))
    }

    /// Đưa bộ nén của nguồn về đúng bậc: đổi tại chỗ, hay bắt đầu dựng phiên mới.
    private func prepare(_ id: InputSourceID, far: NodeInputFar, now: CFTimeInterval) {
        if let stream = streams[id] {
            // Đang chờ phiên cỡ khác thì phiên cũ cũng theo tốc độ mới: hạ bậc phải nhẹ đường ngay.
            stream.apply(bitRate: far.bitrate, fps: far.fps)
            if stream.matches(far) {
                setups[id] = nil
                return
            }
        }
        if let setup = setups[id], setup.far.width == far.width, setup.far.height == far.height,
            setup.far.codec == far.codec
        {
            return
        }
        // HEVC vừa bị chặn: kế hoạch kế sẽ là H.264.
        guard far.codec != .hevc || hevcBlockedUntil == nil else { return }
        guard (unanswered[id] ?? 0) < Self.maxUnanswered else {
            if streams[id] == nil { markFailed(id, reason: "bộ nén đang treo", now: now) }
            return
        }
        lastSetup += 1
        let setup = Setup(id: lastSetup, far: far, startedAt: now)
        setups[id] = setup
        unanswered[id, default: 0] += 1
        let fanout = fanout
        let queue = queue
        let token = setup.id
        sessionQueue.async { [weak self] in
            let encoder = NodeInputEncoder(
                width: far.width, height: far.height, bitRate: far.bitrate, frameRate: far.fps, codec: far.codec,
                limitsBurst: true, maxErrors: Self.maxErrors, callbackQueue: queue,
                onRecord: { record in fanout.publish(record, source: id, profile: .far) },
                onFailure: { [weak self] status in
                    queue.async { [weak self] in self?.encoderFailed(id, setup: token, status: status) }
                })
            queue.async { [weak self] in
                guard let self else {
                    encoder?.invalidate()
                    return
                }
                self.finish(id, setup: token, far: far, encoder: encoder)
            }
        }
    }

    private func finish(_ id: InputSourceID, setup token: Int, far: NodeInputFar, encoder: NodeInputEncoder?) {
        let waiting = (unanswered[id] ?? 1) - 1
        unanswered[id] = waiting > 0 ? waiting : nil
        guard setups[id]?.id == token else {
            // Tới muộn, hay kế hoạch đã đổi.
            encoder?.close(on: sessionQueue)
            return
        }
        setups[id] = nil
        let now = CACurrentMediaTime()
        guard let encoder else {
            if far.codec == .hevc {
                blockHEVC(now)
            } else {
                markFailed(id, reason: String(localized: "không có bộ nén phần cứng"), now: now)
            }
            return
        }
        streams[id]?.encoder.close(on: sessionQueue)
        streamTokens[id] = token
        streams[id] = Stream(encoder: encoder, bitRate: far.bitrate, fps: far.fps, now: now)
        logger.notice(
            "Hình đường xa \(id.rawValue, privacy: .public): \(far.codec.rawValue, privacy: .public) \(far.width, privacy: .public)×\(far.height, privacy: .public) \(far.fps, privacy: .public) khung/giây, \(far.bitrate / 1000, privacy: .public) kb/s"
        )
    }

    private func encoderFailed(_ id: InputSourceID, setup token: Int, status: OSStatus) {
        guard streams[id] != nil, streamTokens[id] == token else { return }
        markFailed(id, reason: UIText.s("lỗi %@", "\(status)"), now: CACurrentMediaTime())
    }

    private func blockHEVC(_ now: CFTimeInterval) {
        guard hevcBlockedUntil == nil else { return }
        hevcBlockedUntil = now + Self.hevcRetry
        lock.withLock { hevcBlocked = true }
        logger.warning("Không dựng được bộ nén HEVC cho hình đường xa; dùng H.264, thử lại sau 10 phút")
    }

    private func markFailed(_ id: InputSourceID, reason: String, now: CFTimeInterval) {
        close(id, reason: String(localized: "bộ nén lỗi"))
        setups[id] = nil
        failedUntil[id] = now + NodeFarInputPlanner.failureCooldown
        lock.withLock { _ = failures.insert(id) }
        offer()
        logger.warning(
            "Tắt hình đường xa của \(id.rawValue, privacy: .public) (\(reason, privacy: .public)); thử lại sau 30 giây")
    }

    private func close(_ id: InputSourceID, reason: String) {
        streamTokens[id] = nil
        guard let stream = streams.removeValue(forKey: id) else { return }
        stream.encoder.close(on: sessionQueue)
        keyFrames.forget(id)
        logger.notice(
            "Đóng bộ nén đường xa của \(id.rawValue, privacy: .public) (\(reason, privacy: .public))")
    }

    /// Mili giây theo đồng hồ máy chủ, tăng dần (bộ nén đòi `pts` tăng).
    private func nextPTS() -> UInt64 {
        let wall = UInt64(max(Date().timeIntervalSince1970 * 1000, 0))
        lastPTS = max(wall, lastPTS + 1)
        return lastPTS
    }
}

/// Lời xin khung khoá của hồ sơ `far` (``NodeInputFanout`` gọi từ luồng bất kỳ), hãm bằng ``NodeFarKeyFrames`` (lõi).
final class NodeFarKeyFrameBox: @unchecked Sendable {
    private let lock = NSLock()
    private var requests = NodeFarKeyFrames()

    func request(_ id: InputSourceID) {
        lock.withLock { requests.request(id) }
    }

    func take(_ id: InputSourceID, now: TimeInterval) -> Bool {
        lock.withLock { requests.take(id, now: now) }
    }

    func forget(_ id: InputSourceID) {
        lock.withLock { requests.forget(id) }
    }
}
