import Foundation

/// Câu chữ của phòng phụ (TM.18): Kiểm tra trước buổi nhóm, cảnh báo mất liên lạc, nhật ký buổi nhóm.
extension NodeHostText {
    /// Mất quá chừng này giây thì nhắc phương án Zoom dự phòng (Hệ thống không tự chuyển).
    public static let remoteLostHintAfter = 60

    /// "Phòng phụ Hà Đông mất liên lạc 12 giây, đang tự nối lại."
    public static func remoteLost(name: String, seconds: Int) -> String {
        let value = max(seconds, 0)
        let text = "Phòng phụ \(name) mất liên lạc \(span(value)), đang tự nối lại."
        return value > remoteLostHintAfter
            ? text + " Nhắn người phụ trách chuyển sang Zoom dự phòng." : text
    }

    /// `12 giây`, `4 phút`, `4 phút 5 giây`, `1 giờ 2 phút`.
    public static func span(_ seconds: Int) -> String {
        let value = max(seconds, 0)
        switch value {
        case ..<60:
            return "\(value) giây"
        case ..<3_600:
            return value % 60 == 0 ? "\(value / 60) phút" : "\(value / 60) phút \(value % 60) giây"
        default:
            let minutes = value % 3_600 / 60
            return minutes == 0 ? "\(value / 3_600) giờ" : "\(value / 3_600) giờ \(minutes) phút"
        }
    }

    // MARK: - Kiểm tra trước buổi nhóm

    public static func readinessLevel(_ level: NodeReadinessFinding.Level) -> String {
        switch level {
        case .ok: "Đạt"
        case .note: "Lưu ý"
        case .error: "Lỗi"
        }
    }

    public static func readinessTitle(_ check: NodeReadinessFinding.Check) -> String {
        switch check {
        case .connection: "Đang nối"
        case .version: "Bản ứng dụng"
        case .clock: "Đồng hồ"
        case .link: "Đường truyền"
        case .media: "Media của chương trình"
        case .fonts: "Phông chữ"
        case .programAudio: "Tiếng chương trình"
        case .picture: "Hình"
        case .playout: "Độ trễ phát"
        case .displays: "Màn của máy con"
        case .awake: "Chống ngủ"
        }
    }

    /// Kết quả kèm cách sửa. Khoá lạ thì "Chưa có số liệu".
    public static func readinessDetail(_ finding: NodeReadinessFinding) -> String {
        func value(_ index: Int) -> String {
            finding.values.indices.contains(index) ? finding.values[index] : "—"
        }
        switch (finding.check, finding.detailKey) {
        case (.connection, "ok"): return "Máy con đang nối."
        case (.connection, "offline"):
            return "Máy con chưa nối. Mở Hệ thống trên máy con và kiểm tra VPN ở hai đầu."
        case (.version, "ok"): return "Cùng bản với máy chủ."
        case (.version, "app"): return "Khác bản với máy chủ nhưng vẫn dùng được. Nên cập nhật sau buổi nhóm."
        case (.version, "protocol"):
            return "Khác bản quá xa, máy con không đọc được cảnh. Cập nhật Hệ thống trên máy con."
        case (.clock, "ok"): return "Đồng hồ khớp, sai số \(value(0)) ms."
        case (.clock, "settling"): return "Hệ thống đang đo đồng hồ. Chờ 20 giây rồi kiểm lại."
        case (.clock, "samples"): return "Hệ thống chưa đo được đồng hồ. Kiểm tra VPN rồi mở lại máy con."
        case (.clock, "uncertain"):
            return "Sai số đồng hồ \(value(0)) ms: hình và tiếng có thể lệch nhẹ. Dùng dây mạng thay Wi-Fi nếu được."
        case (.link, "ok"): return "Đường tốt, khứ hồi \(value(0)) ms, dao động \(value(1)) ms."
        case (.link, "lost"): return "Mất liên lạc trong lúc thử. Kiểm tra mạng và VPN của phòng phụ."
        case (.link, "roundTrip"): return "Đường chậm, khứ hồi \(value(0)) ms. Tắt bớt máy đang dùng mạng ở phòng phụ."
        case (.link, "jitter"): return "Đường không đều, dao động \(value(0)) ms. Dùng dây mạng thay Wi-Fi nếu được."
        case (.link, "loss"): return "Đường có \(value(0)) lượt mất gần đây. Dùng dây mạng thay Wi-Fi nếu được."
        case (.media, "ok"): return "Đủ media."
        case (.media, "missing"):
            return "Thiếu \(value(0)) tệp của chương trình. Dọn ổ của máy con, hay thay tệp hỏng trên máy chủ."
        case (.media, "stuck"): return "\(value(0)) tệp ngoài chương trình không chép được (ổ đầy hay tệp hỏng)."
        case (.media, "copying"):
            let size = Int(value(1)).map { ", " + bytes($0) } ?? ""
            let left = Int(value(2)).map { ", khoảng \(span($0)) nữa" } ?? ""
            return "Đang chép, còn \(value(0)) tệp\(size)\(left). Chờ chép xong trước giờ nhóm."
        case (.fonts, "ok"): return "Đủ phông."
        case (.fonts, "missing"):
            return "Thiếu phông \(finding.values.joined(separator: ", ")). Cài phông trên máy con."
        case (.programAudio, "ok"): return "Phòng phụ đang nhận tiếng chương trình."
        case (.programAudio, "switchOff"): return "Đang tắt gửi tiếng chương trình. Bật nếu phòng phụ cần nghe."
        case (.programAudio, "notSelected"):
            return "Máy con không đặt nhận tiếng chương trình. Chọn lại nếu phòng phụ cần nghe."
        case (.programAudio, "hostDevice"): return "Hệ thống không thấy thiết bị tiếng ở máy chủ. Cắm lại dây tiếng."
        case (.programAudio, "nodeDevice"): return "Máy con không có thiết bị ra tiếng. Kiểm tra loa của phòng phụ."
        case (.programAudio, "noStream"): return "Máy con không nhận được tiếng. Tắt rồi bật lại việc gửi tiếng."
        case (.programAudio, "hostSilent"): return "Nguồn tiếng im suốt lúc thử. Kiểm tra bus gửi trên bàn trộn."
        case (.programAudio, "underruns"):
            return "Tiếng bị hụt \(value(0)) lần trong một phút qua. Tăng độ trễ phát nếu còn lặp lại."
        case (.picture, "ok"): return "Hình \(value(0))p."
        case (.picture, "noVideo"): return "Cảnh đang chiếu không có camera hay Zoom."
        case (.picture, "low"): return "Hình chỉ \(value(0))p vì đường yếu. Tắt bớt máy đang dùng mạng ở phòng phụ."
        case (.picture, "undecodable"):
            return "Máy con chưa hiện được \(value(0)) nguồn hình. Mở lại Hệ thống trên máy con."
        case (.playout, "ok"): return "Độ trễ phát \(value(0)) ms."
        case (.playout, "low"):
            return "Độ trễ phát chỉnh tay \(value(0)) ms, thấp hơn mức đề nghị \(value(1)) ms. Chuyển về tự chỉnh."
        case (.displays, "ok"): return "Đủ \(value(0)) màn."
        case (.displays, "unassigned"): return "Chưa gán vai cho màn nào của máy con."
        case (.displays, "missing"): return "Máy con thấy \(value(0)) trên \(value(1)) màn đã gán. Cắm lại dây hình."
        case (.displays, "slow"): return "Màn chạy \(value(0)) Hz, hình có thể giật. Chọn 60 Hz trong cài đặt macOS."
        case (.awake, "ok"): return "Máy con không tự ngủ."
        case (.awake, "sleeps"):
            return "Máy con có thể tự ngủ giữa buổi. Tắt chế độ ngủ trong cài đặt macOS của máy đó."
        default: return "Chưa có số liệu. Cập nhật Hệ thống trên máy con nếu nó đang ở bản cũ."
        }
    }
}
