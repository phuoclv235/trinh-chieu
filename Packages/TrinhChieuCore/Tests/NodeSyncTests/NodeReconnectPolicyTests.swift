import Foundation
import Testing

@testable import NodeSync

@Suite("TM.1: nối lại và sức khoẻ đường nối")
struct NodeReconnectPolicyTests {
    @Test("Dãy trễ 0,5, 1, 2, 4 rồi 5 mãi; reset bắt đầu lại")
    func delays() {
        var policy = NodeReconnectPolicy()
        var values: [TimeInterval] = []
        for _ in 0..<8 {
            values.append(policy.nextDelay())
        }
        #expect(values == [0.5, 1, 2, 4, 5, 5, 5, 5])
        policy.reset()
        #expect(policy.nextDelay() == 0.5)
    }

    @Test("Ngưỡng sức khoẻ")
    func health() {
        #expect(NodeLinkHealth.health(secondsSinceLastHeard: 0) == .online)
        #expect(NodeLinkHealth.health(secondsSinceLastHeard: 2.999) == .online)
        #expect(NodeLinkHealth.health(secondsSinceLastHeard: 3) == .lagging)
        #expect(NodeLinkHealth.health(secondsSinceLastHeard: 9.999) == .lagging)
        #expect(NodeLinkHealth.health(secondsSinceLastHeard: 10) == .offline)
        #expect(NodeLinkHealth.health(secondsSinceLastHeard: -5) == .online)
        #expect(NodeLinkHealth.health(secondsSinceLastHeard: .nan) == .offline)
        #expect(NodeLinkHealth.health(secondsSinceLastHeard: .infinity) == .offline)
    }
}
