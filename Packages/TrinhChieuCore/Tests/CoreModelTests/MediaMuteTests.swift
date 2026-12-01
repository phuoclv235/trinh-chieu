import Foundation
import Testing

@testable import CoreModel

extension ResolverHarness {
    var state: ShowState { controller.state }
}

/// Tắt tiếng media mà hình vẫn chạy (T1.15 mục 1), với bộ điều khiển và bộ dựng cảnh thật.
@MainActor @Suite("ShowController: tắt tiếng media")
struct MediaMuteTests {
    /// Video đầu tiên của lớp `kind` trong cảnh đầu ra chính.
    func video(_ harness: ResolverHarness, _ kind: LayerKind) -> VideoRef? {
        for case .video(let video, _, _) in harness.layer(kind)?.items ?? [] {
            return video
        }
        return nil
    }

    @Test("Tắt rồi bật lại: video nền đổi cờ tiếng, giữ nguyên lần phát")
    func muteKeepsPlayback() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let before = try #require(video(harness, .background))
        #expect(!before.muted)

        harness.clock.advance(by: 10)
        #expect(harness.controller.send(.setMediaMuted(true)) == .applied)
        #expect(harness.state.mediaMuted)
        let muted = try #require(video(harness, .background))
        #expect(muted.muted)
        #expect(muted.playbackID == before.playbackID && muted.startedAt == before.startedAt)

        harness.clock.advance(by: 10)
        #expect(harness.controller.send(.setMediaMuted(false)) == .applied)
        let back = try #require(video(harness, .background))
        #expect(!back.muted)
        #expect(back.playbackID == before.playbackID && back.startedAt == before.startedAt)
    }

    @Test("Đổi trang chữ cùng video nền: vẫn tắt tiếng")
    func sameBackgroundStaysMuted() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setMediaMuted(true))
        harness.controller.send(.next)
        #expect(harness.state.mediaMuted)
        #expect(try #require(video(harness, .background)).muted)
    }

    @Test("Sang video nền khác: cờ về false; video tự tắt tiếng trong tài liệu vẫn im")
    func newBackgroundResets() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setMediaMuted(true))
        harness.clock.advance(by: 5)
        // s5 có nền riêng là video, tài liệu ghi `muted: true`.
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        #expect(!harness.state.mediaMuted)
        #expect(try #require(video(harness, .background)).muted)
    }

    @Test("Video trong trang mới bắt đầu phát: cờ về false")
    func newSlideVideoResets() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setMediaMuted(true))
        // s4 giữ nền mẫu (cùng lần phát) nhưng có một video riêng trong trang.
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 3))
        #expect(!harness.state.mediaMuted)
        #expect(try #require(video(harness, .background)).muted == false)
    }

    @Test("Tắt tiếng áp cả video trong trang; bật lại thì video tự tắt trong tài liệu vẫn im")
    func slideVideoFollowsFlag() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 3))
        let clip = try #require(video(harness, .slide))
        #expect(harness.controller.send(.setMediaMuted(true)) == .applied)
        let mutedClip = try #require(video(harness, .slide))
        #expect(mutedClip.muted && mutedClip.playbackID == clip.playbackID)
        #expect(try #require(video(harness, .background)).muted)
        harness.controller.send(.setMediaMuted(false))
        #expect(try #require(video(harness, .slide)).muted)
        #expect(try #require(video(harness, .background)).muted == false)
    }

    @Test("Xoá tất cả và xoá lớp nền đưa cờ về false")
    func clearingResets() {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setMediaMuted(true))
        harness.controller.send(.clearAll)
        #expect(!harness.state.mediaMuted)

        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setMediaMuted(true))
        harness.controller.send(.clearLayer(.background))
        #expect(!harness.state.mediaMuted)
    }

    @Test("Xoá lớp chữ: video nền còn, vẫn tắt tiếng")
    func clearSlideKeepsMute() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setMediaMuted(true))
        harness.controller.send(.clearLayer(.slide))
        #expect(harness.state.mediaMuted)
        #expect(try #require(video(harness, .background)).muted)
    }

    @Test("Không có video nào đang lên màn: bỏ qua, không xuất cảnh")
    func nothingToMute() {
        let harness = ControllerHarness()
        #expect(harness.controller.send(.setMediaMuted(true)) == .ignored(.nothingLive))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let calls = harness.sink.callCount
        #expect(harness.controller.send(.setMediaMuted(true)) == .ignored(.nothingLive))
        #expect(harness.sink.callCount == calls)
        #expect(!harness.state.mediaMuted)
    }

    @Test("Ảnh nền không phải video: bỏ qua")
    func imageBackground() {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.planItem(204), slideIndex: 0))
        #expect(harness.controller.send(.setMediaMuted(true)) == .ignored(.nothingLive))
    }

    @Test("Media đơn là video: tắt được, ghi nhật ký buổi nhóm")
    func singleMediaLogs() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.planItem(207), slideIndex: 0))
        #expect(harness.controller.send(.setMediaMuted(true)) == .applied)
        let event = harness.log.events.last
        #expect(event?.type == .mediaMuted && event?.enabled == true)
        #expect(harness.controller.send(.setMediaMuted(false)) == .applied)
        #expect(harness.log.events.last?.enabled == false)
    }

    @Test("Sang trang không có nền riêng: video nền giữ nguyên nên vẫn tắt tiếng")
    func plainSlideKeepsMute() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.planItem(207), slideIndex: 0))
        harness.controller.send(.setMediaMuted(true))
        harness.controller.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(harness.state.mediaMuted)
    }

    @Test("Đang đóng băng: bỏ qua")
    func frozen() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.planItem(207), slideIndex: 0))
        harness.controller.send(.setFreeze(true))
        #expect(harness.controller.send(.setMediaMuted(true)) == .ignored(.frozen))
        #expect(!harness.state.mediaMuted)
    }

    @Test("Video nền nằm dưới nguồn vào đang ghim: vẫn tắt được")
    func underPinnedInput() {
        let harness = ControllerHarness()
        harness.library.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow, crop: .full)
        harness.controller.send(.goLive(harness.library.planItem(207), slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.controller.send(.setMediaMuted(true)) == .applied)
        harness.controller.send(.setInputLive(.zoomWindow, false))
        #expect(harness.state.mediaMuted)
    }
}
