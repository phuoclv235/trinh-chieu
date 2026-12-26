import Foundation
import Testing

@testable import CoreModel

/// TR.9 PR 2: luật giữ kết nối chung (`LinkSupervisor`), bộ thử rớt ngẫu nhiên có hạt giống, vai thiết bị mở rộng.
@Suite("Chẩn đoán: luật giữ kết nối khi thiết bị chập chờn (TR.9)")
struct LinkSupervisorTests {
    private static let key = "wing-usb"

    private func attempts(_ actions: [LinkAction]) -> [Int] {
        actions.compactMap { action in
            if case .attach(let attempt) = action { return attempt }
            return nil
        }
    }

    private func codes(_ actions: [LinkAction]) -> [EventCode] {
        actions.compactMap { action in
            if case .record(let code, _, _, _) = action { return code }
            return nil
        }
    }

    @Test("Rớt một lần: giữ an toàn, chờ đứng yên 1 giây, gắn lại đúng thiết bị, chạy tiếp")
    func singleDrop() throws {
        var link = LinkSupervisor(role: .audioOutput, boundKey: Self.key, attached: true, now: 0)
        #expect(link.health == .ok)
        let lost = link.lostDevice(Self.key, now: 10)
        #expect(lost.contains(.holdSafe))
        #expect(codes(lost) == [.audioOutputLost])
        #expect(link.health == .absent)
        #expect(link.sawDevice(Self.key, now: 12).isEmpty)
        #expect(link.health == .reconnecting)
        #expect(link.nextDeadline == 13)
        #expect(link.tick(now: 12.9).isEmpty)
        let attach = link.tick(now: 13)
        let attempt = try #require(attempts(attach).first)
        let done = link.attachSucceeded(attempt: attempt, now: 13.2)
        #expect(done.first == .resume)
        #expect(codes(done) == [.audioOutputBack])
        #expect(link.health == .ok)
        let event = try #require(
            done.compactMap { $0.event(at: Date(timeIntervalSince1970: 0), role: .audioOutput) }.first)
        #expect(event.duration.map { abs($0 - 3.2) < 1e-9 } == true)
    }

    @Test("Thiết bị khác định danh không bao giờ được gắn vào vai (quy tắc 0b)")
    func wrongDevice() {
        var link = LinkSupervisor(role: .display, boundKey: "uuid-led", attached: false, now: 0)
        #expect(link.sawDevice("uuid-man-dieu-khien", now: 1).isEmpty)
        #expect(link.tick(now: 10).isEmpty)
        #expect(link.lostDevice("uuid-man-dieu-khien", now: 11).isEmpty)
        #expect(link.health == .absent)
    }

    @Test("Có lại rồi rớt trong lúc chờ đứng yên thì không gắn; màn hình chờ 1,5 giây")
    func blipDuringSettle() {
        var link = LinkSupervisor(role: .display, boundKey: "uuid-led", attached: false, now: 0)
        _ = link.sawDevice("uuid-led", now: 1)
        #expect(link.nextDeadline == 2.5)
        _ = link.lostDevice("uuid-led", now: 2)
        #expect(link.tick(now: 3).isEmpty)
        #expect(link.pendingAttempt == nil)
    }

    @Test("Cáp chạm rồi rời trong lúc chờ đứng yên: không tính là một lần rớt, không vào chập chờn")
    func touchesDoNotCount() {
        var link = LinkSupervisor(role: .display, boundKey: "uuid-led", attached: true, now: 0)
        _ = link.lostDevice("uuid-led", now: 1)
        for touch in 0..<5 {
            let at = 2 + Double(touch)
            _ = link.sawDevice("uuid-led", now: at)
            let actions = link.lostDevice("uuid-led", now: at + 0.6)
            #expect(actions.isEmpty)
        }
        #expect(link.dropsThisSession == 1)
        #expect(!link.isFlapping)
        _ = link.sawDevice("uuid-led", now: 10)
        #expect(link.nextDeadline == 11.5)
    }

    @Test("Rớt 3 lần trong 60 giây: một cảnh báo chập chờn, chờ 5 rồi 15 giây, hết sau 2 phút đứng yên")
    func flapping() throws {
        var link = LinkSupervisor(role: .audioOutput, boundKey: Self.key, attached: true, now: 0)
        var all: [LinkAction] = []
        var now = 0.0
        func cycle(settle: Double) throws {
            now += 5
            all += link.lostDevice(Self.key, now: now)
            now += 0.5
            all += link.sawDevice(Self.key, now: now)
            #expect(link.nextDeadline == now + settle)
            now += settle
            let started = link.tick(now: now)
            all += started
            let attempt = try #require(attempts(started).first)
            all += link.attachSucceeded(attempt: attempt, now: now + 0.1)
        }
        try cycle(settle: 1)
        try cycle(settle: 1)
        #expect(link.health == .ok)
        try cycle(settle: 5)  // lần thứ 3: chập chờn
        #expect(link.health == .flapping)
        try cycle(settle: 15)
        try cycle(settle: 15)  // giữ số cuối
        let warns = all.filter { if case .warnFlapping = $0 { return true } else { return false } }
        #expect(warns == [.warnFlapping(drops: 3)])
        #expect(all.contains(.updateFlapping(drops: 5)))
        #expect(codes(all).filter { $0 == .audioOutputFlapping }.count == 1)
        // Trong đợt chập chờn không ghi từng cặp rớt, có lại.
        #expect(codes(all).filter { $0 == .audioOutputLost }.count == 2)
        #expect(codes(all).filter { $0 == .audioOutputBack }.count == 2)
        let lastAttach = now + 0.1
        let deadline = try #require(link.nextDeadline)
        #expect(abs(deadline - (lastAttach + 120)) < 1e-9)
        #expect(link.tick(now: deadline - 1).isEmpty)
        let ended = link.tick(now: deadline)
        #expect(ended.count == 1)
        if case .flappingEnded(let drops, _, let startedAgo) = ended.first {
            #expect(drops == 5)
            #expect(startedAgo > 120)
        } else {
            Issue.record("thiếu flappingEnded")
        }
        #expect(link.health == .ok)
    }

    @Test("Gắn quá hạn tính là hỏng, huỷ lần gắn, thử lại 1, 2, 5, 5 giây; một sự kiện cho cả chuỗi hỏng")
    func timeoutsAndRetries() throws {
        var link = LinkSupervisor(role: .audioOutput, boundKey: Self.key, attached: false, now: 0)
        _ = link.sawDevice(Self.key, now: 0)
        var now = 1.0
        var actions = link.tick(now: now)
        var recorded: [EventCode] = []
        var expectedDelays: [Double] = [1, 2, 5, 5]
        while let delay = expectedDelays.first {
            expectedDelays.removeFirst()
            let attempt = try #require(attempts(actions).first)
            now += 5
            let timedOut = link.tick(now: now)
            #expect(timedOut.contains(.cancel(attempt: attempt)))
            recorded += codes(timedOut)
            #expect(link.nextDeadline == now + delay)
            now += delay
            actions = link.tick(now: now)
        }
        #expect(recorded == [.audioOpenFailed])
        // Lần gắn cũ xong muộn: phải đóng, không dùng.
        #expect(link.attachSucceeded(attempt: 1, now: now) == [.discard(attempt: 1)])
        let attempt = try #require(attempts(actions).first)
        #expect(link.attachFailed(attempt: attempt, now: now + 0.1, status: -66_680).isEmpty)
    }

    @Test("Rớt khi đang gắn: huỷ lần gắn đang chạy, không xếp thêm lần gắn")
    func dropWhileAttaching() throws {
        var link = LinkSupervisor(role: .camera, boundKey: "cam", attached: false, now: 0)
        _ = link.sawDevice("cam", now: 0)
        let attempt = try #require(attempts(link.tick(now: 1)).first)
        let lost = link.lostDevice("cam", now: 1.5)
        #expect(lost.contains(.cancel(attempt: attempt)))
        #expect(!lost.contains(.holdSafe))
        #expect(link.pendingAttempt == nil)
    }

    @Test("Vai mới có module, mã rớt, có lại, chập chờn đều nằm trong bảng mã và đúng module")
    func rolesHaveCodes() {
        for role in DeviceRole.allCases {
            for code in [role.lostCode, role.backCode, role.flappingCode] {
                #expect(EventCatalog.definition(for: code) != nil, "\(role) \(code)")
                #expect(code.module == role.module, "\(role) \(code)")
            }
            #expect(!role.localizedName.isEmpty)
        }
        #expect(!IncidentKind.deviceFlapping.isSerious)
        #expect(IncidentRecord(kind: .deviceFlapping, startedAt: Date(), device: .dmxCable).module == .light)
    }

    // MARK: - Bộ thử ngẫu nhiên (mục 4.4)

    private struct SplitMix {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func below(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }
        mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    }

    /// Một chuỗi ngẫu nhiên: rớt, có lại, thiết bị lạ, gắn xong, gắn hỏng, gắn chậm, xen kẽ. Trả mô tả lỗi đầu tiên.
    private func runSequence(seed: UInt64) -> String? {
        var rng = SplitMix(state: seed)
        let roles = DeviceRole.allCases
        let role = roles[rng.below(roles.count)]
        let startAttached = rng.below(2) == 0
        var link = LinkSupervisor(role: role, boundKey: "dung", attached: startAttached, now: 0)
        var present = startAttached
        var now = 0.0
        var open = Set<Int>()
        var drops = 0
        var flapWarnings = 0
        var attached = startAttached

        func apply(_ actions: [LinkAction]) -> String? {
            for action in actions {
                switch action {
                case .attach(let attempt):
                    if !open.isEmpty { return "hai lần gắn cùng lúc (\(open), \(attempt))" }
                    if !present { return "gắn khi thiết bị vắng" }
                    open.insert(attempt)
                case .cancel(let attempt), .discard(let attempt):
                    open.remove(attempt)
                case .holdSafe:
                    if !attached { return "giữ an toàn khi chưa gắn" }
                    attached = false
                case .resume:
                    attached = true
                case .warnFlapping:
                    flapWarnings += 1
                case .record, .updateFlapping, .flappingEnded:
                    break
                }
            }
            return nil
        }

        for _ in 0..<120 {
            now += rng.unit() * (rng.below(4) == 0 ? 30 : 2)
            if let error = apply(link.tick(now: now)) { return error }
            var actions: [LinkAction] = []
            switch rng.below(7) {
            case 0, 1:
                if present {
                    present = false
                    drops += 1
                    actions += link.lostDevice("dung", now: now)
                }
            case 2, 3:
                if !present {
                    present = true
                    actions += link.sawDevice("dung", now: now)
                }
            case 4:
                let foreign = link.sawDevice("la", now: now) + link.lostDevice("la", now: now)
                if !foreign.isEmpty { return "phản ứng với thiết bị lạ" }
            case 5:
                if let attempt = open.first {
                    open.remove(attempt)
                    actions += link.attachSucceeded(attempt: attempt, now: now)
                }
            default:
                if let attempt = open.first {
                    open.remove(attempt)
                    actions += link.attachFailed(attempt: attempt, now: now, status: -1)
                }
            }
            if let error = apply(actions) { return error }
            if link.pendingAttempt != open.first, !(link.pendingAttempt == nil && open.isEmpty) {
                return "lần gắn đang chạy lệch (\(String(describing: link.pendingAttempt)) và \(open))"
            }
        }
        if flapWarnings * link.policy.flapThreshold > drops {
            return "\(flapWarnings) cảnh báo chập chờn cho \(drops) lần rớt"
        }
        // Đứng yên đủ lâu: thiết bị cắm, mọi lần gắn đều xong, luôn về Ổn.
        if !present {
            present = true
            if let error = apply(link.sawDevice("dung", now: now)) { return error }
        }
        for _ in 0..<200 {
            now = (link.nextDeadline ?? now + 1) + 0.01
            if let error = apply(link.tick(now: now)) { return error }
            if let attempt = open.first {
                open.remove(attempt)
                if let error = apply(link.attachSucceeded(attempt: attempt, now: now)) { return error }
            }
            if link.health == .ok, link.nextDeadline == nil { break }
        }
        if link.health != .ok { return "đứng yên mà không về Ổn (\(link.health), \(link.phase))" }
        if !attached { return "đứng yên mà vai chưa chạy tiếp" }
        return nil
    }

    @Test("10.000 chuỗi ngẫu nhiên có hạt giống: không gắn chồng, không gắn thiết bị lạ, ít cảnh báo, luôn về Ổn")
    func fuzz() {
        let limit = ProcessInfo.processInfo.environment["TRINHCHIEU_FUZZ_LIMIT"].flatMap { Int($0) }
        let count = limit.map { max(1, $0) * 100 } ?? 10_000
        var failures: [String] = []
        for seed in 0..<UInt64(count) {
            if let error = runSequence(seed: seed &* 0x2545_F491_4F6C_DD1D &+ 7) {
                failures.append("hạt \(seed): \(error)")
                if failures.count >= 5 { break }
            }
        }
        #expect(failures.isEmpty, "\(failures)")
    }
}
