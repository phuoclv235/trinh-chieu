import Foundation

/// Một Nguồn bắt hình (TZ.4): cửa sổ, ứng dụng hay màn hình của **máy này** thành một Nguồn vào, đưa lên Nền, Lớp phủ
/// hay một vùng của Cảnh đầu ra như mọi media khác. Lưu trong cài đặt ứng dụng, không đi theo thư viện sang máy khác.
public struct InputSource: Sendable, Hashable, Codable, Identifiable {
    /// Thứ được bắt.
    public enum Kind: Sendable, Hashable, Codable {
        /// Một cửa sổ, nhận lại theo ứng dụng, tiêu đề và kích thước lần cuối (``WindowMatcher``).
        case window(bundleID: String, lastTitle: String, lastSize: PixelSize?)
        /// Mọi cửa sổ của một ứng dụng.
        case application(bundleID: String)
        /// Cả một màn hình, theo định danh bền (không phải số thứ tự màn).
        case display(stableID: String)
        /// Một luồng Zoom nhận riêng qua Cầu nối (TZ.6); mã nguồn là ``InputSourceID/zoomFeed(_:)``.
        case zoomFeed(ZoomFeed)

        private enum CodingKeys: String, CodingKey {
            case type
            case bundleID
            case lastTitle
            case lastSize
            case stableID
            case feed
        }

        private enum Tag: String, Codable {
            case window
            case application
            case display
            case zoomFeed
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(Tag.self, forKey: .type) {
            case .window:
                self = .window(
                    bundleID: try container.decode(String.self, forKey: .bundleID),
                    lastTitle: try container.decodeIfPresent(String.self, forKey: .lastTitle) ?? "",
                    lastSize: try? container.decodeIfPresent(PixelSize.self, forKey: .lastSize))
            case .application:
                self = .application(bundleID: try container.decode(String.self, forKey: .bundleID))
            case .display:
                self = .display(stableID: try container.decode(String.self, forKey: .stableID))
            case .zoomFeed:
                self = .zoomFeed(try container.decode(ZoomFeed.self, forKey: .feed))
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .window(let bundleID, let lastTitle, let lastSize):
                try container.encode(Tag.window, forKey: .type)
                try container.encode(bundleID, forKey: .bundleID)
                try container.encode(lastTitle, forKey: .lastTitle)
                try container.encodeIfPresent(lastSize, forKey: .lastSize)
            case .application(let bundleID):
                try container.encode(Tag.application, forKey: .type)
                try container.encode(bundleID, forKey: .bundleID)
            case .display(let stableID):
                try container.encode(Tag.display, forKey: .type)
                try container.encode(stableID, forKey: .stableID)
            case .zoomFeed(let feed):
                try container.encode(Tag.zoomFeed, forKey: .type)
                try container.encode(feed, forKey: .feed)
            }
        }
    }

    /// Tần số chụp nhận được; giá trị khác về ``defaultFrameRate``.
    public static let frameRates: Set<Int> = [15, 30, 60]
    public static let defaultFrameRate = 30
    /// Tên dài hơn thì cắt bớt.
    public static let maxNameLength = 80

    public var id: InputSourceID
    public var name: String
    public var kind: Kind
    /// Vùng cắt trên hình nguồn, toạ độ chuẩn hoá 0...1.
    public var crop: UnitRect
    /// 15, 30 hoặc 60 khung mỗi giây.
    public var frameRate: Int
    /// Hiện con trỏ chuột trong hình bắt được. Mặc định ẩn.
    public var showsCursor: Bool

    public init(
        id: InputSourceID = InputSource.newID(), name: String, kind: Kind, crop: UnitRect = .full,
        frameRate: Int = InputSource.defaultFrameRate, showsCursor: Bool = false
    ) {
        self.id = id
        self.name = Self.cleanName(name)
        self.kind = kind
        self.crop = crop.clamped
        self.frameRate = Self.frameRates.contains(frameRate) ? frameRate : Self.defaultFrameRate
        self.showsCursor = showsCursor
    }

    /// Mã cho nguồn mới: `capture-<uuid>`. Nguồn Zoom giữ mã ``InputSourceID/zoomWindow``.
    public static func newID() -> InputSourceID {
        InputSourceID("capture-" + UUID().uuidString.lowercased())
    }

    /// Tham chiếu đưa vào cảnh (`LayerState.input`, vùng của Cảnh đầu ra).
    public var ref: InputRef {
        InputRef(id: id, crop: crop)
    }

    /// Bắt cả màn hình: mọi thứ trên màn đó lên màn chiếu, kể cả thông báo. Giao diện gắn nhãn cảnh báo.
    public var exposesWholeDisplay: Bool {
        if case .display = kind {
            return true
        }
        return false
    }

    /// Tên hiện được: bỏ ký tự điều khiển và khoảng trắng đầu cuối, cắt ở ``maxNameLength`` ký tự.
    static func cleanName(_ name: String) -> String {
        let visible = String(String.UnicodeScalarView(name.unicodeScalars.filter { !$0.properties.isControlLike }))
        let trimmed = visible.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(maxNameLength))
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case kind
        case crop
        case frameRate
        case showsCursor
    }

    /// Giải mã khoan dung: chỉ `id` và `kind` bắt buộc; tần số lạ về 30, vùng cắt hỏng về toàn hình.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(InputSourceID.self, forKey: .id),
            name: try container.decodeIfPresent(String.self, forKey: .name) ?? "",
            kind: try container.decode(Kind.self, forKey: .kind),
            crop: (try? container.decodeIfPresent(UnitRect.self, forKey: .crop)) ?? .full,
            frameRate: (try? container.decodeIfPresent(Int.self, forKey: .frameRate)) ?? Self.defaultFrameRate,
            showsCursor: (try? container.decodeIfPresent(Bool.self, forKey: .showsCursor)) ?? false)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(kind, forKey: .kind)
        try container.encode(crop, forKey: .crop)
        try container.encode(frameRate, forKey: .frameRate)
        try container.encode(showsCursor, forKey: .showsCursor)
    }
}

extension Unicode.Scalar.Properties {
    /// Ký tự điều khiển (C0, C1) và ký tự định dạng vô hình như đảo chiều chữ: không cho vào tên.
    fileprivate var isControlLike: Bool {
        generalCategory == .control || generalCategory == .format
    }
}

/// Danh sách Nguồn bắt hình của máy (TZ.4), lưu trong cài đặt ứng dụng. Mã không trùng, tối đa ``maxSources``.
public struct InputSourceList: Sendable, Hashable, Codable {
    public static let maxSources = 12

    public private(set) var sources: [InputSource]

    public init(sources: [InputSource] = []) {
        var seen: Set<InputSourceID> = []
        self.sources = Array(sources.filter { seen.insert($0.id).inserted }.prefix(Self.maxSources))
    }

    public subscript(id: InputSourceID) -> InputSource? {
        sources.first { $0.id == id }
    }

    /// Tham chiếu của nguồn `id` cho `ShowContentProvider.inputRef(for:)`. `nil`: máy này không có nguồn đó.
    public func inputRef(for id: InputSourceID) -> InputRef? {
        self[id]?.ref
    }

    /// Thêm nguồn mới vào cuối hoặc thay nguồn cùng mã tại chỗ. `false`: đã đủ ``maxSources`` nguồn, không thêm.
    @discardableResult
    public mutating func upsert(_ source: InputSource) -> Bool {
        if let index = sources.firstIndex(where: { $0.id == source.id }) {
            sources[index] = source
            return true
        }
        guard sources.count < Self.maxSources else {
            return false
        }
        sources.append(source)
        return true
    }

    /// Bỏ nguồn `id`. `false`: không có nguồn đó.
    @discardableResult
    public mutating func remove(_ id: InputSourceID) -> Bool {
        guard let index = sources.firstIndex(where: { $0.id == id }) else {
            return false
        }
        sources.remove(at: index)
        return true
    }

    /// Đổi tên nguồn `id` (tên được làm sạch như khi tạo). `false`: không có nguồn đó.
    @discardableResult
    public mutating func rename(_ id: InputSourceID, to name: String) -> Bool {
        guard let index = sources.firstIndex(where: { $0.id == id }) else {
            return false
        }
        sources[index].name = InputSource.cleanName(name)
        return true
    }

    private enum CodingKeys: String, CodingKey {
        case sources
    }

    private struct Lossy: Decodable {
        var value: InputSource?

        init(from decoder: any Decoder) throws {
            value = try? InputSource(from: decoder)
        }
    }

    /// Nguồn hỏng hoặc loại lạ (bản sau thêm) thì bỏ, phần còn lại vẫn đọc; mã trùng giữ nguồn đầu.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decodeIfPresent([Lossy].self, forKey: .sources) ?? []
        self.init(sources: raw.compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sources, forKey: .sources)
    }
}
