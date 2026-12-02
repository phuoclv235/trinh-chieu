import Foundation

/// Kênh lấy tiếng người giảng trong khung PCM nhiều kênh (TP.2). Số kênh đếm từ 0.
public enum ChannelSelection: Sendable, Hashable, Codable {
    /// Một kênh (Wing USB: kênh của bus "Lời nói").
    case single(Int)
    /// Cặp kênh trộn về một kênh (trung bình hai kênh, không tràn).
    case pair(Int, Int)

    /// Các kênh cần có trong khung.
    public var channels: [Int] {
        switch self {
        case .single(let channel): [channel]
        case .pair(let left, let right): [left, right]
        }
    }

    /// Kênh lớn nhất mà lựa chọn cần; khung có ít kênh hơn thì không lấy được tiếng.
    public var highestChannel: Int { channels.max() ?? 0 }
}

/// Lý do một khung âm thanh không cho ra mẫu nào.
public enum AudioInputIssue: Sendable, Hashable, Codable {
    /// Tần số lấy mẫu hoặc số kênh không hợp lệ (0, âm, NaN, quá lớn).
    case invalidFormat
    /// Khung có ít kênh hơn kênh đã chọn (chọn sai kênh hoặc thiết bị đổi cấu hình).
    case channelMissing
}

/// Đổi khung PCM nhiều kênh, tần số bất kỳ, Float32 hoặc Int16 (xen kẽ kênh) ra PCM 16 kHz một kênh Int16 cho
/// ``SpeechTranscribing/append(_:)``.
///
/// Lấy mẫu lại bằng bộ lọc sinc cửa sổ Blackman, bảng đa pha 256 pha tính sẵn lúc khởi tạo; cắt tần ở 7,2 kHz (dưới
/// tần Nyquist 8 kHz của đầu ra) nên đủ cho lời nói và không gập phổ. Giữ trạng thái giữa các khung nên ghép liền
/// mạch; trễ cố định bằng nửa chiều dài bộ lọc (khoảng 1 ms).
///
/// Không bao giờ ném lỗi hay sập: định dạng hỏng thì trả rỗng và ghi ``lastIssue``; mẫu NaN, vô hạn coi là 0; khung
/// dài quá ``maxFrameSeconds`` chỉ giữ phần cuối (chữ trễ vô ích hơn chữ thiếu).
public struct AudioFormatConverter: Sendable {
    public static let outputRate: Double = 16_000
    /// Tần cắt của bộ lọc chống gập phổ.
    public static let cutoff: Double = 7_200
    /// Phần cuối dài nhất được giữ của một khung.
    public static let maxFrameSeconds: Double = 2
    /// Tần số lấy mẫu vào lớn nhất được nhận.
    public static let maxInputRate: Double = 768_000
    public static let maxChannels = 1_024
    static let phases = 256
    /// Số mẫu vào mỗi bên của bộ lọc, tính theo một mẫu ra.
    static let zeroCrossings = 16

    public let inputRate: Double
    public let selection: ChannelSelection
    public private(set) var lastIssue: AudioInputIssue?

    private let valid: Bool
    private let step: Double
    /// Nửa chiều dài bộ lọc, tính theo mẫu vào.
    private let halfWidth: Int
    /// `phases + 1` hàng, mỗi hàng `2 * halfWidth` hệ số đã chuẩn hoá tổng bằng 1.
    private let table: [Float]
    private let passthrough: Bool
    private var history: [Float]
    /// Vị trí mẫu ra kế tiếp, tính theo chỉ số trong `history`.
    private var position: Double

    public init(inputRate: Double, selection: ChannelSelection = .single(0)) {
        self.inputRate = inputRate
        self.selection = selection
        let rateOK = inputRate.isFinite && inputRate >= 1_000 && inputRate <= Self.maxInputRate
        let channelsOK = selection.channels.allSatisfy { $0 >= 0 && $0 < Self.maxChannels }
        valid = rateOK && channelsOK
        let rate = rateOK ? inputRate : Self.outputRate
        step = rate / Self.outputRate
        passthrough = abs(rate - Self.outputRate) < 0.5
        if passthrough {
            halfWidth = 0
            table = []
        } else {
            // Hạ tần: bộ lọc rộng theo tỉ lệ; nâng tần: rộng theo mẫu vào.
            let width = Int((Double(Self.zeroCrossings) * max(1, step)).rounded(.up))
            halfWidth = max(width, 2)
            table = Self.makeTable(rate: rate, halfWidth: halfWidth)
        }
        history = [Float](repeating: 0, count: max(halfWidth - 1, 0))
        position = Double(max(halfWidth - 1, 0))
    }

    /// Xoá trạng thái (đổi thiết bị, nối lại phiên).
    public mutating func reset() {
        history = [Float](repeating: 0, count: max(halfWidth - 1, 0))
        position = Double(max(halfWidth - 1, 0))
        lastIssue = nil
    }

    /// Khung Float32 xen kẽ kênh, biên độ -1...1.
    public mutating func convert(interleaved samples: [Float], channelCount: Int) -> [Int16] {
        guard let picked = pick(samples.count, channelCount: channelCount, sample: { samples[$0] }) else {
            return []
        }
        return resample(picked)
    }

    /// Khung Int16 xen kẽ kênh.
    public mutating func convert(interleaved samples: [Int16], channelCount: Int) -> [Int16] {
        guard
            let picked = pick(samples.count, channelCount: channelCount, sample: { Float(samples[$0]) / 32_768 })
        else {
            return []
        }
        return resample(picked)
    }

    // MARK: - Chọn kênh

    private mutating func pick(_ count: Int, channelCount: Int, sample: (Int) -> Float) -> [Float]? {
        guard valid, channelCount > 0, channelCount <= Self.maxChannels else {
            lastIssue = .invalidFormat
            return nil
        }
        guard selection.highestChannel < channelCount else {
            lastIssue = .channelMissing
            return nil
        }
        lastIssue = nil
        let frames = count / channelCount
        let keep = min(frames, Int(Self.maxFrameSeconds * inputRate))
        let first = frames - keep
        var mono = [Float]()
        mono.reserveCapacity(keep)
        let channels = selection.channels
        for frame in first..<frames {
            let base = frame * channelCount
            var sum: Float = 0
            for channel in channels {
                let value = sample(base + channel)
                sum += value.isFinite ? min(max(value, -1), 1) : 0
            }
            mono.append(sum / Float(channels.count))
        }
        return mono
    }

    // MARK: - Lấy mẫu lại

    private mutating func resample(_ input: [Float]) -> [Int16] {
        if passthrough {
            return input.map(Self.quantize)
        }
        history.append(contentsOf: input)
        var output = [Int16]()
        output.reserveCapacity(Int(Double(input.count) / step) + 2)
        let taps = 2 * halfWidth
        let halfWidth = halfWidth
        let step = step
        var position = position
        table.withUnsafeBufferPointer { table in
            history.withUnsafeBufferPointer { history in
                while true {
                    let base = Int(position.rounded(.down))
                    guard base + halfWidth < history.count else { break }
                    let fraction = position - Double(base)
                    let phase = min(Int((fraction * Double(Self.phases)).rounded()), Self.phases)
                    let row = phase * taps
                    let start = base - halfWidth + 1
                    var sum: Float = 0
                    for tap in 0..<taps {
                        sum += history[start + tap] * table[row + tap]
                    }
                    output.append(Self.quantize(sum))
                    position += step
                }
            }
        }
        // Bỏ phần đã dùng, giữ đủ mẫu cho cửa sổ của mẫu ra kế tiếp.
        let drop = max(0, min(Int(position.rounded(.down)) - halfWidth + 1, history.count))
        if drop > 0 {
            history.removeFirst(drop)
            position -= Double(drop)
        }
        self.position = position
        return output
    }

    static func quantize(_ value: Float) -> Int16 {
        guard value.isFinite else { return 0 }
        let scaled = (min(max(value, -1), 1) * 32_767).rounded()
        return Int16(scaled)
    }

    /// Hệ số bộ lọc cho mẫu vào thứ `start + tap` khi mẫu ra nằm ở `base + phase / phases`.
    static func makeTable(rate: Double, halfWidth: Int) -> [Float] {
        let taps = 2 * halfWidth
        // Nâng tần (vào dưới 16 kHz): cắt dưới tần Nyquist của đầu vào.
        let normalized = min(cutoff, 0.45 * rate) / rate
        var table = [Float](repeating: 0, count: (phases + 1) * taps)
        for phase in 0...phases {
            let fraction = Double(phase) / Double(phases)
            var row = [Double](repeating: 0, count: taps)
            var total = 0.0
            for tap in 0..<taps {
                // Khoảng cách từ mẫu vào tới mẫu ra, tính theo mẫu vào.
                let distance = Double(tap - halfWidth + 1) - fraction
                let x = 2 * normalized * distance
                let sinc = abs(x) < 1e-9 ? 1 : sin(Double.pi * x) / (Double.pi * x)
                let t = (distance + Double(halfWidth)) / Double(2 * halfWidth)
                let window =
                    t <= 0 || t >= 1 ? 0 : 0.42 - 0.5 * cos(2 * Double.pi * t) + 0.08 * cos(4 * Double.pi * t)
                let weight = sinc * window
                row[tap] = weight
                total += weight
            }
            let scale = total.magnitude > 1e-12 ? 1 / total : 0
            for tap in 0..<taps {
                table[phase * taps + tap] = Float(row[tap] * scale)
            }
        }
        return table
    }
}
