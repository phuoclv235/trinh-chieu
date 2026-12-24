import CoreModel
import Foundation

/// Câu chữ của phòng phụ (TM.18): Kiểm tra trước buổi nhóm, cảnh báo mất liên lạc, nhật ký buổi nhóm.
extension NodeHostText {
    /// Mất quá chừng này giây thì nhắc phương án Zoom dự phòng (Hệ thống không tự chuyển).
    public static let remoteLostHintAfter = 60

    /// "Phòng phụ Hà Đông mất liên lạc 12 giây, đang tự nối lại."
    public static func remoteLost(name: String, seconds: Int) -> String {
        let value = max(seconds, 0)
        let text = UIText.s("Phòng phụ %@ mất liên lạc %@, đang tự nối lại.", "\(name)", "\(span(value))")
        return value > remoteLostHintAfter
            ? text + UIText.t(" Nhắn người phụ trách chuyển sang Zoom dự phòng.") : text
    }

    /// `12 giây`, `4 phút`, `4 phút 5 giây`, `1 giờ 2 phút`.
    public static func span(_ seconds: Int) -> String {
        let value = max(seconds, 0)
        switch value {
        case ..<60:
            return UIText.s("%@ giây", "\(value)")
        case ..<3_600:
            return value % 60 == 0
                ? UIText.s("%@ phút", "\(value / 60)") : UIText.s("%@ phút %@ giây", "\(value / 60)", "\(value % 60)")
        default:
            let minutes = value % 3_600 / 60
            return minutes == 0
                ? UIText.s("%@ giờ", "\(value / 3_600)") : UIText.s("%@ giờ %@ phút", "\(value / 3_600)", "\(minutes)")
        }
    }

    // MARK: - Kiểm tra trước buổi nhóm

    public static func readinessLevel(_ level: NodeReadinessFinding.Level) -> String {
        switch level {
        case .ok: UIText.t("Đạt")
        case .note: UIText.t("Lưu ý")
        case .error: UIText.t("Lỗi")
        }
    }

    public static func readinessTitle(_ check: NodeReadinessFinding.Check) -> String {
        switch check {
        case .connection: UIText.t("Đang nối")
        case .version: UIText.t("Bản ứng dụng")
        case .clock: UIText.t("Đồng hồ")
        case .link: UIText.t("Đường truyền")
        case .media: UIText.t("Media hôm nay")
        case .fonts: UIText.t("Phông chữ")
        case .programAudio: UIText.t("Tiếng chương trình")
        case .picture: UIText.t("Hình")
        case .playout: UIText.t("Độ trễ phát")
        case .displays: UIText.t("Màn của máy con")
        case .awake: UIText.t("Chống ngủ")
        }
    }

    /// Kết quả kèm cách sửa. Khoá lạ thì "Chưa có số liệu".
    public static func readinessDetail(_ finding: NodeReadinessFinding) -> String {
        func value(_ index: Int) -> String {
            finding.values.indices.contains(index) ? finding.values[index] : "—"
        }
        switch (finding.check, finding.detailKey) {
        case (.connection, "ok"):
            return (finding.values.first.map { $0.isEmpty ? "" : $0 + " · " } ?? "") + UIText.t("đường xa")
        case (.connection, "offline"):
            return UIText.t("Máy con chưa nối. Mở Hệ thống trên máy con và kiểm tra VPN ở hai đầu.")
        case (.version, "ok"):
            return finding.values.first.map { UIText.s("Cùng bản %@", "\($0)") } ?? UIText.t("Cùng bản với máy chủ")
        case (.version, "app"): return UIText.t("Khác bản với máy chủ nhưng vẫn dùng được. Nên cập nhật sau buổi nhóm.")
        case (.version, "protocol"):
            return UIText.t("Khác bản quá xa, máy con không đọc được cảnh. Cập nhật Hệ thống trên máy con.")
        case (.clock, "ok"): return UIText.s("%@ mẫu · sai số %@ ms", "\(value(1))", "\(value(0))")
        case (.clock, "settling"): return UIText.t("Hệ thống đang đo đồng hồ. Chờ 20 giây rồi kiểm lại.")
        case (.clock, "samples"): return UIText.t("Hệ thống chưa đo được đồng hồ. Kiểm tra VPN rồi mở lại máy con.")
        case (.clock, "uncertain"):
            return UIText.s(
                "Sai số đồng hồ %@ ms: hình và tiếng có thể lệch nhẹ. Dùng dây mạng thay Wi-Fi nếu được.", "\(value(0))"
            )
        case (.link, "ok"): return linkNumbers(finding.values)
        case (.link, "lost"): return UIText.t("Mất liên lạc trong lúc thử. Kiểm tra mạng và VPN của phòng phụ.")
        case (.link, "roundTrip"):
            return linkNumbers(finding.values) + UIText.t(". Đường chậm: tắt bớt máy đang dùng mạng ở phòng phụ")
        case (.link, "jitter"):
            return linkNumbers(finding.values) + UIText.t(". Đường không đều: dùng dây mạng thay Wi-Fi nếu được")
        case (.link, "loss"):
            return linkNumbers(finding.values)
                + UIText.t(". Vẫn dùng được; Hệ thống tự tăng độ trễ phát nếu cần")
        case (.media, "ok"): return UIText.t("Đủ media")
        case (.media, "missing"):
            return UIText.s(
                "Thiếu %@ tệp của chương trình. Dọn ổ của máy con, hay thay tệp hỏng trên máy chủ.", "\(value(0))")
        case (.media, "stuck"):
            return UIText.s("%@ tệp ngoài chương trình không chép được (ổ đầy hay tệp hỏng).", "\(value(0))")
        case (.media, "copying"):
            let left =
                Int(value(2)).map { " · " + roughly($0) } ?? Int(value(1)).map { UIText.t(" · còn ") + bytes($0) } ?? ""
            return UIText.s("Còn đang chép %@ tệp%@", "\(value(0))", "\(left)")
        case (.fonts, "ok"):
            return finding.values.first.map { UIText.s("Đủ %@ phông", "\($0)") } ?? UIText.t("Đủ phông")
        case (.fonts, "missing"):
            return UIText.s("Thiếu phông %@. Cài phông trên máy con.", finding.values.joined(separator: ", "))
        case (.programAudio, "ok"): return UIText.t("Phòng phụ đang nhận tiếng chương trình")
        case (.programAudio, "switchOffSelected"):
            return UIText.t("Máy con đặt Tiếng chương trình nhưng công tắc Gửi tiếng chương trình đang tắt")
        case (.programAudio, "switchOff"):
            return UIText.t("Đang tắt gửi tiếng chương trình. Bật nếu phòng phụ cần nghe.")
        case (.programAudio, "notSelected"):
            return UIText.t("Máy con không đặt nhận tiếng chương trình. Chọn lại nếu phòng phụ cần nghe.")
        case (.programAudio, "hostDevice"):
            return UIText.t("Hệ thống không thấy thiết bị tiếng ở máy chủ. Cắm lại dây tiếng.")
        case (.programAudio, "nodeDevice"):
            return UIText.t("Máy con không có thiết bị ra tiếng. Kiểm tra loa của phòng phụ.")
        case (.programAudio, "noStream"):
            return UIText.t("Máy con không nhận được tiếng. Tắt rồi bật lại việc gửi tiếng.")
        case (.programAudio, "hostSilent"):
            return UIText.t("Nguồn tiếng im suốt lúc thử. Kiểm tra bus gửi trên bàn trộn.")
        case (.programAudio, "underruns"):
            return UIText.s("Tiếng bị hụt %@ lần trong một phút qua. Tăng độ trễ phát nếu còn lặp lại.", "\(value(0))")
        case (.picture, "ok"):
            let names = finding.values.dropFirst().joined(separator: ", ")
            return names.isEmpty ? UIText.s("Đang nhận hình %@p", "\(value(0))") : "\(names) \(value(0))p"
        case (.picture, "noVideo"): return UIText.t("Cảnh đang chiếu không có camera hay Zoom")
        case (.picture, "low"):
            return UIText.s("Hình chỉ %@p vì đường yếu. Tắt bớt máy đang dùng mạng ở phòng phụ.", "\(value(0))")
        case (.picture, "undecodable"):
            return UIText.s("Máy con chưa hiện được %@ nguồn hình. Mở lại Hệ thống trên máy con.", "\(value(0))")
        case (.playout, "ok"):
            return (value(1) == "manual" ? UIText.t("Chỉnh tay") : UIText.t("Tự chỉnh")) + " · "
                + seconds(Int(value(0)) ?? 0)
        case (.playout, "low"):
            return UIText.s(
                "Chỉnh tay · %@, thấp hơn mức nên có %@. ", "\(seconds(Int(value(0)) ?? 0))",
                "\(seconds(Int(value(1)) ?? 0))")
                + UIText.t("Bấm Tự chỉnh ở Cài đặt › Máy con")
        case (.displays, "ok"):
            return UIText.s("%@ màn đã gán", "\(value(0))") + (finding.values.count > 1 ? ", \(value(1)) Hz" : "")
        case (.displays, "unassigned"): return UIText.t("Chưa gán vai cho màn nào của máy con.")
        case (.displays, "missing"):
            return UIText.s("Máy con thấy %@ trên %@ màn đã gán. Cắm lại dây hình.", "\(value(0))", "\(value(1))")
        case (.displays, "slow"):
            return UIText.s("Màn chạy %@ Hz, hình có thể giật. Chọn 60 Hz trong cài đặt macOS.", "\(value(0))")
        case (.awake, "ok"): return UIText.t("Máy con đang giữ máy thức")
        case (.awake, "sleeps"):
            return UIText.t("Máy con có thể tự ngủ giữa buổi. Tắt chế độ ngủ trong cài đặt macOS của máy đó.")
        default: return UIText.t("Chưa có số liệu. Cập nhật Hệ thống trên máy con nếu nó đang ở bản cũ.")
        }
    }

    /// "Thử 30 giây: khứ hồi 38 ms, dao động 6 ms, mất 1 lượt"; chưa thử thì không có phần đầu.
    private static func linkNumbers(_ values: [String]) -> String {
        func value(_ index: Int) -> String { values.indices.contains(index) ? values[index] : "—" }
        let lost = Int(value(2)).map { $0 > 0 ? UIText.s(", mất %@ lượt", "\($0)") : "" } ?? ""
        let start = values.count > 3 ? UIText.t("Thử 30 giây: khứ hồi") : UIText.t("Khứ hồi")
        return UIText.s("%@ %@ ms, dao động %@ ms%@", "\(start)", "\(value(0))", "\(value(1))", "\(lost)")
    }

    /// "khoảng 6 phút", "dưới 1 phút".
    static func roughly(_ seconds: Int) -> String {
        seconds < 60
            ? UIText.t("dưới 1 phút") : UIText.s("khoảng %@", "\(span(Int((Double(seconds) / 60).rounded(.up)) * 60))")
    }

    // MARK: - Mục "Phòng phụ" của Kiểm tra trước buổi nhóm (mẫu `preflight-remote`)

    public static let farRoomTitle = UIText.t("Phòng phụ")
    public static let probeButton = UIText.t("Thử phòng phụ")
    public static let probeRunning = UIText.t("Đang thử…")
    public static let probeHint =
        UIText.t(
            "Thử phòng phụ chạy 30 giây: hiện Ảnh thử và phát tiếng bíp ở phòng phụ để người phụ trách xác nhận thấy và nghe. "
        )
        + UIText.t("Không chạy được khi LIVE đang bật.")

    public static func readinessFix(_ fix: NodeReadinessFinding.Fix) -> String {
        switch fix {
        case .turnOnProgramAudio: UIText.t("Bật gửi tiếng")
        case .openNodeSettings: UIText.t("Mở Cài đặt")
        }
    }

    /// "**1 lỗi** · 2 lưu ý · thử lúc 8:52": phần đậm (rỗng khi không có Lỗi) và phần thường.
    public static func readinessSummary(
        _ findings: [NodeReadinessFinding], probedAt: Date?, timeZone: TimeZone = .current
    ) -> (lead: String, text: String) {
        let errors = findings.filter { $0.level == .error }.count
        let notes = findings.filter { $0.level == .note }.count
        var parts = notes > 0 ? [UIText.s("%@ lưu ý", "\(notes)")] : []
        if errors == 0, notes == 0 {
            parts.append(UIText.s("Đạt cả %@ dòng", "\(findings.count)"))
        }
        parts.append(
            probedAt.map { UIText.s("thử lúc %@", "\(shortTime($0, timeZone: timeZone))") } ?? UIText.t("chưa thử"))
        let text = parts.joined(separator: " · ")
        return errors > 0 ? (UIText.s("%@ lỗi", "\(errors)"), " · " + text) : ("", text)
    }
}
