import Foundation
import Lighting
import Testing

@testable import LightingIO

/// Kho trong bộ nhớ: nhớ giàn và cảnh được lưu, lần nạp sau trả lại.
final class MemoryLightingStore: LightingStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var rig: LightRig?
    private var scenes: [UUID: LightScene] = [:]
    private var rigSaves = 0

    init(rig: LightRig?, scenes: [LightScene] = []) {
        self.rig = rig
        self.scenes = Dictionary(scenes.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    func load() async -> LightingLibrary {
        lock.withLock { LightingLibrary(rig: rig, scenes: Array(scenes.values)) }
    }

    func save(scene: LightScene) async -> LightingStoreNote? {
        lock.withLock { scenes[scene.id] = scene }
        return nil
    }

    func deleteScene(id: UUID) async -> LightingStoreNote? {
        lock.withLock { scenes[id] = nil }
        return nil
    }

    func save(rig: LightRig) async -> LightingStoreNote? {
        lock.withLock {
            self.rig = rig
            rigSaves += 1
        }
        return nil
    }

    var savedRigCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return rigSaves
    }

    var sceneCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return scenes.count
    }
}

/// Sổ trong bộ nhớ.
final class SessionJournal: LightingJournaling, @unchecked Sendable {
    private let lock = NSLock()
    private var entry: LightingJournalEntry?

    func record(_ entry: LightingJournalEntry) {
        lock.lock()
        self.entry = entry
        lock.unlock()
    }

    func flush() {}

    func read() -> LightingJournalEntry? {
        lock.lock()
        defer { lock.unlock() }
        return entry
    }
}

/// Ghi lại các lần chờ thay vì chờ thật.
final class SleepLog: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [Double] = []

    func sleep(_ seconds: Double) async {
        lock.withLock { log.append(seconds) }
    }

    var waits: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return log
    }
}

/// Giàn của Phuoc chưa gom nhóm: 6 đèn RGB 3 kênh từ 1, 12 đèn trắng ấm lạnh 2 kênh từ 19.
enum SessionRig {
    static func make(otherUniverse: Bool = false) -> LightRig {
        let rgbMode = BuiltInProfiles.byID[BuiltInProfiles.rgb]?.modes[0].id ?? UUID()
        let whiteMode = BuiltInProfiles.byID[BuiltInProfiles.warmCoolWhite]?.modes[0].id ?? UUID()
        var fixtures: [Fixture] = []
        for index in 0..<6 {
            fixtures.append(
                Fixture(
                    number: 1 + index, name: "RGB \(index + 1)", profileID: BuiltInProfiles.rgb, modeID: rgbMode,
                    address: DMXAddress(universe: 1, channel: 1 + index * 3)))
        }
        for index in 0..<12 {
            fixtures.append(
                Fixture(
                    number: 11 + index, name: "Hai màu \(index + 1)", profileID: BuiltInProfiles.warmCoolWhite,
                    modeID: whiteMode,
                    address: DMXAddress(universe: otherUniverse && index == 0 ? 2 : 1, channel: 19 + index * 2)))
        }
        return LightRig(name: "Hội trường", fixtures: fixtures)
    }
}

@MainActor
func makeSession(
    store: MemoryLightingStore, journal: SessionJournal = SessionJournal(), transports: TransportBox? = nil,
    monitor: DMXCableMonitor = DMXCableMonitor(list: { [] }, query: { _ in nil }), sleeper: SleepLog? = nil,
    settings: LightingSettings = LightingSettings(isEnabled: true)
) -> LightingSession {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("den-phien-\(UUID().uuidString)")
    return LightingSession(
        libraryRoot: root, journalDirectory: root, settings: settings,
        makeTransport: transports.map { box -> LightingRunner.TransportFactory in { box.make($0) } },
        cableMonitor: monitor, store: store, journal: journal,
        sleep: sleeper.map { log -> LightingSession.Sleeper in { await log.sleep($0) } })
}

private func pause(_ seconds: Double) async {
    try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
}

/// Chờ tới khi điều kiện đúng (máy CI bận thì luồng gửi chạy chậm), tối đa `timeout` giây.
@MainActor
private func until(_ timeout: Double, _ condition: () -> Bool) async -> Bool {
    let deadline = monotonicSeconds() + timeout
    while !condition(), monotonicSeconds() < deadline { await pause(0.01) }
    return condition()
}

/// Hạn chờ cho bước không phải tiêu chí thời gian (dây được nhận, bắt đầu gửi, cắm lại gửi tiếp). Vòng chờ trả về ngay
/// khi điều kiện đúng nên hạn rộng không làm test chậm; dưới Thread Sanitizer cả bộ test chạy cùng lúc, nhịp dò dây và
/// vòng gửi tới muộn nhiều giây (docs/nhat-ky-loi-ci.md CI-70). Bước nào là tiêu chí ("báo rớt trong 2 giây") thì giữ
/// hạn của tiêu chí.
private let stepDeadline: Double = 60

@MainActor
private func waitFor(_ timeout: Double, tick session: LightingSession, _ condition: () -> Bool) async -> Bool {
    let deadline = monotonicSeconds() + timeout
    while monotonicSeconds() < deadline {
        session.tick()
        if condition() { return true }
        await pause(0.02)
    }
    session.tick()
    return condition()
}

@Suite("Phiên đèn: bật, tắt, dây, khôi phục (TL.5)", .serialized)
@MainActor
struct LightingSessionTests {
    @Test("Bật không có nguồn thì im; chạy cảnh thì ra khung; dừng giữ khung, sau đó không còn gói")
    func lifecycle() async {
        let store = MemoryLightingStore(rig: SessionRig.make())
        let journal = SessionJournal()
        let box = TransportBox()
        let session = makeSession(store: store, journal: journal, transports: box)
        #expect(session.phase == .loading)
        await session.start(recovery: .automatic)
        #expect(session.phase == .running)
        #expect(session.controller.state.scenes.count == 5)
        await pause(0.3)
        #expect(box.all(MachineRouteSink.routeID).isEmpty)
        #expect(session.openTransportCount == 0)
        #expect(session.link == .noCable)

        let first = session.controller.state.scenes[0].id
        session.controller.send(.runScene(first, fade: 0))
        _ = await until(5) { (box.latest(MachineRouteSink.routeID)?.sent.count ?? 0) >= 3 }
        guard let transport = box.latest(MachineRouteSink.routeID) else {
            Issue.record("chạy cảnh mà không dựng đường gửi")
            return
        }
        #expect(!transport.sent.isEmpty)
        #expect(transport.sent.allSatisfy { $0.slots.contains { $0 != 0 } })
        let lastFrame = transport.sent.last?.slots
        await session.stop(.hold)
        #expect(session.phase == .stopped)
        #expect(session.openTransportCount == 0)
        #expect(transport.closed == false)
        let count = transport.sent.count
        await pause(0.1)
        #expect(transport.sent.count == count)
        #expect(transport.sent.last?.slots == lastFrame)
        #expect(journal.read()?.base?.sceneID == first)

        // Bật lại sau khi bạn tự tắt: chỉ mời, không gửi gì.
        let quiet = TransportBox()
        let again = makeSession(store: store, journal: journal, transports: quiet)
        await again.start(recovery: .offerOnly)
        await pause(0.2)
        #expect(quiet.all(MachineRouteSink.routeID).isEmpty)
        #expect(again.controller.state.recoveryOffer != nil)
        await again.stop(.hold)

        // Thoát đột ngột rồi mở lại (sổ mới): khung đầu là trạng thái cũ.
        let restored = TransportBox()
        let reopened = makeSession(store: store, journal: journal, transports: restored)
        await reopened.start(recovery: .automatic)
        _ = await until(5) { restored.latest(MachineRouteSink.routeID)?.sent.isEmpty == false }
        #expect(restored.latest(MachineRouteSink.routeID)?.sent.first?.slots == lastFrame)
        await reopened.stop(.hold)
        await reopened.stop(.hold)
    }

    @Test("Dây thật qua cổng giả: gửi, rút thì báo rớt trong 2 giây, cắm lại thì gửi tiếp cảnh bấm lúc rớt")
    func unplugAndReplug() async {
        guard let cable = FakeSerialCable() else {
            Issue.record("không mở được openpty")
            return
        }
        let ports = PortList([cable.path])
        let monitor = DMXCableMonitor(interval: 0.05, list: { try ports.list() }, query: { _ in "1" })
        let store = MemoryLightingStore(rig: SessionRig.make())
        let session = makeSession(store: store, monitor: monitor)
        await session.start(recovery: .automatic)
        let name = DMXCableCandidate.name(forPath: cable.path)
        #expect(await waitFor(stepDeadline, tick: session) { session.link == .ready(name) })
        let scenes = session.controller.state.scenes.map(\.id)
        session.controller.send(.runScene(scenes[0], fade: 0))
        #expect(await waitFor(stepDeadline, tick: session) { session.link == .sending(name) })
        await pause(0.1)
        let firstBytes = cable.drain()
        #expect(firstBytes.count >= 2 * (EnttecProPacket.minimumSlots + 6))
        #expect(firstBytes.prefix(2) == [0x7E, 0x06])

        cable.unplug()
        ports.set([])
        var dropped = false
        if await waitFor(2, tick: session, { if case .dropped = session.link { true } else { false } }) {
            dropped = true
        }
        #expect(dropped, "trạng thái: \(session.link)")
        #expect(session.link.isProblem)
        session.controller.send(.runScene(scenes[2], fade: 0))

        guard let replug = FakeSerialCable() else {
            Issue.record("không mở được openpty")
            return
        }
        ports.set([replug.path])
        let newName = DMXCableCandidate.name(forPath: replug.path)
        #expect(await waitFor(stepDeadline, tick: session) { session.link == .sending(newName) })
        await pause(0.1)
        // Bộ đệm cổng giả có thể cắt giữa gói: đọc gói trọn vẹn cuối cùng.
        let before = enttecFrames(firstBytes).last
        let after = enttecFrames(replug.drain()).last
        #expect(before != nil)
        #expect(after != nil)
        #expect(after?.contains { $0 != 0 } == true)
        #expect(after != before, "dây mới phải ra cảnh bấm lúc rớt")
        await session.stop(.hold)
        #expect(session.openTransportCount == 0)
        replug.unplug()
    }

    @Test("Đường xuất máy: luôn đúng một đường, mã không đổi qua 100 ảnh chụp; đổi dây thì giao lại ảnh cuối")
    func machineRoute() {
        let collector = CollectingSink()
        let sink = MachineRouteSink(target: collector)
        sink.setCable("EN1")
        #expect(collector.all.isEmpty)
        #expect(!sink.hasSubmitted)
        var rig = SessionRig.make()
        for index in 0..<100 {
            rig.routes = (0..<(index % 3)).map {
                OutputRoute(universe: 1 + $0, destination: .sacn(universe: 1, unicastHost: nil, priority: 100))
            }
            sink.submit(LightingSnapshot(revision: UInt64(index), rig: rig, profiles: BuiltInProfiles.byID))
        }
        #expect(collector.all.count == 100)
        #expect(
            collector.all.allSatisfy {
                $0.rig.routes == [MachineRouteSink.route(cable: "EN1")]
            })
        sink.setCable("EN1")
        #expect(collector.all.count == 100)
        sink.setCable("EN2")
        #expect(collector.all.count == 101)
        #expect(collector.all.last?.revision == 99)
        #expect(collector.all.last?.rig.routes.first?.destination == .enttecPro(serial: "EN2", port: 1))
        #expect(sink.cable == "EN2")
        #expect(sink.hasSubmitted)
    }

    @Test("Gom nhóm lần đầu: giàn 6 + 12 đèn ra hai nhóm và năm cảnh đúng một lần; giàn rỗng không sinh gì")
    func bootstrap() async {
        let rig = SessionRig.make()
        let plan = LightingBootstrap.plan(rig: rig, profiles: BuiltInProfiles.byID, sceneCount: 0)
        #expect(plan?.rig.groups.map(\.members.count) == [6, 12])
        #expect(plan?.scenes.count == 5)
        #expect(plan?.message == "Đã gom 2 nhóm: RGB (6 đèn), Hai màu (12 đèn).")
        #expect(LightingBootstrap.plan(rig: rig, profiles: BuiltInProfiles.byID, sceneCount: 3)?.scenes == [])
        #expect(LightingBootstrap.plan(rig: LightRig(name: ""), profiles: BuiltInProfiles.byID, sceneCount: 0) == nil)
        if let grouped = plan?.rig {
            #expect(LightingBootstrap.plan(rig: grouped, profiles: BuiltInProfiles.byID, sceneCount: 0) == nil)
        }

        let store = MemoryLightingStore(rig: rig)
        let first = makeSession(store: store)
        await first.start(recovery: .automatic)
        #expect(first.bootstrapMessage != nil)
        #expect(first.controller.rig.groups.count == 2)
        first.dismissBootstrapMessage()
        #expect(first.bootstrapMessage == nil)
        await first.stop(.hold)
        // Lưu cảnh chạy ở nền (tác vụ của bộ điều phối): chờ tới khi kho có đủ, tối đa 5 giây.
        let deadline = monotonicSeconds() + 5
        while store.sceneCount < 5, monotonicSeconds() < deadline { await pause(0.01) }
        #expect(store.sceneCount == 5)
        let second = makeSession(store: store)
        await second.start(recovery: .automatic)
        #expect(second.bootstrapMessage == nil)
        #expect(second.controller.state.scenes.count == 5)
        await second.stop(.hold)

        let empty = makeSession(store: MemoryLightingStore(rig: nil))
        await empty.start(recovery: .automatic)
        #expect(empty.bootstrapMessage == nil)
        #expect(empty.controller.state.scenes.isEmpty)
        await empty.stop(.hold)
    }

    @Test("Sửa giàn (TL.5 PR 3): thêm đèn vào giàn rỗng thì gom nhóm; Hoàn tác trả giàn cũ, bỏ cảnh khởi đầu")
    func editAndUndoRig() async {
        let session = makeSession(store: MemoryLightingStore(rig: nil))
        session.editRig(SessionRig.make())
        #expect(session.undoRig == nil)
        await session.start(recovery: .automatic)
        #expect(session.undoRig == nil)
        session.editRig(SessionRig.make())
        #expect(session.controller.rig.groups.count == 2)
        #expect(session.controller.state.scenes.count == 5)
        #expect(session.bootstrapMessage != nil)
        #expect(session.undoRig?.fixtures.isEmpty == true)
        session.undoRigEdit()
        #expect(session.controller.rig.fixtures.isEmpty)
        #expect(session.controller.state.scenes.isEmpty)
        #expect(session.undoRig == nil)
        #expect(session.bootstrapMessage == nil)

        session.editRig(SessionRig.make())
        var renamed = session.controller.rig
        renamed.fixtures[0].name = "Bục giảng"
        session.editRig(renamed)
        #expect(session.controller.state.scenes.count == 5)
        #expect(session.bootstrapMessage == nil)
        session.undoRigEdit()
        #expect(session.controller.rig.fixtures[0].name == "RGB 1")
        #expect(session.controller.state.scenes.count == 5)
        session.editRig(session.controller.rig)
        #expect(session.undoRig == nil)

        var mixed = session.controller.rig
        mixed.groups = [FixtureGroup(name: "Bục", members: [HeadRef(fixtureID: mixed.fixtures[0].id)])]
        session.editRig(mixed)
        session.autoGroup()
        #expect(session.controller.rig.groups.map(\.name) == ["RGB", "Hai màu"])
        #expect(session.bootstrapMessage == "Đã gom 2 nhóm: RGB (6 đèn), Hai màu (12 đèn).")
        session.undoRigEdit()
        #expect(session.controller.rig.groups.map(\.name) == ["Bục"])
        #expect(session.controller.state.scenes.count == 5)
        await session.stop(.hold)
    }

    @Test("Gom nhóm lúc bật có Hoàn tác: trả giàn chưa gom, bỏ năm cảnh khởi đầu")
    func undoStartBootstrap() async {
        let session = makeSession(store: MemoryLightingStore(rig: SessionRig.make()))
        await session.start(recovery: .automatic)
        #expect(session.undoRig?.groups.isEmpty == true)
        session.undoRigEdit()
        #expect(session.controller.rig.groups.isEmpty)
        #expect(session.controller.rig.fixtures.count == 18)
        #expect(session.controller.state.scenes.isEmpty)
        await session.stop(.hold)
    }

    @Test("Thoát: chạy cảnh nghỉ chờ đúng quãng mờ, tối đa 10 giây; cảnh không còn thì như giữ")
    func exitModes() async {
        for (fade, expected) in [(3.0, [3.0]), (25.0, [10.0])] {
            let log = SleepLog()
            let session = makeSession(store: MemoryLightingStore(rig: SessionRig.make()), sleeper: log)
            await session.start(recovery: .automatic)
            guard let id = session.controller.state.scenes.last?.id, var scene = session.controller.scenes[id] else {
                Issue.record("thiếu cảnh khởi đầu")
                return
            }
            scene.fadeIn = fade
            session.controller.send(.saveScene(scene))
            await session.stop(LightingSettings.ExitMode.restScene(id).controllerMode)
            #expect(log.waits == expected)
            #expect(session.controller.state.base?.sceneID == id)
        }
        let log = SleepLog()
        let session = makeSession(store: MemoryLightingStore(rig: SessionRig.make()), sleeper: log)
        await session.start(recovery: .automatic)
        await session.stop(LightingSettings.ExitMode.restScene(UUID()).controllerMode)
        #expect(log.waits.isEmpty)
        #expect(LightingSettings.ExitMode.hold.controllerMode == .hold)
    }

    @Test("Dừng khi đang Xem thử trên đèn: nhả trước, sổ không chứa bản xem thử")
    func previewReleasedOnStop() async {
        let log = SleepLog()
        let journal = SessionJournal()
        let session = makeSession(store: MemoryLightingStore(rig: SessionRig.make()), journal: journal, sleeper: log)
        await session.start(recovery: .automatic)
        let scenes = session.controller.state.scenes.map(\.id)
        session.controller.send(.runScene(scenes[0], fade: 0))
        session.controller.send(.preview(session.controller.scenes[scenes[1]]))
        #expect(session.controller.state.isPreviewing)
        await session.stop(.hold)
        #expect(!session.controller.state.isPreviewing)
        #expect(log.waits == [LightingSession.previewReleaseWait])
        #expect(journal.read()?.base?.sceneID == scenes[0])
    }

    @Test("Vấn đề riêng: đèn ngoài Đường DMX 1; đổi dây trong thiết lập thì chọn lại")
    func issuesAndSettings() async {
        let session = makeSession(store: MemoryLightingStore(rig: SessionRig.make(otherUniverse: true)))
        await session.start(recovery: .automatic)
        #expect(session.sessionIssues == ["Bản này chỉ gửi Đường DMX 1; đèn 11 đặt ở đường khác sẽ không sáng."])
        var settings = session.settings
        settings.cable = .fixed("EN9")
        session.apply(settings)
        #expect(session.cableResolution == .missing("EN9"))
        #expect(session.link == .noCable)
        session.apply(settings)
        await session.stop(.hold)
        session.tick()
        #expect(session.phase == .stopped)
    }

    @Test("Trạng thái dây: hàm thuần cho mọi nhánh")
    func linkStatus() {
        let wall = Date(timeIntervalSince1970: 1_000_000)
        let cable = DMXCableCandidate(name: "EN1", path: "/dev/x", serial: "1")
        func make(_ resolution: CableResolution, _ health: TransportHealth?, armed: Bool) -> LightingLinkStatus {
            LightingLinkStatus.make(resolution: resolution, health: health, armed: armed, now: 100, wallNow: wall)
        }
        #expect(make(.none, nil, armed: false) == .noCable)
        #expect(make(.needsConfirmation([cable]), nil, armed: false) == .unconfirmed(["EN1"]))
        #expect(make(.ambiguous([cable]), nil, armed: true) == .choose(["EN1"]))
        #expect(make(.use(cable), nil, armed: false) == .ready("EN1"))
        #expect(make(.use(cable), nil, armed: true) == .ready("EN1"))
        #expect(make(.use(cable), .ok, armed: true) == .sending("EN1"))
        #expect(make(.use(cable), .degraded(.wouldBlock, since: 90), armed: true) == .sending("EN1"))
        #expect(make(.use(cable), .down(.deviceBusy, since: 90), armed: true) == .busy("EN1"))
        #expect(make(.use(cable), .down(.deviceLost, since: 90), armed: true) == .dropped("EN1", since: wall - 10))
        #expect(make(.missing("EN1"), nil, armed: false) == .noCable)
        #expect(
            make(.missing("EN1"), .down(.deviceMissing, since: 95), armed: true) == .dropped("EN1", since: wall - 5))
        #expect(make(.missing("EN1"), .ok, armed: true) == .dropped("EN1", since: wall))
        // D11: vẫn rớt cùng dây thì giữ giờ rớt cũ, không trôi theo giờ hiện tại.
        let first = LightingLinkStatus.dropped("EN1", since: wall - 60)
        let later = LightingLinkStatus.make(
            resolution: .missing("EN1"), health: .ok, armed: true, now: 160, wallNow: wall + 60, previous: first)
        #expect(later == first)
        let other = LightingLinkStatus.make(
            resolution: .missing("EN2"), health: nil, armed: true, now: 160, wallNow: wall + 60, previous: first)
        #expect(other == .dropped("EN2", since: wall + 60))
        let all: [LightingLinkStatus] = [
            .noCable, .unconfirmed(["A"]), .choose(["A", "B"]), .ready("A"), .sending("A"), .dropped("A", since: wall),
            .busy("A"),
        ]
        #expect(all.allSatisfy { !$0.message.isEmpty })
        #expect(all.filter(\.isProblem).count == 2)
        #expect(LightingLinkStatus.dropped("A", since: wall).message.contains("Rớt dây USB-DMX lúc"))
    }

    @Test("Bộ thử ngẫu nhiên: bật, tắt, đổi dây, rút cắm, lệnh cảnh xen kẽ; không khung 0, tắt xong không còn gói")
    func fuzz() async {
        let chains = ProcessInfo.processInfo.environment["LIGHTING_FUZZ_FULL"] == "1" ? 500 : 100
        var generator = SessionRandom(seed: 0x7135)
        let store = MemoryLightingStore(rig: SessionRig.make())
        let journal = SessionJournal()
        let ports = PortList()
        for chain in 0..<chains {
            let box = TransportBox()
            let monitor = DMXCableMonitor(list: { try ports.list() }, query: { _ in "1" })
            let session = makeSession(store: store, journal: journal, transports: box, monitor: monitor)
            await session.start(recovery: generator.next() % 2 == 0 ? .automatic : .offerOnly)
            let scenes = session.controller.state.scenes.map(\.id)
            for _ in 0..<8 {
                switch generator.next() % 7 {
                case 0, 1:
                    if let id = scenes.randomElement(using: &generator) {
                        session.controller.send(.runScene(id, fade: 0))
                    }
                case 2: session.controller.send(.setGrandMaster(0.3 + Double(generator.next() % 70) / 100))
                case 3: ports.set(generator.next() % 2 == 0 ? [] : ["/dev/ttyUSB\(generator.next() % 3)"])
                case 4:
                    var settings = session.settings
                    settings.cable = generator.next() % 2 == 0 ? .automatic : .fixed("\(generator.next() % 3)")
                    session.apply(settings)
                case 5: monitor.scanNow()
                default: session.tick()
                }
            }
            if generator.next() % 4 == 0 { await pause(0.03) }
            await session.stop(.hold)
            for transport in box.all(MachineRouteSink.routeID) {
                #expect(transport.closed == false, "chuỗi \(chain): đóng có gói kết thúc")
                #expect(
                    transport.sent.allSatisfy { $0.slots.contains { $0 != 0 } }, "chuỗi \(chain): có khung toàn 0")
            }
            #expect(session.openTransportCount == 0, "chuỗi \(chain): còn đường gửi mở")
            let counts = box.all(MachineRouteSink.routeID).map(\.sent.count)
            await pause(0.001)
            #expect(
                box.all(MachineRouteSink.routeID).map(\.sent.count) == counts, "chuỗi \(chain): còn gửi sau khi tắt")
        }
    }
}

/// Các khung DMX trọn vẹn (nhãn 6) trong dòng byte của dây ENTTEC; bỏ gói cụt, rác.
func enttecFrames(_ bytes: [UInt8]) -> [[UInt8]] {
    var frames: [[UInt8]] = []
    var index = 0
    while index + 5 <= bytes.count {
        guard bytes[index] == 0x7E, bytes[index + 1] == 0x06 else {
            index += 1
            continue
        }
        let length = Int(bytes[index + 2]) | Int(bytes[index + 3]) << 8
        let end = index + 4 + length
        guard length >= 1, end < bytes.count, bytes[end] == 0xE7 else {
            index += 1
            continue
        }
        frames.append(Array(bytes[(index + 5)..<end]))
        index = end + 1
    }
    return frames
}

/// Nơi nhận ảnh chụp giả.
final class CollectingSink: LightingSnapshotSink, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [LightingSnapshot] = []

    func submit(_ snapshot: LightingSnapshot) {
        lock.lock()
        items.append(snapshot)
        lock.unlock()
    }

    var all: [LightingSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

/// Bộ sinh số giả ngẫu nhiên có hạt giống (lặp lại được).
struct SessionRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE5_E9B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
