import Foundation
import Testing

@testable import CurtainKit

/// Bọc kiểu giá trị trong lớp để gọi được bên trong `#expect`.
private final class PacerDriver {
    private var pacer = CurtainCapturePacer()
    init() {}
    func sceneChanged() { pacer.sceneChanged() }
    func shouldCapture(settled: Bool, busy: Bool, now: TimeInterval) -> Bool {
        pacer.shouldCapture(settled: settled, busy: busy, now: now)
    }
}

private final class SlotsDriver {
    private var slots = CurtainSlots()
    init() {}
    func nextSlot() -> Int? { slots.nextSlot() }
    func publish(_ slot: Int) -> UInt64? { slots.publish(slot) }
    func markCopied(through value: UInt64) { slots.markCopied(through: value) }
    func reset() { slots.reset() }
    var published: Int? { slots.published }
    var sequence: UInt64 { slots.sequence }
    var copiedThrough: UInt64 { slots.copiedThrough }
}

@Suite("Nhịp chụp và ngăn của Màn chắn")
struct CurtainCaptureTests {
    @Test("Cảnh đứng yên chụp đúng một lần mỗi lần đổi")
    func stillSceneOncePerChange() {
        let pacer = PacerDriver()
        var shots = 0
        for frame in 0..<600 where pacer.shouldCapture(settled: true, busy: false, now: Double(frame) / 60) {
            shots += 1
        }
        #expect(shots == 1)
        pacer.sceneChanged()
        #expect(pacer.shouldCapture(settled: true, busy: false, now: 10))
        #expect(!pacer.shouldCapture(settled: true, busy: false, now: 20))
        // Qua một khung chuyển động rồi đứng yên lại: chụp lần nữa, không chờ nhịp.
        _ = pacer.shouldCapture(settled: false, busy: false, now: 20.01)
        #expect(pacer.shouldCapture(settled: true, busy: false, now: 20.02))
    }

    @Test("Đang chuyển động: tối đa 5 lần mỗi giây")
    func animatedRateLimit() {
        let pacer = PacerDriver()
        var times: [Double] = []
        for frame in 0..<600 {
            let now = Double(frame) / 60
            if pacer.shouldCapture(settled: false, busy: false, now: now) { times.append(now) }
        }
        #expect(times.count <= 51)
        #expect(times.count >= 45)
        for (a, b) in zip(times, times.dropFirst()) {
            #expect(b - a >= CurtainCapturePacer.animatedInterval - 1e-9)
        }
    }

    @Test("Lần chụp trước chưa chép xong: bỏ, không xếp hàng; khung đứng yên vẫn được chụp khi rảnh")
    func busySkips() {
        let pacer = PacerDriver()
        #expect(!pacer.shouldCapture(settled: false, busy: true, now: 0))
        #expect(!pacer.shouldCapture(settled: true, busy: true, now: 0.01))
        #expect(pacer.shouldCapture(settled: true, busy: false, now: 0.02))
        #expect(!pacer.shouldCapture(settled: true, busy: false, now: 0.03))
    }

    @Test("Ngăn công bố không bao giờ là ngăn đang ghi; chưa chép xong thì không ghi lại")
    func slotsNeverOverwritePublishedOrUncopied() throws {
        let slots = SlotsDriver()
        #expect(slots.nextSlot() == 0)
        #expect(slots.publish(0) == UInt64(1))
        #expect(slots.nextSlot() == 1)
        #expect(slots.publish(0) == nil)
        #expect(slots.publish(1) == UInt64(2))
        // Ngăn 0 giữ khung 1 mà Màn chắn chưa báo chép xong.
        #expect(slots.nextSlot() == nil)
        slots.markCopied(through: 99)
        #expect(slots.copiedThrough == UInt64(0))
        slots.markCopied(through: 1)
        #expect(slots.nextSlot() == 0)
        #expect(slots.publish(0) == UInt64(3))
        #expect(slots.published == 0)
        #expect(slots.nextSlot() == nil)
        slots.markCopied(through: 3)
        #expect(slots.nextSlot() == 1)
        slots.reset()
        #expect(slots.nextSlot() == 0)
        #expect(slots.sequence == UInt64(0))
    }

    @Test("Một luồng ghi, một luồng đọc: bên đọc luôn thấy khung nguyên vẹn, kể cả khi bên ghi chết giữa chừng")
    func writerReaderIntegrity() async throws {
        let slotBytes = 16 * 1_024
        let memory = SharedBytes(count: slotBytes * CurtainProtocol.slotCount)
        let channel = FrameChannel()
        let frames = 1_000

        let reader = Thread {
            var copy = [UInt8](repeating: 0, count: slotBytes)
            while let (slot, sequence) = channel.waitForFrame() {
                memory.copy(from: slot * slotBytes, into: &copy)
                let expected = UInt8(truncatingIfNeeded: sequence)
                if copy.contains(where: { $0 != expected }) { channel.recordTorn() }
                channel.acknowledge(sequence)
            }
        }
        reader.start()

        var slots = CurtainSlots()
        var written = 0
        while written < frames {
            slots.markCopied(through: channel.acknowledged)
            guard let slot = slots.nextSlot() else {
                channel.waitForAcknowledgement(after: slots.copiedThrough)
                continue
            }
            let value = UInt8(truncatingIfNeeded: slots.sequence + 1)
            memory.fill(from: slot * slotBytes, count: slotBytes, with: value)
            let published = slots.publish(slot)
            let sequence = try #require(published)
            channel.send(slot: slot, sequence: sequence)
            written += 1
        }
        // Bên ghi "chết" giữa lúc ghi khung kế tiếp (nếu được phép ghi): chỉ ghi nửa ngăn.
        slots.markCopied(through: channel.acknowledged)
        if let slot = slots.nextSlot() {
            memory.fill(from: slot * slotBytes, count: slotBytes / 2, with: 0xEE)
        }
        channel.close()
        while !reader.isFinished { try await Task.sleep(for: .milliseconds(5)) }

        #expect(channel.tornFrames == 0)
        // Sau khi bên ghi chết, ngăn công bố sau cùng còn nguyên khung cuối.
        let last = try #require(slots.published)
        var copy = [UInt8](repeating: 0, count: slotBytes)
        memory.copy(from: last * slotBytes, into: &copy)
        #expect(copy.allSatisfy { $0 == UInt8(truncatingIfNeeded: slots.sequence) })
    }
}

/// Vùng nhớ thường dùng chung giữa hai luồng như vùng nhớ chung của hai tiến trình. Không khoá: an toàn chỉ nhờ
/// giao thức ngăn (TSan kiểm điều đó).
private final class SharedBytes: @unchecked Sendable {
    private let base: UnsafeMutableRawPointer
    let count: Int

    init(count: Int) {
        self.count = count
        base = UnsafeMutableRawPointer.allocate(byteCount: count, alignment: 64)
        base.initializeMemory(as: UInt8.self, repeating: 0, count: count)
    }

    deinit { base.deallocate() }

    func fill(from offset: Int, count: Int, with value: UInt8) {
        (base + offset).initializeMemory(as: UInt8.self, repeating: value, count: count)
    }

    func copy(from offset: Int, into destination: inout [UInt8]) {
        destination.withUnsafeMutableBytes { buffer in
            guard let target = buffer.baseAddress else { return }
            target.copyMemory(from: base + offset, byteCount: buffer.count)
        }
    }
}

/// Giả ổ cắm: tin `frame` đi một chiều, `copied` đi chiều ngược lại. Bên đọc chỉ chép khung mới nhất.
private final class FrameChannel: @unchecked Sendable {
    private let condition = NSCondition()
    private var latest: (slot: Int, sequence: UInt64)?
    private var closed = false
    private var acked: UInt64 = 0
    private var torn = 0

    var acknowledged: UInt64 { condition.withLock { acked } }
    var tornFrames: Int { condition.withLock { torn } }

    func send(slot: Int, sequence: UInt64) {
        condition.withLock {
            latest = (slot, sequence)
            condition.broadcast()
        }
    }

    func close() {
        condition.withLock {
            closed = true
            condition.broadcast()
        }
    }

    func waitForFrame() -> (Int, UInt64)? {
        condition.lock()
        defer { condition.unlock() }
        while latest == nil && !closed { condition.wait() }
        guard let frame = latest else { return nil }
        latest = nil
        return frame
    }

    func acknowledge(_ sequence: UInt64) {
        condition.withLock {
            acked = max(acked, sequence)
            condition.broadcast()
        }
    }

    func waitForAcknowledgement(after sequence: UInt64) {
        condition.lock()
        defer { condition.unlock() }
        while acked <= sequence { condition.wait() }
    }

    func recordTorn() {
        condition.withLock { torn += 1 }
    }
}
