import AVFoundation
import CoreModel
import Foundation
import Testing
import os

@testable import TrinhChieu

/// Tiếng Zoom ra hội trường: vào lại phòng phải có tiếng (N3, 2026-12-25). Bộ máy tiếng là bộ giả, không mở thiết bị.
@Suite("Tiếng Zoom ra hội trường")
@MainActor struct ZoomAudioOutputTests {
    private static func defaults() -> UserDefaults {
        let name = "ZoomAudioOutputTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func make() -> (ZoomAudioOutput, OSAllocatedUnfairLock<Int>) {
        let starts = OSAllocatedUnfairLock(initialState: 0)
        let audio = ZoomAudioOutput(defaults: Self.defaults()) { _, _ in
            starts.withLock { $0 += 1 }
            return AVAudioEngine()
        }
        return (audio, starts)
    }

    @Test("Rời phòng lúc cổng đang mở rồi vào lại: bộ máy tiếng mở lại")
    func resumesAfterReset() {
        let (audio, starts) = make()
        audio.setOpen(true)
        #expect(audio.hasEngineForTesting)
        audio.reset()
        #expect(!audio.hasEngineForTesting)
        // Hình Zoom vẫn trên LED: cổng không đổi nên gọi lại không mở được gì.
        audio.setOpen(true)
        #expect(!audio.hasEngineForTesting)
        audio.resume()
        #expect(audio.hasEngineForTesting)
        audio.resume()
        #expect(audio.hasEngineForTesting && starts.withLock { $0 } == 2)
    }

    @Test("Cổng đóng thì vào phòng không tự mở tiếng")
    func staysClosed() {
        let (audio, starts) = make()
        audio.resume()
        #expect(!audio.hasEngineForTesting)
        audio.setOpen(true)
        audio.reset()
        audio.setOpen(false)
        audio.resume()
        #expect(!audio.hasEngineForTesting && starts.withLock { $0 } == 1)
    }

    @Test("Bộ điều khiển phòng: rời rồi vào lại phòng thì tiếng mở lại; đổi thẳng sang phòng khác cũng vậy")
    func controllerRejoins() {
        let (audio, starts) = make()
        let fake = FakeBridge()
        let meeting = ZoomMeetingController(
            feeds: ZoomFeedHub(device: nil), audio: audio, defaults: Self.defaults(), makeClient: fake.makeClient)
        meeting.joinTemporary(text: "921 7281 6505", passcode: "", saveAs: nil)
        audio.setOpen(true)
        #expect(audio.hasEngineForTesting)
        meeting.leave()
        #expect(!audio.hasEngineForTesting)
        meeting.joinTemporary(text: "921 7281 6505", passcode: "", saveAs: nil)
        #expect(audio.hasEngineForTesting)
        meeting.joinTemporary(text: "812 3456 7890", passcode: "", saveAs: nil)
        #expect(audio.hasEngineForTesting && starts.withLock { $0 } == 3)
        meeting.leave()
    }
}
