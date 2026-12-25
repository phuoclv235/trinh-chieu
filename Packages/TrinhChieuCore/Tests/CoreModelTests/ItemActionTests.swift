import Foundation
import Testing

@testable import CoreModel

/// Thư viện cho test hành động theo mục (TD.9): thư viện mẫu, thêm nhạc, ảnh, video, Nguồn Zoom, một Thao tác nhanh và
/// một chương trình ba mục do test đặt (A: bài hát, B và C: bộ "Ngắn" một trang).
@MainActor struct ItemWorld {
    let library = SampleLibrary()
    let sink = RecordingSink()
    let log = InMemoryServiceLog()
    let clock = FakeClock()
    let controller: ShowController
    let audio: MediaID = "fedcba987654"
    let image: MediaID = "0123456789ab"
    let video: MediaID = "b1b2b3b4b5b6"
    let missing: MediaID = "999999999999"
    let macroID = fixedID(1710)
    let planID = fixedID(1700)
    let itemA = fixedID(1701)
    let itemB = fixedID(1702)
    let itemC = fixedID(1703)
    let itemMedia = fixedID(1704)
    static let lookOne = OutputLook.BuiltIn.allCases[0].id
    static let lookTwo = OutputLook.BuiltIn.allCases[1].id

    init(
        a: [SlideAction] = [], aLook: UUID? = nil, aRestore: Bool? = nil, aDuration: Double? = nil,
        b: [SlideAction] = [], bLook: UUID? = nil, bRestore: Bool? = nil, c: [SlideAction] = [],
        layered: [SlideAction] = [], macroSteps: [SlideAction] = []
    ) {
        let provider = library.provider
        provider.mediaURLs[audio] = URL(fileURLWithPath: "/tmp/fedcba987654.mp3")
        provider.mediaURLs[image] = URL(fileURLWithPath: "/tmp/0123456789ab.png")
        provider.mediaURLs[video] = URL(fileURLWithPath: "/tmp/b1b2b3b4b5b6.mp4")
        provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow, crop: UnitRect(x: 0, y: 0, width: 1, height: 1))
        provider.macros[macroID] = Macro(id: macroID, name: "Mở đầu", steps: macroSteps)
        let items: [ServicePlanItem] = [
            .presentation(
                PlanPresentationItem(
                    id: itemA, presentationID: library.song.id, plannedDuration: aDuration, lookID: aLook,
                    entryActions: a, restoreOnLeave: aRestore)),
            .presentation(
                PlanPresentationItem(
                    id: itemB, presentationID: library.short.id, lookID: bLook, entryActions: b,
                    restoreOnLeave: bRestore)),
            .presentation(PlanPresentationItem(id: itemC, presentationID: library.short.id, entryActions: c)),
            .media(PlanMediaItem(id: itemMedia, mediaID: video, layer: .overlay, entryActions: layered)),
        ]
        provider.plans[planID] = ServicePlan(id: planID, title: "Chúa Nhật", date: "2026-12-20", items: items)
        controller = ShowController(
            provider: provider, sink: sink, resolver: FakeResolver(), log: log, clock: clock)
        controller.send(.loadPlan(planID: planID))
    }

    var state: ShowState { controller.state }

    @discardableResult
    func enter(_ itemID: UUID, slide: Int = 0, runActions: Bool = true) -> CommandResult {
        controller.send(.goLive(.planItem(planID: planID, itemID: itemID), slideIndex: slide, runActions: runActions))
    }
}

@MainActor @Suite("TD.9: hành động theo mục")
struct ItemActionTests {
    // MARK: - Định dạng tệp

    @Test("Mục cũ không có trường mới: đọc rồi ghi lại y nguyên, không thêm khoá")
    func oldItemRoundTrip() throws {
        let json = """
            {"id":"00000000-0000-4000-8000-000000000001","lookID":"00000000-0000-4000-8000-000000000002",\
            "presentationID":"00000000-0000-4000-8000-000000000003","type":"presentation"}
            """
        let item = try JSONDecoder().decode(ServicePlanItem.self, from: Data(json.utf8))
        #expect(item.entryActions.isEmpty)
        #expect(item.restoreOnLeave == nil)
        #expect(item.restoresOnLeave == false)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(String(decoding: try encoder.encode(item), as: UTF8.self) == json)
        for kind in ["scripture", "media"] {
            let other =
                kind == "scripture"
                ? #"{"id":"00000000-0000-4000-8000-000000000001","reference":"Giăng 3:16","translation":"vi1925","type":"scripture"}"#
                : #"{"id":"00000000-0000-4000-8000-000000000001","layer":"overlay","mediaID":"abcdef012345","type":"media"}"#
            let decoded = try JSONDecoder().decode(ServicePlanItem.self, from: Data(other.utf8))
            #expect(String(decoding: try encoder.encode(decoded), as: UTF8.self) == other)
        }
    }

    @Test("Hành động của mục: kiểu lạ và phần tử hỏng bị bỏ từng cái, tự sang trang bị bỏ, tối đa 16")
    func lossyEntryActions() throws {
        let json = """
            {"type":"scripture","id":"00000000-0000-4000-8000-000000000001","reference":"Giăng 3:16",\
            "translation":"vi1925","restoreOnLeave":false,"entryActions":[\
            {"type":"setStageMessage","text":"Chuẩn bị Tiệc Thánh"},{"type":"lightCue","cue":3},\
            {"type":"setInputLive","input":"zoom-window"},{"type":"autoAdvance","after":5},\
            {"type":"startItemCountdown","slot":9},{"type":"setMediaMuted","enabled":true}]}
            """
        let item = try JSONDecoder().decode(ServicePlanItem.self, from: Data(json.utf8))
        #expect(item.entryActions == [.setStageMessage("Chuẩn bị Tiệc Thánh"), .setMediaMuted(true)])
        #expect(item.restoreOnLeave == false)
        #expect(item.restoresOnLeave == false)

        let wrongType =
            #"{"type":"media","id":"00000000-0000-4000-8000-000000000001","mediaID":"abcdef012345","entryActions":7}"#
        #expect(try JSONDecoder().decode(ServicePlanItem.self, from: Data(wrongType.utf8)).entryActions.isEmpty)

        var long = ServicePlanItem.presentation(PlanPresentationItem(presentationID: fixedID(1)))
        long.entryActions = (0..<40).map { _ in SlideAction.setMediaMuted(false) }
        #expect(long.entryActions.count == SlideAction.maxPerItem)
        #expect(long.restoresOnLeave)
        var header = ServicePlanItem.header(PlanHeaderItem(title: "Thờ phượng"))
        header.entryActions = [.setMediaMuted(true)]
        #expect(header.entryActions.isEmpty)
    }

    @Test("Năm kiểu hành động mới khứ hồi JSON; thông báo được cắt như lệnh")
    func newActionsRoundTrip() throws {
        let actions: [SlideAction] = [
            .setInputLive(.zoomWindow, true), .setCaptionsVisible(.broadcast, false), .setStageMessage("Mời hát"),
            .setStageMessage(nil), .setMediaMuted(true), .startItemCountdown(2),
        ]
        let data = try JSONEncoder().encode(actions)
        #expect(try JSONDecoder().decode([SlideAction].self, from: data) == actions)
        let long = String(repeating: "a", count: 500)
        #expect(SlideAction.setStageMessage("  \(long) ").validated == .setStageMessage(String(long.prefix(200))))
        #expect(SlideAction.setStageMessage("   ").validated == .setStageMessage(nil))
        #expect(SlideAction.startItemCountdown(0).validated == nil)
        // Trang cũng nhận các kiểu mới.
        #expect(SlideAction.normalizedForSlide(actions).actions == actions)
    }

    // MARK: - Chạy khi vào mục

    @Test("Vào mục: Cảnh của mục, rồi hành động của mục, rồi hành động của trang; một lần xuất cảnh")
    func orderAndOnePublish() {
        let world = ItemWorld(
            a: [
                .setLook(.program, lookID: ItemWorld.lookTwo), .setLayerMedia(.background, "0123456789ab"),
                .playAudio("fedcba987654", loop: true), .setStageMessage("Chuẩn bị"),
            ],
            aLook: ItemWorld.lookOne)
        let before = world.sink.outputs.count
        #expect(world.enter(world.itemA) == .applied)
        #expect(world.sink.outputs.count == before + 1)
        // Hành động của mục thắng Cảnh của mục.
        #expect(world.state.looks[.program] == ItemWorld.lookTwo)
        #expect(world.state.backgroundOverride == world.image)
        #expect(world.state.audio?.mediaID == world.audio)
        #expect(world.state.stageMessage == "Chuẩn bị")
        #expect(world.state.failedActions.isEmpty)
        // Sang trang khác trong cùng mục: không chạy lại.
        world.controller.send(.setStageMessage(nil))
        world.enter(world.itemA, slide: 1)
        #expect(world.state.stageMessage == nil)
    }

    @Test("Trang thắng mục: hành động của trang đầu chạy sau hành động của mục")
    func slideWinsOverItem() {
        let world = ItemWorld()
        let slideLook = ItemWorld.lookOne
        // Bộ "Thông báo" có trang mang hành động đổi Cảnh.
        let slide = Slide(id: fixedID(1720), actions: [.setLook(.program, lookID: slideLook)])
        let group = SlideGroup(id: fixedID(1721), label: GroupLabel(kind: .custom, custom: "Trang"), slides: [slide])
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let board = Presentation(
            id: fixedID(1722), kind: .generic, title: "Thông báo", createdAt: created, modifiedAt: created,
            groups: [group])
        world.library.provider.presentations[board.id] = board
        let item = PlanPresentationItem(
            id: fixedID(1723), presentationID: board.id, entryActions: [.setLook(.program, lookID: ItemWorld.lookTwo)])
        world.library.provider.plans[world.planID]?.items.append(.presentation(item))
        world.enter(item.id)
        #expect(world.state.looks[.program] == slideLook)
    }

    @Test("Một hành động hỏng không chặn phần còn lại; có cảnh báo")
    func failureIsolated() {
        let world = ItemWorld(a: [
            .setLayerMedia(.overlay, "999999999999"), .setLook(.broadcast, lookID: fixedID(4040)),
            .runMacro(fixedID(4041)), .setInputLive(InputSourceID("camera-khong-co"), true),
            .setStageMessage("Vẫn hiện"), .setCaptionsVisible(.program, true),
        ])
        world.enter(world.itemA)
        #expect(world.state.stageMessage == "Vẫn hiện")
        #expect(world.state.captions.visible.contains(.program))
        #expect(world.state.failedActions.count == 4)
    }

    @Test("Chiếu trần (⌥) và công tắc tổng tắt: hành động của mục không chạy; Cảnh của mục vẫn đổi như trước")
    func bareAndMasterSwitch() {
        let world = ItemWorld(a: [.setStageMessage("Không hiện")], aLook: ItemWorld.lookOne)
        world.enter(world.itemA, runActions: false)
        #expect(world.state.stageMessage == nil)
        #expect(world.state.looks[.program] == ItemWorld.lookOne)

        let other = ItemWorld(a: [.setStageMessage("Không hiện")])
        var settings = other.state.settings
        settings.runSlideActions = false
        other.controller.updateSettings(settings)
        other.enter(other.itemA)
        #expect(other.state.stageMessage == nil)
    }

    @Test("Khoá: hành động vẫn chạy. Tập dượt: nhạc bị giữ, không tính là lỗi")
    func lockAndRehearsal() {
        let world = ItemWorld(a: [.playAudio("fedcba987654", loop: false), .setStageMessage("Khoá")])
        world.controller.send(.setLocked(true))
        world.controller.send(.setRehearsal(true))
        world.enter(world.itemA)
        #expect(world.state.stageMessage == "Khoá")
        #expect(world.state.audio == nil)
        #expect(world.state.failedActions.isEmpty)
    }

    @Test("Đếm ngược theo thời lượng mục: đặt và chạy; mục không có thời lượng thì bỏ qua, không cảnh báo")
    func itemCountdown() {
        let world = ItemWorld(a: [.startItemCountdown(2)], aDuration: 300, b: [.startItemCountdown(3)])
        world.enter(world.itemA)
        #expect(world.state.timers[2]?.setup == .countdown(duration: 300))
        #expect(world.state.timers[2]?.isRunning == true)
        world.enter(world.itemB)
        #expect(world.state.timers[3] == nil)
        #expect(world.state.failedActions.isEmpty)
        // Đồng hồ không trả lại khi rời mục.
        #expect(world.state.timers[2]?.isRunning == true)
    }

    @Test("Thao tác nhanh trong hành động của mục chạy đủ bước")
    func macroInItem() {
        let world = ItemWorld(
            a: [.runMacro(fixedID(1710))], macroSteps: [.setStageMessage("Từ thao tác"), .setMediaMuted(false)])
        world.enter(world.itemA)
        #expect(world.state.stageMessage == "Từ thao tác")
    }

    @Test("Mục media có lớp chiếu riêng: hành động chạy, không ghi bản trả lại")
    func layeredMediaItem() {
        let world = ItemWorld(layered: [.setStageMessage("Clip"), .setLook(.program, lookID: ItemWorld.lookOne)])
        world.enter(world.itemMedia)
        #expect(world.state.overlayMedia == world.video)
        #expect(world.state.stageMessage == "Clip")
        #expect(world.state.looks[.program] == ItemWorld.lookOne)
        #expect(world.state.itemRestore == nil)
    }

    @Test("L4: tới mục media có lớp riêng bằng Next cũng chạy hành động khi vào mục như bấm thẳng")
    func layeredMediaItemByNext() {
        let world = ItemWorld(layered: [.setStageMessage("Clip")])
        world.enter(world.itemC)
        world.controller.send(.next)
        #expect(world.state.overlayMedia == world.video)
        #expect(world.state.stageMessage == "Clip")
    }

    // MARK: - Trả lại khi rời mục

    @Test("Rời mục: Cảnh, nền, Zoom, phụ đề, thông báo trở về như trước; nhạc của hành động mờ dần")
    func restoresOnLeave() {
        let world = ItemWorld(a: [
            .setLook(.program, lookID: ItemWorld.lookTwo), .setLayerMedia(.overlay, "0123456789ab"),
            .setInputLive(.zoomWindow, true), .setCaptionsVisible(.program, true), .setStageMessage("Mục A"),
            .playAudio("fedcba987654", loop: true),
        ])
        world.controller.send(.setLook(.program, lookID: ItemWorld.lookOne))
        world.controller.send(.setStageMessage("Trước"))
        world.enter(world.itemA)
        #expect(world.state.pinnedInput?.id == .zoomWindow)
        #expect(world.state.itemRestore?.itemID == world.itemA)
        let outputs = world.sink.outputs.count
        world.enter(world.itemC)
        #expect(world.sink.outputs.count == outputs + 1)
        #expect(world.state.looks[.program] == ItemWorld.lookOne)
        #expect(world.state.overlayMedia == nil)
        #expect(world.state.pinnedInput == nil)
        #expect(!world.state.captions.visible.contains(.program))
        #expect(world.state.stageMessage == "Trước")
        #expect(world.state.audio?.fadeOutUntil != nil)
        #expect(world.state.itemRestore == nil)
    }

    @Test("Tay người thắng máy: thứ người trực đã đổi trong lúc mục chiếu thì không trả")
    func manualChangeWins() {
        let world = ItemWorld(a: [.setLook(.program, lookID: ItemWorld.lookTwo), .setStageMessage("Mục A")])
        world.enter(world.itemA)
        world.controller.send(.setLook(.program, lookID: ItemWorld.lookOne))
        world.enter(world.itemC)
        #expect(world.state.looks[.program] == ItemWorld.lookOne)
        #expect(world.state.stageMessage == nil)
    }

    @Test("Mục kế tự đặt cùng thứ: không đổi hai lần; rời mục kế vẫn về giá trị ban đầu")
    func nextItemOwnsKey() {
        let world = ItemWorld(
            a: [.setLayerMedia(.background, "b1b2b3b4b5b6"), .setStageMessage("A")],
            b: [.setLayerMedia(.background, "b1b2b3b4b5b6"), .setStageMessage("B")])
        world.enter(world.itemA)
        guard case .media(_, let since)? = world.state.layers[.background] else {
            Issue.record("Nền chưa ghim")
            return
        }
        world.clock.advance(by: 5)
        world.enter(world.itemB)
        // Cùng video: không ghim lại, video chạy tiếp (không phát lại từ đầu).
        #expect(world.state.layers[.background] == .media(world.video, startedAt: since))
        #expect(world.state.stageMessage == "B")
        world.enter(world.itemC)
        #expect(world.state.backgroundOverride == nil)
        #expect(world.state.stageMessage == nil)
    }

    @Test("Mục cũ chỉ có Cảnh khi vào mục: rời mục giữ cảnh như trước TD.9; bật trả lại thì trả")
    func legacyLookKeepsBehavior() {
        let world = ItemWorld(aLook: ItemWorld.lookOne)
        world.enter(world.itemA)
        world.enter(world.itemC)
        #expect(world.state.looks[.program] == ItemWorld.lookOne)

        let restoring = ItemWorld(aLook: ItemWorld.lookOne, aRestore: true)
        restoring.enter(restoring.itemA)
        restoring.enter(restoring.itemC)
        #expect(restoring.state.looks[.program] == nil)
    }

    @Test("Tắt trả lại: rời mục giữ nguyên những gì mục đã đặt")
    func restoreDisabled() {
        let world = ItemWorld(a: [.setStageMessage("Giữ")], aRestore: false)
        world.enter(world.itemA)
        #expect(world.state.itemRestore == nil)
        world.enter(world.itemC)
        #expect(world.state.stageMessage == "Giữ")
    }

    @Test("Trở lại mục trước: mục sau trả lại, mục trước chạy lại hành động của nó")
    func goingBack() {
        let world = ItemWorld(a: [.setStageMessage("A")], b: [.setLook(.program, lookID: ItemWorld.lookTwo)])
        world.enter(world.itemA)
        world.controller.send(.next)
        world.controller.send(.next)
        world.controller.send(.next)
        world.controller.send(.next)
        #expect(world.state.live?.source == .planItem(planID: world.planID, itemID: world.itemB))
        // Rời A sang B: thông báo của A được trả; B đổi Cảnh.
        #expect(world.state.stageMessage == nil)
        #expect(world.state.looks[.program] == ItemWorld.lookTwo)
        world.enter(world.itemA, slide: 3)
        #expect(world.state.live?.source == .planItem(planID: world.planID, itemID: world.itemA))
        #expect(world.state.looks[.program] == nil)
        #expect(world.state.stageMessage == "A")
    }

    @Test("Chiếu nguồn ngoài chương trình rồi trở về: không chạy lại, bản trả lại vẫn giữ")
    func outsideInterlude() {
        let world = ItemWorld(a: [.setStageMessage("A")])
        world.enter(world.itemA)
        world.controller.send(.setStageMessage("Tay"))
        world.controller.send(.goLive(world.library.songSource, slideIndex: 0))
        #expect(world.state.itemRestore?.itemID == world.itemA)
        world.enter(world.itemA, slide: 1)
        #expect(world.state.stageMessage == "Tay")
        world.controller.send(.setStageMessage("A"))
        world.enter(world.itemC)
        #expect(world.state.stageMessage == nil)
    }

    @Test("Đóng băng: trạng thái đổi, đầu ra giữ hình; bỏ Đóng băng thì lên đúng")
    func freeze() {
        let world = ItemWorld(a: [.setLook(.program, lookID: ItemWorld.lookTwo)])
        world.controller.send(.setFreeze(true))
        let held = world.controller.lastProgramPublished
        world.enter(world.itemA)
        #expect(world.state.looks[.program] == ItemWorld.lookTwo)
        #expect(world.controller.lastProgramPublished == held)
        world.controller.send(.setFreeze(false))
        world.enter(world.itemC)
        #expect(world.state.looks[.program] == nil)
    }

    // MARK: - Khôi phục sau crash

    @Test("Khôi phục: bản trả lại còn, không chạy lại hành động; sang mục khác thì trả đúng")
    func crashRecovery() throws {
        let world = ItemWorld(a: [.setStageMessage("A"), .playAudio("fedcba987654", loop: true)])
        world.enter(world.itemA)
        let snapshot = ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "1")
        let decoded = try #require(ShowSnapshot.decode(try snapshot.encoded()))
        #expect(decoded.itemRestore == world.state.itemRestore)
        let (state, _) = decoded.restoredState(provider: world.library.provider, now: world.clock.now)
        #expect(state.itemRestore == world.state.itemRestore)
        let reopened = ShowController(
            provider: world.library.provider, sink: RecordingSink(), resolver: FakeResolver(),
            log: InMemoryServiceLog(), clock: world.clock, state: state)
        // Trang kế trong cùng mục: không chạy lại.
        reopened.send(.setStageMessage("A"))
        reopened.send(.next)
        #expect(reopened.state.itemRestore?.itemID == world.itemA)
        reopened.send(.goLive(.planItem(planID: world.planID, itemID: world.itemC), slideIndex: 0))
        #expect(reopened.state.stageMessage == nil)
    }

    @Test("Bản trả lại hỏng trong ảnh chụp: bỏ nó, phần còn lại vẫn đọc")
    func snapshotRobustness() throws {
        let world = ItemWorld(a: [.setStageMessage("A")])
        world.enter(world.itemA)
        let snapshot = ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "1")
        var object = try #require(
            try JSONSerialization.jsonObject(with: try snapshot.encoded()) as? [String: Any])
        object["itemRestore"] = ["planID": 7]
        let broken = try #require(ShowSnapshot.decode(try JSONSerialization.data(withJSONObject: object)))
        #expect(broken.itemRestore == nil)
        #expect(broken.stageMessage == "A")
    }

    // MARK: - Kiểm tra trước buổi nhóm (TD.8)

    @Test("Kiểm tra trước buổi nhóm: hành động trỏ tới media, Cảnh, nguồn, Thao tác nhanh đã mất")
    func preflightScansEntryActions() async throws {
        let fixture = try PreflightFixture()
        let macro = Macro(id: fixedID(1730), name: "Mở đầu", steps: [.setLook(.broadcast, lookID: fixedID(1731))])
        fixture.provider.macros[macro.id] = macro
        let item = PlanPresentationItem(
            id: fixedID(1732), presentationID: fixture.library.song.id,
            entryActions: [
                .setLayerMedia(.background, "999999999999"), .setLook(.program, lookID: fixedID(1733)),
                .setLook(.program, lookID: fixedID(1733)), .setInputLive(InputSourceID("camera-khong-co"), true),
                .setInputLive(InputSourceID("camera-khong-co"), false), .runMacro(fixedID(1734)),
                .runMacro(macro.id), .setLook(.program, lookID: OutputLook.fullScreenID),
            ])
        let report = await fixture.report([.presentation(item)])
        let broken = report.findings.filter { $0.kind == .brokenItemAction }
        #expect(
            Set(broken.map(\.subject)) == [
                "look:\(fixedID(1733).uuidString)", "input:camera-khong-co", "macro:\(fixedID(1734).uuidString)",
                "look:\(fixedID(1731).uuidString)",
            ])
        #expect(broken.count == 4)
        #expect(broken.allSatisfy { $0.planItemID == item.id && $0.severity == .shouldFix })
        #expect(report.findings.contains { $0.kind == .missingMedia && $0.subject == "999999999999" })
        // Chương trình sạch không có điểm này.
        #expect(await fixture.report().findings.allSatisfy { $0.kind != .brokenItemAction })
    }

    @Test("Kiểm tra trước buổi nhóm: mốc trên clip trỏ tới Thao tác nhanh đã xoá (N3b.2)")
    func preflightScansMediaCues() async throws {
        let fixture = try PreflightFixture()
        let macro = Macro(id: fixedID(1740), name: "Đèn xem clip", steps: [])
        fixture.provider.macros[macro.id] = macro
        let mediaID = fixture.library.media
        fixture.provider.mediaInfos[mediaID] = MediaAssetInfo(
            id: mediaID, kind: .video, originalName: "clip.mp4", fileExtension: "mp4",
            importedAt: Date(timeIntervalSince1970: 0),
            cues: [
                MediaCue(anchor: .fromStart(5), effect: .runMacro(macro.id)),
                MediaCue(anchor: .fromStart(9), effect: .runMacro(fixedID(1741))),
                MediaCue(anchor: .fromStart(12), effect: .runMacro(fixedID(1741))),
                MediaCue(anchor: .fromStart(15), effect: .runMacro(fixedID(1742)), enabled: false),
            ])
        let broken = await fixture.report().findings.filter { $0.kind == .brokenItemAction }
        #expect(broken.map(\.subject) == ["macro:\(fixedID(1741).uuidString)"])
        #expect(broken.first?.planItemID == fixedID(304))
    }

    // MARK: - L2: rời mục có hành động đổi nguồn vào

    @Test("L2: Dải Zoom đang bật trước mục đổi nguồn vào: rời mục trả lại Dải, không thành Sân khấu toàn màn")
    func restoresZoomRibbon() {
        let world = ItemWorld(b: [.setInputLive(.zoomWindow, true)])
        world.library.provider.inputs[.zoomFeed(.stage)] = InputRef(
            id: .zoomFeed(.stage), crop: UnitRect(x: 0, y: 0, width: 1, height: 1))
        world.enter(world.itemA)
        #expect(world.controller.send(.setZoomRibbon(true)) == .applied)
        #expect(world.state.zoomRibbon)
        world.enter(world.itemB)
        // Hành động "Bật Zoom" đổi sang Zoom toàn màn (cửa sổ hay Sân khấu tuỳ Cầu nối), tắt Dải.
        #expect(world.state.pinnedInput != nil)
        #expect(!world.state.zoomRibbon)
        world.enter(world.itemC)
        #expect(world.state.pinnedInput?.id == .zoomFeed(.stage))
        #expect(world.state.zoomRibbon)
    }

    @Test("L2: nguồn đang ghim ở Nền, mục đưa nó lên lớp Zoom: rời mục trả nguồn về Nền, lớp Zoom trống")
    func restoresInputOnBackground() {
        let world = ItemWorld(b: [.setInputLive(.zoomWindow, true)])
        world.enter(world.itemA)
        #expect(world.controller.send(.setLayerInput(.background, .zoomWindow)) == .applied)
        world.enter(world.itemB)
        #expect(world.state.pinnedInput?.id == .zoomWindow)
        if case .input? = world.state.layers[.background] { Issue.record("Nguồn còn ở Nền") }
        world.enter(world.itemC)
        #expect(world.state.pinnedInput == nil)
        guard case .input(let ref)? = world.state.layers[.background] else {
            Issue.record("Nền không có lại nguồn")
            return
        }
        #expect(ref.id == .zoomWindow)
    }
}
