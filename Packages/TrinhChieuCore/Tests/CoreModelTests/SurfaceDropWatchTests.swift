import Foundation
import Testing

@testable import CoreModel

@Suite("Đầu ra bề mặt bỏ nhịp: báo một lần, có lại, giới hạn tần suất")
struct SurfaceDropWatchTests {
    @Test("Đợt bỏ ngắn hơn ngưỡng không báo gì")
    func shortBurstIsSilent() {
        var watch = SurfaceDropWatch()
        var changes: [SurfaceDropWatch.Change] = []
        for tick in 0..<20 {
            if let change = watch.drop(at: Double(tick) / 30) { changes.append(change) }
        }
        if let change = watch.delivered(at: 1) { changes.append(change) }
        #expect(changes.isEmpty)
    }

    @Test("Bỏ liên tục từ 1 giây: báo đúng một lần, giao lại thì báo có lại kèm thời lượng")
    func longBurstReportsOnceThenRecovers() {
        var watch = SurfaceDropWatch()
        var started: [SurfaceDropWatch.Change] = []
        for tick in 0...90 {
            if let change = watch.drop(at: Double(tick) / 30) { started.append(change) }
        }
        #expect(started == [.started(dropped: 31)])
        let back = watch.delivered(at: 3.1)
        #expect(back == .recovered(duration: 3.1, dropped: 91))
        #expect(watch.delivered(at: 3.2) == nil)
    }

    @Test("Đợt dài thứ hai trong vòng một phút không báo lại; sau một phút thì báo")
    func cooldownLimitsReports() {
        var watch = SurfaceDropWatch()
        #expect(watch.drop(at: 0) == nil)
        #expect(watch.drop(at: 1) == .started(dropped: 2))
        #expect(watch.delivered(at: 2) == .recovered(duration: 2, dropped: 2))
        #expect(watch.drop(at: 10) == nil)
        #expect(watch.drop(at: 12) == nil)
        // Đợt chưa báo thì giao lại cũng không báo có lại.
        #expect(watch.delivered(at: 13) == nil)
        #expect(watch.drop(at: 70) == nil)
        #expect(watch.drop(at: 71.5) == .started(dropped: 2))
    }
}
