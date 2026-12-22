import Foundation
import Synchronization

// Hiệu ứng chữ khi đổi trang (TE.1, `plans/giai-doan-2/TE.1-TV.6-hieu-ung-chu-va-mo-phong.md` mục 3.1). Nhịp lấy từ
// mẫu `design/text-motion.html`: hàm `pose()` trong mẫu và ``TextMotionPose`` ở đây phải cho cùng số.

/// Hiệu ứng chữ của lớp Trang chiếu khi đổi trang: các dòng chữ vào lần lượt thay cho mờ chéo cả trang. Nền và các lớp
/// khác vẫn theo chuyển cảnh của cảnh.
public struct TextMotion: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        /// Nổi từng dòng: mờ vào và nổi lên.
        case rise
        /// Nhoè rõ: từ nhoè về nét.
        case focus
        /// Quét sáng: mép mềm quét trái sang phải.
        case sweep
    }

    /// Nhịp: nhân mọi thời lượng.
    public enum Pace: String, Sendable, Hashable, Codable, CaseIterable {
        case quick
        case normal
        case slow

        public var factor: Double {
            switch self {
            case .quick: return 0.75
            case .normal: return 1
            case .slow: return 1.35
            }
        }
    }

    public var kind: Kind
    public var pace: Pace

    public init(kind: Kind, pace: Pace = .normal) {
        self.kind = kind
        self.pace = pace
    }

    private enum CodingKeys: String, CodingKey {
        case kind, pace
    }

    /// Giải mã khoan dung: kiểu do bản sau thêm đọc thành Nổi từng dòng (kiểu gần nhất), nhịp lạ đọc thành Vừa, để
    /// mẫu và cảnh của bản mới không làm hỏng cả tệp ở bản cũ.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? container.decodeIfPresent(Kind.self, forKey: .kind)) ?? .rise
        pace = (try? container.decodeIfPresent(Pace.self, forKey: .pace)) ?? .normal
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(pace, forKey: .pace)
    }
}

/// Ghi đè hiệu ứng chữ cho cả buổi (ô "Hiệu ứng chữ" cạnh "Mẫu chữ khi chiếu"). Lưu theo máy.
public enum TextMotionChoice: Sendable, Hashable, Codable {
    /// Theo Mẫu trình bày của từng bài.
    case theme
    /// Tắt: mọi trang về mờ chéo.
    case off
    /// Một hiệu ứng cho mọi trang.
    case fixed(TextMotion)

    /// Hiệu ứng thật của một mẫu sau khi áp lựa chọn này.
    public func resolve(_ themeMotion: TextMotion?) -> TextMotion? {
        switch self {
        case .theme: return themeMotion
        case .off: return nil
        case .fixed(let motion): return motion
        }
    }
}

extension Theme {
    /// Bản sao của mẫu với hiệu ứng chữ theo lựa chọn ghi đè cả buổi.
    public func applying(_ choice: TextMotionChoice) -> Theme {
        var copy = self
        copy.textMotion = choice.resolve(textMotion)
        return copy
    }
}

/// Dáng của một dòng chữ ở một thời điểm (TE.1). Đơn vị dời và nhoè là chiều cao dải dòng.
public struct TextLinePose: Sendable, Equatable {
    /// Dời dọc, dương là xuống, theo chiều cao dòng.
    public var offsetY: Double
    /// 0...1.
    public var opacity: Double
    /// Bán kính nhoè theo chiều cao dòng; 0 là nét.
    public var blur: Double
    /// Quét sáng: phần dòng bên trái `sweepEdge` (0...1 bề ngang dòng) hiện đủ, mờ dần tới `sweepEdge + sweepSoftness`.
    /// `nil` là hiện cả dòng.
    public var sweepEdge: Double?

    public init(offsetY: Double = 0, opacity: Double = 1, blur: Double = 0, sweepEdge: Double? = nil) {
        self.offsetY = offsetY
        self.opacity = opacity
        self.blur = blur
        self.sweepEdge = sweepEdge
    }

    public static let settled = TextLinePose()
    public static let hidden = TextLinePose(opacity: 0)

    /// Độ rộng mép mềm của Quét sáng, theo bề ngang dòng.
    public static let sweepSoftness = 0.25

    public var isSettled: Bool { self == .settled }
}

/// Phép tính thuần nhịp hiệu ứng chữ (TE.1): lõi dựng hình chỉ việc áp. Thời gian tính bằng giây.
public enum TextMotionPose {
    /// Trang cũ mờ ra trong khoảng này (cả khối, mọi kiểu, cả khi Xoá chữ).
    public static let outDuration = 0.2
    /// Trang mới bắt đầu sau khi trang cũ bắt đầu ra khoảng này.
    public static let inDelay = 0.1

    /// Thời lượng một dòng và độ trễ giữa hai dòng liền nhau, ở nhịp Vừa.
    public static func timing(_ kind: TextMotion.Kind) -> (duration: Double, stagger: Double) {
        switch kind {
        case .rise: return (0.5, 0.08)
        case .focus: return (0.6, 0.07)
        case .sweep: return (0.7, 0.12)
        }
    }

    /// Tổng thời gian lượt vào của một trang có `lines` dòng (không tính ``inDelay``).
    public static func duration(_ motion: TextMotion, lines: Int) -> Double {
        let (each, stagger) = timing(motion.kind)
        return (each + stagger * Double(max(0, lines - 1))) * motion.pace.factor
    }

    /// Dáng dòng `line` (đếm từ 0, trên xuống) sau `elapsed` giây kể từ lúc lượt vào bắt đầu. `elapsed` âm là chưa
    /// tới lượt (ẩn); không phải số là đã xong.
    public static func pose(_ motion: TextMotion, line: Int, elapsed: Double) -> TextLinePose {
        guard elapsed.isFinite else { return .settled }
        let (each, stagger) = timing(motion.kind)
        let factor = motion.pace.factor
        let raw = (elapsed - Double(max(0, line)) * stagger * factor) / (each * factor)
        if raw >= 1 { return .settled }
        if raw <= 0 { return .hidden }
        let e = LayerMotionPose.ease(raw)
        switch motion.kind {
        case .rise:
            return TextLinePose(offsetY: (1 - e) * 0.45, opacity: e)
        case .focus:
            return TextLinePose(opacity: min(1, raw * 1.7), blur: (1 - e) * 0.5)
        case .sweep:
            return TextLinePose(sweepEdge: -0.25 + 1.25 * e)
        }
    }

    /// Độ đục của trang cũ sau `elapsed` giây kể từ lúc bắt đầu ra; `from` là độ đục lúc bắt đầu ra.
    public static func outgoingOpacity(elapsed: Double, from: Double = 1) -> Double {
        guard elapsed.isFinite else { return 0 }
        let t = min(max(elapsed / outDuration, 0), 1)
        return max(0, min(1, from)) * (1 - LayerMotionPose.ease(t))
    }
}

/// Bấm nhanh (TE.1): lần đổi trang cách lần trước dưới ngưỡng thì trang đang chạy nhảy về dáng cuối, trang cũ biến
/// ngay; người trực không bao giờ phải chờ hiệu ứng.
///
/// Ngưỡng chỉnh được ở Cài đặt › Trực tiếp ("Bấm nhanh thì bỏ hiệu ứng"), áp cho mọi đầu ra của máy; 0 là không bao giờ
/// bỏ. Đọc mỗi lần đổi trang có hiệu ứng (không phải mỗi khung), nên khoá không tốn gì.
public enum TextMotionBurst {
    public static let defaultThreshold = 0.25
    /// Các mức chọn được trên giao diện.
    public static let choices: [Double] = [0, 0.15, 0.25, 0.4]
    private static let storage = Mutex(defaultThreshold)

    /// Ngưỡng hiện hành (giây), kẹp trong 0...1; giá trị lạ về mặc định.
    public static var threshold: Double {
        get { storage.withLock { $0 } }
        set {
            let value = newValue.isFinite ? min(max(newValue, 0), 1) : defaultThreshold
            storage.withLock { $0 = value }
        }
    }

    /// `previous`: thời điểm lần đổi trang trước (giây, cùng đồng hồ với `now`); `nil` nếu chưa có.
    public static func shouldSnap(previous: Double?, now: Double, threshold: Double = threshold) -> Bool {
        guard let previous, previous.isFinite, now.isFinite, threshold > 0 else { return false }
        let gap = now - previous
        return gap >= 0 && gap < threshold
    }
}

/// Tách dòng từ ảnh chữ đã dựng (TE.1): dải hàng có mực cách nhau đủ xa là một dòng. Không cần biết bộ dựng chữ ngắt
/// dòng ở đâu, nên đúng cả khi chữ tự co, tự xuống dòng.
public enum TextLineBands {
    /// Hàng có mực khi độ đục cao nhất của hàng vượt ngưỡng này.
    public static let inkThreshold: UInt8 = 8
    /// Nhiều dòng hơn thì gộp bớt, để số lượt vẽ có trần.
    public static let maxBands = 12

    /// `rowInk[y]` là độ đục cao nhất của hàng `y`. `lineHeight` là chiều cao dòng ước theo cỡ chữ (điểm ảnh); khoảng
    /// trống ngắn hơn 6% của nó không ngắt dòng (dấu tiếng Việt tách khỏi thân chữ). Dải mảnh hơn 1/4 dải cao nhất
    /// gộp vào dải gần nhất. Không có mực thì trả mảng rỗng.
    public static func detect(rowInk: [UInt8], lineHeight: Double) -> [ClosedRange<Int>] {
        let minGap = max(1, Int((lineHeight.isFinite ? max(0, lineHeight) : 0) * 0.06))
        var bands: [ClosedRange<Int>] = []
        var start: Int?
        var lastInk = -1
        for (y, ink) in rowInk.enumerated() where ink > inkThreshold {
            if let open = start, y - lastInk - 1 >= minGap {
                bands.append(open...lastInk)
                start = y
            } else if start == nil {
                start = y
            }
            lastInk = y
        }
        if let open = start { bands.append(open...lastInk) }
        bands = mergeThin(bands)
        while bands.count > maxBands { bands = mergeClosest(bands) }
        return bands
    }

    private static func mergeThin(_ input: [ClosedRange<Int>]) -> [ClosedRange<Int>] {
        var bands = input
        guard bands.count > 1, let tallest = bands.map(\.count).max() else { return bands }
        let thin = max(1, tallest / 4)
        var index = 0
        while index < bands.count, bands.count > 1 {
            guard bands[index].count < thin else {
                index += 1
                continue
            }
            let gapAbove = index > 0 ? bands[index].lowerBound - bands[index - 1].upperBound : Int.max
            let gapBelow = index + 1 < bands.count ? bands[index + 1].lowerBound - bands[index].upperBound : Int.max
            if gapBelow <= gapAbove {
                bands[index + 1] = bands[index].lowerBound...bands[index + 1].upperBound
                bands.remove(at: index)
            } else {
                bands[index - 1] = bands[index - 1].lowerBound...bands[index].upperBound
                bands.remove(at: index)
                index -= 1
            }
        }
        return bands
    }

    private static func mergeClosest(_ bands: [ClosedRange<Int>]) -> [ClosedRange<Int>] {
        guard bands.count > 1 else { return bands }
        var best = 0
        var bestGap = Int.max
        for index in 0..<(bands.count - 1) {
            let gap = bands[index + 1].lowerBound - bands[index].upperBound
            if gap < bestGap {
                bestGap = gap
                best = index
            }
        }
        var merged = bands
        merged[best] = bands[best].lowerBound...bands[best + 1].upperBound
        merged.remove(at: best + 1)
        return merged
    }
}
