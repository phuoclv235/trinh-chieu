import Foundation
import LocalWeb
import Testing

@testable import AudienceWeb

@Suite("TI.1: AudiencePerformanceTests (chỉ cảnh báo)")
struct AudiencePerformanceTests {
    @Test("publish tới 300 người nghe dưới 20 ms (bản debug nới 5 lần)")
    func fanoutTo300() async {
        let clock = FakeClock()
        let hub = AudienceHub(now: { clock.now })
        for _ in 0..<300 {
            _ = await hub.subscribe(lastEventID: nil)
        }
        var worst: Duration = .zero
        for revision in 1...20 {
            clock.advance(1)
            let start = ContinuousClock.now
            await hub.publish(song(revision, String(repeating: "Lời bài hát ", count: 20)))
            worst = max(worst, ContinuousClock.now - start)
        }
        #if DEBUG
            let limit: Duration = .milliseconds(100)
        #else
            let limit: Duration = .milliseconds(20)
        #endif
        #expect(worst < limit, "chậm nhất \(worst)")
    }
}
