import AppKit
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Dải tua clip (T1.24)")
struct ClipTransportTests {
    @Test("Phím J, K, L và ⇧J, ⇧L; phím sang trang không đổi")
    func keys() {
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.j, modifiers: []) == .nudgeTransport(-10))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.l, modifiers: []) == .nudgeTransport(10))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.k, modifiers: []) == .toggleTransportPause)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.j, modifiers: .shift) == .nudgeTransport(-30))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.l, modifiers: .shift) == .nudgeTransport(30))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.l, modifiers: .option) == .stageLock)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.rightArrow, modifiers: []) == .next)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.j, modifiers: .command) == nil)
        #expect(!LiveKey.nudgeTransport(10).worksWhileTyping)
        #expect(!LiveKey.toggleTransportPause.worksWhileTyping)
    }

    @Test("Đích tua: kẹp trước cuối 0,1 s khi không lặp, quấn vòng khi lặp, số hỏng về 0")
    func clamp() {
        let start = Date(timeIntervalSince1970: 0)
        let once = LayerItem.Playback(startedAt: start, duration: 60, loops: false)
        #expect(AppEnvironment.clampTransport(-5, playback: once) == 0)
        #expect(AppEnvironment.clampTransport(75, playback: once) == 59.9)
        #expect(AppEnvironment.clampTransport(30, playback: once) == 30)
        #expect(AppEnvironment.clampTransport(.nan, playback: once) == 0)
        let looping = LayerItem.Playback(startedAt: start, duration: 60, loops: true)
        #expect(AppEnvironment.clampTransport(75, playback: looping) == 15)
        #expect(AppEnvironment.clampTransport(-10, playback: looping) == 50)
    }

    @Test("Giờ của dải tua")
    func clock() {
        #expect(ClipTransportStrip.clock(0) == "0:00")
        #expect(ClipTransportStrip.clock(83.6) == "1:23")
        #expect(ClipTransportStrip.clock(250) == "4:10")
        #expect(ClipTransportStrip.clock(.infinity) == "0:00")
        #expect(ClipTransportStrip.clock(-3) == "0:00")
    }
}
