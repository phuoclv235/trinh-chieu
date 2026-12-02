import Foundation

/// Phát hiện có tiếng nói theo năng lượng, có ngưỡng thích nghi theo tiếng nền (TP.2). Lúc không có tiếng nói thì
/// không cho âm thanh đi: tiết kiệm tiền nhận dạng và tránh chữ ma khi ban hát đang hát nhỏ hay lúc nghỉ.
///
/// Làm việc theo khung 20 ms trên PCM 16 kHz một kênh. Mở khi mức RMS vượt cả tiếng nền cộng ``Limits/margin`` lẫn
/// ``Limits/minimumLevel`` trong ``Limits/attackFrames`` khung liền; khi mở thì gửi kèm ``Limits/preRoll`` âm thanh
/// ngay trước đó (không mất từ đầu câu); đóng sau ``Limits/hangover`` dưới ngưỡng. Tiếng nền là mức thấp nhất trong
/// ``noiseWindow`` giây gần nhất (thống kê cực tiểu).
///
/// Không bao giờ sập; độ trễ thêm tối đa một khung (20 ms).
public struct SpeechGate: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        /// Tắt thì cho mọi âm thanh đi qua.
        public var enabled: Bool
        /// Âm thanh trước lúc mở được gửi kèm.
        public var preRoll: TimeInterval
        /// Giữ mở thêm sau khi tiếng nói dứt.
        public var hangover: TimeInterval
        /// Cao hơn tiếng nền ngần này (dB) mới coi là tiếng nói.
        public var margin: Double
        /// Mức RMS thấp nhất (dBFS) được coi là tiếng nói, dù tiếng nền rất nhỏ.
        public var minimumLevel: Double
        /// Số khung 20 ms liền vượt ngưỡng để mở (chống tiếng gõ, tiếng tách).
        public var attackFrames: Int

        public init(
            enabled: Bool = true, preRoll: TimeInterval = 0.3, hangover: TimeInterval = 0.5, margin: Double = 9,
            minimumLevel: Double = -50, attackFrames: Int = 2
        ) {
            self.enabled = enabled
            self.preRoll = preRoll
            self.hangover = hangover
            self.margin = margin
            self.minimumLevel = minimumLevel
            self.attackFrames = attackFrames
        }

        /// Giá trị hỏng (âm, NaN, vô hạn, quá lớn) về mặc định.
        public var validated: Limits {
            let fallback = Limits()
            func seconds(_ value: TimeInterval, _ otherwise: TimeInterval) -> TimeInterval {
                value.isFinite && value >= 0 && value <= 10 ? value : otherwise
            }
            return Limits(
                enabled: enabled, preRoll: seconds(preRoll, fallback.preRoll),
                hangover: seconds(hangover, fallback.hangover),
                margin: margin.isFinite && margin >= 0 && margin <= 60 ? margin : fallback.margin,
                minimumLevel: minimumLevel.isFinite && minimumLevel <= 0 && minimumLevel >= LevelMeter.floor
                    ? minimumLevel : fallback.minimumLevel,
                attackFrames: (1...50).contains(attackFrames) ? attackFrames : fallback.attackFrames)
        }
    }

    public static let frameSamples = 320
    static let frameSeconds = Double(frameSamples) / AudioFormatConverter.outputRate
    /// Tiếng nền ban đầu (dBFS) trước khi học được.
    static let initialNoise: Double = -60
    /// Cửa sổ nhớ mức thấp nhất để ước lượng tiếng nền.
    public static let noiseWindow: TimeInterval = 5
    static let blockSeconds: TimeInterval = 0.5

    public private(set) var limits: Limits
    /// Đang cho âm thanh đi.
    public private(set) var isOpen = false
    /// Ước lượng tiếng nền hiện tại (dBFS).
    public private(set) var noiseFloor = SpeechGate.initialNoise

    private var pending: [Int16] = []
    /// Các khung gần nhất lúc đóng, cho phần gửi kèm khi mở.
    private var recent: [[Int16]] = []
    private var loudRun = 0
    private var quietRun = 0
    /// Mức thấp nhất của từng khối ``blockSeconds`` trong ``noiseWindow`` gần nhất.
    private var blocks: [Double] = []
    private var blockMinimum: Double = 0
    private var blockFrames = 0

    public init(limits: Limits = Limits()) {
        self.limits = limits.validated
    }

    public mutating func update(_ limits: Limits) {
        self.limits = limits.validated
        if !self.limits.enabled { reset() }
    }

    public mutating func reset() {
        isOpen = false
        pending.removeAll()
        recent.removeAll()
        loudRun = 0
        quietRun = 0
        noiseFloor = Self.initialNoise
        blocks.removeAll()
        blockMinimum = 0
        blockFrames = 0
    }

    /// Nhận âm thanh, trả phần được gửi đi (có thể rỗng, có thể kèm âm thanh trước đó khi vừa mở).
    public mutating func process(_ samples: [Int16]) -> [Int16] {
        guard limits.enabled else { return samples }
        pending.append(contentsOf: samples)
        var output = [Int16]()
        var offset = 0
        while pending.count - offset >= Self.frameSamples {
            let frame = Array(pending[offset..<(offset + Self.frameSamples)])
            offset += Self.frameSamples
            output.append(contentsOf: handle(frame))
        }
        pending.removeFirst(offset)
        return output
    }

    private mutating func handle(_ frame: [Int16]) -> [Int16] {
        let level = Self.rms(frame)
        let threshold = max(noiseFloor + limits.margin, limits.minimumLevel)
        let loud = level > threshold
        learn(level)
        if isOpen {
            if loud {
                quietRun = 0
            } else {
                quietRun += 1
                if Double(quietRun) * Self.frameSeconds >= limits.hangover {
                    close()
                }
            }
            return frame
        }
        remember(frame)
        loudRun = loud ? loudRun + 1 : 0
        guard loudRun >= limits.attackFrames else { return [] }
        isOpen = true
        quietRun = 0
        loudRun = 0
        let opened = recent.flatMap { $0 }
        recent.removeAll()
        return opened
    }

    private mutating func close() {
        isOpen = false
        quietRun = 0
        loudRun = 0
        recent.removeAll()
    }

    /// Giữ các khung đủ cho `preRoll` cộng các khung đang dồn để mở.
    private mutating func remember(_ frame: [Int16]) {
        recent.append(frame)
        let keep = Int((limits.preRoll / Self.frameSeconds).rounded(.up)) + limits.attackFrames
        if recent.count > keep {
            recent.removeFirst(recent.count - keep)
        }
    }

    /// Tiếng nền theo thống kê cực tiểu: mức thấp nhất trong ``noiseWindow`` giây gần nhất. Lời nói thật luôn có
    /// chỗ ngắt (giữa âm tiết, giữa câu) nên không bị học thành tiếng nền; tiếng ù đều thì sau tối đa ``noiseWindow``
    /// giây thành tiếng nền và cổng tự đóng.
    private mutating func learn(_ level: Double) {
        blockMinimum = min(blockMinimum, level)
        blockFrames += 1
        if Double(blockFrames) * Self.frameSeconds >= Self.blockSeconds {
            blocks.append(blockMinimum)
            if Double(blocks.count) * Self.blockSeconds > Self.noiseWindow {
                blocks.removeFirst()
            }
            blockMinimum = 0
            blockFrames = 0
        }
        let observed = min(blocks.min() ?? Self.initialNoise, blockFrames > 0 ? blockMinimum : 0)
        noiseFloor = min(max(observed, LevelMeter.floor), 0)
    }

    static func rms(_ frame: [Int16]) -> Double {
        guard !frame.isEmpty else { return LevelMeter.floor }
        var energy = 0.0
        for sample in frame {
            let value = Double(sample) / 32_768
            energy += value * value
        }
        return LevelMeter.decibels((energy / Double(frame.count)).squareRoot())
    }
}
