import CoreModel
import Foundation
import Testing
import os

@testable import RenderEngine

/// TR.4 mục 3: bộ canh đứng hình của vòng vẽ, đồng hồ giả, không cần Metal.
@Suite("Canh đầu ra đứng hình (TR.4)")
struct RenderStallMonitorTests {
    final class Fake: @unchecked Sendable {
        let clock = OSAllocatedUnfairLock(initialState: 100.0)
        let busy = OSAllocatedUnfairLock<Double?>(initialState: nil)
        let tick = OSAllocatedUnfairLock<Double?>(initialState: nil)
        let events = OSAllocatedUnfairLock<[RenderStallEvent]>(initialState: [])

        func advance(_ seconds: Double) { clock.withLock { $0 += seconds } }
        var now: Double { clock.withLock { $0 } }
    }

    private func make(_ fake: Fake) -> RenderStallMonitor {
        let monitor = RenderStallMonitor(now: { fake.now })
        monitor.onEvent = { event in fake.events.withLock { $0.append(event) } }
        monitor.watch(OutputID("led"), role: .program) { fake.busy.withLock { $0 } }
        return monitor
    }

    @Test("Lần vẽ kẹt quá 0,5 giây: báo một lần lúc còn kẹt, báo hết kèm thời lượng, cùng id")
    func stuckFrame() throws {
        let fake = Fake()
        let monitor = make(fake)
        fake.busy.withLock { $0 = fake.now }
        fake.advance(0.3)
        monitor.sampleNow()
        #expect(fake.events.withLock { $0 }.isEmpty)
        fake.advance(0.3)
        monitor.sampleNow()
        fake.advance(1)
        monitor.sampleNow()
        let began = fake.events.withLock { $0 }
        try #require(began.count == 1)
        #expect(began[0].duration == nil && began[0].role == .program && began[0].output == OutputID("led"))
        fake.busy.withLock { $0 = nil }
        monitor.sampleNow()
        let all = fake.events.withLock { $0 }
        try #require(all.count == 2)
        #expect(all[1].id == all[0].id)
        #expect(abs((all[1].duration ?? 0) - 1.6) < 0.001)
    }

    @Test("Tuổi lần vẽ kẹt theo vai (nhịp tim máy chính, TM.11): 0 khi rảnh hay vai khác")
    func stuckSeconds() {
        let fake = Fake()
        let monitor = make(fake)
        #expect(monitor.stuckSeconds(role: .program) == 0)
        fake.busy.withLock { $0 = fake.now }
        fake.advance(1.5)
        #expect(abs(monitor.stuckSeconds(role: .program) - 1.5) < 0.001)
        #expect(monitor.stuckSeconds(role: .stage) == 0)
    }

    @Test("Không có khung vì vẽ theo nhu cầu, màn ngủ hay cảnh đứng yên: không báo")
    func idleIsNotStall() {
        let fake = Fake()
        let monitor = make(fake)
        for _ in 0..<20 {
            fake.advance(0.5)
            monitor.sampleNow()
        }
        // Lần vẽ ngắn liên tục (mỗi lần 10 ms) cũng không báo.
        for _ in 0..<20 {
            fake.busy.withLock { $0 = fake.now }
            fake.advance(0.01)
            monitor.sampleNow()
            fake.busy.withLock { $0 = nil }
            fake.advance(0.05)
            monitor.sampleNow()
        }
        #expect(fake.events.withLock { $0 }.isEmpty)
    }

    @Test("Gỡ đầu ra khi đang kẹt: lần đứng được đóng, không để dòng nhật ký treo")
    func unwatchWhileStuck() throws {
        let fake = Fake()
        let monitor = make(fake)
        fake.busy.withLock { $0 = fake.now }
        fake.advance(0.8)
        monitor.sampleNow()
        monitor.unwatch(OutputID("led"))
        monitor.sampleNow()
        let events = fake.events.withLock { $0 }
        try #require(events.count == 2)
        #expect(events[1].hasEnded && events[1].id == events[0].id)
    }

    private func watchTicks(_ fake: Fake) -> (RenderStallMonitor, OSAllocatedUnfairLock<[RenderTickGap]>) {
        let gaps = OSAllocatedUnfairLock<[RenderTickGap]>(initialState: [])
        let monitor = RenderStallMonitor(now: { fake.now })
        monitor.onEvent = { event in fake.events.withLock { $0.append(event) } }
        monitor.onTickGap = { gap in gaps.withLock { $0.append(gap) } }
        monitor.watch(
            OutputID("nhac"), role: .stage, busySince: { fake.busy.withLock { $0 } },
            lastTickAt: { fake.tick.withLock { $0 } })
        return (monitor, gaps)
    }

    @Test("macOS ngừng nhịp màn quá 1 giây: ghi một lần lúc ngừng, một lần lúc có lại, không tính là đứng hình")
    func tickGap() throws {
        let fake = Fake()
        let (monitor, gaps) = watchTicks(fake)
        fake.advance(5)
        monitor.sampleNow()
        #expect(gaps.withLock { $0 }.isEmpty, "chưa có nhịp nào thì không canh")
        let last = fake.now
        fake.tick.withLock { $0 = last }
        fake.advance(0.9)
        monitor.sampleNow()
        #expect(gaps.withLock { $0 }.isEmpty)
        fake.advance(0.2)
        monitor.sampleNow()
        fake.advance(30)
        monitor.sampleNow()
        #expect(gaps.withLock { $0 }.count == 1)
        let back = fake.now
        fake.tick.withLock { $0 = back }
        monitor.sampleNow()
        let all = gaps.withLock { $0 }
        try #require(all.count == 2)
        #expect(all[0].duration == nil && all[0].lastTickAt == last && all[0].role == .stage)
        #expect(abs((all[1].duration ?? 0) - 31.1) < 0.001)
        #expect(fake.events.withLock { $0 }.isEmpty)
    }

    @Test("Vòng vẽ của app kẹt thì là đứng hình, không ghi mất nhịp; gỡ đầu ra khi mất nhịp thì đóng khoảng")
    func tickGapVersusStall() throws {
        let fake = Fake()
        let (monitor, gaps) = watchTicks(fake)
        fake.tick.withLock { $0 = fake.now }
        fake.busy.withLock { $0 = fake.now }
        fake.advance(2)
        monitor.sampleNow()
        #expect(gaps.withLock { $0 }.isEmpty)
        #expect(fake.events.withLock { $0 }.count == 1)
        fake.busy.withLock { $0 = nil }
        monitor.sampleNow()
        monitor.unwatch(OutputID("nhac"))
        monitor.sampleNow()
        let all = gaps.withLock { $0 }
        try #require(all.count == 2)
        #expect(all[0].duration == nil && all[1].duration != nil)
    }
}
