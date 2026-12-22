import Foundation
import Testing

@testable import NodeSync

@Suite("TM.15 PR 2: vòng đệm thu, dán giờ, tình trạng gửi")
struct NodeProgramAudioHostTests {
    /// Ghi một khối xen kẽ: trái là `first`, `first + 1`…, phải là số đối.
    @discardableResult
    static func write(_ ring: NodeProgramAudioCaptureRing, first: Int, frames: Int, ticks: UInt64) -> Bool {
        let interleaved = (0..<frames).flatMap { [Float(first + $0), -Float(first + $0)] }
        return interleaved.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else {
                return false
            }
            return ring.write(left: base, right: base + 1, stride: 2, frames: frames, hostTicks: ticks)
        }
    }

    @Test("Vòng đệm thu: giữ đúng khối và giờ qua chỗ quay vòng; đầy thì bỏ nguyên khối mới và đếm")
    func ring() throws {
        let ring = NodeProgramAudioCaptureRing(capacity: 1000)
        #expect(ring.read() == nil)
        for index in 0..<50 {
            let written = Self.write(ring, first: index * 300, frames: 300, ticks: UInt64(index))
            #expect(written)
            let block = try #require(ring.read())
            #expect(block.hostTicks == UInt64(index))
            #expect(block.left == (0..<300).map { Float(index * 300 + $0) })
            #expect(block.right == block.left.map { -$0 })
        }
        let results = (0..<5).map { Self.write(ring, first: $0, frames: 300, ticks: UInt64($0)) }
        #expect(results == [true, true, true, false, false])
        #expect(ring.droppedBlocks == 2)
        #expect(ring.read()?.hostTicks == 0)
        let again = Self.write(ring, first: 9, frames: 300, ticks: 9)
        #expect(again)
        let rest = (0..<4).map { _ in ring.read()?.hostTicks }
        #expect(rest == [1, 2, 9, nil])
    }

    @Test("Vòng đệm thu: một luồng ghi, một luồng đọc, không mất và không lẫn mẫu")
    func ringThreads() async {
        let ring = NodeProgramAudioCaptureRing(capacity: 4096)
        let total = 400
        let writer = Task.detached {
            var index = 0
            while index < total {
                if Self.write(ring, first: index * 128, frames: 128, ticks: UInt64(index)) {
                    index += 1
                } else {
                    await Task.yield()
                }
            }
        }
        var wrong = 0
        var next = 0
        while next < total {
            guard let block = ring.read() else {
                await Task.yield()
                continue
            }
            if block.hostTicks != UInt64(next) || block.left.first != Float(next * 128) || block.frames != 128 {
                wrong += 1
            }
            next += 1
        }
        await writer.value
        #expect(wrong == 0)
    }

    @Test("Dán giờ: đổi tần số, card trôi vẫn đúng giờ; lệch quá 50 ms là đứt")
    func stamper() throws {
        var stamper = NodeProgramAudioStamper(sourceRate: 44_100)
        #expect(stamper.pts(ofSample: 0) == nil)
        // Card chạy nhanh hơn đồng hồ 200 ppm.
        let blockTime = 441 / (44_100 * 1.0002)
        var time = 1000.0
        for _ in 0..<1000 {
            let accepted = stamper.add(frames: 441, masterTime: time)
            #expect(accepted)
            time += blockTime
        }
        // Khối 990 bắt đầu ở mẫu ra 990 × 480.
        let pts = try #require(stamper.pts(ofSample: 990 * 480))
        #expect(abs(Double(pts) - (1000 + 990 * blockTime) * 1000) <= 1)
        let between = try #require(stamper.pts(ofSample: 990 * 480 + 240))
        #expect(between == pts + 5)
        let jumped = stamper.add(frames: 441, masterTime: time + 0.06)
        #expect(!jumped)
        let small = stamper.add(frames: 441, masterTime: time + 0.04)
        #expect(small)
        var invalid = NodeProgramAudioStamper(sourceRate: 48_000)
        _ = invalid.add(frames: 10, masterTime: -5)
        #expect(invalid.pts(ofSample: 0) == nil)
    }

    @Test("Chỉ giữ thiết bị khi bật và có máy con; máy con cuối đi thì đóng sau 2 giây; tắt là đóng ngay")
    func demand() {
        var state = NodeProgramAudioHostState()
        func need(_ on: Bool, _ nodes: Int, _ now: TimeInterval) -> Bool {
            state.update(isOn: on, nodes: nodes, now: now)
        }
        let steps = [
            need(true, 0, 0), need(true, 1, 1), need(true, 0, 2), need(true, 0, 2.9), need(true, 0, 3.1),
            need(true, 0, 3.2), need(true, 2, 4), need(false, 2, 4.1), need(true, 0, 4.2),
        ]
        #expect(steps == [false, true, true, true, false, false, true, false, false])
    }

    @Test("Tình trạng: chờ máy con, không thấy thiết bị, im 10 giây thì chưa có tín hiệu, có tiếng lại thì đang gửi")
    func status() {
        var state = NodeProgramAudioHostState()
        #expect(state.status(source: .running, now: 0) == .off)
        _ = state.update(isOn: true, nodes: 0, now: 0)
        #expect(state.status(source: .closed, now: 0) == .waiting)
        _ = state.update(isOn: true, nodes: 2, now: 0)
        #expect(state.status(source: .closed, now: 0) == .starting)
        #expect(state.status(source: .opening, now: 0) == .starting)
        #expect(state.status(source: .missing, now: 0) == .noDevice)
        state.started(now: 1)
        #expect(state.status(source: .running, now: 11) == .sending(nodes: 2))
        state.heard(peak: 0.0001, now: 11)
        #expect(state.status(source: .running, now: 11.5) == .noSignal(nodes: 2))
        state.heard(peak: 0.01, now: 12)
        #expect(state.status(source: .running, now: 12) == .sending(nodes: 2))
        #expect(NodeHostText.programAudioStatus(.sending(nodes: 2)) == "Đang gửi tới 2 máy con")
        #expect(NodeHostText.programAudioStatus(.noSignal(nodes: 2)) == "Chưa có tín hiệu từ Wing")
        #expect(NodeHostText.programAudioStatus(.noDevice) == "Không thấy thiết bị tiếng")
        #expect(NodeHostText.programAudioStatus(.waiting) == "Đã bật, chưa máy con nào nhận")
        #expect(NodeHostText.programAudioStatus(.off) == nil)
    }
}

@Suite("TM.15 PR 2: bộ dựng tiếng của máy con")
struct NodeProgramAudioRendererTests {
    static let rate = 48_000.0

    /// Loa giả: thêm khung 1024 mẫu trước giờ phát `lead` giây, kéo khối 512 mẫu. Mẫu `i` có giá trị `(i % 4096) / 4096`
    /// ở kênh trái, số đối ở kênh phải.
    final class Rig {
        let renderer = NodeProgramAudioRenderer()
        var zeroAt = 10.0
        var now = 10.0
        var nextIndex: Int64 = 0
        var ppm = 0.0
        var left: [Float] = []
        var right: [Float] = []

        static func value(_ index: Int64) -> Float { Float(index % 4096) / 4096 }

        func feed(_ frames: Int = 1024) {
            let left = (0..<frames).map { Self.value(nextIndex + Int64($0)) }
            let right = left.map { -$0 }
            left.withUnsafeBufferPointer { a in
                right.withUnsafeBufferPointer { b in
                    guard let a = a.baseAddress, let b = b.baseAddress else {
                        return
                    }
                    renderer.append(left: a, right: b, frames: frames, sampleIndex: nextIndex)
                }
            }
            nextIndex += Int64(frames)
        }

        func feed(until lead: TimeInterval) {
            while Double(nextIndex) / rate + zeroAt < now + lead {
                feed()
            }
        }

        func anchor() {
            renderer.setAnchor(NodeProgramAudioAnchor(zeroAt: zeroAt, sampleRate: rate, isSynced: true))
        }

        func pull(_ frames: Int = 512) {
            var outLeft = [Float](repeating: 9, count: frames)
            var outRight = [Float](repeating: 9, count: frames)
            outLeft.withUnsafeMutableBufferPointer { a in
                outRight.withUnsafeMutableBufferPointer { b in
                    guard let a = a.baseAddress, let b = b.baseAddress else {
                        return
                    }
                    renderer.render(left: a, right: b, frames: frames, now: now)
                }
            }
            left += outLeft
            right += outRight
            now += Double(frames) / (rate * (1 + ppm / 1_000_000))
        }

        var counts: NodeProgramAudioHealth.Counts { renderer.counts(lateFrames: 0) }
    }

    @Test("Phát đúng mẫu đúng giờ, mờ lên 20 ms, hai kênh đúng bên")
    func exact() {
        let rig = Rig()
        rig.anchor()
        for _ in 0..<40 {
            rig.feed(until: 0.15)
            rig.pull()
        }
        #expect(rig.left[0] < 0.01)
        let wrong = (1000..<rig.left.count).filter { abs(rig.left[$0] - Rig.value(Int64($0))) > 1e-4 }
        #expect(wrong.isEmpty)
        #expect(rig.right == rig.left.map { -$0 })
        #expect(rig.counts == NodeProgramAudioHealth.Counts())
        #expect(rig.renderer.isPlaying)
        #expect((100...180).contains(rig.renderer.bufferMs))
    }

    @Test("Trễ của thiết bị ra: phát sớm hơn đúng chừng ấy")
    func outputLatency() {
        let rig = Rig()
        rig.renderer.setOutputLatency(0.02)
        rig.anchor()
        for _ in 0..<20 {
            rig.feed(until: 0.2)
            rig.pull()
        }
        #expect(abs(rig.left[2000] - Rig.value(2960)) < 1e-3)
        rig.renderer.setOutputLatency(.nan)
    }

    @Test("Chưa có gì, chưa có mốc: im lặng hoàn toàn")
    func silent() {
        let rig = Rig()
        rig.pull()
        rig.feed(until: 0.2)
        rig.pull()
        #expect(rig.left.allSatisfy { $0 == 0 })
        #expect(!rig.renderer.isPlaying)
    }

    @Test("Hết đệm: mờ xuống bằng phần còn lại rồi im, không phát lặp; có tiếng lại thì vào đúng vị trí")
    func underrun() {
        let rig = Rig()
        rig.anchor()
        rig.feed(until: 0.3)
        while rig.now < 10.6 {
            rig.pull()
        }
        #expect(rig.counts.underruns == 1)
        #expect(!rig.renderer.isPlaying)
        // Sau mẫu cuối đã nhận là im hẳn.
        let after = rig.left[Int(rig.nextIndex)...]
        #expect(after.allSatisfy { $0 == 0 })
        let restart = rig.left.count
        for _ in 0..<20 {
            rig.feed(until: 0.15)
            rig.pull()
        }
        let wrong = ((restart + 1000)..<rig.left.count).filter {
            // Bỏ quanh chỗ nội suy qua mép răng cưa.
            $0 % 4096 > 2 && abs(rig.left[$0] - Rig.value(Int64($0))) > 1e-3
        }
        #expect(wrong.isEmpty)
        #expect(rig.counts.reanchors == 1)
    }

    @Test("Bộ nén mở lại (sampleIndex về 0): tiếng cũ mờ xuống, tiếng mới vào đúng giờ, không tính hết đệm")
    func reconfigure() {
        let rig = Rig()
        rig.anchor()
        for _ in 0..<20 {
            rig.feed(until: 0.15)
            rig.pull()
        }
        let before = rig.left.count
        rig.renderer.reset()
        rig.nextIndex = 0
        rig.zeroAt = rig.now + 0.1
        rig.anchor()
        for _ in 0..<40 {
            rig.feed(until: 0.15)
            rig.pull()
        }
        // 20 ms mờ xuống của đoạn cũ rồi im tới giờ của đoạn mới.
        #expect(rig.left[(before + 1000)..<(before + 4700)].allSatisfy { $0 == 0 })
        let start = before + 4800
        // Bộ quyết định bắt đầu ở đầu khối kéo mẫu kế tiếp (tới 512 mẫu) rồi mờ lên 960 mẫu.
        let wrong = (1500..<5000).filter {
            $0 % 4096 > 2 && abs(rig.left[start + $0] - Rig.value(Int64($0))) > 1e-2
        }
        #expect(wrong.isEmpty)
        #expect(rig.counts.underruns == 0)
    }

    @Test("Neo lại khi lệch xa: mờ xuống, nhảy, mờ lên; không có bước nhảy biên độ")
    func reanchorIsSmooth() {
        let rig = Rig()
        rig.anchor()
        // Tín hiệu một chiều để thấy rõ bước nhảy của độ lợi.
        let ones = [Float](repeating: 1, count: 48_000)
        ones.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                rig.renderer.append(left: base, right: base, frames: 48_000, sampleIndex: 0)
            }
        }
        for _ in 0..<10 { rig.pull() }
        rig.zeroAt -= 0.2
        rig.anchor()
        for _ in 0..<10 { rig.pull() }
        let steps = zip(rig.left, rig.left.dropFirst()).map { abs($1 - $0) }
        #expect((steps.max() ?? 1) < 0.0011)
        #expect(rig.left[5120...].contains { $0 == 0 })
        #expect(rig.left.last == 1)
        #expect(rig.counts.reanchors == 1)
    }

    @Test("Card tiếng trôi 200 ppm trong 5 phút: không neo lại, không hết đệm")
    func drift() {
        let rig = Rig()
        rig.ppm = 200
        rig.anchor()
        while rig.now < 310 {
            rig.feed(until: 0.15)
            rig.pull()
            rig.left.removeAll(keepingCapacity: true)
            rig.right.removeAll(keepingCapacity: true)
        }
        #expect(rig.counts == NodeProgramAudioHealth.Counts())
    }

    @Test("Khung bỏ quãng: bắt đầu lại từ khung sau; khung lùi, khung quá cỡ bị bỏ")
    func holes() {
        let rig = Rig()
        rig.anchor()
        for _ in 0..<10 {
            rig.feed(until: 0.1)
            rig.pull()
        }
        rig.nextIndex += 2048
        for _ in 0..<40 {
            rig.feed(until: 0.15)
            rig.pull()
        }
        let tail = (rig.left.count - 4000)..<rig.left.count
        let wrong = tail.filter { $0 % 4096 > 2 && abs(rig.left[$0] - Rig.value(Int64($0))) > 1e-3 }
        #expect(wrong.isEmpty)
        let kept = rig.nextIndex
        rig.nextIndex = 0
        rig.feed()
        rig.nextIndex = kept
        rig.pull()
        #expect(rig.renderer.isPlaying)
    }
}
