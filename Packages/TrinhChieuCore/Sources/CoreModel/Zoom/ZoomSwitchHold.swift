import Foundation

/// Giữ khung Sân khấu Zoom trên LED trong lúc Cầu nối đổi phòng (bị xếp vào phòng phụ, tự về phòng chính), để hội chúng
/// không thấy Sân khấu xếp lại theo phòng phụ, thẻ tên hay vùng trống (2/1/2027: phòng đông phải chia tự động, Cầu nối
/// vẫn bị xếp; đề xuất A). Không đọc đồng hồ thật: người gọi đưa `now`.
///
/// - Bắt đầu đổi phòng: đóng băng khung đã dựng cuối (``Phase/holding``).
/// - Về phòng chính và có hình thật lại: chuyển mờ từ khung đóng băng sang hình thật trong ``fadeIn``.
/// - Quá ``maxHold`` chưa về: mờ dần khung đóng băng trong ``fadeOut`` cho lớp dưới (nền) lộ ra, không đứng một hình quá
///   lâu (``Phase/released``). Có hình thật lại sau đó thì hiện thẳng.
public struct ZoomSwitchHold: Equatable, Sendable {
    public static let maxHold: Duration = .seconds(30)
    public static let fadeIn: Duration = .milliseconds(400)
    public static let fadeOut: Duration = .seconds(1)

    public enum Phase: Equatable, Sendable {
        /// Dựng hình thật như thường.
        case live
        /// Giữ nguyên khung đóng băng, không dựng khung mới.
        case holding
        /// Dựng hình thật, phủ khung đóng băng với độ đục `snapshotOpacity` (1 → 0).
        case fadingIn(snapshotOpacity: Double)
        /// Không dựng người, chỉ khung đóng băng với độ đục `snapshotOpacity` (1 → 0).
        case fadingOut(snapshotOpacity: Double)
        /// Đã thả: không có khung nào, lớp dưới lộ ra, chờ hình thật.
        case released

        /// Tên pha cho nhật ký (không có độ đục, để chỉ ghi khi đổi pha).
        public var logName: String {
            switch self {
            case .live: "live"
            case .holding: "holding"
            case .fadingIn: "fadingIn"
            case .fadingOut: "fadingOut"
            case .released: "released"
            }
        }

        /// Pha này cần giữ khung đóng băng.
        public var usesSnapshot: Bool {
            switch self {
            case .holding, .fadingIn, .fadingOut: true
            case .live, .released: false
            }
        }
    }

    private var holdStart: Duration?
    private var fadeInStart: Duration?
    private var released = false

    public init() {}

    /// Đang trong một lượt đổi phòng (chưa về hẳn, chưa chuyển mờ xong).
    public var isActive: Bool { holdStart != nil }

    /// `switching`: Cầu nối đang ở phòng phụ hay đang nối lại sau khi đổi phòng. `hasLive`: đã có khung hình thật của
    /// phòng chính sau khi về.
    public mutating func update(switching: Bool, hasLive: Bool, now: Duration) -> Phase {
        guard let start = holdStart else {
            guard switching else { return .live }
            holdStart = now
            return .holding
        }
        if switching {
            // Đổi phòng lần nữa giữa lúc chuyển mờ: giữ tiếp, tính hạn từ đầu lượt.
            fadeInStart = nil
        } else if hasLive {
            if released {
                reset()
                return .live
            }
            let fadeStart = fadeInStart ?? now
            fadeInStart = fadeStart
            let progress = Self.fraction(now - fadeStart, of: Self.fadeIn)
            if progress >= 1 {
                reset()
                return .live
            }
            return .fadingIn(snapshotOpacity: 1 - progress)
        }
        let held = now - start
        if held < Self.maxHold { return .holding }
        let progress = Self.fraction(held - Self.maxHold, of: Self.fadeOut)
        if progress >= 1 {
            released = true
            return .released
        }
        return .fadingOut(snapshotOpacity: 1 - progress)
    }

    private mutating func reset() {
        holdStart = nil
        fadeInStart = nil
        released = false
    }

    private static func fraction(_ elapsed: Duration, of total: Duration) -> Double {
        let e = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        let t = Double(total.components.seconds) + Double(total.components.attoseconds) / 1e18
        return t > 0 ? min(max(e / t, 0), 1) : 1
    }
}
