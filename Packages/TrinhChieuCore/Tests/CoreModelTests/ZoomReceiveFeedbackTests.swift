import Testing

@testable import CoreModel

@Suite("TZ.15: đối chiếu kế hoạch nhận với cỡ Cầu nối báo")
struct ZoomReceiveFeedbackTests {
    private let planned: [(target: ZoomStreamTarget, resolution: ZoomResolution)] = [
        (.participant(1), .p720), (.share(9), .p720), (.participant(2), .p360), (.participant(3), .p180),
    ]

    @Test("Chạy đủ (màn chia sẻ 1080p, luồng cao hơn kế hoạch) thì không thiếu")
    func satisfied() {
        let actual: [ZoomStreamTarget: ZoomResolution] = [
            .participant(1): .p720, .share(9): .p1080, .participant(2): .p360, .participant(3): .p360,
        ]
        #expect(ZoomReceiveFeedback.shortfall(planned: planned, actual: actual, failed: []) == nil)
        #expect(ZoomReceiveFeedback.shortfall(planned: [], actual: [:], failed: []) == nil)
    }

    @Test("Cỡ cần báo là của luồng đầu tiên theo ưu tiên bị từ chối, thiếu hoặc chạy thấp hơn")
    func firstShortfall() {
        var actual: [ZoomStreamTarget: ZoomResolution] = [
            .participant(1): .p720, .share(9): .p1080, .participant(2): .p180, .participant(3): .p180,
        ]
        #expect(ZoomReceiveFeedback.shortfall(planned: planned, actual: actual, failed: []) == .p360)
        actual[.share(9)] = nil
        #expect(ZoomReceiveFeedback.shortfall(planned: planned, actual: actual, failed: [.share(9)]) == .p720)
        actual[.participant(1)] = nil
        #expect(ZoomReceiveFeedback.shortfall(planned: planned, actual: actual, failed: []) == .p720)
    }

    @Test("Lời báo: thiếu hình đếm người (không đếm màn chia sẻ, không đếm trùng); đủ mà bị hạ thì chú thích")
    func notice() {
        let wanted: [ZoomStreamTarget] = [
            .participant(1), .share(9), .participant(1), .participant(2), .participant(3),
        ]
        let some: [ZoomStreamTarget: ZoomResolution] = [.participant(1): .p720, .share(9): .p1080]
        let missing = ZoomReceiveFeedback.notice(wanted: wanted, actual: some, degraded: true)
        #expect(missing == .missing(shown: 1, of: 3))
        #expect(missing?.text == "Đang hiện 1 trên 3 người bật camera")
        #expect(missing?.isWarning == true)
        let all = some.merging([.participant(2): .p180, .participant(3): .p90]) { $1 }
        #expect(ZoomReceiveFeedback.notice(wanted: wanted, actual: all, degraded: false) == nil)
        let degraded = ZoomReceiveFeedback.notice(wanted: wanted, actual: all, degraded: true)
        #expect(degraded?.text == "Đang hạ độ nét vì đông người")
        #expect(degraded?.isWarning == false)
        #expect(ZoomReceiveFeedback.notice(wanted: [], actual: [:], degraded: false) == nil)
    }

    @Test("Chặn lặp: 3 lần lập lại không đổi thì thôi báo, tới khi danh sách người dự đổi")
    func rejectionGuard() {
        var guarded = ZoomRejectionGuard()
        var allowed = 0
        for _ in 0..<10 where guarded.allows(rosterKey: 1) {
            allowed += 1
            guarded.replanned(changed: false)
        }
        #expect(allowed == ZoomRejectionGuard.limit)
        let allowed1 = guarded.allows(rosterKey: 2)
        #expect(allowed1)
        guarded.replanned(changed: true)
        guarded.replanned(changed: false)
        guarded.replanned(changed: false)
        let allowed2 = guarded.allows(rosterKey: 2)
        #expect(allowed2)
        guarded.replanned(changed: false)
        let allowed3 = guarded.allows(rosterKey: 2)
        #expect(!allowed3)
        guarded.satisfied()
        let allowed4 = guarded.allows(rosterKey: 2)
        #expect(allowed4)
        guarded.reset()
        #expect(guarded.unchanged == 0)
    }
}
