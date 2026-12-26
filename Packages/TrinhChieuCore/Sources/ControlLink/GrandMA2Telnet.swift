import CoreModel
import Foundation

/// Dòng lệnh Telnet của grandMA2 (TL.13 mục 4.1). Thuần: dựng dòng gửi đi, kết thúc `\r\n`.
public enum GrandMA2Codec {
    public static let lineEnding = "\r\n"

    /// Dòng gửi đi của lệnh; `nil` khi lệnh không hợp lệ.
    public static func line(for command: GrandMA2Command) -> String? {
        command.text.map { $0 + lineEnding }
    }

    /// `Login "tên" "mật khẩu"`; `nil` khi tên rỗng, có dấu `"` hay ký tự điều khiển (MA2 không thoát được dấu
    /// nháy). Mật khẩu rỗng vẫn gửi `""`.
    public static func loginLine(user: String, password: String) -> String? {
        let user = user.trimmingCharacters(in: .whitespaces)
        guard !user.isEmpty, isQuotable(user), isQuotable(password), user.count <= 64, password.count <= 64
        else { return nil }
        return "Login \"\(user)\" \"\(password)\"" + lineEnding
    }

    private static func isQuotable(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value != 127 && $0 != "\"" }
    }
}

/// Phiên Telnet với grandMA2 (TL.13 mục 4.2): máy trạng thái thuần, không giữ socket. Lớp mạng gọi
/// ``connected()`` khi nối được, đưa byte nhận về vào ``receive(_:)``, gọi ``quietElapsed()`` khi đã
/// ``loginQuietSeconds`` không có lời đáp đăng nhập, và gửi các dòng mà hàm trả về.
public struct GrandMA2Session: Sendable {
    public static let maxQueue = 16
    public static let maxLineBytes = 512
    /// Chờ lời đáp đăng nhập tối đa ngần này giây rồi coi như đã vào (lời đáp chính xác chưa kiểm trên máy thật).
    public static let loginQuietSeconds = 0.6

    public enum Phase: Sendable, Hashable {
        case connecting
        case loggingIn
        case ready
        case failed(DeviceSendFault)
    }

    public enum Event: Sendable, Hashable {
        case loggedIn
        case loginRejected(String)
        /// MA2 báo lỗi cho một lệnh (phiên vẫn dùng được).
        case commandRejected(String)
        /// Hàng chờ đầy, bỏ lệnh cũ nhất.
        case dropped(GrandMA2Command)
    }

    public private(set) var phase: Phase = .connecting
    public private(set) var queue: [GrandMA2Command] = []
    public private(set) var droppedCount = 0
    private let user: String
    private let password: String
    private var partial: [UInt8] = []
    /// Trạng thái đọc chuỗi điều khiển Telnet (D30: chỉ WILL/WONT/DO/DONT mới có byte tuỳ chọn theo sau).
    private enum TelnetState: Sendable, Equatable {
        case data
        case command
        case option
        case subnegotiation
        case subnegotiationIAC
    }

    private var telnet = TelnetState.data

    public init(user: String, password: String) {
        self.user = user
        self.password = password
    }

    /// Đã nối TCP: trả dòng đăng nhập. Tên, mật khẩu không gửi được thì phiên hỏng (`.password`).
    public mutating func connected() -> [String] {
        guard let login = GrandMA2Codec.loginLine(user: user, password: password) else {
            phase = .failed(.password)
            return []
        }
        phase = .loggingIn
        partial = []
        telnet = .data
        return [login]
    }

    /// Mất kết nối: về chờ nối, giữ hàng chờ để gửi khi nối lại.
    public mutating func disconnected() {
        if case .failed = phase { return }
        phase = .connecting
        partial = []
        telnet = .data
    }

    /// Bỏ mọi lệnh đang chờ (lớp mạng gọi khi lần gửi đã báo lỗi cho người bấm, để lệnh cũ không chạy muộn khi PC MA2
    /// nối lại giữa buổi nhóm). Trả số lệnh bị bỏ.
    @discardableResult public mutating func discardQueue() -> Int {
        defer { queue = [] }
        return queue.count
    }

    /// Bắt đầu lại sau khi đăng nhập hỏng (bạn vừa sửa người dùng trên MA2): về chờ nối, hàng chờ rỗng.
    public mutating func restart() {
        phase = .connecting
        queue = []
        partial = []
        telnet = .data
    }

    /// Xếp hay gửi một lệnh. Đã đăng nhập thì trả dòng để gửi ngay; chưa thì xếp chờ. Lệnh fader cùng executor
    /// đang chờ thì chỉ giữ giá trị mới nhất. Lệnh không hợp lệ bị bỏ.
    public mutating func send(_ command: GrandMA2Command) -> (lines: [String], events: [Event]) {
        guard let valid = command.validated else { return ([], []) }
        if phase == .ready, queue.isEmpty, let line = GrandMA2Codec.line(for: valid) { return ([line], []) }
        if case .failed = phase { return ([], []) }
        if case .fader(let executor, _) = valid {
            queue.removeAll {
                if case .fader(let other, _) = $0 { return other == executor }
                return false
            }
        }
        queue.append(valid)
        var events: [Event] = []
        while queue.count > Self.maxQueue {
            events.append(.dropped(queue.removeFirst()))
            droppedCount += 1
        }
        return (phase == .ready ? drain() : [], events)
    }

    /// Nhận byte từ MA2: bỏ chuỗi điều khiển Telnet (IAC) và mã màu ANSI, tách dòng, đọc lời đáp.
    public mutating func receive(_ bytes: [UInt8]) -> (lines: [String], events: [Event]) {
        var events: [Event] = []
        var out: [String] = []
        for byte in bytes {
            switch telnet {
            case .command:
                switch byte {
                case 0xFB...0xFE: telnet = .option  // WILL, WONT, DO, DONT + một byte tuỳ chọn
                case 0xFA: telnet = .subnegotiation  // SB … IAC SE
                default: telnet = .data  // IAC IAC (byte 0xFF thật) hay lệnh một byte (NOP, GA…): bỏ
                }
                continue
            case .option:
                telnet = .data
                continue
            case .subnegotiation:
                if byte == 0xFF { telnet = .subnegotiationIAC }
                continue
            case .subnegotiationIAC:
                telnet = byte == 0xF0 ? .data : .subnegotiation
                continue
            case .data:
                break
            }
            switch byte {
            case 0xFF:
                // IAC: không trả lời thương lượng.
                telnet = .command
            case 0x0D, 0x0A:
                let (lines, found) = finishLine()
                out += lines
                events += found
            default:
                if partial.count < Self.maxLineBytes { partial.append(byte) }
            }
        }
        return (out, events)
    }

    /// Đã ``loginQuietSeconds`` mà chưa có lời đáp đăng nhập rõ ràng: coi như đã vào và gửi hàng chờ.
    public mutating func quietElapsed() -> [String] {
        guard phase == .loggingIn else { return [] }
        phase = .ready
        return drain()
    }

    private mutating func finishLine() -> ([String], [Event]) {
        defer { partial = [] }
        guard !partial.isEmpty else { return ([], []) }
        let text = Self.stripANSI(String(decoding: partial, as: UTF8.self))
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return ([], []) }
        let lower = text.lowercased()
        switch phase {
        case .loggingIn:
            if Self.loginFailures.contains(where: lower.contains) {
                phase = .failed(.password)
                queue = []
                return ([], [.loginRejected(text)])
            }
            // Lúc vừa nối MA2 hiện như đã vào bằng khách (Guest) mà chưa phải: không tính dòng đó.
            if Self.loginSuccess.contains(where: lower.contains), !lower.contains("guest") {
                phase = .ready
                return (drain(), [.loggedIn])
            }
        case .ready:
            if Self.commandErrors.contains(where: lower.contains) { return ([], [.commandRejected(text)]) }
        case .connecting, .failed:
            break
        }
        return ([], [])
    }

    private mutating func drain() -> [String] {
        let lines = queue.compactMap(GrandMA2Codec.line(for:))
        queue = []
        return lines
    }

    static let loginSuccess = ["logged in as", "logged in"]
    static let loginFailures = ["login failed", "invalid password", "wrong password", "unknown user", "not allowed"]
    static let commandErrors = ["error", "illegal", "unknown command"]

    /// Bỏ chuỗi `ESC [ … chữ`.
    static func stripANSI(_ text: String) -> String {
        var result = ""
        var iterator = text.unicodeScalars.makeIterator()
        while let scalar = iterator.next() {
            guard scalar == "\u{1B}" else {
                result.unicodeScalars.append(scalar)
                continue
            }
            guard let next = iterator.next(), next == "[" else { continue }
            while let code = iterator.next() {
                if (0x40...0x7E).contains(code.value) { break }
            }
        }
        return result
    }
}

/// Trần nhịp gửi cần gạt ra grandMA2 (TL.13 mục 4.4): tối đa ``maxPerSecond`` lệnh mỗi thiết bị; giá trị đến dày
/// hơn thì giữ lại giá trị mới nhất, gửi khi tới lượt.
public struct GrandMA2FaderThrottle: Sendable {
    public static let maxPerSecond = 20.0
    private var lastSent: Double?
    public private(set) var pending: GrandMA2Command?

    public init() {}

    /// Lệnh đến lúc `now` (giây): trả lệnh gửi ngay, hay `nil` khi phải chờ (gọi ``tick(now:)`` sau).
    public mutating func offer(_ command: GrandMA2Command, now: Double) -> GrandMA2Command? {
        if let lastSent, now - lastSent < 1 / Self.maxPerSecond {
            pending = command
            return nil
        }
        lastSent = now
        pending = nil
        return command
    }

    /// Hết khoảng chờ: trả lệnh đang giữ (nếu có).
    public mutating func tick(now: Double) -> GrandMA2Command? {
        guard let pending else { return nil }
        if let lastSent, now - lastSent < 1 / Self.maxPerSecond { return nil }
        lastSent = now
        self.pending = nil
        return pending
    }
}
