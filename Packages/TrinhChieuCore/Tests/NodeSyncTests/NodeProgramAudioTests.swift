import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.15: tiếng chương trình trên máy con")
struct NodeProgramAudioTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness
    private typealias R = NodeProgramAudioRecord

    let clock = FakeNodeClock()

    func makeHub() -> NodeHub {
        let clock = clock
        return NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
    }

    func subscribe(_ hub: NodeHub, _ nodeID: NodeID) async throws -> NodeHub.Subscription {
        try #require(
            await hub.subscribe(
                nodeID: nodeID, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
                resumeEpoch: nil, now: F.t0))
    }

    static func frame(_ index: Int64, pts: UInt64, bytes: Int = 40) throws -> NodeInputRecord {
        try #require(
            R.frame(NodeProgramAudioFrame(sampleIndex: index, pts: pts, packet: Data(repeating: 7, count: bytes))))
    }

    static func configRecord(_ config: NodeProgramAudioConfig = NodeProgramAudioConfig()) throws -> NodeInputRecord {
        try #require(R.config(config, pts: 0))
    }

    static func packets(_ data: [Data]) -> [NodeProgramAudioPacket] {
        var parser = R.makeParser()
        return data.flatMap { parser.feed($0) }.compactMap(R.decode)
    }

    /// Đồng hồ máy con đã đo đủ, lệch `offset` giây.
    static func estimator(offset: Double, samples: Int = 8) -> ClockEstimator {
        var clock = ClockEstimator()
        for index in 0..<samples {
            let t1 = 100 + Double(index)
            let master = Date(timeIntervalSince1970: t1 + 0.001 + offset)
            clock.add(ClockSample(t1: t1, t2: master, t3: master, t4: t1 + 0.002))
        }
        return clock
    }

    // MARK: - Mã hoá

    @Test("NodeProgramAudio: JSON ổn định, vòng kín, đọc khoan dung; độ trễ phát kẹp 80 đến 3000 ms")
    func coding() throws {
        let line = try #require(NodeCoding.encodeLine(NodeProgramAudio(on: true)))
        #expect(
            line
                == "{\"bitrate\":256000,\"channels\":2,\"codec\":\"aac\",\"delayMs\":200,\"on\":true,\"sampleRate\":48000}"
        )
        #expect(NodeCoding.decode(NodeProgramAudio.self, from: line) == NodeProgramAudio(on: true))
        #expect(NodeCoding.decode(NodeProgramAudio.self, from: "{}") == .off)
        #expect(
            NodeCoding.decode(NodeProgramAudio.self, from: "{\"on\":\"x\",\"codec\":3,\"delayMs\":\"y\",\"later\":1}")
                == .off)
        #expect(NodeCoding.decode(NodeProgramAudio.self, from: "[]") == nil)
        #expect(NodeProgramAudio(on: true).playbackDelay == 0.2)
        #expect(NodeProgramAudio(on: true, delayMs: -5).playbackDelay == 0.08)
        #expect(NodeProgramAudio(on: true, delayMs: .max).playbackDelay == 3)
        #expect(!NodeProgramAudio(on: true, codec: "opus").isPlayable)
    }

    @Test("audioSource: máy chủ cũ với máy con mới, máy chủ mới với máy con cũ; giá trị lạ là tắt")
    func audioSource() throws {
        func decode(_ json: String) -> NodeAudioSource? {
            NodeCoding.decode(NodeOptions.self, from: json)?.audioSource
        }
        // Máy chủ cũ chỉ có `audio`.
        #expect(decode("{\"audio\":true}") == .local)
        #expect(decode("{\"audio\":false}") == .off)
        #expect(decode("{\"audio\":true,\"audioSource\":null}") == .local)
        #expect(decode("{\"audio\":false,\"audioSource\":\"program\"}") == .program)
        #expect(decode("{\"audio\":false,\"audioSource\":\"local\"}") == .local)
        #expect(decode("{\"audio\":true,\"audioSource\":\"surround\"}") == .off)
        #expect(decode("{\"audio\":true,\"audioSource\":7}") == .off)
        // Máy con cũ chỉ đọc `audio`: im khi máy chủ đặt tiếng chương trình.
        let program = try #require(NodeCoding.encodeLine(NodeOptions(audioSource: .program)))
        #expect(program == "{\"audio\":false,\"audioSource\":\"program\",\"onMasterExit\":\"hold\"}")
        #expect(NodeCoding.encodeLine(NodeOptions(audioSource: .local)) == "{\"audio\":true,\"onMasterExit\":\"hold\"}")
        for source in NodeAudioSource.allCases {
            let line = try #require(NodeCoding.encodeLine(NodeOptions(audioSource: source, onMasterExit: .black)))
            #expect(
                NodeCoding.decode(NodeOptions.self, from: line)
                    == NodeOptions(audioSource: source, onMasterExit: .black))
        }
        // Nhận tiếng chương trình thì không tự phát nhạc nền.
        let state = NodeAudioTests.sample().state
        #expect(NodeAudioSync.shouldPlay(options: NodeOptions(audioSource: .local), state: state))
        #expect(!NodeAudioSync.shouldPlay(options: NodeOptions(audioSource: .program), state: state))
    }

    @Test("Báo cáo: programAudio vòng kín; vắng thì không có khoá; hỏng không làm hỏng báo cáo")
    func report() throws {
        let plain = NodeReport(nodeID: F.nodeA, app: F.app)
        #expect(NodeCoding.encodeLine(plain)?.contains("programAudio") == false)
        var report = plain
        report.programAudio = NodeProgramAudioReport(state: .playing, bufferMs: 150, underruns: 2)
        let line = try #require(NodeCoding.encodeLine(report))
        #expect(line.contains("\"programAudio\":{\"bufferMs\":150,\"state\":\"playing\",\"underruns\":2}"))
        #expect(NodeCoding.decode(NodeReport.self, from: line) == report)
        let odd = line.replacingOccurrences(of: "\"playing\"", with: "\"dancing\"")
        #expect(NodeCoding.decode(NodeReport.self, from: odd) == plain)
    }

    // MARK: - Bản ghi

    @Test("Bản ghi tiếng: vòng kín khi cắt byte ở mọi vị trí; loại lạ bị bỏ; thân quá 64 KB là hỏng")
    func records() throws {
        let config = NodeProgramAudioConfig(codecDelaySamples: 1024)
        var data = Data()
        let unknown = NodeInputRecord(rawType: 9, pts: 1, payload: Data([1, 2, 3]))
        let records = [
            try Self.configRecord(config), try Self.frame(1024, pts: 1_800_000_000_021), unknown, R.gap(pts: 5),
            R.heartbeat(pts: 6),
        ]
        for record in records {
            data.append(try #require(NodeInputRecordWriter.encode(record)))
        }
        let expected: [NodeProgramAudioPacket] = [
            .config(config),
            .frame(
                NodeProgramAudioFrame(
                    sampleIndex: 1024, pts: 1_800_000_000_021, packet: Data(repeating: 7, count: 40))),
            .gap, .heartbeat,
        ]
        for cut in 0...data.count {
            var parser = R.makeParser()
            let read = parser.feed(data.prefix(cut)) + parser.feed(data.dropFirst(cut))
            #expect(read.compactMap(R.decode) == expected, "cắt ở \(cut)")
        }
        // Bộ đọc của Nguồn vào (TM.9) vẫn coi `4` là loại lạ.
        var video = NodeInputRecordParser()
        #expect(video.feed(data).map(\.rawType) == [1, 2, 3])
        #expect(video.skippedRecords == 2)
        var broken = R.makeParser()
        let big = NodeInputRecord(rawType: 2, pts: 0, payload: Data(count: R.maxPayload + 1))
        #expect(broken.feed(try #require(NodeInputRecordWriter.encode(big))).isEmpty)
        #expect(broken.isBroken)
    }

    @Test("Thân hỏng: cấu hình cụt mọi độ dài, thừa byte, phiên bản lạ, số ngoài khoảng; khung cụt hay số mẫu quá lớn")
    func brokenBodies() throws {
        let payload = try #require(NodeProgramAudioConfig().encoded())
        #expect(NodeProgramAudioConfig(payload: payload) == NodeProgramAudioConfig())
        for count in 0..<payload.count {
            #expect(NodeProgramAudioConfig(payload: payload.prefix(count)) == nil)
        }
        #expect(NodeProgramAudioConfig(payload: payload + [0]) == nil)
        for (index, value) in [(0, UInt8(2)), (1, 0xFF), (5, 0), (5, 9)] {
            var bad = payload
            bad[index] = value
            #expect(NodeProgramAudioConfig(payload: bad) == nil, "byte \(index)")
        }
        #expect(NodeProgramAudioConfig(sampleRate: 0).encoded() == nil)
        #expect(NodeProgramAudioConfig(specificConfig: Data()).encoded() == nil)
        #expect(R.decode(NodeInputRecord(rawType: 2, pts: 0, payload: Data(count: 8))) == nil)
        #expect(R.decode(NodeInputRecord(rawType: 2, pts: 0, payload: Data(repeating: 0xFF, count: 20))) == nil)
        #expect(R.frame(NodeProgramAudioFrame(sampleIndex: -1, pts: 0, packet: Data([1]))) == nil)
        #expect(R.frame(NodeProgramAudioFrame(sampleIndex: 0, pts: 0, packet: Data())) == nil)
    }

    // MARK: - Hàng chờ, phát

    @Test("Hàng chờ: quá 1,5 giây tiếng hay 256 KB thì bỏ sạch, chèn đứt quãng, giữ cấu hình và khung mới nhất")
    func backlogOverflow() throws {
        var backlog = NodeProgramAudioBacklog()
        backlog.push(try Self.configRecord())
        for index in 0..<71 {
            backlog.push(try Self.frame(Int64(index) * 1024, pts: UInt64(index) * 21))
        }
        #expect(backlog.droppedFrames == 0)
        #expect(backlog.count == 72)
        backlog.push(try Self.frame(72 * 1024, pts: 1501))
        #expect(backlog.droppedFrames == 71)
        var data: [Data] = []
        while let next = backlog.pop() {
            data.append(next)
        }
        #expect(backlog.bytes == 0)
        let packets = Self.packets(data)
        #expect(packets.count == 3)
        #expect(packets.first == .config(NodeProgramAudioConfig()))
        #expect(packets.dropFirst().first == .gap)
        guard case .frame(let last)? = packets.last else {
            Issue.record("thiếu khung cuối")
            return
        }
        #expect(last.sampleIndex == 72 * 1024)

        var heavy = NodeProgramAudioBacklog()
        for index in 0..<5 {
            heavy.push(try Self.frame(Int64(index) * 1024, pts: UInt64(index), bytes: 60_000))
        }
        #expect(heavy.droppedFrames == 4)
        #expect(heavy.count == 2)
        #expect(heavy.bytes <= NodeProgramAudioBacklog.maxBytes)
    }

    @Test("Hàng chờ: nhịp chỉ vào khi rỗng; đứt quãng và cấu hình mới bỏ khung cũ")
    func backlogMarkers() throws {
        var backlog = NodeProgramAudioBacklog()
        backlog.push(R.heartbeat(pts: 1))
        backlog.push(R.heartbeat(pts: 2))
        #expect(backlog.count == 1)
        backlog.push(try Self.frame(0, pts: 3))
        backlog.push(R.gap(pts: 4))
        #expect(backlog.count == 1)
        backlog.push(try Self.frame(1024, pts: 5))
        backlog.push(try Self.configRecord())
        #expect(backlog.count == 1)
        #expect(backlog.droppedFrames == 2)
    }

    @Test("Bộ phát: 404 khi chưa chạy; kết nối mới nhận cấu hình ngay và thay kết nối cũ; quá trần 503; dừng thì đóng")
    func fanout() async throws {
        let fanout = NodeProgramAudioFanout()
        guard case .notRunning = await fanout.open(for: F.nodeA) else {
            Issue.record("phải là notRunning")
            return
        }
        fanout.setRunning(true)
        fanout.publish(try Self.configRecord())
        let first = try #require(await Self.stream(fanout, F.nodeA))
        #expect(Self.packets(first.takePending()) == [.config(NodeProgramAudioConfig())])
        fanout.publish(try Self.frame(0, pts: 1))
        #expect(first.takePending().count == 1)
        let second = try #require(await Self.stream(fanout, F.nodeA))
        #expect(first.isClosed)
        #expect(!second.isClosed)
        #expect(fanout.subscribers == [F.nodeA])
        // Kết nối cũ chưa đóng xong ở tầng mạng vẫn chiếm chỗ.
        guard case .busy(let retry) = await fanout.open(for: F.nodeA) else {
            Issue.record("phải là busy")
            return
        }
        #expect(retry == NodeProgramAudioFanout.busyRetryAfter)
        #expect(!second.isClosed)
        first.finish()
        let third = try #require(await Self.stream(fanout, F.nodeA))
        #expect(second.isClosed)
        second.finish()
        // Trần cả hệ thống.
        for index in 1..<NodeProgramAudioFanout.maxConnections {
            _ = try #require(await Self.stream(fanout, F.node(index)))
        }
        guard case .busy = await fanout.open(for: F.node(99)) else {
            Issue.record("phải là busy khi đủ 16 kết nối")
            return
        }
        fanout.close(for: F.node(1))
        #expect(fanout.subscribers.count == NodeProgramAudioFanout.maxConnections - 1)
        fanout.setRunning(false)
        #expect(third.isClosed)
        #expect(await third.next() == nil)
        #expect(fanout.subscribers.isEmpty)
    }

    static func stream(_ fanout: NodeProgramAudioFanout, _ nodeID: NodeID) async -> NodeProgramAudioOutbox? {
        if case .stream(let outbox) = await fanout.open(for: nodeID) {
            return outbox
        }
        return nil
    }

    // MARK: - Hub, đường

    @Test("Hub: setOptions riêng chỉ gửi đúng máy; mặc định chung không đè bản riêng; bỏ bản riêng thì về chung")
    func hubOptions() async throws {
        let hub = makeHub()
        let a = try await subscribe(hub, F.nodeA)
        let b = try await subscribe(hub, F.nodeB)
        await hub.setOptions(NodeOptions(audioSource: .local))
        #expect(await hub.takePending(a).map(\.event).last == NodeEventName.config)
        #expect(await hub.takePending(b).map(\.event).last == NodeEventName.config)
        await hub.setOptions(NodeOptions(audioSource: .program), for: F.nodeA)
        await hub.setOptions(NodeOptions(audioSource: .program), for: F.nodeA)
        let sent = await hub.takePending(a)
        #expect(sent.map(\.event) == [NodeEventName.config])
        #expect(NodeCoding.decode(NodeOptions.self, from: sent[0].data)?.audioSource == .program)
        #expect(await hub.takePending(b).isEmpty)
        #expect(await hub.programAudioNodes == [F.nodeA])
        await hub.setOptions(NodeOptions(audioSource: .off))
        #expect(await hub.takePending(a).isEmpty)
        #expect(await hub.takePending(b).count == 1)
        // Lời chào dùng bản của máy đó.
        let again = try await subscribe(hub, F.nodeA)
        let config = try #require(await hub.takePending(again).first { $0.event == NodeEventName.config })
        #expect(NodeCoding.decode(NodeOptions.self, from: config.data)?.audioSource == .program)
        await hub.setOptions(nil, for: F.nodeA)
        #expect(await hub.currentOptions(for: F.nodeA)?.audioSource == .off)
        #expect(await hub.takePending(again).count == 1)
        await hub.setOptions(NodeOptions(audioSource: .program), for: F.nodeA)
        await hub.revoke(F.nodeA)
        #expect(await hub.currentOptions(for: F.nodeA)?.audioSource == .off)
        #expect(await hub.programAudioNodes.isEmpty)
    }

    @Test("Hub: programAudio bỏ trùng; chưa đặt thì lời chào như cũ, đặt rồi thì ngay sau audio")
    func hubProgramAudio() async throws {
        let hub = makeHub()
        let plain = try await subscribe(hub, F.nodeA)
        #expect(!(await hub.takePending(plain).map(\.event).contains(NodeEventName.programAudio)))
        await hub.setAudio(.stopped)
        await hub.setProgramAudio(NodeProgramAudio(on: true))
        await hub.setProgramAudio(NodeProgramAudio(on: true))
        #expect(await hub.takePending(plain).map(\.event) == [NodeEventName.audio, NodeEventName.programAudio])
        let fresh = try await subscribe(hub, F.nodeB)
        let greeting = await hub.takePending(fresh).map(\.event)
        let audio = try #require(greeting.firstIndex(of: NodeEventName.audio))
        #expect(greeting[audio + 1] == NodeEventName.programAudio)
        #expect(NodeEventName.all.contains(NodeEventName.programAudio))
    }

    @Test("Cảnh báo không nhận được tiếng: đủ 15 giây liền mới báo; phát lại, tắt gửi hay không đặt nhận thì hết")
    func warning() async throws {
        let hub = makeHub()
        _ = try await subscribe(hub, F.nodeA)
        await hub.setOptions(NodeOptions(audioSource: .program))
        await hub.setProgramAudio(NodeProgramAudio(on: true))
        let gate = NodeWarningGate(startedAt: F.t0 - 100)
        func shown(_ seconds: TimeInterval, _ state: NodeProgramAudioReport.State?) async -> [NodeWarning] {
            var report = NodeReport(nodeID: F.nodeA, app: F.app)
            report.programAudio = state.map { NodeProgramAudioReport(state: $0) }
            let now = F.t0 + seconds
            await hub.record(report: report, now: now)
            return gate.warnings(statuses: await hub.statuses(now: now), assigned: [F.nodeA], now: now)
        }
        #expect(await shown(0, .silent).isEmpty)
        #expect(await shown(14, .noDevice).isEmpty)
        #expect(await shown(15, .silent) == [.noProgramAudio(F.nodeA)])
        #expect(await shown(17, .playing).isEmpty)
        #expect(await shown(19, nil).isEmpty)
        #expect(await shown(34, nil) == [.noProgramAudio(F.nodeA)])
        await hub.setProgramAudio(.off)
        #expect(await shown(36, .off).isEmpty)
        let warning = NodeWarning.noProgramAudio(F.nodeA)
        #expect(NodeHostText.nodeID(of: warning) == F.nodeA)
        #expect(NodeHostText.warning(warning, name: "Phòng trẻ", status: nil, now: F.t0).contains("Phòng trẻ"))
    }

    @Test("Đường GET /node/program-audio: 401, 405, 404, 409, 503, 200; GET /node/scene trả kèm programAudio")
    func route() async throws {
        let tests = NodeRouterTests()
        let router = tests.makeRouter()
        let token = await tests.pair(router)
        let nodeID = try #require(await router.registry.nodes.first?.id)
        let peer = NodePeer(address: "192.168.1.50", isLocal: true)
        let path = NodeProgramAudio.path
        func ask(_ token: String?, _ method: String = "GET") async -> NodeResponse {
            await router.respond(to: tests.request(method, path, token: token), from: peer, now: F.t0)
        }
        #expect(await ask(nil).status == 401)
        #expect(await ask(token, "POST").status == 405)
        #expect(await ask(token) == NodeRouter.error(404, "not-running"))
        await router.hub.setProgramAudio(NodeProgramAudio(on: true))
        #expect(await ask(token) == NodeRouter.error(409, "not-program"))
        await router.hub.setOptions(NodeOptions(audioSource: .program), for: nodeID)
        #expect(await ask(token) == .programAudio(nodeID: nodeID))
        let scene = await router.respond(to: tests.request("GET", "/node/scene", token: token), from: peer, now: F.t0)
        let snapshot = try #require(NodeCoding.decode(NodeSceneSnapshot.self, from: tests.text(scene)))
        #expect(snapshot.programAudio == NodeProgramAudio(on: true))
        let bare = try #require(NodeCoding.encodeLine(NodeSceneSnapshot(epoch: F.epochA, scenes: [])))
        #expect(!bare.contains("programAudio"))

        // Kết nối: không có bộ phục vụ hay chưa chạy là 404; quá trần 503; chạy thì ghi bản ghi tới khi đóng.
        let request = tests.request("GET", path, token: token)
        let files = NodeMediaFiles(url: { _ in nil })
        let none = ByteSink()
        let missing = await NodeConnection.serve(
            request, peer: peer, router: router, files: files, now: F.t0, send: { none.add($0) })
        #expect(missing == .input(status: 404, bytes: 0))
        let fanout = NodeProgramAudioFanout()
        fanout.setRunning(true)
        fanout.publish(try Self.configRecord())
        let sink = ByteSink()
        let closes = ByteSink()
        let serving = Task {
            await NodeConnection.serve(
                request, peer: peer, router: router, files: files, programAudio: fanout, now: F.t0,
                close: { _ = closes.add(Data([1])) }, send: { sink.add($0) })
        }
        // Hạn chỉ để test không treo mãi; máy CI bận có lần mất hơn 20 giây mới chạy tới `send` (CI-38).
        let deadline = Date().addingTimeInterval(180)
        while sink.count < 2, Date() < deadline {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        #expect(sink.text.hasPrefix("HTTP/1.1 200"))
        #expect(sink.text.contains(R.contentType))
        fanout.setRunning(false)
        guard case .input(let status, let bytes) = await serving.value else {
            Issue.record("kết quả lạ")
            return
        }
        #expect(status == 200)
        #expect(bytes == NodeInputRecord.headerSize + 14)
        while closes.count < 1, Date() < deadline {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        #expect(closes.count == 1)

        fanout.setRunning(true)
        for _ in 0..<2 {
            _ = await fanout.open(for: nodeID)
        }
        let busy = ByteSink()
        let refused = await NodeConnection.serve(
            request, peer: peer, router: router, files: files, programAudio: fanout, now: F.t0,
            send: { busy.add($0) })
        #expect(refused == .input(status: 503, bytes: 0))
        #expect(busy.text.contains("Retry-After: 5"))
    }

    // MARK: - Neo mốc, bộ nhận

    @Test("Neo mốc: rung 0 đến 30 ms và làm tròn mili giây, 20 hạt giống; mốc nằm trong khoảng rung")
    func clockJitter() throws {
        let zero = 1_800_000_000.25
        for seed in UInt64(1)...20 {
            var random = SeededGenerator(seed: seed)
            var timeline = NodeProgramAudioClock(sampleRate: 48_000)
            var worst = 0.0
            for index in 0..<200 {
                let sample = Int64(index) * 1024
                let captured = zero + Double(sample) / 48_000 + Double.random(in: 0...0.03, using: &random)
                timeline.add(sampleIndex: sample, pts: UInt64((captured * 1000).rounded()), receivedAt: 0)
                if index >= NodeProgramAudioClock.window {
                    worst = max(worst, abs(try #require(timeline.masterZero) - zero - 0.015))
                }
            }
            #expect(worst < 0.012, "hạt giống \(seed)")
        }
        var exact = NodeProgramAudioClock(sampleRate: 48_000)
        for index in 0..<100 {
            let sample = Int64(index) * 1024
            let captured = zero + Double(sample) / 48_000
            exact.add(sampleIndex: sample, pts: UInt64((captured * 1000).rounded()), receivedAt: 0)
        }
        #expect(abs(try #require(exact.masterZero) - zero) < 0.0006)
    }

    @Test("Mốc phát: có đồng hồ thì giờ thu + độ trễ − trễ bộ nén; chưa đủ 4 mẫu đo thì theo giờ nhận khung đầu")
    func anchor() throws {
        var timeline = NodeProgramAudioClock(sampleRate: 48_000)
        #expect(timeline.anchor(clock: ClockEstimator(), delay: 0.2, codecDelaySamples: 0) == nil)
        timeline.add(sampleIndex: 48_000, pts: 1_800_000_001_000, receivedAt: 50)
        let synced = try #require(
            timeline.anchor(
                clock: Self.estimator(offset: 1_800_000_000 - 40), delay: 0.2, codecDelaySamples: 2400))
        #expect(synced.isSynced)
        // Mẫu 48 000 thu lúc giờ máy chủ …001,000 tức 41 của máy con; + 0,2 − 0,05.
        #expect(abs(synced.playTime(ofSample: 48_000) - 41.15) < 1e-4)
        #expect(abs(synced.position(at: 41.15) - 48_000) < 5)
        for count in [0, 3] {
            let early = try #require(
                timeline.anchor(
                    clock: Self.estimator(offset: 0, samples: count), delay: 0.2, codecDelaySamples: 2400))
            #expect(!early.isSynced)
            #expect(abs(early.playTime(ofSample: 48_000) - 50.2) < 1e-9)
        }
    }

    @Test("Bộ nhận: cấu hình, khung, đứt quãng; khung muộn bị bỏ và đếm; cấu hình hỏng là luồng hỏng")
    func receiver() throws {
        func bytes(_ records: [NodeInputRecord]) throws -> Data {
            try records.reduce(into: Data()) { $0.append(try #require(NodeInputRecordWriter.encode($1))) }
        }
        let clock = Self.estimator(offset: 1_800_000_000)
        var receiver = NodeProgramAudioReceiver()
        #expect(receiver.receive(try bytes([Self.frame(0, pts: 0)]), now: 0, clock: clock, delay: 0.2).isEmpty)
        #expect(receiver.badFrames == 1)
        let config = NodeProgramAudioConfig(codecDelaySamples: 0)
        let opening = try bytes([Self.configRecord(config), Self.frame(0, pts: 1_800_000_010_000)])
        let events = receiver.receive(opening, now: 10.01, clock: clock, delay: 0.2)
        #expect(events.count == 2)
        #expect(events.first == .configure(config))
        // Khung 1 thu lúc 10,021, phải ra loa lúc 10,221; tới lúc 10,3 là muộn.
        let late = try bytes([Self.frame(1024, pts: 1_800_000_010_021)])
        #expect(receiver.receive(late, now: 10.3, clock: clock, delay: 0.2).isEmpty)
        #expect(receiver.lateFrames == 1)
        // TM.14: 10 giây trống trước cấu hình là một lần đứng; khung vừa rồi trễ chưa quá 0,5 giây thì không tính.
        #expect(receiver.stalls == 1)
        #expect(receiver.receive(try bytes([R.gap(pts: 0)]), now: 10.3, clock: clock, delay: 0.2) == [.gap])
        #expect(receiver.anchor(clock: clock, delay: 0.2) == nil)
        #expect(!receiver.isBroken)
        let bad = NodeInputRecord(rawType: 1, pts: 0, payload: Data([9]))
        #expect(receiver.receive(try bytes([bad]), now: 11, clock: clock, delay: 0.2).isEmpty)
        #expect(receiver.isBroken)
        #expect(receiver.receive(opening, now: 11, clock: clock, delay: 0.2).isEmpty)
    }

    // MARK: - Bộ quyết định phát

    /// Loa giả: kéo khối 512 mẫu theo đồng hồ card lệch `ppm` so với đồng hồ máy con; bộ đệm luôn có tới `lead` giây sau
    /// mẫu đang thu (giây âm là khung chưa tới).
    struct Speaker {
        static let block = 512
        var planner = NodeProgramAudioPlanner()
        var position: Double?
        var time: TimeInterval = 10
        var ppm: Double = 0
        var decisions: [NodeProgramAudioDecision] = []

        /// Bộ đệm có `ahead` giây tiếng sau mẫu phải phát lúc này, giữ `kept` giây trước nó.
        mutating func pull(
            _ anchor: NodeProgramAudioAnchor, ahead: TimeInterval = 0.15, kept: TimeInterval = 0.2
        ) -> NodeProgramAudioDecision {
            planner.setAnchor(anchor)
            let target = anchor.position(at: time)
            let decision = planner.next(
                now: time, bufferedFrom: Int64(max(target - kept * anchor.sampleRate, 0)),
                bufferedTo: Int64(max(target + ahead * anchor.sampleRate, 0)), outputPosition: position,
                blockFrames: Self.block)
            switch decision {
            case .play(let rate): position = (position ?? 0) + rate * Double(Self.block)
            case .reanchor(let start): position = start + Double(Self.block)
            case .silence: position = nil
            }
            time += Double(Self.block) / (anchor.sampleRate * (1 + ppm / 1_000_000))
            return decision
        }

        func error(_ anchor: NodeProgramAudioAnchor) -> TimeInterval {
            position.map { (anchor.position(at: time) - $0) / anchor.sampleRate } ?? .infinity
        }
    }

    static let anchor = NodeProgramAudioAnchor(zeroAt: 0, sampleRate: 48_000, isSynced: true)

    @Test(
        "Trôi ±200 ppm trong 10 phút: không neo lại, lệch giữ quanh 5 ms trở xuống, tốc độ trong ±0,5%",
        arguments: [200.0, -200.0])
    func drift(ppm: Double) {
        var speaker = Speaker()
        speaker.ppm = ppm
        var worst = 0.0
        var corrected = false
        while speaker.time < 610 {
            if case .play(let rate) = speaker.pull(Self.anchor) {
                corrected = corrected || rate != 1
                worst = max(worst, abs(rate - 1) > 0.005 + 1e-12 ? 1 : abs(speaker.error(Self.anchor)))
            }
        }
        #expect(corrected)
        // Ngưỡng 5 ms cộng phần trôi trong một khối.
        #expect(worst < 0.00501)
        #expect(speaker.planner.reanchors == 0)
        #expect(speaker.planner.underruns == 0)
    }

    @Test("Hết đệm: im, đếm một lần; đệm mỏng thì chờ dày lại; phát lại đúng vị trí")
    func underrun() {
        var speaker = Speaker()
        #expect(speaker.pull(Self.anchor) == .reanchor(to: 480_000))
        #expect(speaker.pull(Self.anchor) == .play(rate: 1))
        #expect(speaker.pull(Self.anchor, ahead: 0.01) == .silence)
        #expect(speaker.pull(Self.anchor, ahead: 0.01) == .silence)
        // Vừa đủ để phát tiếp nhưng chưa đủ để phát lại.
        #expect(speaker.pull(Self.anchor, ahead: 0.035) == .silence)
        #expect(speaker.planner.underruns == 1)
        let target = Self.anchor.position(at: speaker.time)
        #expect(speaker.pull(Self.anchor) == .reanchor(to: target))
        #expect(speaker.planner.reanchors == 1)
        #expect(abs(speaker.error(Self.anchor)) < 1e-6)
    }

    @Test("Lệch 60 ms thì chỉnh tốc độ, 100 ms thì neo lại; đứt quãng thì neo lại; chưa tới giờ thì im")
    func reanchor() {
        var speaker = Speaker()
        _ = speaker.pull(Self.anchor)
        speaker.position = Self.anchor.position(at: speaker.time) - 0.06 * 48_000
        #expect(speaker.pull(Self.anchor) == .play(rate: 1.005))
        speaker.position = Self.anchor.position(at: speaker.time) + 0.06 * 48_000
        #expect(speaker.pull(Self.anchor) == .play(rate: 0.995))
        speaker.position = Self.anchor.position(at: speaker.time) - 0.1 * 48_000
        var target = Self.anchor.position(at: speaker.time)
        #expect(speaker.pull(Self.anchor) == .reanchor(to: target))
        speaker.planner.noteGap()
        target = Self.anchor.position(at: speaker.time)
        #expect(speaker.pull(Self.anchor) == .reanchor(to: target))
        #expect(speaker.planner.reanchors == 2)
        #expect(speaker.planner.underruns == 0)

        var planner = NodeProgramAudioPlanner()
        #expect(planner.next(now: 1, bufferedFrom: 0, bufferedTo: 9000, outputPosition: nil) == .silence)
        planner.setAnchor(Self.anchor)
        // Khung đầu phải ra loa lúc 1,0; mới 0,9.
        #expect(planner.next(now: 0.9, bufferedFrom: 48_000, bufferedTo: 60_000, outputPosition: nil) == .silence)
        #expect(
            planner.next(now: 1, bufferedFrom: 48_000, bufferedTo: 60_000, outputPosition: nil) == .reanchor(to: 48_000)
        )
        #expect(planner.underruns == 0 && planner.reanchors == 0)
    }

    @Test("Từ mốc tạm sang mốc theo đồng hồ: neo lại đúng một lần")
    func anchorBecomesSynced() {
        var speaker = Speaker()
        let early = NodeProgramAudioAnchor(zeroAt: 0.01, sampleRate: 48_000, isSynced: false)
        _ = speaker.pull(early)
        #expect(speaker.pull(early) == .play(rate: 1))
        let target = Self.anchor.position(at: speaker.time)
        #expect(speaker.pull(Self.anchor) == .reanchor(to: target))
        #expect(speaker.pull(Self.anchor) == .play(rate: 1))
        #expect(speaker.planner.reanchors == 1)
    }

    @Test("Sức khoẻ: đếm trong 60 giây gần nhất; bộ phát dựng lại thì đếm lại từ 0")
    func health() {
        typealias Counts = NodeProgramAudioHealth.Counts
        var health = NodeProgramAudioHealth()
        health.sample(Counts(underruns: 2, lateFrames: 1), bufferMs: 140, now: 0)
        health.sample(Counts(underruns: 3, lateFrames: 1, reanchors: 1), bufferMs: 150, now: 30)
        #expect(health.recent(now: 30) == Counts(underruns: 3, lateFrames: 1, reanchors: 1))
        #expect(health.recent(now: 61) == Counts(underruns: 1, reanchors: 1))
        health.sample(Counts(underruns: 1), bufferMs: -4, now: 80)
        #expect(
            health.report(state: .playing, now: 80)
                == NodeProgramAudioReport(state: .playing, bufferMs: 0, underruns: 2))
    }

    // MARK: - Máy con

    @Test("Máy trạng thái đường: mở khi đủ ba điều kiện, đóng ngay khi thiếu một; đổi độ trễ không nối lại")
    func subscription() {
        let program = NodeOptions(audioSource: .program)
        var sub = NodeProgramAudioSubscription()
        #expect(sub.setPhase(.online, now: 0).isEmpty)
        #expect(sub.setOptions(program, now: 0).isEmpty)
        #expect(sub.setProgramAudio(NodeProgramAudio(on: true, codec: "opus"), now: 0).isEmpty)
        #expect(sub.setProgramAudio(NodeProgramAudio(on: true), now: 0) == [.connect])
        #expect(sub.setProgramAudio(NodeProgramAudio(on: true, delayMs: 900), now: 0).isEmpty)
        sub.opened(now: 0)
        #expect(sub.isOpen)
        #expect(sub.setOptions(NodeOptions(audioSource: .local), now: 1) == [.disconnect])
        #expect(sub.setOptions(program, now: 1) == [.connect])
        #expect(sub.setPhase(.reconnecting(attempt: 1), now: 2) == [.disconnect])
        #expect(sub.nextDeadline == nil)
        #expect(sub.setPhase(.online, now: 3) == [.connect])
        #expect(sub.setProgramAudio(.off, now: 4) == [.disconnect])
        #expect(sub.setProgramAudio(nil, now: 4).isEmpty)
        #expect(!sub.isWanted)
    }

    @Test("Máy trạng thái đường: nhịp nối lại, Retry-After, hết hạn mở 8 giây, im quá 6 giây là đứt")
    func subscriptionRetry() {
        var sub = NodeProgramAudioSubscription()
        _ = sub.setPhase(.online, now: 0)
        _ = sub.setOptions(NodeOptions(audioSource: .program), now: 0)
        _ = sub.setProgramAudio(NodeProgramAudio(on: true), now: 0)
        #expect(sub.nextDeadline == 8)
        #expect(sub.tick(now: 7).isEmpty)
        #expect(sub.tick(now: 8) == [.disconnect])
        #expect(sub.nextDeadline == 8.5)
        #expect(sub.tick(now: 8.5) == [.connect])
        sub.failed(status: 404, now: 9)
        #expect(sub.nextDeadline == 10)
        #expect(sub.tick(now: 10) == [.connect])
        sub.failed(status: 503, retryAfter: 5, now: 10)
        #expect(sub.nextDeadline == 15)
        #expect(sub.tick(now: 15) == [.connect])
        sub.opened(now: 15)
        sub.heard(now: 17)
        #expect(sub.nextDeadline == 23)
        #expect(sub.tick(now: 23) == [.disconnect])
        // Đã nghe được thì nhịp nối lại bắt đầu lại từ 0,5 giây.
        #expect(sub.nextDeadline == 23.5)
    }

    @Test("NodeClient: programAudio thành việc, khối dồn chỉ bản cuối; resync lấy lại; thu hồi, máy chủ mở lại là nil")
    func client() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        let on = NodeProgramAudio(on: true)
        let events: [(Int, String, String)] = [
            (3, "programAudio", H.json(on)), (4, "scene", F.json(F.scene(4, [F.textLayer("T4")]))),
            (5, "programAudio", H.json(NodeProgramAudio.off)), (6, "programAudio", H.json(on)),
        ]
        let block = harness.send(.streamBytes(stream, H.sse(events)))
        #expect(block.programAudio == [on])
        #expect(block.presented.map(\.revision) == [4])
        let request = try #require(harness.client.programAudioRequest())
        #expect(request.path == "/node/program-audio" && request.method == "GET")
        #expect(request.headers["Authorization"] == "Bearer " + H.token)
        let ignored = harness.client.ignoredEvents
        harness.send(.streamBytes(stream, H.sse([(7, "programAudio", "[]")])))
        #expect(harness.client.ignoredEvents == ignored + 1)

        let resync = harness.send(.streamBytes(stream, H.sse([(8, "resync", #"{"state":1}"#)])))
        let scene = try #require(resync.requests.first { $0.path == "/node/scene" })
        let body = H.json(NodeSceneSnapshot(epoch: F.epochA, scenes: [], programAudio: .off))
        #expect(harness.send(.response(scene.id, status: 200, headers: [:], body: body)).programAudio == [.off])

        let restarted = harness.send(.streamBytes(stream, H.sse([(1, "hello", H.helloJSON(epoch: F.epochB))])))
        #expect(restarted.programAudio == [nil])
        harness.send(.streamBytes(stream, H.sse([(2, "programAudio", H.json(on))])))
        let revoked = harness.send(.streamBytes(stream, H.sse([(3, "revoked", "{}")])))
        #expect(revoked.programAudio == [nil])
        #expect(harness.client.programAudioRequest() == nil)
    }

    @Test("NodeClient: tình trạng phát vào báo cáo; chỉ đổi trạng thái mới báo sớm")
    func clientReport() throws {
        var harness = ClientHarness()
        _ = harness.online()
        for request in harness.send(.timerFired(.report), after: 6).requests {
            harness.send(.response(request.id, status: 200, headers: [:], body: "{}"))
        }
        let status = NodeProgramAudioReport(state: .playing, bufferMs: 150)
        let sent = harness.send(.programAudioStatus(status), after: 1)
        let report = sent.requests.first { $0.path == "/node/report" }
        if let report {
            #expect(NodeCoding.decode(NodeReport.self, from: report.body)?.programAudio == status)
        } else {
            Issue.record("đổi trạng thái phải báo ngay")
        }
        let quiet = harness.send(.programAudioStatus(NodeProgramAudioReport(state: .playing, bufferMs: 90)), after: 1)
        #expect(quiet.isEmpty)
    }

    // MARK: - Mô phỏng

    @Test("Kịch bản tiếng chương trình cho đúng tệp mẫu; 20 hạt giống: không vi phạm, A phát lại sau đứt mạng")
    func simulation() async throws {
        let base = NodeSimulationTests.fixtures.appendingPathComponent("kich-ban-tieng-chuong-trinh")
        let text = try String(contentsOf: base.appendingPathExtension("jsonl"), encoding: .utf8)
        let steps = try NodeScript.parse(text).get()
        let first = await NodeSimulation(steps: steps).run()
        let expected = try String(contentsOf: base.appendingPathExtension("txt"), encoding: .utf8)
        #expect(first.lines.joined(separator: "\n") + "\n" == expected)
        for seed in UInt64(1)...20 {
            let result = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
            let plays = result.lines.filter { $0.contains("A phát tiếng chương trình") }
            // Lần bật đầu, sau đứt mạng, sau khi máy chủ mở lại, sau khi tắt rồi bật.
            #expect(plays.count == 4, "hạt giống \(seed)")
        }
        let bad = "{\"at\":0,\"op\":\"program-audio\",\"on\":true,\"sources\":{\"Z\":\"program\"}}"
        #expect(NodeScript.parse(bad).isFailure)
    }
}

/// Gom byte bên phục vụ ghi ra.
private final class ByteSink: @unchecked Sendable {
    private let lock = NSLock()
    private var chunks: [Data] = []

    func add(_ data: Data) -> Bool {
        lock.withLock { chunks.append(data) }
        return true
    }

    var count: Int { lock.withLock { chunks.count } }
    var text: String { lock.withLock { chunks.map { String(decoding: $0, as: UTF8.self) }.joined() } }
}

extension [NodeClientEffect] {
    var programAudio: [NodeProgramAudio?] {
        compactMap { effect -> NodeProgramAudio?? in
            if case .programAudio(let value) = effect {
                return .some(value)
            }
            return nil
        }
    }
}
