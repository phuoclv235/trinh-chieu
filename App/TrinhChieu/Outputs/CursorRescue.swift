import CoreGraphics

/// Tìm chỗ đưa con trỏ về khi đổi màn làm nó rơi vào một màn đầu ra. Thuần, không đụng AppKit.
///
/// Tắt màn LED thì macOS lấy lại kiểu xếp màn đã lưu và có thể chọn màn nhắc làm màn chính: con trỏ nhảy sang đó, nằm
/// dưới cửa sổ đầu ra và bị ẩn, người trực thấy như chuột và cả máy bị đơ (23/12).
enum CursorRescue {
    /// - Parameters:
    ///   - cursor: vị trí con trỏ, toạ độ chung của macOS (gốc dưới trái).
    ///   - outputs: khung các màn đang bị cửa sổ đầu ra phủ kín.
    ///   - control: vùng cửa sổ điều khiển đang thấy được; `nil` khi chưa biết.
    /// - Returns: chỗ cần đưa con trỏ tới; `nil` khi con trỏ không bị kẹt hoặc không có chỗ an toàn.
    static func destination(cursor: CGPoint, outputs: [CGRect], control: CGRect?) -> CGPoint? {
        guard let control, !control.isEmpty, outputs.contains(where: { $0.contains(cursor) }) else { return nil }
        let target = CGPoint(x: control.midX, y: control.midY)
        guard !outputs.contains(where: { $0.contains(target) }) else { return nil }
        return target
    }

    /// Đổi sang toạ độ Quartz (gốc trên trái của màn chính), `primaryHeight` là chiều cao màn chính.
    static func quartzPoint(_ point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }
}
