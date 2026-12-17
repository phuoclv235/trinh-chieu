import Foundation

/// Tin Hệ thống phát ra khi trang, mục, lớp đổi (N11, ĐC14, "Sự kiện phát ra"), để phần mềm khác chạy theo. Không
/// mang chữ của trang (tránh lộ nội dung ra mạng): chỉ số trang và tên mục.
public enum ShowEvent: Sendable, Hashable, Codable {
    /// `index` đếm từ 0; `count`, `itemTitle` khi biết.
    case slideChanged(index: Int, count: Int?, itemTitle: String?)
    /// Mục chương trình (hay nguồn) đang lên đổi; `id` là mã mục chương trình, `nil` với nguồn ngoài chương trình.
    case itemChanged(id: UUID?, title: String?)
    case layerCleared(LayerKind)
    case layerSet(LayerKind)
    case lookChanged(OutputTarget, name: String?)
    case freezeChanged(Bool)
    case lockChanged(Bool)
    /// Ứng dụng phát (ghi hình không nằm trong `ShowState`).
    case recordingChanged(Bool)
    /// `slot` đếm từ 0.
    case timerChanged(slot: Int, running: Bool)
    /// Ứng dụng phát khi media của lớp phát hết.
    case mediaEnded(LayerKind)

    /// Tên sự kiện trong SSE và OSC (`/trinhchieu/event/<tên>`).
    public var name: String {
        switch self {
        case .slideChanged: return "slide"
        case .itemChanged: return "item"
        case .layerCleared: return "clear"
        case .layerSet: return "layer"
        case .lookChanged: return "look"
        case .freezeChanged: return "freeze"
        case .lockChanged: return "lock"
        case .recordingChanged: return "record"
        case .timerChanged: return "timer"
        case .mediaEnded: return "mediaEnded"
        }
    }

    // MARK: JSON phẳng: {"type":"slide","index":2,"count":5,"item":"Thánh ca 1"}

    private enum CodingKeys: String, CodingKey {
        case type, index, count, item, id, title, layer, target, name, on, slot, running
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "slide":
            self = .slideChanged(
                index: try c.decode(Int.self, forKey: .index), count: try c.decodeIfPresent(Int.self, forKey: .count),
                itemTitle: try c.decodeIfPresent(String.self, forKey: .item))
        case "item":
            self = .itemChanged(
                id: try c.decodeIfPresent(UUID.self, forKey: .id),
                title: try c.decodeIfPresent(String.self, forKey: .title))
        case "clear": self = .layerCleared(try c.decode(LayerKind.self, forKey: .layer))
        case "layer": self = .layerSet(try c.decode(LayerKind.self, forKey: .layer))
        case "look":
            self = .lookChanged(
                try c.decode(OutputTarget.self, forKey: .target),
                name: try c.decodeIfPresent(String.self, forKey: .name))
        case "freeze": self = .freezeChanged(try c.decode(Bool.self, forKey: .on))
        case "lock": self = .lockChanged(try c.decode(Bool.self, forKey: .on))
        case "record": self = .recordingChanged(try c.decode(Bool.self, forKey: .on))
        case "timer":
            self = .timerChanged(
                slot: try c.decode(Int.self, forKey: .slot), running: try c.decode(Bool.self, forKey: .running))
        case "mediaEnded": self = .mediaEnded(try c.decode(LayerKind.self, forKey: .layer))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Sự kiện lạ")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .type)
        switch self {
        case .slideChanged(let index, let count, let title):
            try c.encode(index, forKey: .index)
            try c.encodeIfPresent(count, forKey: .count)
            try c.encodeIfPresent(title, forKey: .item)
        case .itemChanged(let id, let title):
            try c.encodeIfPresent(id, forKey: .id)
            try c.encodeIfPresent(title, forKey: .title)
        case .layerCleared(let layer), .layerSet(let layer), .mediaEnded(let layer):
            try c.encode(layer, forKey: .layer)
        case .lookChanged(let target, let name):
            try c.encode(target, forKey: .target)
            try c.encodeIfPresent(name, forKey: .name)
        case .freezeChanged(let on), .lockChanged(let on), .recordingChanged(let on):
            try c.encode(on, forKey: .on)
        case .timerChanged(let slot, let running):
            try c.encode(slot, forKey: .slot)
            try c.encode(running, forKey: .running)
        }
    }
}

/// So hai trạng thái liền nhau thành Sự kiện phát ra (N11.2). Thuần: không sửa `ShowState`, không thêm lệnh; trạng
/// thái không đổi thì không có sự kiện.
public enum ShowEventDeriver {
    /// Thông tin hiển thị lấy từ thư viện (ứng dụng đưa vào); mặc định không biết gì.
    public struct Lookup {
        public var slideCount: (LiveSource) -> Int?
        public var itemTitle: (LiveSource) -> String?
        public var lookName: (UUID) -> String?

        public init(
            slideCount: @escaping (LiveSource) -> Int? = { _ in nil },
            itemTitle: @escaping (LiveSource) -> String? = { _ in nil },
            lookName: @escaping (UUID) -> String? = { _ in nil }
        ) {
            self.slideCount = slideCount
            self.itemTitle = itemTitle
            self.lookName = lookName
        }
    }

    /// Lớp báo xoá, đặt.
    public static let reportedLayers: [LayerKind] = [.background, .slide, .zoom, .clip, .overlay]

    public static func events(from old: ShowState, to new: ShowState, lookup: Lookup = Lookup()) -> [ShowEvent] {
        var events: [ShowEvent] = []
        if let live = new.live {
            if old.live?.source != live.source {
                events.append(.itemChanged(id: planItemID(live.source), title: lookup.itemTitle(live.source)))
            }
            if old.live?.source != live.source || old.live?.slideID != live.slideID
                || old.live?.slideIndex != live.slideIndex
            {
                events.append(
                    .slideChanged(
                        index: live.slideIndex, count: lookup.slideCount(live.source),
                        itemTitle: lookup.itemTitle(live.source)))
            }
        }
        for layer in reportedLayers {
            let before = old.layers[layer]
            let after = new.layers[layer]
            if before != nil, after == nil {
                events.append(.layerCleared(layer))
            } else if after != nil, before != after, layer != .slide {
                // Trang đổi đã có `slideChanged`; lớp Trang chỉ báo khi bị xoá.
                events.append(.layerSet(layer))
            }
        }
        for target in OutputTarget.allCases where old.looks[target] != new.looks[target] {
            events.append(.lookChanged(target, name: new.looks[target].flatMap(lookup.lookName)))
        }
        if old.isFrozen != new.isFrozen { events.append(.freezeChanged(new.isFrozen)) }
        if old.isLocked != new.isLocked { events.append(.lockChanged(new.isLocked)) }
        let slots = Set(old.timers.keys).union(new.timers.keys).sorted()
        for slot in slots {
            let wasRunning = old.timers[slot]?.isRunning ?? false
            let running = new.timers[slot]?.isRunning ?? false
            if wasRunning != running { events.append(.timerChanged(slot: slot, running: running)) }
        }
        return events
    }

    static func planItemID(_ source: LiveSource) -> UUID? {
        if case .planItem(_, let itemID) = source { return itemID }
        return nil
    }
}
