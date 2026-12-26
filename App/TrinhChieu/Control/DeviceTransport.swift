import ControlLink
import CoreMIDI
import CoreModel
import CryptoKit
import Foundation
import Network
import os

/// Kết quả một lần gửi lệnh ra thiết bị.
enum DeviceSendResult: Sendable, Equatable {
    /// Đã gửi; `reply` là lời đáp của máy chiếu nếu có.
    case ok(reply: String?)
    /// Câu báo và loại lỗi (để hộp "Lệnh thiết bị khi nhận quyền" nêu cách xử lý).
    case failed(String, DeviceSendFault)
}

/// Gửi một lệnh tới một thiết bị ngoài (N11.5): OSC qua UDP, PJLink qua TCP, MIDI qua CoreMIDI, grandMA2 qua Telnet giữ
/// kết nối (TL.13, ``GrandMA2Link``), camera PTZ qua VISCA (TV.4, ``VISCALink``). Chạy ngoài luồng chính,
/// mỗi lần gửi có hạn ``timeout`` (2 giây, đặc tả mục 2.7): quá hạn thì huỷ kết nối và trả lỗi, không bao giờ treo.
enum DeviceTransport {
    static let timeout: TimeInterval = 2

    static func send(_ command: DeviceCommand, link: ExternalDevice.Link, password: String?) async -> DeviceSendResult {
        switch (link, command) {
        case (.osc(let host, let port), .osc(let message)):
            guard let data = OSCCodec.encode(message) else {
                return .failed(String(localized: "Lệnh OSC không hợp lệ."), .other)
            }
            return await UDPRequest(host: host, port: port).send(data)
        case (.pjlink(let host, let port), .pjlink(let command)):
            guard let body = PJLinkCodec.line(for: command) else {
                return .failed(String(localized: "Lệnh máy chiếu không hợp lệ."), .other)
            }
            return await PJLinkRequest(host: host, port: port, password: password).send(body)
        case (.midi(let device), .midi(let message)):
            // CoreMIDI không có hạn riêng: chạy ở nền, quá hạn thì bỏ.
            let bytes = message.bytes
            return await KeychainVault.inBackground(
                timeout: .seconds(timeout), fallback: .failed(String(localized: "không gửi được sau 2 giây"), .noAnswer)
            ) {
                MIDIOutput.shared.send(bytes, to: device)
            }
        case (.grandMA2(let host, let port, let user), .grandMA2(let command)):
            let link = GrandMA2Links.shared.link(host: host, port: port, user: user, password: password ?? "")
            return await link.send(command)
        case (.visca(let host, let port, let transport, let framing), .visca(let command)):
            let link = VISCALinks.shared.link(host: host, port: port, transport: transport, framing: framing)
            return await link.send(command)
        default:
            return .failed(String(localized: "Thiết bị không nhận loại lệnh này."), .unknownDevice)
        }
    }

    /// "Gửi thử" ở Cài đặt: máy chiếu thì hỏi trạng thái nguồn (không bật tắt gì); OSC gửi `/trinhchieu/ping`;
    /// MIDI chỉ kiểm thiết bị có đang cắm; grandMA2 chỉ nối và đăng nhập; camera PTZ gửi lệnh dừng.
    /// `nudge`: camera VISCA nhích qua lại để người thử thấy đúng camera (Cài đặt). P13: nút Thử lại ở màn Trực tiếp
    /// tắt nhích, vì camera đang lên LED.
    static func test(_ link: ExternalDevice.Link, password: String?, nudge: Bool = true) async -> DeviceSendResult {
        switch link {
        case .osc(let host, let port):
            guard let data = OSCCodec.encode(OSCMessage("/trinhchieu/ping")) else {
                return .failed(String(localized: "Lỗi mã hoá."), .other)
            }
            return await UDPRequest(host: host, port: port).send(data)
        case .pjlink(let host, let port):
            return await PJLinkRequest(host: host, port: port, password: password).send(PJLinkCodec.powerQuery)
        case .midi(let device):
            return MIDIOutput.shared.hasDestination(device)
                ? .ok(reply: nil)
                : .failed(UIText.s("Không thấy thiết bị MIDI “%@” đang cắm.", "\(device)"), .notPlugged)
        case .grandMA2(let host, let port, let user):
            // Chỉ nối và đăng nhập, không gửi lệnh nào tới MA2.
            return await GrandMA2Links.shared.link(host: host, port: port, user: user, password: password ?? "").probe()
        case .visca(let host, let port, let transport, let framing):
            // Lệnh dừng trước (vô hại, camera vẫn trả "đã nhận": biết camera còn sống và đúng Hãng), rồi nhích nhẹ
            // sang phải và về lại (mẫu `design/ptz.html` mục 3) để người thử thấy đúng camera.
            let link = VISCALinks.shared.link(host: host, port: port, transport: transport, framing: framing)
            // Nhích chạy sau khi đã trả kết quả, để thời gian trả lời đo ở Cài đặt chỉ là một lượt lệnh.
            let first = await link.send(.stop)
            guard case .ok = first, nudge else { return first }
            Task.detached {
                _ = await link.send(.move(pan: 3, tilt: 0))
                try? await Task.sleep(for: .milliseconds(180))
                _ = await link.send(.move(pan: -3, tilt: 0))
                try? await Task.sleep(for: .milliseconds(180))
                _ = await link.send(.stop)
            }
            return first
        }
    }

    static func failure(_ error: NWError) -> DeviceSendResult {
        switch error {
        case .posix(let code) where code == .ECONNREFUSED:
            return .failed(String(localized: "máy nhận từ chối kết nối"), .refused)
        case .posix(let code) where [.EHOSTUNREACH, .ENETUNREACH, .EHOSTDOWN, .ENETDOWN].contains(code):
            return .failed(String(localized: "không tới được địa chỉ này"), .unreachable)
        case .dns: return .failed(String(localized: "không tìm thấy địa chỉ"), .unreachable)
        default: return .failed(String(localized: "lỗi mạng"), .other)
        }
    }
}

/// Một lần gửi gói UDP (OSC). Kết nối riêng, đóng ngay sau khi gửi.
private final class UDPRequest: @unchecked Sendable {
    private let host: String
    private let port: UInt16
    private let queue = DispatchQueue(label: "TrinhChieu.device.udp")
    private let once = KeychainOnce<DeviceSendResult>()

    init(host: String, port: UInt16) {
        self.host = host
        self.port = port
    }

    func send(_ data: Data) async -> DeviceSendResult {
        guard !host.isEmpty, let nwPort = NWEndpoint.Port(rawValue: port), port > 0 else {
            return .failed(String(localized: "Địa chỉ hay cổng không hợp lệ."), .other)
        }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .udp)
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            connection.stateUpdateHandler = { [once] state in
                switch state {
                case .ready:
                    connection.send(
                        content: data,
                        completion: .contentProcessed { error in
                            once.resume(error.map { DeviceTransport.failure($0) } ?? .ok(reply: nil))
                            connection.cancel()
                        })
                case .failed(let error), .waiting(let error):
                    once.resume(DeviceTransport.failure(error))
                    connection.cancel()
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + DeviceTransport.timeout) { [once] in
                if once.resume(.failed(String(localized: "không gửi được sau 2 giây"), .noAnswer)) {
                    connection.cancel()
                }
            }
        }
    }
}

/// Một lần gửi lệnh PJLink: nối TCP, đọc lời chào, (xác thực MD5), gửi, đọc lời đáp, đóng. Cả lượt trong 2 giây.
private final class PJLinkRequest: @unchecked Sendable {
    private let host: String
    private let port: UInt16
    private let password: String?
    private let queue = DispatchQueue(label: "TrinhChieu.device.pjlink")
    private let once = KeychainOnce<DeviceSendResult>()

    init(host: String, port: UInt16, password: String?) {
        self.host = host
        self.port = port
        self.password = password
    }

    func send(_ body: String) async -> DeviceSendResult {
        guard !host.isEmpty, let nwPort = NWEndpoint.Port(rawValue: port), port > 0 else {
            return .failed(String(localized: "Địa chỉ hay cổng không hợp lệ."), .other)
        }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let password = self.password
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            let finish: @Sendable (DeviceSendResult) -> Void = { [once] result in
                if once.resume(result) { connection.cancel() }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    Self.readLine(connection) { line in
                        guard let line, let greeting = PJLinkCodec.greeting(line) else {
                            finish(.failed(String(localized: "máy chiếu trả lời lạ (không phải PJLink)"), .other))
                            return
                        }
                        if greeting == .authenticationError {
                            finish(.failed(String(localized: "sai mật khẩu PJLink"), .password))
                            return
                        }
                        guard
                            let request = PJLinkCodec.request(
                                body: body, greeting: greeting, password: password, md5Hex: Self.md5Hex)
                        else {
                            finish(.failed(String(localized: "máy chiếu cần mật khẩu PJLink"), .password))
                            return
                        }
                        connection.send(
                            content: Data(request.utf8),
                            completion: .contentProcessed { error in
                                if let error {
                                    finish(DeviceTransport.failure(error))
                                    return
                                }
                                Self.readLine(connection) { reply in
                                    switch reply.flatMap(PJLinkCodec.reply) {
                                    case .ok: finish(.ok(reply: "OK"))
                                    case .value(let value): finish(.ok(reply: value))
                                    case .authenticationError:
                                        finish(.failed(String(localized: "sai mật khẩu PJLink"), .password))
                                    case .error(3):
                                        finish(
                                            .failed(
                                                String(localized: "máy chiếu đang bận (khởi động hay làm nguội)"), .busy
                                            ))
                                    case .error(let code):
                                        finish(.failed(UIText.s("máy chiếu báo lỗi ERR%@", "\(code)"), .rejected))
                                    case nil:
                                        finish(.failed(String(localized: "máy chiếu không trả lời lệnh"), .noAnswer))
                                    }
                                }
                            })
                    }
                case .failed(let error), .waiting(let error):
                    finish(DeviceTransport.failure(error))
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + DeviceTransport.timeout) {
                finish(.failed(String(localized: "không trả lời sau 2 giây"), .noAnswer))
            }
        }
    }

    /// Đọc tới `\r` (tối đa 136 byte theo chuẩn).
    /// D19: lời đáp tới thành nhiều đoạn TCP thì đọc tiếp cho tới `\r`, không coi đoạn đầu là dòng trọn.
    private static func readLine(
        _ connection: NWConnection, _ done: @escaping @Sendable (String?) -> Void, collected: Data = Data()
    ) {
        let room = PJLinkCodec.maxLineLength - collected.count
        guard room > 0 else {
            done(String(bytes: collected, encoding: .ascii))
            return
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: room) { data, _, isComplete, error in
            var line = collected
            if let data { line.append(data) }
            guard error == nil, !line.isEmpty else {
                done(nil)
                return
            }
            if let end = line.firstIndex(of: 0x0D) {
                done(String(bytes: line[line.startIndex...end], encoding: .ascii))
            } else if isComplete {
                done(String(bytes: line, encoding: .ascii))
            } else {
                readLine(connection, done, collected: line)
            }
        }
    }

    private static func md5Hex(_ text: String) -> String {
        Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Gửi tin MIDI ra (N11.5): một client và một cổng ra, mở lần đầu cần. Tìm đích theo tên hiển thị lúc gửi, nên rút cắm
/// không cần nối lại.
final class MIDIOutput: @unchecked Sendable {
    static let shared = MIDIOutput()

    private let logger = Logger(.remote, "MIDIOut")
    private let lock = OSAllocatedUnfairLock()
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()

    func hasDestination(_ name: String) -> Bool {
        destination(named: name) != nil
    }

    func send(_ bytes: [UInt8], to name: String) -> DeviceSendResult {
        guard bytes.count >= 2, let destination = destination(named: name) else {
            return .failed(UIText.s("Không thấy thiết bị MIDI “%@” đang cắm.", "\(name)"), .notPlugged)
        }
        guard let port = openPort() else { return .failed(String(localized: "Không mở được cổng MIDI ra."), .other) }
        // Tin kênh MIDI 1.0 dạng UMP 32 bit: kiểu 2, nhóm 0.
        let word =
            UInt32(0x2000_0000) | UInt32(bytes[0]) << 16 | UInt32(bytes[1]) << 8
            | UInt32(bytes.count > 2 ? bytes[2] : 0)
        let list = UnsafeMutablePointer<MIDIEventList>.allocate(capacity: 1)
        defer { list.deallocate() }
        var words = [word]
        let packet = MIDIEventListInit(list, ._1_0)
        _ = MIDIEventListAdd(list, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &words)
        let status = MIDISendEventList(port, destination, list)
        return status == noErr ? .ok(reply: nil) : .failed(UIText.s("Gửi MIDI lỗi (mã %@).", "\(status)"), .other)
    }

    private func openPort() -> MIDIPortRef? {
        lock.withLockUnchecked {
            if port != 0 { return port }
            guard MIDIClientCreateWithBlock("TrinhChieu ra" as CFString, &client, nil) == noErr else {
                logger.error("Không mở được MIDI client để gửi")
                return nil
            }
            guard MIDIOutputPortCreate(client, "TrinhChieu ra" as CFString, &port) == noErr else {
                logger.error("Không mở được cổng MIDI ra")
                return nil
            }
            return port
        }
    }

    private func destination(named name: String) -> MIDIEndpointRef? {
        for index in 0..<MIDIGetNumberOfDestinations() {
            let endpoint = MIDIGetDestination(index)
            guard endpoint != 0 else { continue }
            var value: Unmanaged<CFString>?
            if MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &value) == noErr,
                let display = value?.takeRetainedValue() as String?,
                display.caseInsensitiveCompare(name) == .orderedSame
            {
                return endpoint
            }
        }
        return nil
    }
}
