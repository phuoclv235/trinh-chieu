import Foundation

/// Mức âm của một khung cho đồng hồ mức ở bảng Phiên dịch.
public struct AudioLevel: Sendable, Hashable, Codable {
    /// Đỉnh theo dBFS (0 là tràn thang); khung im lặng là ``LevelMeter/floor``.
    public var peak: Double
    /// RMS theo dBFS.
    public var rms: Double
    /// Có đoạn kẹt đỉnh (nhiều mẫu liền nhau ở mức tràn thang): giảm gain ở bàn trộn.
    public var clipping: Bool
    /// Toàn số 0 đã kéo dài quá ``LevelMeter/silenceAfter``: dây chưa cắm hoặc chọn sai kênh.
    public var absoluteSilence: Bool

    public init(peak: Double, rms: Double, clipping: Bool, absoluteSilence: Bool) {
        self.peak = peak
        self.rms = rms
        self.clipping = clipping
        self.absoluteSilence = absoluteSilence
    }
}

/// Đo mức đỉnh, RMS, kẹt đỉnh và "im lặng tuyệt đối" trên PCM 16 kHz một kênh Int16 (sau ``AudioFormatConverter``).
///
/// Im lặng tuyệt đối khác im lặng bình thường: micro thật luôn có tiếng nền vài mẫu khác 0, còn toàn số 0 nghĩa là
/// không có tín hiệu tới. Không bao giờ sập; khung rỗng giữ trạng thái cũ.
public struct LevelMeter: Sendable {
    /// Mức thấp nhất báo ra (dBFS), cho khung toàn số 0.
    public static let floor: Double = -120
    /// Số mẫu tràn thang liền nhau thì coi là kẹt đỉnh.
    public static let clipRun = 3
    static let clipValue: Int16 = 32_766

    /// Toàn số 0 lâu ngần này (giây) thì báo im lặng tuyệt đối.
    public var silenceAfter: TimeInterval
    public let sampleRate: Double
    private var zeroRun = 0
    /// Số mẫu tràn thang liền nhau tính tới cuối khung trước: đoạn kẹt đỉnh nằm vắt qua hai khung vẫn được nhận.
    private var clipCount = 0

    public init(sampleRate: Double = AudioFormatConverter.outputRate, silenceAfter: TimeInterval = 2) {
        self.sampleRate = sampleRate.isFinite && sampleRate > 0 ? sampleRate : AudioFormatConverter.outputRate
        self.silenceAfter = silenceAfter.isFinite && silenceAfter > 0 ? silenceAfter : 2
    }

    public mutating func reset() {
        zeroRun = 0
        clipCount = 0
    }

    public mutating func measure(_ samples: [Int16]) -> AudioLevel {
        var peak: Int32 = 0
        var energy = 0.0
        var clipping = false
        for sample in samples {
            let magnitude = abs(Int32(sample))
            peak = max(peak, magnitude)
            let value = Double(sample) / 32_768
            energy += value * value
            if magnitude >= Int32(Self.clipValue) {
                clipCount += 1
                if clipCount >= Self.clipRun { clipping = true }
            } else {
                clipCount = 0
            }
            if sample == 0 {
                zeroRun += 1
            } else {
                zeroRun = 0
            }
        }
        let rms = samples.isEmpty ? 0 : (energy / Double(samples.count)).squareRoot()
        return AudioLevel(
            peak: Self.decibels(Double(peak) / 32_768), rms: Self.decibels(rms), clipping: clipping,
            absoluteSilence: Double(zeroRun) >= silenceAfter * sampleRate)
    }

    /// Biên độ 0...1 ra dBFS, chặn dưới ở ``floor``.
    public static func decibels(_ amplitude: Double) -> Double {
        guard amplitude.isFinite, amplitude > 0 else { return floor }
        return max(20 * log10(amplitude), floor)
    }
}
