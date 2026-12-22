import Foundation
import Testing

@testable import CoreModel

@Suite("TM.11 PR 2: kiểm tra Máy dự phòng trước buổi nhóm")
struct PreflightStandbyTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Từng điểm cần xem, không điểm nào chặn buổi nhóm")
    func issues() {
        var facts = PreflightStandbyFacts(
            name: "MacBook", isConnected: true, missingFiles: 0, hasAPIKeys: true, hasZoomBridge: true,
            lastRehearsal: now)
        #expect(facts.issues(now: now).isEmpty)
        #expect(facts.issues(now: now.addingTimeInterval(30 * 86_400)).isEmpty)
        #expect(facts.issues(now: now.addingTimeInterval(31 * 86_400)) == [.rehearsalDue])
        // Đồng hồ lùi: không nhắc nhầm.
        #expect(facts.issues(now: now.addingTimeInterval(-86_400)).isEmpty)

        facts = PreflightStandbyFacts(
            name: "MacBook", isConnected: true, isIncompatible: true, missingFiles: 12, hasAPIKeys: false,
            hasZoomBridge: false)
        #expect(facts.issues(now: now) == [.version, .missingFiles(12), .noAPIKey, .noZoomBridge, .rehearsalDue])
        #expect(facts.issues(now: now).map(\.severity) == [.shouldFix, .shouldFix, .info, .info, .info])
        // Mất liên lạc: số liệu cũ không đáng tin.
        facts.isConnected = false
        #expect(facts.issues(now: now) == [.offline, .rehearsalDue])
        // Chưa biết thì không báo thiếu khoá, thiếu Cầu nối.
        let fresh = PreflightStandbyFacts(name: "MacBook", isConnected: true, lastRehearsal: now)
        #expect(fresh.issues(now: now) == [.libraryUnknown])
    }
}
