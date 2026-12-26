import Foundation
import NodeSync
import os

/// Tiếng chương trình trên máy con (TM.15 mục 6): mở `GET /node/program-audio` theo `NodeProgramAudioSubscription` (lõi),
/// tách bản ghi và giải mã AAC trong một tác vụ nền, đưa mẫu vào `NodeProgramAudioRenderer` (lõi), phát qua
/// ``NodeProgramAudioOutput``. Lỗi ở đây chỉ làm im tiếng chương trình; hình, chữ và phần còn lại không đổi. Mất đường thì
/// phát hết phần đã có, mờ xuống rồi im; không bao giờ phát lặp.
@MainActor final class NodeProgramAudioPlayer {
    /// Đưa sự kiện `programAudioStatus` cho `NodeClient`; `nil` khi máy này không nhận tiếng chương trình.
    var onStatus: ((NodeProgramAudioReport?) -> Void)?
    /// Luồng tiếng vừa đứng (TM.14, `NodeClientEvent.streamStalled`).
    var onStalled: (() -> Void)?
    /// Yêu cầu mở đường (`NodeClient.programAudioRequest()`); `nil` khi chưa có máy chủ hay mã thiết bị.
    var makeRequest: (() -> NodeRequest?)?
    /// Đồng hồ máy chủ mới nhất (`NodeClient.clock`).
    var masterClock: (() -> ClockEstimator?)?
    /// Độ trễ phát đang áp của máy này (giây, `NodeClient.playoutDelay`, TM.16); 0 ở mạng nội bộ.
    var playoutDelay: (() -> TimeInterval)?

    /// Trần byte đã nhận chưa xử lý (vài chục giây tiếng: quá là tác vụ nền đang kẹt).
    nonisolated static let maxPending = 1024 * 1024
    /// Gói hỏng liền nhau từng này thì nối lại.
    nonisolated static let maxBadPackets = 3

    /// Phần tác vụ nền cần đọc, luồng chính cập nhật mỗi giây.
    private struct Timing: Sendable {
        var clock = ClockEstimator()
        var delay = NodeProgramAudio.off.playbackDelay
        var lateFrames = 0
    }

    private enum LinkEvent: Sendable {
        case opened
        case heard
        case stalled
        case ended(status: Int?, retryAfter: TimeInterval?)
    }

    private let renderer: NodeProgramAudioRenderer
    private let output: NodeProgramAudioOutput
    private let timing = OSAllocatedUnfairLock(initialState: Timing())
    private let http = NodeHTTP()
    private let logger = Logger(.node, "ProgramAudioPlayer")
    private var subscription = NodeProgramAudioSubscription()
    private var health = NodeProgramAudioHealth()
    private var underruns = NodeUnderrunHistory()
    private var link: Task<Void, Never>?
    private var linkID = 0
    private var loggedCounts = NodeProgramAudioHealth.Counts()

    init() {
        let renderer = NodeProgramAudioRenderer()
        self.renderer = renderer
        output = NodeProgramAudioOutput(renderer: renderer)
    }

    // MARK: - Cho cửa sổ máy con (mẫu `node-window-audio`)

    /// Mức tiếng đang ra loa.
    var meter: NodeAudioLevelMeter { renderer.meter }

    /// Số lần hụt trong 30 phút gần nhất và số phút đã theo dõi.
    var misses: (count: Int, minutes: Int)? { underruns.summary(now: Self.now) }

    /// Thiết bị đang dùng; `nil` là loa mặc định của máy.
    var chosenDevice: String? { output.chosenDevice }

    func setDevice(_ uid: String?, dropsLegacyKey: Bool = false) {
        output.setDevice(uid, dropsLegacyKey: dropsLegacyKey)
    }

    func playTestTone() async -> Bool { await output.playTestTone() }

    // MARK: - Từ NodeModeController

    func setOptions(_ options: NodeOptions) {
        apply(subscription.setOptions(options, now: Self.now))
    }

    /// Sự kiện `programAudio`; `nil` khi bị gỡ hay rời máy chủ.
    func setProgramAudio(_ next: NodeProgramAudio?) {
        let actions = subscription.setProgramAudio(next, now: Self.now)
        refreshDelay()
        apply(actions)
    }

    func setPhase(_ phase: NodeClientPhase) {
        // TM.16: mất máy chủ khi có độ trễ phát thì phần tiếng đã nhận phát nốt cùng hình, không tắt ngay.
        var plays = false
        if case .reconnecting = phase { plays = currentPlayoutDelay > 0 }
        apply(subscription.setPhase(phase, now: Self.now), playsOut: plays)
    }

    /// Độ trễ phát đang trượt hay vừa nhảy (TM.16): tiếng theo cùng đồng hồ và độ trễ với hình. Mạng nội bộ thì không làm
    /// gì (nhịp 1 giây lo như trước).
    func refreshPlayout() {
        guard currentPlayoutDelay > 0 else { return }
        refreshClock()
        refreshDelay()
    }

    /// Nhịp 1 giây: thời hạn của đường, đồng hồ, loa, sức khoẻ.
    func tick() {
        refreshClock()
        refreshDelay()
        let now = Self.now
        apply(subscription.tick(now: now))
        output.tick(now: now)
        let late = timing.withLock { $0.lateFrames }
        let counts = renderer.counts(lateFrames: late)
        health.sample(counts, bufferMs: renderer.bufferMs, now: now)
        if receives { underruns.sample(total: counts.underruns, now: now) }
        if counts != loggedCounts {
            loggedCounts = counts
            logger.info(
                "Tiếng chương trình: hết đệm \(counts.underruns, privacy: .public), neo lại \(counts.reanchors, privacy: .public), khung muộn \(late, privacy: .public)"
            )
        }
        report(now: now)
    }

    func shutdown() {
        setProgramAudio(nil)
        output.setWanted(false)
        http.invalidate()
    }

    // MARK: - Đường nhận

    private static var now: TimeInterval { NodeSession.now.uptime }

    private var receives: Bool { subscription.options.audioSource == .program }

    private func apply(_ actions: [NodeProgramAudioSubscription.Action], playsOut: Bool = false) {
        for action in actions {
            switch action {
            case .connect: connect()
            case .disconnect: disconnect(playsOut: playsOut)
            }
        }
        output.setWanted(receives && subscription.programAudio?.isPlayable == true)
        if !actions.isEmpty { report(now: Self.now) }
    }

    private func connect() {
        refreshClock()
        guard let request = makeRequest?(),
            let urlRequest = NodeHTTP.urlRequest(
                endpoint: request.endpoint, method: request.method, path: request.path, headers: request.headers,
                body: request.body, timeout: NodeProgramAudioSubscription.connectTimeout)
        else {
            subscription.failed(now: Self.now)
            return
        }
        linkID += 1
        let id = linkID
        let http = http
        let renderer = renderer
        let timing = timing
        let logger = logger
        link = Task.detached(priority: .userInitiated) { [weak self] in
            let result = await Self.receive(
                urlRequest, http: http, renderer: renderer, timing: timing, logger: logger
            ) { [weak self] event in
                await self?.linkChanged(id, event)
            }
            await self?.linkChanged(id, result)
        }
    }

    private func disconnect(playsOut: Bool) {
        linkID += 1
        link?.cancel()
        link = nil
        // Mất máy chủ khi có độ trễ phát: bộ dựng phát hết phần đã nhận rồi tự mờ xuống.
        guard !playsOut else { return }
        // Tắt gửi hay đổi lựa chọn: mờ xuống và im ngay, không phát hết phần còn trong bộ đệm.
        renderer.reset()
    }

    private func linkChanged(_ id: Int, _ event: LinkEvent) {
        guard id == linkID else { return }
        let now = Self.now
        switch event {
        case .opened:
            subscription.opened(now: now)
            logger.notice("Tiếng chương trình: đã nối luồng")
        case .heard:
            subscription.heard(now: now)
        case .stalled:
            onStalled?()
        case .ended(let status, let retryAfter):
            link = nil
            subscription.failed(status: status, retryAfter: retryAfter, now: now)
            logger.notice("Tiếng chương trình: luồng đóng (mã \(status ?? 0, privacy: .public)), sẽ nối lại")
        }
    }

    /// Một lượt nối, chạy ngoài luồng chính. Trả khi luồng đóng, hỏng hay bị huỷ.
    nonisolated private static func receive(
        _ request: URLRequest, http: NodeHTTP, renderer: NodeProgramAudioRenderer,
        timing: OSAllocatedUnfairLock<Timing>, logger: Logger, notify: @Sendable (LinkEvent) async -> Void
    ) async -> LinkEvent {
        let exchange = http.open(request, maxPending: maxPending)
        defer { exchange.cancel() }
        guard let response = await exchange.head() else {
            return .ended(status: nil, retryAfter: nil)
        }
        guard response.statusCode == 200 else {
            let retryAfter = NodeHTTP.headers(of: response)["retry-after"].map {
                NodeMediaSyncRules.retryAfter($0, default: TimeInterval(NodeInputFanout.busyRetryAfter))
            }
            return .ended(status: response.statusCode, retryAfter: retryAfter)
        }
        await notify(.opened)
        var receiver = NodeProgramAudioReceiver()
        var decoder: NodeProgramAudioDecoder?
        var badPackets = 0
        var countedLate = 0
        var countedStalls = 0
        var heardAt: TimeInterval = 0
        do {
            for try await chunk in exchange.body {
                exchange.consumed(chunk.count)
                guard !Task.isCancelled else { break }
                let now = ProcessInfo.processInfo.systemUptime
                let (clock, delay) = timing.withLock { ($0.clock, $0.delay) }
                for event in receiver.receive(chunk, now: now, clock: clock, delay: delay) {
                    switch event {
                    case .configure(let config):
                        renderer.reset()
                        decoder = NodeProgramAudioDecoder(config: config)
                        if decoder == nil {
                            logger.error("Tiếng chương trình: máy này không giải mã được định dạng của máy chủ")
                            return .ended(status: 200, retryAfter: nil)
                        }
                    case .gap:
                        renderer.reset()
                    case .decode(let frame):
                        let decoded =
                            decoder?.decode(frame) { left, right, frames, index in
                                renderer.append(left: left, right: right, frames: frames, sampleIndex: index)
                            } ?? false
                        badPackets = decoded ? 0 : badPackets + 1
                    }
                }
                renderer.setAnchor(receiver.anchor(clock: clock, delay: delay))
                let late = receiver.lateFrames - countedLate
                if late > 0 {
                    countedLate = receiver.lateFrames
                    timing.withLock { $0.lateFrames += late }
                }
                if receiver.stalls > countedStalls {
                    countedStalls = receiver.stalls
                    await notify(.stalled)
                }
                if receiver.isBroken || badPackets >= maxBadPackets {
                    logger.warning("Tiếng chương trình: luồng hỏng, nối lại")
                    break
                }
                // Khung tới gần 50 lần mỗi giây; máy trạng thái chỉ cần biết vài lần.
                if now - heardAt >= 1 {
                    heardAt = now
                    await notify(.heard)
                }
            }
        } catch {
            // Đứt mạng, hết thời hạn im lặng, quá trần byte: nối lại.
        }
        return .ended(status: 200, retryAfter: nil)
    }

    // MARK: - Đồng hồ, báo cáo

    private func refreshClock() {
        guard let clock = masterClock?() else { return }
        timing.withLock { $0.clock = clock }
    }

    private var currentPlayoutDelay: TimeInterval { playoutDelay?() ?? 0 }

    private func refreshDelay() {
        let delay = (subscription.programAudio ?? .off).playbackDelay(playout: currentPlayoutDelay)
        timing.withLock { $0.delay = delay }
    }

    private func report(now: TimeInterval) {
        guard receives else {
            onStatus?(nil)
            return
        }
        let state: NodeProgramAudioReport.State
        if subscription.programAudio?.isPlayable != true {
            state = .off
        } else if output.state == .noDevice {
            state = .noDevice
        } else {
            state = output.state == .running && renderer.isPlaying ? .playing : .silent
        }
        onStatus?(health.report(state: state, now: now))
    }
}
