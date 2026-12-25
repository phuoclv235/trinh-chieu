import Foundation

/// Phát hiện lượt nói chuyển giữa các kênh mic (TA.4 mục 4.2). Thuần, không ném, không cấp phát sau khi khởi tạo.
///
/// Mỗi kênh có tiếng nền riêng theo thống kê cực tiểu (như ``SpeechGate``). Kênh "có tiếng" khi RMS vượt tiếng nền
/// ``Limits/openAboveNoise`` dB và trên ``Limits/absoluteFloor``; ngắt dưới ``hang`` giây (giữa âm tiết) vẫn tính là
/// đang nói. Chưa ai giữ lượt, hoặc người giữ lượt đang im: kênh có tiếng đủ ``Limits/attack`` lấy lượt. Người giữ
/// lượt còn nói: kênh khác phải lớn hơn ít nhất ``Limits/takeoverMargin`` dB liên tục ``Limits/takeover`` giây mới cướp
/// lượt (mic gần nhau lọt tiếng nhỏ hơn chừng 10 dB nên không cướp). Không đổi người nhanh hơn ``Limits/minHold``.
public struct SpeakerSwitchDetector: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        public var openAboveNoise: Double
        public var absoluteFloor: Double
        public var attack: TimeInterval
        public var takeover: TimeInterval
        public var takeoverMargin: Double
        public var release: TimeInterval
        public var minHold: TimeInterval

        public init(
            openAboveNoise: Double = 12, absoluteFloor: Double = -50, attack: TimeInterval = 0.25,
            takeover: TimeInterval = 0.7, takeoverMargin: Double = 6, release: TimeInterval = 1.5,
            minHold: TimeInterval = 2
        ) {
            self.openAboveNoise = openAboveNoise
            self.absoluteFloor = absoluteFloor
            self.attack = attack
            self.takeover = takeover
            self.takeoverMargin = takeoverMargin
            self.release = release
            self.minHold = minHold
        }

        /// Giá trị ngoài khoảng hợp lý thì về mặc định của trường đó.
        public var validated: Limits {
            let fallback = Limits()
            func pick(_ value: Double, _ range: ClosedRange<Double>, _ otherwise: Double) -> Double {
                value.isFinite && range.contains(value) ? value : otherwise
            }
            return Limits(
                openAboveNoise: pick(openAboveNoise, 1...40, fallback.openAboveNoise),
                absoluteFloor: pick(absoluteFloor, -100...0, fallback.absoluteFloor),
                attack: pick(attack, 0.02...3, fallback.attack),
                takeover: pick(takeover, 0.05...5, fallback.takeover),
                takeoverMargin: pick(takeoverMargin, 0...40, fallback.takeoverMargin),
                release: pick(release, 0.1...30, fallback.release),
                minHold: pick(minHold, 0...30, fallback.minHold))
        }

        private enum CodingKeys: String, CodingKey {
            case openAboveNoise, absoluteFloor, attack, takeover, takeoverMargin, release, minHold
        }

        public init(from decoder: any Decoder) throws {
            let fallback = Limits()
            guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
                self = fallback
                return
            }
            func field(_ key: CodingKeys, _ otherwise: Double) -> Double {
                ((try? container.decodeIfPresent(Double.self, forKey: key)) ?? nil) ?? otherwise
            }
            self =
                Limits(
                    openAboveNoise: field(.openAboveNoise, fallback.openAboveNoise),
                    absoluteFloor: field(.absoluteFloor, fallback.absoluteFloor),
                    attack: field(.attack, fallback.attack), takeover: field(.takeover, fallback.takeover),
                    takeoverMargin: field(.takeoverMargin, fallback.takeoverMargin),
                    release: field(.release, fallback.release), minHold: field(.minHold, fallback.minHold)
                ).validated
        }
    }

    public enum Event: Sendable, Hashable {
        /// Lượt chuyển sang kênh này; `previous` là kênh giữ lượt gần nhất trước đó (kể cả trước một khoảng im).
        case speaker(channel: Int, previous: Int?)
        /// Không ai giữ lượt (chỉ để hiện đèn, không đổi hồ sơ).
        case silence
    }

    /// Ngắt ngắn hơn chừng này vẫn tính là đang nói.
    public static let hang: TimeInterval = 0.2
    /// Mọi kênh "im lặng tuyệt đối" lâu hơn chừng này: đường tiếng có thể bị rút, giữ nguyên lượt.
    public static let frozenAfter: TimeInterval = 10
    public static let maxChannels = 64
    static let initialNoise = -60.0
    static let noiseBlock: TimeInterval = 0.5
    static let noiseBlocks = 10
    /// Thời hằng làm mượt mức để so to nhỏ giữa hai kênh: lên nhanh (tiếng mới bắt đầu), xuống chậm (ngắt âm tiết).
    static let smoothingRise: TimeInterval = 0.05
    static let smoothingFall: TimeInterval = 0.15

    struct Channel: Sendable {
        var number: Int
        var noiseFloor = SpeakerSwitchDetector.initialNoise
        var blocks: [Double]
        var blockCount = 0
        var blockIndex = 0
        var blockMinimum = 0.0
        var blockStart: TimeInterval?
        var smoothed = LevelMeter.floor
        var lastOpen: TimeInterval?
        var runStart: TimeInterval?
        var louderSince: TimeInterval?

        init(number: Int) {
            self.number = number
            blocks = [Double](repeating: 0, count: SpeakerSwitchDetector.noiseBlocks)
        }
    }

    public let limits: Limits
    public private(set) var activeChannel: Int?
    private var lastActive: Int?
    private var activeSince: TimeInterval?
    private var lastTime: TimeInterval?
    private var allSilentSince: TimeInterval?
    private var channels: [Channel]

    public init(channels: [Int], limits: Limits = Limits()) {
        var seen = Set<Int>()
        let numbers = channels.filter { $0 >= 0 && seen.insert($0).inserted }.prefix(Self.maxChannels)
        self.channels = numbers.map { Channel(number: $0) }
        self.limits = limits.validated
    }

    /// Ước lượng tiếng nền từng kênh (dBFS).
    public var noiseFloors: [Int: Double] {
        Dictionary(channels.map { ($0.number, $0.noiseFloor) }, uniquingKeysWith: { first, _ in first })
    }

    /// Đặt lại (rút và cắm lại thiết bị): lượt về "chưa ai", tiếng nền học lại.
    public mutating func reset() {
        channels = channels.map { Channel(number: $0.number) }
        activeChannel = nil
        lastActive = nil
        activeSince = nil
        lastTime = nil
        allSilentSince = nil
    }

    /// Mức từng kênh của một khung tiếng (10 đến 20 ms) lúc `time` (giây, tăng dần). Trả sự kiện khi lượt đổi.
    public mutating func update(levels: [Int: AudioLevel], at time: TimeInterval) -> [Event] {
        guard time.isFinite, !channels.isEmpty else { return [] }
        if let lastTime, time < lastTime { return [] }
        let delta = lastTime.map { min(max(time - $0, 0), 1) } ?? 0.02
        lastTime = time

        // Mọi kênh im lặng tuyệt đối lâu: có thể đã rút dây; không đổi gì.
        let present = channels.compactMap { levels[$0.number] }
        if !present.isEmpty, present.count == channels.count, present.allSatisfy(\.absoluteSilence) {
            allSilentSince = allSilentSince ?? time
            if time - (allSilentSince ?? time) >= Self.frozenAfter { return [] }
        } else {
            allSilentSince = nil
        }

        for index in channels.indices {
            let level = levels[channels[index].number]
            let rms =
                level.map { $0.absoluteSilence || !$0.rms.isFinite ? LevelMeter.floor : $0.rms } ?? LevelMeter.floor
            let threshold = max(channels[index].noiseFloor + limits.openAboveNoise, limits.absoluteFloor)
            let rising = rms > channels[index].smoothed
            let alpha = min(1, delta / (rising ? Self.smoothingRise : Self.smoothingFall))
            channels[index].smoothed += (rms - channels[index].smoothed) * alpha
            if rms >= threshold {
                if !isVoiced(channels[index], at: time - delta) {
                    channels[index].runStart = time
                }
                channels[index].lastOpen = time
            } else if !isVoiced(channels[index], at: time) {
                channels[index].runStart = nil
            }
            learnNoise(&channels[index], rms, at: time)
        }

        var events: [Event] = []
        let canSwitch = activeSince.map { time - $0 >= limits.minHold } ?? true
        if let active = activeChannel, let activeIndex = channels.firstIndex(where: { $0.number == active }) {
            let holder = channels[activeIndex]
            let holderVoiced = isVoiced(holder, at: time)
            // Đếm thời gian kênh khác lớn hơn người giữ lượt.
            for index in channels.indices where index != activeIndex {
                if isVoiced(channels[index], at: time),
                    channels[index].smoothed >= holder.smoothed + limits.takeoverMargin
                {
                    channels[index].louderSince = channels[index].louderSince ?? time
                } else {
                    channels[index].louderSince = nil
                }
            }
            if canSwitch, let next = bestChallenger(excluding: activeIndex, holderVoiced: holderVoiced, at: time) {
                events.append(take(next, at: time))
            } else if !holderVoiced, let lastOpen = holder.lastOpen ?? activeSince, time - lastOpen >= limits.release {
                activeChannel = nil
                events.append(.silence)
            }
        } else if canSwitch {
            let qualified = channels.indices.filter { isQualified(channels[$0], at: time) }
            if let best = qualified.max(by: { channels[$0].smoothed < channels[$1].smoothed }) {
                events.append(take(best, at: time))
            }
        }
        return events
    }

    // MARK: - Bên trong

    private func isVoiced(_ channel: Channel, at time: TimeInterval) -> Bool {
        guard let lastOpen = channel.lastOpen else { return false }
        return time - lastOpen <= Self.hang
    }

    private func isQualified(_ channel: Channel, at time: TimeInterval) -> Bool {
        guard isVoiced(channel, at: time), let start = channel.runStart else { return false }
        return time - start >= limits.attack - 1e-9
    }

    /// Kênh cướp được lượt: người giữ lượt im thì kênh có tiếng đủ `attack` (to nhất); người giữ lượt còn nói thì kênh
    /// lớn hơn đủ `takeover`.
    private func bestChallenger(excluding holder: Int, holderVoiced: Bool, at time: TimeInterval) -> Int? {
        let candidates = channels.indices.filter { index in
            guard index != holder, isQualified(channels[index], at: time) else { return false }
            if !holderVoiced { return true }
            guard let since = channels[index].louderSince else { return false }
            return time - since >= limits.takeover - 1e-9
        }
        return candidates.max { channels[$0].smoothed < channels[$1].smoothed }
    }

    private mutating func take(_ index: Int, at time: TimeInterval) -> Event {
        let previous = activeChannel ?? lastActive
        activeChannel = channels[index].number
        lastActive = activeChannel
        activeSince = time
        for other in channels.indices {
            channels[other].louderSince = nil
        }
        return .speaker(channel: channels[index].number, previous: previous)
    }

    /// Tiếng nền theo thống kê cực tiểu trên ``noiseBlocks`` khối ``noiseBlock`` giây.
    private func learnNoise(_ channel: inout Channel, _ level: Double, at time: TimeInterval) {
        if channel.blockStart == nil {
            channel.blockStart = time
            channel.blockMinimum = 0
        }
        channel.blockMinimum = min(channel.blockMinimum, level)
        if let start = channel.blockStart, time - start >= Self.noiseBlock {
            channel.blocks[channel.blockIndex] = channel.blockMinimum
            channel.blockIndex = (channel.blockIndex + 1) % Self.noiseBlocks
            channel.blockCount = min(channel.blockCount + 1, Self.noiseBlocks)
            channel.blockStart = time
            channel.blockMinimum = 0
        }
        var observed = channel.blockCount == 0 ? Self.initialNoise : 0
        for index in 0..<channel.blockCount {
            observed = min(observed, channel.blocks[index])
        }
        observed = min(observed, channel.blockMinimum)
        channel.noiseFloor = min(max(observed, LevelMeter.floor), 0)
    }
}
