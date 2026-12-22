import Foundation

/// Mốc phát của luồng tiếng theo đồng hồ đơn điệu của máy con (TM.15 mục 4.1): lúc nào mẫu nào phải ra loa. Giá trị số
/// thuần, đưa sang luồng kéo mẫu thời gian thực được.
public struct NodeProgramAudioAnchor: Sendable, Hashable {
    /// `uptime` máy con mà mẫu 0 phải ra loa.
    public var zeroAt: TimeInterval
    public var sampleRate: Double
    /// `false`: đồng hồ máy chủ chưa đo đủ, đang phát theo giờ nhận của khung đầu.
    public var isSynced: Bool

    public init(zeroAt: TimeInterval, sampleRate: Double, isSynced: Bool) {
        self.zeroAt = zeroAt
        self.sampleRate = sampleRate
        self.isSynced = isSynced
    }

    /// Mẫu (có phần lẻ) phải ra loa lúc `now`.
    public func position(at now: TimeInterval) -> Double {
        (now - zeroAt) * sampleRate
    }

    public func playTime(ofSample index: Int64) -> TimeInterval {
        zeroAt + Double(index) / sampleRate
    }
}

/// Ước lượng giờ máy chủ của mẫu 0 bằng trung vị ``window`` khung gần nhất của `pts − sampleIndex / sampleRate`, khử làm
/// tròn mili giây và rung của bộ thu (mục 4.1). Thuần. Gọi ở hàng đợi giải mã, không gọi ở luồng kéo mẫu (có cấp phát).
public struct NodeProgramAudioClock: Sendable {
    public static let window = 32

    public let sampleRate: Double
    private var offsets: [Double] = []
    private var first: (index: Int64, at: TimeInterval)?

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    /// Thêm một khung nhận lúc `receivedAt` (`uptime` máy con).
    public mutating func add(sampleIndex: Int64, pts: UInt64, receivedAt: TimeInterval) {
        if first == nil {
            first = (sampleIndex, receivedAt)
        }
        offsets.append(Double(pts) / 1000 - Double(sampleIndex) / sampleRate)
        if offsets.count > Self.window {
            offsets.removeFirst(offsets.count - Self.window)
        }
    }

    /// Giờ máy chủ (giây từ 1970) của mẫu 0; `nil` khi chưa có khung.
    public var masterZero: Double? {
        guard !offsets.isEmpty else {
            return nil
        }
        let sorted = offsets.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// Mốc phát hiện tại; `nil` khi chưa có khung. Đồng hồ dưới ``NodeFrameSync/minClockSamples`` mẫu đo thì tạm phát
    /// theo giờ nhận của khung đầu cộng `delay`.
    public func anchor(
        clock: ClockEstimator, delay: TimeInterval, codecDelaySamples: Int
    ) -> NodeProgramAudioAnchor? {
        guard let first, let masterZero else {
            return nil
        }
        if let estimate = clock.estimate, estimate.sampleCount >= NodeFrameSync.minClockSamples,
            let local = clock.nodeUptime(forMasterDate: Date(timeIntervalSince1970: masterZero))
        {
            return NodeProgramAudioAnchor(
                zeroAt: local + delay - Double(codecDelaySamples) / sampleRate, sampleRate: sampleRate, isSynced: true)
        }
        return NodeProgramAudioAnchor(
            zeroAt: first.at + delay - Double(first.index) / sampleRate, sampleRate: sampleRate, isSynced: false)
    }
}

/// Phía nhận của máy con, giữa byte mạng và bộ giải mã (thuần): tách bản ghi, giữ cấu hình, neo mốc, bỏ khung muộn. Chạy
/// ở hàng đợi giải mã. Mở đường mới thì dựng bộ nhận mới.
public struct NodeProgramAudioReceiver: Sendable {
    public enum Event: Sendable, Hashable {
        /// Mở (lại) bộ giải mã và xoá bộ đệm: `sampleIndex` đếm lại từ đầu.
        case configure(NodeProgramAudioConfig)
        /// Giải mã rồi đặt vào bộ đệm ở `sampleIndex`.
        case decode(NodeProgramAudioFrame)
        /// Xoá bộ đệm, gọi ``NodeProgramAudioPlanner/noteGap()``.
        case gap
    }

    private var parser = NodeProgramAudioRecord.makeParser()
    private var timeline: NodeProgramAudioClock?
    public private(set) var config: NodeProgramAudioConfig?
    /// Khung tới sau giờ phát của nó, đã bỏ.
    public private(set) var lateFrames = 0
    /// Khung thân hỏng hay tới trước cấu hình, đã bỏ.
    public private(set) var badFrames = 0
    /// Luồng hỏng (thân quá trần, cấu hình không đọc được): đóng đường và nối lại.
    public private(set) var isBroken = false
    /// Số lần luồng đứng (TM.14, ``NodeStreamStallDetector``).
    public private(set) var stalls = 0
    private var stallDetector = NodeStreamStallDetector()

    public init() {}

    /// Đưa thêm byte. `clock` là ``NodeClient/clock``; `delay` là ``NodeProgramAudio/playbackDelay``.
    public mutating func receive(
        _ bytes: Data, now: TimeInterval, clock: ClockEstimator, delay: TimeInterval
    ) -> [Event] {
        guard !isBroken else {
            return []
        }
        var events: [Event] = []
        for record in parser.feed(bytes) {
            if stallDetector.received(pts: record.pts, now: now) {
                stalls += 1
            }
            switch NodeProgramAudioRecord.decode(record) {
            case .config(let next):
                config = next
                timeline = NodeProgramAudioClock(sampleRate: Double(next.sampleRate))
                events.append(.configure(next))
            case .gap:
                // Bộ thu có thể vừa chạy lại: mốc cũ không còn đúng.
                if let config {
                    timeline = NodeProgramAudioClock(sampleRate: Double(config.sampleRate))
                }
                events.append(.gap)
            case .heartbeat:
                break
            case .frame(let frame):
                guard let config, timeline != nil else {
                    badFrames += 1
                    continue
                }
                timeline?.add(sampleIndex: frame.sampleIndex, pts: frame.pts, receivedAt: now)
                let end = frame.sampleIndex + Int64(config.frameSamples)
                if let anchor = anchor(clock: clock, delay: delay), anchor.playTime(ofSample: end) <= now {
                    lateFrames += 1
                } else {
                    events.append(.decode(frame))
                }
            case nil:
                guard record.rawType != NodeProgramAudioRecordType.config.rawValue else {
                    isBroken = true
                    return events
                }
                badFrames += 1
            }
        }
        isBroken = parser.isBroken
        return events
    }

    /// Mốc phát hiện tại, đưa cho ``NodeProgramAudioPlanner/setAnchor(_:)``.
    public func anchor(clock: ClockEstimator, delay: TimeInterval) -> NodeProgramAudioAnchor? {
        guard let config else {
            return nil
        }
        return timeline?.anchor(clock: clock, delay: delay, codecDelaySamples: config.codecDelaySamples)
    }
}

/// Quyết định của bộ phát mỗi lần loa xin một khối mẫu (mục 4.3).
public enum NodeProgramAudioDecision: Sendable, Hashable {
    /// Phát tiếp từ vị trí đang phát, tiến `rate` mẫu nguồn cho mỗi mẫu ra (1 ± 0,005).
    case play(rate: Double)
    /// Mờ xuống 20 ms (nếu đang có tiếng), nhảy, mờ lên 20 ms. `to` là vị trí ứng với đầu khối này: nhảy sau khi đã ra
    /// `n` mẫu thì nhảy tới `to + n`.
    case reanchor(to: Double)
    /// Phát im lặng. Đang có tiếng thì mờ xuống bằng phần còn trong bộ đệm trước (không phát lặp khối cuối).
    case silence
}

/// Bộ quyết định phát tiếng chương trình (mục 4.3), thuần. Chỉ gồm số, không cấp phát, nên gọi được ở luồng kéo mẫu thời
/// gian thực; bên gọi tự bảo đảm một luồng dùng một lúc.
public struct NodeProgramAudioPlanner: Sendable {
    /// Lệch từ đây bắt đầu chỉnh tốc độ, tới khi dưới ``settledError``.
    public static let correctionThreshold: TimeInterval = 0.005
    public static let settledError: TimeInterval = 0.002
    /// Lệch quá đây thì neo lại.
    public static let reanchorThreshold: TimeInterval = 0.08
    public static let maxRateChange = 0.005
    public static let fade: TimeInterval = 0.02
    /// Bắt đầu phát (lại) chỉ khi bộ đệm dư thêm chừng này mẫu (một khung AAC), để không im rồi phát liên tục.
    static let restartMargin: Double = 1024

    private var anchor: NodeProgramAudioAnchor?
    private var playing = false
    private var everPlayed = false
    private var correcting = false
    private var pendingReanchor = false
    /// Số lần đang phát thì hết đệm.
    public private(set) var underruns = 0
    /// Số lần neo lại (không tính lần bắt đầu đầu tiên).
    public private(set) var reanchors = 0

    public init() {}

    /// Mốc mới từ bên nhận (`nil` là chưa có khung). Từ mốc tạm sang mốc theo đồng hồ thì neo lại một lần.
    public mutating func setAnchor(_ next: NodeProgramAudioAnchor?) {
        if let next, let anchor, next.isSynced, !anchor.isSynced {
            pendingReanchor = true
        }
        anchor = next
    }

    /// Nhận `đứt quãng` hay cấu hình mới.
    public mutating func noteGap() {
        pendingReanchor = true
    }

    /// `now`: lúc mẫu đầu của khối này ra loa. `bufferedFrom ..< bufferedTo`: mẫu liền nhau đang có trong bộ đệm.
    /// `outputPosition`: mẫu kế tiếp sẽ phát nếu phát tiếp (`nil` khi đang im). `blockFrames`: cỡ khối, để còn đủ mẫu
    /// cho lần mờ xuống ở khối sau.
    public mutating func next(
        now: TimeInterval, bufferedFrom: Int64, bufferedTo: Int64, outputPosition: Double?, blockFrames: Int = 0
    ) -> NodeProgramAudioDecision {
        guard let anchor, bufferedTo > bufferedFrom else {
            return silence(underrun: anchor != nil)
        }
        let target = anchor.position(at: now)
        let reserve = Self.fade * anchor.sampleRate + Double(max(blockFrames, 0))
        let from = Double(bufferedFrom)
        let to = Double(bufferedTo)
        if playing, !pendingReanchor, let position = outputPosition {
            let error = (target - position) / anchor.sampleRate
            if abs(error) <= Self.reanchorThreshold {
                guard position >= from, position + reserve <= to else {
                    return silence(underrun: true)
                }
                return .play(rate: rate(for: error))
            }
        }
        // Bắt đầu, neo lại, hay phát lại sau khi im: nhảy thẳng tới mẫu đúng giờ nếu bộ đệm có.
        guard target >= from, target + reserve + Self.restartMargin <= to else {
            return silence(underrun: target > from)
        }
        if everPlayed {
            reanchors += 1
        }
        everPlayed = true
        playing = true
        correcting = false
        pendingReanchor = false
        return .reanchor(to: target)
    }

    /// Chỉnh tốc độ tỉ lệ với độ lệch, tối đa ±0,5% (không nghe ra).
    private mutating func rate(for error: TimeInterval) -> Double {
        if abs(error) >= Self.correctionThreshold {
            correcting = true
        } else if abs(error) < Self.settledError {
            correcting = false
        }
        guard correcting else {
            return 1
        }
        return 1 + min(max(error, -Self.maxRateChange), Self.maxRateChange)
    }

    private mutating func silence(underrun: Bool) -> NodeProgramAudioDecision {
        if playing {
            playing = false
            // Im vì `đứt quãng` hay vì neo lại mà khung chưa tới giờ thì không phải hết đệm.
            if underrun, !pendingReanchor {
                underruns += 1
            }
        }
        correcting = false
        return .silence
    }
}

/// Sức khoẻ luồng tiếng trong ``window`` giây gần nhất (mục 4.4). Lấy mẫu các số đếm cộng dồn mỗi giây ở ngoài luồng thời
/// gian thực. Thuần.
public struct NodeProgramAudioHealth: Sendable {
    public static let window: TimeInterval = 60
    static let maxEntries = 256

    public struct Counts: Sendable, Hashable {
        public var underruns: Int
        public var lateFrames: Int
        public var reanchors: Int

        public init(underruns: Int = 0, lateFrames: Int = 0, reanchors: Int = 0) {
            self.underruns = underruns
            self.lateFrames = lateFrames
            self.reanchors = reanchors
        }
    }

    private var last = Counts()
    private var entries: [(at: TimeInterval, counts: Counts)] = []
    public private(set) var bufferMs = 0

    public init() {}

    /// `total`: số đếm cộng dồn hiện tại. Số nhỏ đi (bộ phát dựng lại) thì tính lại từ 0.
    public mutating func sample(_ total: Counts, bufferMs: Int, now: TimeInterval) {
        func delta(_ next: Int, _ previous: Int) -> Int {
            next >= previous ? next - previous : max(next, 0)
        }
        let change = Counts(
            underruns: delta(total.underruns, last.underruns), lateFrames: delta(total.lateFrames, last.lateFrames),
            reanchors: delta(total.reanchors, last.reanchors))
        last = total
        self.bufferMs = max(bufferMs, 0)
        if change != Counts() {
            entries.append((now, change))
        }
        entries.removeAll { now - $0.at > Self.window }
        if entries.count > Self.maxEntries {
            entries.removeFirst(entries.count - Self.maxEntries)
        }
    }

    public func recent(now: TimeInterval) -> Counts {
        entries.reduce(into: Counts()) { result, entry in
            guard now - entry.at <= Self.window else {
                return
            }
            result.underruns += entry.counts.underruns
            result.lateFrames += entry.counts.lateFrames
            result.reanchors += entry.counts.reanchors
        }
    }

    public func report(state: NodeProgramAudioReport.State, now: TimeInterval) -> NodeProgramAudioReport {
        NodeProgramAudioReport(state: state, bufferMs: bufferMs, underruns: recent(now: now).underruns)
    }
}

/// Máy trạng thái đường `GET /node/program-audio` ở máy con (mục 4.5, thuần): mở khi lựa chọn tiếng là `program`, máy chủ
/// đang gửi và pha `online`; hết một điều kiện là đóng ngay. Lỗi nối lại theo ``NodeReconnectPolicy``; im quá
/// ``silenceLimit`` giây là đứt. Bên gọi thực hiện ``Action`` và hẹn ``tick(now:)`` theo ``nextDeadline``.
public struct NodeProgramAudioSubscription: Sendable {
    public enum Action: Sendable, Hashable {
        case connect
        case disconnect
    }

    /// Không khung, không nhịp quá chừng này giây là đứt.
    public static let silenceLimit: TimeInterval = 6
    /// Thời hạn chờ máy chủ trả lời lúc mở đường.
    public static let connectTimeout: TimeInterval = 8
    static let maxRetryAfter: TimeInterval = 120

    enum Link: Sendable, Hashable {
        case idle
        case connecting(since: TimeInterval)
        case open(heardAt: TimeInterval)
        case waiting(until: TimeInterval)
    }

    public private(set) var options = NodeOptions()
    /// Bản mới nhất của máy chủ; `nil` là chưa có (máy chủ bản cũ, vừa bị gỡ).
    public private(set) var programAudio: NodeProgramAudio?
    public private(set) var isOnline = false
    private var link: Link = .idle
    private var policy = NodeReconnectPolicy()

    public init() {}

    public var isOpen: Bool {
        if case .open = link {
            return true
        }
        return false
    }

    /// Cả ba điều kiện mở đường đang đủ.
    public var isWanted: Bool {
        options.audioSource == .program && programAudio?.isPlayable == true && isOnline
    }

    /// Lúc sớm nhất cần gọi ``tick(now:)``.
    public var nextDeadline: TimeInterval? {
        switch link {
        case .idle: nil
        case .connecting(let since): since + Self.connectTimeout
        case .open(let heardAt): heardAt + Self.silenceLimit
        case .waiting(let until): until
        }
    }

    /// Từ ``NodeClientEffect/options(_:)``.
    public mutating func setOptions(_ next: NodeOptions, now: TimeInterval) -> [Action] {
        options = next
        return reconcile(now: now)
    }

    /// Từ ``NodeClientEffect/programAudio(_:)``. Chỉ đổi độ trễ phát thì đường giữ nguyên.
    public mutating func setProgramAudio(_ next: NodeProgramAudio?, now: TimeInterval) -> [Action] {
        programAudio = next
        return reconcile(now: now)
    }

    /// Từ ``NodeClientEffect/phaseChanged(_:)``.
    public mutating func setPhase(_ phase: NodeClientPhase, now: TimeInterval) -> [Action] {
        isOnline = phase == .online
        return reconcile(now: now)
    }

    /// Máy chủ trả `200`.
    public mutating func opened(now: TimeInterval) {
        if case .connecting = link {
            link = .open(heardAt: now)
        }
    }

    /// Vừa nhận byte của luồng (khung hay nhịp).
    public mutating func heard(now: TimeInterval) {
        if case .open = link {
            link = .open(heardAt: now)
            policy.reset()
        }
    }

    /// Đường đứt, hỏng, hay máy chủ trả mã khác `200` (`status`; `503` chờ `retryAfter` giây).
    public mutating func failed(status: Int? = nil, retryAfter: TimeInterval? = nil, now: TimeInterval) {
        switch link {
        case .connecting, .open:
            break
        case .idle, .waiting:
            return
        }
        var delay = policy.nextDelay()
        if status == 503, let retryAfter, retryAfter.isFinite {
            delay = min(max(retryAfter, delay), Self.maxRetryAfter)
        }
        link = .waiting(until: now + delay)
    }

    /// Đã tới ``nextDeadline``.
    public mutating func tick(now: TimeInterval) -> [Action] {
        guard let deadline = nextDeadline, now >= deadline else {
            return []
        }
        switch link {
        case .idle:
            return []
        case .connecting, .open:
            failed(now: now)
            return [.disconnect]
        case .waiting:
            link = .idle
            return reconcile(now: now)
        }
    }

    private mutating func reconcile(now: TimeInterval) -> [Action] {
        guard isWanted else {
            let previous = link
            link = .idle
            policy.reset()
            switch previous {
            case .connecting, .open: return [.disconnect]
            case .idle, .waiting: return []
            }
        }
        guard link == .idle else {
            return []
        }
        link = .connecting(since: now)
        return [.connect]
    }
}
