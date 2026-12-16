import Foundation
import Testing

@testable import Lighting

@Suite("Đồng hồ đèn")
struct LightingClockTests {
    @Test("Đồng hồ chỉnh tay đặt và cộng; đồng hồ hệ thống không lùi")
    func clocks() {
        let manual = ManualLightingClock(5)
        #expect(manual.now() == 5)
        manual.advance(0.25)
        #expect(manual.now() == 5.25)
        manual.set(1)
        #expect(manual.now() == 1)
        let system = MonotonicLightingClock()
        let first = system.now()
        #expect(system.now() >= first)
    }
}
