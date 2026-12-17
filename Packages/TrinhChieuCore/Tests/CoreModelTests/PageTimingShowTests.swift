import Foundation
import Testing

@testable import CoreModel

/// Bộ điều khiển có một nhịp trang cho bài hát mẫu (TA.6 PR 2): A1 lúc 0, A2 lúc 10, B1 lúc 20, B3 lúc 30 giây theo bản
/// `hymn` dài 40 giây. Trang B2 (tắt) không có mốc.
@MainActor struct PageTimingHarness {
    let audio = AudioHarness()
    let track: PageTimingTrack

    init(cues: [PageTimingTrack.Cue]? = nil, settings: ShowSettings = ShowSettings(followPageTiming: true)) {
        let song = audio.library.song
        let slides = song.groups.flatMap(\.slides).map(\.id)
        track = PageTimingTrack(
            id: fixedID(700), presentationID: song.id, mediaID: AudioHarness.hymn, mediaDuration: 40,
            cues: cues ?? [
                .init(at: 0, slideID: slides[0]), .init(at: 10, slideID: slides[1]),
                .init(at: 20, slideID: slides[2]), .init(at: 30, slideID: slides[4]),
            ],
            recordedAt: Date(timeIntervalSince1970: 1_700_000_000))
        audio.library.provider.pageTimingTracks = [track]
        audio.controller.updateSettings(settings)
    }

    var controller: ShowController { audio.controller }
    var state: ShowState { audio.controller.state }
    var slideIndex: Int? { state.live?.slideIndex }

    @discardableResult func send(_ command: ShowCommand) -> CommandResult {
        audio.send(command)
    }

    /// Lên bài, phát bản nhạc của nhịp.
    func start() {
        send(.goLive(audio.library.songSource, slideIndex: 0))
        send(.playAudio(AudioHarness.hymn, loop: false))
    }

    /// Đồng hồ chạy thêm `seconds` giây rồi gọi nhịp nhanh.
    @discardableResult func run(_ seconds: Double) -> Bool {
        audio.clock.advance(by: seconds)
        return controller.tickPageTiming()
    }
}

@MainActor @Suite("TA.6 PR 2: nhịp trang trong ShowController")
struct PageTimingShowTests {
    @Test("Phát nhạc khi bài đang lên màn: tự bật, trang chuyển đúng mốc trừ 0,25 giây, nhật ký có fromSlide")
    func followsCues() throws {
        let world = PageTimingHarness()
        world.start()
        let run = try #require(world.state.pageTiming)
        #expect(run.trackID == world.track.id && run.player.status == .following)
        #expect(run.playbackID == world.state.audio?.playbackID)
        #expect(!world.run(9.7))
        #expect(world.slideIndex == 0)
        #expect(world.run(0.1))
        #expect(world.slideIndex == 1)
        let event = try #require(world.audio.log.events.last { $0.type == .goLive })
        #expect(event.slideID == world.audio.library.song.groups[0].slides[1].id && event.fromSlide == true)
        world.run(10)
        #expect(world.slideIndex == 2)
        // Trang B2 tắt, không mốc: B3 lên thẳng.
        world.run(10)
        #expect(world.slideIndex == 4)
        #expect(world.state.pageTiming?.player.status == .finished)
        // Không trả lại cùng mốc.
        #expect(!world.run(1))
    }

    @Test("Tạm dừng nhạc 30 giây: không đổi trang; phát tiếp: tiếp tục đúng; tua lùi: về trang của vị trí mới")
    func pauseAndSeek() {
        let world = PageTimingHarness()
        world.start()
        world.run(12)
        #expect(world.slideIndex == 1)
        world.send(.setAudioPaused(true))
        #expect(!world.run(30))
        #expect(world.slideIndex == 1 && world.state.pageTiming != nil)
        world.send(.setAudioPaused(false))
        world.run(8)
        #expect(world.slideIndex == 2)
        world.send(.seekAudio(to: 5))
        world.run(0.1)
        #expect(world.slideIndex == 0)
    }

    @Test("Bấm tay trang khác: tạm dừng; theo lại: về đúng trang theo vị trí")
    func manualThenResume() throws {
        let world = PageTimingHarness()
        world.start()
        world.run(25)
        #expect(world.slideIndex == 2)
        // Mọi lần bấm tay đều tạm dừng, kể cả bấm lại đúng trang nhịp vừa đưa lên.
        world.send(.goLive(world.audio.library.songSource, slideIndex: 2))
        #expect(world.state.pageTiming?.player.status == .pausedByUser)
        #expect(world.send(.resumePageTiming) == .applied)
        #expect(world.slideIndex == 2)
        world.send(.goLive(world.audio.library.songSource, slideIndex: 0))
        #expect(world.state.pageTiming?.player.status == .pausedByUser)
        #expect(!world.run(10))
        #expect(world.slideIndex == 0)
        #expect(world.send(.resumePageTiming) == .applied)
        #expect(world.slideIndex == 4)
        #expect(world.state.pageTiming?.player.isFollowing == true)
        #expect(world.send(.resumePageTiming) == .ignored(.nothingLive))
    }

    @Test("Dừng nhạc, đổi bài, Xoá tất cả: thôi theo; lần phát mới tự bật lại")
    func stops() {
        let world = PageTimingHarness()
        world.start()
        #expect(world.state.pageTiming != nil)
        world.send(.stopAudio(fade: 0))
        #expect(world.state.pageTiming == nil)

        world.send(.playAudio(AudioHarness.hymn, loop: false))
        #expect(world.state.pageTiming != nil)
        world.send(.goLive(.presentation(id: world.audio.library.short.id, arrangementID: nil), slideIndex: 0))
        #expect(world.state.pageTiming == nil)
        // Trở lại bài khi bản nhạc vẫn là lần phát cũ: không tự bật lại.
        world.send(.goLive(world.audio.library.songSource, slideIndex: 0))
        #expect(world.state.pageTiming == nil)

        world.send(.playAudio(AudioHarness.hymn, loop: false))
        #expect(world.state.pageTiming != nil)
        world.send(.clearAll)
        #expect(world.state.pageTiming == nil)
    }

    @Test("Thôi theo bằng lệnh: không tự bật lại cho lần phát đó; bật lại bằng lệnh nhảy ngay tới mốc")
    func commandOnOff() throws {
        let world = PageTimingHarness()
        world.start()
        #expect(world.send(.setPageTiming(trackID: nil)) == .applied)
        #expect(world.state.pageTiming == nil)
        #expect(!world.run(15))
        #expect(world.state.pageTiming == nil && world.slideIndex == 0)
        #expect(world.send(.setPageTiming(trackID: nil)) == .ignored(.nothingLive))
        #expect(world.send(.setPageTiming(trackID: UUID())) == .ignored(.notFound))
        #expect(world.send(.setPageTiming(trackID: world.track.id)) == .applied)
        #expect(world.slideIndex == 1)
        #expect(world.state.pageTiming?.player.status == .following)
    }

    @Test("Mặc định, tắt thiết lập, bản nhạc khác, bài khác: không tự bật; lệnh vẫn bật được")
    func noAutoStart() {
        #expect(!ShowSettings().followPageTiming)
        let defaults = PageTimingHarness(settings: ShowSettings())
        defaults.start()
        #expect(defaults.state.pageTiming == nil)
        #expect(!defaults.run(15))
        #expect(defaults.slideIndex == 0)
        #expect(defaults.send(.setPageTiming(trackID: defaults.track.id)) == .applied)
        #expect(defaults.slideIndex == 1)

        let off = PageTimingHarness(settings: ShowSettings(followPageTiming: false))
        off.start()
        #expect(off.state.pageTiming == nil)
        #expect(!off.run(15))
        #expect(off.slideIndex == 0)

        let other = PageTimingHarness()
        other.send(.goLive(other.audio.library.songSource, slideIndex: 0))
        other.send(.playAudio(AudioHarness.prelude, loop: false))
        #expect(other.state.pageTiming == nil)

        let notLive = PageTimingHarness()
        notLive.send(.playAudio(AudioHarness.hymn, loop: false))
        #expect(notLive.state.pageTiming == nil && notLive.state.live == nil)
        #expect(!notLive.run(15))
        #expect(notLive.state.live == nil)
    }

    @Test("Đóng băng: không đổi trang; bỏ Đóng băng: theo vị trí hiện tại")
    func freeze() {
        let world = PageTimingHarness()
        world.start()
        world.send(.setFreeze(true))
        #expect(!world.run(12))
        #expect(world.slideIndex == 0)
        world.send(.setFreeze(false))
        world.run(0.1)
        #expect(world.slideIndex == 1)
    }

    @Test("Nhịp cũ (đa số mốc trỏ trang đã xoá): bật nhưng không tự chuyển")
    func staleTrack() {
        let gone = (0..<3).map { PageTimingTrack.Cue(at: Double($0), slideID: UUID(hashing: "gone:\($0)")) }
        let slide = AudioHarness().library.song.groups[0].slides[1].id
        let world = PageTimingHarness(cues: gone + [.init(at: 5, slideID: slide)])
        world.start()
        #expect(world.state.pageTiming?.player.status == .stale)
        #expect(world.state.pageTiming?.player.staleCues == 3)
        #expect(!world.run(10))
        #expect(world.slideIndex == 0)
    }

    @Test("Ảnh chụp và khôi phục: nhịp còn, ở trạng thái tạm dừng bởi người trực; theo lại sau khi phát tiếp")
    func snapshotRestore() throws {
        let world = PageTimingHarness()
        world.start()
        world.run(12)
        let savedAt = world.audio.clock.now
        let snapshot = ShowSnapshot(state: world.state, savedAt: savedAt, appBuild: "test")
        let decoded = try #require(ShowSnapshot.decode(try snapshot.encoded()))
        #expect(decoded.pageTiming == world.state.pageTiming)
        let now = savedAt.addingTimeInterval(30)
        let (restored, dropped) = decoded.restoredState(provider: world.audio.library.provider, now: now)
        #expect(dropped.isEmpty)
        let run = try #require(restored.pageTiming)
        #expect(run.player.status == .pausedByUser)

        let clock = FakeClock(now: now)
        let controller = ShowController(
            provider: world.audio.library.provider, sink: RecordingSink(), resolver: FakeResolver(),
            log: InMemoryServiceLog(), clock: clock, state: restored)
        clock.advance(by: 20)
        #expect(!controller.tickPageTiming())
        #expect(controller.state.live?.slideIndex == 1)
        controller.send(.setAudioPaused(false))
        #expect(controller.send(.resumePageTiming) == .applied)
        clock.advance(by: 9)
        controller.tickPageTiming()
        #expect(controller.state.live?.slideIndex == 2)
    }

    @Test("Thứ tự hát có điệp khúc lặp: lần xuất hiện đếm đúng")
    func stepsCountOccurrences() {
        let library = SampleLibrary()
        let slides = library.song.groups.flatMap(\.slides)
        let entries = [slides[0], slides[2], slides[1], slides[2], slides[2]].map {
            SequencedSlide(slide: $0, groupID: nil, groupLabel: nil, indexInGroup: 0, presentationID: library.song.id)
        }
        let sequence = SlideSequence(
            source: library.songSource, title: "Bài", themeID: nil, slides: entries)
        let steps = PageTimingPlayer.steps(in: sequence)
        #expect(steps.map(\.occurrence) == [0, 0, 0, 1, 2])
        #expect(steps[4].slideID == slides[2].id)
    }

    @Test("Hành động mới mã hoá ổn định, được remote dùng")
    func controlAction() throws {
        let data = try JSONEncoder().encode(ControlAction.resumePageTiming)
        #expect(String(decoding: data, as: UTF8.self).contains("resumePageTiming"))
        #expect(try JSONDecoder().decode(ControlAction.self, from: data) == .resumePageTiming)
        #expect(ControlAction.resumePageTiming.isRemoteSafe)
        #expect(
            KeyBindingCatalog.groups(macros: [], bindings: []).flatMap(\.rows).contains {
                $0.action == .resumePageTiming
            })
    }

    @Test("Thiết lập cũ thiếu trường: mặc định tắt")
    func settingsDefault() throws {
        let decoded = try JSONDecoder().decode(ShowSettings.self, from: Data(#"{"advanceToNextItem":true}"#.utf8))
        #expect(!decoded.followPageTiming)
        let on = try JSONDecoder().decode(
            ShowSettings.self, from: JSONEncoder().encode(ShowSettings(followPageTiming: true)))
        #expect(on.followPageTiming)
    }
}
