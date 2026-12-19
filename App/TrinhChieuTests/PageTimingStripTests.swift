import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Dải nhịp trang ở màn Trực tiếp (TA.6 PR 3)")
struct PageTimingStripTests {
    let presentationID = UUID()
    let slideID = UUID()

    func track(_ media: MediaID, recordedAt: TimeInterval) -> PageTimingTrack {
        PageTimingTrack(
            presentationID: presentationID, mediaID: media, mediaDuration: 60,
            cues: [.init(at: 0, slideID: slideID)], recordedAt: Date(timeIntervalSince1970: recordedAt))
    }

    @Test("Không có nhịp thì không hiện; có nhịp mà nhạc chưa phát thì nút Theo nhịp mờ")
    func availability() {
        #expect(
            PageTimingStripState.make(
                presentationID: presentationID, run: nil, tracks: [], audio: nil, hasMedia: { _ in true }) == .none)
        let beat: MediaID = "aaaaaaaaaaaa"
        let newest = track(beat, recordedAt: 10)
        #expect(
            PageTimingStripState.make(
                presentationID: presentationID, run: nil, tracks: [newest], audio: nil, hasMedia: { _ in false })
                == .available(trackID: newest.id, ready: false, missingMedia: true))
    }

    @Test("Bản nhạc đang phát khớp nhịp cũ hơn thì chọn đúng nhịp đó")
    func picksPlayingTrack() {
        let first: MediaID = "bbbbbbbbbbbb"
        let second: MediaID = "cccccccccccc"
        let newer = track(first, recordedAt: 20)
        let older = track(second, recordedAt: 10)
        let audio = AudioLayerState(mediaID: second, startedAt: Date())
        #expect(
            PageTimingStripState.make(
                presentationID: presentationID, run: nil, tracks: [newer, older], audio: audio,
                hasMedia: { _ in true }) == .available(trackID: older.id, ready: true, missingMedia: false))
    }

    @Test("Đang theo và tạm dừng vì bấm tay")
    func running() {
        let beat: MediaID = "aaaaaaaaaaaa"
        let recorded = track(beat, recordedAt: 0)
        var player = PageTimingPlayer(track: recorded, validSlides: [.init(slideID: slideID)])
        let run = PageTimingRun(
            trackID: recorded.id, presentationID: presentationID, playbackID: UUID(), player: player)
        #expect(
            PageTimingStripState.make(
                presentationID: presentationID, run: run, tracks: [recorded], audio: nil, hasMedia: { _ in true })
                == .following)
        player.pauseByUser()
        let paused = PageTimingRun(
            trackID: recorded.id, presentationID: presentationID, playbackID: UUID(), player: player)
        #expect(
            PageTimingStripState.make(
                presentationID: presentationID, run: paused, tracks: [recorded], audio: nil, hasMedia: { _ in true })
                == .paused)
    }
}
