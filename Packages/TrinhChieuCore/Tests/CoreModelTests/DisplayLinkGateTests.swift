import Foundation
import Testing

@testable import CoreModel

/// TR.9 PR 5: màn đầu ra có lại phải đứng yên rồi mới gắn; chập chờn thì chờ lâu hơn.
@Suite("Chẩn đoán: cổng gắn lại màn đầu ra (TR.9)")
struct DisplayLinkGateTests {
    @Test("Màn có sẵn lúc mở app hay mới gán: gắn ngay")
    func presentAtStart() {
        var gate = DisplayLinkGate()
        #expect(gate.admit(assigned: ["led", "nhac"], present: ["led"], now: 0) == ["led"])
        #expect(gate.nextDeadline == nil)
    }

    @Test("Rút rồi cắm lại: chờ 1,5 giây có mặt liên tục mới gắn")
    func settleBeforeAttach() {
        var gate = DisplayLinkGate()
        _ = gate.admit(assigned: ["led"], present: ["led"], now: 0)
        #expect(gate.admit(assigned: ["led"], present: [], now: 10).isEmpty)
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: 12).isEmpty)
        #expect(gate.settling == ["led"])
        #expect(gate.nextDeadline == 13.5)
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: 13).isEmpty)
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: 13.5) == ["led"])
        #expect(gate.nextDeadline == nil)
    }

    @Test("Rớt lại trong lúc chờ: thôi chờ, vẫn vắng")
    func dropWhileSettling() {
        var gate = DisplayLinkGate()
        _ = gate.admit(assigned: ["led"], present: ["led"], now: 0)
        _ = gate.admit(assigned: ["led"], present: [], now: 10)
        _ = gate.admit(assigned: ["led"], present: ["led"], now: 11)
        #expect(gate.admit(assigned: ["led"], present: [], now: 12).isEmpty)
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: 13).isEmpty)
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: 14.6) == ["led"])
    }

    @Test("Chập chờn: lần thứ ba trong 60 giây thì chờ 5 giây; màn khác không bị ảnh hưởng")
    func flappingWaitsLonger() {
        var gate = DisplayLinkGate()
        _ = gate.admit(assigned: ["led", "nhac"], present: ["led", "nhac"], now: 0)
        var t = 0.0
        for _ in 0..<3 {
            t += 5
            _ = gate.admit(assigned: ["led", "nhac"], present: ["nhac"], now: t)
            t += 1
            _ = gate.admit(assigned: ["led", "nhac"], present: ["led", "nhac"], now: t)
            t += 2
            _ = gate.admit(assigned: ["led", "nhac"], present: ["led", "nhac"], now: t)
        }
        #expect(gate.flapping == ["led"])
        #expect(gate.admit(assigned: ["led", "nhac"], present: ["led", "nhac"], now: t) == ["nhac"])
        #expect(gate.admit(assigned: ["led", "nhac"], present: ["led", "nhac"], now: t + 3.1) == ["led", "nhac"])
    }

    @Test("Chập chờn: rút, chạm 0,6 giây rồi cắm thật; chờ theo lần rớt thật, có số giây để màn điều khiển báo")
    func touchWhileFlapping() {
        var gate = DisplayLinkGate()
        _ = gate.admit(assigned: ["led"], present: ["led"], now: 0)
        var t = 0.0
        for _ in 0..<3 {
            t += 5
            _ = gate.admit(assigned: ["led"], present: [], now: t)
            t += 1
            _ = gate.admit(assigned: ["led"], present: ["led"], now: t)
            t += 6
            _ = gate.admit(assigned: ["led"], present: ["led"], now: t)
        }
        #expect(gate.flapping == ["led"])
        // Rút, chạm (có mặt 0,6 giây rồi mất), rồi cắm thật.
        t += 5
        _ = gate.admit(assigned: ["led"], present: [], now: t)
        _ = gate.admit(assigned: ["led"], present: ["led"], now: t + 1)
        _ = gate.admit(assigned: ["led"], present: [], now: t + 1.6)
        let plugged = t + 3
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: plugged).isEmpty)
        // Lần rút thứ 4 của đợt là mức 15 giây; lần chạm không đẩy thêm (chỉ còn một mức, xem test của LinkSupervisor).
        #expect(gate.nextDeadline == plugged + 15)
        #expect(gate.flappingWaits(now: plugged) == ["led": 15])
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: plugged + 15) == ["led"])
        #expect(gate.flappingWaits(now: plugged + 15).isEmpty)
    }

    @Test("Không chập chờn: một lần chạm trong lúc chờ không tính là rớt, cắm thật chờ 1,5 giây")
    func touchWithoutFlapping() {
        var gate = DisplayLinkGate()
        _ = gate.admit(assigned: ["led"], present: ["led"], now: 0)
        _ = gate.admit(assigned: ["led"], present: [], now: 10)
        for touch in 0..<3 {
            let at = 11 + Double(touch) * 2
            _ = gate.admit(assigned: ["led"], present: ["led"], now: at)
            _ = gate.admit(assigned: ["led"], present: [], now: at + 0.6)
        }
        #expect(gate.flapping.isEmpty)
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: 20).isEmpty)
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: 21.5) == ["led"])
    }

    @Test("Bỏ gán thì quên màn đó")
    func unassign() {
        var gate = DisplayLinkGate()
        _ = gate.admit(assigned: ["led"], present: ["led"], now: 0)
        _ = gate.admit(assigned: ["led"], present: [], now: 1)
        #expect(gate.admit(assigned: [], present: ["led"], now: 2).isEmpty)
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: 3) == ["led"])
    }
}
