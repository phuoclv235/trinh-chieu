import Foundation
import Lighting
import Testing

@testable import LightingIO

#if canImport(Glibc)
    import Glibc
#elseif canImport(Darwin)
    import Darwin
#endif

/// Cặp cổng giả `openpty`: đầu `path` cho Hệ thống mở, đầu `master` giả làm dây.
final class FakeSerialCable: @unchecked Sendable {
    let master: Int32
    let slave: Int32
    let path: String
    private let lock = NSLock()
    private var closed = false

    init?() {
        var master: Int32 = -1
        var slave: Int32 = -1
        var name = [CChar](repeating: 0, count: 128)
        guard openpty(&master, &slave, &name, nil, nil) == 0 else { return nil }
        self.master = master
        self.slave = slave
        path = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let flags = fcntl(master, F_GETFL, 0)
        _ = fcntl(master, F_SETFL, flags | O_NONBLOCK)
    }

    /// Đọc những byte Hệ thống đã ghi.
    func drain() -> [UInt8] {
        var all: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while true {
            let count = buffer.withUnsafeMutableBytes { read(master, $0.baseAddress, $0.count) }
            if count <= 0 { break }
            all += buffer.prefix(count)
        }
        return all
    }

    func write(_ bytes: [UInt8]) {
        _ = bytes.withUnsafeBytes { rawWrite(master, $0.baseAddress, $0.count) }
    }

    /// Rút dây: đóng cả hai đầu.
    func unplug() {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        closed = true
        close(master)
        close(slave)
    }

    deinit { unplug() }
}

private func rawWrite(_ fd: Int32, _ pointer: UnsafeRawPointer?, _ count: Int) -> Int {
    #if canImport(Glibc)
        return Glibc.write(fd, pointer, count)
    #else
        return Darwin.write(fd, pointer, count)
    #endif
}

/// Danh sách cổng giả đổi được giữa các lần dò.
final class PortList: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [String]
    private var failing = false
    private var asked: [String] = []
    private let answers: [String: String]

    init(_ paths: [String] = [], answers: [String: String] = [:]) {
        self.paths = paths
        self.answers = answers
    }

    func set(_ paths: [String], failing: Bool = false) {
        lock.lock()
        self.paths = paths
        self.failing = failing
        lock.unlock()
    }

    func list() throws -> [String] {
        lock.lock()
        defer { lock.unlock() }
        if failing { throw DMXIOError(kind: .other, code: 0, operation: "liệt kê") }
        return paths
    }

    func query(_ path: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        asked.append(path)
        return answers[path]
    }

    var queried: [String] {
        lock.lock()
        defer { lock.unlock() }
        return asked
    }
}

private func candidate(_ name: String, serial: String? = nil) -> DMXCableCandidate {
    DMXCableCandidate(name: name, path: "/dev/cu.usbserial-\(name)", serial: serial)
}

@Suite("Dây USB-DMX: hỏi số máy, chọn dây, dò cổng", .serialized)
struct DMXCableTests {
    @Test("Gói hỏi số máy và đọc trả lời: đúng, dây chưa ghi số, cụt, rác, sai nhãn")
    func serialPackets() {
        #expect(EnttecProPacket.serialRequest() == [0x7E, 0x0A, 0x00, 0x00, 0xE7])
        // Số máy 02345678: BCD, byte thấp trước.
        let reply: [UInt8] = [0x7E, 0x0A, 0x04, 0x00, 0x78, 0x56, 0x34, 0x02, 0xE7]
        #expect(EnttecProPacket.parseSerialReply(reply) == "2345678")
        #expect(EnttecProPacket.parseSerialReply([0x01, 0x7E] + reply) == "2345678")
        #expect(EnttecProPacket.parseSerialReply([0x7E, 0x0A, 0x04, 0x00, 0xFF, 0xFF, 0xFF, 0x0F, 0xE7]) == "")
        #expect(EnttecProPacket.parseSerialReply([0x7E, 0x0A, 0x04, 0x00, 0, 0, 0, 0, 0xE7]) == "0")
        #expect(EnttecProPacket.parseSerialReply(Array(reply.prefix(7))) == nil)
        #expect(EnttecProPacket.parseSerialReply([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]) == nil)
        #expect(EnttecProPacket.parseSerialReply([0x7E, 0x06, 0x04, 0x00, 1, 2, 3, 4, 0xE7]) == nil)
        #expect(EnttecProPacket.parseSerialReply([0x7E, 0x0A, 0x04, 0x00, 0xAB, 2, 3, 4, 0xE7]) == nil)
        #expect(EnttecProPacket.parseSerialReply([]) == nil)
    }

    @Test("Tên dây theo đường dẫn cổng")
    func names() {
        #expect(DMXCableCandidate.name(forPath: "/dev/cu.usbserial-EN123456") == "EN123456")
        #expect(DMXCableCandidate.name(forPath: "/dev/ttyUSB0") == "0")
        #expect(DMXCableCandidate.name(forPath: "/dev/pts/7") == "7")
    }

    @Test("Chọn dây: mọi nhánh của TL.5 mục 3.3")
    func resolver() {
        let resolve = DMXCableResolver.resolve
        #expect(resolve([], .automatic, [], nil) == .none)
        let answered = candidate("EN1", serial: "1")
        let strange = candidate("ABC")
        #expect(resolve([answered], .automatic, [], nil) == .use(answered))
        #expect(resolve([answered, strange], .automatic, [], nil) == .use(answered))
        #expect(resolve([strange], .automatic, [], nil) == .needsConfirmation([strange]))
        #expect(resolve([strange], .automatic, ["ABC"], nil) == .use(strange))
        let second = candidate("EN2", serial: "2")
        #expect(resolve([answered, second], .automatic, [], nil) == .ambiguous([answered, second]))
        #expect(resolve([answered, second], .automatic, [], "EN2") == .use(second))
        // Dây cố định: dùng đúng dây đó; vắng thì chờ, không lấy dây khác.
        #expect(resolve([answered, second], .fixed("EN2"), [], nil) == .use(second))
        #expect(resolve([answered], .fixed("EN2"), [], nil) == .missing("EN2"))
        // Đang dùng mà rút: giữ lựa chọn; cắm sang cổng khác (tên mới) vẫn nhận nếu là dây xác nhận duy nhất.
        #expect(resolve([strange], .automatic, [], "EN1") == .missing("EN1"))
        let moved = candidate("EN1-b", serial: "1")
        #expect(resolve([moved], .automatic, [], "EN1") == .use(moved))
        #expect(resolve([answered], .automatic, [], nil).selected == answered)
        #expect(CableResolution.none.selected == nil)
    }

    @Test("Hỏi số máy qua cổng giả: trả lời đúng, cụt, rác, im lặng (hết 300 ms không treo)")
    func queryOverPseudoTerminal() async {
        let failures = await offPool { Self.queryOverPseudoTerminalBody() }
        #expect(failures.isEmpty, "\(failures)")
    }

    /// Chạy trên luồng riêng: phép hỏi chờ thật tới 300 ms, không được chiếm luồng của bể hợp tác (CI-14).
    private static func queryOverPseudoTerminalBody() -> [String] {
        var failures: [String] = []
        let reply: [UInt8] = [0x7E, 0x0A, 0x04, 0x00, 0x21, 0x43, 0x65, 0x00, 0xE7]
        for (bytes, expected) in [
            (reply, Optional("654321")), (Array(reply.prefix(6)), nil), ([0x55, 0x66, 0x77], nil), ([], nil),
        ] as [([UInt8], String?)] {
            guard let cable = FakeSerialCable() else {
                failures.append("không mở được openpty")
                return failures
            }
            let responder = Thread {
                let deadline = monotonicSeconds() + 1
                var got: [UInt8] = []
                while monotonicSeconds() < deadline, got.count < 5 {
                    got += cable.drain()
                    usleep(1_000)
                }
                if got == EnttecProPacket.serialRequest(), !bytes.isEmpty { cable.write(bytes) }
            }
            responder.start()
            let start = monotonicSeconds()
            let serial = DMXCableMonitor.querySerial(path: cable.path)
            check(serial == expected, &failures)
            check(monotonicSeconds() - start < 0.6, &failures)
            cable.unplug()
        }
        check(DMXCableMonitor.querySerial(path: "/dev/khong-co") == nil, &failures)
        return failures
    }

    @Test("Bộ dò: thêm, bớt cổng; hỏi cổng mới một lần; không hỏi cổng đang giữ; liệt kê lỗi không làm dừng")
    func monitor() {
        let ports = PortList(["/dev/cu.usbserial-A"], answers: ["/dev/cu.usbserial-A": "11"])
        let box = CableBox()
        let monitor = DMXCableMonitor(box: box, list: { try ports.list() }, query: { ports.query($0) })
        monitor.scanNow()
        #expect(box.candidates == [DMXCableCandidate(name: "A", path: "/dev/cu.usbserial-A", serial: "11")])
        monitor.scanNow()
        #expect(ports.queried == ["/dev/cu.usbserial-A"])

        // Cổng đang được đường gửi giữ: không hỏi.
        box.select(DMXCableCandidate(name: "B", path: "/dev/cu.usbserial-B", serial: "22"))
        ports.set(["/dev/cu.usbserial-A", "/dev/cu.usbserial-B"])
        monitor.scanNow()
        #expect(ports.queried == ["/dev/cu.usbserial-A"])
        #expect(box.candidates.map(\.name) == ["A", "B"])

        // Liệt kê lỗi: giữ kết quả cũ, bộ dò chạy tiếp.
        ports.set([], failing: true)
        monitor.scanNow()
        #expect(box.candidates.count == 2)
        ports.set([])
        monitor.scanNow()
        #expect(box.candidates.isEmpty)
        // Cắm lại thì hỏi lại.
        box.select(nil)
        ports.set(["/dev/cu.usbserial-A"])
        monitor.scanNow()
        #expect(ports.queried == ["/dev/cu.usbserial-A", "/dev/cu.usbserial-A"])
        #expect(box.path(for: "A") == nil)
        box.select(box.candidates.first)
        #expect(box.path(for: "A") == "/dev/cu.usbserial-A")
        #expect(box.path(for: "B") == nil)
    }

    @Test("Bộ dò chạy nền: gọi lại khi đổi cổng, dừng thì thôi dò")
    func monitorLoop() async {
        let failures = await offPool { Self.monitorLoopBody() }
        #expect(failures.isEmpty, "\(failures)")
    }

    private static func monitorLoopBody() -> [String] {
        var failures: [String] = []
        let ports = PortList()
        let changes = Counter()
        let monitor = DMXCableMonitor(interval: 0.02, list: { try ports.list() }, query: { _ in nil })
        monitor.start { changes.increment() }
        monitor.start()
        check(monitor.isRunning, &failures)
        check(waitUntil(1) { monitor.box.scanCount >= 2 }, &failures)
        ports.set(["/dev/ttyUSB0"])
        check(waitUntil(1) { monitor.box.candidates.count == 1 }, &failures)
        check(waitUntil(1) { changes.value >= 2 }, &failures)
        monitor.stop()
        check(!monitor.isRunning, &failures)
        let scans = monitor.box.scanCount
        Thread.sleep(forTimeInterval: 0.1)
        check(monitor.box.scanCount <= scans + 1, &failures)
        return failures
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

/// Chạy việc chờ thật (`Thread.sleep`, `usleep`) trên một luồng riêng để không chiếm luồng của bể hợp tác, làm test hẹn
/// giờ của module khác chạy song song bị trễ (docs/nhat-ky-loi-ci.md CI-14).
func offPool<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
        let worker = Thread { continuation.resume(returning: body()) }
        worker.start()
    }
}

/// Ghi lỗi khi chạy ngoài ngữ cảnh test (luồng riêng); test kiểm danh sách sau.
func check(_ condition: Bool, _ failures: inout [String], line: Int = #line) {
    if !condition { failures.append("DMXCableTests.swift:\(line)") }
}
