import Foundation

/// Loại nền.
public enum BackgroundKind: String, Sendable, Hashable, Codable, CaseIterable {
    /// Dùng nền của mẫu trình bày.
    case none
    case color
    case media
}

/// Nền của trang chiếu hoặc mẫu trình bày.
public struct SlideBackground: Sendable, Hashable, Codable {
    public var kind: BackgroundKind
    public var color: RGBA?
    public var mediaID: MediaID?
    public var loop: Bool?
    public var muted: Bool?

    public init(
        kind: BackgroundKind, color: RGBA? = nil, mediaID: MediaID? = nil, loop: Bool? = nil, muted: Bool? = nil
    ) {
        self.kind = kind
        self.color = color
        self.mediaID = mediaID
        self.loop = loop
        self.muted = muted
    }

    /// Không có nền riêng: dùng nền của mẫu.
    public static let none = SlideBackground(kind: .none)

    /// Nền một màu.
    public static func color(_ color: RGBA) -> SlideBackground {
        SlideBackground(kind: .color, color: color)
    }

    /// Nền là ảnh hoặc video trong thư viện.
    public static func media(_ id: MediaID, loop: Bool = true, muted: Bool = false) -> SlideBackground {
        SlideBackground(kind: .media, mediaID: id, loop: loop, muted: muted)
    }
}

/// Một trang chiếu.
public struct Slide: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var label: String?
    /// `false` thì bỏ qua khi bấm trang kế hoặc trang trước, nhưng vẫn lên màn được khi chọn trực tiếp.
    public var enabled: Bool
    /// Ghi chú cho màn hình nhắc.
    public var notes: String
    public var background: SlideBackground
    public var elements: [Element]
    /// Việc làm khi trang lên màn (TD.4), theo thứ tự. Đã chuẩn hoá (``SlideAction/normalizedForSlide(_:)``): tối đa
    /// 16, một tự sang trang. Trường tuỳ chọn: tệp cũ không có là rỗng; rỗng thì không ghi ra JSON.
    public private(set) var actions: [SlideAction]

    public init(
        id: UUID = UUID(), label: String? = nil, enabled: Bool = true, notes: String = "",
        background: SlideBackground = .none, elements: [Element] = [], actions: [SlideAction] = []
    ) {
        self.id = id
        self.label = label
        self.enabled = enabled
        self.notes = notes
        self.background = background
        self.elements = elements
        self.actions = SlideAction.normalizedForSlide(actions).actions
    }

    /// Đặt lại hành động của trang (chuẩn hoá như khi đọc tệp). Trả số phần tử bị bỏ.
    @discardableResult
    public mutating func setActions(_ actions: [SlideAction]) -> Int {
        let result = SlideAction.normalizedForSlide(actions)
        self.actions = result.actions
        return result.dropped
    }

    /// Tự sang trang của trang, nếu có.
    public var autoAdvance: (after: Double, then: AdvanceTarget)? {
        for case .autoAdvance(let after, let then, _) in actions {
            return (after, then)
        }
        return nil
    }

    /// Tự sang trang của trang chờ video của trang phát hết (T1.19).
    public var advancesOnMediaEnd: Bool {
        for case .autoAdvance(_, _, let onMediaEnd) in actions {
            return onMediaEnd
        }
        return false
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case label
        case enabled
        case notes
        case background
        case elements
        case actions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Trường `actions` sai kiểu (bản khác ghi, sửa tay): bỏ hành động, trang vẫn đọc được.
        let raw = (try? container.decodeIfPresent([LossyAction].self, forKey: .actions)) ?? []
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            label: try container.decodeIfPresent(String.self, forKey: .label),
            enabled: try container.decode(Bool.self, forKey: .enabled),
            notes: try container.decode(String.self, forKey: .notes),
            background: try container.decode(SlideBackground.self, forKey: .background),
            elements: try container.decode([Element].self, forKey: .elements),
            actions: raw.compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(label, forKey: .label)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(notes, forKey: .notes)
        try container.encode(background, forKey: .background)
        try container.encode(elements, forKey: .elements)
        if !actions.isEmpty {
            try container.encode(actions, forKey: .actions)
        }
    }
}
