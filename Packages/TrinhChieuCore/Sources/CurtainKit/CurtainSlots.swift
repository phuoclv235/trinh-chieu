/// Chọn ngăn để ghi khung (bên Hệ thống), hai ngăn cho mỗi đầu ra, không khoá, không đầu mục trong vùng nhớ.
///
/// - Không bao giờ ghi vào ngăn được công bố sau cùng: Hệ thống chết giữa lúc ghi thì ngăn đó còn nguyên.
/// - Không ghi lại ngăn của một khung mà Màn chắn chưa báo `copied`: bên đọc không bao giờ chép ngăn đang bị ghi.
///   `nextSlot()` trả `nil` khi đó; bên gọi bỏ lần chụp này (như `busy` của `CurtainCapturePacer`).
///
/// Chỉ một luồng dùng một giá trị (hàng đợi chụp của đầu ra đó).
public struct CurtainSlots: Sendable {
    /// Ngăn được công bố sau cùng.
    public private(set) var published: Int?
    /// Số thứ tự của khung công bố sau cùng (bắt đầu từ 1).
    public private(set) var sequence: UInt64 = 0
    /// Màn chắn đã chép xong mọi khung tới số này.
    public private(set) var copiedThrough: UInt64 = 0
    /// Số thứ tự khung sau cùng nằm ở mỗi ngăn (0: chưa từng ghi).
    private var slotSequence = [UInt64](repeating: 0, count: CurtainProtocol.slotCount)

    public init() {}

    /// Ngăn được ghi bây giờ; `nil` khi ngăn còn lại có thể đang được Màn chắn chép.
    public func nextSlot() -> Int? {
        let slot = published.map { ($0 + 1) % CurtainProtocol.slotCount } ?? 0
        let held = slotSequence[slot]
        return held == 0 || held <= copiedThrough ? slot : nil
    }

    /// Ghi xong `slot`: công bố nó và trả số thứ tự để gửi trong tin `frame`. `nil` khi `slot` không phải ngăn mà
    /// `nextSlot()` cho phép (bên gọi lỗi): không công bố gì.
    public mutating func publish(_ slot: Int) -> UInt64? {
        guard nextSlot() == slot else { return nil }
        sequence += 1
        slotSequence[slot] = sequence
        published = slot
        return sequence
    }

    /// Màn chắn báo `copied(sequence)`. Số lớn hơn khung đã công bố (tin lạ) bị bỏ.
    public mutating func markCopied(through value: UInt64) {
        guard value <= sequence else { return }
        copiedThrough = max(copiedThrough, value)
    }

    /// Màn chắn mới nối vào (vùng nhớ mới): bắt đầu lại.
    public mutating func reset() {
        self = CurtainSlots()
    }
}
