import AppKit
import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Dải tua clip (T1.24)")
struct ClipTransportTests {
    @Test("Phím J, K, L đã bỏ (Phuoc 2026-12-30), hành động vẫn gán được; phím sang trang không đổi")
    func keys() {
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.j, modifiers: []) == nil)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.l, modifiers: []) == nil)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.k, modifiers: []) == nil)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.j, modifiers: .shift) == nil)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.l, modifiers: .shift) == nil)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.l, modifiers: .option) == .stageLock)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.rightArrow, modifiers: []) == .next)
        #expect(LiveKey(.nudgeTransport(seconds: -10)) == .nudgeTransport(-10))
        #expect(LiveKey(.toggleTransportPause) == .toggleTransportPause)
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

@Suite("Quay lại sau khi kéo tua (Phuoc chọn A 2026-12-30)")
struct SeekUndoOfferTests {
    static let start = Date(timeIntervalSince1970: 1000)

    static func offer(playing: Bool) -> SeekUndoOffer {
        SeekUndoOffer(
            layer: .clip, mediaID: MediaID("aaaaaaaaaaaa"), source: .layerRow, from: 83, wasPlaying: playing, at: start)
    }

    @Test("Đang phát: về chỗ lẽ ra đang phát; đang dừng: đúng giờ cũ")
    func returnTarget() {
        #expect(Self.offer(playing: true).returnTarget(at: Self.start.addingTimeInterval(3)) == 86)
        #expect(Self.offer(playing: false).returnTarget(at: Self.start.addingTimeInterval(3)) == 83)
        #expect(Self.offer(playing: true).returnTarget(at: Self.start.addingTimeInterval(-1)) == 83)
    }

    @Test("Nút sống 5 giây; lệch dưới 2 giây không hiện; số hỏng không hiện")
    func lifetime() {
        let offer = Self.offer(playing: true)
        #expect(offer.isLive(at: Self.start.addingTimeInterval(4.9)))
        #expect(!offer.isLive(at: Self.start.addingTimeInterval(5)))
        #expect(!offer.isLive(at: Self.start.addingTimeInterval(-0.1)))
        #expect(!SeekUndoOffer.worthOffering(from: 10, to: 11.5))
        #expect(SeekUndoOffer.worthOffering(from: 10, to: 12))
        #expect(SeekUndoOffer.worthOffering(from: 40, to: 5))
        #expect(!SeekUndoOffer.worthOffering(from: .nan, to: 5))
    }
}
