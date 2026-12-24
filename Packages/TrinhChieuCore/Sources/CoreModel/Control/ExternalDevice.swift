import Foundation

/// Thiết bị nhận lệnh từ Hệ thống (N11, ĐC14): máy chiếu (PJLink), bàn trộn hay bàn đèn (OSC), thiết bị MIDI. Danh
/// sách lưu theo máy (`AppSettings.externalDevices`), đi theo `.tccfg`; mật khẩu PJLink ở Keychain, không trong tệp.
public struct ExternalDevice: Sendable, Hashable, Codable, Identifiable {
    public static let maxNameLength = 60
    public static let maxDevices = 32
    public static let defaultPJLinkPort: UInt16 = 4352
    /// Cổng lệnh Telnet của grandMA2 (30001 chỉ đọc). TL.13.
    public static let defaultGrandMA2Port: UInt16 = 30000
    public static let defaultGrandMA2User = "administrator"
    /// Cổng VISCA qua mạng kiểu Sony (UDP, khung có đầu 8 byte). TV.4.
    public static let defaultVISCAPort: UInt16 = 52381
    /// Số camera PTZ tối đa (TV.4 giả định 1).
    public static let maxPTZCameras = 4

    public enum Link: Sendable, Hashable, Codable {
        case osc(host: String, port: UInt16)
        case pjlink(host: String, port: UInt16)
        case midi(device: String)
        /// grandMA2 (console hay onPC) nhận dòng lệnh qua Telnet (TL.13). Mật khẩu ở Keychain như PJLink.
        case grandMA2(host: String, port: UInt16, user: String)
        /// Camera PTZ điều khiển bằng VISCA qua mạng (TV.4). Không mật khẩu; chỉ địa chỉ mạng nội bộ.
        case visca(host: String, port: UInt16, transport: VISCATransport, framing: VISCAFraming)

        private enum CodingKeys: String, CodingKey {
            case type, host, port, device, user, transport, framing
        }

        private enum Kind: String, Codable {
            case osc, pjlink, midi, grandMA2, visca
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(Kind.self, forKey: .type) {
            case .osc:
                self = .osc(
                    host: try container.decode(String.self, forKey: .host),
                    port: try container.decode(UInt16.self, forKey: .port))
            case .pjlink:
                self = .pjlink(
                    host: try container.decode(String.self, forKey: .host),
                    port: (try container.decodeIfPresent(UInt16.self, forKey: .port))
                        ?? ExternalDevice.defaultPJLinkPort
                )
            case .midi:
                self = .midi(device: try container.decode(String.self, forKey: .device))
            case .grandMA2:
                let user = (try container.decodeIfPresent(String.self, forKey: .user))?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                self = .grandMA2(
                    host: try container.decode(String.self, forKey: .host),
                    port: (try container.decodeIfPresent(UInt16.self, forKey: .port))
                        ?? ExternalDevice.defaultGrandMA2Port,
                    user: (user?.isEmpty ?? true) ? ExternalDevice.defaultGrandMA2User : user ?? "")
            case .visca:
                // Thiếu hay lạ kiểu nối, kiểu khung thì lấy cấu hình Sony (đọc khoan dung).
                self = .visca(
                    host: try container.decode(String.self, forKey: .host),
                    port: (try? container.decodeIfPresent(UInt16.self, forKey: .port)) ?? nil
                        ?? ExternalDevice.defaultVISCAPort,
                    transport: (try? container.decodeIfPresent(VISCATransport.self, forKey: .transport)) ?? nil
                        ?? .udp,
                    framing: (try? container.decodeIfPresent(VISCAFraming.self, forKey: .framing)) ?? nil
                        ?? .sonyHeader)
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .osc(let host, let port):
                try container.encode(Kind.osc, forKey: .type)
                try container.encode(host, forKey: .host)
                try container.encode(port, forKey: .port)
            case .pjlink(let host, let port):
                try container.encode(Kind.pjlink, forKey: .type)
                try container.encode(host, forKey: .host)
                try container.encode(port, forKey: .port)
            case .midi(let device):
                try container.encode(Kind.midi, forKey: .type)
                try container.encode(device, forKey: .device)
            case .grandMA2(let host, let port, let user):
                try container.encode(Kind.grandMA2, forKey: .type)
                try container.encode(host, forKey: .host)
                try container.encode(port, forKey: .port)
                try container.encode(user, forKey: .user)
            case .visca(let host, let port, let transport, let framing):
                try container.encode(Kind.visca, forKey: .type)
                try container.encode(host, forKey: .host)
                try container.encode(port, forKey: .port)
                try container.encode(transport, forKey: .transport)
                try container.encode(framing, forKey: .framing)
            }
        }

        /// Lệnh `command` có hợp với đường nối này không (lệnh OSC chỉ gửi tới thiết bị OSC...).
        public func accepts(_ command: DeviceCommand) -> Bool {
            switch (self, command) {
            case (.osc, .osc), (.pjlink, .pjlink), (.midi, .midi), (.grandMA2, .grandMA2), (.visca, .visca): return true
            default: return false
            }
        }
    }

    public var id: UUID
    public var name: String
    public var link: Link
    /// Nhận Sự kiện phát ra qua OSC (`/trinhchieu/event/…`). Chỉ có nghĩa với thiết bị OSC.
    public var receivesEvents: Bool
    /// Nguồn vào (`InputSource.id`) cho hình của camera PTZ này, để hiện hàng Vị trí nhớ dưới đúng thẻ camera và
    /// chụp hình thu nhỏ. Chỉ có nghĩa với camera PTZ (TV.4).
    public var inputSourceID: InputSourceID?
    /// Vị trí nhớ đã đặt tên của camera PTZ, xếp theo số, không trùng số. Rỗng với loại thiết bị khác.
    public var ptzPresets: [PTZPreset]

    public init(
        id: UUID = UUID(), name: String, link: Link, receivesEvents: Bool = false, inputSourceID: InputSourceID? = nil,
        ptzPresets: [PTZPreset] = []
    ) {
        self.id = id
        self.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNameLength))
        self.link = link
        if case .osc = link {
            self.receivesEvents = receivesEvents
        } else {
            self.receivesEvents = false
        }
        if case .visca = link {
            self.inputSourceID = inputSourceID
            self.ptzPresets = PTZPreset.normalized(ptzPresets)
        } else {
            self.inputSourceID = nil
            self.ptzPresets = []
        }
    }

    /// Là camera PTZ (đường nối VISCA).
    public var isPTZCamera: Bool {
        if case .visca = link { return true }
        return false
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, link, receivesEvents, inputSourceID, ptzPresets
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: (try? container.decodeIfPresent(String.self, forKey: .name)) ?? "",
            link: try container.decode(Link.self, forKey: .link),
            receivesEvents: (try? container.decodeIfPresent(Bool.self, forKey: .receivesEvents)) ?? false,
            inputSourceID: (try? container.decodeIfPresent(InputSourceID.self, forKey: .inputSourceID)) ?? nil,
            ptzPresets: PTZPreset.decodeList(container, forKey: .ptzPresets))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(link, forKey: .link)
        try container.encode(receivesEvents, forKey: .receivesEvents)
        try container.encodeIfPresent(inputSourceID, forKey: .inputSourceID)
        if !ptzPresets.isEmpty { try container.encode(ptzPresets, forKey: .ptzPresets) }
    }

    /// Đọc danh sách thiết bị khoan dung: mục hỏng hay loại lạ bị bỏ riêng, trùng mã giữ mục đầu, camera PTZ quá
    /// ``maxPTZCameras`` bị bỏ, cắt còn ``maxDevices``.
    public static func decodeList(_ data: Data) -> [ExternalDevice] {
        struct Lossy: Decodable {
            var value: ExternalDevice?
            init(from decoder: any Decoder) throws { value = try? ExternalDevice(from: decoder) }
        }
        let raw = (try? JSONDecoder().decode([Lossy].self, from: data)) ?? []
        var seen = Set<UUID>()
        var cameras = 0
        return Array(
            raw.compactMap(\.value).filter { device in
                guard seen.insert(device.id).inserted else { return false }
                guard device.isPTZCamera else { return true }
                cameras += 1
                return cameras <= maxPTZCameras
            }.prefix(maxDevices))
    }
}

/// Lệnh lớp 1 của PJLink cho máy chiếu.
public enum PJLinkCommand: Sendable, Hashable, Codable {
    case powerOn
    case powerOff
    /// Che hình và tắt tiếng (`AVMT 31`) hoặc mở lại (`AVMT 30`).
    case shutter(Bool)
    /// Chọn đầu vào theo mã PJLink hai chữ số (`11` là RGB 1, `31` là số 1...), 11...99.
    case input(Int)

    private enum CodingKeys: String, CodingKey {
        case type, closed, input
    }

    private enum Kind: String, Codable {
        case powerOn, powerOff, shutter, input
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .powerOn: self = .powerOn
        case .powerOff: self = .powerOff
        case .shutter: self = .shutter(try container.decode(Bool.self, forKey: .closed))
        case .input: self = .input(try container.decode(Int.self, forKey: .input))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .powerOn: try container.encode(Kind.powerOn, forKey: .type)
        case .powerOff: try container.encode(Kind.powerOff, forKey: .type)
        case .shutter(let closed):
            try container.encode(Kind.shutter, forKey: .type)
            try container.encode(closed, forKey: .closed)
        case .input(let input):
            try container.encode(Kind.input, forKey: .type)
            try container.encode(input, forKey: .input)
        }
    }
}

/// Tin MIDI gửi ra (nốt, CC, đổi chương trình). Giá trị kẹp 0...127, kênh 0...15.
public struct MIDIOutMessage: Sendable, Hashable, Codable {
    public var kind: MIDITrigger.Kind
    public var channel: UInt8
    public var number: UInt8
    /// Lực của nốt hay giá trị CC; bỏ qua với đổi chương trình.
    public var value: UInt8

    public init(_ kind: MIDITrigger.Kind, channel: UInt8 = 0, number: UInt8, value: UInt8 = 127) {
        self.kind = kind
        self.channel = min(channel, 15)
        self.number = min(number, 127)
        self.value = min(value, 127)
    }

    private enum CodingKeys: String, CodingKey {
        case kind, channel, number, value
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func byte(_ key: CodingKeys, _ fallback: Int) throws -> UInt8 {
            UInt8(clamping: max(0, try container.decodeIfPresent(Int.self, forKey: key) ?? fallback))
        }
        self.init(
            try container.decode(MIDITrigger.Kind.self, forKey: .kind), channel: try byte(.channel, 0),
            number: try byte(.number, 0), value: try byte(.value, 127))
    }

    /// Byte MIDI 1.0 của tin (nốt gửi nốt bật; bên nhận tự tắt hay coi là nút nhấn).
    public var bytes: [UInt8] {
        switch kind {
        case .note: return [0x90 | channel, number, value]
        case .controlChange: return [0xB0 | channel, number, value]
        case .programChange: return [0xC0 | channel, number]
        }
    }
}

/// Một lệnh gửi tới thiết bị ngoài (N11, "Lệnh ra thiết bị").
public enum DeviceCommand: Sendable, Hashable, Codable {
    case osc(OSCMessage)
    case pjlink(PJLinkCommand)
    case midi(MIDIOutMessage)
    /// Dòng lệnh grandMA2 qua Telnet (TL.13).
    case grandMA2(GrandMA2Command)
    /// Lệnh camera PTZ qua VISCA (TV.4).
    case visca(VISCACommand)

    public static let maxOSCArguments = 8
    public static let maxOSCString = 200

    private enum CodingKeys: String, CodingKey {
        case type, message, pjlink, midi, grandMA2, visca
    }

    private enum Kind: String, Codable {
        case osc, pjlink, midi, grandMA2, visca
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .osc: self = .osc(try container.decode(OSCMessage.self, forKey: .message))
        case .pjlink: self = .pjlink(try container.decode(PJLinkCommand.self, forKey: .pjlink))
        case .midi: self = .midi(try container.decode(MIDIOutMessage.self, forKey: .midi))
        case .grandMA2: self = .grandMA2(try container.decode(GrandMA2Command.self, forKey: .grandMA2))
        case .visca: self = .visca(try container.decode(VISCACommand.self, forKey: .visca))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .osc(let message):
            try container.encode(Kind.osc, forKey: .type)
            try container.encode(message, forKey: .message)
        case .pjlink(let command):
            try container.encode(Kind.pjlink, forKey: .type)
            try container.encode(command, forKey: .pjlink)
        case .midi(let message):
            try container.encode(Kind.midi, forKey: .type)
            try container.encode(message, forKey: .midi)
        case .grandMA2(let command):
            try container.encode(Kind.grandMA2, forKey: .type)
            try container.encode(command, forKey: .grandMA2)
        case .visca(let command):
            try container.encode(Kind.visca, forKey: .type)
            try container.encode(command, forKey: .visca)
        }
    }

    /// Câu ngắn hiện ở danh sách hành động: "OSC /wing/ch/1/mute 1", "Máy chiếu: bật", "MIDI: CC 20 = 127".
    public var summary: String {
        switch self {
        case .osc(let message):
            let arguments = message.arguments.map { argument -> String in
                switch argument {
                case .int(let value): return String(value)
                case .float(let value): return String(value)
                case .string(let text): return "“\(text.prefix(40))”"
                case .bool(let value): return value ? "T" : "F"
                case .null: return "N"
                }
            }
            return (["OSC", message.address] + arguments).joined(separator: " ")
        case .pjlink(let command):
            switch command {
            case .powerOn: return UIText.t("Máy chiếu: bật")
            case .powerOff: return UIText.t("Máy chiếu: tắt")
            case .shutter(let closed): return closed ? UIText.t("Máy chiếu: che hình") : UIText.t("Máy chiếu: mở hình")
            case .input(let input): return UIText.s("Máy chiếu: đầu vào %@", "\(input)")
            }
        case .midi(let message):
            switch message.kind {
            case .note:
                return UIText.s(
                    "MIDI: nốt %@ lực %@, kênh %@", "\(message.number)", "\(message.value)",
                    "\(Int(message.channel) + 1)")
            case .controlChange:
                return UIText.s(
                    "MIDI: CC %@ = %@, kênh %@", "\(message.number)", "\(message.value)", "\(Int(message.channel) + 1)")
            case .programChange:
                return UIText.s(
                    "MIDI: chương trình %@, kênh %@", "\(Int(message.number) + 1)", "\(Int(message.channel) + 1)")
            }
        case .grandMA2(let command):
            return "grandMA2: \(command.text ?? UIText.t("lệnh không hợp lệ"))"
        case .visca(let command):
            return UIText.t("Camera: ") + command.summary
        }
    }

    /// Bản dùng được, `nil` khi không gửi được: địa chỉ OSC không bắt đầu bằng `/` hay có khoảng trắng, quá 8 tham
    /// số, chuỗi quá 200 ký tự, số thực không hữu hạn; đầu vào PJLink ngoài 11...99.
    public var validated: DeviceCommand? {
        switch self {
        case .osc(let message):
            let address = message.address.trimmingCharacters(in: .whitespacesAndNewlines)
            guard address.hasPrefix("/"), address.count <= 128,
                !address.contains(where: { $0.isWhitespace || $0 == "\0" }),
                message.arguments.count <= Self.maxOSCArguments
            else { return nil }
            for argument in message.arguments {
                switch argument {
                case .string(let text) where text.count > Self.maxOSCString || text.contains("\0"): return nil
                case .float(let value) where !value.isFinite: return nil
                default: break
                }
            }
            return .osc(OSCMessage(address, message.arguments))
        case .pjlink(.input(let input)):
            return (11...99).contains(input) ? self : nil
        case .grandMA2(let command):
            return command.validated.map { .grandMA2($0) }
        case .visca(let command):
            return .visca(command.validated)
        default:
            return self
        }
    }
}

/// Vì sao một lệnh không tới được thiết bị, để lời báo nêu đúng cách xử lý. Ứng dụng xếp loại lúc gửi (`DeviceTransport`).
public enum DeviceSendFault: String, Sendable, Hashable, CaseIterable {
    /// Không thấy địa chỉ trong mạng.
    case unreachable
    /// Có máy ở địa chỉ đó nhưng cổng đóng.
    case refused
    case noAnswer
    /// Cổng MIDI không cắm vào máy này.
    case notPlugged
    /// Sai mật khẩu PJLink, hay MA2 không cho đăng nhập Telnet (sai tên, mật khẩu, Telnet chưa bật "Login
    /// Enabled").
    case password
    /// Máy chiếu đang khởi động hay làm nguội.
    case busy
    /// Thiết bị nhận được mà không làm lệnh này.
    case rejected
    /// Máy này không có thiết bị đó, hay thiết bị không nhận loại lệnh đó.
    case unknownDevice
    case other
}

/// Nơi Hệ thống giao lệnh ra thiết bị khi chạy hành động (như `AudioSink`). Ứng dụng nối `DeviceCommandDispatcher`
/// (hàng đợi riêng mỗi thiết bị, hạn 2 giây; N11.5). Lệnh ra thiết bị **không đổi `ShowState`**, nên không vào Sổ
/// trạng thái và khôi phục sau crash không gửi lại (không bật lại máy chiếu ngoài ý muốn; độ bền điểm 3).
@MainActor public protocol DeviceCommandSink: AnyObject {
    /// Xếp lệnh vào hàng đợi của thiết bị và trả ngay; `false` khi máy này không có thiết bị `device` hoặc thiết bị
    /// không nhận loại lệnh đó (Hệ thống ghi vào `failedActions`). Lỗi mạng về sau chỉ báo ở cảnh báo nhẹ.
    func send(_ command: DeviceCommand, to device: UUID) -> Bool
}

/// Bản ghi lại lệnh, dùng trong test.
@MainActor public final class RecordingDeviceCommandSink: DeviceCommandSink {
    public private(set) var sent: [(device: UUID, command: DeviceCommand)] = []
    public var knownDevices: Set<UUID>

    public init(knownDevices: Set<UUID> = []) {
        self.knownDevices = knownDevices
    }

    public func send(_ command: DeviceCommand, to device: UUID) -> Bool {
        guard knownDevices.contains(device) else { return false }
        sent.append((device, command))
        return true
    }
}
