import Foundation
import Testing

@testable import CoreModel

/// Sổ vắng của thiết bị chỉ quan sát và luật rớt, có lại của Cầu nối Zoom (TR.9 PR 6).
@Suite("Thiết bị chỉ quan sát: sổ vắng và Cầu nối Zoom (TR.9)")
struct LinkPresenceBookTests {
    let start = Date(timeIntervalSince1970: 1_000)

    @Test("Vắng ghi một lần, có lại trả thời lượng; có lại khi chưa vắng thì bỏ qua")
    func lostThenBack() {
        var book = LinkPresenceBook()
        let r1 = book.back(.camera, device: "cam-1", at: start)
        #expect(r1 == nil)
        let r2 = book.lost(.camera, device: "cam-1", at: start)
        #expect(r2)
        let r3 = book.lost(.camera, device: "cam-1", at: start.addingTimeInterval(2))
        #expect(!r3)
        #expect(book.missing(.camera) == ["cam-1"])
        #expect(book.missing(.controlSurface).isEmpty)
        let r4 = book.back(.camera, device: "cam-1", at: start.addingTimeInterval(7.5))
        #expect(r4 == 7.5)
        let r5 = book.back(.camera, device: "cam-1", at: start.addingTimeInterval(8))
        #expect(r5 == nil)
        #expect(book.missing(.camera).isEmpty)
    }

    @Test("Cùng tên ở hai vai là hai thiết bị; quên thì không ghi có lại; đồng hồ lùi không ra số âm")
    func rolesAndForget() {
        var book = LinkPresenceBook()
        let r6 = book.lost(.camera, device: "x", at: start)
        #expect(r6)
        let r7 = book.lost(.audioInput, device: "x", at: start)
        #expect(r7)
        book.forget(.camera, device: "x")
        let r8 = book.back(.camera, device: "x", at: start)
        #expect(r8 == nil)
        let r9 = book.back(.audioInput, device: "x", at: start.addingTimeInterval(-5))
        #expect(r9 == 0)
    }

    @Test("Cầu nối Zoom: đang nhận hình mà nối lại hay hỏng là rớt; nối lại về nhận hình là có lại; còn lại không tính")
    func zoomLinkChange() {
        #expect(ZoomSessionStatus.linkChange(from: .receiving, to: .reconnecting(attempt: 1)) == false)
        #expect(ZoomSessionStatus.linkChange(from: .receiving, to: .failed(.bridgeCrashedRepeatedly)) == false)
        #expect(ZoomSessionStatus.linkChange(from: .reconnecting(attempt: 2), to: .receiving) == true)
        #expect(ZoomSessionStatus.linkChange(from: .joining, to: .receiving) == nil)
        #expect(ZoomSessionStatus.linkChange(from: .receiving, to: .idle) == nil)
        #expect(ZoomSessionStatus.linkChange(from: .receiving, to: .meetingEnded) == nil)
        #expect(ZoomSessionStatus.linkChange(from: .reconnecting(attempt: 1), to: .reconnecting(attempt: 2)) == false)
    }

    @Test("Zoom tự nối lại phòng khi Cầu nối vẫn chạy: không ghi Cầu nối dừng; nối lại thất bại thật mới là rớt")
    func zoomMeetingReconnect() {
        let meeting = ZoomReconnectCause.meeting
        #expect(ZoomSessionStatus.linkChange(from: .receiving, to: .reconnecting(attempt: 1), cause: meeting) == nil)
        #expect(
            ZoomSessionStatus.linkChange(from: .reconnecting(attempt: 1), to: .reconnecting(attempt: 1), cause: meeting)
                == nil)
        // Nối lại được: "có lại", sổ bỏ qua vì chưa ghi rớt (LinkPresenceBook).
        #expect(ZoomSessionStatus.linkChange(from: .reconnecting(attempt: 1), to: .receiving, cause: meeting) == true)
        var book = LinkPresenceBook()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(book.back(.zoomBridge, device: "bridge", at: start) == nil)
        // Nối lại thất bại thật: rớt.
        #expect(
            ZoomSessionStatus.linkChange(from: .reconnecting(attempt: 1), to: .failed(.timedOut), cause: meeting)
                == false)
        // Cầu nối chết rồi được chạy lại vẫn là rớt như cũ.
        #expect(
            ZoomSessionStatus.linkChange(from: .receiving, to: .reconnecting(attempt: 1), cause: .bridgeRestart)
                == false)
    }

    @Test("Tiếng gửi Zoom: chỉ lần đầu vào gắn lại hay hỏng mới mở một đợt đứng yên")
    func zoomSendAudioTrouble() {
        #expect(ZoomSendAudioHealth.troubleStarted(from: "sending", to: "recovering"))
        #expect(ZoomSendAudioHealth.troubleStarted(from: nil, to: "failed"))
        #expect(!ZoomSendAudioHealth.troubleStarted(from: "recovering", to: "recovering"))
        #expect(!ZoomSendAudioHealth.troubleStarted(from: "recovering", to: "failed"))
        #expect(!ZoomSendAudioHealth.troubleStarted(from: "recovering", to: "sending"))
        #expect(!ZoomSendAudioHealth.troubleStarted(from: "waiting", to: "sending"))
    }
}
