import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// Gom việc bộ nhận camera máy con đưa cho bộ giải nén.
final class UplinkDeliveries: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [(InputSourceID, NodeUplinkReceiverState.Action)] = []

    func add(_ id: InputSourceID, _ action: NodeUplinkReceiverState.Action) {
        lock.withLock { list.append((id, action)) }
    }

    var actions: [NodeUplinkReceiverState.Action] { lock.withLock { list.map(\.1) } }
}

/// Kết nối giả cho `serveUplink`: trả lần lượt các khúc byte rồi `nil`.
actor ChunkSource {
    private var chunks: [[UInt8]]
    private(set) var closed = false

    init(_ chunks: [Data]) {
        self.chunks = chunks.map { Array($0) }
    }

    func next() -> [UInt8]? {
        guard !closed, !chunks.isEmpty else {
            return nil
        }
        return chunks.removeFirst()
    }

    func close() {
        closed = true
    }
}

@Suite("TM.12: camera máy con gửi hình về máy chủ (phần thuần)")
struct NodeUplinkTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    static let key = "3f9a1c2b7d4e5f60"
    static let idA = InputSourceID.nodeCamera(node: NodeFixtures.nodeA, key: key)
    static let item = NodeUplinkItem(id: idA, key: key, width: 1280, height: 720)
    static let sample = NodeUplinks(items: [item])
    static let camera = NodeCameraInfo(
        key: key, name: "Camera cuối phòng", formats: [NodeCameraFormat(width: 1920, height: 1080)])

    static func config(width: Int = 1280, height: Int = 720) -> Data {
        let record = NodeInputRecord.config(
            NodeInputConfig(width: width, height: height, parameterSets: [Data([0x67, 1]), Data([0x68, 2])]), pts: 1)
        return record.flatMap(NodeInputRecordWriter.encode) ?? Data()
    }

    static func frame(_ pts: UInt64, key: Bool) -> Data {
        let record = NodeInputRecord(
            type: .frame, isKeyFrame: key, pts: pts, payload: NodeH264.avcc([Data([key ? 0x65 : 0x41, 0x88])]))
        return NodeInputRecordWriter.encode(record) ?? Data()
    }

    // MARK: - Mã hoá

    @Test("Mã nguồn camera máy con: tiền tố camera-node-, 8 ký tự mã máy con, là camera")
    func identifiers() throws {
        #expect(Self.idA.rawValue == "camera-node-0000000a-" + Self.key)
        #expect(Self.idA.isCamera && Self.idA.isNodeCamera && !InputSourceID("camera-a").isNodeCamera)
        let ref = NodeCameraRef(node: F.nodeA, key: Self.key)
        #expect(ref.node == F.nodeA && ref.sourceID == Self.idA)
        #expect(NodeCameraRef(nodeID: "khong-phai-uuid", key: "a").sourceID == nil)
        #expect(NodeInputItem.isValidID(Self.idA.rawValue))
    }

    @Test("NodeCameraInfo: key soát, tên làm sạch, định dạng ngoài 16...4096 bị bỏ, trùng và quá trần bị cắt")
    func cameraInfo() throws {
        #expect(NodeCameraInfo(key: "A/B", name: "x") == nil)
        #expect(NodeCameraInfo(key: "", name: "x") == nil)
        #expect(NodeCameraInfo(key: String(repeating: "a", count: 33), name: "x") == nil)
        let info = try #require(
            NodeCameraInfo(
                key: "ab12", name: "  Camera\u{0007} \u{202E}giữa  ",
                formats: [
                    NodeCameraFormat(width: 1920, height: 1080), NodeCameraFormat(width: 8, height: 8),
                    NodeCameraFormat(width: 1920, height: 1080), NodeCameraFormat(width: 5000, height: 100),
                ]))
        #expect(info.name == "Camera giữa")
        #expect(info.formats == [NodeCameraFormat(width: 1920, height: 1080)])
        let json = "{\"key\":\"ab\",\"name\":\"C\",\"formats\":[[1280,720],[\"x\"],[640],[1920,1080]]}"
        let decoded = try #require(NodeCoding.decode(NodeCameraInfo.self, from: json))
        #expect(
            decoded.formats == [
                NodeCameraFormat(width: 1280, height: 720), NodeCameraFormat(width: 1920, height: 1080),
            ])
        #expect(
            NodeCoding.encodeLine(decoded) == "{\"formats\":[[1280,720],[1920,1080]],\"key\":\"ab\",\"name\":\"C\"}")
        #expect(NodeCoding.decode(NodeCameraInfo.self, from: "{\"key\":\"../x\"}") == nil)
    }

    @Test("Báo cáo: thiếu cameras giữ nguyên byte cũ; có thì khứ hồi; mục hỏng, share lạ, quá 8 mục khoan dung")
    func report() throws {
        let plain = NodeReport(nodeID: F.nodeA, app: F.app)
        let line = try #require(NodeCoding.encodeLine(plain))
        #expect(!line.contains("cameras") && !line.contains("cameraShare"))
        #expect(NodeCoding.decode(NodeReport.self, from: line) == plain)
        let full = NodeReport(nodeID: F.nodeA, app: F.app, cameras: [Self.camera].compactMap { $0 }, cameraShare: .on)
        let fullLine = try #require(NodeCoding.encodeLine(full))
        #expect(NodeCoding.decode(NodeReport.self, from: fullLine) == full)
        // Mục hỏng bị bỏ riêng; share lạ là nil; báo cáo vẫn đọc.
        var object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        object["cameras"] = [["key": "ok1", "name": "A"], ["key": "x/y"], 7, ["name": "thiếu key"]]
        object["cameraShare"] = "maybe"
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoded = try #require(NodeCoding.decode(NodeReport.self, from: String(decoding: data, as: UTF8.self)))
        #expect(decoded.cameras?.map(\.key) == ["ok1"])
        #expect(decoded.cameraShare == nil)
        let many = (0..<12).compactMap { NodeCameraInfo(key: "k\($0)", name: "") } + [Self.camera].compactMap { $0 }
        let capped = NodeReport(nodeID: F.nodeA, app: F.app, cameras: many + many)
        #expect(capped.cameras?.count == NodeCameraInfo.maxCameras)
        #expect(Set(capped.cameras?.map(\.key) ?? []).count == NodeCameraInfo.maxCameras)
    }

    @Test("Sự kiện uplinks: khứ hồi; mục hỏng (mã không phải camera máy con, key lạ, cỡ, fps, bitrate) bị bỏ riêng")
    func uplinksCoding() throws {
        let line = try #require(NodeCoding.encodeLine(Self.sample))
        #expect(NodeCoding.decode(NodeUplinks.self, from: line) == Self.sample)
        let bad: [NodeUplinkItem] = [
            NodeUplinkItem(id: InputSourceID("camera-a"), key: "ab", width: 1280, height: 720),
            NodeUplinkItem(id: InputSourceID("camera-node-1/2"), key: "ab", width: 1280, height: 720),
            NodeUplinkItem(id: Self.idA, key: "A B", width: 1280, height: 720),
            NodeUplinkItem(id: Self.idA, key: Self.key, width: 8, height: 720),
            NodeUplinkItem(id: Self.idA, key: Self.key, width: 1280, height: 720, fps: 0),
            NodeUplinkItem(id: Self.idA, key: Self.key, width: 1280, height: 720, bitrate: 1),
        ]
        #expect(NodeUplinks(items: bad).items.isEmpty)
        #expect(NodeUplinks(items: [Self.item, Self.item]).items.count == 1)
        let many = (0..<12).map {
            NodeUplinkItem(
                id: InputSourceID.nodeCamera(node: F.nodeA, key: "k\($0)"), key: "k\($0)", width: 64, height: 64)
        }
        #expect(NodeUplinks(items: many).items.count == NodeUplinks.maxItems)
        let lenient =
            "{\"items\":[1,{\"id\":\"\(Self.idA.rawValue)\",\"key\":\"\(Self.key)\",\"width\":1280,"
            + "\"height\":720,\"fps\":30,\"bitrate\":6000000},{\"id\":\"x\"}]}"
        #expect(NodeCoding.decode(NodeUplinks.self, from: lenient) == Self.sample)
        #expect(NodeCoding.decode(NodeUplinks.self, from: "{}") == NodeUplinks.none)
    }

    // MARK: - Kế hoạch

    static func demand(_ node: NodeID, _ key: String, _ rank: NodeUplinkRank) -> NodeUplinkDemand {
        NodeUplinkDemand(id: .nodeCamera(node: node, key: key), camera: NodeCameraRef(node: node, key: key), rank: rank)
    }

    static func state(_ keys: [String], share: NodeCameraShare? = .on, online: Bool = true) -> NodeUplinkNodeState {
        NodeUplinkNodeState(
            online: online, share: share, cameras: keys.compactMap { NodeCameraInfo(key: $0, name: $0) })
    }

    @Test("Kế hoạch: hạng trước, tối đa 2 trên cả hệ thống, lý do giữ lại, chia theo máy con")
    func planner() {
        let nodes: [NodeID: NodeUplinkNodeState] = [
            F.nodeA: Self.state(["a1", "a2", "a3"]),
            F.nodeB: Self.state(["b1"], share: .off),
            F.node(3): Self.state(["c1"], share: .denied),
            F.node(4): Self.state(["d1"], online: false),
        ]
        let demands = [
            Self.demand(F.nodeA, "a3", .preview), Self.demand(F.nodeA, "a1", .keepWarm),
            Self.demand(F.nodeB, "b1", .onAir), Self.demand(F.node(3), "c1", .onAir),
            Self.demand(F.node(4), "d1", .onAir), Self.demand(F.nodeA, "zz", .onAir),
            Self.demand(F.nodeA, "a2", .onAir), Self.demand(F.node(9), "x1", .onAir),
        ]
        let plan = NodeUplinkPlanner.plan(demands: demands, nodes: nodes)
        #expect(
            plan.order == [InputSourceID.nodeCamera(node: F.nodeA, key: "a2"), .nodeCamera(node: F.nodeA, key: "a1")])
        #expect(plan.uplinks(for: F.nodeA).items.map(\.key) == ["a2", "a1"])
        #expect(plan.uplinks(for: F.nodeB) == .none)
        #expect(plan.owners.values.allSatisfy { $0 == F.nodeA })
        let reasons = Dictionary(uniqueKeysWithValues: plan.held.map { ($0.id, $0.reason) })
        #expect(reasons[.nodeCamera(node: F.nodeA, key: "a3")] == .overBudget)
        #expect(reasons[.nodeCamera(node: F.nodeB, key: "b1")] == .shareOff)
        #expect(reasons[.nodeCamera(node: F.node(3), key: "c1")] == .denied)
        #expect(reasons[.nodeCamera(node: F.node(4), key: "d1")] == .nodeOffline)
        #expect(reasons[.nodeCamera(node: F.nodeA, key: "zz")] == .cameraMissing)
        #expect(reasons[.nodeCamera(node: F.node(9), key: "x1")] == .nodeOffline)
        #expect(plan.held.count == 6)
        #expect(plan.sending.map(\.item.key) == ["a2", "a1"])
        // Máy con bản cũ (không có cameraShare) là chưa cho dùng.
        let old = NodeUplinkPlanner.plan(
            demands: [Self.demand(F.nodeA, "a1", .onAir)], nodes: [F.nodeA: Self.state(["a1"], share: nil)])
        #expect(old.held.map(\.reason) == [.shareOff])
    }

    @Test("Kế hoạch ổn định: camera đang gửi không bị camera ngang hạng mới chiếm chỗ; hạng cao hơn thì chiếm")
    func plannerSticky() {
        let nodes = [F.nodeA: Self.state(["a1", "a2", "a3"])]
        let first = NodeUplinkPlanner.plan(
            demands: [Self.demand(F.nodeA, "a2", .keepWarm), Self.demand(F.nodeA, "a3", .keepWarm)], nodes: nodes)
        let sending = Set(first.order)
        let second = NodeUplinkPlanner.plan(
            demands: [
                Self.demand(F.nodeA, "a1", .keepWarm), Self.demand(F.nodeA, "a2", .keepWarm),
                Self.demand(F.nodeA, "a3", .keepWarm),
            ], nodes: nodes, previous: sending)
        #expect(Set(second.order) == sending)
        #expect(second.held.map(\.reason) == [.overBudget])
        let third = NodeUplinkPlanner.plan(
            demands: [
                Self.demand(F.nodeA, "a1", .onAir), Self.demand(F.nodeA, "a2", .keepWarm),
                Self.demand(F.nodeA, "a3", .keepWarm),
            ], nodes: nodes, previous: Set(second.order))
        #expect(third.order.first == .nodeCamera(node: F.nodeA, key: "a1"))
        // Cùng mã nhiều lần: giữ hạng cao nhất.
        let duplicated = NodeUplinkPlanner.plan(
            demands: [Self.demand(F.nodeA, "a1", .preview), Self.demand(F.nodeA, "a1", .onAir)], nodes: nodes,
            budget: 1)
        #expect(duplicated.order.count == 1 && duplicated.held.isEmpty)
        #expect(
            NodeUplinkPlanner.plan(demands: [Self.demand(F.nodeA, "a1", .onAir)], nodes: nodes, budget: 0)
                .held.map(\.reason) == [.overBudget])
    }

    @Test("Cỡ nén: định dạng gần 720p nhất, thu vào 1280×720, chẵn; không có định dạng thì 1280×720")
    func encodeSize() {
        #expect(NodeUplinkPlanner.encodeSize(formats: []) == (1280, 720))
        let fourK = [NodeCameraFormat(width: 3840, height: 2160), NodeCameraFormat(width: 1920, height: 1080)]
        #expect(NodeUplinkPlanner.encodeSize(formats: fourK) == (1280, 720))
        #expect(NodeUplinkPlanner.encodeSize(formats: [NodeCameraFormat(width: 640, height: 480)]) == (640, 480))
        #expect(NodeUplinkPlanner.encodeSize(formats: [NodeCameraFormat(width: 1440, height: 1080)]) == (960, 720))
    }

    // MARK: - Nhận ở máy chủ

    @Test("Bộ nhận: cấu hình, khung khoá, khung, nhịp qua luồng cắt ở mọi vị trí")
    func receiverSplits() {
        let stream =
            Self.config() + Self.frame(2, key: true) + Self.frame(3, key: false)
            + (NodeInputRecordWriter.encode(.heartbeat(pts: 4)) ?? Data())
        for cut in 0...stream.count {
            var state = NodeUplinkReceiverState(now: 0)
            #expect(state.start() == [.requestKeyFrame])
            let actions =
                state.receive(Data(stream.prefix(cut)), now: 1) + state.receive(Data(stream.dropFirst(cut)), now: 1)
            #expect(actions.count == 4, "cắt ở \(cut)")
            guard actions.count == 4, case .configure(let config) = actions[0] else {
                continue
            }
            #expect(config.width == 1280)
            #expect(actions[3] == .heartbeat)
            #expect(!state.isClosed)
        }
    }

    @Test(
        "Bộ nhận: khung trước cấu hình bị bỏ; sau lỗi giải nén xin khung khoá và bỏ khung thường; 3 lỗi liền thì đóng")
    func receiverDecodeFailures() {
        var state = NodeUplinkReceiverState(now: 0)
        #expect(state.receive(Self.frame(1, key: true), now: 0).isEmpty)
        #expect(state.droppedFrames == 1)
        _ = state.receive(Self.config(), now: 0)
        // Chưa có khung khoá: khung thường bị bỏ.
        #expect(state.receive(Self.frame(2, key: false), now: 0).isEmpty)
        #expect(state.receive(Self.frame(3, key: true), now: 0).count == 1)
        #expect(state.receive(Self.frame(4, key: false), now: 0).count == 1)
        #expect(state.decoded(ok: false, now: 0) == [.requestKeyFrame])
        #expect(state.receive(Self.frame(5, key: false), now: 0).isEmpty)
        #expect(state.decoded(ok: false, now: 0) == [.requestKeyFrame])
        #expect(state.decoded(ok: false, now: 0) == [.close(.decodeFailures)])
        #expect(state.isClosed && state.receive(Self.frame(6, key: true), now: 0).isEmpty)
        // Một khung tốt giữa chừng đặt lại đếm lỗi.
        var other = NodeUplinkReceiverState(now: 0)
        _ = other.decoded(ok: false, now: 0)
        _ = other.decoded(ok: false, now: 0)
        #expect(other.decoded(ok: true, now: 0).isEmpty)
        #expect(other.decoded(ok: false, now: 0) == [.requestKeyFrame])
    }

    @Test("Bộ nhận không tin máy con: bản ghi quá 4 MB, rác, cấu hình hỏng hay cỡ lạ, AVCC hỏng, im 10 giây")
    func receiverUntrusted() {
        var huge = NodeUplinkReceiverState(now: 0)
        var header = Data([2, 1, 0, 0, 0, 0, 0, 0, 0, 1])
        NodeInputRecordWriter.appendBigEndian(UInt32(NodeInputRecord.maxPayload + 1), to: &header)
        #expect(huge.receive(header, now: 0) == [.close(.badRecord)])
        var garbage = NodeUplinkReceiverState(now: 0)
        #expect(garbage.receive(Data(repeating: 0xFF, count: 64), now: 0) == [.close(.badRecord)])
        var badConfig = NodeUplinkReceiverState(now: 0)
        let broken =
            NodeInputRecordWriter.encode(NodeInputRecord(type: .config, pts: 0, payload: Data([0, 1]))) ?? Data()
        #expect(badConfig.receive(broken, now: 0) == [.close(.badConfig)])
        for (width, height) in [(8, 720), (1280, 5000)] {
            var odd = NodeUplinkReceiverState(now: 0)
            #expect(odd.receive(Self.config(width: width, height: height), now: 0) == [.close(.badConfig)])
        }
        var avcc = NodeUplinkReceiverState(now: 0)
        _ = avcc.receive(Self.config(), now: 0)
        let cut =
            NodeInputRecordWriter.encode(
                NodeInputRecord(type: .frame, isKeyFrame: true, pts: 1, payload: Data([0, 0, 0, 9, 0x65]))) ?? Data()
        #expect(avcc.receive(cut, now: 0) == [.requestKeyFrame])
        #expect(avcc.receive(cut + cut, now: 0) == [.requestKeyFrame, .close(.decodeFailures)])
        var quiet = NodeUplinkReceiverState(now: 0)
        #expect(quiet.check(now: 9).isEmpty)
        _ = quiet.receive(NodeInputRecordWriter.encode(.heartbeat(pts: 1)) ?? Data(), now: 9)
        #expect(quiet.check(now: 19).isEmpty)
        #expect(quiet.check(now: 19.5) == [.close(.silent)])
        #expect(quiet.check(now: 30).isEmpty)
    }

    // MARK: - Gửi ở máy con

    @Test("Phía gửi: mở camera và nối khi máy chủ cần và camera đang cắm; rút ra thì đóng, cắm lại tự gửi tiếp")
    func sender() {
        var sender = NodeUplinkSenderState()
        #expect(sender.setUplinks(Self.sample, now: 0).isEmpty)
        #expect(sender.setLocalCameras([Self.key], now: 0) == [.openCamera(Self.item), .connect(Self.item)])
        #expect(sender.linkOpened(Self.idA, now: 0.1).isEmpty)
        #expect(sender.streaming == [Self.idA] && sender.openCameras == [Self.item])
        #expect(sender.setLocalCameras([], now: 1) == [.disconnect(Self.idA), .closeCamera(Self.idA)])
        #expect(sender.openCameras.isEmpty)
        #expect(sender.setLocalCameras([Self.key], now: 2) == [.openCamera(Self.item), .connect(Self.item)])
        // Máy chủ đổi cỡ: cấu hình lại camera, giữ kết nối.
        var smaller = Self.item
        smaller.width = 640
        smaller.height = 360
        #expect(sender.setUplinks(NodeUplinks(items: [smaller]), now: 3) == [.openCamera(smaller)])
        #expect(sender.setUplinks(.none, now: 4) == [.disconnect(Self.idA), .closeCamera(Self.idA)])
        #expect(sender.nextDeadline == nil)
        _ = sender.setUplinks(Self.sample, now: 5)
        #expect(sender.stopAll() == [.disconnect(Self.idA), .closeCamera(Self.idA)])
    }

    @Test("Phía gửi: nối lại theo nhịp 0,5 1 2 4 5 giây; 503 chờ Retry-After; bộ nén lỗi thì thử lại sau 30 giây")
    func senderRetries() {
        var sender = NodeUplinkSenderState()
        _ = sender.setLocalCameras([Self.key], now: 0)
        _ = sender.setUplinks(Self.sample, now: 0)
        var now: TimeInterval = 0
        for expected in [0.5, 1, 2, 4, 5, 5] {
            #expect(sender.linkFailed(Self.idA, status: nil, now: now).isEmpty)
            #expect(sender.nextDeadline == now + expected)
            #expect(sender.tick(now: now + expected - 0.01).isEmpty)
            now += expected
            #expect(sender.tick(now: now) == [.connect(Self.item)])
        }
        _ = sender.linkOpened(Self.idA, now: now)
        // Kết nối đứt sau khi đã mở: nhịp bắt đầu lại từ 0,5 giây.
        _ = sender.linkFailed(Self.idA, now: now)
        #expect(sender.nextDeadline == now + 0.5)
        now += 0.5
        _ = sender.tick(now: now)
        _ = sender.linkFailed(Self.idA, status: 503, retryAfter: 7, now: now)
        #expect(sender.nextDeadline == now + 7)
        now += 7
        _ = sender.tick(now: now)
        #expect(sender.encoderFailed(Self.idA, now: now) == [.disconnect(Self.idA), .closeCamera(Self.idA)])
        #expect(sender.nextDeadline == now + NodeUplinkBudget.encoderRetry)
        #expect(sender.tick(now: now + 29).isEmpty)
        #expect(sender.tick(now: now + 30) == [.openCamera(Self.item), .connect(Self.item)])
        // Báo lạ (mã không có, đang không nối) bị bỏ qua.
        #expect(sender.linkOpened(InputSourceID("camera-node-x"), now: 0).isEmpty)
        #expect(sender.linkFailed(InputSourceID("camera-node-x"), now: 0).isEmpty)
    }

    @Test("Lệnh K và đầu yêu cầu, đầu 101")
    func heads() throws {
        #expect(NodeUplinkCommands.wantsKeyFrame(Data([0x00, 0x4B])))
        #expect(!NodeUplinkCommands.wantsKeyFrame(Data([0x4C])))
        let switching = String(decoding: NodeUplinkCommands.switchingHead(), as: UTF8.self)
        #expect(switching.hasPrefix("HTTP/1.1 101 Switching Protocols\r\n"))
        #expect(switching.contains("Upgrade: trinhchieu-input\r\n") && switching.hasSuffix("\r\n\r\n"))
        let token = String(repeating: "a", count: 43)
        let head = try #require(
            NodeUplinkCommands.requestHead(id: Self.idA, token: token, host: "192.0.2.10", port: 8717))
        var parser = HTTPRequestParser(maxBody: 0)
        guard case .request(let request) = parser.feed(Array(head)) else {
            Issue.record("đầu yêu cầu không đọc được")
            return
        }
        #expect(request.method == "POST" && request.path == "/node/uplink/" + Self.idA.rawValue)
        #expect(
            request.headers["upgrade"] == "trinhchieu-input" && request.headers["authorization"] == "Bearer " + token)
        #expect(NodeUplinkCommands.requestHead(id: Self.idA, token: "x\r\nEvil: 1", host: "h", port: 1) == nil)
        #expect(NodeUplinkCommands.requestHead(id: Self.idA, token: token, host: "h\r\n", port: 1) == nil)
        let v6 = try #require(NodeUplinkCommands.requestHead(id: Self.idA, token: token, host: "2001:db8::1", port: 1))
        #expect(String(decoding: v6, as: UTF8.self).contains("Host: [2001:db8::1]:1"))
    }

    // MARK: - Hub, đường, kết nối

    @Test("Hub: chỉ máy con đó nhận uplinks, trùng không phát, rỗng lần đầu bỏ qua; nối mới nhận trong lời chào")
    func hub() async throws {
        let clock = FakeNodeClock()
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        let a = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(), lastEventID: nil, resumeEpoch: nil, now: F.t0))
        let b = try #require(
            await hub.subscribe(
                nodeID: F.nodeB, assignment: NodeAssignment(), lastEventID: nil, resumeEpoch: nil, now: F.t0))
        _ = await hub.takePending(a)
        _ = await hub.takePending(b)
        await hub.setUplinks(.none, for: F.nodeB)
        #expect(await hub.currentUplinks(for: F.nodeB) == nil)
        await hub.setUplinks(Self.sample, for: F.nodeA)
        await hub.setUplinks(Self.sample, for: F.nodeA)
        let sent = await hub.takePending(a)
        #expect(sent.map(\.event) == [NodeEventName.uplinks])
        #expect(NodeCoding.decode(NodeUplinks.self, from: sent[0].data) == Self.sample)
        #expect(await hub.takePending(b).isEmpty)
        #expect(await hub.uplinkItem(Self.idA, for: F.nodeA) == Self.item)
        #expect(await hub.uplinkItem(Self.idA, for: F.nodeB) == nil)
        await hub.unsubscribe(a)
        let again = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(), lastEventID: nil, resumeEpoch: nil, now: F.t0))
        #expect(await hub.takePending(again).map(\.event).contains(NodeEventName.uplinks))
        await hub.setUplinks(.none, for: F.nodeA)
        #expect(await hub.currentUplinks(for: F.nodeA) == NodeUplinks.none)
        await hub.revoke(F.nodeA)
        #expect(await hub.currentUplinks(for: F.nodeA) == nil)
    }

    @Test("Đường /node/uplink/<id>: 401, 405, 400 mã và Upgrade, 413 thân, 404 khi không cần hay của máy con khác")
    func route() async throws {
        let tests = NodeRouterTests()
        let router = tests.makeRouter()
        let tokenA = await tests.pair(router)
        let tokenB = await tests.pair(router, F.nodeB, from: "192.0.2.51")
        let peer = NodePeer(address: "192.0.2.50", isLocal: true)
        let path = "/node/uplink/" + Self.idA.rawValue
        let upgrade = ["upgrade": "trinhchieu-input"]
        func respond(
            _ method: String, _ path: String, token: String?, headers: [String: String] = [:], body: String = ""
        )
            async -> NodeResponse
        {
            await router.respond(
                to: tests.request(method, path, body: body, token: token, headers: headers), from: peer, now: F.t0)
        }
        #expect(await respond("POST", path, token: nil, headers: upgrade).status == 401)
        #expect(await respond("GET", path, token: tokenA, headers: upgrade).status == 405)
        let notNode = await respond("POST", "/node/uplink/camera-a", token: tokenA, headers: upgrade)
        #expect(notNode.status == 400 && tests.text(notNode) == "{\"error\":\"input-id\"}")
        #expect(await respond("POST", "/node/uplink/camera-node-a%2Fb", token: tokenA, headers: upgrade).status == 400)
        let noUpgrade = await respond("POST", path, token: tokenA)
        #expect(noUpgrade.status == 400 && tests.text(noUpgrade) == "{\"error\":\"upgrade\"}")
        #expect(await respond("POST", path, token: tokenA, headers: upgrade, body: "x").status == 413)
        let notWanted = await respond("POST", path, token: tokenA, headers: upgrade)
        #expect(notWanted.status == 404 && tests.text(notWanted) == "{\"error\":\"not-requested\"}")
        await router.hub.setUplinks(Self.sample, for: F.nodeA)
        let ok = await respond("POST", path, token: tokenA, headers: ["upgrade": "TrinhChieu-Input"])
        #expect(ok == .uplink(nodeID: F.nodeA, source: Self.idA))
        #expect(ok.status == 101)
        // Máy con lạ gửi vào nguồn không phải của mình.
        #expect(await respond("POST", path, token: tokenB, headers: upgrade).status == 404)
        // GET /node/scene trả kèm uplinks của chính máy con đó.
        let scene = await respond("GET", "/node/scene", token: tokenA)
        #expect(NodeCoding.decode(NodeSceneSnapshot.self, from: tests.text(scene))?.uplinks == Self.sample)
        let other = await respond("GET", "/node/scene", token: tokenB)
        #expect(!tests.text(other).contains("uplinks"))
    }

    @Test(
        "Bộ nhận dùng chung: 404 nguồn không yêu cầu hay sai máy con, 409 đang có kết nối, 503 quá 2, thay kết nối im")
    func intake() async throws {
        let seconds = FakeSeconds()
        let deliveries = UplinkDeliveries()
        let intake = NodeUplinkIntake(clock: { seconds.now }, deliver: { deliveries.add($0, $1) })
        let idB = InputSourceID.nodeCamera(node: F.nodeB, key: "b1")
        let idC = InputSourceID.nodeCamera(node: F.nodeB, key: "c1")
        guard case .notRequested = await intake.open(Self.idA, from: F.nodeA) else {
            Issue.record("phải 404")
            return
        }
        intake.setRequested([Self.idA: F.nodeA, idB: F.nodeB, idC: F.nodeB])
        guard case .notRequested = await intake.open(Self.idA, from: F.nodeB) else {
            Issue.record("máy con khác phải 404")
            return
        }
        guard case .accept(let first) = await intake.open(Self.idA, from: F.nodeA) else {
            Issue.record("phải nhận")
            return
        }
        guard case .conflict = await intake.open(Self.idA, from: F.nodeA) else {
            Issue.record("phải 409")
            return
        }
        guard case .accept = await intake.open(idB, from: F.nodeB) else {
            Issue.record("phải nhận")
            return
        }
        guard case .busy(let retry) = await intake.open(idC, from: F.nodeB) else {
            Issue.record("phải 503")
            return
        }
        #expect(retry == NodeUplinkBudget.busyRetryAfter)
        // Kết nối cũ im quá 3 giây: kết nối mới của cùng máy con thay nó.
        seconds.advance(4)
        guard case .accept(let second) = await intake.open(Self.idA, from: F.nodeA) else {
            Issue.record("phải thay kết nối im")
            return
        }
        #expect(first.isClosed && !second.isClosed)
        #expect(deliveries.actions.contains(.close(.ended)))
        // Thôi yêu cầu: kết nối đóng.
        intake.setRequested([idB: F.nodeB])
        #expect(second.isClosed)
        #expect(intake.activeSources() == [idB])
        intake.closeAll()
        #expect(intake.activeSources().isEmpty)
    }

    @Test("serveUplink: không có bên nhận 404; nhận thì 101 kèm K rồi đọc bản ghi; dữ liệu rác thì đóng; 409, 503")
    func connection() async throws {
        let none = SentBytes()
        let missing = await NodeConnection.serveUplink(
            Self.idA, nodeID: F.nodeA, uplinks: nil, receive: nil, close: nil, send: { await none.send($0) })
        #expect(missing == .uplink(status: 404, bytes: 0))
        #expect(await none.text.contains("not-requested"))

        let seconds = FakeSeconds()
        let deliveries = UplinkDeliveries()
        let intake = NodeUplinkIntake(clock: { seconds.now }, deliver: { deliveries.add($0, $1) })
        intake.setRequested([Self.idA: F.nodeA])
        let stream = Self.config() + Self.frame(2, key: true) + Self.frame(3, key: false)
        let source = ChunkSource([stream.prefix(5), stream.dropFirst(5)])
        let sent = SentBytes()
        let outcome = await NodeConnection.serveUplink(
            Self.idA, nodeID: F.nodeA, uplinks: intake, receive: { _ in await source.next() },
            close: { await source.close() }, send: { await sent.send($0) })
        #expect(outcome == .uplink(status: 101, bytes: stream.count))
        let text = await sent.text
        #expect(text.hasPrefix("HTTP/1.1 101 Switching Protocols"))
        #expect(await sent.body == Data([NodeUplinkBudget.keyFrameCommand]))
        let actions = deliveries.actions
        #expect(actions.count == 4)
        #expect(actions.last == .close(.ended))
        #expect(intake.activeSources().isEmpty)

        // Rác: đóng ngay, bộ giải nén nhận lý do.
        let junk = ChunkSource([Data(repeating: 0xEE, count: 100), Self.config()])
        let junkOutcome = await NodeConnection.serveUplink(
            Self.idA, nodeID: F.nodeA, uplinks: intake, receive: { _ in await junk.next() }, close: nil,
            send: { _ in true })
        #expect(junkOutcome == .uplink(status: 101, bytes: 100))
        #expect(deliveries.actions.last == .close(.badRecord))

        // Bận, trùng.
        let busy = SentBytes()
        let full = await NodeConnection.serveUplink(
            Self.idA, nodeID: F.nodeA, uplinks: FixedUplinkServing(result: .busy), receive: { _ in nil }, close: nil,
            send: { await busy.send($0) })
        #expect(full == .uplink(status: 503, bytes: 0))
        #expect(await busy.text.contains("Retry-After: 5"))
        let conflict = await NodeConnection.serveUplink(
            Self.idA, nodeID: F.nodeA, uplinks: FixedUplinkServing(result: .conflict), receive: { _ in nil },
            close: nil, send: { _ in true })
        #expect(conflict == .uplink(status: 409, bytes: 0))
    }

    @Test("serveUplink: máy con im thì nhịp kiểm đóng kết nối")
    func connectionSilence() async throws {
        let seconds = FakeSeconds()
        let intake = NodeUplinkIntake(clock: { seconds.now }, deliver: { _, _ in })
        intake.setRequested([Self.idA: F.nodeA])
        let gate = SilentTransport()
        let serving = Task {
            await NodeConnection.serveUplink(
                Self.idA, nodeID: F.nodeA, uplinks: intake, receive: { _ in await gate.receive() },
                close: { await gate.close() }, checkInterval: 0.01, send: { _ in true })
        }
        while intake.activeSources().isEmpty {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        seconds.advance(11)
        let outcome = await serving.value
        #expect(outcome == .uplink(status: 101, bytes: 0))
        #expect(intake.activeSources().isEmpty)
    }

    // MARK: - Máy con: NodeClient

    @Test("NodeClient: uplinks thành việc; khối dồn chỉ gói cuối; tin hỏng đếm; thu hồi, máy chủ mở lại thì rỗng")
    func client() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        #expect(
            harness.send(.streamBytes(stream, H.sse([(3, "uplinks", H.json(Self.sample))]))).uplinks == [Self.sample])
        let block = harness.send(
            .streamBytes(
                stream, H.sse([(4, "uplinks", H.json(NodeUplinks.none)), (5, "uplinks", H.json(Self.sample))])))
        #expect(block.uplinks == [Self.sample])
        let before = harness.client.ignoredEvents
        harness.send(.streamBytes(stream, H.sse([(6, "uplinks", "[]")])))
        #expect(harness.client.ignoredEvents == before + 1)
        let restarted = harness.send(.streamBytes(stream, H.sse([(1, "hello", H.helloJSON(epoch: F.epochB))])))
        #expect(restarted.uplinks == [NodeUplinks.none])
        harness.send(.streamBytes(stream, H.sse([(2, "uplinks", H.json(Self.sample))])))
        let revoked = harness.send(.streamBytes(stream, H.sse([(3, "revoked", "{}")])))
        #expect(revoked.uplinks == [NodeUplinks.none])
        // resync: lấy lại từ GET /node/scene.
        var other = ClientHarness()
        let otherStream = other.online()
        let asked = other.send(.streamBytes(otherStream, H.sse([(3, "resync", #"{"state":1}"#)])))
        let request = try #require(asked.requests.first { $0.path == "/node/scene" })
        let body = H.json(NodeSceneSnapshot(epoch: F.epochA, scenes: [], uplinks: Self.sample))
        #expect(other.send(.response(request.id, status: 200, headers: [:], body: body)).uplinks == [Self.sample])
        // Đầu yêu cầu gửi camera dùng mã thiết bị và máy chủ đang nối.
        let head = String(decoding: other.client.uplinkRequestHead(Self.idA) ?? Data(), as: UTF8.self)
        #expect(head.hasPrefix("POST /node/uplink/" + Self.idA.rawValue) && head.contains("Bearer " + H.token))
        #expect(ClientHarness().client.uplinkRequestHead(Self.idA) == nil)
    }

    @Test("NodeClient: mất máy chủ quá 10 giây thì thôi gửi camera; nối lại kịp thì giữ")
    func clientHold() {
        var harness = ClientHarness()
        let stream = harness.online()
        harness.send(.streamBytes(stream, H.sse([(3, "uplinks", H.json(Self.sample))])))
        var effects = harness.send(.streamClosed(stream))
        var waited: TimeInterval = 0
        var cleared: TimeInterval?
        for _ in 0..<12 {
            #expect(effects.uplinks.isEmpty || cleared == nil)
            if !effects.uplinks.isEmpty {
                cleared = waited
                break
            }
            let delay =
                effects.compactMap { effect -> TimeInterval? in
                    if case .setTimer(.reconnect, let after) = effect {
                        return after
                    }
                    return nil
                }.last ?? 5
            waited += delay
            effects = harness.send(.timerFired(.reconnect), after: delay)
            // Máy chủ không trả lời: luồng hỏng ngay.
            if let opened = effects.streams.last {
                effects += harness.send(.requestFailed(opened.id))
            }
        }
        let after = try? #require(cleared)
        #expect((after ?? 0) >= NodeClient.uplinkHold && (after ?? 99) < NodeClient.uplinkHold + 6)
        // Nối lại sớm: không ra rỗng.
        var quick = ClientHarness()
        let quickStream = quick.online()
        quick.send(.streamBytes(quickStream, H.sse([(3, "uplinks", H.json(Self.sample))])))
        let closed = quick.send(.streamClosed(quickStream))
        #expect(closed.uplinks.isEmpty)
        let retry = quick.send(.timerFired(.reconnect), after: 0.5)
        #expect(retry.uplinks.isEmpty)
    }

    @Test("NodeClient: báo cáo mang cameraShare và cameras chỉ khi bật; chưa báo thì báo cáo như cũ")
    func clientReport() throws {
        var harness = ClientHarness()
        _ = harness.online()
        // Lấy báo cáo kế tiếp: báo cáo cũ quá 5 giây bị bỏ, nên chờ 6 giây là chắc có cái mới.
        func nextReport(_ harness: inout ClientHarness) throws -> NodeReport {
            let fired = harness.send(.timerFired(.report), after: 6)
            let request = try #require(fired.requests.first { $0.path == "/node/report" })
            harness.send(.response(request.id, status: 200, headers: [:], body: "{\"result\":\"ok\"}"))
            return try #require(NodeCoding.decode(NodeReport.self, from: request.body))
        }
        let plain = try nextReport(&harness)
        #expect(plain.cameraShare == nil && plain.cameras == nil)
        #expect(NodeCoding.encodeLine(plain)?.contains("camera") == false)
        let cameras = [Self.camera].compactMap { $0 }
        harness.send(.camerasChanged(share: .on, cameras: cameras), after: 0.5)
        let report = try nextReport(&harness)
        #expect(report.cameraShare == .on && report.cameras == cameras)
        harness.send(.camerasChanged(share: .denied, cameras: cameras), after: 0.5)
        let deniedReport = try nextReport(&harness)
        #expect(deniedReport.cameraShare == .denied && deniedReport.cameras == nil)
    }

    @Test("Máy con bản cũ bỏ qua sự kiện uplinks; máy chủ bản cũ không gửi: không ra việc")
    func oldNode() {
        #expect(NodeEventName.all.contains(NodeEventName.uplinks))
        var harness = ClientHarness()
        let stream = harness.online()
        let effects = harness.send(.streamBytes(stream, H.sse([(3, "uplinksV2", H.json(Self.sample))])))
        #expect(effects.uplinks.isEmpty && harness.client.phase == .online)
    }

    // MARK: - Mô phỏng

    @Test("Kịch bản camera máy con cho đúng tệp mẫu; 20 hạt giống không vi phạm bất biến")
    func simulation() async throws {
        let fixtures = NodeSimulationTests.fixtures
        let text = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-camera-may-con.jsonl"), encoding: .utf8)
        let steps = try NodeScript.parse(text).get()
        let first = await NodeSimulation(steps: steps).run()
        let expected = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-camera-may-con.txt"), encoding: .utf8)
        #expect(first.lines.joined(separator: "\n") + "\n" == expected)
        #expect(first.violations.isEmpty)
        #expect(first.lines.contains { $0.contains("(overBudget)") })
        #expect(first.lines.contains { $0.contains("(shareOff)") })
        for seed in UInt64(1)...20 {
            let result = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
            // Cuối kịch bản không còn camera nào mở.
            #expect(result.lines.last { $0.contains("tắt camera") } != nil, "hạt giống \(seed)")
        }
        #expect(
            NodeScript.parse("{\"at\":0,\"op\":\"cameras\",\"node\":\"X\",\"share\":\"on\"}").isFailure)
        #expect(
            NodeScript.parse(
                "{\"at\":0,\"op\":\"node\",\"name\":\"A\"}\n{\"at\":1,\"op\":\"camera-demand\",\"demand\":[{\"node\":\"A\",\"key\":\"a\",\"rank\":\"x\"}]}"
            ).isFailure)
    }
}

/// Bên nhận luôn trả một kết quả cố định.
struct FixedUplinkServing: NodeUplinkServing {
    enum Fixed: Sendable {
        case busy
        case conflict
    }

    var result: Fixed

    func open(_ source: InputSourceID, from nodeID: NodeID) async -> NodeUplinkOpenResult {
        switch result {
        case .busy: .busy(retryAfter: 5)
        case .conflict: .conflict
        }
    }
}

/// Kết nối không bao giờ có byte, tới khi bị đóng.
actor SilentTransport {
    private var waiter: CheckedContinuation<[UInt8]?, Never>?
    private var closed = false

    func receive() async -> [UInt8]? {
        guard !closed else {
            return nil
        }
        return await withCheckedContinuation { waiter = $0 }
    }

    func close() {
        closed = true
        waiter?.resume(returning: nil)
        waiter = nil
    }
}

extension Result {
    var isFailure: Bool {
        if case .failure = self {
            return true
        }
        return false
    }
}

extension [NodeClientEffect] {
    var uplinks: [NodeUplinks] {
        compactMap {
            if case .uplinks(let value) = $0 {
                return value
            }
            return nil
        }
    }
}

@Suite("TM.12: chữ giao diện camera máy con")
struct NodeUplinkTextTests {
    @Test("Dòng Camera của máy con theo mẫu, nhãn trễ, cảnh báo theo lý do, dòng đang gửi ở máy con")
    func texts() {
        let elgato = NodeHostText.CameraEntry(name: "Elgato Cam Link 4K", source: "Camera phòng phụ", sending: true)
        let facetime = NodeHostText.CameraEntry(name: "Camera FaceTime HD", source: nil, sending: false)
        #expect(NodeHostText.cameraFact(share: nil, cameras: [elgato]) == nil)
        let off = NodeHostText.cameraFact(share: .off, cameras: [elgato])
        #expect(off?.text == "Chưa cho dùng camera. Bật ở cửa sổ Chế độ máy con trên máy đó." && off?.kind == .idle)
        let denied = NodeHostText.cameraFact(share: .denied, cameras: [])
        #expect(denied?.text == "macOS chưa cho dùng camera trên máy đó" && denied?.kind == .warn)
        let on = NodeHostText.cameraFact(share: .on, cameras: [facetime, elgato])
        #expect(on?.lead == "2 camera · đang gửi 1:" && on?.kind == .sending)
        #expect(on?.text == "Elgato Cam Link 4K, dùng làm “Camera phòng phụ” · Camera FaceTime HD chưa thêm")
        let idle = NodeHostText.cameraFact(share: .on, cameras: [facetime])
        #expect(idle?.lead == "1 camera:" && idle?.kind == .idle)
        #expect(NodeHostText.cameraFact(share: .on, cameras: [])?.lead == "")
        #expect(NodeHostText.nodeCameraDetail(nodeName: "Máy bục") == "Máy bục · trễ khoảng 0,1 đến 0,2 giây")
        let reasons: [NodeUplinkHoldReason] = [.overBudget, .nodeOffline, .shareOff, .denied, .cameraMissing]
        let lines = reasons.map { NodeHostText.uplinkHeldWarning($0, camera: "Cam bục", node: "Máy bục") }
        #expect(Set(lines).count == reasons.count && lines.allSatisfy { $0.contains("Cam bục") })
        #expect(lines[0].contains("Quá 2 camera"))
        #expect(NodeModeText.uplinkLine([]) == nil)
        let line = NodeModeText.uplinkLine([.init(name: "Elgato Cam Link 4K", height: 720, fps: 30)])
        #expect(line?.lead == "Đang gửi camera: Elgato Cam Link 4K")
        #expect(line?.detail == "720p 30 · máy chủ đang dùng")
        #expect(NodeModeText.cameraState(sending: true) == "Đang gửi")
        #expect(NodeModeText.cameraState(sending: false) == "Tắt · máy chủ chưa cần")
        #expect(NodeModeText.cameraDeniedLine == "macOS chưa cho Hệ thống dùng camera.")
    }
}

@Suite("TM.12: máy con đọc trả lời của đường uplink")
struct NodeUplinkResponseTests {
    @Test("101 kèm lệnh K liền sau, cắt byte ở mọi vị trí")
    func switching() {
        var whole = NodeUplinkCommands.switchingHead()
        whole.append(NodeUplinkBudget.keyFrameCommand)
        for cut in 0...whole.count {
            var parser = NodeUplinkResponse()
            let first = parser.feed(Data(whole.prefix(cut)))
            let result = first == .needMore ? parser.feed(Data(whole.dropFirst(cut))) : first
            // Cắt đúng sau phần đầu: lệnh K tới ở khúc sau, bên gọi đọc nó như lệnh (không qua bộ đọc này nữa).
            let rest = cut == whole.count - 1 ? Data() : Data([NodeUplinkBudget.keyFrameCommand])
            #expect(result == .head(status: 101, retryAfter: nil, rest: rest))
        }
    }

    @Test("503 có Retry-After, 404, dòng trạng thái hỏng, phần đầu quá dài")
    func errors() {
        var busy = NodeUplinkResponse()
        let reply = busy.feed(Data("HTTP/1.1 503 Service Unavailable\r\nRetry-After: 5\r\n\r\n{}".utf8))
        #expect(reply == .head(status: 503, retryAfter: 5, rest: Data("{}".utf8)))
        #expect(busy.feed(Data("x".utf8)) == .broken)
        var missing = NodeUplinkResponse()
        #expect(
            missing.feed(Data("HTTP/1.1 404 Not Found\r\n\r\n".utf8))
                == .head(status: 404, retryAfter: nil, rest: Data()))
        var junk = NodeUplinkResponse()
        #expect(junk.feed(Data("SSH-2.0 xin chào\r\n\r\n".utf8)) == .broken)
        var long = NodeUplinkResponse()
        #expect(long.feed(Data(repeating: 0x41, count: NodeUplinkResponse.maxHead + 1)) == .broken)
        var empty = NodeUplinkResponse()
        #expect(empty.feed(Data()) == .needMore)
    }
}

@Suite("TM.12m: chữ camera máy con ở máy chủ")
struct NodeCameraHostTextTests {
    @Test("Thẻ camera máy con theo lý do giữ, đang gửi, có khung")
    func cardState() {
        let lost = NodeHostText.nodeCameraCardState(
            held: .nodeOffline, sending: false, receiving: false, hasFrame: true, camera: "Elgato")
        #expect(lost.text == "Máy con mất liên lạc · giữ khung cuối")
        #expect(lost.tone == .waiting)
        #expect(
            NodeHostText.nodeCameraCardState(held: nil, sending: false, receiving: false, hasFrame: false, camera: "")
                .text == "Sẵn sàng · camera máy con")
        let running = NodeHostText.nodeCameraCardState(
            held: nil, sending: true, receiving: true, hasFrame: true, camera: "Elgato")
        #expect(running == .init(text: "Đang bắt · Elgato", tone: .running))
        #expect(
            NodeHostText.nodeCameraCardState(
                held: .overBudget, sending: false, receiving: false, hasFrame: false, camera: "x"
            ).text == "Đang dùng hết 2 camera máy con")
    }

    @Test("Ghi chú danh sách, tiêu đề nhóm, dòng mất liên lạc")
    func notes() {
        #expect(NodeHostText.nodeCameraListNote(unavailable: []) == "Tối đa 2 camera máy con gửi về cùng lúc.")
        #expect(
            NodeHostText.nodeCameraListNote(unavailable: ["Máy A", "Máy B"])
                == "Máy A, Máy B chưa cho dùng camera: bật ở cửa sổ Chế độ máy con trên máy đó. Tối đa 2 camera máy con gửi về cùng lúc."
        )
        #expect(
            NodeHostText.cameraHeaderDetail(count: 3, viaNode: 1)
                == "luôn sẵn sàng · tối đa 2 camera · 3 camera · 1 qua máy con")
        #expect(NodeHostText.cameraHeaderDetail(count: 2, viaNode: 0) == "luôn sẵn sàng · tối đa 2 camera · 2 camera")
        let note = NodeHostText.nodeCameraLostNote(node: "Máy A", camera: "Camera phòng phụ", seconds: 18)
        #expect(note.title == "Máy con “Máy A” mất liên lạc 18 giây.")
    }
}
