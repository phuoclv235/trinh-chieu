import CorruptCorpus
import Foundation
import Lighting
import Testing

@testable import LightingIO

/// Đường gửi giả: ghi lại mọi khung kèm giờ gửi.
final class RecordingTransport: DMXTransport, @unchecked Sendable {
    struct Sent {
        var time: Double
        var sequence: UInt8
        var slots: [UInt8]
    }

    private let lock = NSLock()
    private var log: [Sent] = []
    private var closedWith: Bool?

    var health: TransportHealth { .ok }

    func send(frame: UniverseFrame, sequence: UInt8) {
        lock.lock()
        log.append(Sent(time: monotonicSeconds(), sequence: sequence, slots: frame.slots))
        lock.unlock()
    }

    func close(sendFinal: Bool) {
        lock.lock()
        closedWith = sendFinal
        lock.unlock()
    }

    var sent: [Sent] {
        lock.lock()
        defer { lock.unlock() }
        return log
    }

    var closed: Bool? {
        lock.lock()
        defer { lock.unlock() }
        return closedWith
    }
}

/// Giữ các đường gửi giả mà runner tạo, theo mã đường xuất.
final class TransportBox: @unchecked Sendable {
    private let lock = NSLock()
    private var made: [UUID: [RecordingTransport]] = [:]

    func make(_ route: OutputRoute) -> (any DMXTransport)? {
        let transport = RecordingTransport()
        lock.lock()
        made[route.id, default: []].append(transport)
        lock.unlock()
        return transport
    }

    func all(_ id: UUID) -> [RecordingTransport] {
        lock.lock()
        defer { lock.unlock() }
        return made[id] ?? []
    }

    func latest(_ id: UUID) -> RecordingTransport? { all(id).last }
}

/// Giàn một đèn RGB 4 kênh (độ sáng, đỏ, lục, lam) ở 1.001.
enum RunnerRig {
    static let fixtureID = UUID(uuidString: "00000000-0000-4000-8000-000000000101") ?? UUID()
    static let routeA = UUID(uuidString: "00000000-0000-4000-8000-000000000201") ?? UUID()
    static let routeB = UUID(uuidString: "00000000-0000-4000-8000-000000000202") ?? UUID()
    static let profile = BuiltInProfiles.byID[BuiltInProfiles.rgb]

    static func rig(routes: [OutputRoute]) -> LightRig {
        let modeID = profile?.modes[1].id ?? UUID()
        return LightRig(
            name: "Thử",
            fixtures: [
                Fixture(
                    id: fixtureID, number: 1, name: "RGB", profileID: BuiltInProfiles.rgb, modeID: modeID,
                    address: DMXAddress(universe: 1, channel: 1))
            ], routes: routes)
    }

    static func defaultRoutes() -> [OutputRoute] {
        [OutputRoute(id: routeA, universe: 1, destination: .sacn(universe: 1, unicastHost: nil, priority: 100))]
    }

    /// Ảnh chụp: nguồn mờ độ sáng lên 1 và màu đỏ trong `fade` giây, bắt đầu `at`.
    static func snapshot(
        revision: UInt64, routes: [OutputRoute] = defaultRoutes(), at: Double? = nil, fade: Double = 0
    ) -> LightingSnapshot {
        var sources: [ActiveSource] = []
        if let at {
            sources.append(
                ActiveSource(
                    activatedAt: at,
                    values: [
                        AttributeKey(fixtureID: fixtureID, attribute: .dimmer): .level(1),
                        AttributeKey(fixtureID: fixtureID, attribute: .color): .color(
                            LightColor(red: 1, green: 0, blue: 0)),
                    ], fadeIn: fade))
        }
        var profiles: [UUID: FixtureProfile] = [:]
        if let profile { profiles[profile.id] = profile }
        return LightingSnapshot(revision: revision, rig: rig(routes: routes), profiles: profiles, sources: sources)
    }
}

/// Chờ tới khi điều kiện đúng (tối đa `timeout` giây).
/// Sai lệch cho phép khi đo quãng mờ bằng đồng hồ thật (CI-28): máy CI dùng chung có nhịp gửi tới muộn 0,1 tới 0,15 giây.
enum LightingFadeTolerance {
    /// Khung đủ sáng được ra muộn tối đa ngần này (máy CI dùng chung, nhân hệ số TSan như CI-14).
    static var late: Double { 0.3 * CorpusBudget.timeFactor }

    /// Khung giữa quãng mờ 1 giây đúng mức theo thời điểm nó thật sự đi ra (không theo giờ danh nghĩa): nhịp tới muộn
    /// chỉ làm khung ra muộn, mức vẫn phải khớp thời điểm đó, lệch tối đa một nhịp cộng 10 bậc.
    static func midLevelMatches(level: UInt8, at time: Double, fadeStart: Double) -> Bool {
        let progress = min(max(time - fadeStart, 0), 1)
        let slack = 255 * LightingRunner.interval + 10
        return abs(Double(level) - 255 * progress) <= slack * CorpusBudget.timeFactor
    }
}

func waitUntil(_ timeout: Double, _ condition: () -> Bool) -> Bool {
    let deadline = monotonicSeconds() + timeout
    while monotonicSeconds() < deadline {
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.005)
    }
    return condition()
}

@Suite("Vòng gửi đèn", .serialized)
struct LightingRunnerTests {
    @Test("sACN và Art-Net qua 127.0.0.1: mỗi nhịp một khung mỗi đường, không gửi dồn, số thứ tự liền, đúng quãng mờ")
    func loopback() throws {
        let sacnReceiver = try UDPReceiver(port: 0, bindAddress: "127.0.0.1")
        let artReceiver = try UDPReceiver(port: 0, bindAddress: "127.0.0.1")
        let sacnPort = sacnReceiver.port
        let artPort = artReceiver.port
        let routes = [
            OutputRoute(
                id: RunnerRig.routeA, universe: 1,
                destination: .sacn(universe: 1, unicastHost: "127.0.0.1", priority: 100)),
            OutputRoute(id: RunnerRig.routeB, universe: 1, destination: .artNet(host: "127.0.0.1", portAddress: 0)),
        ]
        let runner = LightingRunner { route in
            switch route.destination {
            case .sacn(_, let host, let priority):
                SACNTransport(
                    universe: route.universe, unicastHost: host, priority: priority,
                    cid: [UInt8](repeating: 7, count: 16), port: sacnPort)
            case .artNet(let host, let portAddress):
                ArtNetTransport(host: host, portAddress: portAddress, port: artPort)
            case .enttecPro:
                nil
            }
        }
        runner.submit(RunnerRig.snapshot(revision: 1, routes: routes, at: runner.now(), fade: 1))
        let started = monotonicSeconds()
        runner.start()
        // Luồng test bị chặn suốt 2 giây: vòng gửi vẫn chạy đều trên luồng riêng.
        Thread.sleep(forTimeInterval: 2)
        runner.stop(mode: .hold)
        let elapsed = monotonicSeconds() - started
        #expect(waitUntil(1) { !runner.isRunning })

        var sacn: [[UInt8]] = []
        while let packet = sacnReceiver.receive(timeout: 0.2) { sacn.append(packet.bytes) }
        var art: [[UInt8]] = []
        while let packet = artReceiver.receive(timeout: 0.2) { art.append(packet.bytes) }
        // Đếm theo thời gian thật đã trôi và số nhịp của chính vòng gửi, không theo 2 giây danh nghĩa: máy CI dùng chung
        // có lúc chỉ cho luồng gửi chạy 50 đến 60 nhịp trong 2 giây (CI-28). Mỗi nhịp đúng một khung mỗi đường; không bao
        // giờ nhiều hơn số nhịp lý thuyết (không gửi bù dồn); ít nhất một nửa nhịp lý thuyết.
        let ticks = runner.tickCount
        let nominal = Int((elapsed / LightingRunner.interval).rounded(.up)) + 1
        #expect(abs(sacn.count - ticks) <= 1, "sACN: \(sacn.count) khung, \(ticks) nhịp")
        #expect(abs(art.count - ticks) <= 1, "Art-Net: \(art.count) khung, \(ticks) nhịp")
        #expect(ticks <= nominal, "\(ticks) nhịp trong \(elapsed) giây")
        #expect(ticks >= nominal / 2, "\(ticks) nhịp trong \(elapsed) giây")

        let sacnSequences = sacn.map { $0[111] }
        #expect(zip(sacnSequences, sacnSequences.dropFirst()).allSatisfy { $1 == $0 &+ 1 })
        let artSequences = art.map { $0[12] }
        #expect(zip(artSequences, artSequences.dropFirst()).allSatisfy { $1 == ArtNetPacket.nextSequence($0) })

        // Kênh 1 (độ sáng) của sACN ở byte 126; Art-Net ở byte 18. Tăng dần rồi đứng ở 255; màu đỏ đủ.
        let dimmers = sacn.map { $0[126] }
        #expect(zip(dimmers, dimmers.dropFirst()).allSatisfy { $1 >= $0 })
        #expect(dimmers.first.map { $0 < 30 } == true)
        #expect(dimmers.last == 255)
        #expect(sacn.last.map { Array($0[127...129]) } == [255, 0, 0])
        #expect(art.last.map { Array($0[18...21]) } == [255, 255, 0, 0])
    }

    @Test("Quãng mờ 1 giây hoàn tất đúng giờ dù luồng gọi bị chặn")
    func fadeTiming() {
        let box = TransportBox()
        let runner = LightingRunner(makeTransport: box.make)
        let start = runner.now()
        runner.submit(RunnerRig.snapshot(revision: 1, at: start, fade: 1))
        runner.start()
        Thread.sleep(forTimeInterval: 1.5)
        runner.stop(mode: .hold)
        #expect(waitUntil(1) { !runner.isRunning })
        let sent = box.latest(RunnerRig.routeA)?.sent ?? []
        let full = sent.first { $0.slots[0] == 255 }
        #expect(full != nil)
        // Không bao giờ đủ sáng sớm hơn một nhịp; trễ cho phép rộng vì máy CI dùng chung có nhịp tới muộn (CI-28).
        if let full {
            let elapsed = full.time - start
            #expect(elapsed >= 1 - LightingRunner.interval - 0.005, "đủ sáng sớm: \(elapsed) giây")
            #expect(elapsed < 1 + LightingFadeTolerance.late, "đủ sáng muộn: \(elapsed) giây")
        }
        // Giữa chừng ~nửa sáng.
        let middle = sent.min { abs($0.time - start - 0.5) < abs($1.time - start - 0.5) }
        if let middle {
            #expect(
                LightingFadeTolerance.midLevelMatches(level: middle.slots[0], at: middle.time, fadeStart: start),
                "giữa chừng \(middle.slots[0]) lúc \(middle.time - start) giây")
        }
    }

    @Test("Chưa có ảnh chụp, hoặc ảnh chụp chưa có nguồn: không gói nào đi ra")
    func silentUntilArmed() {
        let box = TransportBox()
        let runner = LightingRunner(makeTransport: box.make)
        runner.start()
        Thread.sleep(forTimeInterval: 0.5)
        #expect(box.all(RunnerRig.routeA).isEmpty)
        runner.submit(RunnerRig.snapshot(revision: 1))
        Thread.sleep(forTimeInterval: 0.5)
        #expect(box.latest(RunnerRig.routeA)?.sent.isEmpty == true)
        #expect(runner.tickCount > 20)
        runner.submit(RunnerRig.snapshot(revision: 2, at: runner.now()))
        #expect(waitUntil(1) { (box.latest(RunnerRig.routeA)?.sent.count ?? 0) > 0 })
        runner.stop(mode: .hold)
    }

    @Test("Dừng giữ khung: không gửi thêm gì, gói cuối không toàn 0, đường gửi đóng không gói kết thúc")
    func stopHold() {
        let box = TransportBox()
        let runner = LightingRunner(makeTransport: box.make)
        runner.submit(RunnerRig.snapshot(revision: 1, at: runner.now()))
        runner.start()
        #expect(waitUntil(1) { (box.latest(RunnerRig.routeA)?.sent.count ?? 0) >= 5 })
        runner.stop(mode: .hold)
        #expect(!runner.isRunning)
        #expect(waitUntil(1) { box.latest(RunnerRig.routeA)?.closed != nil })
        let transport = box.latest(RunnerRig.routeA)
        let count = transport?.sent.count ?? 0
        Thread.sleep(forTimeInterval: 0.2)
        #expect(transport?.sent.count == count)
        #expect(transport?.sent.last.map { $0.slots.contains { $0 != 0 } } == true)
        #expect(transport?.closed == false)
        #expect(!runner.meter().heads.isEmpty)
        #expect(runner.healthSummary()[RunnerRig.routeA] == .ok)
    }

    @Test("Dừng kiểu mờ về: chạy tới hạn rồi tự ngừng; nguồn nhả xong được báo")
    func stopFade() {
        let box = TransportBox()
        let runner = LightingRunner(makeTransport: box.make)
        let sourceStart = runner.now()
        var snapshot = RunnerRig.snapshot(revision: 1, at: sourceStart)
        runner.submit(snapshot)
        runner.start()
        #expect(waitUntil(1) { (box.latest(RunnerRig.routeA)?.sent.count ?? 0) >= 2 })
        snapshot.revision = 2
        snapshot.sources[0].releasingSince = runner.now()
        snapshot.sources[0].fadeOut = 0.2
        runner.stop(mode: .fadeTo(snapshot, seconds: 0.3))
        #expect(runner.isRunning)
        #expect(waitUntil(2) { !runner.isRunning })
        #expect(runner.takeFinishedReleases() == [snapshot.sources[0].id])
        #expect(runner.takeFinishedReleases().isEmpty)
        let last = box.latest(RunnerRig.routeA)?.sent.last
        #expect(last?.slots[0] == 0)
    }

    @Test("Dừng rồi chạy lại ngay: một luồng duy nhất, số thứ tự đếm tiếp")
    func restart() {
        let box = TransportBox()
        let runner = LightingRunner(makeTransport: box.make)
        runner.submit(RunnerRig.snapshot(revision: 1, at: runner.now()))
        runner.start()
        runner.start()
        #expect(waitUntil(1) { (box.latest(RunnerRig.routeA)?.sent.count ?? 0) >= 3 })
        runner.stop(mode: .hold)
        runner.start()
        #expect(waitUntil(1) { box.all(RunnerRig.routeA).count == 2 })
        Thread.sleep(forTimeInterval: 1)
        runner.stop(mode: .hold)
        #expect(waitUntil(1) { box.latest(RunnerRig.routeA)?.closed != nil })
        let first = box.all(RunnerRig.routeA)[0].sent
        let second = box.all(RunnerRig.routeA)[1].sent
        // Một luồng: không quá một khung mỗi nhịp trong quãng đã gửi (hai luồng sẽ gấp đôi). Đo theo giờ của chính các
        // khung, không theo 1 giây danh nghĩa: máy CI bận có nhịp tới muộn (CI-28).
        let span = (second.last?.time ?? 0) - (second.first?.time ?? 0)
        let maxFrames = Int((span / LightingRunner.interval).rounded(.up)) + 2
        #expect(second.count >= 10, "\(second.count) khung")
        #expect(second.count <= maxFrames, "\(second.count) khung trong \(span) giây")
        if let last = first.last, let next = second.first { #expect(next.sequence == last.sequence &+ 1) }
    }

    @Test("Đổi đường xuất khi đang chạy: đường gỡ đóng, đường mới nhận khung ngay, đường tắt không gửi")
    func routeChange() {
        let box = TransportBox()
        let runner = LightingRunner(makeTransport: box.make)
        let start = runner.now()
        runner.submit(RunnerRig.snapshot(revision: 1, at: start))
        runner.start()
        #expect(waitUntil(1) { (box.latest(RunnerRig.routeA)?.sent.count ?? 0) >= 2 })
        let routes = [
            OutputRoute(
                id: RunnerRig.routeA, universe: 1, destination: .sacn(universe: 1, unicastHost: nil, priority: 100),
                isEnabled: false),
            OutputRoute(id: RunnerRig.routeB, universe: 1, destination: .artNet(host: "127.0.0.1", portAddress: 0)),
            OutputRoute(universe: 9, destination: .artNet(host: "127.0.0.1", portAddress: 8)),
        ]
        runner.submit(RunnerRig.snapshot(revision: 2, routes: routes, at: start))
        #expect(waitUntil(1) { (box.latest(RunnerRig.routeB)?.sent.count ?? 0) >= 2 })
        #expect(box.latest(RunnerRig.routeA)?.closed == false)
        #expect(box.latest(RunnerRig.routeB)?.sent.first?.slots[0] == 255)
        runner.stop(mode: .hold)
        #expect(waitUntil(1) { box.latest(RunnerRig.routeB)?.closed != nil })
    }

    @Test("Đường gửi tới nơi không tới được: send trở về dưới 1 ms")
    func unreachableSendIsFast() {
        let transport = SACNTransport(
            universe: 1, unicastHost: "192.0.2.1", priority: 100, cid: [UInt8](repeating: 1, count: 16))
        let frame = UniverseFrame(universe: 1)
        let start = monotonicSeconds()
        for sequence in 0..<100 { transport.send(frame: frame, sequence: UInt8(sequence)) }
        let average = (monotonicSeconds() - start) / 100
        #expect(average < 0.001, "trung bình \(average * 1_000) ms")
        transport.close(sendFinal: true)
        // Sau khi đóng: gửi không sập, sức khoẻ báo mất.
        transport.send(frame: frame, sequence: 0)
        #expect(!transport.health.isUp)
    }

    @Test("sACN dừng có gói kết thúc: 3 gói cờ 0x40, cùng nội dung khung cuối")
    func sacnTermination() throws {
        let receiver = try UDPReceiver(port: 0, bindAddress: "127.0.0.1")
        let transport = SACNTransport(
            universe: 2, unicastHost: "127.0.0.1", priority: 100, cid: [UInt8](repeating: 3, count: 16),
            port: receiver.port)
        var frame = UniverseFrame(universe: 2)
        frame.slots[0] = 99
        transport.send(frame: frame, sequence: 10)
        transport.close(sendFinal: true)
        var packets: [[UInt8]] = []
        while let packet = receiver.receive(timeout: 0.3) { packets.append(packet.bytes) }
        #expect(packets.count == 4)
        #expect(packets.dropFirst().allSatisfy { $0[112] & SACNPacket.streamTerminatedFlag != 0 && $0[126] == 99 })
        #expect(packets.map { $0[111] } == [10, 11, 12, 13])
        #expect(transport.health == .ok)
    }
}

@Suite("Dây ENTTEC, dò Art-Net, nguồn lạ", .serialized)
struct TransportStateTests {
    /// Mở một cặp openpty; trả đầu chủ (test đọc) và đường dẫn đầu khách.
    private static func pseudoTerminal() -> (master: Int32, slave: Int32, path: String)? {
        var master: Int32 = -1
        var slave: Int32 = -1
        var name = [CChar](repeating: 0, count: 128)
        guard openpty(&master, &slave, &name, nil, nil) == 0 else { return nil }
        let flags = fcntl(master, F_GETFL)
        _ = fcntl(master, F_SETFL, flags | O_NONBLOCK)
        return (master, slave, String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    private static func drain(_ master: Int32) -> [UInt8] {
        var all: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while true {
            let count = buffer.withUnsafeMutableBytes { read(master, $0.baseAddress, $0.count) }
            guard count > 0 else { break }
            all += buffer.prefix(count)
        }
        return all
    }

    /// Đường dẫn cổng hiện tại cho bộ tìm (đổi được giữa chừng).
    final class PathBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: String?
        var path: String? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
            set {
                lock.lock()
                value = newValue
                lock.unlock()
            }
        }
    }

    @Test("ENTTEC qua openpty: đúng byte; rút thì .down trong 2 giây; cắm lại thì .ok trong 2 giây, tự mở lại")
    func enttecUnplugReplug() {
        guard let first = Self.pseudoTerminal() else {
            Issue.record("không mở được openpty")
            return
        }
        let box = PathBox()
        box.path = first.path
        let transport = EnttecProTransport(serial: "EN000001") { serial in serial == "EN000001" ? box.path : nil }
        #expect(transport.health == .ok)
        var frame = UniverseFrame(universe: 1)
        frame.slots[0] = 200
        frame.slots[511] = 7
        transport.send(frame: frame, sequence: 0)
        var bytes: [UInt8] = []
        let expected = EnttecProPacket.sendDMX(slots: frame.slots)
        #expect(
            waitUntil(2) {
                bytes += Self.drain(first.master)
                return bytes.count >= expected.count
            })
        #expect(Array(bytes.prefix(expected.count)) == expected)

        // Rút: đóng cả hai đầu, bộ tìm không còn thấy dây.
        close(first.master)
        close(first.slave)
        box.path = nil
        let unplugged = monotonicSeconds()
        #expect(
            waitUntil(2) {
                transport.send(frame: frame, sequence: 1)
                Thread.sleep(forTimeInterval: 0.025)
                return !transport.health.isUp
            })
        #expect(monotonicSeconds() - unplugged < 2)

        // Cắm lại (cổng mới), không gọi gì khác ngoài nhịp gửi.
        guard let second = Self.pseudoTerminal() else {
            Issue.record("không mở được openpty lần hai")
            return
        }
        defer {
            close(second.master)
            close(second.slave)
        }
        box.path = second.path
        let replugged = monotonicSeconds()
        var received: [UInt8] = []
        #expect(
            waitUntil(2) {
                transport.send(frame: frame, sequence: 2)
                Thread.sleep(forTimeInterval: 0.025)
                received += Self.drain(second.master)
                return transport.health == .ok && received.count >= expected.count
            })
        #expect(monotonicSeconds() - replugged < 2)
        #expect(Array(received.prefix(expected.count)) == expected)
        transport.close(sendFinal: true)
        // Đã đóng thì không mở lại nữa.
        transport.send(frame: frame, sequence: 3)
        Thread.sleep(forTimeInterval: 0.05)
        #expect(Self.drain(second.master).isEmpty)
    }

    @Test("ENTTEC không thấy dây ngay từ đầu: .down, không sập")
    func enttecMissing() {
        let transport = EnttecProTransport(serial: "X") { _ in nil }
        if case .down(.deviceMissing, _) = transport.health {} else { Issue.record("\(transport.health)") }
        transport.send(frame: UniverseFrame(universe: 1), sequence: 0)
        #expect(!transport.health.isUp)
        let notSerial = EnttecProTransport(serial: "X") { _ in "/dev/null-khong-co" }
        #expect(!notSerial.health.isUp)
    }

    @Test("Dò Art-Net: thấy bộ chuyển, vắng sau 10 giây im; gói hỏng bỏ qua")
    func discovery() {
        var discovery = ArtNetDiscovery()
        discovery.process([1, 2, 3], at: 0)
        discovery.process(ArtNetPacket.poll(), at: 0)
        #expect(discovery.nodes(at: 0).isEmpty)
        discovery.process(PacketTests.pollReply(), at: 100)
        #expect(discovery.nodes(at: 105).map(\.isPresent) == [true])
        #expect(discovery.nodes(at: 105).first?.info.ip == "2.0.0.10")
        #expect(discovery.nodes(at: 110).first?.isPresent == true)
        #expect(discovery.nodes(at: 110.5).first?.isPresent == false)
        discovery.process(PacketTests.pollReply(), at: 111)
        #expect(discovery.nodes(at: 111).first?.isPresent == true)
        var corrupt = PacketTests.pollReply()
        corrupt.removeLast(100)
        discovery.process(corrupt, at: 112)
        #expect(discovery.nodes(at: 112).count == 1)
    }

    @Test("Nguồn lạ trên cùng đường: báo bàn khác, không tự báo chính mình")
    func conflicts() {
        let own = [UInt8](repeating: 1, count: 16)
        let other = [UInt8](repeating: 2, count: 16)
        var detector = SourceConflictDetector(ownCID: own, ownAddresses: ["10.0.0.5"], universes: [1])
        let slots = [UInt8](repeating: 0, count: 512)
        detector.process(
            SACNPacket.data(universe: 1, sequence: 0, cid: own, sourceName: "Mình", slots: slots), from: "10.0.0.5",
            at: 0)
        detector.process(ArtNetPacket.dmx(universe: 1, sequence: 1, slots: slots), from: "10.0.0.5", at: 0)
        detector.process(
            SACNPacket.data(universe: 5, sequence: 0, cid: other, sourceName: "Khác", slots: slots), from: "10.0.0.9",
            at: 0)
        detector.process([0, 1, 2], from: "10.0.0.9", at: 0)
        #expect(detector.conflicts(at: 0).isEmpty)

        detector.process(
            SACNPacket.data(universe: 1, sequence: 0, cid: other, sourceName: "PC", slots: slots), from: "10.0.0.9",
            at: 1)
        detector.process(ArtNetPacket.dmx(universe: 1, sequence: 1, slots: slots), from: "10.0.0.7", at: 1)
        let found = detector.conflicts(at: 2)
        #expect(found.count == 2)
        #expect(found.allSatisfy { $0.universe == 1 })
        #expect(found.contains { $0.source == "10.0.0.7" })
        #expect(found.contains { $0.source.hasPrefix("10.0.0.9 0202") })
        #expect(detector.conflicts(at: 4.5).isEmpty)
    }
}
