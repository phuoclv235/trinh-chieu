import CoreModel
import Foundation

/// Câu chữ của hộp "Lệnh thiết bị khi nhận quyền" (TM.11, mẫu `standby-steps-a`, `-empty`, `-add`, `-test`).
extension StandbyText {
    /// Kết quả một lần gửi thử.
    public enum StepResult: Sendable, Hashable {
        case sent(at: Date)
        case failed(DeviceSendFault)
    }

    /// Dòng dưới một lệnh sau khi gửi thử; `lead` in đậm, rỗng khi đã gửi.
    public struct StepMessage: Sendable, Hashable {
        public var isSent: Bool
        public var lead: String
        public var text: String
    }

    // MARK: - Một lệnh

    /// Tên lệnh: "Chọn đầu vào số 1 (mã 31)", "Gửi /scene/recall 12", "Đổi chương trình 2".
    public static func stepCommand(_ command: DeviceCommand) -> String {
        switch command {
        case .pjlink(.powerOn): return UIText.t("Bật")
        case .pjlink(.powerOff): return UIText.t("Tắt")
        case .pjlink(.shutter(let closed)): return closed ? UIText.t("Che hình") : UIText.t("Bỏ che")
        case .pjlink(.input(let input)):
            // PJLink lớp 1: 31 đến 39 là đầu vào số (thường là HDMI, DisplayPort).
            return (31...39).contains(input)
                ? UIText.s("Chọn đầu vào số %@ (mã %@)", "\(input - 30)", "\(input)")
                : UIText.s("Chọn đầu vào mã %@", "\(input)")
        case .osc:
            return UIText.t("Gửi ") + command.summary.replacingOccurrences(of: "OSC ", with: "", options: .anchored)
        case .midi(let message):
            switch message.kind {
            case .note: return UIText.s("Nốt %@", "\(message.number)")
            case .controlChange: return "CC \(message.number) = \(message.value)"
            case .programChange: return UIText.s("Đổi chương trình %@", "\(Int(message.number) + 1)")
            }
        case .grandMA2(let command): return command.text ?? UIText.t("Lệnh grandMA2")
        case .visca(let command): return command.summary
        }
    }

    /// "Bộ chuyển HDMI: Đổi chương trình 2"; `nil` là máy này không còn thiết bị đó.
    public static func stepTitle(_ command: DeviceCommand, device: String?) -> String {
        "\(device ?? UIText.t("Thiết bị đã gỡ")): \(stepCommand(command))"
    }

    public static func stepKind(_ link: ExternalDevice.Link) -> String {
        switch link {
        case .osc: "OSC"
        case .pjlink: "PJLink"
        case .midi: "MIDI"
        case .grandMA2: "grandMA2"
        case .visca: "VISCA"
        }
    }

    public static func stepKind(_ command: DeviceCommand) -> String {
        switch command {
        case .osc: "OSC"
        case .pjlink: "PJLink"
        case .midi: "MIDI"
        case .grandMA2: "grandMA2"
        case .visca: "VISCA"
        }
    }

    /// Chi tiết cạnh nhãn giao thức: "192.168.1.40:2223", "Program Change 2 · kênh 1".
    public static func stepDetail(_ command: DeviceCommand, link: ExternalDevice.Link?) -> String {
        if case .midi(let message) = command {
            let channel = UIText.s("kênh %@", "\(Int(message.channel) + 1)")
            switch message.kind {
            case .note: return UIText.s("Note %@ · lực %@ · %@", "\(message.number)", "\(message.value)", "\(channel)")
            case .controlChange:
                return UIText.s(
                    "Control Change %@ · giá trị %@ · %@", "\(message.number)", "\(message.value)", "\(channel)")
            case .programChange: return "Program Change \(Int(message.number) + 1) · \(channel)"
            }
        }
        switch link {
        case .osc(let host, let port)?, .pjlink(let host, let port)?, .grandMA2(let host, let port, _)?,
            .visca(let host, let port, _, _)?:
            return "\(host):\(port)"
        case .midi?, nil: return UIText.s("Khai lại ở %@", "\(devicesPlace)")
        }
    }

    public static func stepDelay(_ seconds: Int) -> String {
        seconds > 0 ? UIText.s("Chờ %@ giây", "\(seconds)") : UIText.t("Gửi ngay")
    }

    // MARK: - Gửi thử

    public static func stepMessage(
        _ result: StepResult, command: DeviceCommand, device: ExternalDevice?, timeZone: TimeZone
    ) -> StepMessage {
        let name = device?.name ?? UIText.t("thiết bị")
        switch result {
        case .sent(let at):
            let sent = UIText.s("Đã gửi lúc %@. ", "\(preciseTime(at, timeZone: timeZone))")
            if case .pjlink = command {
                return StepMessage(isSent: true, lead: "", text: sent + UIText.s("%@ báo đã nhận lệnh.", "\(name)"))
            }
            return StepMessage(
                isSent: true, lead: "",
                text: sent
                    + UIText.s("%@ không báo lại, bạn nhìn %@ xem đã đổi chưa.", "\(stepKind(command))", "\(name)"))
        case .failed(let fault):
            return StepMessage(
                isSent: false, lead: UIText.s("Chưa gửi được tới %@.", "\(name)"),
                text: stepAdvice(fault, link: device?.link))
        }
    }

    private static let devicesPlace = UIText.t("Cài đặt › Thiết bị")

    /// Chuyện gì xảy ra và làm gì tiếp.
    static func stepAdvice(_ fault: DeviceSendFault, link: ExternalDevice.Link?) -> String {
        var host = UIText.t("thiết bị")
        var port = UIText.t("điều khiển")
        switch link {
        case .osc(let address, let number)?, .pjlink(let address, let number)?,
            .grandMA2(let address, let number, _)?, .visca(let address, let number, _, _)?:
            host = address
            port = String(number)
        case .midi(let name)?: port = name
        case nil: break
        }
        let check = UIText.t("Xem thiết bị đã bật và đã cắm dây mạng chưa, rồi gửi thử lại.")
        switch fault {
        case .unreachable: return UIText.s("Máy này không thấy %@ trong mạng. ", "\(host)") + check
        case .noAnswer: return UIText.t("Máy này chờ 2 giây mà chưa có trả lời. ") + check
        case .refused:
            return
                UIText.s(
                    "%@ có trong mạng nhưng cổng %@ đang đóng. Xem mục điều khiển qua mạng trên thiết bị và số ",
                    "\(host)", "\(port)")
                + UIText.s("cổng ở %@, rồi gửi thử lại.", "\(devicesPlace)")
        case .notPlugged:
            return
                UIText.s(
                    "Máy này không thấy cổng MIDI “%@”. Xem dây đã cắm vào máy này và thiết bị đã bật chưa, rồi gửi ",
                    "\(port)")
                + UIText.t("thử lại.")
        case .password:
            if case .grandMA2? = link {
                return
                    UIText.t(
                        "grandMA2 chưa cho đăng nhập. Trên MA2 xem Setup › Console › Global Settings › Telnet đã chọn ")
                    + UIText.s(
                        "Login Enabled, tên và mật khẩu người dùng khớp ở %@, rồi gửi thử lại.", "\(devicesPlace)")
            }
            return UIText.s("Mật khẩu PJLink chưa khớp. Nhập lại ở %@, rồi gửi thử lại.", "\(devicesPlace)")
        case .busy: return UIText.t("Thiết bị đang khởi động hay làm nguội. Chờ khoảng một phút rồi gửi thử lại.")
        case .rejected:
            return
                UIText.t(
                    "Thiết bị trả lời là không làm được lệnh này lúc này. Xem thiết bị đã bật và có đầu vào đó không, rồi "
                )
                + UIText.t("gửi thử lại.")
        case .unknownDevice:
            return UIText.s("Máy này không có thiết bị của lệnh này. Khai lại ở %@, hoặc gỡ lệnh.", "\(devicesPlace)")
        case .other: return UIText.t("Đường gửi vừa gặp lỗi. ") + check
        }
    }

    // MARK: - Hộp

    public static let stepsAdd = UIText.t("Thêm lệnh")
    public static let stepsAdded = UIText.t("đã có")
    public static let stepsCompose = UIText.t("Soạn lệnh mới…")
    public static let stepsAddDevice = UIText.s("Thêm thiết bị ngoài ở %@…", "\(devicesPlace)")
    /// Chú giải của mục trên: rời hộp nên cất trước.
    public static let stepsAddDeviceTip = UIText.s("Hệ thống lưu các lệnh đang có rồi mở %@", "\(devicesPlace)")
    public static let stepsTest = UIText.t("Gửi thử")
    public static let stepsRetry = UIText.t("Gửi thử lại")
    public static let stepsSending = UIText.t("Đang gửi…")
    public static let stepsTestAll = UIText.t("Gửi thử cả chuỗi")
    public static let stepsSave = UIText.t("Lưu lệnh")
    public static let stepsCancel = UIText.t("Huỷ")
    public static let stepsClose = UIText.t("Đóng")
    public static let stepsRemove = UIText.t("Gỡ lệnh")
    public static let stepsDrag = UIText.t("Kéo để đổi thứ tự")
    public static let stepsMoveUp = UIText.t("Đưa lên trên")
    public static let stepsMoveDown = UIText.t("Đưa xuống dưới")
    public static let stepsListLabel = UIText.t("Các lệnh, gửi theo thứ tự từ trên xuống")
    public static let stepsMenuLabel = UIText.t("Chọn lệnh để thêm")

    public static func stepsDragLabel(_ number: Int) -> String {
        UIText.s("Kéo để đổi thứ tự lệnh %@, hoặc bấm ⌥↑ ⌥↓", "\(number)")
    }

    public static func stepsDelayLabel(_ number: Int) -> String {
        UIText.s("Chờ bao lâu trước khi gửi lệnh %@", "\(number)")
    }

    public static func stepsTestAllTip(_ number: Int) -> String {
        UIText.s("Gửi cả %@ lệnh từ máy này, đúng thứ tự và đúng khoảng chờ", "\(count(number))")
    }

    public static func stepsIntro(standbyName: String) -> [Span] {
        [
            Span("Ngay khi "), Span(standbyName, isStrong: true),
            Span(UIText.t(" nhận điều khiển, Hệ thống gửi các lệnh dưới đây theo thứ tự từ trên xuống.")),
        ]
    }

    public static func stepsEmpty(standbyName: String) -> Line {
        Line(
            title: UIText.t("Chưa có lệnh nào"),
            detail:
                UIText.s(
                    "Lúc này khi %@ nhận điều khiển, bạn phải tự bấm bộ chuyển HDMI bằng tay. Thêm lệnh để Hệ ",
                    "\(standbyName)")
                + UIText.t("thống bấm thay bạn."))
    }

    public static func stepsSourceNote(standbyName: String) -> [Span] {
        [
            Span(UIText.s("Khi nhận quyền, lệnh đi từ %@", "\(standbyName)"), isStrong: true),
            Span(
                UIText.t(
                    ", không phải từ máy này. Thiết bị phải với tới được từ máy đó: cùng mạng dây, còn bàn MIDI thì cắm thẳng "
                )
                    + UIText.t("vào nó.")),
        ]
    }

    private static let stepsRealCommand =
        UIText.t("màn LED sẽ đổi sang cổng của máy dự phòng. Thử ngoài giờ nhóm, xong nhớ đổi lại ")
        + UIText.t("cổng cũ.")
    public static let stepsTestNote = [
        Span(UIText.t("Gửi thử chạy từ máy này và là lệnh thật:"), isStrong: true), Span(" " + stepsRealCommand),
    ]
    public static let stepsFailureNote = [
        Span(
            UIText.t(
                "Một lệnh gửi không được thì Hệ thống báo nhẹ và gửi tiếp lệnh sau. Việc nhận điều khiển không chờ lệnh."
            ))
    ]

    /// Hỏi trước khi gửi thử cả chuỗi.
    public static func confirmTestAll(_ number: Int) -> Line {
        Line(
            title: UIText.s("Gửi thử cả %@ lệnh?", "\(count(number))"),
            detail: UIText.t("Đây là lệnh thật: ") + stepsRealCommand)
    }
}
