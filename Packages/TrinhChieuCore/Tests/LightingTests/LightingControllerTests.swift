import Foundation
import Testing

@testable import Lighting

/// Nơi nhận ảnh chụp giả: đếm và giữ ảnh cuối.
final class SnapshotCollector: LightingSnapshotSink, @unchecked Sendable {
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

/// Kho giả trả sẵn giàn và cảnh.
struct FixedStore: LightingStoring {
    var library: LightingLibrary

    func load() async -> LightingLibrary { library }
    func save(scene: LightScene) async -> LightingStoreNote? { nil }
    func deleteScene(id: UUID) async -> LightingStoreNote? { nil }
    func save(rig: LightRig) async -> LightingStoreNote? { nil }
}

/// Sổ giả trong bộ nhớ.
final class MemoryJournal: LightingJournaling, @unchecked Sendable {
    private let lock = NSLock()
    private var entry: LightingJournalEntry?
    private(set) var records = 0

    init(_ entry: LightingJournalEntry? = nil) { self.entry = entry }

    func record(_ entry: LightingJournalEntry) {
        lock.lock()
        self.entry = entry
        records += 1
        lock.unlock()
    }

    func flush() {}

    func read() -> LightingJournalEntry? {
        lock.lock()
        defer { lock.unlock() }
        return entry
    }
}

func controllerScenes() -> [LightScene] {
    [
        groupScene(1, white: 0.8, color: 0.4, fade: 1), groupScene(2, white: 0.2, color: 1, fade: 1),
        groupScene(3, white: 1, color: nil, stacking: .overlay, fade: 0.5),
    ]
}

@MainActor
func makeController(
    clock: ManualLightingClock, sink: SnapshotCollector, journal: (any LightingJournaling)? = nil
) async -> LightingController {
    let store = FixedStore(library: LightingLibrary(rig: PhuocRig.make(), scenes: controllerScenes()))
    let controller = LightingController(clock: clock, sink: sink, store: store, journal: journal)
    await controller.load(now: Date(timeIntervalSince1970: 1_000_000))
    return controller
}

func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("den-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite("Bộ điều phối đèn, sổ và khôi phục")
@MainActor
struct LightingControllerTests {
    @Test("Chưa có nguồn thì không giao ảnh chụp; mỗi lệnh giao đúng một ảnh; tổng không tăng số đời")
    func snapshotsOnlyWhenArmed() async {
        let clock = ManualLightingClock(10)
        let sink = SnapshotCollector()
        let controller = await makeController(clock: clock, sink: sink)
        #expect(sink.all.isEmpty)
        controller.send(.setGrandMaster(0.5))
        #expect(sink.all.isEmpty)
        let scenes = controllerScenes()
        controller.send(.runScene(scenes[0].id, fade: nil))
        #expect(sink.all.count == 1)
        let revision = sink.all.last?.revision
        controller.send(.setGrandMaster(0.8))
        #expect(sink.all.count == 2)
        #expect(sink.all.last?.revision == revision)
        #expect(sink.all.last?.grandMaster == 0.8)
        clock.set(11)
        controller.send(.runScene(scenes[1].id, fade: nil))
        #expect(sink.all.count == 3)
        #expect(sink.all.last?.revision != revision)
        #expect(controller.state.base?.sceneID == scenes[1].id)
        #expect(controller.state.scenes.count == 3)
        // Dọn sau quãng mờ: giao thêm một ảnh, khung không đổi.
        let before = playbackFrame(controller.currentPlayback, contextOf(controller), at: 13)
        clock.set(13)
        controller.settle()
        #expect(controller.currentPlayback.outgoing.isEmpty)
        #expect(playbackFrame(controller.currentPlayback, contextOf(controller), at: 13) == before)
        controller.send(.runScene(testID(99), fade: nil))
        #expect(controller.state.notes.last == .sceneMissing(testID(99)))
        controller.send(.saveScene(groupScene(7, white: 0.5)))
        #expect(controller.state.scenes.count == 4)
        controller.send(.deleteScene(scenes[1].id))
        #expect(controller.state.scenes.count == 3)
        #expect(controller.state.base?.sceneDeleted == true)
    }

    @Test("Mỗi lệnh chạy dưới 1 ms (chỉ cảnh báo)")
    func sendIsFast() async {
        let clock = ManualLightingClock(0)
        let controller = await makeController(clock: clock, sink: SnapshotCollector())
        let scenes = controllerScenes()
        let start = Date()
        for index in 0..<200 {
            clock.set(Double(index) * 0.1)
            controller.send(.runScene(scenes[index % 3].id, fade: nil))
        }
        let perCommand = Date().timeIntervalSince(start) / 200 * 1_000
        if perCommand >= 1 { print("CẢNH BÁO: mỗi lệnh đèn mất \(perCommand) ms") }
    }

    @Test("Sổ: 100 lần ghi dồn còn tối đa 3 lần ghi đĩa; đọc lại đúng; tệp hỏng thì đọc bản trước")
    func journalCoalesces() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = LightingJournal(directory: directory)
        var h = PlaybackHarness(scenes: controllerScenes())
        h.send(.runScene(controllerScenes()[0].id, fade: 0), at: 0)
        let first = LightingJournalEntry(playback: h.playback, rigID: testID(2), savedAt: Date())
        journal.record(first)
        journal.flush()
        h.send(.runScene(controllerScenes()[1].id, fade: 0), at: 1)
        let entry = LightingJournalEntry(playback: h.playback, rigID: testID(2), savedAt: Date())
        for _ in 0..<100 { journal.record(entry) }
        journal.flush()
        #expect(journal.writeCount <= 3)
        #expect(journal.read()?.content == entry.content)
        #expect(journal.warnings.isEmpty)
        try Data("{hỏng".utf8).write(to: directory.appendingPathComponent("lighting.json"))
        #expect(journal.read()?.content == first.content)
    }

    @Test("Sổ: thư mục không ghi được thì chỉ cảnh báo, không ném")
    func journalUnwritable() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let blocker = directory.appendingPathComponent("Journal")
        try Data("tệp".utf8).write(to: blocker)
        let journal = LightingJournal(directory: blocker)
        journal.record(LightingJournalEntry(playback: LightingPlayback(), rigID: nil, savedAt: Date()))
        journal.flush()
        #expect(journal.warnings.count == 1)
        #expect(journal.read() == nil)
    }

    @Test("Khôi phục: sổ mới gửi lại đúng khung; 13 giờ hay ở tương lai quá 5 phút thì chỉ mời")
    func recovery() async {
        var h = PlaybackHarness(scenes: controllerScenes())
        let scenes = controllerScenes()
        h.send(.runScene(scenes[0].id, fade: 0), at: 0)
        h.send(.runScene(scenes[2].id, fade: 0), at: 0)
        h.send(.setGrandMaster(0.7), at: 0)
        let saved = Date(timeIntervalSince1970: 1_000_000)
        let entry = LightingJournalEntry(playback: h.playback, rigID: testID(2), savedAt: saved)
        let expected = h.frame(5)

        guard case .restore(let restored) = LightingRecovery.decide(entry: entry, now: saved + 60, clock: 3) else {
            Issue.record("sổ mới phải tự khôi phục")
            return
        }
        #expect(playbackFrame(restored, h.context, at: 3) == expected)
        #expect(LightingRecovery.decide(entry: entry, now: saved + 13 * 3_600, clock: 3) == .offer(name: "Cảnh 1"))
        #expect(LightingRecovery.decide(entry: entry, now: saved - 6 * 60, clock: 3) == .offer(name: "Cảnh 1"))
        #expect(LightingRecovery.decide(entry: nil, now: saved, clock: 3) == .nothing)

        // Bộ điều phối: sổ mới thì giao ảnh ngay; sổ cũ thì mời, bấm "Chạy lại" mới giao.
        let sink = SnapshotCollector()
        let fresh = await makeController(clock: ManualLightingClock(3), sink: sink, journal: MemoryJournal(entry))
        #expect(sink.all.count == 1)
        #expect(fresh.state.base?.sceneID == scenes[0].id)
        #expect(playbackFrame(fresh.currentPlayback, contextOf(fresh), at: 3) == expected)

        var old = entry
        old.savedAt = Date(timeIntervalSince1970: 1_000_000 - 13 * 3_600)
        let quiet = SnapshotCollector()
        let clock = ManualLightingClock(3)
        let offered = await makeController(clock: clock, sink: quiet, journal: MemoryJournal(old))
        #expect(quiet.all.isEmpty)
        #expect(offered.state.recoveryOffer == "Cảnh 1")
        #expect(offered.state.recoverySavedAt == old.savedAt)
        #expect(offered.send(.restoreLastSession) == [.restored("Cảnh 1")])
        #expect(offered.state.recoveryOffer == nil)
        #expect(offered.state.recoverySavedAt == nil)
        #expect(quiet.all.count == 1)
        clock.set(10)
        #expect(playbackFrame(offered.currentPlayback, contextOf(offered), at: 10) == expected)
        #expect(offered.send(.restoreLastSession) == [.nothingToRestore])
    }

    @Test("Sổ không giữ Cảnh đèn chồng đang nhả")
    func releasingOverlayNotJournaled() {
        var h = PlaybackHarness(scenes: controllerScenes())
        let scenes = controllerScenes()
        h.send(.runScene(scenes[0].id, fade: 0), at: 0)
        h.send(.runScene(scenes[2].id, fade: 0), at: 0)
        h.send(.releaseScene(scenes[2].id, fade: 2), at: 1)
        let entry = LightingJournalEntry(playback: h.playback, rigID: nil, savedAt: Date())
        #expect(entry.overlays.isEmpty)
        #expect(entry.base?.sceneID == scenes[0].id)
    }

    @Test("Bộ điều phối ghi sổ khi trạng thái đổi, không ghi khi chỉ dọn")
    func controllerJournals() async {
        let journal = MemoryJournal()
        let clock = ManualLightingClock(0)
        let controller = await makeController(clock: clock, sink: SnapshotCollector(), journal: journal)
        #expect(journal.records == 0)
        controller.send(.runScene(controllerScenes()[0].id, fade: nil))
        #expect(journal.records == 1)
        clock.set(5)
        controller.settle()
        #expect(journal.records == 1)
        clock.set(5 + LightingController.journalRefreshInterval)
        controller.settle()
        #expect(journal.records == 2)
        #expect(controller.prepareForExit(.hold) == 0)
        #expect(controller.prepareForExit(.fadeTo(controllerScenes()[1].id)) == 1)
    }
}

@MainActor
func contextOf(_ controller: LightingController) -> LightingContext {
    LightingContext(now: 0, rig: controller.rig, profiles: BuiltInProfiles.byID, scenes: controller.scenes)
}
