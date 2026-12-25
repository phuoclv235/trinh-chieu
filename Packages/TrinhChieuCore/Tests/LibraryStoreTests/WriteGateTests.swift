import Foundation
import Testing

@testable import LibraryStore

/// Dò lỗi 25/12, T10: một lần ghi chậm chỉ giữ khoá của đường dẫn của nó.
@Suite("Khoá ghi theo đường dẫn")
struct WriteGateTests {
    @Test("Ghi chậm ở một tệp không chặn reserve và ghi tệp khác")
    // Hàm đồng bộ: `DispatchSemaphore.wait()` bị cấm trong hàm async trên Swift của macOS (CI-xx, nhật ký lỗi CI).
    func slowWriteDoesNotBlockOtherPaths() throws {
        let gate = WriteGate()
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let slowResult = LockedResult()
        let slowGeneration = gate.reserve("a.json")
        Thread.detachNewThread {
            let wrote = try? gate.perform("a.json", generation: slowGeneration) {
                started.signal()
                release.wait()
            }
            slowResult.set(wrote ?? false)
            finished.signal()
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
        #expect(finished.wait(timeout: .now() + 10) == .success)
        #expect(slowResult.value)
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

/// Kết quả của luồng ghi chậm, đọc ghi có khoá.
private final class LockedResult: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false

    func set(_ value: Bool) {
        lock.lock()
        stored = value
        lock.unlock()
    }

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}
