/// Đối chiếu kế hoạch nhận với cỡ Cầu nối báo đang chạy thật (tin `streams`, TZ.15 mục 4.4, 4.5). Thuần, tất định.
public enum ZoomReceiveFeedback {
    /// Cỡ của luồng đầu tiên (theo thứ tự ưu tiên `planned`) mà Cầu nối không chạy đủ: bị từ chối (`failed`), không có
    /// trong `actual`, hoặc chạy thấp hơn kế hoạch. Đó là chỗ Cầu nối dừng (dừng ở lần `WrongUsage` đầu tiên), nên là
    /// cỡ cần báo ``ZoomBridgeBudgets/recordRejection(on:applying:resolution:)``. `nil`: chạy đủ.
    ///
    /// Màn chia sẻ luôn chạy 1080p nên không bao giờ thấp hơn kế hoạch.
    ///
    /// `notBudget`: luồng Cầu nối báo bị từ chối vì lý do khác hết ngân sách (người vừa rời, chưa có hình, lỗi SDK
    /// thoáng qua). Bỏ qua các luồng này: hạ trần vì chúng thì trần bị hạ tới hết cuộc họp (L1).
    public static func shortfall(
        planned: [(target: ZoomStreamTarget, resolution: ZoomResolution)],
        actual: [ZoomStreamTarget: ZoomResolution], failed: Set<ZoomStreamTarget>,
        notBudget: Set<ZoomStreamTarget> = []
    ) -> ZoomResolution? {
        for item in planned {
            if notBudget.contains(item.target) { continue }
            if failed.contains(item.target) {
                return item.resolution
            }
            guard let running = actual[item.target] else {
                return item.resolution
            }
            if running < item.resolution {
                return item.resolution
            }
        }
        return nil
    }

    /// Lời báo cho dòng trạng thái của ô Zoom; `nil` khi đủ hình và không hạ độ nét.
    ///
    /// - `wanted`: người bật camera Sân khấu, người nói cần (đã bỏ người tắt camera và người ở trang khác).
    /// - `actual`: luồng đang chạy thật.
    /// - `degraded`: kế hoạch có luồng bị hạ dưới cỡ mong muốn.
    public static func notice(
        wanted: [ZoomStreamTarget], actual: [ZoomStreamTarget: ZoomResolution], degraded: Bool
    ) -> Notice? {
        var seen: Set<ZoomStreamTarget> = []
        let people = wanted.filter {
            if case .participant = $0 { return seen.insert($0).inserted }
            return false
        }
        let shown = people.filter { actual[$0] != nil }.count
        if shown < people.count {
            return .missing(shown: shown, of: people.count)
        }
        return degraded ? .degraded : nil
    }

    public enum Notice: Sendable, Hashable {
        /// Còn người bật camera chưa có luồng.
        case missing(shown: Int, of: Int)
        /// Đủ hình nhưng có luồng bị hạ độ nét.
        case degraded

        public var text: String {
            switch self {
            case .missing(let shown, let total):
                return UIText.s("Đang hiện %@ trên %@ người bật camera", "\(shown)", "\(total)")
            case .degraded: return UIText.t("Đang hạ độ nét vì đông người")
            }
        }

        /// Cảnh báo nhẹ (thiếu hình) hay chỉ là chú thích (hạ độ nét).
        public var isWarning: Bool {
            if case .missing = self { return true }
            return false
        }
    }
}

/// Chặn vòng lặp "bị từ chối, lập lại, vẫn bị từ chối" (TZ.15 mục 4.4): sau ``limit`` lần báo từ chối liên tiếp mà kế
/// hoạch không đổi thì thôi báo, tới khi danh sách người dự đổi.
public struct ZoomRejectionGuard: Sendable, Equatable {
    public static let limit = 3

    public private(set) var unchanged = 0
    private var rosterKey: Int?

    public init() {}

    /// Có nên báo từ chối lần này không. `rosterKey`: dấu của danh sách người dự (đổi thì cho báo lại).
    public mutating func allows(rosterKey key: Int) -> Bool {
        if key != rosterKey {
            rosterKey = key
            unchanged = 0
        }
        return unchanged < Self.limit
    }

    /// Kết quả của lần lập lại kế hoạch ngay sau khi báo từ chối.
    public mutating func replanned(changed: Bool) {
        unchanged = changed ? 0 : unchanged + 1
    }

    /// Cầu nối chạy đủ kế hoạch: chuỗi từ chối liên tiếp kết thúc.
    public mutating func satisfied() {
        unchanged = 0
    }

    public mutating func reset() {
        self = ZoomRejectionGuard()
    }
}
