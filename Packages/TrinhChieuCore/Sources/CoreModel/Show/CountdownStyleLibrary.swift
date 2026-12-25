import Foundation

/// Các Kiểu đếm ngược của máy này và kiểu của từng khe Đồng hồ (TB.5 PR 2): App lưu trong cài đặt máy và `.tccfg`,
/// chép vào ``ShowSettings/countdownStyles`` và ``ShowSettings/countdownSlotStyles`` mỗi lần đổi. Thuần, không I/O.
///
/// Luôn còn ít nhất một kiểu; ba kiểu dựng sẵn (Giữa màn, Góc, Dải dưới) sửa được nhưng không xoá được, để bảng Kiểu
/// lúc nào cũng có ba ô mẫu như bản đã duyệt.
public struct CountdownStyleLibrary: Sendable, Equatable, Codable {
    /// Số kiểu tối đa (kiểu tự thêm cộng ba kiểu dựng sẵn).
    public static let maxStyles = 24

    public private(set) var styles: [CountdownStyle]
    /// Khe Đồng hồ 1...4 → mã kiểu. Khe không có thì dùng kiểu đầu tiên.
    public private(set) var slotStyles: [Int: UUID]

    public init(styles: [CountdownStyle] = CountdownStyle.builtIns, slotStyles: [Int: UUID] = [:]) {
        self.styles = []
        self.slotStyles = [:]
        for style in styles where !self.styles.contains(where: { $0.id == style.id }) {
            self.styles.append(style)
        }
        ensureBuiltIns()
        for (slot, id) in slotStyles
        where TimerState.slots.contains(slot) && self.styles.contains(where: { $0.id == id }) {
            self.slotStyles[slot] = id
        }
    }

    /// Kiểu dựng sẵn (không xoá được).
    public static func isBuiltIn(_ id: UUID) -> Bool {
        CountdownStyle.builtIns.contains { $0.id == id }
    }

    /// Kiểu có mã `id`.
    public func style(_ id: UUID) -> CountdownStyle? {
        styles.first { $0.id == id }
    }

    /// Kiểu của khe `slot`: kiểu đã chọn, không có thì kiểu đầu tiên.
    public func style(forSlot slot: Int) -> CountdownStyle {
        slotStyles[slot].flatMap(style) ?? styles.first ?? .center
    }

    /// Thay kiểu cùng mã (chưa có thì thêm cuối, khi còn chỗ). Trả `false` khi đã đủ ``maxStyles``.
    @discardableResult
    public mutating func update(_ style: CountdownStyle) -> Bool {
        if let index = styles.firstIndex(where: { $0.id == style.id }) {
            styles[index] = style
            return true
        }
        guard styles.count < Self.maxStyles else { return false }
        styles.append(style)
        return true
    }

    /// Thêm bản sao của kiểu `id` với tên mới, mã mới. `nil` khi không có kiểu đó hoặc đã đủ.
    public mutating func duplicate(_ id: UUID, name: String, newID: UUID = UUID()) -> CountdownStyle? {
        guard var copy = style(id), styles.count < Self.maxStyles, style(newID) == nil else { return nil }
        copy.id = newID
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.name = trimmed.isEmpty ? copy.name : String(trimmed.prefix(40))
        styles.append(copy)
        return copy
    }

    /// Xoá kiểu tự thêm; khe đang dùng kiểu đó trở về kiểu đầu tiên. Trả `false` với kiểu dựng sẵn hay mã lạ.
    @discardableResult
    public mutating func remove(_ id: UUID) -> Bool {
        guard !Self.isBuiltIn(id), let index = styles.firstIndex(where: { $0.id == id }) else { return false }
        styles.remove(at: index)
        slotStyles = slotStyles.filter { $0.value != id }
        return true
    }

    /// Chọn kiểu cho khe. Mã lạ hay khe ngoài 1...4 thì bỏ qua.
    public mutating func setStyle(_ id: UUID, forSlot slot: Int) {
        guard TimerState.slots.contains(slot), style(id) != nil else { return }
        slotStyles[slot] = id
    }

    /// Chép vào thiết lập của lõi điều phối.
    public func apply(to settings: inout ShowSettings) {
        settings.countdownStyles = styles
        settings.countdownSlotStyles = slotStyles
    }

    private mutating func ensureBuiltIns() {
        for builtIn in CountdownStyle.builtIns where !styles.contains(where: { $0.id == builtIn.id }) {
            styles.append(builtIn)
        }
        // Ba kiểu dựng sẵn luôn đứng đầu theo thứ tự cố định (ô mẫu của bảng Kiểu).
        let order = CountdownStyle.builtIns.map(\.id)
        let fixed = order.compactMap { id in styles.first { $0.id == id } }
        styles = fixed + styles.filter { !order.contains($0.id) }
        if styles.count > Self.maxStyles {
            styles = Array(styles.prefix(Self.maxStyles))
        }
    }

    // MARK: - Mã hoá (khoan dung: một kiểu hỏng chỉ mất kiểu đó)

    private enum CodingKeys: String, CodingKey {
        case styles, slotStyles
    }

    private struct LossyStyle: Decodable {
        var value: CountdownStyle?

        init(from decoder: any Decoder) throws {
            value = try? CountdownStyle(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = ((try? container.decodeIfPresent([LossyStyle].self, forKey: .styles)) ?? nil) ?? []
        let slots = ((try? container.decodeIfPresent([String: UUID].self, forKey: .slotStyles)) ?? nil) ?? [:]
        var parsed: [Int: UUID] = [:]
        for (name, id) in slots {
            if let slot = Int(name) { parsed[slot] = id }
        }
        self.init(styles: raw.compactMap(\.value), slotStyles: parsed)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(styles, forKey: .styles)
        let raw = Dictionary(slotStyles.map { (String($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        try container.encode(raw, forKey: .slotStyles)
    }
}
