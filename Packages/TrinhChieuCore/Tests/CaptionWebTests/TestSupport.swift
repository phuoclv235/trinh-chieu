import Foundation
import LiveCaption

@testable import CaptionWeb

/// Đồng hồ giả: chỉ tiến khi test gọi `advance`.
final class TestClock: CaptionClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_800_000_000)

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }

    func sleep(for seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: 1_000_000)
    }
}

/// UUID cố định từ một số, để so JSON.
func lineID(_ number: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012ld", number)) ?? UUID()
}

func line(_ number: Int, _ text: String, origin: CaptionOrigin = .machine) -> CaptionLine {
    CaptionLine(
        id: lineID(number), text: text, origin: origin,
        readyAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(number)))
}

func frame(vi: [CaptionLine] = [], en: [CaptionLine] = []) -> CaptionFrame {
    var lines: [CaptionLanguage: [CaptionLine]] = [:]
    if !vi.isEmpty {
        lines[.vietnamese] = vi
    }
    if !en.isEmpty {
        lines[.english] = en
    }
    return CaptionFrame(lines: lines)
}

extension CaptionBroadcastHub.SubscribeResult {
    var subscription: CaptionBroadcastHub.Subscription? {
        if case .subscribed(let subscription) = self {
            return subscription
        }
        return nil
    }
}

/// Bộ sinh số có hạt giống (SplitMix64), cùng chuỗi trên mọi máy.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension HTTPRequestParser {
    static func parse(_ text: String) -> Result {
        var parser = HTTPRequestParser()
        return parser.feed(Array(text.utf8))
    }
}
