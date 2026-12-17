import Foundation

/// Trễ tiếng (N3a, TV.3b): đường trễ một kênh cho tiếng gửi Zoom và tiếng bản ghi, để tiếng khớp môi với hình camera
/// đến chậm hơn. Lõi thuần; việc nối vào đường tiếng chờ có card thu và số đo trễ thật.
///
/// - Bộ đệm vòng cấp phát **một lần** lúc tạo; ``process(_:)`` không cấp phát, dùng được trên luồng âm thanh.
/// - Trễ 0 là đường đi thẳng: ra đúng từng mẫu vào.
/// - Đổi số trễ giữa chừng thì mờ chéo 10 ms giữa vị trí đọc cũ và mới, không có tiếng nổ.
/// - Không khoá: một luồng gọi ``setDelay(_:)`` và ``process(_:)`` (luồng âm thanh); luồng khác đổi trễ thì chuyển
///   giá trị qua cách riêng của bên gọi.
public struct AudioDelayLine: Sendable {
    /// Trễ tối đa (giây).
    public static let maxDelayLimit: Double = 0.4
    /// Độ dài mờ chéo khi đổi trễ (giây).
    public static let crossfadeDuration: Double = 0.010

    public let sampleRate: Double
    private var buffer: [Float]
    private var writeIndex = 0
    private var delaySamples = 0
    private var previousDelaySamples = 0
    private var fadeRemaining = 0
    private let fadeLength: Int

    /// - Parameters:
    ///   - sampleRate: tần số lấy mẫu; không hợp lệ thì dùng 48 kHz.
    ///   - maxDelay: trễ tối đa, kẹp về 0...``maxDelayLimit``.
    public init(sampleRate: Double, maxDelay: Double = AudioDelayLine.maxDelayLimit) {
        let rate = sampleRate.isFinite && sampleRate > 0 ? sampleRate : 48_000
        self.sampleRate = rate
        let limit = maxDelay.isFinite ? min(max(maxDelay, 0), Self.maxDelayLimit) : Self.maxDelayLimit
        buffer = [Float](repeating: 0, count: Int((limit * rate).rounded(.up)) + 1)
        fadeLength = max(1, Int((Self.crossfadeDuration * rate).rounded()))
    }

    /// Trễ đang dùng (giây).
    public var delay: Double { Double(delaySamples) / sampleRate }

    /// Số mẫu trễ tối đa bộ đệm chứa được.
    public var capacitySamples: Int { buffer.count - 1 }

    /// Đặt trễ (giây), kẹp về 0...trễ tối đa của bộ đệm. Đổi khác giá trị cũ thì bắt đầu mờ chéo.
    public mutating func setDelay(_ seconds: Double) {
        let raw = seconds.isFinite ? (seconds * sampleRate).rounded() : 0
        let samples = Int(min(max(raw, 0), Double(capacitySamples)))
        guard samples != delaySamples else { return }
        previousDelaySamples = fadeRemaining > 0 ? previousDelaySamples : delaySamples
        delaySamples = samples
        fadeRemaining = fadeLength
    }

    /// Trễ khối mẫu tại chỗ.
    public mutating func process(_ samples: UnsafeMutableBufferPointer<Float>) {
        let count = buffer.count
        buffer.withUnsafeMutableBufferPointer { ring in
            for index in samples.indices {
                ring[writeIndex] = samples[index]
                var output = ring[(writeIndex - delaySamples + count) % count]
                if fadeRemaining > 0 {
                    let old = ring[(writeIndex - previousDelaySamples + count) % count]
                    let t = Float(fadeLength - fadeRemaining + 1) / Float(fadeLength)
                    output = old + (output - old) * t
                    fadeRemaining -= 1
                }
                samples[index] = output
                writeIndex = writeIndex + 1 == count ? 0 : writeIndex + 1
            }
        }
    }

    /// Bản tiện cho mảng (test, công cụ); trên luồng âm thanh dùng bản con trỏ.
    public mutating func process(_ samples: inout [Float]) {
        samples.withUnsafeMutableBufferPointer { process($0) }
    }

    /// Xoá tiếng còn trong bộ đệm (đổi thiết bị, dừng ghi), giữ số trễ.
    public mutating func reset() {
        for index in buffer.indices {
            buffer[index] = 0
        }
        fadeRemaining = 0
        previousDelaySamples = delaySamples
    }
}
