import Foundation
import Testing

@testable import Lighting

/// Sổ giả ghi lại luồng gọi `read()`.
private final class ThreadRecordingJournal: LightingJournaling, @unchecked Sendable {
    private let lock = NSLock()
    private let entry: LightingJournalEntry?
    private var mainThreadReads: [Bool] = []

    init(_ entry: LightingJournalEntry?) { self.entry = entry }

    func record(_ entry: LightingJournalEntry) {}
    func flush() {}

    func read() -> LightingJournalEntry? {
        lock.lock()
        mainThreadReads.append(Thread.isMainThread)
        lock.unlock()
        return entry
    }

    var reads: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return mainThreadReads
    }
}

@Suite("Thiết lập đèn theo máy và chính sách khôi phục (TL.5)")
struct LightingSettingsTests {
    private func decode(_ json: String) -> LightingSettings? {
        try? JSONDecoder().decode(LightingSettings.self, from: Data(json.utf8))
    }

    @Test("Mặc định tắt; vòng mã hoá giữ mọi trường")
    func roundTrip() throws {
        #expect(LightingSettings().isEnabled == false)
        #expect(LightingSettings().cable == .automatic)
        #expect(LightingSettings().exitMode == .hold)
        let scene = testID(77)
        let values = [
            LightingSettings(),
            LightingSettings(
                isEnabled: true, cable: .fixed("EN123456"), confirmedCables: ["EN123456", "A1"],
                exitMode: .restScene(scene), handedOff: true),
        ]
        for value in values {
            let data = try JSONEncoder().encode(value)
            #expect(try JSONDecoder().decode(LightingSettings.self, from: data) == value)
        }
        // Ghi phẳng, không dạng enum tự sinh.
        let text = String(decoding: try JSONEncoder().encode(values[1]), as: UTF8.self)
        #expect(text.contains("\"cable\":\"fixed\""))
        #expect(text.contains("\"exitMode\":\"restScene\""))
        #expect(values[1].forExport.handedOff == false)
        #expect(values[1].forExport.cable == values[1].cable)
    }

    @Test("Trường hỏng, thiếu, khoá lạ về mặc định từng trường; không phải đối tượng thì về mặc định cả")
    func lenient() {
        #expect(decode("{}") == LightingSettings())
        #expect(decode("[1,2]") == LightingSettings())
        #expect(decode("\"x\"") == LightingSettings())
        let mixed = decode(
            """
            {"isEnabled": true, "cable": "fixed", "cableName": 5, "confirmedCables": ["A", 3, "", " B ", "A"],
             "exitMode": "restScene", "exitSceneID": "khong-phai-uuid", "handedOff": "có", "la": 1}
            """)
        #expect(mixed?.isEnabled == true)
        #expect(mixed?.cable == .automatic)
        #expect(mixed?.confirmedCables == ["A", "B"])
        #expect(mixed?.exitMode == .hold)
        #expect(mixed?.handedOff == false)
        #expect(decode("{\"isEnabled\": \"bật\", \"cable\": \"lạ\"}") == LightingSettings())
    }

    @Test("Dây đã xác nhận: mới nhất trước, bỏ trùng, tối đa 8; quên được")
    func confirmedCables() {
        var settings = LightingSettings(confirmedCables: (1...12).map { "D\($0)" })
        #expect(settings.confirmedCables.count == LightingSettings.maxConfirmedCables)
        settings.confirm(cable: "D5")
        #expect(settings.confirmedCables.first == "D5")
        #expect(settings.confirmedCables.filter { $0 == "D5" }.count == 1)
        settings.confirm(cable: "Mới")
        #expect(settings.confirmedCables.first == "Mới")
        #expect(settings.confirmedCables.count == 8)
        settings.forget(cable: "Mới")
        #expect(!settings.confirmedCables.contains("Mới"))
    }

    @Test("Chỉ mời: sổ mới cũng không tự gửi")
    func offerOnlyPolicy() {
        var h = PlaybackHarness(scenes: controllerScenes())
        h.send(.runScene(controllerScenes()[0].id, fade: 0), at: 0)
        let saved = Date(timeIntervalSince1970: 1_000_000)
        let entry = LightingJournalEntry(playback: h.playback, rigID: nil, savedAt: saved)
        #expect(
            LightingRecovery.decide(entry: entry, now: saved + 60, clock: 1, policy: .offerOnly)
                == .offer(name: "Cảnh 1"))
        #expect(LightingRecovery.decide(entry: nil, now: saved, clock: 1, policy: .offerOnly) == .nothing)
    }

    @Test("Bộ điều phối: chỉ mời thì không giao ảnh chụp; đọc sổ không trên luồng chính")
    @MainActor
    func controllerOfferOnlyOffMain() async {
        var h = PlaybackHarness(scenes: controllerScenes())
        h.send(.runScene(controllerScenes()[0].id, fade: 0), at: 0)
        let entry = LightingJournalEntry(playback: h.playback, rigID: nil, savedAt: Date())
        let journal = ThreadRecordingJournal(entry)
        let sink = SnapshotCollector()
        let store = FixedStore(library: LightingLibrary(rig: PhuocRig.make(), scenes: controllerScenes()))
        let controller = LightingController(clock: ManualLightingClock(5), sink: sink, store: store, journal: journal)
        await controller.load(now: Date(), recovery: .offerOnly)
        #expect(sink.all.isEmpty)
        #expect(controller.state.recoveryOffer == "Cảnh 1")
        #expect(journal.reads == [false])

        let automatic = LightingController(
            clock: ManualLightingClock(5), sink: sink, store: store, journal: ThreadRecordingJournal(entry))
        await automatic.load(now: Date())
        #expect(sink.all.count == 1)
        #expect(automatic.profiles[BuiltInProfiles.rgb] != nil)
    }
}
