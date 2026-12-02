import Foundation

/// Âm thanh đã đổi về 16 kHz, một kênh, PCM 16 bit có dấu, little-endian: dạng mọi dịch vụ đều nhận.
public struct ProbeAudio: Sendable {
    public static let sampleRate = 16_000
    /// Mỗi khối gửi đi dài 100 ms.
    public static let chunkDuration: TimeInterval = 0.1
    public static let samplesPerChunk = 1_600

    public let samples: [Int16]

    public init(samples: [Int16]) {
        self.samples = samples
    }

    public var duration: TimeInterval {
        Double(samples.count) / Double(Self.sampleRate)
    }

    /// Các khối 100 ms dạng byte little-endian; khối cuối có thể ngắn hơn.
    public func chunks() -> [Data] {
        stride(from: 0, to: samples.count, by: Self.samplesPerChunk).map { start in
            let end = min(start + Self.samplesPerChunk, samples.count)
            var data = Data(capacity: (end - start) * 2)
            for sample in samples[start..<end] {
                let value = UInt16(bitPattern: sample)
                data.append(UInt8(value & 0xFF))
                data.append(UInt8(value >> 8))
            }
            return data
        }
    }

    /// Mức âm (dBFS) của từng cửa sổ 100 ms.
    public func levels() -> [Double] {
        stride(from: 0, to: samples.count, by: Self.samplesPerChunk).map { start in
            let window = samples[start..<min(start + Self.samplesPerChunk, samples.count)]
            let sum = window.reduce(0.0) { $0 + Double($1) * Double($1) }
            let rms = (sum / Double(window.count)).squareRoot() / Double(Int16.max)
            return rms > 0 ? 20 * log10(rms) : -120
        }
    }
}

/// Bản đồ lặng và tiếng nói theo mức âm, dùng để đếm chữ bịa (chữ chốt nằm trọn trong khoảng lặng) và để ước mốc
/// âm thanh kết thúc khi dịch vụ không trả mốc giờ.
public struct SpeechActivity: Sendable, Hashable {
    /// Ngưỡng lặng mặc định: dưới -45 dBFS.
    public static let defaultThreshold = -45.0
    /// Khoảng lặng tính khi dài ít nhất 1 giây.
    public static let minimumSilence: TimeInterval = 1

    /// Các khoảng lặng dài ít nhất ``minimumSilence``, theo giây trong tệp.
    public let silences: [ClosedRange<TimeInterval>]
    /// Các khoảng có tiếng (mức trên ngưỡng), theo giây trong tệp.
    public let speech: [ClosedRange<TimeInterval>]

    public init(
        levels: [Double], window: TimeInterval = ProbeAudio.chunkDuration, threshold: Double = defaultThreshold
    ) {
        var silences: [ClosedRange<TimeInterval>] = []
        var speech: [ClosedRange<TimeInterval>] = []
        var index = 0
        while index < levels.count {
            let loud = levels[index] >= threshold
            var end = index
            while end < levels.count, (levels[end] >= threshold) == loud {
                end += 1
            }
            let range = Double(index) * window...Double(end) * window
            if loud {
                speech.append(range)
            } else if range.upperBound - range.lowerBound >= Self.minimumSilence {
                silences.append(range)
            }
            index = end
        }
        self.silences = silences
        self.speech = speech
    }

    public init(audio: ProbeAudio, threshold: Double = defaultThreshold) {
        self.init(levels: audio.levels(), threshold: threshold)
    }

    /// Chữ chốt nằm trọn trong một khoảng lặng.
    public func isInSilence(start: TimeInterval, end: TimeInterval) -> Bool {
        silences.contains { $0.lowerBound <= start && end <= $0.upperBound }
    }

    /// Mốc kết thúc của khoảng có tiếng gần nhất trước `time`: ước mốc âm thanh của chữ tới lúc `time`.
    public func lastSpeechEnd(before time: TimeInterval) -> TimeInterval? {
        speech.last { $0.lowerBound < time }.map { Swift.min($0.upperBound, time) }
    }
}
