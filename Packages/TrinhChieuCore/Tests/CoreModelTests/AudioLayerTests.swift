import Foundation
import Testing

@testable import CoreModel

/// Bộ điều khiển kèm bộ ghi âm thanh và ba tệp nhạc (T1.18).
@MainActor struct AudioHarness {
    static let hymn: MediaID = "aaaaaaaaaaaa"
    static let prelude: MediaID = "bbbbbbbbbbbb"
    static let offering: MediaID = "cccccccccccc"
    static let video: MediaID = "abcdef012345"

    let library = SampleLibrary()
    let sink = RecordingSink()
    let audioSink = RecordingAudioSink()
    let log = InMemoryServiceLog()
    let clock = FakeClock()
    let controller: ShowController

    /// - Parameter itemAudio: nhạc gắn vào mục bài hát (202).
    init(itemAudio: PlanItemAudio? = nil) {
        let provider = library.provider
        for id in [Self.hymn, Self.prelude, Self.offering] {
            provider.mediaURLs[id] = URL(fileURLWithPath: "/tmp/\(id.rawValue).mp3")
        }
        if let itemAudio {
            var plan = library.plan
            plan.items[1] = .presentation(
                PlanPresentationItem(id: fixedID(202), presentationID: library.song.id, audio: itemAudio))
            provider.plans[plan.id] = plan
        }
        controller = ShowController(
            provider: provider, sink: sink, resolver: FakeResolver(), log: log, clock: clock, audioSink: audioSink)
    }

    var state: ShowState { controller.state }
    var audio: AudioLayerState? { controller.state.audio }
    var lastDelivery: RecordingAudioSink.Delivery? { audioSink.deliveries.last }

    @discardableResult func send(_ command: ShowCommand) -> CommandResult {
        controller.send(command)
    }

    func audioEvents() -> [ServiceLogEvent] {
        log.events.filter { $0.type == .audioPlay || $0.type == .audioStop }
    }
}

@MainActor @Suite("Lớp Âm thanh: phát, thay, tạm dừng, tua, dừng")
struct AudioLayerTests {
    @Test("Phát: lớp Âm thanh có bản, bộ phát nhận ngay, hình không đổi, nhật ký ghi bản")
    func play() throws {
        let harness = AudioHarness()
        harness.send(.goLive(harness.library.songSource, slideIndex: 0))
        let pictures = harness.sink.callCount
        #expect(harness.send(.playAudio(AudioHarness.hymn, loop: false)) == .applied)
        let audio = try #require(harness.audio)
        #expect(audio.mediaID == AudioHarness.hymn && !audio.loop && !audio.isPaused)
        #expect(audio.startedAt == harness.clock.now && audio.offset == 0 && audio.fadeOutUntil == nil)
        #expect(harness.lastDelivery == .init(audio: audio, crossfade: 0))
        #expect(harness.sink.callCount == pictures)
        #expect(harness.state.layers[.slide] != nil)
        let event = try #require(harness.audioEvents().last)
        #expect(event.type == .audioPlay && event.mediaID == AudioHarness.hymn && event.itemID == nil)
    }

    @Test("Bản mới thay bản đang phát bằng mờ chéo 1 giây")
    func replaceCrossfades() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        let first = try #require(harness.audio)
        harness.clock.advance(by: 30)
        harness.send(.playAudio(AudioHarness.prelude, loop: true))
        let second = try #require(harness.audio)
        #expect(second.mediaID == AudioHarness.prelude && second.loop)
        #expect(second.playbackID != first.playbackID && second.offset == 0)
        #expect(harness.lastDelivery?.crossfade == ShowController.audioCrossfade)
        // Phát lại cùng tệp cũng là một lần phát mới.
        harness.send(.playAudio(AudioHarness.prelude, loop: true))
        #expect(harness.audio?.playbackID != second.playbackID)
    }

    @Test("Tệp không có hoặc không phải âm thanh: bỏ qua, bộ phát không nhận gì")
    func rejectsMissingAndNonAudio() {
        let harness = AudioHarness()
        #expect(harness.send(.playAudio("ffffffffffff", loop: false)) == .ignored(.notFound))
        #expect(harness.send(.playAudio(AudioHarness.video, loop: false)) == .ignored(.notLiveable))
        #expect(harness.audio == nil && harness.audioSink.deliveries.isEmpty)
    }

    @Test("Định dạng lạ, không phần mở rộng, tệp thiếu trong hàng chờ: bỏ qua, lớp khác không đổi")
    func oddFilesAreIsolated() {
        let harness = AudioHarness()
        harness.library.provider.mediaURLs["dddddddddddd"] = URL(fileURLWithPath: "/tmp/dddddddddddd.xyz")
        harness.library.provider.mediaURLs["eeeeeeeeeeee"] = URL(fileURLWithPath: "/tmp/eeeeeeeeeeee")
        harness.send(.goLive(harness.library.songSource, slideIndex: 0))
        let layers = harness.state.layers
        #expect(harness.send(.playAudio("dddddddddddd", loop: false)) == .ignored(.notLiveable))
        #expect(harness.send(.playAudio("eeeeeeeeeeee", loop: false)) == .ignored(.notLiveable))
        #expect(harness.audio == nil && harness.state.layers == layers)
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        harness.send(.setAudioQueue(["ffffffffffff"]))
        #expect(harness.state.audioQueue.isEmpty)
    }

    @Test("Bộ phát báo tệp hỏng giữa chừng (như hết bản): sang bản kế, hình không đổi")
    func brokenFileAdvances() throws {
        let harness = AudioHarness()
        harness.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        harness.send(.setAudioQueue([AudioHarness.prelude]))
        let pictures = harness.sink.callCount
        harness.send(.advanceAudio(playbackID: try #require(harness.audio).playbackID))
        #expect(harness.audio?.mediaID == AudioHarness.prelude)
        #expect(harness.sink.callCount == pictures && harness.state.layers[.slide] != nil)
    }

    @Test("Tạm dừng rồi phát tiếp giữ đúng vị trí")
    func pauseResumeKeepsPosition() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        let playbackID = try #require(harness.audio).playbackID
        harness.clock.advance(by: 10)
        #expect(harness.send(.setAudioPaused(true)) == .applied)
        harness.clock.advance(by: 5)
        let paused = try #require(harness.audio)
        #expect(paused.isPaused && paused.position(at: harness.clock.now) == 10)
        harness.send(.setAudioPaused(false))
        harness.clock.advance(by: 3)
        let resumed = try #require(harness.audio)
        #expect(!resumed.isPaused && resumed.position(at: harness.clock.now) == 13)
        #expect(resumed.playbackID == playbackID)
        #expect(harness.audioSink.deliveries.count == 3)
        // Gửi lại đúng trạng thái đang có: không giao thêm.
        harness.send(.setAudioPaused(false))
        #expect(harness.audioSink.deliveries.count == 3)
    }

    @Test("Tua: vị trí mới tính từ lúc tua, giữ lần phát; số âm về 0")
    func seek() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        let playbackID = try #require(harness.audio).playbackID
        harness.clock.advance(by: 4)
        #expect(harness.send(.seekAudio(to: 90)) == .applied)
        harness.clock.advance(by: 2)
        #expect(harness.audio?.position(at: harness.clock.now) == 92)
        #expect(harness.audio?.playbackID == playbackID)
        harness.send(.seekAudio(to: -3))
        #expect(harness.audio?.position(at: harness.clock.now) == 0)
    }

    @Test("TR.1: tua tới vị trí không hữu hạn bị bỏ qua; mờ dần vô cực thì cắt, quá lớn thì tối đa một phút")
    func nonFiniteAudioValues() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        #expect(harness.send(.seekAudio(to: .infinity)) == .ignored(.notLiveable))
        #expect(harness.send(.seekAudio(to: .nan)) == .ignored(.notLiveable))
        #expect(try #require(harness.audio).offset == 0)
        #expect(harness.send(.stopAudio(fade: 1e300)) == .applied)
        let until = try #require(harness.audio?.fadeOutUntil)
        #expect(until == harness.clock.now.addingTimeInterval(ShowController.maxAudioFade))
        harness.send(.playAudio(AudioHarness.prelude, loop: false))
        #expect(harness.send(.stopAudio(fade: .infinity)) == .applied)
        #expect(harness.audio == nil)
    }

    @Test("Lớp trống: tạm dừng, tua, dừng, sang bản kế đều bỏ qua")
    func emptyLayerIgnores() {
        let harness = AudioHarness()
        #expect(harness.send(.setAudioPaused(true)) == .ignored(.nothingLive))
        #expect(harness.send(.seekAudio(to: 3)) == .ignored(.nothingLive))
        #expect(harness.send(.stopAudio(fade: 1.5)) == .ignored(.nothingLive))
        #expect(harness.send(.advanceAudio(playbackID: fixedID(1))) == .ignored(.nothingLive))
    }

    @Test("Dừng có mờ dần: đặt mốc, nhịp đồng hồ làm lớp trống khi hết mờ; nhật ký ghi dừng")
    func fadeOutThenEmpty() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        harness.send(.setAudioQueue([AudioHarness.prelude]))
        #expect(harness.send(.stopAudio(fade: 1.5)) == .applied)
        let fading = try #require(harness.audio)
        #expect(fading.fadeOutUntil == harness.clock.now.addingTimeInterval(1.5))
        #expect(harness.state.audioQueue.isEmpty)
        #expect(harness.lastDelivery?.audio == fading)
        harness.clock.advance(by: 1)
        harness.clock.fire()
        #expect(harness.audio != nil)
        harness.clock.advance(by: 1)
        harness.clock.fire()
        #expect(harness.audio == nil)
        #expect(harness.lastDelivery == .init(audio: nil, crossfade: 0))
        let stop = try #require(harness.audioEvents().last)
        #expect(stop.type == .audioStop && stop.mediaID == AudioHarness.hymn)
    }

    @Test("Dừng không mờ (⇧F4), dừng khi đang tạm dừng, dừng lần hai khi đang mờ: cắt ngay")
    func cutImmediately() {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        harness.send(.stopAudio(fade: 0))
        #expect(harness.audio == nil && harness.lastDelivery?.audio == nil)

        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        harness.send(.setAudioPaused(true))
        harness.send(.stopAudio(fade: 1.5))
        #expect(harness.audio == nil)

        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        harness.send(.stopAudio(fade: 1.5))
        harness.send(.stopAudio(fade: 0))
        #expect(harness.audio == nil)
    }

    @Test("Dừng khi lớp trống mà còn hàng chờ: xoá hàng chờ")
    func stopClearsQueueOnly() {
        let harness = AudioHarness()
        harness.send(.setAudioQueue([AudioHarness.prelude]))
        #expect(harness.send(.stopAudio(fade: 1.5)) == .applied)
        #expect(harness.state.audioQueue.isEmpty)
    }

    @Test("Xoá tất cả: tiếng mờ cùng hình 0,8 giây, hàng chờ bỏ ngay; chỉ có tiếng thì vẫn áp; F1 lần hai cắt")
    func clearAllFadesAudio() {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        harness.send(.setAudioQueue([AudioHarness.prelude]))
        #expect(harness.send(.clearAll) == .applied)
        #expect(harness.state.audioQueue.isEmpty)
        #expect(harness.audio?.fadeOutUntil == harness.clock.now.addingTimeInterval(0.8))
        harness.clock.advance(by: 0.3)
        #expect(harness.send(.clearAll) == .applied)
        #expect(harness.audio == nil)
        #expect(harness.lastDelivery == .init(audio: nil, crossfade: 0))
    }

    @Test("Xoá tất cả khi thiết lập 0: cắt ngay cả tiếng")
    func clearAllZeroCutsAudio() {
        let harness = AudioHarness()
        harness.controller.updateSettings(ShowSettings(clearFadeDuration: 0))
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        #expect(harness.send(.clearAll) == .applied)
        #expect(harness.audio == nil && harness.state.audioQueue.isEmpty)
    }

    @Test("Xoá một lớp hình không đụng tiếng")
    func clearLayerKeepsAudio() {
        let harness = AudioHarness()
        harness.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        harness.send(.clearLayer(.slide))
        harness.send(.clearLayer(.background))
        #expect(harness.audio?.mediaID == AudioHarness.hymn)
    }

    @Test("Đổi trang, đổi nền khi nhạc đang phát: nhạc chạy tiếp")
    func picturesDoNotStopAudio() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.prelude, loop: true))
        let playing = try #require(harness.audio)
        harness.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.send(.next)
        harness.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(harness.audio == playing)
        #expect(harness.audioSink.deliveries.count == 1)
    }

    @Test("Đóng băng không ảnh hưởng tiếng")
    func freezeDoesNotHoldAudio() {
        let harness = AudioHarness()
        harness.send(.setFreeze(true))
        #expect(harness.send(.playAudio(AudioHarness.hymn, loop: false)) == .applied)
        #expect(harness.lastDelivery?.audio?.mediaID == AudioHarness.hymn)
    }

    @Test("Tập dượt: phát và phát tiếp bị giữ lại; tạm dừng, dừng vẫn chạy")
    func rehearsalHoldsPlay() {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.prelude, loop: true))
        harness.send(.setRehearsal(true))
        #expect(harness.send(.playAudio(AudioHarness.hymn, loop: false)) == .ignored(.rehearsal))
        #expect(harness.audio?.mediaID == AudioHarness.prelude)
        #expect(harness.send(.setAudioPaused(true)) == .applied)
        #expect(harness.send(.setAudioPaused(false)) == .ignored(.rehearsal))
        #expect(harness.send(.stopAudio(fade: 0)) == .applied)
        #expect(harness.audio == nil)
    }
}

@MainActor @Suite("Lớp Âm thanh: hàng chờ")
struct AudioQueueTests {
    @Test("Hết bản: bản đầu hàng tự lên, không mờ chéo; playbackID cũ bị bỏ qua")
    func advancesThroughQueue() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        let first = try #require(harness.audio)
        harness.send(.setAudioQueue([AudioHarness.prelude, AudioHarness.offering]))
        harness.clock.advance(by: 200)
        #expect(harness.send(.advanceAudio(playbackID: first.playbackID)) == .applied)
        let second = try #require(harness.audio)
        #expect(second.mediaID == AudioHarness.prelude && second.startedAt == harness.clock.now)
        #expect(harness.lastDelivery?.crossfade == 0)
        #expect(harness.state.audioQueue == [AudioHarness.offering])
        // Báo hết muộn của bản cũ: không nhảy thêm bản.
        #expect(harness.send(.advanceAudio(playbackID: first.playbackID)) == .ignored(.nothingLive))
        #expect(harness.audio == second)

        harness.send(.advanceAudio(playbackID: second.playbackID))
        let third = try #require(harness.audio)
        #expect(third.mediaID == AudioHarness.offering && harness.state.audioQueue.isEmpty)
        harness.send(.advanceAudio(playbackID: third.playbackID))
        #expect(harness.audio == nil)
        let played: [MediaID?] = [AudioHarness.hymn, AudioHarness.prelude, AudioHarness.offering]
        let logged = harness.audioEvents().map { $0.mediaID }
        #expect(logged == played)
    }

    @Test("Bật lặp thì lặp cả hàng; hàng trống thì phát lại chính bản đó")
    func loopRepeatsQueue() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: true))
        harness.send(.setAudioQueue([AudioHarness.prelude]))
        harness.send(.advanceAudio(playbackID: try #require(harness.audio).playbackID))
        #expect(harness.audio?.mediaID == AudioHarness.prelude && harness.audio?.loop == true)
        #expect(harness.state.audioQueue == [AudioHarness.hymn])
        harness.send(.advanceAudio(playbackID: try #require(harness.audio).playbackID))
        #expect(harness.audio?.mediaID == AudioHarness.hymn)
        #expect(harness.state.audioQueue == [AudioHarness.prelude])

        let single = AudioHarness()
        single.send(.playAudio(AudioHarness.hymn, loop: true))
        let first = try #require(single.audio)
        single.send(.advanceAudio(playbackID: first.playbackID))
        let again = try #require(single.audio)
        #expect(again.mediaID == AudioHarness.hymn && again.playbackID != first.playbackID)
    }

    @Test("Dò lỗi B3: nhạc lặp một bản 100 vòng chỉ ghi một dòng phát vào Nhật ký buổi nhóm")
    func singleLoopLogsOnce() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: true))
        for _ in 0..<100 {
            harness.send(.advanceAudio(playbackID: try #require(harness.audio).playbackID))
        }
        #expect(harness.audio?.mediaID == AudioHarness.hymn)
        #expect(harness.audioEvents().count == 1)
    }

    @Test("Hết bản khi đang mờ dần: lớp trống, không lấy bản kế")
    func advanceWhileFadingEmpties() throws {
        let harness = AudioHarness()
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        let playing = try #require(harness.audio)
        // Mờ dần do rời mục tự phát không xoá hàng chờ; ở đây đặt hàng chờ sau lệnh dừng để mô phỏng.
        harness.send(.stopAudio(fade: 3))
        harness.send(.setAudioQueue([AudioHarness.prelude]))
        harness.send(.advanceAudio(playbackID: playing.playbackID))
        #expect(harness.audio == nil)
        #expect(harness.state.audioQueue == [AudioHarness.prelude])
    }

    @Test("Hàng chờ bỏ tệp không có, video, ảnh và giữ tối đa 50 bản")
    func queueFiltersAndCaps() {
        let harness = AudioHarness()
        harness.library.provider.mediaURLs["dddddddddddd"] = URL(fileURLWithPath: "/tmp/dddddddddddd.png")
        let mixed: [MediaID] = [
            AudioHarness.prelude, "ffffffffffff", AudioHarness.video, "dddddddddddd", AudioHarness.offering,
        ]
        harness.send(.setAudioQueue(mixed))
        #expect(harness.state.audioQueue == [AudioHarness.prelude, AudioHarness.offering])
        harness.send(.setAudioQueue(Array(repeating: AudioHarness.hymn, count: 60)))
        #expect(harness.state.audioQueue.count == ShowState.maxAudioQueue)
        #expect(harness.audioSink.deliveries.isEmpty)
    }
}

@MainActor @Suite("Lớp Âm thanh: nhạc của mục")
struct PlanItemAudioTests {
    static let autoPlay = PlanItemAudio(mediaID: AudioHarness.hymn, autoPlay: true)

    @Test("Mục có nhạc tự phát: lên màn thì phát; trang kế cùng mục không phát lại; rời mục thì mờ dần")
    func autoPlayFollowsItem() throws {
        let harness = AudioHarness(itemAudio: Self.autoPlay)
        harness.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        let playing = try #require(harness.audio)
        #expect(playing.mediaID == AudioHarness.hymn && playing.autoPlayItemID == fixedID(202))
        let event = try #require(harness.audioEvents().last)
        #expect(event.itemID == fixedID(202) && event.mediaID == AudioHarness.hymn)

        harness.send(.next)
        #expect(harness.audio == playing)

        harness.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        let fading = try #require(harness.audio)
        #expect(fading.playbackID == playing.playbackID)
        #expect(fading.fadeOutUntil == harness.clock.now.addingTimeInterval(harness.state.settings.audioFadeDuration))
    }

    @Test("Tự phát thay nhạc nền đang phát bằng mờ chéo")
    func autoPlayReplacesBackgroundMusic() throws {
        let harness = AudioHarness(itemAudio: Self.autoPlay)
        harness.send(.playAudio(AudioHarness.prelude, loop: true))
        harness.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        #expect(harness.audio?.mediaID == AudioHarness.hymn)
        #expect(harness.lastDelivery?.crossfade == ShowController.audioCrossfade)
    }

    @Test("Người điều khiển dừng nhạc của mục: sang trang kế cùng mục không tự phát lại")
    func stoppedStaysStopped() {
        let harness = AudioHarness(itemAudio: Self.autoPlay)
        harness.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        harness.send(.stopAudio(fade: 0))
        harness.send(.next)
        #expect(harness.audio == nil)
    }

    @Test("Nhạc nền phát tay không mờ khi sang mục khác")
    func manualMusicSurvivesItemChange() {
        let harness = AudioHarness(itemAudio: Self.autoPlay)
        harness.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        harness.send(.playAudio(AudioHarness.prelude, loop: true))
        harness.send(.goLive(harness.library.planItem(206), slideIndex: 0))
        #expect(harness.audio?.mediaID == AudioHarness.prelude && harness.audio?.fadeOutUntil == nil)
    }

    @Test("Nhạc của mục trỏ tới tệp đã mất hoặc không phải âm thanh: không phát, trang vẫn lên màn")
    func autoPlayMissingMedia() {
        for media: MediaID in ["ffffffffffff", AudioHarness.video] {
            let harness = AudioHarness(itemAudio: PlanItemAudio(mediaID: media, autoPlay: true))
            #expect(harness.send(.goLive(harness.library.planItem(202), slideIndex: 0)) == .applied)
            #expect(harness.audio == nil && harness.state.live != nil)
        }
    }

    @Test("Mục có nhạc nhưng tắt tự phát (mặc định): không phát")
    func autoPlayOffByDefault() {
        let harness = AudioHarness(itemAudio: PlanItemAudio(mediaID: AudioHarness.hymn))
        harness.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        #expect(harness.audio == nil)
        #expect(PlanItemAudio(mediaID: AudioHarness.hymn).autoPlay == false)
    }

    @Test("Tập dượt: nhạc của mục không tự phát")
    func rehearsalSuppressesAutoPlay() {
        let harness = AudioHarness(itemAudio: Self.autoPlay)
        harness.send(.setRehearsal(true))
        harness.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        #expect(harness.audio == nil && harness.audioSink.deliveries.isEmpty)
    }

    @Test("L14: bật Tập dượt khi nhạc tự phát đang chạy, sang mục khác: nhạc hội trường không bị mờ")
    func rehearsalKeepsHallMusic() throws {
        let harness = AudioHarness(itemAudio: Self.autoPlay)
        harness.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        let playing = try #require(harness.audio)
        harness.send(.setRehearsal(true))
        harness.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(harness.audio == playing && harness.audio?.fadeOutUntil == nil)
        harness.send(.setRehearsal(false))
        harness.send(.goLive(harness.library.planItem(206), slideIndex: 0))
        #expect(harness.audio?.fadeOutUntil != nil)
    }

    @Test("Nhạc của mục: khứ hồi JSON; mục cũ không có trường thì không có nhạc")
    func itemAudioCoding() throws {
        let item = ServicePlanItem.presentation(
            PlanPresentationItem(
                id: fixedID(1), presentationID: fixedID(2), audio: PlanItemAudio(mediaID: "a1b2c3d4e5f6", loop: true)))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(item), as: UTF8.self)
        #expect(json.contains(#""audio":{"autoPlay":false,"loop":true,"mediaID":"a1b2c3d4e5f6"}"#))
        let decoded = try JSONDecoder().decode(ServicePlanItem.self, from: Data(json.utf8))
        #expect(decoded == item && decoded.audio?.loop == true)

        let old = #"{"id":"00000000-0000-4000-8000-000000000001","type":"media","mediaID":"a1b2c3d4e5f6"}"#
        let media = try JSONDecoder().decode(ServicePlanItem.self, from: Data(old.utf8))
        #expect(media.audio == nil)
        #expect(!String(decoding: try encoder.encode(media), as: UTF8.self).contains("audio"))
        #expect(ServicePlanItem.note(PlanNoteItem(text: "Cầu nguyện")).audio == nil)
    }
}

@MainActor @Suite("Lớp Âm thanh: phím F4 và thiết lập")
struct AudioClearActionTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Bảng quyết định F4")
    func decisionTable() {
        var state = ShowState()
        #expect(state.audioClearAction() == .setMediaMuted(true))
        state.mediaMuted = true
        #expect(state.audioClearAction() == nil)
        state.audio = AudioLayerState(mediaID: AudioHarness.hymn, startedAt: Self.start)
        #expect(state.audioClearAction() == .stopAudio(fade: 1.5))
        state.mediaMuted = false
        state.settings.audioFadeDuration = 3
        #expect(state.audioClearAction() == .stopAudio(fade: 3))
        // Đang mờ dần: lần bấm sau chuyển sang tắt tiếng video.
        state.audio?.fadeOutUntil = Self.start.addingTimeInterval(1)
        #expect(state.audioClearAction() == .setMediaMuted(true))
    }

    @Test("F4 hai lần: lần đầu dừng nhạc, lần hai là lệnh tắt tiếng media (không có video thì bộ điều khiển bỏ qua)")
    func twoPresses() throws {
        let harness = AudioHarness()
        harness.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.send(.playAudio(AudioHarness.hymn, loop: false))
        #expect(harness.send(try #require(harness.state.audioClearAction())) == .applied)
        #expect(harness.audio?.fadeOutUntil != nil && !harness.state.mediaMuted)
        let second = try #require(harness.state.audioClearAction())
        #expect(second == .setMediaMuted(true))
        #expect(harness.send(second) == .ignored(.nothingLive))
    }

    @Test("Thiết lập cũ thiếu thời lượng mờ: lấy 1,5 giây")
    func settingsDecodeDefault() throws {
        let old = try JSONDecoder().decode(ShowSettings.self, from: Data(#"{"advanceToNextItem":false}"#.utf8))
        #expect(old == ShowSettings(advanceToNextItem: false, audioFadeDuration: 1.5))
        let data = try JSONEncoder().encode(ShowSettings(audioFadeDuration: 2))
        #expect(try JSONDecoder().decode(ShowSettings.self, from: data).audioFadeDuration == 2)
    }

    @Test("Lớp Âm thanh khứ hồi JSON")
    func audioStateCoding() throws {
        let state = AudioLayerState(
            mediaID: AudioHarness.hymn, playbackID: fixedID(7), startedAt: Self.start, offset: 12.5, loop: true,
            isPaused: true, fadeOutUntil: Self.start.addingTimeInterval(2), autoPlayItemID: fixedID(202))
        let data = try JSONEncoder().encode(state)
        #expect(try JSONDecoder().decode(AudioLayerState.self, from: data) == state)
        #expect(state.position(at: Self.start.addingTimeInterval(100)) == 12.5)
    }
}

@MainActor @Suite("Cảnh của mục chương trình")
struct PlanItemLookTests {
    static let sideBySide = OutputLook.BuiltIn.textCaptions.id

    /// Mục bài hát (202) có cảnh `lookID`; mục bài ngắn (205) có cảnh Toàn màn.
    static func harness(lookID: UUID?) -> AudioHarness {
        let harness = AudioHarness()
        var plan = harness.library.plan
        plan.items[1].lookID = lookID
        plan.items[4].lookID = OutputLook.fullScreenID
        harness.library.provider.plans[plan.id] = plan
        return harness
    }

    @Test("Vào mục có cảnh: đổi cảnh chính cùng trang đầu; trang kế cùng mục không đổi lại cảnh bấm tay")
    func lookFollowsItem() {
        let harness = Self.harness(lookID: Self.sideBySide)
        harness.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        #expect(harness.state.looks[.program] == Self.sideBySide)
        harness.send(.setLook(.program, lookID: OutputLook.fullScreenID))
        harness.send(.next)
        #expect(harness.state.looks[.program] == OutputLook.fullScreenID)
        harness.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(harness.state.looks[.program] == OutputLook.fullScreenID)
        harness.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        #expect(harness.state.looks[.program] == Self.sideBySide)
        harness.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(harness.state.looks[.program] == OutputLook.fullScreenID)
    }

    @Test("Mục không có cảnh hoặc cảnh đã xoá: giữ cảnh đang chiếu, trang vẫn lên màn")
    func missingLookKeepsCurrent() {
        let harness = Self.harness(lookID: UUID(hashing: "test:look:missing"))
        harness.send(.setLook(.program, lookID: Self.sideBySide))
        #expect(harness.send(.goLive(harness.library.planItem(202), slideIndex: 0)) == .applied)
        #expect(harness.state.looks[.program] == Self.sideBySide)
        #expect(harness.state.live != nil)
        harness.send(.goLive(harness.library.planItem(203), slideIndex: 0))
        #expect(harness.state.looks[.program] == Self.sideBySide)
    }

    @Test("Cảnh của mục: tệp cũ không có khoá; nil không ghi khoá; ghi rồi đọc lại giữ nguyên")
    func lookCoding() throws {
        let plain = PlanPresentationItem(id: fixedID(1), presentationID: fixedID(2))
        let json = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        #expect(!json.contains("lookID"))
        var item = ServicePlanItem.media(PlanMediaItem(id: fixedID(3), mediaID: "aaaaaaaaaaaa"))
        item.lookID = Self.sideBySide
        let decoded = try JSONDecoder().decode(ServicePlanItem.self, from: try JSONEncoder().encode(item))
        #expect(decoded.lookID == Self.sideBySide)
        var header = ServicePlanItem.header(PlanHeaderItem(id: fixedID(4), title: "Thờ phượng"))
        header.lookID = Self.sideBySide
        #expect(header.lookID == nil)
    }
}
