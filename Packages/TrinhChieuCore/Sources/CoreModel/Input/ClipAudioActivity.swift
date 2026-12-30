import Foundation

/// Clip có tiếng đang phát hay không (Phuoc chọn "Chỉnh riêng" 2026-12-30): khi có, tiếng gửi Zoom bỏ Trễ tiếng của
/// camera (``InputSource/sendAudioDelay(of:running:clipAudioPlaying:)``) để tiếng clip khớp hình clip trên Zoom. Lõi
/// thuần; bên gọi gom các lớp video đang ghim thành ``Window``.
public enum ClipAudioActivity {
    /// Một video đang ghim ở một lớp.
    public struct Window: Sendable, Equatable {
        /// Mốc phát (giây 0 của clip lúc này, như `LayerItem.Playback.startedAt`).
        public var startedAt: Date
        /// Độ dài (giây); 0 hay không hữu hạn là chưa biết.
        public var duration: Double
        public var loops: Bool
        public var isPaused: Bool
        /// Có tiếng ra loa: tệp có rãnh tiếng, không tắt tiếng media, không đang Diễn tập.
        public var audible: Bool

        public init(startedAt: Date, duration: Double, loops: Bool, isPaused: Bool, audible: Bool) {
            self.startedAt = startedAt
            self.duration = duration
            self.loops = loops
            self.isPaused = isPaused
            self.audible = audible
        }

        /// Lúc clip không lặp phát hết; `nil` khi lặp hay chưa biết độ dài.
        public var endsAt: Date? {
            guard !loops, duration.isFinite, duration > 0 else { return nil }
            return startedAt.addingTimeInterval(duration)
        }

        /// Đang ra tiếng lúc `now`. Chưa biết độ dài thì coi là còn phát.
        public func isPlaying(at now: Date) -> Bool {
            guard audible, !isPaused, now >= startedAt else { return false }
            guard let endsAt else { return true }
            return now < endsAt
        }
    }

    /// Có clip nào đang ra tiếng lúc `now`.
    public static func isPlaying(_ windows: [Window], at now: Date) -> Bool {
        windows.contains { $0.isPlaying(at: now) }
    }

    /// Lần tới kết quả ``isPlaying(_:at:)`` có thể đổi mà không có lệnh nào (clip bắt đầu hay phát hết); `nil` khi
    /// không có mốc nào phía trước.
    public static func nextChange(_ windows: [Window], after now: Date) -> Date? {
        windows.filter { $0.audible && !$0.isPaused }
            .flatMap { [$0.startedAt, $0.endsAt].compactMap { $0 } }
            .filter { $0 > now }
            .min()
    }
}
