/// Ô gõ số trang ở màn Trực tiếp (Phuoc 2026-12-23 "Cho bấm số rồi enter mới nhảy"): gõ số chỉ hiện ô "Tới trang",
/// `↩` mới đưa trang lên màn, `Esc` bỏ, `⌫` xoá số cuối. Không gõ thêm quá ``idleTimeout`` giây thì ô tự bỏ, để một
/// phím số lỡ tay không chờ sẵn cho lần `↩` sau. Kiểu thuần, không đồng hồ: bên gọi đưa giờ đơn điệu (giây).
public struct SlideNumberEntry: Sendable, Equatable {
    /// Số chữ số tối đa (trang 999). Gõ thêm thì bỏ chữ số đầu, như ô số của bộ điều khiển.
    public static let maxDigits = 3
    /// Giây không gõ thì ô tự bỏ.
    public static let idleTimeout: Double = 4

    /// Kết quả khi bấm `↩`.
    public enum Commit: Sendable, Equatable {
        /// Lên trang ở chỉ số này (0 là trang đầu).
        case go(index: Int)
        /// Số gõ vượt số trang của chuỗi đang xem.
        case outOfRange(number: Int)
        /// Ô đang trống: `↩` không thuộc ô này.
        case empty
    }

    public private(set) var digits: String = ""
    public private(set) var lastInput: Double?

    public init() {}

    /// Ô đang hiện (đã gõ ít nhất một số).
    public var isActive: Bool { !digits.isEmpty }

    /// Số trang đang gõ (đếm từ 1).
    public var number: Int? { Int(digits) }

    /// Ô đã quá hạn chờ ở thời điểm `time`.
    public func isExpired(at time: Double) -> Bool {
        guard isActive, let lastInput else { return false }
        return time - lastInput >= Self.idleTimeout
    }

    /// Gõ một chữ số. Số 0 đứng đầu bị bỏ (không có trang 0). Trả `true` khi ô nhận phím.
    @discardableResult
    public mutating func type(_ digit: Int, at time: Double) -> Bool {
        guard (0...9).contains(digit) else { return false }
        if isExpired(at: time) { clear() }
        if digits.isEmpty, digit == 0 { return false }
        if digits.count >= Self.maxDigits { digits.removeFirst() }
        digits.append(Character(String(digit)))
        lastInput = time
        return true
    }

    /// Xoá chữ số cuối; hết số thì ô đóng.
    public mutating func deleteLast(at time: Double) {
        guard isActive else { return }
        digits.removeLast()
        lastInput = digits.isEmpty ? nil : time
    }

    /// Bỏ ô.
    public mutating func clear() {
        digits = ""
        lastInput = nil
    }

    /// Bấm `↩` với chuỗi đang xem có `slideCount` trang. Ô luôn đóng sau khi bấm.
    public mutating func commit(slideCount: Int, at time: Double) -> Commit {
        defer { clear() }
        guard !isExpired(at: time), let number else { return .empty }
        guard number >= 1, number <= slideCount else { return .outOfRange(number: number) }
        return .go(index: number - 1)
    }
}
