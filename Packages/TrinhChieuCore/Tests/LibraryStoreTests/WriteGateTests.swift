import Foundation
import Testing

@testable import LibraryStore

/// Dò lỗi 25/12, T10: một lần ghi chậm chỉ giữ khoá của đường dẫn của nó.
@Suite("Khoá ghi theo đường dẫn")
struct WriteGateTests {
    @Test("Ghi chậm ở một tệp không chặn reserve và ghi tệp khác")
    func slowWriteDoesNotBlockOtherPaths() async throws {
        let gate = WriteGate()
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let slowGeneration = gate.reserve("a.json")
        let slow = Task.detached {
            try gate.perform("a.json", generation: slowGeneration) {
                started.signal()
                release.wait()
            }
        }
        started.wait()
        let clock = ContinuousClock()
        let begin = clock.now
        let other = gate.reserve("b.json")
        var wroteOther = false
        let fresh = try gate.perform("b.json", generation: other) { wroteOther = true }
        // Cùng tệp đang ghi: reserve vẫn trả ngay.
        _ = gate.reserve("a.json")
        let elapsed = clock.now - begin
        release.signal()
        #expect(fresh)
        #expect(wroteOther)
        #expect(elapsed < .milliseconds(500))
        // Lần ghi chậm vẫn hoàn tất (đã qua bước so thế hệ trước khi bị thay).
        #expect(try await slow.value)
    }

    @Test("Lần ghi cũ bị bỏ sau khi có thế hệ mới hay sau invalidate")
    func staleGenerationsAreSkipped() throws {
        let gate = WriteGate()
        let first = gate.reserve("a.json")
        let second = gate.reserve("a.json")
        var writes: [Int] = []
        #expect(try gate.perform("a.json", generation: first) { writes.append(1) } == false)
        try gate.invalidate("a.json") { writes.append(0) }
        #expect(try gate.perform("a.json", generation: second) { writes.append(2) } == false)
        #expect(writes == [0])
    }
}
