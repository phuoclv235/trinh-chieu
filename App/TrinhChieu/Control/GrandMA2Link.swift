import ControlLink
import CoreModel
import Foundation
import Network
import Synchronization
import os

/// Kết nối Telnet tới grandMA2 onPC (TL.13 PR 2, đặc tả `plans/den/TL.13-cau-grandma2-va-ban-midi.md` mục 4): một kết
/// nối TCP giữ lâu cho mỗi PC, đăng nhập bằng ``GrandMA2Session`` (lõi, thuần), gửi từng dòng lệnh.
///
/// Độ bền: mọi việc chạy trên hàng đợi riêng của kết nối, không đụng luồng chính; mỗi lần gửi chờ tối đa
/// ``DeviceTransport/timeout`` (2 giây). Quá hạn mà chưa vào được MA2 thì báo lỗi và **bỏ lệnh đang chờ**, để PC nối lại
/// giữa buổi nhóm không chạy lệnh cũ muộn. Mất kết nối thì tự nối lại sau 1, 2, 5 giây, chỉ khi có lệnh trong
/// ``idleStop`` giây gần nhất (PC tắt cả buổi không bị gõ cửa mãi). Sai mật khẩu thì không tự nối lại; lần gửi sau thử
/// đăng nhập lại từ đầu.
final class GrandMA2Link: @unchecked Sendable {
    static let backoff: [TimeInterval] = [1, 2, 5]
    static let idleStop: TimeInterval = 600
    static let maxRead = 4096

    let host: String
    let port: UInt16
    let user: String
    private let password: String
    private let queue = DispatchQueue(label: "TrinhChieu.device.grandma2")
    private let logger = Logger(.remote, "GrandMA2")

    // Các biến dưới đây chỉ đọc ghi trên `queue`.
    private var session: GrandMA2Session
    private var connection: NWConnection?
    private var attempt = 0
    private var lastUse = Date.distantPast
    private var waiters: [KeychainOnce<DeviceSendResult>] = []
    private var quietItem: DispatchWorkItem?
    private var reconnectItem: DispatchWorkItem?
    private var stopped = false

    init(host: String, port: UInt16, user: String, password: String) {
        self.host = host
        self.port = port
        self.user = user
        self.password = password
        session = GrandMA2Session(user: user, password: password)
    }

    /// Gửi một lệnh: đã vào MA2 thì gửi ngay; chưa thì nối, đăng nhập rồi gửi. Kết quả trong 2 giây.
    func send(_ command: GrandMA2Command) async -> DeviceSendResult {
        guard command.validated != nil else { return .failed(String(localized: "Lệnh grandMA2 không hợp lệ."), .other) }
        return await request(command)
    }

    /// "Gửi thử": nối và đăng nhập, không gửi lệnh nào.
    func probe() async -> DeviceSendResult {
        await request(nil)
    }

    /// Đóng hẳn (thiết bị bị gỡ hay đổi địa chỉ, người dùng, mật khẩu).
    func stop() {
        queue.async { [self] in
            stopped = true
            reconnectItem?.cancel()
            quietItem?.cancel()
            connection?.cancel()
            connection = nil
            session.discardQueue()
            finishWaiters(.failed(String(localized: "kết nối grandMA2 đã đóng"), .other))
        }
    }

    // MARK: - Trên hàng đợi

    private func request(_ command: GrandMA2Command?) async -> DeviceSendResult {
        guard !host.isEmpty, NWEndpoint.Port(rawValue: port) != nil, port > 0 else {
            return .failed(String(localized: "Địa chỉ hay cổng không hợp lệ."), .other)
        }
        let once = KeychainOnce<DeviceSendResult>()
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            queue.async { [self] in enqueue(command, once) }
            queue.asyncAfter(deadline: .now() + DeviceTransport.timeout) { [self] in
                guard once.resume(.failed(String(localized: "PC grandMA2 không trả lời sau 2 giây"), .noAnswer)) else {
                    return
                }
                waiters.removeAll { $0 === once }
                if session.phase != .ready, session.discardQueue() > 0 {
                    logger.notice("Chưa vào được grandMA2 sau 2 giây: bỏ lệnh đang chờ")
                }
            }
        }
    }

    private func enqueue(_ command: GrandMA2Command?, _ once: KeychainOnce<DeviceSendResult>) {
        guard !stopped else {
            once.resume(.failed(String(localized: "kết nối grandMA2 đã đóng"), .other))
            return
        }
        lastUse = Date()
        if case .failed = session.phase {
            // Lần trước sai mật khẩu: bạn có thể vừa sửa trên MA2, thử đăng nhập lại từ đầu.
            session.restart()
            connection?.cancel()
            connection = nil
        }
        guard let command else {
            if session.phase == .ready {
                once.resume(.ok(reply: UIText.s("Đã vào · %@", "\(user)")))
            } else {
                waiters.append(once)
                connect()
            }
            return
        }
        let (lines, events) = session.send(command)
        handle(events)
        if lines.isEmpty {
            waiters.append(once)
            connect()
        } else {
            write(lines) { error in once.resume(error.map(DeviceTransport.failure) ?? .ok(reply: nil)) }
        }
    }

    private func connect() {
        guard connection == nil, !stopped, let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        reconnectItem?.cancel()
        reconnectItem = nil
        // D18: lệnh "xong" khi đã vào bộ đệm TCP; giữ nhịp TCP dày để dây mạng rút ra thì kết nối hỏng sau khoảng
        // 10 giây (không phải vài phút), lệnh kế tiếp báo lỗi và hiện cảnh báo.
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 4
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 3
        tcp.connectionTimeout = 5
        let connection = NWConnection(
            host: NWEndpoint.Host(host), port: nwPort, using: NWParameters(tls: nil, tcp: tcp))
        self.connection = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, connection === self.connection else { return }
            switch state {
            case .ready:
                self.didConnect(connection)
            case .failed(let error), .waiting(let error):
                self.drop(DeviceTransport.failure(error))
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func didConnect(_ connection: NWConnection) {
        attempt = 0
        let lines = session.connected()
        if case .failed = session.phase {
            fail(.failed(String(localized: "tên hay mật khẩu người dùng MA2 có ký tự không gửi được"), .password))
            return
        }
        write(lines, completion: nil)
        read(connection)
        quietItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let lines = session.quietElapsed()
            if session.phase == .ready { didLogIn(lines) }
        }
        quietItem = item
        queue.asyncAfter(deadline: .now() + GrandMA2Session.loginQuietSeconds, execute: item)
    }

    private func read(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maxRead) {
            [weak self, weak connection] data, _, isComplete, error in
            guard let self, let connection, connection === self.connection else { return }
            if let data, !data.isEmpty {
                let wasReady = session.phase == .ready
                let (lines, events) = session.receive(Array(data))
                handle(events)
                if case .failed = session.phase { return }
                if !wasReady, session.phase == .ready {
                    didLogIn(lines)
                } else if !lines.isEmpty {
                    write(lines, completion: nil)
                }
            }
            if let error {
                drop(DeviceTransport.failure(error))
            } else if isComplete {
                drop(.failed(String(localized: "PC grandMA2 đóng kết nối"), .noAnswer))
            } else {
                read(connection)
            }
        }
    }

    private func didLogIn(_ lines: [String]) {
        quietItem?.cancel()
        logger.notice("Đã vào grandMA2 \(self.host, privacy: .private)")
        write(lines) { [weak self] error in
            self?.finishWaiters(
                error.map(DeviceTransport.failure) ?? .ok(reply: UIText.s("Đã vào · %@", self?.user ?? "")))
        }
    }

    private func handle(_ events: [GrandMA2Session.Event]) {
        for event in events {
            switch event {
            case .loggedIn:
                break
            case .loginRejected(let text):
                logger.warning("grandMA2 không cho đăng nhập: \(text, privacy: .private)")
                fail(
                    .failed(
                        String(localized: "PC grandMA2 không cho đăng nhập (kiểm tên, mật khẩu người dùng Telnet)"),
                        .password))
            case .commandRejected(let text):
                logger.notice("grandMA2 báo lỗi lệnh: \(text, privacy: .public)")
            case .dropped:
                logger.notice("Hàng chờ grandMA2 đầy: bỏ lệnh cũ nhất")
            }
        }
    }

    /// Đăng nhập hỏng: báo mọi lần gửi đang chờ, đóng kết nối, không tự nối lại.
    private func fail(_ result: DeviceSendResult) {
        quietItem?.cancel()
        connection?.cancel()
        connection = nil
        session.discardQueue()
        finishWaiters(result)
    }

    /// Mất kết nối: báo lỗi cho lần gửi đang chờ, bỏ lệnh chờ, nối lại sau 1, 2, 5 giây nếu vừa có lệnh.
    private func drop(_ result: DeviceSendResult) {
        quietItem?.cancel()
        connection?.cancel()
        connection = nil
        session.disconnected()
        session.discardQueue()
        finishWaiters(result)
        guard !stopped, Date().timeIntervalSince(lastUse) < Self.idleStop else { return }
        let delay = Self.backoff[min(attempt, Self.backoff.count - 1)]
        attempt += 1
        let item = DispatchWorkItem { [weak self] in self?.connect() }
        reconnectItem = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func finishWaiters(_ result: DeviceSendResult) {
        let list = waiters
        waiters = []
        for once in list { once.resume(result) }
    }

    private func write(_ lines: [String], completion: (@Sendable (NWError?) -> Void)?) {
        guard !lines.isEmpty, let connection else {
            completion?(nil)
            return
        }
        connection.send(
            content: Data(lines.joined().utf8),
            completion: .contentProcessed { error in completion?(error) })
    }
}

/// Các kết nối grandMA2 đang mở, theo địa chỉ và cổng. Đổi người dùng hay mật khẩu thì đóng kết nối cũ, mở kết nối mới.
final class GrandMA2Links: Sendable {
    static let shared = GrandMA2Links()

    private struct Entry {
        var link: GrandMA2Link
        var user: String
        var password: String
    }

    private let entries = Mutex<[String: Entry]>([:])

    func link(host: String, port: UInt16, user: String, password: String) -> GrandMA2Link {
        let key = "\(host.lowercased()):\(port)"
        let (link, old) = entries.withLock { map -> (GrandMA2Link, GrandMA2Link?) in
            if let entry = map[key], entry.user == user, entry.password == password { return (entry.link, nil) }
            let link = GrandMA2Link(host: host, port: port, user: user, password: password)
            let old = map[key]?.link
            map[key] = Entry(link: link, user: user, password: password)
            return (link, old)
        }
        old?.stop()
        return link
    }

    /// Đóng kết nối của địa chỉ không còn trong danh sách thiết bị.
    func keep(only addresses: Set<String>) {
        let gone = entries.withLock { map -> [GrandMA2Link] in
            let keys = map.keys.filter { !addresses.contains($0) }
            return keys.compactMap { map.removeValue(forKey: $0)?.link }
        }
        for link in gone { link.stop() }
    }

    static func address(host: String, port: UInt16) -> String {
        "\(host.lowercased()):\(port)"
    }
}
