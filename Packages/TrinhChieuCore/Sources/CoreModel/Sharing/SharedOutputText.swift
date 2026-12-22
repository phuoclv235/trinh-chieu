/// Câu chữ của Chia sẻ hình (TX.1) dùng chung cho Cài đặt, cảnh báo, Kiểm tra trước buổi nhóm và bảng lệnh.
/// Để ở lõi để test được trên Linux; giao diện xưng "Hệ thống" và "bạn".
public enum SharedOutputText {
    public static let sectionTitle = "Chia sẻ hình"
    public static let toggleTitle = "Chia sẻ hình sang app khác (Syphon)"
    public static let toggleHint =
        "OBS, Resolume, Millumin trên máy này nhận được hình mà không cần mã hoá. Chưa app nào nhận thì Hệ thống không vẽ."

    public static func fillName(_ fill: SharedOutputFill) -> String {
        switch fill {
        case .asOutput: return "Như màn chiếu"
        case .noBackground: return "Bỏ nền"
        case .textAndOverlays: return "Chỉ chữ và lớp phủ"
        }
    }

    public static func fillHint(_ fill: SharedOutputFill) -> String {
        switch fill {
        case .asOutput: return "Gửi đủ hình như đầu ra, nền đục."
        case .noBackground: return "Bỏ ảnh, video nền; giữ Zoom, clip, chữ. Phần nền trong suốt."
        case .textAndOverlays: return "Chỉ lời, câu Kinh Thánh, lớp phủ, thông báo. Đè lên camera trong OBS."
        }
    }

    public static func targetName(_ target: OutputTarget) -> String {
        switch target {
        case .program: return "Màn LED"
        case .broadcast: return "Hình gửi Zoom"
        case .stage: return "Màn hình nhắc"
        }
    }

    public static func sizeName(_ size: SharedOutputSettings.Size) -> String {
        switch size {
        case .hd1080: return "1080p"
        case .uhd2160: return "4K"
        case .sameAsOutput: return "Bằng khung vẽ"
        }
    }

    /// Đèn trạng thái của một Hình chia sẻ.
    public static func clientsStatus(_ clients: Int) -> String {
        switch clients {
        case ..<1: return "Chưa app nào nhận"
        case 1: return "1 app đang nhận"
        default: return "\(clients) app đang nhận"
        }
    }

    public static func governorNotice(_ tier: SharedOutputTier) -> String? {
        switch tier {
        case .full: return nil
        case .reduced: return "Hệ thống giảm nhịp hình chia sẻ để giữ màn LED"
        case .paused: return "Tạm dừng chia sẻ hình để giữ màn LED. App nhận giữ khung cuối"
        }
    }

    public static let startFailed = "Không mở được chia sẻ hình. Hệ thống thử lại sau ít phút, các đầu ra khác vẫn chạy"
    public static let paletteOn = "Bật chia sẻ hình (Syphon)"
    public static let paletteOff = "Tắt chia sẻ hình (Syphon)"
}
