import Foundation

// Tệp nguy hiểm: tên trường JSON ở đây là hợp đồng giữa Máy chính và Máy dự phòng (TM.11, mục 6). Mọi tin là thêm vào
// kiểu tương thích ngược, không tăng `NodeProtocolVersion.current`; đổi tên hay nghĩa thì tăng và sửa
// `docs/giao-thuc-may-con.md`.

/// Số nguyên đọc khoan dung: vắng, sai kiểu là `fallback`; ngoài khoảng thì kẹp.
private func lenientInt<Key: CodingKey>(
    _ container: KeyedDecodingContainer<Key>, _ key: Key, in range: ClosedRange<Int>, fallback: Int = 0
) -> Int {
    guard let value = (try? container.decodeIfPresent(Int.self, forKey: key)) ?? nil else {
        return fallback
    }
    return min(max(value, range.lowerBound), range.upperBound)
}

/// Sự kiện `beat` (mục 5.1): nhịp tim của máy chính, mỗi ``interval`` giây, chỉ gửi máy dự phòng.
/// `{"term":7,"at":1800000000000,"uiAge":40,"frameAge":16,"live":true}`
public struct StandbyBeat: Sendable, Hashable, Codable {
    public static let interval: TimeInterval = 1
    /// Trần của `uiAge`, `frameAge` (một ngày).
    static let maxAge = 86_400_000

    public var term: Int
    /// Giờ máy chủ lúc gửi (chỉ để ghi nhật ký; phát hiện không dựa vào giờ này).
    public var at: Date
    /// Mili giây từ lần cuối luồng chính của máy chính còn chạy.
    public var uiAge: Int
    /// Mili giây từ khung cuối vòng dựng hình vẽ ra Đầu ra chính.
    public var frameAge: Int
    /// Nút LIVE đang bật.
    public var live: Bool

    public init(term: Int, at: Date, uiAge: Int, frameAge: Int, live: Bool) {
        self.term = StandbyTerm.isValid(term) ? term : 0
        self.at = at
        self.uiAge = min(max(uiAge, 0), Self.maxAge)
        self.frameAge = min(max(frameAge, 0), Self.maxAge)
        self.live = live
    }

    private enum CodingKeys: String, CodingKey {
        case term
        case at
        case uiAge
        case frameAge
        case live
    }

    /// Trường thiếu hay hỏng về giá trị không báo động (0, `false`): nhịp tới được đã là bằng chứng máy chính còn sống.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        term = StandbyTerm.read(container, .term)
        at = ((try? container.decodeIfPresent(Date.self, forKey: .at)) ?? nil) ?? Date(timeIntervalSince1970: 0)
        uiAge = lenientInt(container, .uiAge, in: 0...Self.maxAge)
        frameAge = lenientInt(container, .frameAge, in: 0...Self.maxAge)
        live = ((try? container.decodeIfPresent(Bool.self, forKey: .live)) ?? nil) ?? false
    }
}

/// Sự kiện `standby` (mục 6): số phiên bản của ba phần máy dự phòng phải kéo; số nào khác số đang có thì kéo phần đó.
/// Máy chính đặt thân mới vào hub trước rồi mới đổi số ở đây.
public struct StandbyNotice: Sendable, Hashable, Codable {
    /// Giá trị "Tự nhận sau" được chấp nhận (giây).
    public static let autoTakeoverChoices = [5, 10, 30]

    public var library: UInt64
    public var settings: UInt64
    public var registry: UInt64
    /// "Tự nhận sau" (giây); `nil` là tắt (mặc định: hỏi rồi mới nhận). Không ghi ra JSON khi tắt.
    public private(set) var autoTakeover: Int?

    /// `autoTakeover` ngoài ``autoTakeoverChoices`` là tắt.
    public init(library: UInt64 = 0, settings: UInt64 = 0, registry: UInt64 = 0, autoTakeover: Int? = nil) {
        self.library = library
        self.settings = settings
        self.registry = registry
        self.autoTakeover = Self.cleaned(autoTakeover)
    }

    static func cleaned(_ seconds: Int?) -> Int? {
        seconds.flatMap { autoTakeoverChoices.contains($0) ? $0 : nil }
    }

    private enum CodingKeys: String, CodingKey {
        case library
        case settings
        case registry
        case autoTakeover
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func version(_ key: CodingKeys) -> UInt64 {
            ((try? container.decodeIfPresent(UInt64.self, forKey: key)) ?? nil) ?? 0
        }
        library = version(.library)
        settings = version(.settings)
        registry = version(.registry)
        autoTakeover = Self.cleaned((try? container.decodeIfPresent(Int.self, forKey: .autoTakeover)) ?? nil)
    }
}

/// Sự kiện `handover` (mục 5.5): máy chính giao quyền có chủ ý. `term` là nhiệm kỳ của máy nhận, `deadline` là giờ máy
/// chủ mà quá đó thì máy chính huỷ.
public struct StandbyHandover: Sendable, Hashable, Codable {
    /// Máy chính chờ máy dự phòng tối đa chừng này giây.
    public static let window: TimeInterval = 10

    public var term: Int
    public var deadline: Date

    public init(term: Int, deadline: Date) {
        self.term = term
        self.deadline = deadline
    }

    private enum CodingKeys: String, CodingKey {
        case term
        case deadline
    }

    /// Tin này làm đổi máy điều khiển nên đọc chặt: thiếu hay hỏng một trường thì bỏ cả tin.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        term = try container.decode(Int.self, forKey: .term)
        deadline = try container.decode(Date.self, forKey: .deadline)
        guard StandbyTerm.isValid(term), term > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .term, in: container, debugDescription: "nhiệm kỳ lạ")
        }
    }
}

/// Thân `POST /node/standby/ack`: tiến độ bản sao, để máy chính hiện tình trạng; `term` bằng nhiệm kỳ của `handover`
/// kèm `ready` là nhận bàn giao.
/// `{"library":{"bytesLeft":0,"have":120,"need":120},"ready":true,"seq":42,"term":7}`
///
/// Bốn trường cuối (PR 3) tuỳ chọn: vắng là chưa biết, không ghi ra JSON.
public struct StandbyAck: Sendable, Hashable, Codable {
    public struct Library: Sendable, Hashable, Codable {
        /// Số tệp đã đúng phiên bản.
        public var have: Int
        /// Tổng số tệp máy chính liệt kê.
        public var need: Int
        public var bytesLeft: Int

        public init(have: Int = 0, need: Int = 0, bytesLeft: Int = 0) {
            self.have = max(have, 0)
            self.need = max(need, 0)
            self.bytesLeft = max(bytesLeft, 0)
        }

        private enum CodingKeys: String, CodingKey {
            case have
            case need
            case bytesLeft
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            have = lenientInt(container, .have, in: 0...Int.max)
            need = lenientInt(container, .need, in: 0...Int.max)
            bytesLeft = lenientInt(container, .bytesLeft, in: 0...Int.max)
        }
    }

    public var term: Int
    /// `seq` của ``StandbyStateEnvelope`` mới nhất đã giữ.
    public var seq: UInt64
    public var library: Library
    /// Bản sao đủ để nhận quyền.
    public var ready: Bool
    /// Máy dự phòng đã có khoá API của nó (khoá không bao giờ đi qua mạng, chỉ có câu trả lời có hay không).
    public var hasAPIKeys: Bool?
    /// Cầu nối Zoom đã cài và đã đăng nhập ở máy dự phòng.
    public var hasZoomBridge: Bool?
    /// Ảnh chụp mới nhất không đọc được (hai máy khác bản): máy dự phòng vẫn giữ bản đọc được gần nhất.
    public var isStateUnreadable: Bool?
    /// Bản Hệ thống của máy dự phòng, tối đa ``maxVersionLength`` ký tự.
    public private(set) var version: String?

    public static let maxVersionLength = 32

    public init(
        term: Int, seq: UInt64, library: Library = Library(), ready: Bool, hasAPIKeys: Bool? = nil,
        hasZoomBridge: Bool? = nil, isStateUnreadable: Bool? = nil, version: String? = nil
    ) {
        self.term = term
        self.seq = seq
        self.library = library
        self.ready = ready
        self.hasAPIKeys = hasAPIKeys
        self.hasZoomBridge = hasZoomBridge
        self.isStateUnreadable = isStateUnreadable
        self.version = Self.cleaned(version)
    }

    /// Chữ này hiện trên giao diện máy chính nên chỉ giữ ký tự ASCII in được và cắt ngắn; rỗng là chưa biết.
    private static func cleaned(_ version: String?) -> String? {
        let scalars = (version ?? "").unicodeScalars.filter { $0.isASCII && $0.value > 32 && $0.value < 127 }
        return scalars.isEmpty ? nil : String(String.UnicodeScalarView(scalars.prefix(maxVersionLength)))
    }

    private enum CodingKeys: String, CodingKey {
        case term
        case seq
        case library
        case ready
        case hasAPIKeys = "apiKeys"
        case hasZoomBridge = "zoomBridge"
        case isStateUnreadable = "stateUnreadable"
        case version = "app"
    }

    /// `term` bắt buộc (nhận nhầm bàn giao là nặng); phần tiến độ đọc khoan dung.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        term = try container.decode(Int.self, forKey: .term)
        seq = ((try? container.decodeIfPresent(UInt64.self, forKey: .seq)) ?? nil) ?? 0
        library = ((try? container.decodeIfPresent(Library.self, forKey: .library)) ?? nil) ?? Library()
        ready = ((try? container.decodeIfPresent(Bool.self, forKey: .ready)) ?? nil) ?? false
        hasAPIKeys = (try? container.decodeIfPresent(Bool.self, forKey: .hasAPIKeys)) ?? nil
        hasZoomBridge = (try? container.decodeIfPresent(Bool.self, forKey: .hasZoomBridge)) ?? nil
        isStateUnreadable = (try? container.decodeIfPresent(Bool.self, forKey: .isStateUnreadable)) ?? nil
        version = Self.cleaned((try? container.decodeIfPresent(String.self, forKey: .version)) ?? nil)
    }
}

/// Trả lời `GET /node/term`.
public struct NodeTermReply: Sendable, Hashable, Codable {
    public var term: Int
    public var masterID: UUID
    /// Từ lúc nào máy này cầm nhiệm kỳ đó; vắng khi không biết.
    public var since: Date?

    public init(term: Int, masterID: UUID, since: Date? = nil) {
        self.term = term
        self.masterID = masterID
        self.since = since
    }
}

/// Máy chính theo dõi một lần giao quyền: `NodeHub` giữ, tầng ứng dụng hỏi để đi tiếp hay huỷ.
public enum StandbyHandoverStatus: Sendable, Hashable {
    case none
    /// Đã gửi, còn chờ máy dự phòng nhận.
    case waiting(until: Date)
    /// Máy dự phòng đã nhận: máy chính mở lại làm máy dự phòng.
    case accepted(term: Int)
    /// Quá hạn, huỷ: máy chính giữ quyền. Trả lời tới sau đó bị từ chối (`409`).
    case expired
}
