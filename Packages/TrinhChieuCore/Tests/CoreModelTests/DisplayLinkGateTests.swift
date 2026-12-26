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

    @Test("Bỏ gán thì quên màn đó")
    func unassign() {
        var gate = DisplayLinkGate()
        _ = gate.admit(assigned: ["led"], present: ["led"], now: 0)
        _ = gate.admit(assigned: ["led"], present: [], now: 1)
        #expect(gate.admit(assigned: [], present: ["led"], now: 2).isEmpty)
        #expect(gate.admit(assigned: ["led"], present: ["led"], now: 3) == ["led"])
    }
}
