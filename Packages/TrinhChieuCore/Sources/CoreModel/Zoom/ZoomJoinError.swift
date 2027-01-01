import Foundation

/// Lời báo cho các mã lỗi vào phòng của Zoom Meeting SDK mà Cầu nối gửi qua dạng `sdk` (Phuoc gặp lỗi 63 ngày 1/1/2027,
/// lời báo cũ chỉ có số và bảo "Thử nối lại" dù nối lại không giúp gì).
///
/// Mã lấy từ `ZoomSDKMeetingError` trong `ZoomSDKErrors.h` (SDK macOS 7.2.6). Chỉ đọc mã từ 35 trở lên: Cầu nối gửi cả mã
/// `ZoomSDKError` (0…34, lỗi gọi hàm) lẫn mã `ZoomSDKMeetingError` dưới cùng dạng `sdk`, hai bảng trùng số ở khoảng dưới 35
/// nên không đoán. Mã 1000+ là lỗi xác thực SDK (`1000 + ZoomSDKAuthError`), 2000+ là lỗi khởi tạo SDK.
public enum ZoomJoinError {
    /// Lời báo riêng cho `code`; `nil` khi không có lời riêng (dùng lời chung có số).
    public static func message(for code: Int) -> String? {
        let sentences: [String]
        switch code {
        case 50:
            sentences = [
                UIText.t("Zoom không ghi được tệp cài đặt trên máy này."),
                UIText.t("Thoát hẳn Hệ thống rồi mở lại."),
            ]
        case 60:
            sentences = [
                UIText.t("Phòng này chỉ cho người trong tổ chức của chủ phòng."),
                UIText.t("Đăng nhập Zoom ở Phòng Zoom bằng tài khoản thuộc tổ chức đó."),
            ]
        case 61:
            sentences = [
                UIText.t("Chủ phòng đã mời Oneway Studio ra khỏi phòng."),
                UIText.t("Nhờ chủ phòng cho vào lại rồi bấm Vào."),
            ]
        case 62:
            sentences = [
                UIText.t("Chủ phòng không cho người ngoài tài khoản vào."),
                UIText.t("Đăng nhập Zoom ở Phòng Zoom bằng tài khoản cùng tổ chức."),
                UIText.t("Hoặc nhờ chủ phòng bỏ giới hạn này."),
            ]
        case 63:
            sentences = [
                UIText.t("Phòng này thuộc một tài khoản Zoom khác."),
                UIText.t("Ứng dụng Zoom của Hệ thống chưa được Zoom công bố,"),
                UIText.t("nên chỉ vào được phòng do chính tài khoản đã tạo Client ID mở."),
                UIText.t("Mở phòng bằng tài khoản đó rồi vào lại; nối lại không giúp gì."),
            ]
        case 64:
            sentences = [
                UIText.t("Quản trị tài khoản Zoom của chủ phòng đã chặn ứng dụng Zoom của Hệ thống."),
                UIText.t("Nhờ quản trị bỏ chặn, hoặc mở phòng bằng tài khoản đã tạo Client ID."),
            ]
        case 82:
            sentences = [
                UIText.t("Phòng riêng tư: phải đăng nhập đúng tài khoản Zoom của người tổ chức."),
                UIText.t("Đăng nhập Zoom ở Phòng Zoom rồi vào lại."),
            ]
        case 88, 89:
            sentences = [
                UIText.t("Tên phòng riêng cần xác nhận thêm."),
                UIText.t("Dùng số phòng Zoom (9 đến 11 chữ số) thay cho tên đường dẫn."),
            ]
        case 500, 503, 505, 506:
            sentences = [
                UIText.t("Zoom không nhận mã cấp quyền của tài khoản."),
                UIText.t("Đăng xuất rồi đăng nhập Zoom lại ở Phòng Zoom."),
            ]
        case 501:
            sentences = [
                UIText.t("Tài khoản Zoom đã đăng nhập phải đang có mặt trong phòng."),
                UIText.t("Vào phòng bằng tài khoản đó trước rồi thử lại."),
            ]
        case 502:
            sentences = [
                UIText.t("Tài khoản Zoom đăng nhập ở Phòng Zoom khác tài khoản cấp mã."),
                UIText.t("Đăng xuất rồi đăng nhập Zoom lại ở Phòng Zoom."),
            ]
        case 504:
            sentences = [
                UIText.t("Phòng không cho vào khi chưa đăng nhập."),
                UIText.t("Đăng nhập Zoom ở Phòng Zoom rồi vào lại."),
            ]
        case 1143:
            sentences = [
                UIText.t("Email tài khoản Zoom đã đăng nhập không khớp với người được mời."),
                UIText.t("Đăng nhập đúng tài khoản rồi vào lại."),
            ]
        default:
            return nil
        }
        return (sentences + [UIText.s("(lỗi %@)", "\(code)")]).joined(separator: " ")
    }
}
