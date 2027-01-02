import Foundation

/// Bảng bấm nhanh (TD.7): các ô ghim của thư viện, tệp `quick-board.json` ở gốc thư viện. Bốn trang chín ô (Phuoc
/// 2027-01-01): mỗi ô ghim nằm ở một vị trí ``QuickItem/position`` (0 là trang 1 `⌃1`, 9 là trang 2 `⌃1`), gán vào ô
/// nào cũng được bằng kéo thả; ô trong trang luôn nối tiếp từ `⌃1`, không có ô trống ở giữa. Các ô trống của trang 1
/// được lấp bằng media của chương trình đang chạy
/// (``QuickBoardResolver``) trừ khi tắt ``autoFill``. Giải mã khoan dung: ô có đích lạ bị bỏ từng ô, ô không còn chỗ
/// bị bỏ.
public struct QuickBoard: Sendable, Hashable, Codable {
    /// Số ô một trang (`⌃1` đến `⌃9`).
    public static let pageSize = 9
    /// Số trang.
    public static let pageCount = 4
    /// Số ô của cả bảng.
    public static let slotCount = pageSize * pageCount
    /// Tối đa số ô ghim: mỗi vị trí một ô.
    public static let maxPinned = slotCount

    /// Tối đa số media ẩn khỏi phần tự lấp.
    public static let maxHidden = 500

    public var schemaVersion: Int
    /// Các ô ghim, xếp theo vị trí; mỗi ô có vị trí riêng trong `0..<slotCount`, mỗi trang dồn về đầu trang.
    public private(set) var pinned: [QuickItem]
    /// Media người dùng đã ẩn khỏi các ô tự lấp từ chương trình ("Ẩn khỏi Bảng bấm nhanh"). Trường cộng thêm (Phuoc
    /// 2026-12-20): tệp cũ không có trường này đọc thành rỗng; rỗng thì không ghi, nên tệp của bảng chưa ẩn gì giữ
    /// nguyên như bản cũ. Không đổi `schemaVersion`.
    public private(set) var hiddenMedia: [MediaID]
    /// Lấp ô trống của trang 1 bằng media của chương trình. Trường cộng thêm (2027-01-01): thiếu là `true`, `true`
    /// thì không ghi.
    public var autoFill: Bool

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, pinned: [QuickItem] = [],
        hiddenMedia: [MediaID] = [], autoFill: Bool = true
    ) {
        self.schemaVersion = schemaVersion
        self.pinned = Self.normalized(pinned).items
        self.hiddenMedia = Self.normalizedHidden(hiddenMedia)
        self.autoFill = autoFill
    }

    /// Đặt lại danh sách media ẩn: bỏ trùng (giữ thứ tự), cắt còn ``maxHidden`` (giữ các media ẩn sau cùng).
    public mutating func setHiddenMedia(_ ids: [MediaID]) {
        hiddenMedia = Self.normalizedHidden(ids)
    }

    static func normalizedHidden(_ ids: [MediaID]) -> [MediaID] {
        var seen: Set<MediaID> = []
        let unique = ids.filter { seen.insert($0).inserted }
        return Array(unique.suffix(maxHidden))
    }

    /// Đặt lại các ô ghim (chuẩn hoá như ``normalized(_:)``). Trả số ô bị bỏ.
    @discardableResult
    public mutating func setPinned(_ items: [QuickItem]) -> Int {
        let result = Self.normalized(items)
        pinned = result.items
        return result.dropped
    }

    /// Bỏ ô trùng mã (giữ ô đầu). Ô có vị trí hợp lệ còn trống giữ trang và thứ tự của vị trí đó; ô không có vị trí
    /// (tệp cũ, ô mới ghim), vị trí ngoài bảng hay trùng ô trước được xếp vào vị trí trống đầu tiên theo thứ tự trong
    /// danh sách; hết chỗ thì bỏ. Sau đó mỗi trang dồn ô về đầu trang (Phuoc 2027-01-01 "không có ô rỗng ở giữa"):
    /// ô `⌃5` mà `⌃4` trống thì thành `⌃4`. Kết quả xếp theo vị trí. Tệp cũ chưa có vị trí đọc thành 0, 1, 2… đúng thứ
    /// tự cũ.
    public static func normalized(_ items: [QuickItem]) -> (items: [QuickItem], dropped: Int) {
        var seen: Set<UUID> = []
        let unique = items.filter { seen.insert($0.id).inserted }
        var taken: Set<Int> = []
        var placed: [QuickItem] = []
        var waiting: [QuickItem] = []
        for item in unique {
            if let position = item.position, (0..<slotCount).contains(position), taken.insert(position).inserted {
                placed.append(item)
            } else {
                waiting.append(item)
            }
        }
        var free = (0..<slotCount).filter { !taken.contains($0) }.makeIterator()
        for var item in waiting {
            guard let position = free.next() else { break }
            item.position = position
            placed.append(item)
        }
        placed.sort { ($0.position ?? 0) < ($1.position ?? 0) }
        var countOnPage = [Int](repeating: 0, count: pageCount)
        for index in placed.indices {
            let page = (placed[index].position ?? 0) / pageSize
            placed[index].position = page * pageSize + countOnPage[page]
            countOnPage[page] += 1
        }
        return (placed, items.count - placed.count)
    }

    /// Ô ghim ở vị trí `position`.
    public func item(at position: Int) -> QuickItem? {
        pinned.first { $0.position == position }
    }

    /// Các ô ghim của trang `page` (0 là trang 1).
    public func items(onPage page: Int) -> [QuickItem] {
        pinned.filter { Self.page(of: $0.position ?? -1) == page }
    }

    /// Trang của vị trí; ngoài bảng: `nil`.
    public static func page(of position: Int) -> Int? {
        (0..<slotCount).contains(position) ? position / pageSize : nil
    }

    /// Vị trí của cột `column` (0 là `⌃1`) ở trang `page`; ngoài bảng: `nil`.
    public static func position(page: Int, column: Int) -> Int? {
        guard (0..<pageCount).contains(page), (0..<pageSize).contains(column) else { return nil }
        return page * pageSize + column
    }

    /// Vị trí cho ô mới: cuối trang `page` nếu trang còn chỗ, không thì cuối trang còn chỗ kế tiếp, vòng lại từ trang
    /// 1. Bảng đầy: `nil`.
    public func firstFreePosition(preferringPage page: Int = 0) -> Int? {
        let start = (0..<Self.pageCount).contains(page) ? page : 0
        for offset in 0..<Self.pageCount {
            let candidate = (start + offset) % Self.pageCount
            let count = items(onPage: candidate).count
            if count < Self.pageSize {
                return candidate * Self.pageSize + count
            }
        }
        return nil
    }

    /// Chèn ô mới vào vị trí `position`: các ô từ đó trở đi của trang lùi một ô; vị trí sau ô cuối trang thì thêm vào
    /// cuối trang. Trang đầy, vị trí ngoài bảng hay mã ô đã có: `false`, không đổi gì.
    @discardableResult
    public mutating func place(_ item: QuickItem, at position: Int) -> Bool {
        guard let page = Self.page(of: position), items(onPage: page).count < Self.pageSize,
            !pinned.contains(where: { $0.id == item.id })
        else { return false }
        setPinned(Self.inserting(item, at: position, into: pinned))
        return true
    }

    /// Dời ô `id` tới vị trí `position` (kéo thả): rút ô khỏi chỗ cũ, các ô sau dồn lên, rồi chèn vào chỗ mới. Sang
    /// trang khác đã đầy, không có ô đó hay vị trí ngoài bảng: `false`.
    @discardableResult
    public mutating func move(_ id: UUID, to position: Int) -> Bool {
        guard let page = Self.page(of: position), let item = pinned.first(where: { $0.id == id }) else {
            return false
        }
        let rest = Self.normalized(pinned.filter { $0.id != id }).items
        guard rest.filter({ Self.page(of: $0.position ?? -1) == page }).count < Self.pageSize else { return false }
        setPinned(Self.inserting(item, at: position, into: rest))
        return true
    }

    /// Chèn `item` vào `position` của danh sách đã dồn trang: ô cùng trang từ vị trí đó lùi một ô.
    static func inserting(_ item: QuickItem, at position: Int, into items: [QuickItem]) -> [QuickItem] {
        let pageEnd = (position / pageSize + 1) * pageSize
        var result = items.map { other -> QuickItem in
            var other = other
            if let current = other.position, current >= position, current < pageEnd {
                other.position = current + 1
            }
            return other
        }
        var item = item
        item.position = position
        result.append(item)
        return result
    }

    /// Sửa một ô ghim (tên, đích, hình ô). Không có ô đó: `false`. Vị trí giữ nguyên dù `change` đổi.
    @discardableResult
    public mutating func update(_ id: UUID, _ change: (inout QuickItem) -> Void) -> Bool {
        guard let index = pinned.firstIndex(where: { $0.id == id }) else { return false }
        var items = pinned
        let position = items[index].position
        change(&items[index])
        items[index].id = id
        items[index].position = position
        setPinned(items)
        return true
    }

    /// Bảng từ danh sách media gắn sao cũ của hàng "Hay dùng" (T1.17): mỗi media một ô ghim lên lớp nền, đúng thứ
    /// tự, bỏ trùng. Bước chuyển một lần khi thư viện chưa có `quick-board.json`; ứng dụng giữ bản cũ của thiết lập.
    public static func migrating(starred: [MediaID], makeID: () -> UUID = { UUID() }) -> QuickBoard {
        var seen: Set<MediaID> = []
        let items = starred.filter { seen.insert($0).inserted }.map {
            QuickItem(id: makeID(), target: .media($0, layer: .background))
        }
        return QuickBoard(pinned: items)
    }

    /// Số ô ghi trong tệp trước khi lọc (kể cả ô lạ, trùng, thừa), để báo số ô bị bỏ khi đọc. Tệp không đọc được:
    /// 0.
    public static func storedItemCount(in data: Data) -> Int {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return (object?["pinned"] as? [Any])?.count ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case pinned
        case hiddenMedia
        case autoFill
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decodeIfPresent([Lossy].self, forKey: .pinned)) ?? []
        let hidden = (try? container.decodeIfPresent([LossyMedia].self, forKey: .hiddenMedia)) ?? []
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion), pinned: raw.compactMap(\.value),
            hiddenMedia: hidden.compactMap(\.value),
            autoFill: (try? container.decodeIfPresent(Bool.self, forKey: .autoFill)) ?? true)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(pinned, forKey: .pinned)
        if !hiddenMedia.isEmpty {
            try container.encode(hiddenMedia, forKey: .hiddenMedia)
        }
        if !autoFill {
            try container.encode(false, forKey: .autoFill)
        }
    }

    private struct LossyMedia: Decodable {
        var value: MediaID?

        init(from decoder: any Decoder) throws {
            value = try? MediaID(from: decoder)
        }
    }

    private struct Lossy: Decodable {
        var value: QuickItem?

        init(from decoder: any Decoder) throws {
            value = try? QuickItem(from: decoder)
        }
    }
}

/// Một ô ghim của Bảng bấm nhanh.
public struct QuickItem: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    /// `nil`: lấy tên của đích.
    public var title: String?
    public var target: QuickTarget
    /// Vị trí trên bảng (``QuickBoard/slotCount`` ô, chín ô một trang). Trường cộng thêm (2027-01-01): tệp cũ không có
    /// thì xếp theo thứ tự; `nil` chỉ có trước khi vào ``QuickBoard`` (bảng tự xếp vào ô trống đầu tiên).
    public var position: Int?
    /// Hình riêng của ô (màu, biểu tượng, ảnh). `nil`: hình của đích. Trường cộng thêm (2027-01-01).
    public var appearance: QuickAppearance?
    /// Khi phát hết riêng của ô, đè cài đặt của media cho lần phát do ô này mở (chỉ ô video). `nil`: theo media.
    /// Trường cộng thêm (2027-01-02).
    public var endAction: EndAction?
    /// Bấm ô khi đích đang lên. `nil`: theo loại ô (``QuickRepress/default(for:)``). Trường cộng thêm (2027-01-02).
    public var repress: QuickRepress?
    /// Cách bấm của ô: Lối tắt hay Gói (Phuoc 2027-01-02). `nil`: Lối tắt. Trường cộng thêm, đọc lỏng.
    public var kind: QuickKind?

    public init(
        id: UUID = UUID(), title: String? = nil, target: QuickTarget, position: Int? = nil,
        appearance: QuickAppearance? = nil, endAction: EndAction? = nil, repress: QuickRepress? = nil,
        kind: QuickKind? = nil
    ) {
        self.id = id
        self.title = title
        self.target = target
        self.position = position
        self.appearance = appearance.flatMap { $0.isEmpty ? nil : $0 }
        self.endAction = endAction
        self.repress = repress
        self.kind = kind == .shortcut ? nil : kind
    }

    /// Ô là Gói: bấm thì dọn các lớp hình ô không dùng và nhạc theo gói.
    public var isPackage: Bool { kind == .package }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case target
        case position
        case appearance
        case endAction
        case repress
        case kind
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try? container.decodeIfPresent(String.self, forKey: .title)
        target = try container.decode(QuickTarget.self, forKey: .target)
        position = try? container.decodeIfPresent(Int.self, forKey: .position)
        appearance = (try? container.decodeIfPresent(QuickAppearance.self, forKey: .appearance))
            .flatMap { $0.isEmpty ? nil : $0 }
        // Khoan dung: giá trị lạ (bản mới hơn) thành `nil`, ô vẫn chạy theo mặc định.
        endAction = try? container.decodeIfPresent(EndAction.self, forKey: .endAction)
        repress = try? container.decodeIfPresent(QuickRepress.self, forKey: .repress)
        let kind = try? container.decodeIfPresent(QuickKind.self, forKey: .kind)
        self.kind = kind == .shortcut ? nil : kind
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encode(target, forKey: .target)
        try container.encodeIfPresent(position, forKey: .position)
        if let appearance, !appearance.isEmpty {
            try container.encode(appearance, forKey: .appearance)
        }
        try container.encodeIfPresent(endAction, forKey: .endAction)
        try container.encodeIfPresent(repress, forKey: .repress)
        if isPackage {
            try container.encode(QuickKind.package, forKey: .kind)
        }
    }
}

/// Cách bấm của một ô (Phuoc 2027-01-02: "Phân loại theo kiểu package và short cut"). Đây là cách bấm, không phải loại
/// nội dung: ô nào cũng đặt được hai kiểu.
public enum QuickKind: String, Sendable, Hashable, Codable, CaseIterable {
    /// Lối tắt: chỉ đổi lớp của ô, các lớp khác ở yên.
    case shortcut
    /// Gói: ô là toàn bộ màn hình. Lớp hình nào ô không dùng (Trang chiếu, Nền ghim, Clip, Lớp phủ) thì gỡ; nhạc theo
    /// gói, gói không có nhạc thì dừng nhạc đang phát.
    case package
}

/// Bấm lại một ô khi đích của nó đang lên (Phuoc 2027-01-02, giả định theo đề xuất, dễ đổi).
public enum QuickRepress: String, Sendable, Hashable, Codable, CaseIterable {
    /// Không làm gì (mặc định của ô Nền, Clip).
    case nothing
    /// Tắt lớp của ô (mặc định của ô Lớp phủ, Âm thanh).
    case off
    /// Phát lại từ đầu.
    case restart

    /// Cách bấm lại khi ô không đặt riêng, giữ đúng cách chạy trước khi có trường này. Ô Gói: Giữ.
    public static func `default`(for target: QuickTarget, kind: QuickKind? = nil) -> QuickRepress {
        if kind == .package {
            return .nothing
        }
        switch target {
        case .media(_, .audio), .media(_, .overlay): return .off
        default: return .nothing
        }
    }
}

/// Hình riêng của một ô Bảng bấm nhanh (Phuoc 2027-01-01 "gắn icon, màu hoặc hình custom cho ô để dễ nhận diện").
/// Ảnh thắng màu; biểu tượng vẽ trên màu (hay trên hình của đích khi không có màu). Giải mã khoan dung: từng trường
/// sai dạng thành `nil`, không làm hỏng ô.
public struct QuickAppearance: Sendable, Hashable, Codable {
    /// Màu nền dạng `#RRGGBB`.
    public var color: String?
    /// Tên biểu tượng hệ thống (SF Symbols), chỉ chữ thường, số và dấu chấm.
    public var symbol: String?
    /// Ảnh trong thư viện media.
    public var image: MediaID?

    public init(color: String? = nil, symbol: String? = nil, image: MediaID? = nil) {
        self.color = color.flatMap(Self.validColor)
        self.symbol = symbol.flatMap(Self.validSymbol)
        self.image = image
    }

    public var isEmpty: Bool { color == nil && symbol == nil && image == nil }

    /// `#RRGGBB` (không phân biệt hoa thường, ghi ra chữ hoa); sai dạng: `nil`.
    public static func validColor(_ value: String) -> String? {
        let hex = value.hasPrefix("#") ? value.dropFirst() : Substring(value)
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + hex.uppercased()
    }

    /// Tên biểu tượng 1 đến 64 ký tự `a-z 0-9 .`, không mở đầu hay kết thúc bằng dấu chấm; sai dạng: `nil`.
    public static func validSymbol(_ value: String) -> String? {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789.")
        guard (1...64).contains(value.count), value.allSatisfy(allowed.contains), value.first != ".",
            value.last != "."
        else { return nil }
        return value
    }

    private enum CodingKeys: String, CodingKey {
        case color
        case symbol
        case image
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            color: try? container.decodeIfPresent(String.self, forKey: .color),
            symbol: try? container.decodeIfPresent(String.self, forKey: .symbol),
            image: try? container.decodeIfPresent(MediaID.self, forKey: .image))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(color, forKey: .color)
        try container.encodeIfPresent(symbol, forKey: .symbol)
        try container.encodeIfPresent(image, forKey: .image)
    }
}

/// Lớp đích của ô media: nền, lớp phủ, hoặc lớp Âm thanh.
public enum QuickMediaLayer: String, Sendable, Hashable, Codable, CaseIterable {
    case background
    case overlay
    case audio
}

/// Lớp đích của ô nguồn vào (T1.27).
public enum QuickInputLayer: String, Sendable, Hashable, Codable, CaseIterable {
    case zoom
    case background
    case overlay

    /// Lớp hình tương ứng.
    public var layer: LayerKind {
        switch self {
        case .zoom: return .zoom
        case .background: return .background
        case .overlay: return .overlay
        }
    }
}

/// Đích của một ô.
public enum QuickTarget: Sendable, Hashable, Codable {
    /// Media lên một lớp cố định.
    case media(MediaID, layer: QuickMediaLayer)
    /// Một trang của bộ trình chiếu hoặc bài hát.
    case slide(document: UUID, slideID: UUID)
    /// Bài hát hoặc bộ trình chiếu: lên trang đầu.
    case document(UUID)
    /// Thao tác nhanh (TD.4).
    case macro(UUID)
    /// Khối đếm ngược trên LED (TB.5) theo khe Đồng hồ 1...4: bấm là lên, bấm lại là gỡ. Bản cũ không biết kiểu ô
    /// này thì bỏ riêng ô đó khi đọc (giải mã khoan dung).
    case ledCountdown(slot: Int)
    /// Dải Zoom dưới LED (TB.6): bấm là lên, bấm lại là gỡ. Bản cũ bỏ riêng ô này khi đọc như ô đếm ngược.
    case zoomRibbon
    /// Nguồn vào lên một lớp (T1.27): bấm là lên, bấm lại là gỡ. JSON thiếu `layer` là lớp Zoom; `layer` lạ thì bỏ ô.
    /// Bản cũ bỏ riêng ô này khi đọc.
    case input(InputSourceID, layer: QuickInputLayer)

    private enum CodingKeys: String, CodingKey {
        case type
        case media
        case layer
        case document
        case slide
        case macro
        case slot
        case input
    }

    private enum Kind: String, Codable {
        case media
        case slide
        case document
        case macro
        case ledCountdown
        case zoomRibbon
        case input
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .media:
            let media = try container.decode(MediaID.self, forKey: .media)
            self = .media(media, layer: try container.decode(QuickMediaLayer.self, forKey: .layer))
        case .slide:
            let document = try container.decode(UUID.self, forKey: .document)
            self = .slide(document: document, slideID: try container.decode(UUID.self, forKey: .slide))
        case .document:
            self = .document(try container.decode(UUID.self, forKey: .document))
        case .macro:
            self = .macro(try container.decode(UUID.self, forKey: .macro))
        case .ledCountdown:
            let slot = try container.decode(Int.self, forKey: .slot)
            guard TimerState.slots.contains(slot) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .slot, in: container, debugDescription: "Khe Đồng hồ ngoài 1...4")
            }
            self = .ledCountdown(slot: slot)
        case .zoomRibbon:
            self = .zoomRibbon
        case .input:
            let input = try container.decode(InputSourceID.self, forKey: .input)
            self = .input(input, layer: try container.decodeIfPresent(QuickInputLayer.self, forKey: .layer) ?? .zoom)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .media(let media, let layer):
            try container.encode(Kind.media, forKey: .type)
            try container.encode(media, forKey: .media)
            try container.encode(layer, forKey: .layer)
        case .slide(let document, let slideID):
            try container.encode(Kind.slide, forKey: .type)
            try container.encode(document, forKey: .document)
            try container.encode(slideID, forKey: .slide)
        case .document(let document):
            try container.encode(Kind.document, forKey: .type)
            try container.encode(document, forKey: .document)
        case .macro(let macro):
            try container.encode(Kind.macro, forKey: .type)
            try container.encode(macro, forKey: .macro)
        case .ledCountdown(let slot):
            try container.encode(Kind.ledCountdown, forKey: .type)
            try container.encode(slot, forKey: .slot)
        case .zoomRibbon:
            try container.encode(Kind.zoomRibbon, forKey: .type)
        case .input(let input, let layer):
            try container.encode(Kind.input, forKey: .type)
            try container.encode(input, forKey: .input)
            try container.encode(layer, forKey: .layer)
        }
    }
}
