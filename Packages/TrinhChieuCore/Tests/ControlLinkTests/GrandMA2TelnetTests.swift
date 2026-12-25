import CoreModel
import Foundation
import Testing

@testable import ControlLink

@Suite("TL.13: grandMA2 qua Telnet")
struct GrandMA2TelnetTests {
    static let exec = GrandMA2Command.Executor(page: 1, number: 5)

    @Test("Dòng lệnh dựng sẵn, cue có phần lẻ, fader kẹp và làm tròn")
    func lines() {
        #expect(GrandMA2Codec.line(for: .go(Self.exec)) == "Go Executor 1.5\r\n")
        #expect(GrandMA2Codec.line(for: .goBack(Self.exec)) == "GoBack Executor 1.5\r\n")
        #expect(GrandMA2Codec.line(for: .off(Self.exec)) == "Off Executor 1.5\r\n")
        #expect(GrandMA2Codec.line(for: .gotoCue(cue: 3, Self.exec)) == "Goto Cue 3 Executor 1.5\r\n")
        #expect(GrandMA2Codec.line(for: .gotoCue(cue: 3.5, Self.exec)) == "Goto Cue 3.5 Executor 1.5\r\n")
        #expect(GrandMA2Codec.line(for: .gotoCue(cue: 0, Self.exec)) == nil)
        #expect(GrandMA2Codec.line(for: .fader(Self.exec, percent: 60)) == "Executor 1.5 At 60\r\n")
        #expect(GrandMA2Codec.line(for: .fader(Self.exec, percent: 140)) == "Executor 1.5 At 100\r\n")
        #expect(GrandMA2Codec.line(for: .fader(Self.exec, percent: 33.333)) == "Executor 1.5 At 33.3\r\n")
        #expect(GrandMA2Codec.line(for: .fader(Self.exec, percent: .nan)) == nil)
        #expect(GrandMA2Codec.line(for: .macro(3)) == "Go Macro 3\r\n")
        #expect(GrandMA2Codec.line(for: .macro(0)) == nil)
        #expect(GrandMA2Codec.line(for: .go(.init(page: 1, number: 0))) == nil)
        #expect(GrandMA2Codec.line(for: .raw("  Blackout  ")) == "Blackout\r\n")
    }

    @Test("Dòng gõ tay bị từ chối khi xuống dòng, nháy lẻ, dài quá, rỗng")
    func rawRejected() {
        #expect(GrandMA2Command.raw("Go\r\nOff").validated == nil)
        #expect(GrandMA2Command.raw("Label Group 1 \"Bục").validated == nil)
        #expect(GrandMA2Command.raw(String(repeating: "x", count: 201)).validated == nil)
        #expect(GrandMA2Command.raw("   ").validated == nil)
        #expect(GrandMA2Command.raw("Label Group 1 \"Bục\"").validated != nil)
    }

    @Test("Bỏ hàng chờ khi lần gửi đã báo lỗi; nối lại không chạy lệnh cũ")
    func discardQueue() {
        var session = GrandMA2Session(user: "telnet", password: "pw")
        _ = session.send(.go(Self.exec))
        _ = session.send(.off(Self.exec))
        #expect(session.discardQueue() == 2)
        _ = session.connected()
        #expect(session.quietElapsed().isEmpty)
        #expect(session.phase == .ready)
    }

    @Test("Đăng nhập hỏng rồi bắt đầu lại thì đăng nhập lại được")
    func restartAfterLoginFailure() {
        var session = GrandMA2Session(user: "telnet", password: "sai")
        _ = session.connected()
        _ = session.receive(Array("Login failed\r\n".utf8))
        #expect(session.phase == .failed(.password))
        session.restart()
        #expect(session.phase == .connecting)
        #expect(session.connected().first?.hasPrefix("Login") == true)
        #expect(session.phase == .loggingIn)
    }

    @Test("Executor đọc từ chữ")
    func executorParsing() {
        #expect(GrandMA2Command.Executor(parsing: "1.5") == .init(page: 1, number: 5))
        #expect(GrandMA2Command.Executor(parsing: "7") == .init(page: 1, number: 7))
        #expect(GrandMA2Command.Executor(parsing: "2.0") == nil)
        #expect(GrandMA2Command.Executor(parsing: "a.b") == nil)
        #expect(GrandMA2Command.Executor(parsing: "1.2.3") == nil)
    }

    @Test("Dòng đăng nhập: có nháy hay ký tự điều khiển thì không dựng")
    func login() {
        #expect(GrandMA2Codec.loginLine(user: "telnet", password: "abc") == "Login \"telnet\" \"abc\"\r\n")
        #expect(GrandMA2Codec.loginLine(user: "telnet", password: "") == "Login \"telnet\" \"\"\r\n")
        #expect(GrandMA2Codec.loginLine(user: "", password: "x") == nil)
        #expect(GrandMA2Codec.loginLine(user: "a\"b", password: "x") == nil)
        #expect(GrandMA2Codec.loginLine(user: "a", password: "x\ny") == nil)
    }

    static func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

    @Test("Lời chào có IAC và ANSI, dòng khách không tính; đăng nhập được thì gửi hàng chờ đúng thứ tự")
    func loginSuccess() {
        var session = GrandMA2Session(user: "telnet", password: "pw")
        #expect(session.send(.go(Self.exec)).lines.isEmpty)
        #expect(session.send(.macro(2)).lines.isEmpty)
        #expect(session.connected() == ["Login \"telnet\" \"pw\"\r\n"])
        let banner: [UInt8] = [0xFF, 0xFB, 0x01] + Self.bytes("\u{1B}[32mWelcome\u{1B}[0m\r\nLogged in as Guest\r\n")
        let first = session.receive(banner)
        #expect(first.lines.isEmpty && first.events.isEmpty)
        #expect(session.phase == .loggingIn)
        let reply = session.receive(Self.bytes("\u{1B}[1mLogged in as User telnet\u{1B}[0m\r\n"))
        #expect(reply.events == [.loggedIn])
        #expect(reply.lines == ["Go Executor 1.5\r\n", "Go Macro 2\r\n"])
        #expect(session.phase == .ready)
        #expect(session.send(.off(Self.exec)).lines == ["Off Executor 1.5\r\n"])
    }

    @Test("D30: IAC một byte (NOP, GA), IAC IAC và SB…SE không ăn mất chữ của dòng đăng nhập")
    func telnetCommandsKeepText() {
        var session = GrandMA2Session(user: "telnet", password: "pw")
        _ = session.connected()
        let bytes: [UInt8] =
            [0xFF, 0xF1] + Self.bytes("Lo") + [0xFF, 0xFA, 0x18, 0x01, 0xFF, 0xF0]
            + Self.bytes("gged in as User telnet")
            + [0xFF, 0xF9] + Self.bytes("\r\n")
        #expect(session.receive(bytes).events == [.loggedIn])
    }

    @Test("Đăng nhập sai: phiên hỏng mức mật khẩu, bỏ hàng chờ, không gửi gì nữa")
    func loginFailure() {
        var session = GrandMA2Session(user: "telnet", password: "sai")
        _ = session.send(.go(Self.exec))
        _ = session.connected()
        let reply = session.receive(Self.bytes("Login failed\r\n"))
        #expect(reply.events == [.loginRejected("Login failed")])
        #expect(session.phase == .failed(.password))
        #expect(session.queue.isEmpty)
        #expect(session.send(.go(Self.exec)).lines.isEmpty)
        session.disconnected()
        #expect(session.phase == .failed(.password))
    }

    @Test("Tên không gửi được thì hỏng ngay")
    func badUser() {
        var session = GrandMA2Session(user: "a\"b", password: "")
        #expect(session.connected().isEmpty)
        #expect(session.phase == .failed(.password))
    }

    @Test("Không có lời đáp: quietElapsed coi như đã vào")
    func quiet() {
        var session = GrandMA2Session(user: "administrator", password: "")
        _ = session.connected()
        _ = session.send(.go(Self.exec))
        #expect(session.quietElapsed() == ["Go Executor 1.5\r\n"])
        #expect(session.phase == .ready)
        #expect(session.quietElapsed().isEmpty)
    }

    @Test("Lệnh bị MA2 từ chối: báo, phiên vẫn dùng được")
    func rejected() {
        var session = GrandMA2Session(user: "administrator", password: "")
        _ = session.connected()
        _ = session.quietElapsed()
        let reply = session.receive(Self.bytes("Error #72: COMMAND NOT EXECUTED\n"))
        #expect(reply.events == [.commandRejected("Error #72: COMMAND NOT EXECUTED")])
        #expect(session.phase == .ready)
    }

    @Test("Hàng chờ đầy bỏ lệnh cũ nhất; fader cùng executor chỉ giữ giá trị mới nhất")
    func queueAndCoalesce() {
        var session = GrandMA2Session(user: "administrator", password: "")
        for number in 1...20 { _ = session.send(.go(.init(number: number))) }
        #expect(session.queue.count == GrandMA2Session.maxQueue)
        #expect(session.droppedCount == 4)
        #expect(session.queue.first == .go(.init(number: 5)))

        var faders = GrandMA2Session(user: "administrator", password: "")
        _ = faders.send(.fader(Self.exec, percent: 10))
        _ = faders.send(.fader(.init(number: 6), percent: 20))
        _ = faders.send(.fader(Self.exec, percent: 30))
        #expect(faders.queue == [.fader(.init(number: 6), percent: 20), .fader(Self.exec, percent: 30)])
    }

    @Test("Mất kết nối giữ hàng chờ, nối lại đăng nhập lại")
    func reconnect() {
        var session = GrandMA2Session(user: "administrator", password: "")
        _ = session.connected()
        _ = session.quietElapsed()
        session.disconnected()
        #expect(session.phase == .connecting)
        #expect(session.send(.go(Self.exec)).lines.isEmpty)
        #expect(session.connected().count == 1)
        #expect(session.quietElapsed() == ["Go Executor 1.5\r\n"])
    }

    @Test("Rác ngẫu nhiên 10.000 gói không làm hỏng phiên, dòng dài bị cắt")
    func fuzz() {
        var generator = SplitMix(seed: 0x13A2)
        var session = GrandMA2Session(user: "administrator", password: "")
        _ = session.connected()
        _ = session.quietElapsed()
        for _ in 0..<10_000 {
            let count = Int(generator.next() % 64)
            let packet = (0..<count).map { _ in UInt8(truncatingIfNeeded: generator.next()) }
            _ = session.receive(packet)
        }
        _ = session.receive(Array(repeating: 0x41, count: 5_000) + [0x0A])
        #expect(session.phase == .ready)
        #expect(session.send(.go(Self.exec)).lines == ["Go Executor 1.5\r\n"])
    }

    @Test("Trần 20 lệnh cần gạt mỗi giây, giữ giá trị mới nhất")
    func throttle() {
        var throttle = GrandMA2FaderThrottle()
        #expect(throttle.offer(.fader(Self.exec, percent: 1), now: 0) != nil)
        #expect(throttle.offer(.fader(Self.exec, percent: 2), now: 0.01) == nil)
        #expect(throttle.offer(.fader(Self.exec, percent: 3), now: 0.02) == nil)
        #expect(throttle.tick(now: 0.03) == nil)
        #expect(throttle.tick(now: 0.06) == .fader(Self.exec, percent: 3))
        #expect(throttle.tick(now: 0.2) == nil)
    }

    @Test("Mô hình: khứ hồi JSON, loại lạ bị bỏ riêng, đích lệnh đúng loại")
    func model() throws {
        let device = ExternalDevice(
            name: "MA2 PC", link: .grandMA2(host: "192.168.1.20", port: 30000, user: "telnet"))
        let data = try JSONEncoder().encode([device])
        #expect(ExternalDevice.decodeList(data) == [device])
        let legacy = #"[{"id":"\#(UUID())","name":"x","link":{"type":"grandMA2","host":"10.0.0.2"}}]"#
        let decoded = ExternalDevice.decodeList(Data(legacy.utf8))
        #expect(decoded.first?.link == .grandMA2(host: "10.0.0.2", port: 30000, user: "administrator"))
        let unknown = #"[{"id":"\#(UUID())","name":"x","link":{"type":"grandMA9"}}]"#
        #expect(ExternalDevice.decodeList(Data(unknown.utf8)).isEmpty)

        let commands: [DeviceCommand] = [
            .grandMA2(.go(Self.exec)), .grandMA2(.gotoCue(cue: 2.5, Self.exec)),
            .grandMA2(.fader(Self.exec, percent: 40)), .grandMA2(.macro(9)), .grandMA2(.raw("Blackout")),
            .grandMA2(.goBack(Self.exec)), .grandMA2(.off(Self.exec)),
        ]
        for command in commands {
            let round = try JSONDecoder().decode(DeviceCommand.self, from: JSONEncoder().encode(command))
            #expect(round == command)
        }
        #expect(device.link.accepts(.grandMA2(.go(Self.exec))))
        #expect(!device.link.accepts(.pjlink(.powerOn)))
        #expect(DeviceCommand.grandMA2(.go(Self.exec)).summary == "grandMA2: Go Executor 1.5")
        #expect(DeviceCommand.grandMA2(.raw("a\nb")).validated == nil)
    }
}

/// Bộ sinh số giả ngẫu nhiên có hạt giống, để test lặp lại được.
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
