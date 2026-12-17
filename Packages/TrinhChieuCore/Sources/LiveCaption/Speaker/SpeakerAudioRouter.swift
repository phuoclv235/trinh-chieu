import Foundation

/// Chọn mẫu tiếng của kênh đang giữ lượt để đưa vào bộ nhận dạng (TA.4 mục 4.3): chỉ một luồng tới bộ nhận dạng.
///
/// Giữ ``preRoll`` giây gần nhất của từng kênh (vòng cố định, cấp phát một lần) để khi lượt vừa đổi thì phát âm đầu của
/// người mới trước, nối bằng mờ chéo ``crossfade`` để không có tiếng nổ. Phần phát bù làm luồng lệch sau thời gian thật;
/// lệch được trả dần bằng cách bỏ mẫu ở khung lặng kế tiếp, nên không tích luỹ.
public struct SpeakerAudioRouter: Sendable {
    /// Khung có RMS dưới mức này (dBFS) là khung lặng, được bỏ để trả lệch.
    public static let quietLevel = -40.0

    public let channels: [Int]
    public let sampleRate: Double
    public let preRollSamples: Int
    public let crossfadeSamples: Int
    /// Số mẫu đầu ra đang đi sau thời gian thật (do phát bù).
    public private(set) var lag = 0
    public private(set) var routedChannel: Int?

    private var rings: [[Float]]
    private var ringPosition: [Int]
    private var ringFilled: [Int]

    public init(channels: [Int], sampleRate: Double, preRoll: TimeInterval = 0.3, crossfade: TimeInterval = 0.02) {
        var seen = Set<Int>()
        self.channels = Array(channels.filter { $0 >= 0 && seen.insert($0).inserted }.prefix(64))
        let rate = sampleRate.isFinite && sampleRate > 0 ? min(sampleRate, 192_000) : 48_000
        self.sampleRate = rate
        let pre = preRoll.isFinite ? min(max(preRoll, 0), 2) : 0.3
        let preSamples = Int((pre * rate).rounded())
        preRollSamples = preSamples
        crossfadeSamples = Int(((crossfade.isFinite ? min(max(crossfade, 0), 0.2) : 0.02) * rate).rounded())
        let count = self.channels.count
        rings = [[Float]](repeating: [Float](repeating: 0, count: max(preSamples, 1)), count: count)
        ringPosition = [Int](repeating: 0, count: count)
        ringFilled = [Int](repeating: 0, count: count)
    }

    /// Đặt lại (rút và cắm lại thiết bị).
    public mutating func reset() {
        for index in rings.indices {
            for sample in rings[index].indices { rings[index][sample] = 0 }
            ringPosition[index] = 0
            ringFilled[index] = 0
        }
        lag = 0
        routedChannel = nil
    }

    /// `frames[kênh]`: mẫu của một khung, mọi kênh cùng độ dài (kênh thiếu coi là lặng). Trả mẫu một kênh để gửi đi.
    /// Chưa ai giữ lượt: theo kênh đã chọn gần nhất, hoặc trộn đều mọi kênh nếu chưa từng có ai.
    public mutating func route(frames: [Int: [Float]], active: Int?) -> [Float] {
        let length = frames.values.map(\.count).max() ?? 0
        let target = active.flatMap { channels.contains($0) ? $0 : nil } ?? routedChannel
        var output: [Float]
        if let target {
            let frame = Self.fit(frames[target], length)
            if let previous = routedChannel, previous != target, let index = channels.firstIndex(of: target) {
                output = switched(from: Self.fit(frames[previous], length), to: frame, preRoll: history(index))
                lag += preRollFilled(index)
            } else if lag > 0, Self.rms(frame) < Self.quietLevel {
                let drop = min(lag, frame.count)
                lag -= drop
                output = Array(frame[drop...])
            } else {
                output = frame
            }
            routedChannel = target
        } else {
            output = [Float](repeating: 0, count: length)
            let present = channels.compactMap { frames[$0] }
            if !present.isEmpty {
                let scale = 1 / Float(present.count)
                for frame in present {
                    for index in 0..<min(frame.count, length) {
                        output[index] += frame[index] * scale
                    }
                }
            }
        }
        for (index, channel) in channels.enumerated() {
            remember(Self.fit(frames[channel], length), at: index)
        }
        return output
    }

    // MARK: - Bên trong

    /// Mờ chéo từ khung của kênh cũ sang đầu phần phát bù của kênh mới, rồi phần còn lại và khung hiện tại.
    private func switched(from old: [Float], to frame: [Float], preRoll: [Float]) -> [Float] {
        var output: [Float] = []
        output.reserveCapacity(preRoll.count + frame.count)
        let joined = preRoll + frame
        let fade = min(crossfadeSamples, joined.count, old.count)
        for index in 0..<joined.count {
            if index < fade {
                let t = Float(index + 1) / Float(fade + 1)
                output.append(old[index] * (1 - t) + joined[index] * t)
            } else {
                output.append(joined[index])
            }
        }
        return output
    }

    private func preRollFilled(_ index: Int) -> Int {
        min(ringFilled[index], preRollSamples)
    }

    /// ``preRollSamples`` mẫu gần nhất của kênh, cũ trước (ít hơn nếu kênh mới bắt đầu).
    private func history(_ index: Int) -> [Float] {
        let count = preRollFilled(index)
        guard count > 0 else { return [] }
        let ring = rings[index]
        let start = (ringPosition[index] - count + ring.count) % ring.count
        return (0..<count).map { ring[(start + $0) % ring.count] }
    }

    private mutating func remember(_ frame: [Float], at index: Int) {
        guard preRollSamples > 0 else { return }
        let size = rings[index].count
        for sample in frame.suffix(size) {
            rings[index][ringPosition[index]] = sample
            ringPosition[index] = (ringPosition[index] + 1) % size
        }
        ringFilled[index] = min(ringFilled[index] + frame.count, size)
    }

    static func fit(_ frame: [Float]?, _ length: Int) -> [Float] {
        guard let frame else { return [Float](repeating: 0, count: length) }
        if frame.count == length { return frame.map { $0.isFinite ? $0 : 0 } }
        var result = Array(frame.prefix(length)).map { $0.isFinite ? $0 : 0 }
        if result.count < length { result += [Float](repeating: 0, count: length - result.count) }
        return result
    }

    static func rms(_ frame: [Float]) -> Double {
        guard !frame.isEmpty else { return LevelMeter.floor }
        var energy = 0.0
        for sample in frame { energy += Double(sample) * Double(sample) }
        let value = (energy / Double(frame.count)).squareRoot()
        return value > 0 ? max(20 * log10(value), LevelMeter.floor) : LevelMeter.floor
    }
}
