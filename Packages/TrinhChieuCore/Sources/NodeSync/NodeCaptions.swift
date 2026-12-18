import CoreModel
import Foundation

// Tệp nguy hiểm: tên trường JSON của sự kiện `captions` là hợp đồng giữa máy chủ và máy con (TM.10). Thêm vào kiểu tương
// thích ngược: máy con bản cũ bỏ sự kiện lạ (`NodeClient.ignoredEvents`); không tăng `NodeProtocolVersion.current`.
// Đổi tên hay nghĩa thì tăng và sửa `docs/giao-thuc-may-con.md`.

/// Phụ đề lớp hiệu ứng của Đầu ra chính (sự kiện `captions`, TM.10): đúng đầu vào của `CaptionOverlay.update` ở máy
/// chủ, để máy con vẽ cùng lớp phủ Core Animation (kính mờ, chữ hiện dần) y như màn LED. Không thuộc `RenderScene`,
/// không tính vào `revision`.
///
/// JSON: `{"en":[…],"only":"vi","paragraph":true,"placement":{"canvas":{…},"frame":{…}},"vi":[…]}`; `only` vắng là
/// hai chiều; `placement` vắng là ẩn lớp phủ (phụ đề đang ẩn); `{"off":true}` là bỏ hẳn lớp phủ (tắt phiên dịch, đổi
/// kiểu). Giải mã khoan dung: trường hỏng về mặc định, vùng hỏng là ẩn.
///
/// TM.8: `look` (tuỳ chọn) nói gói này của kênh riêng `NodeChannel(target: .program, look: look)`; chữ giống gói chung,
/// chỉ `placement` là vùng phụ đề của Cảnh riêng (vắng khi Cảnh riêng không có vùng phụ đề: không hiện). Máy chủ chỉ
/// gửi gói có `look` cho máy con hiểu kênh riêng; vắng là gói của kênh chung như trước.
public struct NodeCaptions: Sendable, Hashable, Codable {
    /// Trần số dòng mỗi cột và số ký tự mỗi dòng (gói tin nhỏ, máy con không phình bộ nhớ vì tin lạ).
    public static let maxLines = 32
    public static let maxLineLength = 4_000
    /// Giá trị hợp lệ của `only`.
    public static let languages: Set<String> = ["vi", "en"]

    /// Vùng phụ đề trong khung vẽ của Đầu ra chính và kích thước khung vẽ (điểm ảnh).
    public struct Placement: Sendable, Hashable, Codable {
        public var frame: PixelRect
        public var canvas: PixelSize

        public init(frame: PixelRect, canvas: PixelSize) {
            self.frame = frame
            self.canvas = canvas
        }

        /// Số hữu hạn, khung vẽ dương.
        public var isUsable: Bool {
            [frame.x, frame.y, frame.width, frame.height, canvas.width, canvas.height].allSatisfy(\.isFinite)
                && canvas.width > 0 && canvas.height > 0
        }

        private enum CodingKeys: String, CodingKey {
            case frame
            case canvas
        }

        private enum RectKeys: String, CodingKey {
            case x, y, width, height
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let rect = try container.nestedContainer(keyedBy: RectKeys.self, forKey: .frame)
            let size = try container.nestedContainer(keyedBy: RectKeys.self, forKey: .canvas)
            frame = PixelRect(
                x: try rect.decode(Double.self, forKey: .x), y: try rect.decode(Double.self, forKey: .y),
                width: try rect.decode(Double.self, forKey: .width),
                height: try rect.decode(Double.self, forKey: .height))
            canvas = PixelSize(
                width: try size.decode(Double.self, forKey: .width),
                height: try size.decode(Double.self, forKey: .height))
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            var rect = container.nestedContainer(keyedBy: RectKeys.self, forKey: .frame)
            try rect.encode(frame.x, forKey: .x)
            try rect.encode(frame.y, forKey: .y)
            try rect.encode(frame.width, forKey: .width)
            try rect.encode(frame.height, forKey: .height)
            var size = container.nestedContainer(keyedBy: RectKeys.self, forKey: .canvas)
            try size.encode(canvas.width, forKey: .width)
            try size.encode(canvas.height, forKey: .height)
        }
    }

    /// Bỏ hẳn lớp phủ.
    public var off: Bool
    public var vietnamese: [String]
    public var english: [String]
    /// Dịch một chiều: chỉ một cột ("vi" hoặc "en"); `nil` là hai chiều.
    public var only: String?
    /// Kiểu đoạn văn.
    public var paragraph: Bool
    /// `nil` là ẩn lớp phủ.
    public var placement: Placement?
    /// Kênh riêng của Đầu ra chính mà gói này dành cho (TM.8); `nil` là kênh chung.
    public var look: UUID?

    /// Gói bỏ hẳn lớp phủ.
    public static let off = NodeCaptions(off: true)

    public init(
        vietnamese: [String], english: [String], only: String? = nil, paragraph: Bool = false,
        placement: Placement?
    ) {
        self.init(off: false)
        self.vietnamese = Self.clamp(vietnamese)
        self.english = Self.clamp(english)
        self.only = only.flatMap { Self.languages.contains($0) ? $0 : nil }
        self.paragraph = paragraph
        self.placement = placement.flatMap { $0.isUsable ? $0 : nil }
    }

    private init(off: Bool) {
        self.off = off
        vietnamese = []
        english = []
        only = nil
        paragraph = false
        placement = nil
        look = nil
    }

    /// Gói cho kênh riêng `look` của Đầu ra chính: cùng chữ, vùng là `placement` của Cảnh riêng (`nil`: Cảnh riêng
    /// không có vùng phụ đề, không hiện). Gói chung đang ẩn (`placement == nil`) hay `off` thì giữ nguyên nghĩa đó.
    public func forLook(_ look: UUID?, placement channelPlacement: Placement?) -> NodeCaptions {
        var copy = self
        copy.look = look
        if !off, placement != nil {
            copy.placement = channelPlacement.flatMap { $0.isUsable ? $0 : nil }
        }
        return copy
    }

    /// Cùng gói, gắn cho kênh `look` (dùng cho gói `off`).
    public func forLook(_ look: UUID?) -> NodeCaptions {
        var copy = self
        copy.look = look
        return copy
    }

    /// Máy con có gì để vẽ (không phải `off`, có vùng).
    public var isVisible: Bool { !off && placement != nil }

    static func clamp(_ lines: [String]) -> [String] {
        lines.suffix(maxLines).map { $0.count > maxLineLength ? String($0.prefix(maxLineLength)) : $0 }
    }

    private enum CodingKeys: String, CodingKey {
        case off
        case vietnamese = "vi"
        case english = "en"
        case only
        case paragraph
        case placement
        case look
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let look = (try? container.decodeIfPresent(UUID.self, forKey: .look)) ?? nil
        if ((try? container.decodeIfPresent(Bool.self, forKey: .off)) ?? nil) == true {
            self.init(off: true)
            self.look = look
            return
        }
        self.init(
            vietnamese: ((try? container.decodeIfPresent([String].self, forKey: .vietnamese)) ?? nil) ?? [],
            english: ((try? container.decodeIfPresent([String].self, forKey: .english)) ?? nil) ?? [],
            only: (try? container.decodeIfPresent(String.self, forKey: .only)) ?? nil,
            paragraph: ((try? container.decodeIfPresent(Bool.self, forKey: .paragraph)) ?? nil) ?? false,
            placement: (try? container.decodeIfPresent(Placement.self, forKey: .placement)) ?? nil)
        self.look = look
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(look, forKey: .look)
        if off {
            try container.encode(true, forKey: .off)
            return
        }
        try container.encode(vietnamese, forKey: .vietnamese)
        try container.encode(english, forKey: .english)
        try container.encodeIfPresent(only, forKey: .only)
        try container.encode(paragraph, forKey: .paragraph)
        try container.encodeIfPresent(placement, forKey: .placement)
    }
}

/// Quy tắc tự mờ phụ đề trên máy con khi mất máy chủ (TM.10): chữ cũ không đứng mãi trên màn. Thuần: vào là mốc nhận
/// gói cuối và tình trạng nối (đồng hồ đơn điệu của máy con, giây), ra là giữ hay bỏ và mốc cần xét lại.
///
/// Đang nối thì luôn giữ (máy chủ chịu trách nhiệm gửi `off`). Mất máy chủ thì bỏ sau `holdSeconds` giây kể từ mốc
/// muộn hơn giữa lúc nhận gói cuối và lúc mất nối. Hình nền vẫn giữ khung cuối; chỉ lớp phụ đề mờ đi.
///
/// "Mất nối" gồm cả luồng còn mở mà im quá `silenceLimit` giây (rút dây phía máy chủ: `NodeClient` chỉ coi là đứt sau
/// 35 giây im lặng); khi đó mốc mất nối là lần cuối nghe được máy chủ.
public struct NodeCaptionExpiry: Sendable, Hashable {
    public static let holdSeconds: TimeInterval = 10
    /// Im lặng tối đa của luồng đang mở trước khi coi là mất máy chủ: dài hơn nhịp giữ kết nối 15 giây của `SSEFanout`.
    public static let silenceLimit: TimeInterval = 20

    public let hold: TimeInterval
    /// Lúc nhận gói có chữ gần nhất; `nil` khi không có gì đang hiện.
    public private(set) var lastReceived: TimeInterval?
    /// Lúc mất nối; `nil` khi đang nối.
    public private(set) var lostSince: TimeInterval?

    public init(hold: TimeInterval = NodeCaptionExpiry.holdSeconds) {
        self.hold = hold.isFinite ? max(hold, 0) : Self.holdSeconds
    }

    /// Vừa nhận một gói. Gói không có gì để vẽ (`off`, ẩn) thì không còn gì để mờ.
    public mutating func received(_ captions: NodeCaptions, now: TimeInterval) {
        lastReceived = captions.isVisible ? now : nil
    }

    /// Tình trạng nối đổi. Nối lại thì quên mốc mất nối; mất nối lần nữa không dời mốc cũ.
    public mutating func linkChanged(online: Bool, now: TimeInterval) {
        if online {
            lostSince = nil
        } else if lostSince == nil {
            lostSince = now
        }
    }

    /// Xét tình trạng nối theo pha của `NodeClient` (`online`) và lần cuối nghe được máy chủ (`lastHeard`); tầng ứng
    /// dụng gọi mỗi giây và khi pha đổi.
    public mutating func observe(online: Bool, lastHeard: TimeInterval?, now: TimeInterval) {
        guard online else {
            linkChanged(online: false, now: now)
            return
        }
        guard let lastHeard, now - lastHeard >= Self.silenceLimit else {
            lostSince = nil
            return
        }
        linkChanged(online: false, now: lastHeard)
    }

    /// Lớp phủ đã bỏ (vì bất kỳ lý do gì).
    public mutating func cleared() {
        lastReceived = nil
    }

    /// Mốc phải bỏ lớp phủ; `nil` là giữ (đang nối, hay không có gì đang hiện).
    public var deadline: TimeInterval? {
        guard let lastReceived, let lostSince else {
            return nil
        }
        return max(lastReceived, lostSince) + hold
    }

    public func shouldDrop(now: TimeInterval) -> Bool {
        deadline.map { now >= $0 } ?? false
    }
}
