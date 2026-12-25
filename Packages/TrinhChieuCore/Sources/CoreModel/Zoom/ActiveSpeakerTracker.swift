import Foundation

/// Người đang nói có quán tính (TZ.6), cho luồng ``ZoomFeed/speaker`` và cho Sân khấu nhấn ô người nói.
///
/// - Chưa có ai: người đầu tiên nói được chọn ngay.
/// - Đã có người: người khác phải nói liên tục ``switchAfter`` mới đổi, để tiếng ho hay một câu chen không làm nhảy
///   hình. Nhiều người cùng đủ điều kiện thì người nói lâu nhất thắng; bằng nhau thì người đứng trước trong danh sách.
/// - Hai người cùng nói: người vừa được chọn giữ hình. Người kia chỉ giành lại khi người đang chọn im, hoặc khi họ im
///   rồi nói lại từ đầu; nhờ vậy hai micrô cùng có tiếng không làm hình đổi qua lại liên tục.
/// - Ngắt quãng ngắn hơn ``pauseTolerance`` giữa các từ vẫn tính là nói liên tục (cờ nói của Zoom chớp theo từ).
/// - Người đang được chọn im thì vẫn giữ (như Zoom). Người đó rời phòng thì đổi ngay sang người đang nói lâu nhất,
///   không ai nói thì về `nil`.
/// - Không bao giờ chọn chính Cầu nối (`isSelf`) hay mã trong `excluded` (các Cầu nối khác của Hệ thống).
///
/// Không đọc đồng hồ thật: `now` do người gọi đưa vào, nên kiểm được bằng đồng hồ giả.
public struct ActiveSpeakerTracker: Sendable, Equatable {
    public static let switchAfter: Duration = .milliseconds(1_500)
    public static let pauseTolerance: Duration = .milliseconds(400)

    /// Người đang được chọn.
    public private(set) var current: UInt32?
    /// Mã không bao giờ được chọn.
    public var excluded: Set<UInt32>

    /// Lúc ``current`` được chọn.
    private var selectedAt: Duration = .zero
    private var talkingSince: [UInt32: Duration] = [:]
    private var lastHeard: [UInt32: Duration] = [:]

    public init(excluded: Set<UInt32> = []) {
        self.excluded = excluded
    }

    /// Cập nhật theo danh sách mới nhận lúc `now`, trả người đang nói sau khi cập nhật. `now` lùi lại (đồng hồ sai)
    /// thì coi như không trôi.
    @discardableResult
    public mutating func observe(_ roster: ZoomRoster, now: Duration) -> UInt32? {
        let eligible = roster.participants.filter { !$0.isSelf && !excluded.contains($0.id) }
        let present = Set(eligible.map(\.id))
        talkingSince = talkingSince.filter { present.contains($0.key) }
        lastHeard = lastHeard.filter { present.contains($0.key) }

        for person in eligible {
            if person.isTalking {
                if talkingSince[person.id] == nil {
                    talkingSince[person.id] = now
                }
                lastHeard[person.id] = now
            } else if let heard = lastHeard[person.id], now - heard > Self.pauseTolerance {
                talkingSince[person.id] = nil
                lastHeard[person.id] = nil
            }
        }

        var order: [UInt32: Int] = [:]
        for (offset, person) in eligible.enumerated() where order[person.id] == nil {
            order[person.id] = offset
        }
        func talkDuration(_ id: UInt32) -> Duration {
            guard let since = talkingSince[id] else {
                return .zero
            }
            return max(.zero, now - since)
        }
        let talkers = talkingSince.keys.sorted { lhs, rhs in
            let left = talkDuration(lhs)
            let right = talkDuration(rhs)
            if left != right {
                return left > right
            }
            return (order[lhs] ?? .max) < (order[rhs] ?? .max)
        }

        guard let current, present.contains(current) else {
            self.current = talkers.first
            selectedAt = now
            return self.current
        }
        let currentIsTalking = talkingSince[current] != nil
        let challenger = talkers.first { id in
            guard id != current, talkDuration(id) >= Self.switchAfter, let since = talkingSince[id] else {
                return false
            }
            return !currentIsTalking || since > selectedAt
        }
        if let challenger {
            self.current = challenger
            selectedAt = now
        }
        return self.current
    }

    /// Quên người đang chọn và mọi mốc nói (vào phòng mới, Cầu nối nối lại).
    public mutating func reset() {
        current = nil
        selectedAt = .zero
        talkingSince = [:]
        lastHeard = [:]
    }
}
