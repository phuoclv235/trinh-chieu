import Foundation
import Testing

@testable import CoreModel

/// Trạng thái mong đợi sau khi mở lại một ảnh chụp lúc `now` khi thư viện còn đủ: áp các quy tắc "không khôi phục"
/// của TR.2 mục 1 lên trạng thái gốc.
enum SnapshotExpectation {
    static func restored(from original: ShowState, savedAt: Date, now: Date) -> ShowState {
        var expected = original
        expected.isFrozen = false
        expected.isRehearsal = false
        expected.releasedBackgroundOverride = nil
        expected.lastClear = nil
        expected.failedActions = []
        expected.stageInput = .off
        expected.stageMessageFlashStart = nil
        if expected.plannedStartEvent?.outcome == .deferred {
            expected.plannedStartEvent?.outcome = .expired
        }
        if var auto = original.autoAdvance, auto.slideID == original.live?.slideID {
            auto.remaining = min(auto.remaining(at: savedAt), SlideAction.autoAdvanceRange.upperBound)
            auto.dueAt = nil
            auto.isPausedByUser = true
            auto.mediaEnded = false
            expected.autoAdvance = auto
        } else {
            expected.autoAdvance = nil
        }
        // TA.6: nhịp trang giữ khi bản nhạc của nó còn ở lớp Âm thanh (chưa mờ dần), tạm dừng bởi người trực.
        if var run = original.pageTiming, let audio = original.audio, audio.playbackID == run.playbackID,
            audio.fadeOutUntil == nil
        {
            run.player.pauseByUser()
            expected.pageTiming = run
        } else {
            expected.pageTiming = nil
        }
        let captions = original.captions
        expected.captions = CaptionState(visible: captions.visible, language: captions.language, style: captions.style)
        expected.live?.wentLiveAt = now
        for (kind, layer) in original.layers {
            if case .media(let id, _) = layer {
                expected.layers[kind] = .media(id, startedAt: now)
            }
        }
        if case .media(let id, _)? = original.backgroundUnderInput {
            expected.backgroundUnderInput = .media(id, startedAt: now)
        }
        // T1.19: clip ghim đã phát hết không phát lại; đổi ý tại chỗ chỉ giữ cho lớp còn media ghim.
        for layer in ShowSnapshot.endedLayers(of: original) {
            if layer == .background {
                expected.layers[.background] = expected.backgroundUnderInput
                expected.backgroundUnderInput = nil
            } else {
                expected.layers[layer] = nil
            }
        }
        // T1.31: clip đã phát hết không trở lại lớp thì Cảnh trước của nó về luôn.
        for case .layer(let layer) in original.attachedLooks.map(\.owner) where expected.pinnedMedia(layer) == nil {
            expected.releaseAttachedLook(.layer(layer), isKnown: { _ in true })
        }
        expected.layerEndOverride = original.layerEndOverride.filter { layer, _ in
            if case .media? = expected.layers[layer] {
                return true
            }
            return false
        }
        // T1.22: video đang tạm dừng mở lại vẫn dừng đúng vị trí, gắn vào lần phát dựng lại; mốc đang chạy bỏ.
        var transport: [LayerKind: LayerTransport] = [:]
        for layer in LayerKind.pinnable {
            guard let current = original.transport(of: layer), current.isPaused,
                case .media(let id, let since)? = expected.layers[layer]
            else {
                continue
            }
            transport[layer] = LayerTransport(
                playbackID: SceneResolver.pinnedPlaybackID(id, since: since, layer: layer), startedAt: since,
                offset: current.safeOffset, isPaused: true)
        }
        expected.layerTransport = transport
        expected.endedPlaybacks = []
        expected.failedEndCue = [:]
        if let audio = original.audio {
            if audio.fadeOutUntil != nil {
                expected.audio = nil
            } else {
                var paused = audio
                paused.offset = max(0, audio.position(at: savedAt))
                paused.startedAt = now
                paused.isPaused = true
                expected.audio = paused
            }
        }
        return expected
    }
}

/// Ghi lại các trạng thái bộ điều khiển giao cho sổ.
final class RecordingJournal: ShowJournaling, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [ShowState] = []

    func record(_ state: ShowState) {
        lock.lock()
        recorded.append(state)
        lock.unlock()
    }

    var states: [ShowState] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

@MainActor @Suite("Ảnh chụp trạng thái (TR.2)")
struct ShowSnapshotTests {
    let savedAt = Date(timeIntervalSince1970: 1_800_000_100)
    let now = Date(timeIntervalSince1970: 1_800_000_160)

    /// Bài hát đang chiếu trang 2, video nền ghim, nhạc đang phát, cảnh đầu ra, phụ đề và khoá bật.
    func busyState(_ library: SampleLibrary, audio: MediaID) -> ShowState {
        var state = ShowState(activePlanID: library.plan.id, selected: library.planItem(202))
        state.live = LivePosition(
            source: library.planItem(202), slideIndex: 1, slideID: fixedID(2), wentLiveAt: savedAt)
        state.layers[.slide] = .slide(slideID: fixedID(2))
        state.layers[.background] = .media(library.media, startedAt: savedAt.addingTimeInterval(-50))
        state.backgroundUnderInput = .background(library.theme.background, origin: library.theme.id)
        state.layers[.overlay] = .media(library.media, startedAt: savedAt)
        state.isFrozen = true
        state.isRehearsal = true
        state.isLocked = true
        state.mediaMuted = true
        state.looks[.broadcast] = OutputLook.builtIns(canvas: .fullHD)[1].id
        state.captions = CaptionState(
            isRunning: true, isPaused: true, visible: [.broadcast], language: [.broadcast: "en"],
            frame: CaptionFrameSnapshot(lines: ["en": ["Grace"]]), style: [.broadcast: .block])
        state.audio = AudioLayerState(mediaID: audio, startedAt: savedAt.addingTimeInterval(-42), offset: 8)
        state.audioQueue = [audio]
        state.releasedBackgroundOverride = library.media
        state.lastClear = LayerClear(layer: .overlay, at: savedAt, duration: 1)
        state.settings = ShowSettings(advanceToNextItem: false, audioFadeDuration: 2, clearFadeDuration: 1)
        state.timers = [
            1: TimerState(
                setup: .countdown(duration: 1_500), startedAt: savedAt.addingTimeInterval(-90), accumulated: 30),
            3: TimerState(setup: .countUp, accumulated: 12.5),
        ]
        return state
    }

    func libraryWithAudio() -> (SampleLibrary, MediaID) {
        let library = SampleLibrary()
        let audio: MediaID = "aaaaaaaaaaaa"
        library.provider.mediaURLs[audio] = URL(fileURLWithPath: "/tmp/aaaaaaaaaaaa.mp3")
        return (library, audio)
    }

    @Test("Mọi trường của ShowState được quyết khôi phục hay không")
    func coverage() {
        let fields = Set(Mirror(reflecting: ShowState()).children.compactMap(\.label))
        let decided = ShowSnapshot.restoredFields.union(ShowSnapshot.notRestoredFields)
        let undecided = fields.subtracting(decided).sorted()
        #expect(undecided.isEmpty, "Trường chưa quyết khôi phục hay không trong ShowSnapshot: \(undecided)")
        #expect(decided.subtracting(fields).isEmpty, "Tên trường không còn trong ShowState")
        #expect(ShowSnapshot.restoredFields.isDisjoint(with: ShowSnapshot.notRestoredFields))

        let captionFields = Set(Mirror(reflecting: CaptionState()).children.compactMap(\.label))
        let captionDecided = ShowSnapshot.restoredCaptionFields.union(ShowSnapshot.notRestoredCaptionFields)
        let captionUndecided = captionFields.subtracting(captionDecided).sorted()
        #expect(captionUndecided.isEmpty, "Trường phụ đề chưa quyết: \(captionUndecided)")
        #expect(captionDecided.subtracting(captionFields).isEmpty)
    }

    @Test("Mã hoá rồi giải mã ra đúng ảnh chụp, cùng nội dung thì cùng byte")
    func codingRoundTrip() throws {
        let (library, audio) = libraryWithAudio()
        let snapshot = ShowSnapshot(state: busyState(library, audio: audio), savedAt: savedAt, appBuild: "42")
        let data = try snapshot.encoded()
        #expect(ShowSnapshot.decode(data) == snapshot)
        #expect(try ShowSnapshot.decode(data)?.encoded() == data)
    }

    @Test("Mở lại: đúng chương trình, trang, lớp; Đóng băng, Tập dượt, phiên dịch về tắt; nhạc tạm dừng đúng chỗ")
    func restoreRules() throws {
        let (library, audio) = libraryWithAudio()
        let original = busyState(library, audio: audio)
        let snapshot = ShowSnapshot(state: original, savedAt: savedAt, appBuild: "42")
        let (state, dropped) = snapshot.restoredState(provider: library.provider, now: now)
        #expect(dropped.isEmpty)
        #expect(state == SnapshotExpectation.restored(from: original, savedAt: savedAt, now: now))
        #expect(state.live?.slideID == fixedID(2))
        #expect(!state.isFrozen && !state.isRehearsal)
        #expect(!state.captions.isRunning && !state.captions.isPaused && state.captions.frame.isEmpty)
        #expect(state.captions.visible == [.broadcast] && state.captions.style(for: .broadcast) == .block)
        #expect(state.audio?.isPaused == true)
        #expect(state.audio?.position(at: now.addingTimeInterval(100)) == 50)
        #expect(state.layers[.background] == .media(library.media, startedAt: now))
        #expect(state.isLocked && state.mediaMuted)
    }

    @Test("Nhạc đang mờ dần lúc crash thì không khôi phục")
    func fadingAudioNotRestored() {
        let (library, audio) = libraryWithAudio()
        var original = ShowState()
        let until = savedAt.addingTimeInterval(1)
        original.audio = AudioLayerState(mediaID: audio, startedAt: savedAt, fadeOutUntil: until)
        let snapshot = ShowSnapshot(state: original, savedAt: savedAt, appBuild: "")
        let (state, dropped) = snapshot.restoredState(provider: library.provider, now: now)
        #expect(state.audio == nil)
        #expect(dropped.isEmpty)
    }

    @Test("Bài đang chiếu bị xoá: lớp chữ trống, phần còn lại vẫn khôi phục")
    func deletedSong() {
        let (library, audio) = libraryWithAudio()
        let original = busyState(library, audio: audio)
        let snapshot = ShowSnapshot(state: original, savedAt: savedAt, appBuild: "")
        library.provider.presentations[library.song.id] = nil
        let (state, dropped) = snapshot.restoredState(provider: library.provider, now: now)
        #expect(dropped == [.live(library.planItem(202))])
        #expect(state.live == nil && state.layers[.slide] == nil)
        #expect(state.layers[.background] == .media(library.media, startedAt: now))
        #expect(state.audio?.mediaID == audio)
    }

    @Test("Media ghim bị xoá: lớp nền trở lại nền theo trang, lớp phủ trống, dropped đủ")
    func deletedMedia() {
        let (library, audio) = libraryWithAudio()
        let original = busyState(library, audio: audio)
        let snapshot = ShowSnapshot(state: original, savedAt: savedAt, appBuild: "")
        library.provider.mediaURLs[library.media] = nil
        library.provider.mediaURLs[audio] = nil
        let (state, dropped) = snapshot.restoredState(provider: library.provider, now: now)
        #expect(Set(dropped) == [.layer(.background), .layer(.overlay), .audio(audio), .queued(audio)])
        #expect(state.layers[.background] == .background(library.theme.background, origin: library.theme.id))
        #expect(state.backgroundUnderInput == nil && state.layers[.overlay] == nil)
        #expect(state.audio == nil && state.audioQueue.isEmpty)
        #expect(state.live?.slideID == fixedID(2))
    }

    @Test("Chương trình bị xoá: vị trí theo mục trống, chương trình vẫn chọn")
    func deletedPlan() {
        let (library, audio) = libraryWithAudio()
        let snapshot = ShowSnapshot(state: busyState(library, audio: audio), savedAt: savedAt, appBuild: "")
        library.provider.plans[library.plan.id] = nil
        let (state, dropped) = snapshot.restoredState(provider: library.provider, now: now)
        #expect(dropped == [.live(library.planItem(202))])
        #expect(state.live == nil)
    }

    @Test("Trang đang chiếu bị xoá khỏi bài: lấy trang ở cùng chỉ số, như khi sửa bài lúc đang chiếu")
    func editedSlide() {
        let library = SampleLibrary()
        var state = ShowState()
        state.live = LivePosition(source: library.songSource, slideIndex: 4, slideID: fixedID(77), wentLiveAt: savedAt)
        state.layers[.slide] = .slide(slideID: fixedID(77))
        let snapshot = ShowSnapshot(state: state, savedAt: savedAt, appBuild: "")
        let (restored, dropped) = snapshot.restoredState(provider: library.provider, now: now)
        #expect(dropped.isEmpty)
        #expect(restored.live?.slideID == fixedID(5))
        #expect(restored.layers[.slide] == .slide(slideID: fixedID(5)))
        // Trang mới có nền riêng: nền theo trang lấy nền đó.
        #expect(restored.layers[.background] == .background(.color(SampleLibrary.red), origin: fixedID(5)))

        state.live?.slideIndex = 9
        let (gone, goneDropped) = ShowSnapshot(state: state, savedAt: savedAt, appBuild: "")
            .restoredState(provider: library.provider, now: now)
        #expect(gone.live == nil && gone.layers[.slide] == nil)
        #expect(goneDropped == [.live(library.songSource)])
    }

    @Test("Trang chương trình đang dở (TD.7): mở lại vẫn trở về được; khác chương trình đang chọn thì bỏ")
    func planResume() throws {
        let library = SampleLibrary()
        let resume = LivePosition(
            source: library.planItem(202), slideIndex: 1, slideID: fixedID(2), wentLiveAt: savedAt)
        var state = ShowState(activePlanID: library.plan.id)
        state.live = LivePosition(source: library.songSource, slideIndex: 0, slideID: fixedID(1), wentLiveAt: savedAt)
        state.layers[.slide] = .slide(slideID: fixedID(1))
        state.planResume = resume
        let snapshot = ShowSnapshot(state: state, savedAt: savedAt, appBuild: "")
        let decoded = try #require(ShowSnapshot.decode(try snapshot.encoded()))
        #expect(decoded == snapshot)
        #expect(decoded.restoredState(provider: library.provider, now: now).state.planResume == resume)

        state.activePlanID = fixedID(999)
        let other = ShowSnapshot(state: state, savedAt: savedAt, appBuild: "")
        #expect(other.restoredState(provider: library.provider, now: now).state.planResume == nil)
    }

    @Test("Cảnh đầu ra tự tạo bị xoá: đầu ra đó về Toàn màn")
    func deletedLook() {
        let library = SampleLibrary()
        var state = ShowState()
        state.looks[.program] = fixedID(555)
        let (restored, dropped) = ShowSnapshot(state: state, savedAt: savedAt, appBuild: "")
            .restoredState(provider: library.provider, now: now)
        #expect(restored.looks.isEmpty)
        #expect(dropped == [.look(.program)])
    }

    @Test("Nguồn vào ghim giữ nguyên dù thiết bị chưa cắm lại")
    func pinnedInputKept() {
        let library = SampleLibrary()
        var state = ShowState()
        let ref = InputRef(id: .zoomWindow)
        state.pinnedInput = ref
        state.layers[.zoom] = .input(ref)
        state.layers[.background] = .background(library.theme.background, origin: library.theme.id)
        let (restored, dropped) = ShowSnapshot(state: state, savedAt: savedAt, appBuild: "")
            .restoredState(provider: library.provider, now: now)
        #expect(dropped.isEmpty)
        #expect(restored == state)
    }

    // MARK: - Ảnh chụp trước T1.25 (nguồn vào ở lớp nền)

    /// Ảnh chụp theo dạng cũ: `layers.background` là `.input`, nền nằm dưới ở `backgroundUnderInput`.
    func legacySnapshotData(under: LayerState?, crop: UnitRect = UnitRect(x: 0, y: 0.1, width: 1, height: 0.8)) throws
        -> Data
    {
        var state = ShowState()
        let ref = InputRef(id: .zoomWindow, crop: crop)
        state.pinnedInput = ref
        state.layers[.background] = .input(ref)
        state.backgroundUnderInput = under
        let data = try ShowSnapshot(state: state, savedAt: savedAt, appBuild: "0.9.10").encoded()
        let json = String(decoding: data, as: UTF8.self)
        // Khoá lớp "zoom" (không phải giá trị "zoom" của kiểu đếm ngược TB.5).
        #expect(json.contains("\"background\"") && !json.contains("\"zoom\":"))
        return data
    }

    @Test("Ảnh chụp cũ: nguồn ở lớp nền chuyển sang lớp Zoom, nền trang trở lại lớp nền")
    func legacyInputMovesToZoom() throws {
        let library = SampleLibrary()
        let page = LayerState.background(library.theme.background, origin: library.theme.id)
        let snapshot = try #require(ShowSnapshot.decode(try legacySnapshotData(under: page)))
        let (restored, dropped) = snapshot.restoredState(provider: library.provider, now: now)
        let ref = InputRef(id: .zoomWindow, crop: UnitRect(x: 0, y: 0.1, width: 1, height: 0.8))
        #expect(dropped.isEmpty)
        #expect(restored.layers == [.zoom: .input(ref), .background: page])
        #expect(restored.pinnedInput == ref && restored.backgroundUnderInput == nil)
        #expect(!restored.isBackgroundPinned)
        // Ghi lại theo dạng mới, đọc lại y nguyên.
        let again = ShowSnapshot(state: restored, savedAt: savedAt, appBuild: "")
            .restoredState(provider: library.provider, now: now).state
        #expect(again == restored)
    }

    @Test("Ảnh chụp cũ: media ghim dưới Zoom thành media ghim ở lớp nền, chạy lại từ lúc mở")
    func legacyMediaUnderInput() throws {
        let library = SampleLibrary()
        let pinned = LayerState.media(library.media, startedAt: savedAt)
        let snapshot = try #require(ShowSnapshot.decode(try legacySnapshotData(under: pinned)))
        let (restored, dropped) = snapshot.restoredState(provider: library.provider, now: now)
        #expect(dropped.isEmpty)
        #expect(restored.layers[.background] == .media(library.media, startedAt: now))
        #expect(restored.layers[.zoom] != nil && restored.pinnedInput?.id == .zoomWindow)
        #expect(restored.isBackgroundPinned)
    }

    @Test("Ảnh chụp cũ: không có nền dưới nguồn, hoặc nền dưới đã mất: lớp nền trống, Zoom vẫn khôi phục")
    func legacyWithoutUsableUnder() throws {
        let library = SampleLibrary()
        let bare = try #require(ShowSnapshot.decode(try legacySnapshotData(under: nil)))
        let (restored, dropped) = bare.restoredState(provider: library.provider, now: now)
        #expect(dropped.isEmpty)
        #expect(restored.layers.keys.sorted { $0.rawValue < $1.rawValue } == [.zoom])

        let lost = LayerState.media("ffffffffffff", startedAt: savedAt)
        let gone = try #require(ShowSnapshot.decode(try legacySnapshotData(under: lost)))
        let (state, missing) = gone.restoredState(provider: library.provider, now: now)
        #expect(missing == [.layer(.background)])
        #expect(state.layers[.background] == nil && state.layers[.zoom] != nil)
    }

    @Test("Lớp Zoom có mà thiếu pinnedInput (tệp sửa tay): pinnedInput lấy từ lớp; pinnedInput thừa thì bỏ")
    func zoomLayerAndPinnedInputAgree() {
        let library = SampleLibrary()
        let ref = InputRef(id: .zoomWindow)
        var state = ShowState()
        state.layers[.zoom] = .input(ref)
        var restored = ShowSnapshot(state: state, savedAt: savedAt, appBuild: "")
            .restoredState(provider: library.provider, now: now).state
        #expect(restored.pinnedInput == ref)

        state = ShowState(pinnedInput: ref)
        restored =
            ShowSnapshot(state: state, savedAt: savedAt, appBuild: "")
            .restoredState(provider: library.provider, now: now).state
        #expect(restored.pinnedInput == nil && restored.layers.isEmpty)
    }

    // MARK: - Tệp hỏng

    @Test("Cắt cụt ở mọi vị trí byte: nil hoặc ảnh chụp hợp lệ, không sập")
    func truncated() throws {
        let (library, audio) = libraryWithAudio()
        let data = try ShowSnapshot(state: busyState(library, audio: audio), savedAt: savedAt, appBuild: "1").encoded()
        for length in 0..<data.count {
            if let snapshot = ShowSnapshot.decode(data.prefix(length)) {
                _ = snapshot.restoredState(provider: library.provider, now: now)
            }
        }
    }

    @Test("Đảo byte ngẫu nhiên có hạt giống: nil hoặc ảnh chụp hợp lệ")
    func flippedBytes() throws {
        let (library, audio) = libraryWithAudio()
        let data = try ShowSnapshot(state: busyState(library, audio: audio), savedAt: savedAt, appBuild: "1").encoded()
        var rng = FuzzRandom(seed: 2_026)
        for _ in 0..<500 {
            var bytes = [UInt8](data)
            for _ in 0..<Int.random(in: 1...4, using: &rng) {
                bytes[Int.random(in: 0..<bytes.count, using: &rng)] = UInt8.random(in: 0...255, using: &rng)
            }
            if let snapshot = ShowSnapshot.decode(Data(bytes)) {
                let (state, _) = snapshot.restoredState(provider: library.provider, now: now)
                #expect(!state.isFrozen && !state.isRehearsal)
            }
        }
    }

    @Test("0 byte, sai kiểu, phiên bản lạ: nil; trường lạ bỏ qua, trường thiếu lấy mặc định")
    func tolerantDecoding() {
        #expect(ShowSnapshot.decode(Data()) == nil)
        #expect(ShowSnapshot.decode(Data("[]".utf8)) == nil)
        #expect(ShowSnapshot.decode(Data(#"{"version":"1","savedAt":0}"#.utf8)) == nil)
        #expect(ShowSnapshot.decode(Data(#"{"version":2,"savedAt":0}"#.utf8)) == nil)
        #expect(ShowSnapshot.decode(Data(#"{"version":0,"savedAt":0}"#.utf8)) == nil)

        let json = #"""
            {"version":1,"savedAt":0,"future":{"x":1},"isLocked":true,
             "layers":{"slide":{"type":"slide","slideID":"00000000-0000-4000-8000-000000000002"},
                       "hologram":{"type":"slide","slideID":"00000000-0000-4000-8000-000000000002"},
                       "overlay":{"type":"laser"}},
             "looks":{"program":"00000000-0000-4000-8000-000000000009","moon":"00000000-0000-4000-8000-000000000009"},
             "captionStyles":{"program":"neon","stage":"outline"},
             "audioQueue":["aaaaaaaaaaaa",17],
             "timers":{"1":{"setup":{"type":"countUp"},"accumulated":4},
                       "9":{"setup":{"type":"countUp"},"accumulated":1},
                       "x":{"setup":{"type":"countUp"},"accumulated":1},
                       "3":{"setup":{"type":"countUp"},"accumulated":-5},
                       "4":{"setup":{"type":"countdown","duration":0},"accumulated":0},
                       "2":{"setup":{"type":"sundial"},"accumulated":1}}}
            """#
        let snapshot = ShowSnapshot.decode(Data(json.utf8))
        #expect(snapshot?.isLocked == true)
        #expect(snapshot?.layers == [.slide: .slide(slideID: fixedID(2))])
        #expect(snapshot?.looks == [.program: fixedID(9)])
        #expect(snapshot?.captionStyles == [.stage: .outline])
        #expect(snapshot?.captionLanguages == CaptionState.defaultLanguages)
        #expect(snapshot?.audioQueue == ["aaaaaaaaaaaa"])
        #expect(snapshot?.settings == ShowSettings())
        #expect(snapshot?.timers == [1: TimerState(setup: .countUp, accumulated: 4)])
        // Tệp trước TD.5 không có `timers`: đọc được, không có đồng hồ.
        #expect(ShowSnapshot.decode(Data(#"{"version":1,"savedAt":0}"#.utf8))?.timers == [:])
    }

    @Test("Đồng hồ đang chạy lúc crash: mở lại chạy tiếp theo đồng hồ treo tường, tính cả lúc máy tắt")
    func runningTimerContinues() throws {
        let (library, audio) = libraryWithAudio()
        let original = busyState(library, audio: audio)
        let snapshot = ShowSnapshot(state: original, savedAt: savedAt, appBuild: "42")
        let data = try snapshot.encoded()
        let decoded = try #require(ShowSnapshot.decode(data))
        let (state, _) = decoded.restoredState(provider: library.provider, now: now)
        #expect(state.timers == original.timers)
        // Chạy từ savedAt - 90, đã có 30 giây trước đó; lúc now (savedAt + 60) đã chạy 180 giây.
        // Mốc giờ là số thực tính từ 2001: so có sai số.
        let running = try #require(state.timers[1]?.value(at: now))
        #expect(abs(running - (1_500 - 180)) < 1e-6)
        #expect(state.timers[3]?.value(at: now) == 12.5)
    }

    // MARK: - Bộ điều khiển giao cho sổ

    @Test("Bộ điều khiển giao trạng thái cho sổ sau lệnh có tác dụng, không sau lệnh bị bỏ qua hay chữ phụ đề")
    func controllerRecords() {
        let library = SampleLibrary()
        let journal = RecordingJournal()
        let clock = FakeClock()
        let controller = ShowController(
            provider: library.provider, sink: RecordingSink(), resolver: FakeResolver(), log: InMemoryServiceLog(),
            clock: clock, journal: journal)
        #expect(controller.send(.goLive(library.songSource, slideIndex: 0)) == .applied)
        #expect(journal.states.last == controller.state)
        #expect(controller.send(.previous) == .ignored(.atStart))
        #expect(journal.states.count == 1)
        controller.send(.setCaptionsRunning(true))
        controller.send(.updateCaptions(CaptionFrameSnapshot(lines: ["vi": ["Ân điển"]])))
        #expect(journal.states.count == 2)
        controller.updateSettings(ShowSettings(advanceToNextItem: false))
        #expect(journal.states.count == 3)
        clock.fire()
        #expect(journal.states.count == 3, "nhịp không đổi gì thì không giao")
    }

    @Test("Nhạc đang phát: mỗi nhịp đều giao cho sổ để vị trí khi mở lại sát lúc crash")
    func tickRecordsRunningAudio() {
        let (library, audio) = libraryWithAudio()
        let journal = RecordingJournal()
        let clock = FakeClock()
        let controller = ShowController(
            provider: library.provider, sink: RecordingSink(), resolver: FakeResolver(), log: InMemoryServiceLog(),
            clock: clock, journal: journal)
        controller.send(.playAudio(audio, loop: false))
        let count = journal.states.count
        clock.advance(by: 1)
        clock.fire()
        #expect(journal.states.count == count + 1)
        controller.send(.setAudioPaused(true))
        let paused = journal.states.count
        clock.fire()
        #expect(journal.states.count == paused)
    }
}
