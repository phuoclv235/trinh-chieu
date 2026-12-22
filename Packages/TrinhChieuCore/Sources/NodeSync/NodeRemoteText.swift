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
        case .media: "Media hôm nay"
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
        case (.connection, "ok"): return (finding.values.first.map { $0.isEmpty ? "" : $0 + " · " } ?? "") + "đường xa"
        case (.connection, "offline"):
            return "Máy con chưa nối. Mở Hệ thống trên máy con và kiểm tra VPN ở hai đầu."
        case (.version, "ok"): return finding.values.first.map { "Cùng bản \($0)" } ?? "Cùng bản với máy chủ"
        case (.version, "app"): return "Khác bản với máy chủ nhưng vẫn dùng được. Nên cập nhật sau buổi nhóm."
        case (.version, "protocol"):
            return "Khác bản quá xa, máy con không đọc được cảnh. Cập nhật Hệ thống trên máy con."
        case (.clock, "ok"): return "\(value(1)) mẫu · sai số \(value(0)) ms"
        case (.clock, "settling"): return "Hệ thống đang đo đồng hồ. Chờ 20 giây rồi kiểm lại."
        case (.clock, "samples"): return "Hệ thống chưa đo được đồng hồ. Kiểm tra VPN rồi mở lại máy con."
        case (.clock, "uncertain"):
            return "Sai số đồng hồ \(value(0)) ms: hình và tiếng có thể lệch nhẹ. Dùng dây mạng thay Wi-Fi nếu được."
        case (.link, "ok"): return linkNumbers(finding.values)
        case (.link, "lost"): return "Mất liên lạc trong lúc thử. Kiểm tra mạng và VPN của phòng phụ."
        case (.link, "roundTrip"):
            return linkNumbers(finding.values) + ". Đường chậm: tắt bớt máy đang dùng mạng ở phòng phụ"
        case (.link, "jitter"):
            return linkNumbers(finding.values) + ". Đường không đều: dùng dây mạng thay Wi-Fi nếu được"
        case (.link, "loss"):
            return linkNumbers(finding.values)
                + ". Vẫn dùng được; Hệ thống tự tăng độ trễ phát nếu cần"
        case (.media, "ok"): return "Đủ media"
        case (.media, "missing"):
            return "Thiếu \(value(0)) tệp của chương trình. Dọn ổ của máy con, hay thay tệp hỏng trên máy chủ."
        case (.media, "stuck"): return "\(value(0)) tệp ngoài chương trình không chép được (ổ đầy hay tệp hỏng)."
        case (.media, "copying"):
            let left = Int(value(2)).map { " · " + roughly($0) } ?? Int(value(1)).map { " · còn " + bytes($0) } ?? ""
            return "Còn đang chép \(value(0)) tệp\(left)"
        case (.fonts, "ok"): return finding.values.first.map { "Đủ \($0) phông" } ?? "Đủ phông"
        case (.fonts, "missing"):
            return "Thiếu phông \(finding.values.joined(separator: ", ")). Cài phông trên máy con."
        case (.programAudio, "ok"): return "Phòng phụ đang nhận tiếng chương trình"
        case (.programAudio, "switchOffSelected"):
            return "Máy con đặt Tiếng chương trình nhưng công tắc Gửi tiếng chương trình đang tắt"
        case (.programAudio, "switchOff"): return "Đang tắt gửi tiếng chương trình. Bật nếu phòng phụ cần nghe."
        case (.programAudio, "notSelected"):
            return "Máy con không đặt nhận tiếng chương trình. Chọn lại nếu phòng phụ cần nghe."
        case (.programAudio, "hostDevice"): return "Hệ thống không thấy thiết bị tiếng ở máy chủ. Cắm lại dây tiếng."
        case (.programAudio, "nodeDevice"): return "Máy con không có thiết bị ra tiếng. Kiểm tra loa của phòng phụ."
        case (.programAudio, "noStream"): return "Máy con không nhận được tiếng. Tắt rồi bật lại việc gửi tiếng."
        case (.programAudio, "hostSilent"): return "Nguồn tiếng im suốt lúc thử. Kiểm tra bus gửi trên bàn trộn."
        case (.programAudio, "underruns"):
            return "Tiếng bị hụt \(value(0)) lần trong một phút qua. Tăng độ trễ phát nếu còn lặp lại."
        case (.picture, "ok"):
            let names = finding.values.dropFirst().joined(separator: ", ")
            return names.isEmpty ? "Đang nhận hình \(value(0))p" : "\(names) \(value(0))p"
        case (.picture, "noVideo"): return "Cảnh đang chiếu không có camera hay Zoom"
        case (.picture, "low"): return "Hình chỉ \(value(0))p vì đường yếu. Tắt bớt máy đang dùng mạng ở phòng phụ."
        case (.picture, "undecodable"):
            return "Máy con chưa hiện được \(value(0)) nguồn hình. Mở lại Hệ thống trên máy con."
        case (.playout, "ok"):
            return (value(1) == "manual" ? "Chỉnh tay" : "Tự chỉnh") + " · " + seconds(Int(value(0)) ?? 0)
        case (.playout, "low"):
            return "Chỉnh tay · \(seconds(Int(value(0)) ?? 0)), thấp hơn mức nên có \(seconds(Int(value(1)) ?? 0)). "
                + "Bấm Tự chỉnh ở Cài đặt › Máy con"
        case (.displays, "ok"):
            return "\(value(0)) màn đã gán" + (finding.values.count > 1 ? ", \(value(1)) Hz" : "")
        case (.displays, "unassigned"): return "Chưa gán vai cho màn nào của máy con."
        case (.displays, "missing"): return "Máy con thấy \(value(0)) trên \(value(1)) màn đã gán. Cắm lại dây hình."
        case (.displays, "slow"): return "Màn chạy \(value(0)) Hz, hình có thể giật. Chọn 60 Hz trong cài đặt macOS."
        case (.awake, "ok"): return "Máy con đang giữ máy thức"
        case (.awake, "sleeps"):
            return "Máy con có thể tự ngủ giữa buổi. Tắt chế độ ngủ trong cài đặt macOS của máy đó."
        default: return "Chưa có số liệu. Cập nhật Hệ thống trên máy con nếu nó đang ở bản cũ."
        }
    }

    /// "Thử 30 giây: khứ hồi 38 ms, dao động 6 ms, mất 1 lượt"; chưa thử thì không có phần đầu.
    private static func linkNumbers(_ values: [String]) -> String {
        func value(_ index: Int) -> String { values.indices.contains(index) ? values[index] : "—" }
        let lost = Int(value(2)).map { $0 > 0 ? ", mất \($0) lượt" : "" } ?? ""
        let start = values.count > 3 ? "Thử 30 giây: khứ hồi" : "Khứ hồi"
        return "\(start) \(value(0)) ms, dao động \(value(1)) ms\(lost)"
    }

    /// "khoảng 6 phút", "dưới 1 phút".
    static func roughly(_ seconds: Int) -> String {
        seconds < 60 ? "dưới 1 phút" : "khoảng \(span(Int((Double(seconds) / 60).rounded(.up)) * 60))"
    }

    // MARK: - Mục "Phòng phụ" của Kiểm tra trước buổi nhóm (mẫu `preflight-remote`)

    public static let farRoomTitle = "Phòng phụ"
    public static let probeButton = "Thử phòng phụ"
    public static let probeRunning = "Đang thử…"
    public static let probeHint =
        "Thử phòng phụ chạy 30 giây: hiện Ảnh thử và phát tiếng bíp ở phòng phụ để người phụ trách xác nhận thấy và nghe. "
        + "Không chạy được khi LIVE đang bật."

    public static func readinessFix(_ fix: NodeReadinessFinding.Fix) -> String {
        switch fix {
        case .turnOnProgramAudio: "Bật gửi tiếng"
        case .openNodeSettings: "Mở Cài đặt"
        }
    }

    /// "**1 lỗi** · 2 lưu ý · thử lúc 8:52": phần đậm (rỗng khi không có Lỗi) và phần thường.
    public static func readinessSummary(
        _ findings: [NodeReadinessFinding], probedAt: Date?, timeZone: TimeZone = .current
    ) -> (lead: String, text: String) {
        let errors = findings.filter { $0.level == .error }.count
        let notes = findings.filter { $0.level == .note }.count
        var parts = notes > 0 ? ["\(notes) lưu ý"] : []
        if errors == 0, notes == 0 {
            parts.append("Đạt cả \(findings.count) dòng")
        }
        parts.append(probedAt.map { "thử lúc \(shortTime($0, timeZone: timeZone))" } ?? "chưa thử")
        let text = parts.joined(separator: " · ")
        return errors > 0 ? ("\(errors) lỗi", " · " + text) : ("", text)
    }
}
