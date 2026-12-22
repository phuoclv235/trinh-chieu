import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.14: đo và xếp hạng đường nối")
struct NodeLinkStatsTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    // MARK: - Đo

    @Test("Trung vị, dao động, mất gói; cửa sổ 16 mẫu và 60 lượt")
    func meter() throws {
        var meter = NodeLinkMeter()
        #expect(meter.stats(now: 0) == nil)
        for value in [0.04, 0.05, 0.03] {
            meter.answered(roundTrip: value)
        }
        meter.lost()
        var stats = try #require(meter.stats(now: 0))
        #expect(abs(stats.roundTrip - 0.04) < 1e-9)
        #expect(abs(stats.jitter - 0.015) < 1e-9)
        #expect(stats.lossPercent == 25)
        #expect(stats.lostRecent == 1 && stats.lostInRow == 1)
        // 16 mẫu mới đẩy hết mẫu cũ; lượt mất còn trong cửa sổ 60 lượt.
        for _ in 0..<16 {
            meter.answered(roundTrip: 0.1)
        }
        stats = try #require(meter.stats(now: 0))
        #expect(abs(stats.roundTrip - 0.1) < 1e-9)
        #expect(stats.jitter < 1e-9)
        #expect(stats.lossPercent == 5)
        #expect(stats.lostRecent == 1 && stats.lostInRow == 0)
        for _ in 0..<43 {
            meter.answered(roundTrip: 0.1)
        }
        #expect(meter.stats(now: 0)?.lostRecent == 1)
        meter.answered(roundTrip: 0.1)
        #expect(meter.stats(now: 0)?.lossPercent == 0)
        #expect(meter.stats(now: 0)?.lostRecent == 0)
        meter.reset()
        #expect(meter.stats(now: 0) == nil)
    }

    @Test("Mẫu quá 2 giây hay hỏng tính là mất, không vào khứ hồi; lần đứng quên sau 60 giây")
    func meterLimits() {
        var meter = NodeLinkMeter()
        for value in [2.5, .nan, .infinity, -1] {
            meter.answered(roundTrip: value)
        }
        #expect(meter.stats(now: 0) == NodeLinkStats(lossPercent: 100, lostRecent: 4, lostInRow: 4))
        meter.stalled(now: 10)
        meter.stalled(now: 40)
        meter.stalled(now: .nan)
        #expect(meter.stats(now: 45)?.stalls == 2)
        #expect(meter.stats(now: 75)?.stalls == 1)
        #expect(meter.stats(now: 100)?.stalls == 0)
        for _ in 0..<1000 {
            meter.stalled(now: 100)
        }
        #expect(meter.stats(now: 100)?.stalls == NodeLinkMeter.maxStalls)
    }

    // MARK: - Xếp hạng

    @Test("Ngưỡng yếu: đúng biên là tốt, quá biên là yếu; mất liên lạc là down")
    func thresholds() {
        func grade(_ stats: NodeLinkStats, _ health: NodeLinkHealth = .online) -> NodeLinkGrade {
            NodeLinkGrading.grade(stats, health: health, previous: .good, sinceChange: 0)
        }
        let edge = NodeLinkStats(
            roundTrip: 0.25, jitter: 0.06, lossPercent: 100, lostRecent: 2, lostInRow: 1, stalls: 2)
        #expect(grade(edge) == .good)
        #expect(grade(NodeLinkStats(roundTrip: 0.251)) == .weak)
        #expect(grade(NodeLinkStats(jitter: 0.061)) == .weak)
        #expect(grade(NodeLinkStats(lostRecent: 3)) == .weak)
        #expect(grade(NodeLinkStats(lostInRow: 2)) == .weak)
        #expect(grade(NodeLinkStats(stalls: 3)) == .weak)
        #expect(grade(NodeLinkStats(), .lagging) == .good)
        #expect(grade(NodeLinkStats(), .offline) == .down)
    }

    @Test(
        "Một lượt mất đơn lẻ không bao giờ làm đường yếu, ở bất cứ lúc nào; hai lượt liền hay ba lượt rải rác thì yếu")
    func isolatedLoss() throws {
        for position in 0..<70 {
            var meter = NodeLinkMeter()
            for index in 0..<70 {
                if index == position {
                    meter.lost()
                } else {
                    meter.answered(roundTrip: 0.04)
                }
                #expect(!NodeLinkGrading.isWeak(try #require(meter.stats(now: 0))), "\(position) \(index)")
            }
        }
        var pair = NodeLinkMeter()
        for _ in 0..<20 {
            pair.answered(roundTrip: 0.04)
        }
        pair.lost()
        pair.lost()
        #expect(NodeLinkGrading.isWeak(try #require(pair.stats(now: 0))))
        pair.answered(roundTrip: 0.04)
        #expect(!NodeLinkGrading.isWeak(try #require(pair.stats(now: 0))))
        pair.lost()
        #expect(NodeLinkGrading.isWeak(try #require(pair.stats(now: 0))))
    }

    @Test("Luồng đứng: trễ thêm quá 0,5 giây so với lúc gửi; nguồn đứng yên, dồn cục, giờ máy chủ lùi thì không")
    func streamStall() {
        var detector = NodeStreamStallDetector()
        var results: [Bool] = []
        for (pts, now) in [
            (1_000, 10), (1_033, 10.04), (3_033, 12.05), (3_066, 12.7), (3_099, 12.71), (2_000, 12.75), (2_033, 13.4),
            (2_066, .nan), (2_100, 13.45),
        ] as [(UInt64, TimeInterval)] {
            results.append(detector.received(pts: pts, now: now))
        }
        #expect(results == [false, false, false, true, false, false, true, false, false])
    }

    @Test("Về tốt chỉ sau 20 giây liền sạch; dấu hiệu yếu xen giữa đếm lại; sau mất liên lạc cũng chờ")
    func hysteresis() {
        var tracker = NodeLinkGradeTracker()
        let bad = NodeLinkStats(roundTrip: 0.3)
        let fine = NodeLinkStats(roundTrip: 0.04)
        func at(_ seconds: TimeInterval, _ stats: NodeLinkStats, _ health: NodeLinkHealth = .online) -> NodeLinkGrade {
            tracker.update(stats, health: health, now: F.t0 + seconds)
        }
        #expect(at(0, fine) == .good)
        #expect(at(1, bad) == .weak)
        #expect(at(2, fine) == .weak)
        #expect(at(20, bad) == .weak)
        #expect(at(22, fine) == .weak)
        #expect(at(41.9, fine) == .weak)
        #expect(at(42, fine) == .good)
        #expect(at(50, fine, .offline) == .down)
        #expect(at(60, fine) == .weak)
        #expect(at(80, fine) == .good)
    }

    @Test("Ngưỡng sức khoẻ theo đường nối: nội bộ 3 và 10 giây, đường xa 5 và 15 giây")
    func health() {
        for (seconds, lan, far) in [
            (2.9, NodeLinkHealth.online, NodeLinkHealth.online), (3, .lagging, .online), (5, .lagging, .lagging),
            (10, .offline, .lagging), (15, .offline, .offline), (.infinity, .offline, .offline),
        ] {
            #expect(NodeLinkHealth.health(secondsSinceLastHeard: seconds) == lan)
            #expect(NodeLinkHealth.health(secondsSinceLastHeard: seconds, link: .far) == far)
        }
        #expect(NodeClient.requestTimeout(.lan) == 5)
        #expect(NodeClient.requestTimeout(.far) == 8)
    }

    // MARK: - Tương thích ngược

    @Test("config: mạng nội bộ giữ từng byte cũ; đường xa thêm link; thiếu, lạ là lan")
    func optionsCoding() throws {
        #expect(NodeCoding.encodeLine(NodeOptions()) == #"{"audio":false,"onMasterExit":"hold"}"#)
        var far = NodeOptions(audio: true)
        far.link = .far
        let line = try #require(NodeCoding.encodeLine(far))
        #expect(line == #"{"audio":true,"link":"far","onMasterExit":"hold"}"#)
        #expect(NodeCoding.decode(NodeOptions.self, from: line) == far)
        for json in ["{}", #"{"link":"ve-tinh"}"#, #"{"link":3}"#, #"{"link":null}"#] {
            #expect(NodeCoding.decode(NodeOptions.self, from: json)?.link == .lan)
        }
    }

    @Test("Báo cáo: không có link thì giữ từng byte cũ; link hỏng không làm hỏng báo cáo; số ngoài khoảng bị kẹp")
    func reportCoding() throws {
        let plain = NodeReport(nodeID: F.nodeA, app: F.app)
        let plainLine = try #require(NodeCoding.encodeLine(plain))
        #expect(!plainLine.contains("\"link\""))
        #expect(NodeCoding.decode(NodeReport.self, from: plainLine)?.link == nil)
        var measured = plain
        measured.link = NodeLinkStats(
            roundTrip: 0.5, jitter: 0.25, lossPercent: 1.5, lostRecent: 1, lostInRow: 1, stalls: 2)
        let line = try #require(NodeCoding.encodeLine(measured))
        let part = #""link":{"jitter":0.25,"lossPercent":1.5,"lostInRow":1,"lostRecent":1,"roundTrip":0.5,"stalls":2},"#
        #expect(line.contains(part))
        #expect(line.replacingOccurrences(of: part, with: "") == plainLine)
        #expect(NodeCoding.decode(NodeReport.self, from: line) == measured)
        func read(_ json: String) -> NodeReport? {
            NodeCoding.decode(NodeReport.self, from: line.replacingOccurrences(of: part, with: "\"link\":\(json),"))
        }
        #expect(read("7") == plain)
        #expect(
            read(#"{"jitter":"x","lossPercent":900,"roundTrip":-4,"stalls":-1}"#)?.link
                == NodeLinkStats(lossPercent: 100))
        #expect(read(#"{"lostInRow":"x","lostRecent":-3,"roundTrip":0.5}"#)?.link == NodeLinkStats(roundTrip: 0.5))
        #expect(NodeLinkStats(roundTrip: .nan, jitter: .infinity, lossPercent: -.infinity) == NodeLinkStats())
    }

    @Test("Danh sách máy con đã ghép: mạng nội bộ giữ từng byte cũ; far lưu rồi đọc lại; giá trị lạ là lan")
    func archiveCoding() throws {
        var node = PairedNode(id: F.nodeA, name: "Máy sảnh", pairedAt: F.t0, lastSeen: F.t0)
        let lan = NodeRegistryArchive(nodes: [.init(node: node, token: H.token)]).encoded()
        #expect(!lan.contains("\"link\""))
        #expect(NodeRegistryArchive.decode(lan).nodes.first?.node.link == .lan)
        node.link = .far
        let far = NodeRegistryArchive(nodes: [.init(node: node, token: H.token)]).encoded()
        #expect(far.replacingOccurrences(of: #""link":"far","#, with: "") == lan)
        #expect(NodeRegistryArchive.decode(far).nodes.first?.node == node)
        let odd = far.replacingOccurrences(of: #""link":"far""#, with: #""link":[1]"#)
        #expect(NodeRegistryArchive.decode(odd).nodes.first?.node.link == .lan)
    }

    // MARK: - Tốc độ đang gửi

    @Test("NodeSendMeter: cửa sổ trượt 5 giây, giờ lùi hay số lạ không sập")
    func sendMeter() {
        var meter = NodeSendMeter()
        #expect(meter.bitsPerSecond(now: 0) == 0)
        for step in 0..<100 {
            meter.record(bytes: 90_000, now: 100 + Double(step) * 0.1)
        }
        // 0,9 MB mỗi giây là 7,2 Mb/s.
        #expect(abs(meter.bitsPerSecond(now: 109.9) - 7_200_000) < 7_200_000 * 0.05)
        #expect(meter.bitsPerSecond(now: 112.4) < 4_500_000)
        #expect(meter.bitsPerSecond(now: 115.5) == 0)
        meter.record(bytes: 1_000, now: 10)
        #expect(meter.bitsPerSecond(now: 10) == 1_600)
        meter.record(bytes: .max, now: 10)
        meter.record(bytes: .max, now: 10)
        meter.record(bytes: -5, now: 10)
        meter.record(bytes: 5, now: .nan)
        #expect(meter.bitsPerSecond(now: 10).isFinite)
        #expect(meter.bitsPerSecond(now: .infinity) == 0)
    }

    // MARK: - Hub, bảng đường

    private func makeRouter() -> NodeRouter {
        NodeConnectionTests().makeRouter()
    }

    private func open(_ router: NodeRouter, _ token: String, _ link: NodeLink) async -> String {
        let request = NodeConnectionTests().request("GET", "/node/events", token: token)
        let address = link == .far ? "10.8.0.12" : "192.168.1.50"
        let peer = NodePeer(address: address, isLocal: true, link: link)
        guard case .eventStream(_, let subscription) = await router.respond(to: request, from: peer, now: F.t0) else {
            return ""
        }
        return await router.hub.takePending(subscription).map(\.text).joined()
    }

    @Test("Ghép từ đường xa: yêu cầu và máy đã ghép mang far; nối lại từ mạng nội bộ thì về lan và báo config")
    func pairingLink() async throws {
        let router = makeRouter()
        let body = try #require(
            NodeCoding.encodeLine(NodePairBody(nodeID: F.nodeA, name: "Máy phòng phụ", code: "123456", app: F.app)))
        let request = HTTPRequest(method: "POST", path: "/node/pair", headers: [:], body: Array(body.utf8))
        let far = NodePeer(address: "10.8.0.12", isLocal: true, link: .far)
        #expect(await router.respond(to: request, from: far, now: F.t0).status == 202)
        let pending = try #require(await router.registry.pendingRequests(now: F.t0).first)
        #expect(pending.link == .far)
        #expect(pending.address == "10.8.0.12")
        _ = await router.registry.approve(requestID: pending.requestID, typedCode: "123456", now: F.t0)
        #expect(await router.registry.node(F.nodeA)?.link == .far)
        guard
            case .approved(let token, _, _) = await router.registry.pollPairing(
                requestID: pending.requestID, now: F.t0)
        else {
            Issue.record("chưa ghép")
            return
        }
        #expect(await open(router, token, .far).contains(#""link":"far""#))
        #expect(await router.hub.link(of: F.nodeA) == .far)
        let back = await open(router, token, .lan)
        // Máy con phải biết đã về mạng nội bộ dù máy chủ chưa đặt tuỳ chọn nào.
        #expect(back.contains("event: config") && !back.contains("\"link\""))
        #expect(await router.registry.node(F.nodeA)?.link == .lan)
        #expect(await router.hub.link(of: F.nodeA) == .lan)
        #expect(await router.hub.currentOptions(for: F.nodeA) == NodeOptions())
    }

    @Test(
        "Tối đa 3 yêu cầu ghép từ đường xa cùng lúc; mạng nội bộ không bị chiếm chỗ hay bị đẩy; duyệt, từ chối trả chỗ")
    func pendingFarCap() async throws {
        let router = makeRouter()
        func ask(_ nodeID: NodeID, from address: String, _ link: NodeLink, at seconds: TimeInterval) async throws
            -> NodeResponse
        {
            let body = try #require(
                NodeCoding.encodeLine(NodePairBody(nodeID: nodeID, name: "Máy", code: "123456", app: F.app)))
            let request = HTTPRequest(method: "POST", path: "/node/pair", headers: [:], body: Array(body.utf8))
            return await router.respond(
                to: request, from: NodePeer(address: address, isLocal: true, link: link), now: F.t0 + seconds)
        }
        let far = (0..<4).map { _ in NodeID(UUID()) }
        #expect(try await ask(NodeID(UUID()), from: "192.168.1.60", .lan, at: 0).status == 202)
        for index in 0..<3 {
            #expect(try await ask(far[index], from: "10.8.0.\(index)", .far, at: 1).status == 202)
        }
        let fourth = try await ask(far[3], from: "10.8.0.9", .far, at: 60)
        #expect(fourth.status == 429 && fourth.headers["Retry-After"] == "30")
        // Cùng máy gửi lại thì thay yêu cầu cũ của nó.
        #expect(try await ask(far[0], from: "10.8.0.0", .far, at: 61).status == 202)
        for index in 0..<4 {
            #expect(try await ask(NodeID(UUID()), from: "192.168.1.7\(index)", .lan, at: 62).status == 202)
        }
        var waiting = await router.registry.pendingRequests(now: F.t0 + 63)
        #expect(waiting.count == 8)
        // Danh sách đầy: từ chối một máy ở xa thì máy ở xa khác vào được; yêu cầu nội bộ cũ nhất vẫn còn.
        let lan = waiting.filter { $0.link == .lan }.map(\.requestID)
        let removed = try #require(waiting.first { $0.link == .far })
        await router.registry.deny(requestID: removed.requestID)
        #expect(try await ask(NodeID(UUID()), from: "192.168.1.80", .lan, at: 64).status == 202)
        #expect(try await ask(far[3], from: "10.8.0.9", .far, at: 100).status == 202)
        waiting = await router.registry.pendingRequests(now: F.t0 + 101)
        #expect(waiting.count == 8)
        #expect(Set(lan).isSubset(of: waiting.map(\.requestID)))
        #expect(waiting.filter { $0.link == .far }.count == 2)
    }

    @Test(
        "Máy chủ mở lại: máy con lưu far hiện đường xa ngay khi chưa nối, dùng ngưỡng 15 giây; nối lại từ LAN thì về lan"
    )
    func restoreLink() async {
        let router = makeRouter()
        let token = await NodeConnectionTests().pair(router)
        await router.registry.setLink(.far, for: F.nodeA)
        let archive = await router.registry.archive
        let next = makeRouter()
        await next.registry.load(archive)
        await next.hub.restore(await next.registry.nodes)
        let status = await next.hub.status(of: F.nodeA, now: F.t0)
        #expect(status.link == .far && !status.connected && status.linkGrade == nil)
        #expect(await open(next, token, .lan).contains("event: config"))
        #expect(await next.hub.status(of: F.nodeA, now: F.t0).link == .lan)
        // Máy nội bộ: nạp lại không tạo config thừa.
        let plain = makeRouter()
        let plainToken = await NodeConnectionTests().pair(plain)
        await plain.hub.restore(await plain.registry.nodes)
        #expect(!(await open(plain, plainToken, .lan)).contains("event: config"))
    }

    @Test("Kết nối đường xa: hỏi trần theo mã thiết bị rồi mới mở; đủ thì 503, không giữ luồng; đếm byte đã ghi")
    func identifyAndMeter() async {
        let router = makeRouter()
        let token = await NodeConnectionTests().pair(router)
        let ledger = NodeSendLedger(clock: { 100 })
        let far = NodePeer(address: "10.8.0.12", isLocal: true, link: .far)
        func serve(_ path: String, token: String?, sent: SentBytes, admits: Bool) async -> NodeConnection.Outcome {
            await NodeConnection.serve(
                NodeConnectionTests().request("GET", path, token: token), peer: far, router: router,
                files: NodeConnectionTests().noFiles(), now: F.t0, identify: { $0 == F.nodeA && admits }, sent: ledger,
                send: { await sent.send($0) })
        }
        let refused = SentBytes()
        #expect(await serve("/node/events", token: token, sent: refused, admits: false) == .answered(503))
        #expect(await refused.text.contains("Retry-After: 5\r\n"))
        #expect(await router.hub.status(of: F.nodeA, now: F.t0).connected == false)
        #expect(ledger.bitsPerSecond(F.nodeA) == nil)
        // Sai mã: không hỏi trần, trả 401 như cũ.
        #expect(await serve("/node/events", token: "sai", sent: SentBytes(), admits: false) == .answered(401))
        let opened = SentBytes(failAfter: 2)
        #expect(await serve("/node/events", token: token, sent: opened, admits: true) == .streamed)
        let bytes = await opened.data.count
        #expect(bytes > 0)
        #expect(ledger.bitsPerSecond(F.nodeA) == Double(bytes) * 8 / NodeSendMeter.window)
        ledger.forget(F.nodeA)
        #expect(ledger.bitsPerSecond(F.nodeA) == nil)
    }

    @Test("Máy nội bộ: không có config thừa, tình trạng không có hạng đường kể cả khi báo cáo có link")
    func lanUnchanged() async throws {
        let router = makeRouter()
        let token = await NodeConnectionTests().pair(router)
        #expect(!(await open(router, token, .lan)).contains("event: config"))
        var report = NodeReport(nodeID: F.nodeA, app: F.app)
        report.link = NodeLinkStats(roundTrip: 1)
        await router.hub.record(report: report, now: F.t0)
        let status = await router.hub.status(of: F.nodeA, now: F.t0)
        #expect(status.link == .lan && status.linkStats == nil && status.linkGrade == nil)
        #expect(!status.warnings.contains(.linkWeak(F.nodeA)))
    }

    @Test("Máy đường xa: hạng yếu ra cảnh báo nhẹ, ngưỡng 15 giây, đổi tuỳ chọn vẫn giữ link, gỡ máy thì quên")
    func farStatus() async throws {
        let router = makeRouter()
        let hub = router.hub
        let token = await NodeConnectionTests().pair(router)
        _ = await open(router, token, .far)
        await hub.setOptions(NodeOptions(audio: true))
        #expect(await hub.currentOptions(for: F.nodeA)?.link == .far)
        #expect(await hub.currentOptions?.link == .lan)
        #expect(await hub.status(of: F.nodeA, now: F.t0).linkGrade == nil)
        var report = NodeReport(nodeID: F.nodeA, app: F.app)
        report.link = NodeLinkStats(roundTrip: 0.4)
        await hub.record(report: report, now: F.t0)
        let weak = await hub.status(of: F.nodeA, now: F.t0)
        #expect(weak.linkGrade == .weak)
        #expect(weak.warnings.contains(.linkWeak(F.nodeA)))
        #expect(await hub.status(of: F.nodeA, now: F.t0 + 12).health == .lagging)
        #expect(await hub.status(of: F.nodeA, now: F.t0 + 15).warnings == [.offline(F.nodeA)])
        let gate = NodeWarningGate(startedAt: F.t0)
        #expect(gate.warnings(statuses: [weak], assigned: [], now: F.t0 + 1).contains(.linkWeak(F.nodeA)) == false)
        #expect(gate.warnings(statuses: [weak], assigned: [], now: F.t0 + 20).contains(.linkWeak(F.nodeA)))
        await router.revoke(F.nodeA)
        #expect(await hub.link(of: F.nodeA) == .lan)
    }

    // MARK: - Máy con

    /// Trả lời các yêu cầu đang chờ của máy con; lượt đo đồng hồ trả sau `roundTrip` giây, hay hỏng khi `nil`. Trả báo
    /// cáo cuối máy con gửi.
    private func answer(_ harness: inout ClientHarness, _ effects: [NodeClientEffect], roundTrip: TimeInterval?)
        -> [NodeClientEffect]
    {
        var next: [NodeClientEffect] = []
        for request in effects.requests {
            guard request.path == "/node/clock", let body = NodeCoding.decode(NodeClockRequest.self, from: request.body)
            else {
                next += harness.send(.response(request.id, status: 200, headers: [:], body: "{}"))
                continue
            }
            guard let roundTrip else {
                next += harness.send(.requestFailed(request.id))
                continue
            }
            let at = F.t0 + body.t1
            let reply = H.json(NodeClockReply(t1: body.t1, t2: at, t3: at))
            next += harness.send(.response(request.id, status: 200, headers: [:], body: reply), after: roundTrip)
        }
        return next
    }

    @Test(
        "NodeClient: chỉ gửi link khi máy chủ báo far; lượt chậm quá 2 giây hay hỏng tính là mất; về lan thì thôi gửi")
    func client() throws {
        var harness = ClientHarness()
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let stream = try #require(harness.send(.masterFound(H.endpoint)).streams.first?.id)
        var effects = harness.send(.streamOpened(stream))
        effects += harness.send(.streamBytes(stream, H.sse([(1, "hello", H.helloJSON())])))
        func reports(_ effects: [NodeClientEffect]) -> [NodeReport] {
            effects.requests.filter { $0.path == "/node/report" }
                .compactMap { NodeCoding.decode(NodeReport.self, from: $0.body) }
        }
        var lan = reports(effects)
        effects = answer(&harness, effects, roundTrip: 0.01)
        lan += reports(effects)
        effects = harness.send(.timerFired(.report), after: 2)
        lan += reports(effects)
        #expect(!lan.isEmpty && lan.allSatisfy { $0.link == nil })
        #expect(harness.client.link == .lan)
        _ = answer(&harness, effects, roundTrip: 0.01)

        var far = NodeOptions()
        far.link = .far
        #expect(harness.send(.streamBytes(stream, H.sse([(3, "config", H.json(far))]))).contains(.options(far)))
        #expect(harness.client.link == .far)
        // Số đo của mạng nội bộ không lẫn sang đường xa.
        #expect(harness.client.linkStats(now: NodeClientTime(uptime: harness.time)) == nil)
        for roundTrip in [0.04, 0.06, 2.5, nil] as [TimeInterval?] {
            effects = harness.send(.timerFired(.clock), after: 0.05)
            #expect(effects.requests.map(\.path) == ["/node/clock"])
            _ = answer(&harness, effects, roundTrip: roundTrip)
        }
        harness.send(.streamStalled)
        effects = harness.send(.timerFired(.report), after: 1)
        let stats = try #require(reports(effects).first?.link)
        #expect(abs(stats.roundTrip - 0.05) < 1e-6)
        #expect(abs(stats.jitter - 0.02) < 1e-6)
        #expect(stats.lossPercent == 50)
        #expect(stats.lostRecent == 2 && stats.lostInRow == 2)
        #expect(stats.stalls == 1)
        _ = answer(&harness, effects, roundTrip: 0.01)
        #expect(harness.client.linkHealth(now: NodeClientTime(uptime: harness.time + 4)) == .online)
        #expect(harness.client.linkHealth(now: NodeClientTime(uptime: harness.time + 12)) == .lagging)

        harness.send(.streamBytes(stream, H.sse([(4, "config", H.json(NodeOptions()))])))
        #expect(harness.client.link == .lan)
        #expect(harness.client.linkHealth(now: NodeClientTime(uptime: harness.time + 12)) == .offline)
        effects = harness.send(.timerFired(.report), after: 2)
        #expect(reports(effects).first.map { $0.link == nil } == true)
    }

    // MARK: - Chép media

    @Test("Bộ hãm đường xa: 16 Mb/s khi không chiếu, 2 Mb/s khi LIVE, mức riêng; sai số dưới 10%, không đụng máy khác")
    func farRates() async {
        let clock = FakeNodeClock()
        let limiter = NodeFarMediaThrottle(clock: { clock.now })
        func rate(_ nodeID: NodeID, seconds: TimeInterval = 20) async -> Double {
            let throttle = await limiter.throttle(for: nodeID)
            let start = clock.now
            var bytes = 0
            while clock.now.timeIntervalSince(start) < seconds {
                bytes += NodeFarMediaThrottle.chunkSize
                clock.advance(max(await throttle.delay(afterSending: NodeFarMediaThrottle.chunkSize), 0.0001))
            }
            return Double(bytes) * 8 / clock.now.timeIntervalSince(start) / 1_000_000
        }
        #expect(abs(await rate(F.nodeA) - 16) < 1.6)
        await limiter.setIdleRate(megabitsPerSecond: 4, for: F.nodeA)
        #expect(abs(await rate(F.nodeA) - 4) < 0.4)
        #expect(abs(await rate(F.nodeB) - 16) < 1.6)
        await limiter.setLive(true)
        #expect(abs(await rate(F.nodeA) - 2) < 0.2)
        #expect(abs(await rate(F.nodeB) - 2) < 0.2)
        await limiter.setLive(false)
        #expect(abs(await rate(F.nodeA) - 4) < 0.4)
        await limiter.setIdleRate(megabitsPerSecond: nil, for: F.nodeA)
        #expect(await limiter.throttle(for: F.nodeA).delay(afterSending: 1_000_000_000) == 0)
        // Mỗi máy con một lượt; hai máy không tranh lượt của nhau.
        #expect(await limiter.throttle(for: F.nodeA).acquire())
        #expect(await limiter.throttle(for: F.nodeA).acquire() == false)
        #expect(await limiter.throttle(for: F.nodeB).acquire())
    }

    @Test("LIVE và đường yếu: 503 chờ 30 giây; yếu giữa chừng thì dừng, nối tiếp được; máy nội bộ không bị ảnh hưởng")
    func farWeak() async throws {
        let folder = TemporaryDirectory()
        defer { folder.remove() }
        let payload = F.payload(200_000)
        let file = folder.url.appendingPathComponent("clip.mp4")
        try payload.write(to: file)
        let limiter = NodeFarMediaThrottle(isLive: true)
        let files = NodeMediaFiles(url: { _ in file }, throttle: NodeMediaThrottle(), farThrottle: limiter)
        let router = makeRouter()
        let token = await NodeConnectionTests().pair(router)
        await router.hub.setManifest(MediaManifest(version: 1, items: [F.item("clip", bytes: payload.count)]))
        func get(_ link: NodeLink, into sent: SentBytes, weakAfter: Int? = nil) async -> NodeConnection.Outcome {
            await NodeConnection.serve(
                NodeConnectionTests().request("GET", "/node/media/clip", token: token),
                peer: NodePeer(address: "10.8.0.12", isLocal: true, link: link), router: router, files: files,
                now: F.t0,
                send: { chunk in
                    let ok = await sent.send(chunk)
                    if let weakAfter, await sent.sends >= weakAfter {
                        await limiter.setWeak([F.nodeA])
                    }
                    return ok
                })
        }
        // Yếu sau khúc thứ hai (lần ghi thứ ba, lần đầu là phần đầu HTTP).
        let partial = SentBytes()
        #expect(await get(.far, into: partial, weakAfter: 3) == .media(status: 200, bytes: 64 * 1024))
        #expect(await partial.body == payload.prefix(64 * 1024))
        #expect(await limiter.throttle(for: F.nodeA).active == 0)
        let refused = SentBytes()
        #expect(await get(.far, into: refused) == .media(status: 503, bytes: 0))
        #expect(await refused.text.contains("Retry-After: 30\r\n"))
        #expect(await refused.text.hasSuffix(#"{"error":"busy"}"#))
        let lan = SentBytes()
        #expect(await get(.lan, into: lan) == .media(status: 200, bytes: payload.count))
        // Thôi LIVE thì vẫn chép dù đường yếu.
        await limiter.setLive(false)
        #expect(await get(.far, into: SentBytes()) == .media(status: 200, bytes: payload.count))
    }

    // MARK: - Mô phỏng

    @Test("Kịch bản đường xa cho đúng tệp mẫu; 20 hạt giống không vi phạm bất biến, nối lại không ghép lại")
    func simulation() async throws {
        let fixtures = NodeSimulationTests.fixtures
        let text = try String(contentsOf: fixtures.appendingPathComponent("kich-ban-duong-xa.jsonl"), encoding: .utf8)
        let steps = try NodeScript.parse(text).get()
        let first = await NodeSimulation(steps: steps).run()
        let expected = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-duong-xa.txt"), encoding: .utf8)
        #expect(first.lines.joined(separator: "\n") + "\n" == expected)
        #expect(first.violations.isEmpty)
        for seed in UInt64(1)...20 {
            let result = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(result.checkedSettled)
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
            #expect(result.lines.filter { $0.contains("A lưu mã thiết bị") }.count == 1, "hạt giống \(seed)")
            #expect(!result.lines.contains { $0.contains("cảnh báo B") }, "hạt giống \(seed)")
        }
        for bad in [
            #"{"at":0,"op":"link","node":"A","link":"far"}"#,
            "{\"at\":0,\"op\":\"node\",\"name\":\"A\"}\n{\"at\":0,\"op\":\"link\",\"node\":\"A\",\"link\":\"xa\"}",
            "{\"at\":0,\"op\":\"node\",\"name\":\"A\"}\n{\"at\":0,\"op\":\"loss\",\"node\":\"A\",\"percent\":101}",
        ] {
            #expect(NodeScript.parse(bad).isFailure)
        }
    }
}
