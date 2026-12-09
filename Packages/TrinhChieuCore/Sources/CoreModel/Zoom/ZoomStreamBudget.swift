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

/// Ngân sách luồng nhận của **một** Cầu nối (một tiến trình SDK). Đo ở bản thử TZ.5 (2026-12-09,
/// `docs/ket-qua-ban-thu-zoom-sdk.md` câu 2): khoảng 3 luồng 720p, 5 luồng 360p, 17 luồng 180p, từ 24 luồng 90p. Vượt
/// thì `subscribe` trả `WrongUsage`.
///
/// Mô hình: mỗi cỡ tốn một phần ngân sách bằng 1 / sức chứa của cỡ đó, tính bằng số nguyên (đơn vị là bội chung nhỏ
/// nhất của các sức chứa) để kết quả tất định. Trộn nhiều cỡ trong một tiến trình chưa đo: mô hình cộng tuyến tính là
/// giả định, sai thì ``recordRejection(attemptedUnits:)`` tự hạ trần theo lần bị từ chối thật.
public struct ZoomStreamBudget: Sendable, Hashable {
    /// Sức chứa đo được. 1080p chưa đo nên không có: xin 1080p thì về 720p.
    public static let measured = ZoomStreamBudget(capacity: [.p720: 3, .p360: 5, .p180: 17, .p90: 24])

    /// Số luồng tối đa của từng cỡ khi Cầu nối chỉ nhận cỡ đó. Cỡ vắng mặt là cỡ không dùng.
    public let capacity: [ZoomResolution: Int]
    /// Giữ chỗ cho một luồng nữa (cỡ đắt nhất đang có) để đăng ký người mới trước khi huỷ người cũ
    /// (`TZ.10-san-khau-zoom.md` mục 8.3). Nhờ vậy dùng được 2 luồng 720p, 16 luồng 180p.
    public var keepsSpareStream: Bool
    /// Tổng đơn vị của cả ngân sách.
    public let totalUnits: Int
    /// Trần đã hạ sau khi Zoom từ chối thật; `nil`: chưa bị từ chối lần nào.
    public private(set) var learnedLimit: Int?

    public init(capacity: [ZoomResolution: Int], keepsSpareStream: Bool = true) {
        let valid = capacity.filter { $0.value > 0 }
        self.capacity = valid
        self.keepsSpareStream = keepsSpareStream
        self.totalUnits = valid.values.reduce(1) { Self.lcm($0, $1) }
        self.learnedLimit = nil
    }

    /// Cỡ dùng được, từ cao xuống thấp.
    public var supported: [ZoomResolution] {
        capacity.keys.sorted(by: >)
    }

    /// Cỡ cao nhất dùng được mà không vượt `resolution`; `nil` khi không cỡ nào.
    public func supportedResolution(atMost resolution: ZoomResolution) -> ZoomResolution? {
        supported.first { $0 <= resolution }
    }

    /// Đơn vị một luồng cỡ `resolution` tốn; cỡ không dùng được thì `nil`.
    public func cost(_ resolution: ZoomResolution) -> Int? {
        capacity[resolution].map { totalUnits / $0 }
    }

    /// Trần đang áp dụng (đã trừ phần hạ do bị từ chối).
    public var limitUnits: Int {
        min(totalUnits, learnedLimit ?? totalUnits)
    }

    /// `resolutions` (các luồng cùng Cầu nối) có vừa ngân sách không, kể cả chỗ dự phòng.
    public func fits(_ resolutions: [ResolutionCount]) -> Bool {
        var used = 0
        var largest = 0
        for item in resolutions where item.count > 0 {
            guard let cost = cost(item.resolution) else {
                return false
            }
            used += cost * item.count
            largest = max(largest, cost)
        }
        let reserve = keepsSpareStream ? largest : 0
        return used + reserve <= limitUnits
    }

    /// Đơn vị đang dùng của `resolutions`, không tính chỗ dự phòng. Cỡ không dùng được tính như cả ngân sách.
    public func units(_ resolutions: [ResolutionCount]) -> Int {
        resolutions.reduce(0) { $0 + (cost($1.resolution) ?? totalUnits) * max(0, $1.count) }
    }

    /// Số luồng tối đa của cỡ `resolution` khi Cầu nối chỉ nhận cỡ đó, đã trừ chỗ dự phòng.
    public func usableStreams(of resolution: ZoomResolution) -> Int {
        guard let cost = cost(resolution), cost > 0 else {
            return 0
        }
        let count = limitUnits / cost - (keepsSpareStream ? 1 : 0)
        return max(0, count)
    }

    /// Zoom trả `WrongUsage` khi Cầu nối đăng ký thêm tới tổng `attemptedUnits` (tính cả luồng vừa xin, không tính
    /// dự phòng): hạ trần xuống dưới mức đó cho tới hết cuộc họp. Không hạ dưới một luồng 90p cộng dự phòng.
    public mutating func recordRejection(attemptedUnits: Int) {
        let floor = (cost(.p90) ?? 1) * (keepsSpareStream ? 2 : 1)
        let lowered = max(floor, min(limitUnits, attemptedUnits - 1))
        learnedLimit = lowered
    }

    /// Bỏ trần đã học (cuộc họp mới).
    public mutating func forgetRejections() {
        learnedLimit = nil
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

    /// Tên trong phòng Zoom: tên gốc cho Cầu nối Chính, thêm số 2, 3… cho Cầu nối lưới.
    public func participantName(base: String) -> String {
        switch self {
        case .main:
            return base
        case .grid(let number):
            return "\(base) \(number + 1)"
        }
    }

    /// Tên giao diện.
    public var displayName: String {
        switch self {
        case .main:
            return "Cầu nối chính"
        case .grid(let number):
            return "Cầu nối lưới \(number)"
        }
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

    /// Phương án A: hai người dự, lưới 25 ô ở 90p trong một Cầu nối lưới.
    public static let twoBridges90p = ZoomReceiveConfig(maxGridTiles: 25, gridResolution: .p90, gridBridgeCount: 1)
    /// Phương án B: ba người dự, lưới 25 ô ở 180p chia hai Cầu nối lưới (13 + 12). Phuoc chọn 2026-12-09.
    public static let threeBridges180p = ZoomReceiveConfig(maxGridTiles: 25, gridResolution: .p180, gridBridgeCount: 2)
    /// Lưới 16 ô ở 180p: hai người dự.
    public static let sixteenTiles180p = ZoomReceiveConfig(maxGridTiles: 16, gridResolution: .p180, gridBridgeCount: 1)
    /// Cách nhận mặc định: phương án B.
    public static let standard = threeBridges180p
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
