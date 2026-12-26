import Foundation
import Testing

@testable import CoreModel

// TZ.18 PR 1: đội hình gửi, cảnh gửi, người dự của chính Hệ thống, bộ điều tiết, kế hoạch vào phòng.

private let base = "Oneway Studio"
private let cam1 = InputSourceID("camera-1")
private let cam2 = InputSourceID("camera-2")

private func lineup(_ sources: [ZoomSendSource], enabled: [Bool]? = nil) -> ZoomSendLineup {
    ZoomSendLineup(
        lines: sources.enumerated().map { index, source in
            ZoomSendLine(source: source, isEnabled: enabled?[index] ?? true)
        })
}

@Suite("Gửi Zoom nhiều luồng: vai Cầu nối gửi")
struct ZoomSendRoleTests {
    @Test("Thứ tự so sánh: Chính, lưới, rồi gửi")
    func order() {
        #expect(ZoomBridgeRole.main < .grid(1))
        #expect(ZoomBridgeRole.grid(1) < .grid(4))
        #expect(ZoomBridgeRole.grid(4) < .send(1))
        #expect(ZoomBridgeRole.send(1) < .send(2))
    }

    @Test("Mã hoá khứ hồi; JSON cũ của Chính và lưới đọc như trước")
    func coding() throws {
        for role in [ZoomBridgeRole.main, .grid(2), .send(1), .send(2)] {
            let data = try JSONEncoder().encode(role)
            #expect(try JSONDecoder().decode(ZoomBridgeRole.self, from: data) == role)
        }
        let main = try JSONDecoder().decode(ZoomBridgeRole.self, from: Data(#"{"main":{}}"#.utf8))
        let grid = try JSONDecoder().decode(ZoomBridgeRole.self, from: Data(#"{"grid":{"_0":3}}"#.utf8))
        #expect(main == .main)
        #expect(grid == .grid(3))
    }

    @Test("Tên mặc định và tên giao diện")
    func names() {
        #expect(ZoomBridgeRole.send(1).participantName(base: base) == "Oneway Studio Camera 1")
        #expect(ZoomBridgeRole.send(2).displayName == "Cầu nối gửi 2")
        #expect(ZoomBridgeRole.send(1).isSend)
        #expect(!ZoomBridgeRole.main.isSend)
    }

    @Test("Kế hoạch nhận không bao giờ giao luồng cho Cầu nối gửi")
    func planner() {
        let roster = ZoomRoster(participants: (1...30).map { ZoomParticipant(id: UInt32($0), displayName: "P\($0)") })
        let inputs = ZoomDemandInputs(
            activeFeeds: [.stage], roster: roster,
            stage: ZoomStageDemand(spotlight: [1], tiles: (2...20).map { UInt32($0) }))
        let config = ZoomReceiveConfig(maxGridTiles: 25, gridResolution: .p180, gridBridgeCount: 2)
        let plan = ZoomSubscriptionPlanner.plan(
            demands: ZoomSubscriptionPlanner.demands(for: inputs, config: config), config: config)
        #expect(!plan.subscriptions.isEmpty)
        #expect(plan.subscriptions.allSatisfy { !$0.bridge.isSend })
    }
}

@Suite("Gửi Zoom nhiều luồng: đội hình")
struct ZoomSendLineupTests {
    @Test("Đội hình mặc định: một dòng gửi Hình gửi Zoom, một bước vào phòng như hôm nay")
    func standard() {
        let standard = ZoomSendLineup.standard
        #expect(standard.lines.count == 1)
        #expect(standard.lines[0].source == .output(.broadcast))
        #expect(standard.activeRoles == [.main])
        let steps = ZoomSendJoinPlan.steps(
            lineup: standard, base: base, cameraNames: [:], mainIdentity: .account, reserved: [])
        #expect(steps.count == 1)
        #expect(steps[0].role == .main && steps[0].name == base && steps[0].connectsAudio && steps[0].receivesVideo)
        #expect(steps[0].identity == .account)
    }

    @Test("Sửa đội hình: rỗng, quá ba dòng, id trùng, nguồn màn nhắc, dòng đầu luôn bật và không nhãn")
    func repaired() {
        #expect(ZoomSendLineup(lines: []).repaired() == .standard)
        let seven = lineup(Array(repeating: .camera(cam1), count: 7)).repaired()
        #expect(seven.lines.count == 3)
        let id = UUID()
        let duplicate = ZoomSendLineup(lines: [
            ZoomSendLine(id: id, source: .output(.stage), label: "X", isEnabled: false),
            ZoomSendLine(id: id, source: .output(.stage)),
        ]).repaired()
        #expect(Set(duplicate.lines.map(\.id)).count == 2)
        #expect(duplicate.lines.allSatisfy { $0.source == .output(.broadcast) })
        #expect(duplicate.lines[0].isEnabled)
        #expect(duplicate.lines[0].label == nil)
        #expect(duplicate.warnings == [.duplicateSource])
        #expect(lineup([.output(.broadcast), .camera(cam1)]).warnings.isEmpty)
    }

    @Test("Nhãn: rỗng, khoảng trắng, quá dài, dấu tổ hợp chuẩn hoá NFC")
    func labels() {
        #expect(ZoomSendLine(source: .camera(cam1), label: "").label == nil)
        #expect(ZoomSendLine(source: .camera(cam1), label: "   \n").label == nil)
        let long = ZoomSendLine(source: .camera(cam1), label: String(repeating: "Bục", count: 70)).label
        #expect(long?.count == ZoomSendLine.maxLabelLength)
        let decomposed = "Bu\u{0323}c gia\u{0309}ng"
        let label = ZoomSendLine(source: .camera(cam1), label: decomposed).label
        #expect(label == decomposed.precomposedStringWithCanonicalMapping)
        #expect(label?.unicodeScalars.count == 9)
    }

    @Test("Tên trong phòng: mặc định theo nguồn, nhãn trùng thêm số, tránh tên Cầu nối lưới")
    func participantNames() {
        let team = ZoomSendLineup(lines: [
            ZoomSendLine(source: .output(.broadcast)),
            ZoomSendLine(source: .camera(cam1)),
            ZoomSendLine(source: .output(.program)),
        ])
        let names = [cam1: "FX30"]
        #expect(team.participantName(for: .main, base: base, cameraNames: names, reserved: []) == base)
        #expect(
            team.participantName(for: .send(1), base: base, cameraNames: names, reserved: []) == "Oneway Studio FX30")
        #expect(
            team.participantName(for: .send(2), base: base, cameraNames: names, reserved: []) == "Oneway Studio Màn LED"
        )
        #expect(
            team.participantName(for: .send(1), base: base, cameraNames: [:], reserved: []) == "Oneway Studio Camera")

        let same = ZoomSendLineup(lines: [
            ZoomSendLine(source: .output(.broadcast)),
            ZoomSendLine(source: .camera(cam1), label: "Bục"),
            ZoomSendLine(source: .camera(cam2), label: "Bục"),
        ])
        #expect(
            same.participantName(for: .send(2), base: base, cameraNames: [:], reserved: []) == "Oneway Studio Bục 2")

        let clash = ZoomSendLineup(lines: [
            ZoomSendLine(source: .output(.broadcast)), ZoomSendLine(source: .camera(cam1), label: "2"),
        ])
        let reserved: Set<String> = ["Oneway Studio 2"]
        #expect(
            clash.participantName(for: .send(1), base: base, cameraNames: [:], reserved: reserved)
                == "Oneway Studio 2 2")
    }

    @Test("Tắt dòng 2: dòng 3 vẫn là send(2), không vào phòng dòng 2")
    func rolesByPosition() {
        let team = lineup([.output(.broadcast), .camera(cam1), .camera(cam2)], enabled: [true, false, true])
        #expect(team.role(of: team.lines[2].id) == .send(2))
        #expect(team.activeRoles == [.main, .send(2)])
        #expect(team.role(of: UUID()) == nil)
        #expect(team.line(for: .send(2))?.source == .camera(cam2))
        #expect(team.line(for: .grid(1)) == nil)
    }

    @Test("Giải mã khoan dung: JSON hỏng, tệp rỗng, dòng có nguồn lạ")
    func decoding() throws {
        #expect(ZoomSendLineup.decode(nil) == .standard)
        #expect(ZoomSendLineup.decode(Data()) == .standard)
        #expect(ZoomSendLineup.decode(Data("{oops".utf8)) == .standard)
        #expect(ZoomSendLineup.decode(Data("{}".utf8)) == .standard)
        let json = """
            {"lines":[{"source":{"type":"output","target":"broadcast"}},
            {"source":{"type":"hologram"}},
            {"id":"not-a-uuid","source":{"type":"camera","id":"camera-1"},"label":"  Bục  ","isEnabled":"yes"}]}
            """
        let decoded = ZoomSendLineup.decode(Data(json.utf8))
        #expect(decoded.lines.count == 2)
        #expect(decoded.lines[1].source == .camera(cam1))
        #expect(decoded.lines[1].label == "Bục")
        #expect(decoded.lines[1].isEnabled)

        let team = lineup([.output(.broadcast), .camera(cam1)], enabled: [true, false])
        let round = ZoomSendLineup.decode(try JSONEncoder().encode(team))
        #expect(round == team)
    }
}

@Suite("Gửi Zoom nhiều luồng: cảnh gửi")
@MainActor
struct ZoomSendSceneTests {
    private let canvas = PixelSize(width: 1920, height: 1080)

    private func zoomLayer(_ id: InputSourceID) -> RenderLayer {
        RenderLayer(
            kind: .zoom, contentID: UUID(),
            items: [.input(InputRef(id: id), frame: PixelRect(x: 0, y: 0, width: 100, height: 100), fit: .fill)])
    }

    private func slideLayer() -> RenderLayer {
        RenderLayer(
            kind: .slide, contentID: UUID(),
            items: [.color(.white, frame: PixelRect(x: 0, y: 0, width: 10, height: 10))])
    }

    private func publication(program: [RenderLayer], broadcast: [RenderLayer]) -> ScenePublication {
        ScenePublication(
            program: RenderScene(revision: 7, canvasSize: canvas, layers: program),
            broadcast: RenderScene(revision: 7, canvasSize: canvas, layers: broadcast),
            stage: RenderScene(canvasSize: canvas, layers: []))
    }

    @Test("Hình gửi Zoom: đúng cảnh gửi đi")
    func broadcast() {
        let pub = publication(program: [slideLayer()], broadcast: [slideLayer(), slideLayer()])
        let scene = ZoomSendScene.scene(
            for: ZoomSendLine(source: .output(.broadcast)), name: base, publication: pub,
            provider: InMemoryContentProvider())
        #expect(scene == pub.broadcast)
    }

    @Test("Màn LED đang ghim Sân khấu Zoom: bỏ hình Zoom, giữ lớp camera")
    func programDropsZoom() {
        let feed = InputSourceID("zoom-stage")
        let pub = publication(program: [slideLayer(), zoomLayer(feed), zoomLayer(cam1)], broadcast: [])
        let scene = ZoomSendScene.scene(
            for: ZoomSendLine(source: .output(.program)), name: base, publication: pub,
            provider: InMemoryContentProvider())
        let inputs = scene.layers.flatMap(\.items).compactMap { item -> InputSourceID? in
            if case .input(let ref, _, _) = item { return ref.id }
            return nil
        }
        #expect(inputs == [cam1])
        #expect(scene.layers.count == 2)
        #expect(scene.revision == 7)
    }

    @Test("L9: Sân khấu Zoom ghim ở lớp Nền hay Lớp phủ cũng bị bỏ khỏi hình gửi lên phòng")
    func programDropsPinnedZoom() {
        let stage = InputSourceID("zoom-stage")
        let item = RenderItem.input(
            InputRef(id: stage), frame: PixelRect(x: 0, y: 0, width: 100, height: 100), fit: .fill)
        let pinned = RenderLayer(kind: .background, contentID: UUID(), items: [item])
        var mixed = slideLayer()
        mixed.items.append(item)
        let pub = publication(program: [pinned, mixed], broadcast: [])
        let scene = ZoomSendScene.scene(
            for: ZoomSendLine(source: .output(.program)), name: base, publication: pub,
            provider: InMemoryContentProvider())
        let inputs = scene.layers.flatMap(\.items).filter { if case .input = $0 { true } else { false } }
        #expect(inputs.isEmpty)
        #expect(scene.layers.count == 1)
        #expect(scene.layers[0].items.count == 1)
    }

    @Test("Màn LED chỉ có lớp Zoom: còn nền đen")
    func programOnlyZoom() {
        let pub = publication(program: [zoomLayer(InputSourceID("zoom-main"))], broadcast: [])
        let scene = ZoomSendScene.scene(
            for: ZoomSendLine(source: .output(.program)), name: base, publication: pub,
            provider: InMemoryContentProvider())
        #expect(scene.layers.count == 1)
        #expect(scene.layers[0].kind == .background)
    }

    @Test("Camera có trên máy: phủ kín khung, hình sạch; camera vắng: thẻ tên")
    func camera() {
        let provider = InMemoryContentProvider()
        provider.inputs[.mainCamera] = InputRef(id: cam1, source: UnitRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5))
        let pub = publication(program: [], broadcast: [])
        for size in [ZoomSendScene.defaultCanvas, PixelSize(width: 640, height: 480)] {
            let scene = ZoomSendScene.scene(
                for: ZoomSendLine(source: .camera(.mainCamera)), name: "Oneway Studio FX30", publication: pub,
                canvas: size, provider: provider)
            #expect(scene.canvasSize == size)
            guard case .input(let ref, let frame, let fit) = scene.layers.last?.items.first else {
                Issue.record("thiếu mục camera")
                return
            }
            #expect(ref.id == cam1 && ref.source == nil)
            #expect(fit == .fill)
            #expect(frame == PixelRect(x: 0, y: 0, width: size.width, height: size.height))
        }
        let missing = ZoomSendScene.scene(
            for: ZoomSendLine(source: .camera(cam2)), name: "Oneway Studio Bục", publication: pub, provider: provider)
        guard case .text(let block, _) = missing.layers.last?.items.first else {
            Issue.record("thiếu thẻ tên")
            return
        }
        #expect(block.string == "Oneway Studio Bục")
        #expect(missing.layers.flatMap(\.items).allSatisfy { if case .input = $0 { false } else { true } })
    }
}

@Suite("Gửi Zoom nhiều luồng: Hệ thống không thấy chính mình")
struct ZoomOwnParticipantsTests {
    private let roster = ZoomRoster(participants: [
        ZoomParticipant(id: 1, displayName: "Oneway Studio", isSelf: true),
        ZoomParticipant(id: 2, displayName: "Oneway Studio FX30"),
        ZoomParticipant(id: 3, displayName: "Oneway Studio Màn LED"),
        ZoomParticipant(id: 10, displayName: "Mục sư A", isTalking: true),
        ZoomParticipant(id: 11, displayName: "Người dự B"),
    ])
    private let names: Set<String> = ["Oneway Studio FX30", "Oneway Studio Màn LED"]

    @Test("Mã tự báo cộng khớp tên cho Cầu nối chưa báo")
    func ids() {
        let own = ZoomOwnParticipants.ids(in: roster, reported: [.send(1): 2], names: names)
        #expect(own == [2, 3])
    }

    @Test("Người thật trùng tên chỉ bị loại khi Cầu nối chưa báo mã")
    func sameName() {
        let twin = ZoomRoster(
            participants: roster.participants + [ZoomParticipant(id: 20, displayName: "Oneway Studio FX30")])
        #expect(ZoomOwnParticipants.ids(in: twin, reported: [:], names: names).contains(20))
        #expect(!ZoomOwnParticipants.ids(in: twin, reported: [.send(1): 2], names: names).contains(20))
    }

    @Test("Không xin luồng, không chọn làm người nói, không lên Sân khấu, không đếm")
    func excludedEverywhere() {
        var talking = roster
        talking = ZoomRoster(
            participants: roster.participants.map { participant in
                var copy = participant
                copy.isTalking = participant.id == 2
                return copy
            })
        let own = ZoomOwnParticipants.ids(in: talking, reported: [:], names: names)

        let inputs = ZoomDemandInputs(roster: talking, speaker: 2, ownIDs: own)
        let config = ZoomReceiveConfig(maxGridTiles: 25, gridResolution: .p180, gridBridgeCount: 0)
        let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: config)
        #expect(demands.allSatisfy { $0.target != .participant(2) && $0.target != .participant(3) })

        var tracker = ActiveSpeakerTracker(excluded: own)
        var speaker: UInt32?
        for second in 0..<5 {
            speaker = tracker.observe(talking, now: .seconds(second))
        }
        #expect(speaker != 2)

        var stage = StageState()
        stage.update(roster: talking, speaker: nil, excluded: own)
        #expect(!stage.order.contains(.participant(2)))
        #expect(!stage.order.contains(.participant(3)))

        let wanted = stage.order
        let notice = ZoomReceiveFeedback.notice(wanted: wanted, actual: [:], degraded: false)
        if case .missing(_, let total) = notice {
            #expect(total == wanted.count)
            #expect(total <= 3)
        }
    }
}

@Suite("Gửi Zoom nhiều luồng: bộ điều tiết")
struct ZoomSendGovernorTests {
    private let roles: [ZoomBridgeRole] = [.main, .send(1), .send(2)]

    private func run(
        _ governor: inout ZoomSendGovernor, from start: Int, to end: Int, pressure: OutputPressure,
        backlog: [ZoomBridgeRole: Int] = [:]
    ) {
        for tick in start..<end {
            governor.observe(pressure: pressure, backlog: backlog, now: .milliseconds(tick * 500))
        }
    }

    @Test("Yên suốt 10 phút: mọi dòng full")
    func calm() {
        var governor = ZoomSendGovernor(roles: roles)
        run(&governor, from: 0, to: 1200, pressure: .normal)
        #expect(roles.allSatisfy { governor.tier(of: $0) == .full })
        #expect(governor.notice == nil)
    }

    @Test("Bận liên tục: dòng 3 xuống tới paused rồi mới tới dòng 2; dòng đầu không đổi")
    func strainedOrder() {
        var governor = ZoomSendGovernor(roles: roles)
        var sawThirdPausedBeforeSecond = false
        for tick in 0..<200 {
            governor.observe(pressure: .strained, backlog: [:], now: .milliseconds(tick * 500))
            if governor.tier(of: .send(2)) > .paused {
                #expect(governor.tier(of: .send(1)) == .full)
            }
            if governor.tier(of: .send(2)) == .paused, governor.tier(of: .send(1)) == .full {
                sawThirdPausedBeforeSecond = true
            }
            #expect(governor.tier(of: .main) == .full)
        }
        #expect(sawThirdPausedBeforeSecond)
        #expect(governor.tier(of: .send(1)) == .paused)
        #expect(governor.notice == .paused(.send(1)))
        #expect(governor.frameRate(of: .main) == 25)
    }

    @Test("Quá tải: hạ gấp xuống low sau 2 giây, paused sau thêm 3 giây")
    func emergency() {
        var governor = ZoomSendGovernor(roles: roles)
        run(&governor, from: 0, to: 5, pressure: .overloaded)
        #expect(governor.tier(of: .send(1)) == .low && governor.tier(of: .send(2)) == .low)
        run(&governor, from: 5, to: 11, pressure: .overloaded)
        #expect(governor.tier(of: .send(1)) == .paused && governor.tier(of: .send(2)) == .paused)
        #expect(governor.tier(of: .main) == .full)
    }

    @Test("Hồi phục: dòng 2 trước; nâng hụt thì chờ gấp đôi")
    func recovery() {
        var governor = ZoomSendGovernor(roles: roles)
        run(&governor, from: 0, to: 12, pressure: .overloaded)
        // Yên 30 giây: nâng dòng 2 một bậc.
        run(&governor, from: 12, to: 73, pressure: .normal)
        #expect(governor.tier(of: .send(1)) == .low)
        #expect(governor.tier(of: .send(2)) == .paused)
        // Bận lại ngay trong 15 giây sau khi nâng: nâng hụt.
        run(&governor, from: 73, to: 85, pressure: .strained)
        let afterFail = governor.tier(of: .send(1))
        // Yên 30 giây chưa đủ (đã thành 60 giây).
        run(&governor, from: 85, to: 147, pressure: .normal)
        #expect(governor.tier(of: .send(1)) == afterFail)
        run(&governor, from: 147, to: 210, pressure: .normal)
        #expect(governor.tier(of: .send(1)) > afterFail)
    }

    @Test("Tồn khung riêng dòng 2 chỉ hạ dòng 2")
    func backlogOnly() {
        var governor = ZoomSendGovernor(roles: roles)
        run(&governor, from: 0, to: 12, pressure: .normal, backlog: [.send(1): 9])
        #expect(governor.tier(of: .send(1)) == .reduced)
        #expect(governor.tier(of: .send(2)) == .full)
    }

    @Test("Một dòng: không làm gì; thời điểm đi lùi, số âm không làm sập")
    func edges() {
        var single = ZoomSendGovernor(roles: [.main])
        single.observe(pressure: .overloaded, backlog: [:], now: .seconds(100))
        #expect(single.tier(of: .main) == .full)
        #expect(single.notice == nil)
        var governor = ZoomSendGovernor(roles: roles)
        governor.observe(pressure: .strained, backlog: [.send(1): -4], now: .seconds(50))
        governor.observe(pressure: .strained, backlog: [:], now: .seconds(10))
        governor.observe(pressure: .strained, backlog: [:], now: .seconds(-3))
        #expect(governor.tier(of: .send(1)) == .full)
        governor.reset(now: .zero)
        #expect(governor.tier(of: .send(2)) == .full)
    }

    @Test("Tính chất: không hai lần đổi bậc trong 2 giây ngoài hạ gấp; dòng đầu luôn full")
    func property() {
        var generator = SendSplitMix(seed: 18)
        var governor = ZoomSendGovernor(roles: roles)
        var last: [ZoomBridgeRole: ZoomSendTier] = [:]
        var lastChange: Duration?
        var violations = 0
        var mainChanged = false
        for tick in 0..<4000 {
            let roll = generator.next() % 10
            let pressure: OutputPressure = roll < 6 ? .normal : (roll < 9 ? .strained : .normal)
            let backlog: [ZoomBridgeRole: Int] = generator.next() % 7 == 0 ? [.send(1): 8] : [:]
            let now = Duration.milliseconds(tick * 250)
            governor.observe(pressure: pressure, backlog: backlog, now: now)
            let tiers = Dictionary(uniqueKeysWithValues: roles.map { ($0, governor.tier(of: $0)) })
            if tiers[.main] != .full { mainChanged = true }
            if !last.isEmpty, tiers != last {
                if let lastChange, now - lastChange < .seconds(2) { violations += 1 }
                lastChange = now
            }
            last = tiers
        }
        #expect(violations == 0)
        #expect(!mainChanged)
    }
}

@Suite("Gửi Zoom nhiều luồng: vào phòng và tóm tắt")
struct ZoomSendJoinTests {
    @Test("Chính trước, rồi các Cầu nối gửi cách 2 giây; chỉ Chính nối tiếng và nhận hình")
    func steps() {
        let team = lineup([.output(.broadcast), .camera(cam1), .output(.program)])
        let steps = ZoomSendJoinPlan.steps(
            lineup: team, base: base, cameraNames: [cam1: "FX30"], mainIdentity: .account, reserved: [])
        #expect(steps.map(\.role) == [.main, .send(1), .send(2)])
        #expect(steps.map(\.delay) == [.zero, .zero, .seconds(2)])
        #expect(steps.map(\.connectsAudio) == [true, false, false])
        #expect(steps.map(\.receivesVideo) == [true, false, false])
        #expect(steps[1].identity == .guest && steps[0].identity == .account)
        #expect(steps.map(\.name) == ["Oneway Studio", "Oneway Studio FX30", "Oneway Studio Màn LED"])
    }

    @Test("Tóm tắt theo trạng thái")
    func summary() {
        let team = lineup([.output(.broadcast), .camera(cam1), .camera(cam2)])
        let sending = ZoomSendLineStatus.sending(width: 1280, height: 720, tier: .full)
        let all = ZoomSendSummary(lineup: team, statuses: [.main: sending, .send(1): sending, .send(2): sending])
        #expect(all.title == "Đang gửi 3 luồng")
        #expect(!all.needsAttention)
        let partial = ZoomSendSummary(
            lineup: team, statuses: [.main: sending, .send(1): .waitingRoom, .send(2): sending])
        #expect(partial.title == "Đang gửi 2 trên 3 luồng")
        #expect(partial.needsAttention)
        #expect(ZoomSendSummary(lineup: team, statuses: [:]).title == "Không gửi")
        #expect(ZoomSendSummary(lineup: team, statuses: [.send(1): .failed]).needsAttention)
    }

    @Test("Câu hướng dẫn; bị mời ra thì không tự vào lại")
    func guidance() {
        #expect(ZoomSendLineStatus.waitingRoom.guidance(name: "X")?.contains("phòng chờ") == true)
        #expect(ZoomSendLineStatus.rejected(.signInRequired).guidance(name: "X")?.contains("đăng nhập") == true)
        #expect(ZoomSendLineStatus.rejected(.removedByHost).guidance(name: "X")?.contains("không tự vào lại") == true)
        #expect(ZoomSendLineStatus.sending(width: 1, height: 1, tier: .full).guidance(name: "X") == nil)
        #expect(!ZoomSendLineStatus.rejected(.removedByHost).allowsAutomaticRejoin)
        #expect(ZoomSendLineStatus.failed.allowsAutomaticRejoin)
    }
}

@Suite("Áp lực đầu ra")
struct OutputPressureTests {
    @Test("Từ 2 khung rớt trong 2 giây là bận, từ 10 là quá tải, yên 5 giây về bình thường")
    func meter() {
        var meter = OutputPressureMeter()
        meter.observe(droppedProgramFrames: 1, now: .seconds(0))
        #expect(meter.pressure == .normal)
        meter.observe(droppedProgramFrames: 1, now: .milliseconds(500))
        #expect(meter.pressure == .strained)
        meter.observe(droppedProgramFrames: 9, now: .seconds(1))
        #expect(meter.pressure == .overloaded)
        meter.observe(droppedProgramFrames: 0, now: .seconds(4))
        #expect(meter.pressure == .strained)
        meter.observe(droppedProgramFrames: 0, now: .seconds(7))
        #expect(meter.pressure == .normal)
        meter.observe(droppedProgramFrames: -3, now: .seconds(8))
        #expect(meter.pressure == .normal)
        meter.observe(droppedProgramFrames: 5, now: .seconds(2))
        #expect(meter.pressure == .strained)
    }
}

/// Bộ sinh số giả ngẫu nhiên có hạt giống cố định.
private struct SendSplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
