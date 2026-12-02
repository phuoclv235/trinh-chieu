import Foundation

/// Nhịp nối lại bộ nhận dạng sau khi mất mạng hay dịch vụ đóng kết nối (TP.2): 0,5, 1, 2, 5 giây rồi mỗi 5 giây,
/// cộng trừ ``jitter`` ngẫu nhiên có hạt giống (nhiều máy không cùng gõ cửa một lúc; test lặp lại được).
public struct ReconnectPolicy: Sendable {
    public static let defaultDelays: [TimeInterval] = [0.5, 1, 2, 5]

    public let delays: [TimeInterval]
    /// Tỉ lệ dao động, 0,2 là cộng trừ 20 %.
    public let jitter: Double
    /// Số lần thử từ lần nối được gần nhất.
    public private(set) var attempts = 0
    private var random: SplitMix64

    public init(delays: [TimeInterval] = defaultDelays, jitter: Double = 0.2, seed: UInt64 = 0x5452_4E43) {
        let cleaned = delays.filter { $0.isFinite && $0 >= 0 }.map { min($0, 300) }
        self.delays = cleaned.isEmpty ? Self.defaultDelays : cleaned
        self.jitter = jitter.isFinite ? min(max(jitter, 0), 0.9) : 0.2
        self.random = SplitMix64(seed: seed)
    }

    /// Chờ ngần này rồi thử lại; lần sau cùng lặp lại mãi.
    public mutating func nextDelay() -> TimeInterval {
        let base = delays[min(attempts, delays.count - 1)]
        attempts = attempts == Int.max ? attempts : attempts + 1
        let unit = Double(random.next() >> 11) / Double(1 << 53)
        return max(0, base * (1 + jitter * (2 * unit - 1)))
    }

    /// Nối được: lần mất sau bắt đầu lại từ 0,5 giây.
    public mutating func succeeded() {
        attempts = 0
    }
}

/// Bộ sinh số ngẫu nhiên nhỏ, tất định theo hạt giống.
struct SplitMix64: Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Bộ đệm vòng giữ vài giây âm thanh gần nhất (PCM 16 kHz Int16): gửi bù khi nối lại sau mất mạng, gửi chồng khi
/// nối phiên mới trước lúc phiên cũ hết hạn. Đầy thì bỏ phần cũ nhất: chữ trễ vô ích hơn chữ thiếu.
public struct AudioRingBuffer: Sendable {
    public let capacity: Int
    private var storage: [Int16]
    private var start = 0
    public private(set) var count = 0
    /// Số mẫu đã bị bỏ vì đầy, từ lúc tạo.
    public private(set) var dropped = 0

    public init(seconds: TimeInterval = 5, sampleRate: Double = AudioFormatConverter.outputRate) {
        let wanted = seconds.isFinite && sampleRate.isFinite ? seconds * sampleRate : 0
        capacity = Int(min(max(wanted, 1), 16_000 * 600))
        storage = [Int16](repeating: 0, count: capacity)
    }

    public var isEmpty: Bool { count == 0 }

    public mutating func append(_ samples: [Int16]) {
        // Khung dài hơn sức chứa: chỉ phần cuối có ích.
        let tail = samples.count > capacity ? samples.suffix(capacity) : samples[...]
        dropped += samples.count - tail.count
        for sample in tail {
            if count == capacity {
                start = (start + 1) % capacity
                count -= 1
                dropped += 1
            }
            storage[(start + count) % capacity] = sample
            count += 1
        }
    }

    /// Lấy hết và xoá (gửi bù khi nối lại).
    public mutating func drain() -> [Int16] {
        let samples = latest(count)
        removeAll()
        return samples
    }

    /// `limit` mẫu gần nhất, không xoá (gửi chồng khi nối phiên mới).
    public func latest(_ limit: Int) -> [Int16] {
        let take = min(max(limit, 0), count)
        var samples = [Int16]()
        samples.reserveCapacity(take)
        let first = start + count - take
        for index in 0..<take {
            samples.append(storage[(first + index) % capacity])
        }
        return samples
    }

    public mutating func removeAll() {
        start = 0
        count = 0
    }
}
