import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// Đồng hồ giây giả cho hàng chờ bản ghi.
final class FakeSeconds: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval = 1_000

    var now: TimeInterval { lock.withLock { value } }

    func advance(_ seconds: TimeInterval) {
        lock.withLock { value += seconds }
    }
}

/// Đếm lần xin khung khoá theo nguồn.
final class KeyFrameRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [InputSourceID] = []

    func add(_ id: InputSourceID) {
        lock.withLock { list.append(id) }
    }

    var all: [InputSourceID] { lock.withLock { list } }
}

@Suite("TM.9: chuyển tiếp Nguồn vào sang máy con (phần thuần)")
struct NodeInputsTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    static let zoom = InputSourceID("zoom-1")
    static let camera = InputSourceID("camera-a")

    static func frameRecord(_ pts: UInt64, key: Bool = false, size: Int = 10) -> NodeInputRecord {
        NodeInputRecord(
            type: .frame, isKeyFrame: key, pts: pts, payload: Data(repeating: UInt8(pts & 0xFF), count: size))
    }

    static let config = NodeInputConfig(
        width: 1280, height: 720, parameterSets: [Data([0x67, 0x64, 0x00, 0x1F]), Data([0x68, 0xEE, 0x3C])])

    // MARK: - Bản ghi

    @Test("Bản ghi: phần đầu 14 byte big-endian, vòng kín cho mọi loại")
    func recordLayout() throws {
        let record = NodeInputRecord(type: .frame, isKeyFrame: true, pts: 0x0102_0304_0506_0708, payload: Data([9, 8]))
        let bytes = try #require(NodeInputRecordWriter.encode(record))
        #expect([UInt8](bytes) == [2, 1, 1, 2, 3, 4, 5, 6, 7, 8, 0, 0, 0, 2, 9, 8])
        var parser = NodeInputRecordParser()
        let step1 = parser.feed(bytes)
        #expect(step1 == [record])
        let step2 = parser.feed(Data())
        #expect(step2 == [])
        let configRecord = try #require(NodeInputRecord.config(Self.config, pts: 5))
        let heartbeat = NodeInputRecord.heartbeat(pts: 6)
        var all = Data()
        for item in [configRecord, record, heartbeat] {
            all.append(try #require(NodeInputRecordWriter.encode(item)))
        }
        var again = NodeInputRecordParser()
        let parsed = again.feed(all)
        #expect(parsed == [configRecord, record, heartbeat])
        #expect(parsed[0].type == .config && parsed[2].type == .heartbeat && parsed[2].payload.isEmpty)
        #expect(NodeInputConfig(payload: parsed[0].payload) == Self.config)
        #expect(!parsed[0].isKeyFrame && parsed[1].isKeyFrame)
    }

    @Test("Bản ghi: luồng cắt ở mọi vị trí (hai khúc, từng byte) vẫn ra đúng, không thừa không thiếu")
    func recordSplitEverywhere() throws {
        var stream = Data()
        var expected: [NodeInputRecord] = []
        for index in 0..<5 {
            let record = Self.frameRecord(UInt64(index), key: index == 0, size: index * 3)
            expected.append(record)
            stream.append(try #require(NodeInputRecordWriter.encode(record)))
        }
        // Loại lạ xen giữa: bị bỏ.
        let unknown = try #require(
            NodeInputRecordWriter.encode(NodeInputRecord(rawType: 99, pts: 1, payload: Data(repeating: 7, count: 20))))
        stream.insert(contentsOf: unknown, at: NodeInputRecord.headerSize + 0)
        for split in 0...stream.count {
            var parser = NodeInputRecordParser()
            let first = parser.feed(stream.prefix(split))
            let second = parser.feed(stream.dropFirst(split))
            #expect(first + second == expected, "cắt ở \(split)")
            #expect(parser.bufferedBytes == 0)
            #expect(parser.skippedRecords == 1)
            #expect(!parser.isBroken)
        }
        var bytewise = NodeInputRecordParser()
        var got: [NodeInputRecord] = []
        for byte in stream {
            got += bytewise.feed(Data([byte]))
        }
        #expect(got == expected)
    }

    @Test("Bản ghi: độ dài quá 4 MB là hỏng hẳn (đóng, nối lại); đúng 4 MB thì nhận; ghi quá trần trả nil")
    func recordLimits() throws {
        var header = Data([2, 0, 0, 0, 0, 0, 0, 0, 0, 1])
        NodeInputRecordWriter.appendBigEndian(UInt32(NodeInputRecord.maxPayload + 1), to: &header)
        var parser = NodeInputRecordParser()
        let step3 = parser.feed(header + Data([1, 2, 3]))
        #expect(step3 == [])
        #expect(parser.isBroken)
        let step4 = parser.feed(try #require(NodeInputRecordWriter.encode(Self.frameRecord(1))))
        #expect(step4 == [])
        // Loại lạ quá trần cũng hỏng (không bỏ qua mù quáng 4 GB).
        var unknown = Data([77, 0, 0, 0, 0, 0, 0, 0, 0, 1])
        NodeInputRecordWriter.appendBigEndian(UInt32.max, to: &unknown)
        var other = NodeInputRecordParser()
        _ = other.feed(unknown)
        #expect(other.isBroken)
        let big = NodeInputRecord(type: .frame, pts: 1, payload: Data(count: NodeInputRecord.maxPayload))
        let bytes = try #require(NodeInputRecordWriter.encode(big))
        var ok = NodeInputRecordParser()
        let step5 = ok.feed(bytes)
        #expect(step5.count == 1)
        let tooBig = NodeInputRecord(type: .frame, pts: 1, payload: Data(count: NodeInputRecord.maxPayload + 1))
        #expect(NodeInputRecordWriter.encode(tooBig) == nil)
    }

    @Test("Cấu hình: vòng kín; thân cụt ở mọi độ dài, thừa byte, cỡ 0, bộ rỗng đều là nil")
    func configCoding() throws {
        let payload = try #require(Self.config.encoded())
        #expect([UInt8](payload.prefix(5)) == [0x05, 0x00, 0x02, 0xD0, 2])
        #expect(NodeInputConfig(payload: payload) == Self.config)
        for length in 0..<payload.count {
            #expect(NodeInputConfig(payload: payload.prefix(length)) == nil, "cụt \(length)")
        }
        #expect(NodeInputConfig(payload: payload + Data([0])) == nil)
        #expect(NodeInputConfig(width: 0, height: 720, parameterSets: [Data([1])]).encoded() == nil)
        #expect(NodeInputConfig(width: 1, height: 1, parameterSets: []).encoded() == nil)
        #expect(NodeInputConfig(width: 1, height: 1, parameterSets: [Data()]).encoded() == nil)
        #expect(NodeInputConfig(payload: Data([0, 1, 0, 1, 1, 0, 0])) == nil)
        // Thân cắt lệch từ một bản ghi thật (dữ liệu từ máy chủ bản lạ) không làm sập.
        var generator = SeededGenerator(seed: 9)
        for _ in 0..<200 {
            let count = Int.random(in: 0..<40, using: &generator)
            let junk = Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) })
            _ = NodeInputConfig(payload: junk)
            _ = NodeH264.nalUnits(junk)
        }
    }

    @Test("H.264: tiền tố 1, 2 byte đổi thành 4; Annex B sang AVCC; nhận ra IDR; hỏng là nil")
    func h264() throws {
        let sps = Data([0x67, 1, 2])
        let idr = Data([0x65, 9, 9, 9])
        let avcc = NodeH264.avcc([sps, idr])
        #expect([UInt8](avcc) == [0, 0, 0, 3, 0x67, 1, 2, 0, 0, 0, 4, 0x65, 9, 9, 9])
        #expect(NodeH264.nalUnits(avcc) == [sps, idr])
        #expect(NodeH264.containsIDR(avcc))
        #expect(!NodeH264.containsIDR(NodeH264.avcc([Data([0x41, 1])])))
        let twoByte = Data([0, 3, 0x67, 1, 2, 0, 4, 0x65, 9, 9, 9])
        #expect(NodeH264.normalized(twoByte, headerLength: 2) == avcc)
        #expect(NodeH264.normalized(Data([3, 0x67, 1, 2]), headerLength: 1) == NodeH264.avcc([sps]))
        #expect(NodeH264.normalized(avcc, headerLength: 4) == avcc)
        #expect(NodeH264.normalized(avcc.dropLast(), headerLength: 4) == nil)
        #expect(NodeH264.normalized(Data([0, 0, 0, 0]), headerLength: 4) == nil)
        #expect(NodeH264.normalized(avcc, headerLength: 3) == nil)
        #expect(NodeH264.normalized(Data(), headerLength: 4) == nil)
        let annexB = Data([0xFF, 0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x65, 9, 9, 9])
        #expect(NodeH264.annexBToAVCC(annexB) == avcc)
        #expect(NodeH264.annexBUnits(Data([1, 2, 3])).isEmpty)
    }

    // MARK: - Sự kiện inputs

    @Test("inputs: JSON ổn định, vòng kín; khoan dung: mục hỏng bị bỏ riêng, trùng giữ mục đầu, trần 16 mục")
    func inputsCoding() throws {
        let value = NodeInputs(items: [NodeInputItem(id: Self.zoom, width: 1280, height: 720, fps: 30)])
        let line = try #require(NodeCoding.encodeLine(value))
        print("TM9-JSON inputs " + line)
        #expect(line == "{\"items\":[{\"fps\":30,\"height\":720,\"id\":\"zoom-1\",\"width\":1280}]}")
        #expect(NodeCoding.decode(NodeInputs.self, from: line) == value)
        let messy =
            "{\"items\":[{\"id\":\"a/b\",\"width\":1,\"height\":1,\"fps\":30},{\"id\":\"\",\"width\":1,\"height\":1},"
            + "{\"id\":\"ok\",\"width\":640,\"height\":360,\"adjust\":7,\"later\":1},{\"id\":\"ok\",\"width\":2,"
            + "\"height\":2,\"fps\":30},{\"id\":\"big\",\"width\":9000,\"height\":1,\"fps\":30},3,{\"width\":1}],\"x\":1}"
        let decoded = try #require(NodeCoding.decode(NodeInputs.self, from: messy))
        #expect(decoded.items == [NodeInputItem(id: InputSourceID("ok"), width: 640, height: 360, fps: 30)])
        #expect(NodeCoding.decode(NodeInputs.self, from: "{}") == NodeInputs.none)
        let many = NodeInputs(
            items: (0..<30).map { NodeInputItem(id: InputSourceID("s\($0)"), width: 2, height: 2, fps: 30) })
        #expect(many.items.count == NodeInputs.maxItems)
        let adjust = SourceAdjust(brightness: 0.2)
        let withAdjust = NodeInputs(items: [
            NodeInputItem(id: Self.camera, width: 2, height: 2, fps: 15, adjust: adjust)
        ])
        let adjustLine = try #require(NodeCoding.encodeLine(withAdjust))
        #expect(NodeCoding.decode(NodeInputs.self, from: adjustLine) == withAdjust)
    }

    @Test("Cỡ nén: giữ tỉ lệ, không phóng to, vừa 1280×720, số chẵn; tốc độ bit Sân khấu cao hơn")
    func sizing() {
        #expect(NodeInputBudget.targetSize(width: 1920, height: 1080).map { [$0.width, $0.height] } == [1280, 720])
        #expect(NodeInputBudget.targetSize(width: 640, height: 480).map { [$0.width, $0.height] } == [640, 480])
        #expect(NodeInputBudget.targetSize(width: 1080, height: 1920).map { [$0.width, $0.height] } == [404, 720])
        #expect(NodeInputBudget.targetSize(width: 3001, height: 999).map { [$0.width, $0.height] } == [1280, 426])
        #expect(NodeInputBudget.targetSize(width: 1, height: 1).map { [$0.width, $0.height] } == [2, 2])
        #expect(NodeInputBudget.targetSize(width: 0, height: 10) == nil)
        #expect(NodeInputBudget.bitRate(for: InputSourceID("zoom-stage")) == 6_000_000)
        #expect(NodeInputBudget.bitRate(for: Self.camera) == 4_000_000)
    }

    // MARK: - Kế hoạch

    static func inputLayer(_ id: InputSourceID, _ frame: PixelRect, clip: PixelRect? = nil) -> RenderLayer {
        RenderLayer(
            kind: .zoom, contentID: UUID(hashing: "in:" + id.rawValue),
            items: [.input(InputRef(id: id), frame: frame, fit: .fill)], key: UUID(hashing: "k:" + id.rawValue),
            effects: clip.map { LayerEffects(clip: $0) })
    }

    @Test("Kế hoạch: theo diện tích thấy được (cắt theo khung vẽ, clip), tối đa 4, nguồn nhỏ nhất bị bỏ")
    func plannerBudget() {
        let sizes: [(String, Double)] = [("a", 100), ("b", 500), ("c", 300), ("d", 200), ("e", 400)]
        let layers = sizes.map { Self.inputLayer(InputSourceID($0.0), PixelRect(x: 0, y: 0, width: $0.1, height: 10)) }
        let plan = NodeInputPlanner.plan(scenes: [F.scene(1, layers)])
        #expect(plan.selected.map(\.rawValue) == ["b", "e", "c", "d"])
        #expect(plan.dropped.map(\.rawValue) == ["a"])
        // Ô tràn ngoài khung vẽ, clip nhỏ: tính phần thấy được; ô ẩn (độ mờ 0) không tính.
        let clipped = Self.inputLayer(
            InputSourceID("x"), PixelRect(x: 1800, y: 0, width: 400, height: 100),
            clip: PixelRect(x: 1850, y: 0, width: 10, height: 10))
        var hidden = Self.inputLayer(InputSourceID("h"), PixelRect(x: 0, y: 0, width: 100, height: 100))
        hidden.effects = LayerEffects(opacity: 0)
        let areas = NodeInputPlanner.areas(in: [F.scene(1, [clipped, hidden])])
        #expect(areas == [InputSourceID("x"): 100])
        // Cùng nguồn trên hai cảnh: lấy diện tích lớn nhất.
        let small = F.scene(1, [Self.inputLayer(Self.zoom, PixelRect(x: 0, y: 0, width: 10, height: 10))])
        let large = F.scene(1, [Self.inputLayer(Self.zoom, PixelRect(x: 0, y: 0, width: 20, height: 10))])
        #expect(NodeInputPlanner.areas(in: [small, large])[Self.zoom] == 200)
        #expect(NodeInputPlanner.plan(scenes: []).selected.isEmpty)
    }

    @Test("Kế hoạch ổn định: nguồn đang chọn giữ chỗ khi nguồn mới chỉ lớn hơn chút; hoà thì giữ thứ tự cũ")
    func plannerStable() {
        func scene(_ sizes: [(String, Double)]) -> RenderScene {
            F.scene(
                1, sizes.map { Self.inputLayer(InputSourceID($0.0), PixelRect(x: 0, y: 0, width: $0.1, height: 1)) })
        }
        let first = NodeInputPlanner.plan(scenes: [scene([("a", 100), ("b", 100)])], budget: 1)
        #expect(first.selected.map(\.rawValue) == ["a"])
        let close = NodeInputPlanner.plan(
            scenes: [scene([("a", 100), ("b", 105)])], previous: first.selected, budget: 1)
        #expect(close.selected.map(\.rawValue) == ["a"])
        let clear = NodeInputPlanner.plan(
            scenes: [scene([("a", 100), ("b", 150)])], previous: first.selected, budget: 1)
        #expect(clear.selected.map(\.rawValue) == ["b"])
        let tie = NodeInputPlanner.plan(scenes: [scene([("a", 50), ("b", 50)])], previous: [InputSourceID("b")])
        #expect(tie.selected.map(\.rawValue) == ["b", "a"])
        // Lặp lại cùng đầu vào: cùng kết quả (tất định).
        for _ in 0..<5 {
            #expect(
                NodeInputPlanner.plan(scenes: [scene([("c", 7), ("a", 7), ("b", 7)])]).selected.map(\.rawValue)
                    == ["a", "b", "c"])
        }
    }

    // MARK: - Hàng chờ

    @Test("Hàng chờ: mới mở chờ khung khoá; nhịp chỉ khi rỗng; cấu hình mới nhất thay cấu hình cũ")
    func backlogBasics() throws {
        var backlog = NodeInputBacklog()
        let step6 = backlog.push(Self.frameRecord(1), now: 0)
        #expect(step6 == .dropped)
        #expect(backlog.droppedFrames == 1)
        let config = try #require(NodeInputRecord.config(Self.config, pts: 0))
        let step7 = backlog.push(config, now: 0)
        #expect(step7 == .queued)
        let step8 = backlog.push(config, now: 0)
        #expect(step8 == .queued)
        #expect(backlog.count == 1)
        let step9 = backlog.push(.heartbeat(pts: 1), now: 0)
        #expect(step9 == .dropped)
        let step10 = backlog.push(Self.frameRecord(2, key: true), now: 0)
        #expect(step10 == .queued)
        let step11 = backlog.push(Self.frameRecord(3), now: 0)
        #expect(step11 == .queued)
        #expect(backlog.count == 3)
        var parser = NodeInputRecordParser()
        var popped: [NodeInputRecord] = []
        while let data = backlog.pop() {
            popped += parser.feed(data)
        }
        #expect(popped.map(\.pts) == [0, 2, 3])
        #expect(backlog.bytes == 0)
        let step12 = backlog.push(.heartbeat(pts: 4), now: 0)
        #expect(step12 == .queued)
    }

    @Test("Hàng chờ: quá 2 MB hay quá 1 giây thì bỏ tới khung khoá kế, giữ cấu hình, xin khung khoá")
    func backlogOverflow() throws {
        var backlog = NodeInputBacklog()
        let config = try #require(NodeInputRecord.config(Self.config, pts: 0))
        _ = backlog.push(config, now: 0)
        _ = backlog.push(Self.frameRecord(1, key: true, size: 1_000), now: 0)
        var decision = NodeInputBacklog.Decision.queued
        var pts: UInt64 = 2
        while decision == .queued {
            decision = backlog.push(Self.frameRecord(pts, size: 300_000), now: 0)
            pts += 1
        }
        #expect(decision == .overflowRequestKeyFrame)
        #expect(backlog.count == 1)
        #expect(backlog.waitingForKeyFrame)
        let step13 = backlog.push(Self.frameRecord(100), now: 0)
        #expect(step13 == .dropped)
        let step14 = backlog.push(Self.frameRecord(101, key: true), now: 0)
        #expect(step14 == .queued)
        // Theo tuổi: một khung cũ hơn 1 giây.
        var aged = NodeInputBacklog()
        _ = aged.push(Self.frameRecord(1, key: true), now: 10)
        let step15 = aged.push(Self.frameRecord(2), now: 10.5)
        #expect(step15 == .queued)
        #expect(aged.age(now: 10.5) == 0.5)
        let step16 = aged.push(Self.frameRecord(3), now: 11.2)
        #expect(step16 == .overflowRequestKeyFrame)
        #expect(aged.isEmpty)
        // Khung khoá mới tới đúng lúc tràn: giữ nó, không phải chờ thêm.
        var keyOverflow = NodeInputBacklog()
        _ = keyOverflow.push(Self.frameRecord(1, key: true), now: 0)
        let step17 = keyOverflow.push(Self.frameRecord(2, key: true), now: 5)
        #expect(step17 == .overflowRequestKeyFrame)
        #expect(keyOverflow.count == 1)
        #expect(!keyOverflow.waitingForKeyFrame)
    }

    @Test("Hàng chờ đa luồng: next chờ tới khi có dữ liệu; đóng thì nil; tràn thì gọi xin khung khoá")
    func outbox() async throws {
        let seconds = FakeSeconds()
        let requests = KeyFrameRequests()
        let outbox = NodeInputOutbox(clock: { seconds.now }, onKeyFrameRequest: { requests.add(Self.zoom) })
        let waiting = Task { await outbox.next() }
        try await Task.sleep(nanoseconds: 20_000_000)
        outbox.push(Self.frameRecord(1, key: true))
        let first = try #require(await waiting.value)
        var parser = NodeInputRecordParser()
        let step18 = parser.feed(first)
        #expect(step18.map(\.pts) == [1])
        outbox.push(Self.frameRecord(2))
        seconds.advance(2)
        #expect(outbox.push(Self.frameRecord(3)) == .overflowRequestKeyFrame)
        #expect(requests.all == [Self.zoom])
        let pending = Task { await outbox.next() }
        try await Task.sleep(nanoseconds: 20_000_000)
        outbox.close()
        #expect(await pending.value == nil)
        #expect(outbox.push(Self.frameRecord(4, key: true)) == .dropped)
        #expect(await outbox.next() == nil)
    }

    // MARK: - Phát tới máy con

    @Test("Phát: nguồn không chuyển tiếp 404; mở thì nhận cấu hình rồi xin khung khoá; mở lại đóng kết nối cũ")
    func fanout() async throws {
        let seconds = FakeSeconds()
        let requests = KeyFrameRequests()
        let fanout = NodeInputFanout(clock: { seconds.now }, onKeyFrameRequest: { requests.add($0) })
        guard case .notRelayed = await fanout.open(Self.zoom, for: F.nodeA) else {
            Issue.record("phải là notRelayed")
            return
        }
        fanout.setAvailable([Self.zoom])
        let config = try #require(NodeInputRecord.config(Self.config, pts: 0))
        fanout.publish(config, source: Self.zoom)
        guard case .stream(let first) = await fanout.open(Self.zoom, for: F.nodeA) else {
            Issue.record("phải mở được")
            return
        }
        #expect(requests.all == [Self.zoom])
        fanout.publish(Self.frameRecord(1, key: true), source: Self.zoom)
        fanout.publish(Self.frameRecord(1, key: true), source: Self.camera)
        var parser = NodeInputRecordParser()
        var got: [NodeInputRecord] = []
        for _ in 0..<2 {
            got += parser.feed(try #require(await first.next()))
        }
        #expect(got.map(\.type) == [.config, .frame])
        #expect(fanout.subscriberCount(Self.zoom) == 1)
        guard case .stream(let second) = await fanout.open(Self.zoom, for: F.nodeA) else {
            Issue.record("mở lại được")
            return
        }
        #expect(first.isClosed)
        #expect(!second.isClosed)
        #expect(fanout.sourceCounts() == [F.nodeA: 1])
        fanout.setAvailable([])
        #expect(second.isClosed)
        #expect(fanout.subscriberCount(Self.zoom) == 0)
    }

    @Test("Phát: quá 32 kết nối thì 503 kèm Retry-After; máy con chậm không làm chậm máy khác")
    func fanoutBudgetAndSlowNode() async throws {
        let seconds = FakeSeconds()
        let fanout = NodeInputFanout(clock: { seconds.now }, onKeyFrameRequest: { _ in })
        let sources = (0..<4).map { InputSourceID("s\($0)") }
        fanout.setAvailable(Set(sources))
        var opened: [NodeInputOutbox] = []
        for node in 0..<8 {
            for source in sources {
                if case .stream(let outbox) = await fanout.open(source, for: F.node(node)) {
                    opened.append(outbox)
                }
            }
        }
        #expect(opened.count == NodeInputFanout.maxConnections)
        guard case .busy(let retry) = await fanout.open(sources[0], for: F.node(99)) else {
            Issue.record("phải bận")
            return
        }
        #expect(retry == 5)
        // Một kết nối đóng thì có chỗ.
        opened[0].close()
        guard case .stream = await fanout.open(sources[0], for: F.node(99)) else {
            Issue.record("phải có chỗ")
            return
        }
        // Máy con chậm (không đọc) bị bỏ khung; máy đọc đều nhận đủ.
        let fresh = NodeInputFanout(clock: { seconds.now }, onKeyFrameRequest: { _ in })
        fresh.setAvailable([Self.zoom])
        guard case .stream(let slow) = await fresh.open(Self.zoom, for: F.nodeA),
            case .stream(let fast) = await fresh.open(Self.zoom, for: F.nodeB)
        else {
            Issue.record("phải mở được")
            return
        }
        var received = 0
        for index in 0..<90 {
            fresh.publish(Self.frameRecord(UInt64(index), key: index % 30 == 0, size: 1_000), source: Self.zoom)
            seconds.advance(1.0 / 30)
            if await fast.next() != nil {
                received += 1
            }
        }
        #expect(received == 90)
        #expect(slow.droppedFrames > 0)
        #expect(fast.droppedFrames == 0)
    }

    // MARK: - Máy con: mở, đóng trễ

    @Test("Đăng ký: mở khi có trong cảnh và trong inputs; hết dùng thì đóng sau 5 giây; quay lại trước hạn thì giữ")
    func subscriptions() {
        var subs = NodeInputSubscriptions()
        let both: Set<InputSourceID> = [Self.zoom, Self.camera]
        var changes = subs.update(wanted: both, available: [Self.zoom], now: 0)
        #expect(changes == .init(open: [Self.zoom]))
        changes = subs.update(wanted: both, available: both, now: 1)
        #expect(changes == .init(open: [Self.camera]))
        changes = subs.update(wanted: [Self.camera], available: both, now: 2)
        #expect(changes.isEmpty)
        #expect(subs.nextDeadline == 7)
        let step19 = subs.update(wanted: [Self.camera], available: both, now: 6.9)
        #expect(step19.isEmpty)
        // Quay lại trước hạn: giữ, không mở lại.
        let step20 = subs.update(wanted: both, available: both, now: 6.95)
        #expect(step20.isEmpty)
        #expect(subs.nextDeadline == nil)
        _ = subs.update(wanted: [Self.camera], available: both, now: 10)
        changes = subs.update(wanted: [Self.camera], available: both, now: 15)
        #expect(changes == .init(close: [Self.zoom]))
        // Máy chủ thôi chuyển tiếp: đóng ngay.
        changes = subs.update(wanted: [Self.camera], available: [], now: 16)
        #expect(changes == .init(close: [Self.camera]))
        _ = subs.update(wanted: both, available: both, now: 20)
        let step21 = subs.closeAll()
        #expect(step21 == [Self.camera, Self.zoom])
        #expect(subs.openSources.isEmpty)
    }

    @Test("Câu cảnh báo chuyển tiếp: có số nguồn, xưng Hệ thống")
    func warningText() {
        #expect(
            NodeHostText.inputBudgetWarning(dropped: 1)
                == "Quá 4 nguồn hình gửi máy con, 1 nguồn nhỏ nhất giữ hình cũ trên máy con.")
        #expect(NodeHostText.inputEncoderWarning.hasPrefix("Hệ thống"))
    }

    @Test("Nhịp chuyển tiếp: rớt khung thì 15; năm giây liền không rớt thì về 30")
    func governor() {
        var governor = NodeInputRateGovernor()
        let step22 = governor.record(droppedFrames: 0)
        #expect(step22 == 30)
        let step23 = governor.record(droppedFrames: 2)
        #expect(step23 == 15)
        for _ in 0..<4 {
            let step24 = governor.record(droppedFrames: 0)
            #expect(step24 == 15)
        }
        let step25 = governor.record(droppedFrames: 1)
        #expect(step25 == 15)
        for _ in 0..<4 {
            governor.record(droppedFrames: 0)
        }
        let step26 = governor.record(droppedFrames: 0)
        #expect(step26 == 30)
    }

    @Test("Sức khoẻ luồng: ba khung giải nén lỗi liền, hay im quá 10 giây, thì đóng")
    func streamHealth() {
        var health = NodeInputStreamHealth(now: 0)
        let step27 = health.decoded(ok: false)
        #expect(!step27)
        let step28 = health.decoded(ok: false)
        #expect(!step28)
        let step29 = health.decoded(ok: true)
        #expect(!step29)
        let step30 = health.decoded(ok: false)
        #expect(!step30)
        let step31 = health.decoded(ok: false)
        #expect(!step31)
        let step32 = health.decoded(ok: false)
        #expect(step32)
        #expect(!health.isSilent(now: 10))
        #expect(health.isSilent(now: 10.1))
        health.heard(now: 9)
        #expect(!health.isSilent(now: 15))
    }

    // MARK: - Máy chủ: hub, đường

    func makeHub() -> NodeHub {
        let clock = FakeNodeClock()
        return NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
    }

    static let sample = NodeInputs(items: [NodeInputItem(id: zoom, width: 1280, height: 720, fps: 30)])

    @Test("Hub: chưa đặt thì lời chào như cũ; đặt thì mọi máy con nhận, trùng không phát; nối mới nhận trước manifest")
    func hub() async throws {
        let hub = makeHub()
        await hub.publish(F.publication(3, stage: 1), now: F.t0)
        let a = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .stage]), lastEventID: nil,
                resumeEpoch: nil, now: F.t0))
        #expect(
            await hub.takePending(a).map(\.event) == [NodeEventName.hello, NodeEventName.assign, NodeEventName.scene])
        #expect(await hub.connectedTargets == [.stage])
        await hub.setInputs(Self.sample)
        await hub.setInputs(Self.sample)
        let sent = await hub.takePending(a)
        #expect(sent.map(\.event) == [NodeEventName.inputs])
        #expect(NodeCoding.decode(NodeInputs.self, from: sent[0].data) == Self.sample)
        await hub.setManifest(MediaManifest(version: 1, items: []))
        let b = try #require(
            await hub.subscribe(
                nodeID: F.nodeB, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
                resumeEpoch: nil, now: F.t0))
        #expect(
            await hub.takePending(b).map(\.event) == [
                NodeEventName.hello, NodeEventName.assign, NodeEventName.scene, NodeEventName.inputs,
                NodeEventName.manifest,
            ])
        #expect(await hub.connectedTargets == [.stage, .program])
        #expect(await hub.publishedScenes(for: [.program]).map(\.revision) == [3])
        await hub.unsubscribe(a)
        #expect(await hub.connectedTargets == [.program])
    }

    @Test("Đường /node/input/<id>: cần mã thiết bị; mã hỏng 400; sai phương thức 405; thừa đoạn 404")
    func route() async throws {
        let tests = NodeRouterTests()
        let router = tests.makeRouter()
        let token = await tests.pair(router)
        let peer = NodePeer(address: "192.168.1.50", isLocal: true)
        let ok = await router.respond(
            to: tests.request("GET", "/node/input/zoom-1", token: token), from: peer, now: F.t0)
        #expect(ok == .input(nodeID: F.nodeA, source: Self.zoom))
        let encoded = await router.respond(
            to: tests.request("GET", "/node/input/camera%20a", token: token), from: peer, now: F.t0)
        #expect(encoded == .input(nodeID: F.nodeA, source: InputSourceID("camera a")))
        let noToken = await router.respond(to: tests.request("GET", "/node/input/zoom-1"), from: peer, now: F.t0)
        #expect(noToken.status == 401)
        for bad in ["/node/input/a%2Fb", "/node/input/%2E%2E", "/node/input/a%00"] {
            let reply = await router.respond(to: tests.request("GET", bad, token: token), from: peer, now: F.t0)
            #expect(reply.status == 400, "\(bad)")
            #expect(tests.text(reply) == "{\"error\":\"input-id\"}")
        }
        let post = await router.respond(
            to: tests.request("POST", "/node/input/zoom-1", token: token), from: peer, now: F.t0)
        #expect(post.status == 405)
        let deep = await router.respond(
            to: tests.request("GET", "/node/input/a/b", token: token), from: peer, now: F.t0)
        #expect(deep.status == 404)
        // GET /node/scene trả kèm danh sách nguồn (máy con nhận resync).
        await router.hub.setInputs(Self.sample)
        let scene = await router.respond(to: tests.request("GET", "/node/scene", token: token), from: peer, now: F.t0)
        #expect(NodeCoding.decode(NodeSceneSnapshot.self, from: tests.text(scene))?.inputs == Self.sample)
        let plain = try #require(NodeCoding.encodeLine(NodeSceneSnapshot(epoch: F.epochA, scenes: [])))
        #expect(!plain.contains("inputs"))
    }

    @Test("Kết nối: không có bộ nén 404; bận 503 kèm Retry-After; mở thì 200 rồi bản ghi tới khi hàng đóng")
    func connection() async throws {
        let none = SentBytes()
        let missing = await NodeConnection.serveInput(
            Self.zoom, nodeID: F.nodeA, inputs: nil, send: { await none.send($0) })
        #expect(missing == .input(status: 404, bytes: 0))
        #expect(await none.text.hasPrefix("HTTP/1.1 404"))
        #expect(await none.text.contains("not-relayed"))

        let seconds = FakeSeconds()
        let fanout = NodeInputFanout(clock: { seconds.now }, onKeyFrameRequest: { _ in })
        fanout.setAvailable([Self.zoom])
        let sent = SentBytes()
        let serving = Task {
            await NodeConnection.serveInput(Self.zoom, nodeID: F.nodeA, inputs: fanout, send: { await sent.send($0) })
        }
        while fanout.subscriberCount(Self.zoom) == 0 {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        fanout.publish(Self.frameRecord(7, key: true), source: Self.zoom)
        while await sent.sends < 2 {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        fanout.setAvailable([])
        let outcome = await serving.value
        let text = await sent.text
        #expect(text.hasPrefix("HTTP/1.1 200"))
        #expect(text.contains("Content-Type: application/x-trinhchieu-input"))
        #expect(!text.lowercased().contains("content-length"))
        var parser = NodeInputRecordParser()
        let step33 = parser.feed(await sent.body)
        #expect(step33.map(\.pts) == [7])
        #expect(outcome == .input(status: 200, bytes: NodeInputRecord.headerSize + 10))

        // Máy con đi giữa chừng: hàng đóng, không còn ai nghe.
        fanout.setAvailable([Self.zoom])
        let gone = SentBytes(failAfter: 1)
        let leaving = Task {
            await NodeConnection.serveInput(Self.zoom, nodeID: F.nodeB, inputs: fanout, send: { await gone.send($0) })
        }
        while fanout.subscriberCount(Self.zoom) == 0 {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        fanout.publish(Self.frameRecord(8, key: true), source: Self.zoom)
        _ = await leaving.value
        #expect(fanout.subscriberCount(Self.zoom) == 0)

        // Quá ngân sách.
        let busy = SentBytes()
        let full = BusyServing()
        let reply = await NodeConnection.serveInput(
            Self.zoom, nodeID: F.nodeA, inputs: full, send: { await busy.send($0) })
        #expect(reply == .input(status: 503, bytes: 0))
        #expect(await busy.text.contains("Retry-After: 5"))
    }

    // MARK: - Máy con: NodeClient

    @Test("NodeClient: inputs thành việc; khối dồn chỉ gói cuối; tin hỏng đếm; thu hồi, máy chủ mở lại thì rỗng")
    func client() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        let one = harness.send(.streamBytes(stream, H.sse([(3, "inputs", H.json(Self.sample))])))
        #expect(one.inputs == [Self.sample])
        let block = harness.send(
            .streamBytes(stream, H.sse([(4, "inputs", H.json(NodeInputs.none)), (5, "inputs", H.json(Self.sample))])))
        #expect(block.inputs == [Self.sample])
        let before = harness.client.ignoredEvents
        harness.send(.streamBytes(stream, H.sse([(6, "inputs", "[]")])))
        #expect(harness.client.ignoredEvents == before + 1)
        let restarted = harness.send(.streamBytes(stream, H.sse([(1, "hello", H.helloJSON(epoch: F.epochB))])))
        #expect(restarted.inputs == [NodeInputs.none])
        harness.send(.streamBytes(stream, H.sse([(2, "inputs", H.json(Self.sample))])))
        let revoked = harness.send(.streamBytes(stream, H.sse([(3, "revoked", "{}")])))
        #expect(revoked.inputs == [NodeInputs.none])
        // resync: lấy lại từ GET /node/scene; khoá hỏng thì thôi.
        var other = ClientHarness()
        let otherStream = other.online()
        let asked = other.send(.streamBytes(otherStream, H.sse([(3, "resync", #"{"state":1}"#)])))
        let request = try #require(asked.requests.first { $0.path == "/node/scene" })
        let body = H.json(NodeSceneSnapshot(epoch: F.epochA, scenes: [], inputs: Self.sample))
        #expect(other.send(.response(request.id, status: 200, headers: [:], body: body)).inputs == [Self.sample])
    }

    @Test("Máy con bản cũ bỏ qua sự kiện lạ; báo cáo không còn kể nguồn đang nhận hình là thiếu")
    func oldNodeAndReport() {
        var harness = ClientHarness()
        let stream = harness.online()
        let before = harness.client.ignoredEvents
        let effects = harness.send(.streamBytes(stream, H.sse([(3, "inputsV2", H.json(Self.sample))])))
        #expect(effects.inputs.isEmpty)
        #expect(harness.client.ignoredEvents == before + 1)
        #expect(harness.client.phase == .online)
        let scene = F.scene(5, [F.inputLayer(Self.zoom), F.inputLayer(Self.camera)])
        harness.send(.streamBytes(stream, H.sse([(4, "scene", F.json(scene))])))
        #expect(harness.client.gate.sceneInputs == [Self.camera, Self.zoom])
        #expect(harness.client.gate.unsupportedInputs == [Self.camera, Self.zoom])
        harness.send(.inputsReceiving([Self.zoom]))
        #expect(harness.client.gate.unsupportedInputs == [Self.camera])
        #expect(harness.client.gate.sceneInputs == [Self.camera, Self.zoom])
        let report = harness.client.gate.makeReport(nodeID: F.nodeA, app: F.app, displays: [])
        #expect(report.unsupportedInputs == [Self.camera])
    }
}

/// Bên phục vụ luôn bận.
struct BusyServing: NodeInputServing {
    func open(_ source: InputSourceID, for nodeID: NodeID) async -> NodeInputOpenResult {
        .busy(retryAfter: 5)
    }
}

extension [NodeClientEffect] {
    var inputs: [NodeInputs] {
        compactMap {
            if case .inputs(let value) = $0 {
                return value
            }
            return nil
        }
    }
}
