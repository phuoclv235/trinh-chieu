import AVFoundation
import CoreModel
import Foundation
import NodeSync
import os

/// Bộ gửi tiếng chương trình của máy chủ (TM.15 PR 2): nối ``NodeProgramAudioCapture`` (thu), ``NodeProgramAudioEncoder``
/// (nén) với `NodeProgramAudioFanout` (lõi, phát tới từng máy con). Mọi trạng thái nằm trên một hàng đợi riêng; luồng chính
/// chỉ gửi việc rồi đi tiếp.
///
/// - Chỉ giữ thiết bị khi công tắc bật **và** có máy con đang nhận (`NodeProgramAudioHostState`, lõi); máy con cuối đi rồi
///   thì đóng sau 2 giây.
/// - Thiết bị rút: im, gửi nhịp mỗi 2 giây để máy con giữ đường, hỏi lại mỗi giây theo UID; cắm lại thì chạy tiếp với
///   bản ghi cấu hình mới. Bộ thu tự dừng, không giao khối 3 giây, bộ nén lỗi: mở lại theo `NodeReconnectPolicy`.
/// - Mở thiết bị ở hàng đợi thiết bị, quá 8 giây thì bỏ lượt đó và dùng hàng đợi mới (hàng cũ có thể đang kẹt trong
///   Core Audio). Lỗi ở đây chỉ làm im tiếng chương trình.
final class NodeProgramAudioSender: NodeProgramAudioServing, @unchecked Sendable {
    /// Nguồn thu; `uid` `nil` là chưa chọn thiết bị nào.
    struct Route: Sendable, Equatable {
        var uid: String?
        var pair: ChannelPair

        /// Nguồn riêng của tiếng chương trình, không đặt thì theo "Tiếng gửi lên Zoom".
        init(settings: NodeHostSettings, zoom: (deviceUID: String?, firstChannel: Int)) {
            uid = settings.programAudioDeviceUID ?? zoom.deviceUID
            pair = settings.programAudioPair ?? ChannelPair(first: zoom.firstChannel)
        }
    }

    typealias Access = @Sendable () async -> Bool
    typealias Open = @Sendable (_ uid: String, _ pair: ChannelPair) -> NodeProgramAudioCapture.OpenResult

    static let openDeadline: TimeInterval = 8
    static let stallLimit: TimeInterval = 3
    static let missingRetry: TimeInterval = 1
    /// Bộ thu chạy ổn chừng này giây thì quên các lần hỏng trước.
    static let settledAfter: TimeInterval = 5
    /// Bíp thử chưa phát xong sau chừng này giây thì bỏ.
    static let testToneDeadline: TimeInterval = 4

    private enum Source {
        case closed
        case opening(since: TimeInterval)
        case running(NodeProgramAudioCapture, since: TimeInterval)
        case waiting(until: TimeInterval, missing: Bool)
    }

    /// Một lượt nén: mở lại khi đứt quãng nên `sampleIndex` đếm từ 0.
    private struct Session {
        var encoder: NodeProgramAudioEncoder
        var stamper: NodeProgramAudioStamper
        var nextIndex: Int64 = 0
    }

    private let fanout = NodeProgramAudioFanout()
    private let queue = DispatchQueue(label: "app.trinhchieu.node.program-audio", qos: .userInitiated)
    private let current = OSAllocatedUnfairLock(initialState: NodeProgramAudioHostStatus.off)
    private let logger = Logger(.node, "ProgramAudio")
    /// Mức tiếng thu được, cho thanh mức ở Cài đặt › Máy con. Ghi ở `queue`, giao diện đọc.
    let meter = NodeAudioLevelMeter()
    private let openCapture: Open
    private let requestAccess: Access

    // Chỉ dùng trên `queue`.
    private var deviceQueue = NodeProgramAudioSender.makeDeviceQueue()
    private var isOn = false
    private var accessChecked = false
    private var route: Route?
    private var state = NodeProgramAudioHostState()
    private var source = Source.closed
    /// Lượt mở đang chạy là lượt hỏi lại một thiết bị vắng mặt: giữ tình trạng "không thấy thiết bị" trong lúc hỏi.
    private var askingMissing = false
    /// Số lượt mở, đóng; kết quả của lượt cũ bị bỏ.
    private var generation = 0
    private var session: Session?
    private var policy = NodeReconnectPolicy()
    private var lastBlockAt: TimeInterval = 0
    private var lastRecordAt: TimeInterval = 0
    private var lastCheckAt: TimeInterval = 0
    /// Tiếng bíp của "Thử phòng phụ" (TM.18) và hạn của nó: chưa có tiếng thu nào thì bỏ, không để dành tới lúc LIVE.
    private var testTone: NodeTestTone?
    private var testToneUntil: TimeInterval = 0
    private var supervisor: (any DispatchSourceTimer)?
    private var pump: (any DispatchSourceTimer)?

    /// `access`, `open` chỉ thay trong test.
    init(
        access: @escaping Access = { await MicrophoneCapture.requestAccess() },
        open: @escaping Open = { NodeProgramAudioCapture.open(uid: $0, pair: $1) }
    ) {
        requestAccess = access
        openCapture = open
    }

    // MARK: - Gọi từ luồng bất kỳ

    var status: NodeProgramAudioHostStatus { current.withLock { $0 } }

    /// Máy con đang nhận.
    var subscribers: Set<NodeID> { fanout.subscribers }

    /// Số lần hàng chờ tiếng của từng máy con tràn từ lần gọi trước (TM.17: dấu hiệu đường nghẽn).
    func takeOverflows() -> [NodeID: Int] { fanout.takeOverflows() }

    /// Công tắc "Gửi tiếng chương trình". Tắt thì mọi đường đóng ngay.
    func setOn(_ on: Bool) {
        fanout.setRunning(on)
        queue.async { [self] in applyOn(on) }
    }

    func setRoute(_ next: Route) {
        queue.async { [self] in
            guard next != route else { return }
            let changed = route != nil
            route = next
            guard changed, isOn else { return }
            logger.notice("Đổi nguồn tiếng chương trình: kênh \(next.pair.title, privacy: .public)")
            closeSource()
            policy.reset()
            supervise()
        }
    }

    /// Trộn một tiếng bíp vào đường gửi máy con (TM.18). Không ra loa hội trường, không giữ thiết bị thêm. Bên gọi bảo đảm
    /// không gọi khi đang LIVE và gọi ``stopTestTone()`` ngay khi LIVE bật.
    func playTestTone() {
        queue.async { [self] in
            testTone = NodeTestTone()
            testToneUntil = Self.now + Self.testToneDeadline
        }
    }

    func stopTestTone() {
        queue.async { [self] in testTone = nil }
    }

    /// Đóng đường của một máy con (đổi "Tiếng trên máy con", bị gỡ).
    func close(for nodeID: NodeID) {
        fanout.close(for: nodeID)
    }

    func open(for nodeID: NodeID) async -> NodeProgramAudioOpenResult {
        let result = await fanout.open(for: nodeID)
        // Mở thiết bị ngay, không chờ nhịp kiểm kế tiếp.
        queue.async { [self] in supervise() }
        return result
    }

    // MARK: - Hàng đợi riêng

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static func makeDeviceQueue() -> DispatchQueue {
        DispatchQueue(label: "app.trinhchieu.node.program-audio.device", qos: .userInitiated)
    }

    private func applyOn(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        guard on else {
            supervisor?.cancel()
            supervisor = nil
            closeSource()
            _ = state.update(isOn: false, nodes: 0, now: Self.now)
            refreshStatus()
            return
        }
        policy.reset()
        lastRecordAt = Self.now
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(250), leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in self?.supervise() }
        supervisor = timer
        timer.resume()
        guard !accessChecked else { return }
        // Bật lần đầu: hỏi quyền Micrô trước khi mở thiết bị (thiếu quyền thì hệ thống giao toàn im lặng).
        Task { [weak self] in
            guard let access = self?.requestAccess else { return }
            let granted = await access()
            self?.accessResolved(granted)
        }
    }

    private func accessResolved(_ granted: Bool) {
        if !granted {
            logger.warning("Tiếng chương trình: chưa có quyền Micrô nên chỉ thu được im lặng")
        }
        queue.async { [self] in
            accessChecked = true
            supervise()
        }
    }

    /// Nhịp 250 ms khi công tắc bật.
    private func supervise() {
        guard isOn else { return }
        let now = Self.now
        let needed = state.update(isOn: true, nodes: fanout.subscribers.count, now: now)
        switch source {
        case .closed:
            if needed { startOpening(now: now) }
        case .opening(let since):
            if !needed {
                closeSource()
            } else if now - since > Self.openDeadline {
                logger.error("Tiếng chương trình: mở thiết bị quá \(Int(Self.openDeadline), privacy: .public) giây")
                deviceQueue = Self.makeDeviceQueue()
                retry(now: now)
            }
        case .running(let capture, let since):
            if !needed {
                logger.info("Tiếng chương trình: không còn máy con nhận, đóng thiết bị thu")
                closeSource()
            } else if now - lastBlockAt > Self.stallLimit {
                logger.notice("Tiếng chương trình: thiết bị thôi giao tiếng, mở lại")
                retry(now: now)
            } else {
                if now - since > Self.settledAfter { policy.reset() }
                if now - lastCheckAt >= 1 { check(capture, now: now) }
            }
        case .waiting(let until, _):
            if !needed {
                closeSource()
            } else if now >= until {
                startOpening(now: now)
            }
        }
        if now - lastRecordAt >= NodeProgramAudioRecord.heartbeatInterval {
            publish(NodeProgramAudioRecord.heartbeat(pts: Self.masterMilliseconds()), now: now)
        }
        refreshStatus()
    }

    private func startOpening(now: TimeInterval) {
        guard accessChecked else { return }
        guard let route, let uid = route.uid else {
            source = .waiting(until: now + Self.missingRetry, missing: true)
            return
        }
        generation += 1
        let id = generation
        if case .waiting(_, let missing) = source {
            askingMissing = missing
        } else {
            askingMissing = false
        }
        source = .opening(since: now)
        let pair = route.pair
        let openCapture = openCapture
        deviceQueue.async { [weak self] in
            let result = openCapture(uid, pair)
            guard let self else {
                if case .opened(let capture) = result { capture.close() }
                return
            }
            self.queue.async { self.opened(id, result) }
        }
    }

    private func opened(_ id: Int, _ result: NodeProgramAudioCapture.OpenResult) {
        guard id == generation, case .opening = source else {
            // Lượt đã bỏ (quá hạn, tắt, đổi nguồn): trả thiết bị.
            if case .opened(let capture) = result {
                deviceQueue.async { capture.close() }
            }
            return
        }
        let now = Self.now
        switch result {
        case .opened(let capture):
            source = .running(capture, since: now)
            lastBlockAt = now
            lastCheckAt = now
            state.started(now: now)
            startPump()
            logger.notice("Tiếng chương trình: thu kênh \(capture.channelTitle, privacy: .public)")
        case .missing:
            source = .waiting(until: now + Self.missingRetry, missing: true)
        case .failed(let reason):
            logger.error("Tiếng chương trình: không mở được thiết bị (\(reason, privacy: .public))")
            source = .waiting(until: now + policy.nextDelay(), missing: false)
        }
        refreshStatus()
    }

    /// Hỏi Core Audio ở hàng đợi thiết bị; đang kẹt thì ngưỡng 3 giây không có khối vẫn bắt được.
    private func check(_ capture: NodeProgramAudioCapture, now: TimeInterval) {
        lastCheckAt = now
        let id = generation
        deviceQueue.async { [weak self] in
            guard !capture.isAlive() else { return }
            guard let self else { return }
            self.queue.async {
                guard id == self.generation, case .running = self.source else { return }
                self.logger.notice("Tiếng chương trình: thiết bị rút ra hay đổi cấu hình, mở lại")
                self.retry(now: Self.now)
            }
        }
    }

    /// Bỏ lượt hiện tại, thử lại theo nhịp.
    private func retry(now: TimeInterval) {
        closeSource()
        source = .waiting(until: now + policy.nextDelay(), missing: false)
    }

    private func closeSource() {
        generation += 1
        pump?.cancel()
        pump = nil
        session = nil
        meter.reset()
        if case .running(let capture, _) = source {
            deviceQueue.async { capture.close() }
        }
        source = .closed
    }

    private func startPump() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in self?.drain() }
        pump = timer
        timer.resume()
    }

    /// Lấy các khối đã thu, nén, phát. Chạy ở `queue`, không ở luồng thu.
    private func drain() {
        guard case .running(let capture, _) = source else { return }
        let now = Self.now
        // Giờ máy chủ là `Date()`, cùng đồng hồ `/node/clock` trả.
        let toMaster = Date().timeIntervalSince1970 - now
        while var block = capture.ring.read() {
            lastBlockAt = now
            let (left, right) = (Self.peak(block.left), Self.peak(block.right))
            meter.note(left: left, right: right)
            state.heard(peak: max(left, right), now: now)
            // Sau khi đo mức nguồn, để bíp không bị tính là có tín hiệu.
            if var tone = testTone {
                let isPlaying = now < testToneUntil && tone.mix(into: &block, sampleRate: capture.sampleRate)
                testTone = isPlaying ? tone : nil
            }
            let at = AVAudioTime.seconds(forHostTime: block.hostTicks) + toMaster
            guard encode(block, at: at, sampleRate: capture.sampleRate, now: now) else {
                logger.error("Tiếng chương trình: bộ nén lỗi, mở lại")
                retry(now: now)
                return
            }
        }
    }

    private func encode(
        _ block: NodeProgramAudioCaptureRing.Block, at masterTime: Double, sampleRate: Double, now: TimeInterval
    ) -> Bool {
        if session?.stamper.add(frames: block.frames, masterTime: masterTime) != true {
            // Khối đầu, hay giờ nhảy (mất khối, máy vừa ngủ): bộ nén mới, cấu hình mới.
            guard let encoder = NodeProgramAudioEncoder(sourceRate: sampleRate),
                let record = NodeProgramAudioRecord.config(encoder.config, pts: Self.milliseconds(masterTime))
            else { return false }
            if session != nil {
                logger.notice("Tiếng chương trình: tiếng thu đứt quãng, mở lại bộ nén")
            }
            var stamper = NodeProgramAudioStamper(
                sourceRate: sampleRate, outputRate: NodeProgramAudioEncoder.sampleRate)
            _ = stamper.add(frames: block.frames, masterTime: masterTime)
            session = Session(encoder: encoder, stamper: stamper)
            publish(record, now: now)
        }
        guard var active = session, let packets = active.encoder.encode(left: block.left, right: block.right) else {
            return false
        }
        for packet in packets {
            if let pts = active.stamper.pts(ofSample: active.nextIndex),
                let record = NodeProgramAudioRecord.frame(
                    NodeProgramAudioFrame(sampleIndex: active.nextIndex, pts: pts, packet: packet))
            {
                publish(record, now: now)
            }
            active.nextIndex += Int64(NodeProgramAudioFormat.framesPerPacket)
        }
        session = active
        return true
    }

    private func publish(_ record: NodeInputRecord, now: TimeInterval) {
        lastRecordAt = now
        fanout.publish(record)
    }

    private func refreshStatus() {
        let kind: NodeProgramAudioHostState.Source
        switch source {
        case .closed: kind = .closed
        case .opening: kind = askingMissing ? .missing : .opening
        case .running: kind = .running
        case .waiting(_, let missing): kind = missing ? .missing : .opening
        }
        let next = state.status(source: kind, now: Self.now)
        let changed = current.withLock { value in
            guard value != next else { return false }
            value = next
            return true
        }
        guard changed else { return }
        let text = NodeHostText.programAudioStatus(next) ?? String(localized: "Đã tắt gửi")
        logger.notice("Tiếng chương trình: \(text, privacy: .public)")
    }

    private static func peak(_ samples: [Float]) -> Float {
        var result: Float = 0
        for value in samples {
            result = max(result, abs(value))
        }
        return result
    }

    private static func milliseconds(_ seconds: Double) -> UInt64 {
        seconds.isFinite && seconds > 0 && seconds < 1e12 ? UInt64((seconds * 1000).rounded()) : 0
    }

    private static func masterMilliseconds() -> UInt64 {
        milliseconds(Date().timeIntervalSince1970)
    }
}
