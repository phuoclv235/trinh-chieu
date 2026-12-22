import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.17: hồ sơ đường xa của Nguồn vào (giao thức, hub, router, máy con)")
struct NodeFarInputsTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    static let camera = InputSourceID("camera-a")
    static let zoom = InputSourceID("zoom-1")
    static let far = NodeInputFar(width: 1920, height: 1080, fps: 30, bitrate: 6_000_000)
    static let paused = NodeInputFar(width: 960, height: 540, fps: 15, bitrate: 0, paused: true)
    static let plain = NodeInputs(items: [
        NodeInputItem(id: camera, width: 1280, height: 720, fps: 30),
        NodeInputItem(id: zoom, width: 1280, height: 720, fps: 30),
    ])
    static let both = plain.attaching([camera: far, zoom: paused])

    static let vps = Data([0x40, 0x01, 0x0C])
    static let sps = Data([0x42, 0x01, 0x01, 0x01])
    static let pps = Data([0x44, 0x01, 0xC0])
    static let hevc = NodeInputConfig(width: 1920, height: 1080, parameterSets: [vps, sps, pps])

    // MARK: - inputs

    @Test("inputs: không có far thì đúng từng byte cũ; có far thì vòng kín; bản cũ đọc được bản mới")
    func inputsCoding() throws {
        let old = try #require(NodeCoding.encodeLine(Self.plain))
        #expect(
            old
                == #"{"items":[{"fps":30,"height":720,"id":"camera-a","width":1280},"#
                + #"{"fps":30,"height":720,"id":"zoom-1","width":1280}]}"#)
        let line = try #require(NodeCoding.encodeLine(Self.both))
        #expect(NodeCoding.decode(NodeInputs.self, from: line) == Self.both)
        #expect(Self.both.pausedIDs == [Self.zoom])
        #expect(Self.both.attaching([:]) == Self.plain)

        struct OldItem: Decodable {
            var id: String
            var width: Int
        }
        struct OldInputs: Decodable { var items: [OldItem] }
        let read = try JSONDecoder().decode(OldInputs.self, from: Data(line.utf8))
        #expect(read.items.map(\.id) == ["camera-a", "zoom-1"])
    }

    @Test("far hỏng, bộ nén lạ, số vô lý: chỉ mất khoá far, mục vẫn dùng được; khoá phụ hỏng về mặc định")
    func inputsLenient() {
        func far(_ json: String) -> NodeInputs? {
            NodeCoding.decode(
                NodeInputs.self,
                from: #"{"items":[{"id":"camera-a","width":1280,"height":720,"fps":30,"far":\#(json)}]}"#)
        }
        for bad in [
            "1", "null", "[]", "{}", #"{"width":1920,"height":1080,"fps":30,"codec":"av1"}"#,
            #"{"width":1920,"height":1080,"fps":30}"#,
            #"{"width":0,"height":1080,"fps":30,"codec":"hevc"}"#,
            #"{"width":1920,"height":9000,"fps":30,"codec":"hevc"}"#,
            #"{"width":1920,"height":1080,"fps":0,"codec":"hevc"}"#,
            #"{"width":1920,"height":1080,"fps":30,"codec":"hevc","bitrate":-1}"#,
            #"{"width":1920,"height":1080,"fps":30,"codec":"hevc","bitrate":999999999999}"#,
        ] {
            let value = far(bad)
            #expect(value?.items.count == 1 && value?.items.first?.far == nil, "\(bad)")
        }
        let loose = far(#"{"width":1920,"height":1080,"fps":30,"codec":"hevc","bitrate":"x","paused":3,"moi":1}"#)
        #expect(loose?.items.first?.far == NodeInputFar(width: 1920, height: 1080, fps: 30, bitrate: 0))
    }

    @Test("Bản gửi từng máy con: chỉ máy đường xa đã báo giải nén được mới thấy far")
    func visible() {
        let good = NodeDecodeReport(hevc: true)
        #expect(Self.both.visible(link: .far, decode: good) == Self.both)
        #expect(Self.both.visible(link: .lan, decode: good) == Self.plain)
        #expect(Self.both.visible(link: .far, decode: nil) == Self.plain)
        #expect(Self.both.visible(link: .far, decode: NodeDecodeReport(hevc: false)) == Self.plain)
        #expect(
            Self.both.visible(link: .far, decode: NodeDecodeReport(hevc: true, maxHeight: 720)).item(Self.camera)?.far
                == nil)
        let h264 = NodeInputFar(width: 1280, height: 720, fps: 30, codec: .h264, bitrate: 3_750_000)
        #expect(NodeDecodeReport(hevc: false, maxHeight: 720).accepts(h264))
    }

    // MARK: - Bản ghi

    @Test("configHEVC: loại 5, vòng kín; bộ đọc hồ sơ lan bỏ qua, bộ đọc far nhận; khung vẫn loại 2")
    func hevcRecord() throws {
        let record = try #require(NodeInputRecord.configHEVC(Self.hevc, pts: 9))
        #expect(record.rawType == 5 && record.type == nil && record.isConfig)
        let frame = NodeInputRecord(type: .frame, isKeyFrame: true, pts: 10, payload: Data([0, 0, 0, 1, 0x26]))
        let bytes =
            try #require(NodeInputRecordWriter.encode(record)) + (try #require(NodeInputRecordWriter.encode(frame)))
        var old = NodeInputRecordParser()
        let oldRead = old.feed(bytes)
        #expect(oldRead == [frame])
        var lan = NodeInputRecordParser(profile: .lan)
        let lanRead = lan.feed(bytes)
        #expect(lanRead == [frame])
        for cut in 0...bytes.count {
            var far = NodeInputRecordParser(profile: .far)
            var read = far.feed(bytes.prefix(cut))
            read += far.feed(bytes.dropFirst(cut))
            #expect(read == [record, frame])
        }
        let config = try #require(NodeInputConfig(hevcPayload: record.payload))
        #expect(config == Self.hevc)
    }

    @Test("configHEVC hỏng: cụt ở mọi độ dài, thừa byte, sai số bộ, sai thứ tự, sai loại NAL, cỡ vô lý đều là nil")
    func hevcBroken() throws {
        let payload = try #require(NodeInputRecord.configHEVC(Self.hevc, pts: 0)?.payload)
        for length in 0..<payload.count {
            #expect(NodeInputConfig(hevcPayload: payload.prefix(length)) == nil, "\(length) byte")
        }
        #expect(NodeInputConfig(hevcPayload: payload + Data([0])) == nil)
        let sets: [[Data]] = [
            [], [Self.vps], [Self.sps, Self.pps], [Self.sps, Self.vps, Self.pps],
            [Self.vps, Self.sps, Self.pps, Self.pps], [Self.vps, Self.sps, Data([0x67, 0x64])],
            [Self.vps, Data(), Self.pps],
        ]
        for list in sets {
            #expect(
                NodeInputRecord.configHEVC(NodeInputConfig(width: 1920, height: 1080, parameterSets: list), pts: 0)
                    == nil)
        }
        for size in [(0, 1080), (8, 8), (1920, 65535), (65535, 65535)] {
            let config = NodeInputConfig(
                width: size.0, height: size.1, parameterSets: [Self.vps, Self.sps, Self.pps])
            #expect(NodeInputRecord.configHEVC(config, pts: 0) == nil)
            if let raw = config.encoded() {
                #expect(NodeInputConfig(hevcPayload: raw) == nil)
            }
        }
        // Độ dài thân khai quá 4 MB: hỏng hẳn, không giữ bộ nhớ.
        var parser = NodeInputRecordParser(profile: .far)
        let read = parser.feed(Data([5, 0] + [UInt8](repeating: 0, count: 8) + [0xFF, 0xFF, 0xFF, 0xFF]))
        #expect(read.isEmpty && parser.isBroken && parser.bufferedBytes == 0)
    }

    @Test("Hàng chờ gửi coi configHEVC là cấu hình: chỉ giữ bản mới nhất, còn lại khi tràn")
    func backlog() throws {
        let record = try #require(NodeInputRecord.configHEVC(Self.hevc, pts: 0))
        #expect(NodeInputBacklog.kind(of: record) == .config)
        #expect(NodeInputBacklog.kind(of: NodeInputRecord(rawType: 9, pts: 0)) == .other)
    }

    // MARK: - Bộ phát

    @Test("Bộ phát: far chỉ mở khi có; cấu hình và khung từng hồ sơ riêng; đổi hồ sơ đóng kết nối cũ; gỡ far giữ lan")
    func fanout() async throws {
        let seconds = FakeSeconds()
        let lanKeys = KeyFrameRequests()
        let farKeys = KeyFrameRequests()
        let fanout = NodeInputFanout(
            clock: { seconds.now }, onKeyFrameRequest: { lanKeys.add($0) }, onFarKeyFrameRequest: { farKeys.add($0) })
        guard case .notRelayed = await fanout.open(Self.camera, for: F.nodeA, profile: .far) else {
            Issue.record("phải là notRelayed")
            return
        }
        fanout.setAvailable([Self.camera])
        guard case .noProfile = await fanout.open(Self.camera, for: F.nodeA, profile: .far) else {
            Issue.record("phải là noProfile")
            return
        }
        fanout.setFarAvailable([Self.camera, Self.zoom])
        guard case .notRelayed = await fanout.open(Self.zoom, for: F.nodeA, profile: .far) else {
            Issue.record("nguồn không chuyển tiếp vẫn là notRelayed")
            return
        }
        let farConfig = try #require(NodeInputRecord.configHEVC(Self.hevc, pts: 0))
        fanout.publish(farConfig, source: Self.camera, profile: .far)
        guard case .stream(let lan) = await fanout.open(Self.camera, for: F.nodeB),
            case .stream(let far) = await fanout.open(Self.camera, for: F.nodeA, profile: .far)
        else {
            Issue.record("phải mở được")
            return
        }
        #expect(lanKeys.all == [Self.camera] && farKeys.all == [Self.camera])
        #expect(fanout.subscriberCount(Self.camera) == 1 && fanout.subscriberCount(Self.camera, profile: .far) == 1)
        let farFrame = NodeInputsTests.frameRecord(7, key: true)
        fanout.publish(farFrame, source: Self.camera, profile: .far)
        fanout.publish(NodeInputsTests.frameRecord(8, key: true), source: Self.camera)
        var parser = NodeInputRecordParser(profile: .far)
        var got = parser.feed(try #require(await far.next()))
        got += parser.feed(try #require(await far.next()))
        #expect(got == [farConfig, farFrame])
        var lanParser = NodeInputRecordParser()
        let lanGot = lanParser.feed(try #require(await lan.next()))
        #expect(lanGot.map(\.pts) == [8])

        // Bộ nén far lỗi: chỉ kết nối far đóng.
        fanout.setFarAvailable([])
        #expect(far.isClosed && !lan.isClosed)
        fanout.publish(farFrame, source: Self.camera, profile: .far)
        // Máy A đổi sang lan rồi về far: mỗi lần một kết nối.
        guard case .stream(let fallback) = await fanout.open(Self.camera, for: F.nodeA) else {
            Issue.record("phải rơi về lan được")
            return
        }
        fanout.setFarAvailable([Self.camera])
        guard case .stream = await fanout.open(Self.camera, for: F.nodeA, profile: .far) else {
            Issue.record("phải mở lại far")
            return
        }
        #expect(fallback.isClosed)
        #expect(fanout.sourceCounts() == [F.nodeA: 1, F.nodeB: 1])
        fanout.closeAll()
        #expect(lan.isClosed && fanout.sourceCounts().isEmpty)
    }

    @Test("Hàng chờ tràn được đếm theo máy con, đọc xong về 0; hàng chờ tiếng cũng vậy")
    func overflows() async throws {
        let seconds = FakeSeconds()
        let fanout = NodeInputFanout(clock: { seconds.now }, onKeyFrameRequest: { _ in })
        fanout.setAvailable([Self.camera])
        fanout.setFarAvailable([Self.camera])
        guard case .stream = await fanout.open(Self.camera, for: F.nodeA, profile: .far) else {
            Issue.record("phải mở được")
            return
        }
        #expect(fanout.takeOverflows().isEmpty)
        fanout.publish(NodeInputsTests.frameRecord(1, key: true), source: Self.camera, profile: .far)
        seconds.advance(1.5)
        fanout.publish(NodeInputsTests.frameRecord(2), source: Self.camera, profile: .far)
        #expect(fanout.takeOverflows() == [F.nodeA: 1])
        #expect(fanout.takeOverflows().isEmpty)

        let audio = NodeProgramAudioFanout()
        audio.setRunning(true)
        guard case .stream = await audio.open(for: F.nodeA) else {
            Issue.record("phải mở được tiếng")
            return
        }
        for index in 0..<4 {
            let frame = NodeProgramAudioFrame(
                sampleIndex: Int64(index) * 1024, pts: UInt64(index) * 20, packet: Data([0x21, 0]))
            audio.publish(try #require(NodeProgramAudioRecord.frame(frame)))
        }
        #expect(audio.takeOverflows().isEmpty)
        let late = NodeProgramAudioFrame(sampleIndex: 9_000_000, pts: 60_000, packet: Data([0x21, 0]))
        audio.publish(try #require(NodeProgramAudioRecord.frame(late)))
        #expect(audio.takeOverflows() == [F.nodeA: 1])
        #expect(audio.takeOverflows().isEmpty)
    }

    // MARK: - Đường HTTP

    @Test("?profile=far: máy đường xa được; máy nội bộ 409; tham số thiếu, lạ là lan; bên phục vụ bản cũ chỉ có lan")
    func route() async throws {
        let tests = NodeRouterTests()
        let router = tests.makeRouter()
        let token = await tests.pair(router)
        func ask(_ profile: String?, _ link: NodeLink) async -> NodeResponse {
            let request = HTTPRequest(
                method: "GET", path: "/node/input/camera-a", query: profile.map { ["profile": $0] } ?? [:],
                headers: ["authorization": "Bearer " + token])
            let address = link == .far ? "10.8.0.12" : "192.168.1.50"
            return await router.respond(
                to: request, from: NodePeer(address: address, isLocal: true, link: link), now: F.t0)
        }
        #expect(await ask("far", .far) == .input(nodeID: F.nodeA, source: Self.camera, profile: .far))
        for (profile, link) in [(nil, .far), ("lan", .far), ("FAR", .far), ("", .far), ("4k", .lan), (nil, .lan)]
            as [(String?, NodeLink)]
        {
            #expect(await ask(profile, link) == .input(nodeID: F.nodeA, source: Self.camera))
        }
        let refused = await ask("far", .lan)
        #expect(refused.status == 409 && tests.text(refused) == #"{"error":"no-profile"}"#)

        let sent = SentBytes()
        let outcome = await NodeConnection.serveInput(
            Self.camera, nodeID: F.nodeA, profile: .far, inputs: BusyServing(), send: { await sent.send($0) })
        #expect(outcome == .input(status: 409, bytes: 0))
        #expect(await sent.text.hasPrefix("HTTP/1.1 409"))
        #expect(await sent.text.hasSuffix(#"{"error":"no-profile"}"#))
        #expect(NodeInputItem.path(Self.camera) == "/node/input/camera-a")
        #expect(NodeInputItem.path(InputSourceID("camera a"), profile: .far) == "/node/input/camera%20a?profile=far")
        #expect(NodeInputItem.path(InputSourceID("a/b")) == nil)
    }

    // MARK: - Hub và báo cáo

    private func subscribe(_ hub: NodeHub, _ id: NodeID) async -> NodeHub.Subscription? {
        await hub.subscribe(
            nodeID: id, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil, resumeEpoch: nil,
            now: F.t0)
    }

    private func inputs(_ hub: NodeHub, _ subscription: NodeHub.Subscription) async -> [NodeInputs] {
        await hub.takePending(subscription).filter { $0.event == NodeEventName.inputs }
            .compactMap { NodeCoding.decode(NodeInputs.self, from: $0.data) }
    }

    @Test("Hub: far chỉ tới máy đường xa đã báo decode; đổi bậc không gửi gì cho máy nội bộ; đổi đường thì gửi lại")
    func hub() async throws {
        let hub = NodeInputsTests().makeHub()
        await hub.setLink(.far, for: F.nodeA)
        let a = try #require(await subscribe(hub, F.nodeA))
        let b = try #require(await subscribe(hub, F.nodeB))
        await hub.setInputs(Self.both)
        // A chưa báo giải nén (hay bản cũ): như máy nội bộ.
        #expect(await inputs(hub, a) == [Self.plain])
        #expect(await inputs(hub, b) == [Self.plain])
        var report = NodeReport(nodeID: F.nodeA, app: F.app)
        report.decode = NodeDecodeReport(hevc: true)
        await hub.record(report: report, now: F.t0)
        #expect(await inputs(hub, a) == [Self.both])
        await hub.record(report: report, now: F.t0 + 2)
        #expect(await inputs(hub, a).isEmpty)
        #expect(await hub.report(for: F.nodeA)?.decode == report.decode)

        let lower = Self.plain.attaching([Self.camera: Self.paused])
        await hub.setInputs(lower)
        #expect(await inputs(hub, a) == [lower])
        #expect(await hub.takePending(b).isEmpty)
        #expect(await hub.currentInputs(for: F.nodeA) == lower)
        #expect(await hub.currentInputs(for: F.nodeB) == Self.plain)

        // Về mạng nội bộ: mất far; máy nối mới nhận đúng bản của nó.
        await hub.setLink(.lan, for: F.nodeA)
        #expect(await inputs(hub, a) == [Self.plain])
        await hub.setLink(.far, for: F.nodeA)
        #expect(await inputs(hub, a) == [lower])
        let again = try #require(await subscribe(hub, F.nodeA))
        #expect(await inputs(hub, again) == [lower])
    }

    @Test("Báo cáo: không có hai khoá thì đúng từng byte cũ; hỏng thì bỏ riêng, trần 16 mục; vòng kín")
    func report() throws {
        let old = NodeReport(nodeID: F.nodeA, app: F.app)
        let oldLine = try #require(NodeCoding.encodeLine(old))
        #expect(!oldLine.contains("decode") && !oldLine.contains("\"inputs\""))
        let full = NodeReport(
            nodeID: F.nodeA, app: F.app, decode: NodeDecodeReport(hevc: true),
            inputs: [NodeReceivedInput(id: Self.camera, profile: .far, height: 1080, lateFrames: 3)])
        let line = try #require(NodeCoding.encodeLine(full))
        #expect(NodeCoding.decode(NodeReport.self, from: line) == full)

        func read(_ extra: String) -> NodeReport? {
            NodeCoding.decode(NodeReport.self, from: String(oldLine.dropLast()) + "," + extra + "}")
        }
        #expect(read(#""decode":7,"inputs":"x""#) == old)
        #expect(read(#""decode":{"hevc":"co","maxHeight":-5}"#)?.decode == NodeDecodeReport(hevc: false, maxHeight: 0))
        #expect(read(#""decode":{"hevc":true}"#)?.decode == NodeDecodeReport(hevc: true, maxHeight: 1080))
        let mixed = read(
            #""inputs":[1,{"id":"a","profile":"moi","height":-3},{"profile":"far"},{"id":"a"},{"id":"b/c"}]"#)
        #expect(mixed?.inputs == [NodeReceivedInput(id: InputSourceID("a"), profile: .lan, height: 0)])
        let many = (0..<100).map { #"{"id":"s\#($0)"}"# }.joined(separator: ",")
        #expect(read("\"inputs\":[\(many)]")?.inputs?.count == NodeReceivedInput.maxItems)
    }

    // MARK: - Máy con

    @Test(
        "NodeClient: đường xa mới báo decode và nguồn đang nhận; nguồn tạm dừng không tính là thiếu; yêu cầu theo hồ sơ"
    )
    func client() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        func reports(_ effects: [NodeClientEffect]) -> [NodeReport] {
            effects.requests.filter { $0.path == "/node/report" }
                .compactMap { NodeCoding.decode(NodeReport.self, from: $0.body) }
        }
        func settle() {
            for _ in 0..<3 {
                for request in harness.send(.timerFired(.report), after: 6).requests {
                    harness.send(.response(request.id, status: 200, headers: [:], body: "{}"))
                }
            }
        }
        settle()
        let received = NodeReceivedInput(id: Self.camera, profile: .far, height: 1080)
        #expect(harness.send(.decodeCapability(NodeDecodeReport(hevc: true)), after: 1).requests.isEmpty)
        harness.send(.inputsReceived([received]))
        let scene = F.scene(5, [F.inputLayer(Self.camera), F.inputLayer(Self.zoom)])
        harness.send(
            .streamBytes(stream, H.sse([(3, "scene", F.json(scene)), (4, "inputs", H.json(Self.both))])))
        // Mạng nội bộ: khoá far (không bao giờ tới) không đổi gì.
        #expect(harness.client.gate.unsupportedInputs == [Self.camera, Self.zoom])
        let lan = try #require(reports(harness.send(.timerFired(.report), after: 6)).first)
        #expect(lan.decode == nil && lan.inputs == nil)
        settle()

        var options = NodeOptions()
        options.link = .far
        harness.send(
            .streamBytes(
                stream, H.sse([(5, "config", H.json(options)), (6, "inputs", H.json(Self.both))])))
        #expect(harness.client.gate.unsupportedInputs == [Self.camera])
        harness.send(.inputsReceiving([Self.camera]))
        #expect(harness.client.gate.unsupportedInputs.isEmpty)
        settle()
        let far = try #require(reports(harness.send(.timerFired(.report), after: 6)).first)
        #expect(far.decode == NodeDecodeReport(hevc: true) && far.inputs == [received])

        let request = try #require(harness.client.inputRequest(Self.camera, profile: .far))
        #expect(request.method == "GET" && request.path == "/node/input/camera-a?profile=far")
        #expect(request.headers == ["Authorization": "Bearer " + H.token])
        #expect(harness.client.inputRequest(Self.camera)?.path == "/node/input/camera-a")
        #expect(harness.client.inputRequest(InputSourceID("a/b")) == nil)
        harness.send(.streamBytes(stream, H.sse([(7, "revoked", "{}")])))
        #expect(harness.client.inputRequest(Self.camera) == nil)
        #expect(harness.client.gate.pausedInputs.isEmpty)
    }

    @Test("Chọn hồ sơ: far khi có; 409 thì lan 30 giây; tạm dừng thì đóng, mờ sau 60 giây; mạng nội bộ luôn lan")
    func book() throws {
        var book = NodeInputProfileBook()
        let item = try #require(Self.both.item(Self.camera))
        let stopped = try #require(Self.both.item(Self.zoom))
        #expect(book.choice(for: item, link: .lan, now: 0) == .stream(.lan))
        #expect(book.choice(for: stopped, link: .lan, now: 0) == .stream(.lan))
        #expect(book.choice(for: try #require(Self.plain.item(Self.camera)), link: .far, now: 0) == .stream(.lan))
        #expect(book.choice(for: item, link: .far, now: 0) == .stream(.far))
        book.refused(Self.camera, now: 1)
        #expect(book.choice(for: item, link: .far, now: 30.9) == .stream(.lan))
        #expect(book.choice(for: item, link: .far, now: 31) == .stream(.far))
        book.refused(Self.zoom, now: 40)
        #expect(book.choice(for: stopped, link: .far, now: 41) == .paused)
        #expect(!book.isDimmed(Self.zoom, now: 100.9))
        #expect(book.choice(for: stopped, link: .far, now: 90) == .paused)
        #expect(book.isDimmed(Self.zoom, now: 101))
        // Từ chối ngay trước khi tạm dừng không giữ nguồn ở lan khi chạy lại.
        var resumed = stopped
        resumed.far?.paused = false
        #expect(book.choice(for: resumed, link: .far, now: 102) == .stream(.far))
        #expect(!book.isDimmed(Self.zoom, now: 500))
        book.refused(Self.camera, now: 500)
        book.keep([])
        #expect(book.choice(for: item, link: .far, now: 501) == .stream(.far))
    }

    @Test("Chép media nhường khi vừa giảm trần, kể cả không LIVE; máy khác không bị ảnh hưởng")
    func throttle() async {
        let limiter = NodeFarMediaThrottle(isLive: false)
        #expect(await limiter.admits(F.nodeA))
        await limiter.setYielding([F.nodeA])
        #expect(await !limiter.admits(F.nodeA))
        #expect(await limiter.admits(F.nodeB))
        await limiter.setYielding([])
        #expect(await limiter.admits(F.nodeA))
        await limiter.setYielding([F.nodeA])
        await limiter.forget(F.nodeA)
        #expect(await limiter.admits(F.nodeA))
    }

    // MARK: - Mô phỏng

    @Test("Kịch bản hình đường xa cho đúng tệp mẫu; 20 hạt giống không vi phạm bất biến, máy nội bộ không đổi gì")
    func simulation() async throws {
        let fixtures = NodeSimulationTests.fixtures
        let text = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-hinh-duong-xa.jsonl"), encoding: .utf8)
        let steps = try NodeScript.parse(text).get()
        let first = await NodeSimulation(steps: steps).run()
        let expected = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-hinh-duong-xa.txt"), encoding: .utf8)
        #expect(first.lines.joined(separator: "\n") + "\n" == expected)
        for seed in UInt64(1)...20 {
            let result = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
            #expect(result.lines.filter { $0.contains(" B nguồn chuyển tiếp") }.count == 2, "hạt giống \(seed)")
            #expect(!result.lines.contains { $0.contains(" B xin hình") && $0.contains("far") })
            #expect(result.lines.contains { $0.contains("hình đường xa camera-chinh: bậc 0") }, "hạt giống \(seed)")
            #expect(result.lines.contains { $0.contains("hình đường xa zoom-1: tạm dừng") }, "hạt giống \(seed)")
        }
        let node = "{\"at\":0,\"op\":\"node\",\"name\":\"A\"}\n"
        for bad in [
            #"{"at":0,"op":"far-cap","node":"A","mbps":3}"#,
            node + #"{"at":0,"op":"far-cap","node":"A","mbps":-1}"#,
            node + #"{"at":0,"op":"far-cap","node":"A"}"#,
            node + #"{"at":0,"op":"congest","node":"A","seconds":99999}"#,
        ] {
            #expect(NodeScript.parse(bad).isFailure)
        }
        #expect(NodeScriptLayer(compact: "pip:zoom-1") == .inset(Self.zoom))
        #expect(NodeScriptLayer(compact: "pip:") == nil)
    }

    /// Giây kể từ `start` tới dòng đầu tiên có một trong các bậc của nguồn chính.
    private static func seconds(_ lines: [String], from start: Double, toLevels levels: ClosedRange<Int>) -> Double? {
        for line in lines {
            let parts = line.split(separator: " ", maxSplits: 1)
            guard let at = parts.first.flatMap({ Double($0) }), at >= start,
                levels.contains(where: { line.contains("hình đường xa camera-chinh: bậc \($0),") })
            else {
                continue
            }
            return at - start
        }
        return nil
    }

    @Test("Đường tụt còn 3 Mb/s lúc nào cũng về 720p trong 5 giây; đường hồi: về 1080p sau khoảng 1 phút")
    func rateTargets() async throws {
        let text = try String(
            contentsOf: NodeSimulationTests.fixtures.appendingPathComponent("kich-ban-hinh-duong-xa.jsonl"),
            encoding: .utf8)
        // Đường 10 Mb/s đang bị đẩy 10,76 Mb/s nên hàng chờ có thể bỏ dữ liệu ngay giây đường tụt; đường 12 Mb/s chưa đầy. Lúc
        // tụt xê dịch quanh các lúc bộ điều tốc vừa tăng, vừa giảm.
        let drop = #"{"at":120,"op":"far-cap","node":"A","mbps":3}"#
        #expect(text.contains(drop))
        for wide in [10, 12] {
            for moment in [100, 110, 115, 116, 117, 118, 119, 119.5, 120, 120.5, 121, 123, 125, 130] {
                let script = text.replacingOccurrences(of: "\"mbps\":10}", with: "\"mbps\":\(wide)}")
                    .replacingOccurrences(of: drop, with: drop.replacingOccurrences(of: "120", with: "\(moment)"))
                let result = await NodeSimulation(steps: try NodeScript.parse(script).get()).run()
                #expect(result.violations.isEmpty, "đường \(wide) Mb/s, tụt lúc \(moment): \(result.violations)")
                let down = try #require(Self.seconds(result.lines, from: moment, toLevels: 0...3))
                #expect(down <= 5, "đường \(wide) Mb/s, tụt lúc \(moment)")
                let up = try #require(Self.seconds(result.lines, from: 240, toLevels: 4...6))
                #expect(up <= 70, "đường \(wide) Mb/s, tụt lúc \(moment)")
            }
        }
    }

    @Test("Khứ hồi đều 300 ms, không mất gói: nhãn yếu nhưng hình lên 1080p và giữ")
    func highRoundTripSimulation() async throws {
        let fixtures = NodeSimulationTests.fixtures
        let text = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-duong-khu-hoi-cao.jsonl"), encoding: .utf8)
        let steps = try NodeScript.parse(text).get()
        let expected = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-duong-khu-hoi-cao.txt"), encoding: .utf8)
        let first = await NodeSimulation(steps: steps).run()
        #expect(first.lines.joined(separator: "\n") + "\n" == expected)
        for seed in UInt64(1)...20 {
            let result = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
            #expect(result.lines.contains { $0.contains("đường A: đường xa, weak, khứ hồi 300.0 ms") })
            #expect(Self.seconds(result.lines, from: 0, toLevels: 6...6) != nil, "hạt giống \(seed)")
            #expect(Self.seconds(result.lines, from: 0, toLevels: 0...3) == nil, "hạt giống \(seed)")
        }
    }

    @Test("Bất biến của mô phỏng: nguồn phụ vào ra tạm dừng quá 2 lần trong một phút là vi phạm")
    func pauseInvariant() {
        func plan(paused: Bool) -> NodeFarInputPlanner.Plan {
            var plan = NodeFarInputPlanner.Plan()
            plan.far[Self.zoom] = NodeInputFar(
                width: 960, height: 540, fps: 15, bitrate: paused ? 0 : 600_000, paused: paused)
            plan.levels[Self.zoom] = paused ? nil : 0
            return plan
        }
        for (gap, isViolated) in [(20.0, true), (31.0, false)] {
            var levels = NodeSimFarLevels()
            var violations: [String] = []
            for index in 0...6 {
                let paused = !index.isMultiple(of: 2)
                violations += levels.note(plan(paused: paused), now: Double(index) * gap).violations
            }
            #expect(violations.isEmpty != isViolated)
            #expect(violations.allSatisfy { $0.contains("vào ra tạm dừng 3 lần") })
        }
    }

    @Test("Mô hình đường: chia đều, tiếng không ứ khi hình ứ; sức chứa 0 thì tiếng ứ")
    func flowModel() {
        var link = NodeSimFarLink(capacity: 1_000_000)
        var drops = 0
        for second in 0..<20 {
            let outcome = link.step(
                video: [Self.camera: 6_000_000, Self.zoom: 2_500_000], audio: 256_000, now: TimeInterval(second))
            drops += outcome.drops
            #expect(!outcome.isAudioLate)
        }
        #expect(drops > 0)
        #expect(abs(link.sentBitsPerSecond(now: 19) - 1_000_000) < 1000)
        link.capacity = 0
        _ = link.step(video: [:], audio: 256_000, now: 20)
        let outcome = link.step(video: [:], audio: 256_000, now: 21)
        #expect(outcome.isAudioLate)
    }
}
