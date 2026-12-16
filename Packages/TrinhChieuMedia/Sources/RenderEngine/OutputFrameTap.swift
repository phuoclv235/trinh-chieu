import Metal
import QuartzCore

/// Nhận bản chụp khung của một đầu ra màn hình, cho Màn chắn giữ hình khi Hệ thống sập (TR.3 mục 1.3).
///
/// Đầu ra không gắn bộ nhận thì đường vẽ không đổi một lệnh nào. Có bộ nhận: mỗi nhịp vẽ chỉ thêm một lần đọc cờ
/// nguyên tử và một lần hỏi `shouldCapture`; nhịp có chụp thì dựng thêm khung đó một lần vào texture chụp.
public protocol OutputFrameTap: AnyObject, Sendable {
    /// Gọi trên luồng vẽ ở mỗi khung sắp present: phải rẻ, không chặn. `settled`: khung đứng yên (không hoà tan,
    /// không video); `busy`: lần chụp trước chưa giao xong (thường trả `false`).
    func shouldCapture(settled: Bool, busy: Bool, now: CFTimeInterval) -> Bool
    /// Gọi trên luồng hoàn tất của GPU: `texture` (`.shared`, BGRA 8 bit, đúng cỡ drawable) chứa khung vừa lên.
    /// Chép byte ra (`getBytes`) ở hàng đợi riêng rồi gọi `done`: trước `done` không có lần chụp nào khác (texture
    /// được dùng lại sau đó). Không chép trên luồng gọi: luồng hoàn tất của GPU không được chặn.
    func captured(_ texture: any MTLTexture, done: @escaping @Sendable () -> Void)
}
