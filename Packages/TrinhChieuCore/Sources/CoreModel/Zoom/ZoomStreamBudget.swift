import Foundation

/// Cỡ luồng hình xin Zoom gửi về (chiều cao, khung 16:9). Cỡ thật còn bị chặn bởi cỡ người gửi (điện thoại 360×640).
public enum ZoomResolution: Int, Sendable, Hashable, Codable, CaseIterable, Comparable {
    case p90 = 90
    case p180 = 180
    case p360 = 360
    case p720 = 720
    case p1080 = 1080

    public static func < (lhs: ZoomResolution, rhs: ZoomResolution) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Một bậc thấp hơn; `nil` ở 90p.
    public var lower: ZoomResolution? {
        Self.allCases.last { $0 < self }
    }

    /// Kích thước khung 16:9.
    public var pixelSize: PixelSize {
        PixelSize(width: Double(rawValue) * 16 / 9, height: Double(rawValue))
    }

    /// Cỡ nhỏ nhất vẫn đủ nét cho ô cao `height` điểm ảnh (trên mặt dựng của Sân khấu), chặn trong `minimum...maximum`.
    /// Ô cao không hợp lệ (âm, không hữu hạn) thì `minimum`.
    ///
    /// Cố ý **làm tròn lên**: đây là cỡ *mong muốn*, không phải cỡ được nhận. Đông người thì
    /// ``ZoomSubscriptionPlanner/plan(demands:config:budgets:previous:cooling:)`` cho mọi người cùng cỡ sàn rồi mới
    /// nâng nếu còn chỗ (TZ.15 mục 4.3), nên đừng đổi thành làm tròn xuống: ô ít người sẽ mất nét mà không lợi gì.
    public static func fitting(height: Double, minimum: ZoomResolution = .p90, maximum: ZoomResolution = .p720)
        -> ZoomResolution
    {
        guard height.isFinite, height > 0 else {
            return minimum
        }
        let candidate = allCases.first { Double($0.rawValue) >= height } ?? .p1080
        return min(max(candidate, minimum), maximum)
    }
}

/// Ngân sách luồng nhận của **một** Cầu nối (một tiến trình SDK), theo buổi đo trước TZ.7 (2026-12-10,
/// `docs/ket-qua-ban-thu-zoom-sdk.md` mục 5.1). Vượt thì `subscribe` hay `setResolution` trả `WrongUsage`.
///
/// Hai loại giới hạn:
/// - **Trần riêng** (720p: 2 luồng mỗi tiến trình): đếm số luồng, gần như không ăn ngân sách chung.
/// - **Ngân sách chung** cho 360p, 180p, 90p: mỗi cỡ tốn 1 / sức chứa (5, 17, 38), tính bằng số nguyên (đơn vị là
///   bội chung nhỏ nhất của các sức chứa) để kết quả tất định. Khớp mọi tổ hợp đo được: đạt 10 × 180p + 15 × 90p,
///   2 × 360p + 21 × 90p; bị từ chối 11 × 180p + 14 × 90p, 3 × 360p + 20 × 90p.
///
/// Sai lệch còn lại do ``recordRejection(resolution:attempted:)`` tự hạ theo lần bị từ chối thật.
public struct ZoomStreamBudget: Sendable, Hashable {
    /// Số đo 2026-12-10. 1080p chưa đo nên không có: xin 1080p thì về 720p.
    public static let measured = ZoomStreamBudget(
        sharedCapacity: [.p360: 5, .p180: 17, .p90: 38], separateCaps: [.p720: 2])

    /// Số luồng tối đa của từng cỡ dùng ngân sách chung khi Cầu nối chỉ nhận cỡ đó.
    public let sharedCapacity: [ZoomResolution: Int]
    /// Trần riêng theo số luồng, không ăn ngân sách chung.
    public let separateCaps: [ZoomResolution: Int]
    /// Giữ chỗ cho một luồng nữa để đăng ký người mới trước khi huỷ người cũ. Mặc định tắt: buổi đo 2026-12-10 cho
    /// thấy đổi người trên cùng bộ nhận (`unSubscribe` rồi `subscribe`) và đổi cỡ bằng `setResolution` đều tức thì,
    /// không cần chỗ trống.
    public var keepsSpareStream: Bool
    /// Tổng đơn vị của ngân sách chung.
    public let totalUnits: Int
    /// Trần ngân sách chung đã hạ sau khi Zoom từ chối thật; `nil`: chưa bị từ chối.
    public private(set) var learnedLimit: Int?
    /// Trần riêng đã hạ sau khi Zoom từ chối thật.
    public private(set) var learnedCaps: [ZoomResolution: Int]

    public init(
        sharedCapacity: [ZoomResolution: Int], separateCaps: [ZoomResolution: Int] = [:],
        keepsSpareStream: Bool = false
    ) {
        let separate = separateCaps.filter { $0.value > 0 }
        let shared = sharedCapacity.filter { $0.value > 0 && separate[$0.key] == nil }
        self.sharedCapacity = shared
        self.separateCaps = separate
        self.keepsSpareStream = keepsSpareStream
        self.totalUnits = shared.values.reduce(1) { Self.lcm($0, $1) }
        self.learnedLimit = nil
        self.learnedCaps = [:]
    }

    /// Cỡ dùng được, từ cao xuống thấp.
    public var supported: [ZoomResolution] {
        Set(sharedCapacity.keys).union(separateCaps.keys).sorted(by: >)
    }

    /// Cỡ cao nhất dùng được mà không vượt `resolution`; `nil` khi không cỡ nào.
    public func supportedResolution(atMost resolution: ZoomResolution) -> ZoomResolution? {
        supported.first { $0 <= resolution }
    }

    /// Đơn vị ngân sách chung một luồng cỡ `resolution` tốn: 0 cho cỡ có trần riêng, `nil` cho cỡ không dùng được.
    public func cost(_ resolution: ZoomResolution) -> Int? {
        if separateCaps[resolution] != nil {
            return 0
        }
        return sharedCapacity[resolution].map { totalUnits / $0 }
    }

    /// Trần riêng đang áp dụng của `resolution`; `nil` khi cỡ đó dùng ngân sách chung.
    public func cap(_ resolution: ZoomResolution) -> Int? {
        guard let base = separateCaps[resolution] else {
            return nil
        }
        return min(base, learnedCaps[resolution] ?? base)
    }

    /// Trần ngân sách chung đang áp dụng.
    public var limitUnits: Int {
        min(totalUnits, learnedLimit ?? totalUnits)
    }

    /// `resolutions` (các luồng cùng Cầu nối) có vừa cả trần riêng lẫn ngân sách chung không, kể cả chỗ dự phòng.
    public func fits(_ resolutions: [ResolutionCount]) -> Bool {
        var used = 0
        var largest = 0
        for item in resolutions where item.count > 0 {
            if let cap = cap(item.resolution) {
                let spare = keepsSpareStream ? 1 : 0
                guard item.count + spare <= cap else {
                    return false
                }
                continue
            }
            guard let cost = cost(item.resolution) else {
                return false
            }
            used += cost * item.count
            largest = max(largest, cost)
        }
        let reserve = keepsSpareStream ? largest : 0
        return used + reserve <= limitUnits
    }

    /// Đơn vị ngân sách chung đang dùng, không tính chỗ dự phòng. Cỡ không dùng được tính như cả ngân sách.
    public func units(_ resolutions: [ResolutionCount]) -> Int {
        resolutions.reduce(0) { $0 + (cost($1.resolution) ?? totalUnits) * max(0, $1.count) }
    }

    /// Số luồng tối đa của cỡ `resolution` khi Cầu nối chỉ nhận cỡ đó, đã trừ chỗ dự phòng.
    public func usableStreams(of resolution: ZoomResolution) -> Int {
        let spare = keepsSpareStream ? 1 : 0
        if let cap = cap(resolution) {
            return max(0, cap - spare)
        }
        guard let cost = cost(resolution), cost > 0 else {
            return 0
        }
        return max(0, limitUnits / cost - spare)
    }

    /// Zoom trả `WrongUsage` khi Cầu nối xin thêm một luồng cỡ `resolution` (đăng ký mới hoặc nâng cỡ) và tổng sau
    /// khi xin là `attempted`: hạ trần tương ứng xuống dưới mức đó cho tới hết cuộc họp. Cỡ có trần riêng thì hạ trần
    /// riêng; còn lại hạ ngân sách chung, không dưới một luồng 90p (cộng dự phòng).
    public mutating func recordRejection(resolution: ZoomResolution, attempted: [ResolutionCount]) {
        if let cap = cap(resolution) {
            let count = attempted.filter { $0.resolution == resolution }.reduce(0) { $0 + max(0, $1.count) }
            learnedCaps[resolution] = max(0, min(cap, count - 1))
            return
        }
        recordRejection(attemptedUnits: units(attempted.filter { separateCaps[$0.resolution] == nil }))
    }

    /// Như ``recordRejection(resolution:attempted:)`` cho ngân sách chung, khi chỉ biết tổng đơn vị đã xin.
    public mutating func recordRejection(attemptedUnits: Int) {
        let floor = (cost(.p90) ?? 1) * (keepsSpareStream ? 2 : 1)
        learnedLimit = max(floor, min(limitUnits, attemptedUnits - 1))
    }

    /// Bỏ mọi trần đã học (cuộc họp mới).
    public mutating func forgetRejections() {
        learnedLimit = nil
        learnedCaps = [:]
    }

    /// Số luồng của một cỡ.
    public struct ResolutionCount: Sendable, Hashable {
        public var resolution: ZoomResolution
        public var count: Int

        public init(_ resolution: ZoomResolution, _ count: Int) {
            self.resolution = resolution
            self.count = count
        }
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        b == 0 ? a : gcd(b, a % b)
    }

    private static func lcm(_ a: Int, _ b: Int) -> Int {
        a / gcd(a, b) * b
    }
}

/// Vai của một Cầu nối trong phòng (`TZ.10-san-khau-zoom.md` mục 8.2). Mỗi Cầu nối là một người dự riêng.
public enum ZoomBridgeRole: Sendable, Hashable, Codable, Comparable {
    /// "Oneway Studio": tiêu điểm, người đang nói, màn chia sẻ, tiếng, hình gửi đi, danh sách người dự.
    case main
    /// "Oneway Studio N+1": một phần lưới. Không nối tiếng, không gửi hình. Số từ 1.
    case grid(Int)
    /// "Cầu nối gửi N" (TZ.18): người dự phụ chỉ gửi một luồng hình, không nối tiếng, không nhận luồng. Số từ 1. Đứng
    /// sau `grid` để thứ tự so sánh và mã hoá cũ không đổi.
    case send(Int)

    /// Tên trong phòng Zoom: tên gốc cho Cầu nối Chính, thêm số 2, 3… cho Cầu nối lưới. Cầu nối gửi: tên mặc định khi
    /// không có đội hình; tên thật lấy từ ``ZoomSendLineup/participantName(for:base:cameraNames:reserved:)``.
    public func participantName(base: String) -> String {
        switch self {
        case .main:
            return base
        case .grid(let number):
            return "\(base) \(number + 1)"
        case .send(let number):
            return "\(base) Camera \(number)"
        }
    }

    /// Tên giao diện.
    public var displayName: String {
        switch self {
        case .main:
            return UIText.t("Cầu nối chính")
        case .grid(let number):
            return UIText.s("Cầu nối lưới %@", "\(number)")
        case .send(let number):
            return UIText.s("Cầu nối gửi %@", "\(number)")
        }
    }

    /// Cầu nối gửi: không bao giờ nhận luồng.
    public var isSend: Bool {
        if case .send = self { return true }
        return false
    }
}

/// Cách nhận luồng cho một buổi, chốt lúc nối phòng; không đổi giữa buổi (thêm Cầu nối giữa buổi là thêm người vào
/// phòng). Ba cách đang chờ Phuoc chọn (`TZ.10-san-khau-zoom.md` mục 8.2), nên mọi con số là tham số.
public struct ZoomReceiveConfig: Sendable, Hashable, Codable {
    /// Lưới lớn nhất Phuoc yêu cầu (5 × 5).
    public static let maxGridTilesLimit = 25
    /// Số Cầu nối lưới tối đa.
    public static let maxGridBridges = 4

    /// Số ô lưới tối đa hiện cùng lúc trên Sân khấu; quá thì chia trang.
    public var maxGridTiles: Int
    /// Cỡ nhận của ô lưới.
    public var gridResolution: ZoomResolution
    /// Số Cầu nối lưới (ngoài Cầu nối Chính). 0: mọi luồng ở Cầu nối Chính.
    public var gridBridgeCount: Int
    /// Cỡ nhận của tiêu điểm, người đang nói và màn chia sẻ.
    public var prominentResolution: ZoomResolution

    public init(
        maxGridTiles: Int, gridResolution: ZoomResolution, gridBridgeCount: Int,
        prominentResolution: ZoomResolution = .p720
    ) {
        self.maxGridTiles = min(max(1, maxGridTiles), Self.maxGridTilesLimit)
        self.gridResolution = gridResolution
        self.gridBridgeCount = min(max(0, gridBridgeCount), Self.maxGridBridges)
        self.prominentResolution = prominentResolution
    }

    /// Phương án A: hai người dự, lưới 25 ô ở 90p trong một Cầu nối lưới (vừa ngân sách theo số đo 2026-12-10).
    public static let twoBridges90p = ZoomReceiveConfig(maxGridTiles: 25, gridResolution: .p90, gridBridgeCount: 1)
    /// Phương án B: ba người dự, lưới 25 ô ở 180p chia hai Cầu nối lưới (13 + 12). Phuoc chọn 2026-12-09.
    public static let threeBridges180p = ZoomReceiveConfig(maxGridTiles: 25, gridResolution: .p180, gridBridgeCount: 2)
    /// Lưới 16 ô ở 180p: hai người dự.
    public static let sixteenTiles180p = ZoomReceiveConfig(maxGridTiles: 16, gridResolution: .p180, gridBridgeCount: 1)
    /// Cách nhận mặc định: phương án B.
    public static let standard = threeBridges180p
    /// Chỉ Cầu nối Chính, lưới 16 ô mỗi trang (TZ.15 mục 4.6, Phuoc 2026-12-11): 16 ô 180p dùng 16 trên 17 chỗ của
    /// ngân sách chung, người nói và tiêu điểm hoặc màn chia sẻ ở trần 720p riêng. Lưới 25 ô trở lại khi có Cầu nối
    /// lưới.
    public static let mainBridge16Tiles = ZoomReceiveConfig(
        maxGridTiles: 16, gridResolution: .p180, gridBridgeCount: 0)
    /// Chỉ Cầu nối Chính: khe và người đang nói, không có Sân khấu lưới lớn.
    public static let mainOnly = ZoomReceiveConfig(maxGridTiles: 4, gridResolution: .p360, gridBridgeCount: 0)

    /// Các Cầu nối của cách nhận này, Chính đứng đầu.
    public var bridges: [ZoomBridgeRole] {
        [.main] + (0..<gridBridgeCount).map { ZoomBridgeRole.grid($0 + 1) }
    }

    /// Số Cầu nối lưới tối thiểu để `maxGridTiles` ô cỡ `gridResolution` vừa ngân sách `budget` (không tính Chính).
    public static func gridBridgesNeeded(
        maxGridTiles: Int, gridResolution: ZoomResolution, budget: ZoomStreamBudget = .measured
    ) -> Int? {
        let perBridge = budget.usableStreams(of: gridResolution)
        guard perBridge > 0 else {
            return nil
        }
        let tiles = min(max(1, maxGridTiles), maxGridTilesLimit)
        return (tiles + perBridge - 1) / perBridge
    }

    /// Lưới đầy có vừa các Cầu nối lưới không (theo số đo, chưa tính chỗ Chính còn trống). `false` thì ô dư sang Cầu
    /// nối Chính nếu còn chỗ, không thì hiện thẻ tên.
    public func gridFits(budget: ZoomStreamBudget = .measured) -> Bool {
        let needed = Self.gridBridgesNeeded(maxGridTiles: maxGridTiles, gridResolution: gridResolution, budget: budget)
        return needed.map { $0 <= gridBridgeCount } ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case maxGridTiles
        case gridResolution
        case gridBridgeCount
        case prominentResolution
    }

    /// Giải mã khoan dung: thiếu hay hỏng trường nào thì lấy giá trị của ``standard``.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.standard
        let tiles = try? container.decodeIfPresent(Int.self, forKey: .maxGridTiles)
        let grid = try? container.decodeIfPresent(ZoomResolution.self, forKey: .gridResolution)
        let bridges = try? container.decodeIfPresent(Int.self, forKey: .gridBridgeCount)
        let prominent = try? container.decodeIfPresent(ZoomResolution.self, forKey: .prominentResolution)
        self.init(
            maxGridTiles: tiles ?? fallback.maxGridTiles, gridResolution: grid ?? fallback.gridResolution,
            gridBridgeCount: bridges ?? fallback.gridBridgeCount,
            prominentResolution: prominent ?? fallback.prominentResolution)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(maxGridTiles, forKey: .maxGridTiles)
        try container.encode(gridResolution, forKey: .gridResolution)
        try container.encode(gridBridgeCount, forKey: .gridBridgeCount)
        try container.encode(prominentResolution, forKey: .prominentResolution)
    }
}
