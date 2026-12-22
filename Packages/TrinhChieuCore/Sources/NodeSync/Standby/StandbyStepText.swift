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
        case .pjlink(.powerOn): return "Bật"
        case .pjlink(.powerOff): return "Tắt"
        case .pjlink(.shutter(let closed)): return closed ? "Che hình" : "Bỏ che"
        case .pjlink(.input(let input)):
            // PJLink lớp 1: 31 đến 39 là đầu vào số (thường là HDMI, DisplayPort).
            return (31...39).contains(input)
                ? "Chọn đầu vào số \(input - 30) (mã \(input))" : "Chọn đầu vào mã \(input)"
        case .osc: return "Gửi " + command.summary.replacingOccurrences(of: "OSC ", with: "", options: .anchored)
        case .midi(let message):
            switch message.kind {
            case .note: return "Nốt \(message.number)"
            case .controlChange: return "CC \(message.number) = \(message.value)"
            case .programChange: return "Đổi chương trình \(Int(message.number) + 1)"
            }
        case .grandMA2(let command): return command.text ?? "Lệnh grandMA2"
        }
    }

    /// "Bộ chuyển HDMI: Đổi chương trình 2"; `nil` là máy này không còn thiết bị đó.
    public static func stepTitle(_ command: DeviceCommand, device: String?) -> String {
        "\(device ?? "Thiết bị đã gỡ"): \(stepCommand(command))"
    }

    public static func stepKind(_ link: ExternalDevice.Link) -> String {
        switch link {
        case .osc: "OSC"
        case .pjlink: "PJLink"
        case .midi: "MIDI"
        case .grandMA2: "grandMA2"
        }
    }

    public static func stepKind(_ command: DeviceCommand) -> String {
        switch command {
        case .osc: "OSC"
        case .pjlink: "PJLink"
        case .midi: "MIDI"
        case .grandMA2: "grandMA2"
        }
    }

    /// Chi tiết cạnh nhãn giao thức: "192.168.1.40:2223", "Program Change 2 · kênh 1".
    public static func stepDetail(_ command: DeviceCommand, link: ExternalDevice.Link?) -> String {
        if case .midi(let message) = command {
            let channel = "kênh \(Int(message.channel) + 1)"
            switch message.kind {
            case .note: return "Note \(message.number) · lực \(message.value) · \(channel)"
            case .controlChange: return "Control Change \(message.number) · giá trị \(message.value) · \(channel)"
            case .programChange: return "Program Change \(Int(message.number) + 1) · \(channel)"
            }
        }
        switch link {
        case .osc(let host, let port)?, .pjlink(let host, let port)?, .grandMA2(let host, let port, _)?:
            return "\(host):\(port)"
        case .midi?, nil: return "Khai lại ở \(devicesPlace)"
        }
    }

    public static func stepDelay(_ seconds: Int) -> String {
        seconds > 0 ? "Chờ \(seconds) giây" : "Gửi ngay"
    }

    // MARK: - Gửi thử

    public static func stepMessage(
        _ result: StepResult, command: DeviceCommand, device: ExternalDevice?, timeZone: TimeZone
    ) -> StepMessage {
        let name = device?.name ?? "thiết bị"
        switch result {
        case .sent(let at):
            let sent = "Đã gửi lúc \(preciseTime(at, timeZone: timeZone)). "
            if case .pjlink = command {
                return StepMessage(isSent: true, lead: "", text: sent + "\(name) báo đã nhận lệnh.")
            }
            return StepMessage(
                isSent: true, lead: "",
                text: sent + "\(stepKind(command)) không báo lại, bạn nhìn \(name) xem đã đổi chưa.")
        case .failed(let fault):
            return StepMessage(
                isSent: false, lead: "Chưa gửi được tới \(name).", text: stepAdvice(fault, link: device?.link))
        }
    }

    private static let devicesPlace = "Cài đặt › Thiết bị"

    /// Chuyện gì xảy ra và làm gì tiếp.
    static func stepAdvice(_ fault: DeviceSendFault, link: ExternalDevice.Link?) -> String {
        var host = "thiết bị"
        var port = "điều khiển"
        switch link {
        case .osc(let address, let number)?, .pjlink(let address, let number)?,
            .grandMA2(let address, let number, _)?:
            host = address
            port = String(number)
        case .midi(let name)?: port = name
        case nil: break
        }
        let check = "Xem thiết bị đã bật và đã cắm dây mạng chưa, rồi gửi thử lại."
        switch fault {
        case .unreachable: return "Máy này không thấy \(host) trong mạng. " + check
        case .noAnswer: return "Máy này chờ 2 giây mà chưa có trả lời. " + check
        case .refused:
            return
                "\(host) có trong mạng nhưng cổng \(port) đang đóng. Xem mục điều khiển qua mạng trên thiết bị và số "
                + "cổng ở \(devicesPlace), rồi gửi thử lại."
        case .notPlugged:
            return
                "Máy này không thấy cổng MIDI “\(port)”. Xem dây đã cắm vào máy này và thiết bị đã bật chưa, rồi gửi "
                + "thử lại."
        case .password:
            if case .grandMA2? = link {
                return
                    "grandMA2 chưa cho đăng nhập. Trên MA2 xem Setup › Console › Global Settings › Telnet đã chọn "
                    + "Login Enabled, tên và mật khẩu người dùng khớp ở \(devicesPlace), rồi gửi thử lại."
            }
            return "Mật khẩu PJLink chưa khớp. Nhập lại ở \(devicesPlace), rồi gửi thử lại."
        case .busy: return "Thiết bị đang khởi động hay làm nguội. Chờ khoảng một phút rồi gửi thử lại."
        case .rejected:
            return
                "Thiết bị trả lời là không làm được lệnh này lúc này. Xem thiết bị đã bật và có đầu vào đó không, rồi "
                + "gửi thử lại."
        case .unknownDevice:
            return "Máy này không có thiết bị của lệnh này. Khai lại ở \(devicesPlace), hoặc gỡ lệnh."
        case .other: return "Đường gửi vừa gặp lỗi. " + check
        }
    }

    // MARK: - Hộp

    public static let stepsAdd = "Thêm lệnh"
    public static let stepsAdded = "đã có"
    public static let stepsCompose = "Soạn lệnh mới…"
    public static let stepsAddDevice = "Thêm thiết bị ngoài ở \(devicesPlace)…"
    /// Chú giải của mục trên: rời hộp nên cất trước.
    public static let stepsAddDeviceTip = "Hệ thống lưu các lệnh đang có rồi mở \(devicesPlace)"
    public static let stepsTest = "Gửi thử"
    public static let stepsRetry = "Gửi thử lại"
    public static let stepsSending = "Đang gửi…"
    public static let stepsTestAll = "Gửi thử cả chuỗi"
    public static let stepsSave = "Lưu lệnh"
    public static let stepsCancel = "Huỷ"
    public static let stepsClose = "Đóng"
    public static let stepsRemove = "Gỡ lệnh"
    public static let stepsDrag = "Kéo để đổi thứ tự"
    public static let stepsMoveUp = "Đưa lên trên"
    public static let stepsMoveDown = "Đưa xuống dưới"
    public static let stepsListLabel = "Các lệnh, gửi theo thứ tự từ trên xuống"
    public static let stepsMenuLabel = "Chọn lệnh để thêm"

    public static func stepsDragLabel(_ number: Int) -> String {
        "Kéo để đổi thứ tự lệnh \(number), hoặc bấm ⌥↑ ⌥↓"
    }

    public static func stepsDelayLabel(_ number: Int) -> String {
        "Chờ bao lâu trước khi gửi lệnh \(number)"
    }

    public static func stepsTestAllTip(_ number: Int) -> String {
        "Gửi cả \(count(number)) lệnh từ máy này, đúng thứ tự và đúng khoảng chờ"
    }

    public static func stepsIntro(standbyName: String) -> [Span] {
        [
            Span("Ngay khi "), Span(standbyName, isStrong: true),
            Span(" nhận điều khiển, Hệ thống gửi các lệnh dưới đây theo thứ tự từ trên xuống."),
        ]
    }

    public static func stepsEmpty(standbyName: String) -> Line {
        Line(
            title: "Chưa có lệnh nào",
            detail:
                "Lúc này khi \(standbyName) nhận điều khiển, bạn phải tự bấm bộ chuyển HDMI bằng tay. Thêm lệnh để Hệ "
                + "thống bấm thay bạn.")
    }

    public static func stepsSourceNote(standbyName: String) -> [Span] {
        [
            Span("Khi nhận quyền, lệnh đi từ \(standbyName)", isStrong: true),
            Span(
                ", không phải từ máy này. Thiết bị phải với tới được từ máy đó: cùng mạng dây, còn bàn MIDI thì cắm thẳng "
                    + "vào nó."),
        ]
    }

    private static let stepsRealCommand =
        "màn LED sẽ đổi sang cổng của máy dự phòng. Thử ngoài giờ nhóm, xong nhớ đổi lại "
        + "cổng cũ."
    public static let stepsTestNote = [
        Span("Gửi thử chạy từ máy này và là lệnh thật:", isStrong: true), Span(" " + stepsRealCommand),
    ]
    public static let stepsFailureNote = [
        Span("Một lệnh gửi không được thì Hệ thống báo nhẹ và gửi tiếp lệnh sau. Việc nhận điều khiển không chờ lệnh.")
    ]

    /// Hỏi trước khi gửi thử cả chuỗi.
    public static func confirmTestAll(_ number: Int) -> Line {
        Line(title: "Gửi thử cả \(count(number)) lệnh?", detail: "Đây là lệnh thật: " + stepsRealCommand)
    }
}
