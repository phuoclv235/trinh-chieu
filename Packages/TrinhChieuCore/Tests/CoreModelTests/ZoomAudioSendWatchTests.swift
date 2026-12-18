import Foundation
import Testing

@testable import CoreModel

// Sự cố 16/12 và 17/12/2026: phòng Zoom mất tiếng giữa buổi mà màn điều khiển không báo.

@Suite("Canh tiếng gửi Zoom")
struct ZoomAudioSendWatchTests {
    @Test("Đang gửi thì không báo; không muốn gửi hay ngoài phòng thì không báo")
    func quietWhenFine() {
        var watch = ZoomAudioSendWatch()
        #expect(watch.update(wanted: true, inMeeting: true, state: "sending", at: .seconds(0)) == nil)
        #expect(watch.update(wanted: true, inMeeting: true, state: "sending", at: .seconds(60)) == nil)
        #expect(watch.update(wanted: false, inMeeting: true, state: "waiting", at: .seconds(100)) == nil)
        #expect(watch.update(wanted: true, inMeeting: false, state: nil, at: .seconds(200)) == nil)
    }

    @Test("Chờ Zoom cho gửi quá 8 giây thì báo, dưới 8 giây thì chưa")
    func waitingTooLong() {
        var watch = ZoomAudioSendWatch()
        #expect(watch.update(wanted: true, inMeeting: true, state: "waiting", at: .seconds(10)) == nil)
        #expect(watch.update(wanted: true, inMeeting: true, state: "waiting", at: .seconds(17)) == nil)
        #expect(watch.update(wanted: true, inMeeting: true, state: "waiting", at: .seconds(18)) == .notSending)
        // Có tiếng lại: hết báo ngay.
        #expect(watch.update(wanted: true, inMeeting: true, state: "sending", at: .seconds(19)) == nil)
    }

    @Test("Chưa có tin nào (Cầu nối im) cũng báo sau 8 giây")
    func noEventAtAll() {
        var watch = ZoomAudioSendWatch()
        #expect(watch.update(wanted: true, inMeeting: true, state: nil, at: .seconds(0)) == nil)
        #expect(watch.update(wanted: true, inMeeting: true, state: nil, at: .seconds(9)) == .notSending)
    }

    @Test("Đổi trạng thái thì đếm lại từ đầu")
    func stateChangeRestartsGrace() {
        var watch = ZoomAudioSendWatch()
        _ = watch.update(wanted: true, inMeeting: true, state: "waiting", at: .seconds(0))
        _ = watch.update(wanted: true, inMeeting: true, state: "off", at: .seconds(7))
        #expect(watch.update(wanted: true, inMeeting: true, state: "off", at: .seconds(12)) == nil)
        #expect(watch.update(wanted: true, inMeeting: true, state: "off", at: .seconds(15)) == .notSending)
    }

    @Test("Cầu nối đang tự gắn lại, lỗi gắn, thiếu loa câm: báo ngay, kèm lý do")
    func immediateProblems() {
        var watch = ZoomAudioSendWatch()
        watch.noteDetail(reason: "roomChange", code: nil)
        let recovering = watch.update(wanted: true, inMeeting: true, state: "recovering", at: .seconds(0))
        #expect(recovering == .recovering(reason: "roomChange"))
        #expect(recovering?.message.contains("phòng phụ") == true)
        watch.noteDetail(reason: nil, code: 7)
        let failed = watch.update(wanted: true, inMeeting: true, state: "failed", at: .seconds(1))
        #expect(failed == .failed(code: 7))
        #expect(failed?.message.contains("mã 7") == true)
        #expect(watch.update(wanted: true, inMeeting: true, state: "noMuteSpeaker", at: .seconds(2)) == .noMuteSpeaker)
    }
}
