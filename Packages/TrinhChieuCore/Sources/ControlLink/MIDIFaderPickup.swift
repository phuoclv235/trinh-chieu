import CoreModel
import Foundation

/// Bắt kịp mềm cho một cần gạt MIDI (TL.13 mục 5): cần vật lý chỉ điều khiển mức khi đã đi qua mức hiện tại (sai
/// lệch tối đa ``tolerance``/127), để vừa chạm cần thì đèn không nhảy. Mức đổi từ nơi khác (thanh trên màn hình, khôi
/// phục sổ, lệnh khác) thì gọi ``externalChange()``: cần phải bắt kịp lại.
public struct MIDIFaderPickup: Sendable, Hashable {
    public static let tolerance = 3

    public private(set) var isCaught = false
    private var lastValue: Int?

    public init() {}

    /// Giá trị CC mới (0...127) khi mức đang là `current` (0...1). Trả mức mới (0...1) khi cần đang điều khiển, `nil`
    /// khi cần chưa bắt kịp (bỏ qua tin này).
    public mutating func receive(value: UInt8, current: Double) -> Double? {
        let value = Int(min(value, 127))
        let target = Int((min(max(current.isFinite ? current : 0, 0), 1) * 127).rounded())
        defer { lastValue = value }
        if !isCaught {
            let near = abs(value - target) <= Self.tolerance
            // Đi ngang qua mức giữa hai tin liền nhau cũng tính là bắt kịp.
            let crossed = lastValue.map { ($0 - target) * (value - target) < 0 } ?? false
            guard near || crossed else { return nil }
            isCaught = true
        }
        return Double(value) / 127
    }

    /// Mức vừa đổi từ nơi khác: cần phải bắt kịp lại.
    public mutating func externalChange() {
        isCaught = false
    }

    /// Bàn MIDI vừa cắm lại: chưa biết cần đang ở đâu.
    public mutating func reset() {
        isCaught = false
        lastValue = nil
    }
}
