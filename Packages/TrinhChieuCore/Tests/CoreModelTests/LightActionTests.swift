import Foundation
import Testing

@testable import CoreModel

/// Thư viện cho test hành động đèn (TL.8): bốn Cảnh đèn nền (X, Y, A, B), hai cảnh chồng (O, Q), một Thao tác nhanh
/// và chương trình ba mục; mỗi mục trỏ tới một bộ trình chiếu riêng hai trang mà test đặt hành động.
@MainActor struct LightWorld {
    static let sceneX = fixedID(3101)
    static let sceneY = fixedID(3102)
    static let sceneA = fixedID(3103)
    static let sceneB = fixedID(3104)
    static let overlayO = fixedID(3111)
    static let overlayQ = fixedID(3112)
    static let gone = fixedID(3199)

    static let catalog: [UUID: LightSceneRef] = [
        sceneX: LightSceneRef(id: sceneX, name: "Nền X", isOverlay: false),
        sceneY: LightSceneRef(id: sceneY, name: "Nền Y", isOverlay: false),
        sceneA: LightSceneRef(id: sceneA, name: "Thờ phượng", isOverlay: false),
        sceneB: LightSceneRef(id: sceneB, name: "Giảng", isOverlay: false),
        overlayO: LightSceneRef(id: overlayO, name: "Điệp khúc", isOverlay: true),
        overlayQ: LightSceneRef(id: overlayQ, name: "Bục", isOverlay: true),
    ]

    let provider = InMemoryContentProvider()
    let lights: RecordingLightingSink
    let controller: ShowController
    let clock = FakeClock()
    let planID = fixedID(3000)
    let itemA = fixedID(3001)
    let itemB = fixedID(3002)
    let itemC = fixedID(3003)
    let macroID = fixedID(3010)

    init(
        a: [SlideAction] = [], aRestore: Bool? = nil, aSlides: [[SlideAction]] = [[], []],
        b: [SlideAction] = [], bSlides: [[SlideAction]] = [[], []], c: [SlideAction] = [],
        macroSteps: [SlideAction] = [], baseBefore: UUID? = LightWorld.sceneX, available: Bool = true,
        attachSink: Bool = true
    ) {
        provider.macros[macroID] = Macro(id: macroID, name: "Đèn mở đầu", steps: macroSteps)
        provider.lightScenes = available ? .available(Self.catalog) : .unavailable
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let provider = self.provider
        func deck(_ number: Int, _ slides: [[SlideAction]]) -> UUID {
            let id = fixedID(3020 + number)
            let pages = slides.enumerated().map { index, actions in
                Slide(id: fixedID(3040 + number * 10 + index), actions: actions)
            }
            let group = SlideGroup(
                id: fixedID(3030 + number), label: GroupLabel(kind: .custom, custom: "Trang"), slides: pages)
            provider.presentations[id] = Presentation(
                id: id, kind: .generic, title: "Bộ \(number)", createdAt: created, modifiedAt: created, groups: [group])
            return id
        }
        let items: [ServicePlanItem] = [
            .presentation(
                PlanPresentationItem(
                    id: itemA, presentationID: deck(1, aSlides), entryActions: a, restoreOnLeave: aRestore)),
            .presentation(PlanPresentationItem(id: itemB, presentationID: deck(2, bSlides), entryActions: b)),
            .presentation(PlanPresentationItem(id: itemC, presentationID: deck(3, [[]]), entryActions: c)),
        ]
        provider.plans[planID] = ServicePlan(id: planID, title: "Chúa Nhật", date: "2026-12-20", items: items)
        lights = RecordingLightingSink(
            scenes: Self.catalog.mapValues(\.isOverlay), baseSceneID: baseBefore)
        controller = ShowController(
            provider: provider, sink: RecordingSink(), resolver: FakeResolver(), log: InMemoryServiceLog(),
            clock: clock, lightingSink: attachSink ? lights : nil)
        controller.send(.loadPlan(planID: planID))
    }

    var state: ShowState { controller.state }
    var commands: [RecordingLightingSink.Command] { lights.commands }

    @discardableResult
    func enter(_ itemID: UUID, slide: Int = 0, runActions: Bool = true) -> CommandResult {
        controller.send(.goLive(.planItem(planID: planID, itemID: itemID), slideIndex: slide, runActions: runActions))
    }
}

@MainActor @Suite("TL.8: hành động đèn ở trang, mục, Thao tác nhanh")
struct LightActionTests {
    typealias W = LightWorld

    // MARK: - Định dạng tệp

    @Test("Hai kiểu mới khứ hồi; fade chỉ ghi khi có; tệp cũ không đổi")
    func roundTrip() throws {
        let actions: [SlideAction] = [
            .runLightScene(W.sceneA, fade: 2.5), .runLightScene(W.sceneB, fade: nil),
            .releaseLightScene(W.overlayO, fade: 0),
        ]
        let data = try JSONEncoder().encode(actions)
        #expect(try JSONDecoder().decode([SlideAction].self, from: data) == actions)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let one = String(decoding: try encoder.encode(SlideAction.runLightScene(W.sceneB, fade: nil)), as: UTF8.self)
        #expect(one == #"{"scene":"\#(W.sceneB.uuidString)","type":"runLightScene"}"#)
        let old = #"{"text":"A","type":"setStageMessage"}"#
        let decoded = try JSONDecoder().decode(SlideAction.self, from: Data(old.utf8))
        #expect(String(decoding: try encoder.encode(decoded), as: UTF8.self) == old)
    }

    @Test("fade vô hạn thành theo cảnh, âm và quá 300 bị kẹp; kiểu lạ cạnh kiểu đèn bị bỏ từng phần tử")
    func validation() throws {
        #expect(SlideAction.runLightScene(W.sceneA, fade: .infinity).validated == .runLightScene(W.sceneA, fade: nil))
        #expect(SlideAction.runLightScene(W.sceneA, fade: .nan).validated == .runLightScene(W.sceneA, fade: nil))
        #expect(SlideAction.runLightScene(W.sceneA, fade: -3).validated == .runLightScene(W.sceneA, fade: 0))
        #expect(
            SlideAction.releaseLightScene(W.overlayO, fade: 900).validated == .releaseLightScene(W.overlayO, fade: 300))
        let json = """
            {"schemaVersion":1,"id":"\(W.gone.uuidString)","name":"Đèn","steps":[\
            {"type":"runLightScene","scene":"\(W.sceneA.uuidString)","fade":2},\
            {"type":"lightCue","cue":3},{"type":"runLightScene"},\
            {"type":"releaseLightScene","scene":"\(W.overlayO.uuidString)"}]}
            """
        let macro = try JSONDecoder().decode(Macro.self, from: Data(json.utf8))
        #expect(macro.steps == [.runLightScene(W.sceneA, fade: 2), .releaseLightScene(W.overlayO, fade: nil)])
        #expect(SlideAction.runLightScene(W.sceneA, fade: nil).command() == nil)
        #expect(SlideAction.runLightScene(W.sceneA, fade: nil).restoreKeys(macro: { _ in nil }).isEmpty)
    }

    @Test("ControlAction.lightScene khứ hồi JSON; không thuộc remote, không chạy khi đang gõ")
    func controlAction() throws {
        let action = ControlAction.lightScene(2)
        let data = try JSONEncoder().encode(action)
        #expect(String(decoding: data, as: UTF8.self).contains(#""index":2"#))
        #expect(try JSONDecoder().decode(ControlAction.self, from: data) == action)
        #expect(!action.isRemoteSafe)
        #expect(!action.isSafeWhileTyping)
    }

    @Test("Danh mục phím: nhóm Đèn chỉ khi có danh sách cảnh, chín dòng kèm tên")
    func keyCatalog() {
        let without = KeyBindingCatalog.groups(macros: [], bindings: [])
        #expect(!without.contains { $0.title == "Đèn" })
        let with = KeyBindingCatalog.groups(macros: [], bindings: [], lightScenes: ["Thờ phượng"])
        let group = with.first { $0.title == "Đèn" }
        #expect(group?.rows.count == KeyBindingCatalog.lightSceneSlots)
        #expect(group?.rows.first?.action == .lightScene(0))
    }

    // MARK: - Chạy

    @Test("Trang có đèn: một lệnh; ⌥ bấm, Chạy hành động tắt, Tập dượt: không lệnh nào")
    func slideRunsOnce() {
        let world = W(aSlides: [[.runLightScene(W.sceneA, fade: 3)], []])
        world.enter(world.itemA)
        #expect(world.commands == [.run(W.sceneA, fade: 3)])

        let quiet = W(aSlides: [[.runLightScene(W.sceneA, fade: nil)], []])
        quiet.enter(quiet.itemA, runActions: false)
        var settings = quiet.state.settings
        settings.runSlideActions = false
        quiet.controller.updateSettings(settings)
        quiet.enter(quiet.itemB)
        quiet.enter(quiet.itemA)
        quiet.controller.send(.setRehearsal(true))
        settings.runSlideActions = true
        quiet.controller.updateSettings(settings)
        quiet.enter(quiet.itemB)
        quiet.enter(quiet.itemA)
        #expect(quiet.commands.isEmpty)
        #expect(quiet.state.failedActions.isEmpty)
    }

    @Test("Mục đèn A, trang đầu đèn B: chỉ B; chạy rồi nhả cùng cảnh chồng: chỉ lệnh sau")
    func merging() {
        let world = W(a: [.runLightScene(W.sceneA, fade: nil)], aSlides: [[.runLightScene(W.sceneB, fade: nil)], []])
        world.enter(world.itemA)
        #expect(world.commands == [.run(W.sceneB, fade: nil)])

        let overlay = W(aSlides: [
            [.runLightScene(W.overlayO, fade: nil), .releaseLightScene(W.overlayO, fade: 1)], [],
        ])
        overlay.enter(overlay.itemA)
        #expect(overlay.commands == [.release(W.overlayO, fade: 1)])
    }

    @Test("Thứ tự xả: nhả chồng, chạy nền, chạy chồng")
    func flushOrder() {
        let world = W(
            aSlides: [
                [
                    .runLightScene(W.overlayQ, fade: nil), .runLightScene(W.sceneA, fade: nil),
                    .releaseLightScene(W.overlayO, fade: nil),
                ], [],
            ])
        world.lights.runningOverlays = [W.overlayO]
        world.enter(world.itemA)
        #expect(
            world.commands == [.release(W.overlayO, fade: nil), .run(W.sceneA, fade: nil), .run(W.overlayQ, fade: nil)])
    }

    @Test("Không có nơi nhận, điều khiển đèn tắt: không lệnh, không lỗi; cảnh đã xoá: lỗi, hình vẫn đổi")
    func silentAndMissing() {
        for world in [
            W(aSlides: [[.runLightScene(W.sceneA, fade: nil)], []], attachSink: false),
            W(aSlides: [[.runLightScene(W.sceneA, fade: nil)], []], available: false),
        ] {
            world.enter(world.itemA)
            #expect(world.commands.isEmpty)
            #expect(world.state.failedActions.isEmpty)
        }
        let world = W(aSlides: [[.runLightScene(W.gone, fade: nil), .setStageMessage("Chào")], []])
        world.enter(world.itemA)
        #expect(world.commands.isEmpty)
        #expect(world.state.failedActions == [.runLightScene(W.gone, fade: nil)])
        #expect(world.state.stageMessage == "Chào")
        #expect(world.state.live?.source == .planItem(planID: world.planID, itemID: world.itemA))
    }

    @Test("Nhả Cảnh đèn nền, nơi nhận từ chối: ghi lỗi")
    func rejected() {
        let world = W(aSlides: [[.releaseLightScene(W.sceneA, fade: nil)], []])
        world.enter(world.itemA)
        #expect(world.commands.isEmpty)
        #expect(world.state.failedActions == [.releaseLightScene(W.sceneA, fade: nil)])

        let full = W(aSlides: [[.runLightScene(W.overlayO, fade: nil)], []])
        full.lights.forcedResult = .rejected
        full.enter(full.itemA)
        #expect(full.state.failedActions == [.runLightScene(W.overlayO, fade: nil)])
    }

    @Test("Đóng băng giữ lệnh, bỏ Đóng băng thì xả cảnh nền cuối; Tập dượt bỏ bộ giữ")
    func freezeAndRehearsal() {
        let world = W(
            a: [.runLightScene(W.sceneA, fade: nil)], b: [.runLightScene(W.sceneB, fade: nil)],
            c: [.runLightScene(W.sceneY, fade: nil)])
        world.controller.send(.setFreeze(true))
        world.enter(world.itemA)
        world.enter(world.itemB)
        world.enter(world.itemC)
        #expect(world.commands.isEmpty)
        world.controller.send(.setFreeze(false))
        #expect(world.commands == [.run(W.sceneY, fade: nil)])

        let rehearse = W(a: [.runLightScene(W.sceneA, fade: nil)])
        rehearse.controller.send(.setFreeze(true))
        rehearse.enter(rehearse.itemA)
        rehearse.controller.send(.setRehearsal(true))
        rehearse.controller.send(.setFreeze(false))
        #expect(rehearse.commands.isEmpty)
    }

    @Test("Thao tác nhanh có bước đèn: bấm tay chạy")
    func macroRuns() {
        let world = W(macroSteps: [.runLightScene(W.sceneB, fade: 2), .setStageMessage("Mở đầu")])
        world.controller.send(.runMacro(world.macroID))
        #expect(world.commands == [.run(W.sceneB, fade: 2)])
    }

    // MARK: - Trả lại khi rời mục

    @Test("Vào mục nền X sang A, bật chồng O; rời mục: về X, nhả O")
    func restoreOnLeave() {
        let world = W(a: [.runLightScene(W.sceneA, fade: nil), .runLightScene(W.overlayO, fade: nil)])
        world.enter(world.itemA)
        #expect(
            world.state.itemRestore?.light
                == LightRestore(baseBefore: W.sceneX, baseSet: W.sceneA, overlaysStarted: [W.overlayO]))
        world.lights.clearCommands()
        world.enter(world.itemC)
        #expect(world.commands == [.release(W.overlayO, fade: nil), .run(W.sceneX, fade: nil)])
    }

    @Test("Người trực tự đổi nền giữa mục: không trả nền; chưa có nền lúc vào: không lệnh nền")
    func handWins() {
        let world = W(a: [.runLightScene(W.sceneA, fade: nil)])
        world.enter(world.itemA)
        world.lights.baseSceneID = W.sceneY
        world.lights.clearCommands()
        world.enter(world.itemC)
        #expect(world.commands.isEmpty)

        let dark = W(a: [.runLightScene(W.sceneA, fade: nil)], baseBefore: nil)
        dark.enter(dark.itemA)
        dark.lights.clearCommands()
        dark.enter(dark.itemC)
        #expect(dark.commands.isEmpty)
    }

    @Test("Mục kế tự đặt nền: không trả X ở giữa, rời mục kế thì về X")
    func carryBase() {
        let world = W(a: [.runLightScene(W.sceneA, fade: nil)], b: [.runLightScene(W.sceneB, fade: nil)])
        world.enter(world.itemA)
        world.lights.clearCommands()
        world.enter(world.itemB)
        #expect(world.commands == [.run(W.sceneB, fade: nil)])
        #expect(world.state.itemRestore?.light?.baseBefore == W.sceneX)
        world.lights.clearCommands()
        world.enter(world.itemC)
        #expect(world.commands == [.run(W.sceneX, fade: nil)])
    }

    @Test("Không trả lại khi tắt; chồng đã chạy từ trước không nhả; hành động của trang không tính")
    func noRestoreCases() {
        let off = W(a: [.runLightScene(W.sceneA, fade: nil)], aRestore: false)
        off.enter(off.itemA)
        off.lights.clearCommands()
        off.enter(off.itemC)
        #expect(off.commands.isEmpty)

        let before = W(a: [.runLightScene(W.overlayO, fade: nil)])
        before.lights.runningOverlays = [W.overlayO]
        before.enter(before.itemA)
        #expect(before.state.itemRestore?.light == nil)
        before.lights.clearCommands()
        before.enter(before.itemC)
        #expect(before.commands.isEmpty)

        let slideOnly = W(aSlides: [[.runLightScene(W.sceneA, fade: nil)], []])
        slideOnly.enter(slideOnly.itemA)
        #expect(slideOnly.state.itemRestore == nil)
    }

    @Test("Mục kế tự chạy cùng cảnh chồng: không nhả")
    func nextKeepsOverlay() {
        let world = W(a: [.runLightScene(W.overlayO, fade: nil)], b: [.runLightScene(W.overlayO, fade: nil)])
        world.enter(world.itemA)
        world.lights.clearCommands()
        world.enter(world.itemB)
        #expect(!world.commands.contains(.release(W.overlayO, fade: nil)))
    }

    @Test("Bước đèn của Thao tác nhanh gắn vào mục tính vào bản trả lại")
    func macroInItem() {
        let world = W(a: [.runMacro(fixedID(3010))], macroSteps: [.runLightScene(W.sceneA, fade: nil)])
        world.enter(world.itemA)
        #expect(world.state.itemRestore?.light?.baseSet == W.sceneA)
        world.lights.clearCommands()
        world.enter(world.itemC)
        #expect(world.commands == [.run(W.sceneX, fade: nil)])
    }

    @Test("Cảnh cũ đã xoá khi trả lại: không ghi lỗi")
    func restoreMissingIsSilent() {
        let world = W(a: [.runLightScene(W.sceneA, fade: nil)], baseBefore: W.gone)
        world.enter(world.itemA)
        world.lights.clearCommands()
        world.enter(world.itemC)
        #expect(world.commands == [.run(W.gone, fade: nil)])
        #expect(world.state.failedActions.isEmpty)
    }

    @Test("Sổ trạng thái: light khứ hồi; sổ cũ không có light đọc được; khôi phục không gọi nơi nhận")
    func journal() throws {
        let record = ItemRestore(
            planID: fixedID(1), itemID: fixedID(2), changes: [],
            light: LightRestore(baseBefore: W.sceneX, baseSet: W.sceneA, overlaysStarted: [W.overlayO]))
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(ItemRestore.self, from: data) == record)
        let old = #"{"planID":"\#(fixedID(1).uuidString)","itemID":"\#(fixedID(2).uuidString)","changes":[]}"#
        #expect(try JSONDecoder().decode(ItemRestore.self, from: Data(old.utf8)).light == nil)

        let world = W(a: [.runLightScene(W.sceneA, fade: nil)])
        world.enter(world.itemA)
        let saved = world.state
        let lights = RecordingLightingSink(scenes: W.catalog.mapValues(\.isOverlay), baseSceneID: W.sceneA)
        let restored = ShowController(
            provider: world.provider, sink: RecordingSink(), resolver: FakeResolver(), log: InMemoryServiceLog(),
            clock: FakeClock(), state: saved, lightingSink: lights)
        #expect(lights.commands.isEmpty)
        restored.send(.goLive(.planItem(planID: world.planID, itemID: world.itemC), slideIndex: 0))
        #expect(lights.commands == [.run(W.sceneX, fade: nil)])
    }

    @Test("20 hạt giống: mỗi lần bấm nhiều nhất một lệnh nền; Tập dượt, không có nơi nhận: không lệnh")
    func randomPresses() {
        let pool: [SlideAction] = [
            .runLightScene(W.sceneA, fade: nil), .runLightScene(W.sceneB, fade: 1),
            .runLightScene(W.overlayO, fade: nil),
            .releaseLightScene(W.overlayO, fade: nil), .runLightScene(W.gone, fade: nil), .runMacro(fixedID(3010)),
            .releaseLightScene(W.sceneA, fade: nil),
        ]
        for seed in 1...20 {
            var rng = FuzzRandom(seed: UInt64(seed))
            func pick() -> [SlideAction] {
                (0..<Int.random(in: 0...4, using: &rng)).map { _ in pool.randomElement(using: &rng) ?? pool[0] }
            }
            let rehearsal = seed % 5 == 0
            let attached = seed % 7 != 0
            let world = W(
                a: pick(), aSlides: [pick(), pick()], b: pick(), bSlides: [pick(), pick()], c: pick(),
                macroSteps: [.runLightScene(W.sceneY, fade: nil), .runLightScene(W.overlayQ, fade: nil)],
                attachSink: attached)
            if rehearsal { world.controller.send(.setRehearsal(true)) }
            for _ in 0..<30 {
                let before = world.commands.count
                let item = [world.itemA, world.itemB, world.itemC].randomElement(using: &rng) ?? world.itemA
                world.enter(item, slide: Int.random(in: 0...1, using: &rng))
                if Int.random(in: 0...6, using: &rng) == 0 { world.controller.send(.setFreeze(true)) }
                if Int.random(in: 0...3, using: &rng) == 0 { world.controller.send(.setFreeze(false)) }
                let new = world.commands[before...]
                let bases = new.filter {
                    if case .run(let id, _) = $0 { return W.catalog[id]?.isOverlay == false }
                    return false
                }
                #expect(bases.count <= 1, "hạt giống \(seed)")
                if rehearsal || !attached { #expect(new.isEmpty, "hạt giống \(seed)") }
            }
        }
    }

    // MARK: - Bộ giữ

    @Test("Bộ giữ: trần 16, bỏ lệnh chồng cũ nhất, giữ lệnh nền")
    func queueCapacity() {
        var queue = LightOrderQueue()
        queue.add(LightOrder(kind: .run, sceneID: W.sceneA, isOverlay: false, fade: nil, action: nil))
        for index in 0..<20 {
            queue.add(LightOrder(kind: .run, sceneID: fixedID(4000 + index), isOverlay: true, fade: nil, action: nil))
        }
        #expect(queue.orders.count == LightOrderQueue.capacity)
        #expect(queue.orders.first?.sceneID == W.sceneA)
        #expect(queue.orders.last?.sceneID == fixedID(4019))
        #expect(queue.base(after: W.sceneX) == W.sceneA)
        #expect(queue.overlayRuns(fixedID(4019), running: false))
        #expect(!queue.overlayRuns(fixedID(4000), running: false))
    }

    // MARK: - Đếm nơi dùng

    @Test("Đếm nơi dùng một Cảnh đèn: mục, trang, Thao tác nhanh")
    func usage() {
        let world = W(
            a: [.runLightScene(W.sceneA, fade: nil)], aSlides: [[.runLightScene(W.sceneA, fade: 1)], []],
            macroSteps: [.runLightScene(W.sceneA, fade: nil), .runLightScene(W.sceneB, fade: nil)])
        let count = LightSceneUsage.count(
            of: W.sceneA, plan: world.provider.plans[world.planID], macros: Array(world.provider.macros.values),
            presentations: Array(world.provider.presentations.values))
        #expect(count == 3)
    }
}

@MainActor @Suite("TL.8: Kiểm tra trước buổi nhóm biết về đèn")
struct LightPreflightTests {
    typealias W = LightWorld

    func content(_ world: W) -> PreflightContent {
        let plan = world.provider.plans[world.planID] ?? ServicePlan(title: "Trống", date: "2026-12-20", items: [])
        return PreflightContent.capture(plan: plan, provider: world.provider)
    }

    @Test("Cảnh đã xoá, nhả Cảnh đèn nền: Nên sửa theo mục; trang trong mục và bước Thao tác nhanh cũng tính")
    func brokenTargets() async throws {
        let world = W(
            a: [.runLightScene(W.gone, fade: nil), .runMacro(fixedID(3010))],
            aSlides: [[.releaseLightScene(W.sceneA, fade: nil)], []],
            macroSteps: [.runLightScene(W.gone, fade: nil)])
        let captured = content(world)
        #expect(captured.lightActionCount == 3)
        #expect(captured.lightingAvailable)
        let found = try await ItemActionCheck().run(captured)
        #expect(Set(found.map(\.subject)) == ["lightScene:\(W.gone.uuidString)", "lightBase:\(W.sceneA.uuidString)"])
        #expect(found.allSatisfy { $0.kind == .brokenItemAction && $0.severity == .shouldFix })
        #expect(found.allSatisfy { $0.planItemID == world.itemA })
    }

    @Test("Điều khiển đèn tắt: một dòng Biết thôi; không có hành động đèn: không dòng nào")
    func lightingOff() async throws {
        let off = W(
            a: [.runLightScene(W.gone, fade: nil)], bSlides: [[.runLightScene(W.sceneA, fade: nil)]], available: false)
        let found = try await ItemActionCheck().run(content(off))
        #expect(found.map(\.kind) == [.lightingOff])
        #expect(found.first?.subject == "2")
        #expect(found.first?.severity == .info)
        let none = W(available: false)
        #expect(try await ItemActionCheck().run(content(none)).isEmpty)
    }

    @Test("Số liệu máy: dây, Giàn đèn, Tắt đèn, Cần tổng, Xem thử; công tắc tắt không dòng nào")
    func machine() async throws {
        let withActions = content(W(a: [.runLightScene(W.sceneA, fade: nil)]))
        let without = content(W())
        var facts = PreflightMachineFacts()
        #expect(try await MachineFactsCheck(facts: facts).run(withActions).isEmpty)
        facts.lighting = .init(
            cableConnected: false, rigIssueCount: 2, isBlackout: true, grandMaster: 0.05, isPreviewing: true)
        let found = try await MachineFactsCheck(facts: facts).run(withActions)
        #expect(
            found.map(\.kind) == [
                .lightCableMissing, .lightRigIssues, .lightBlackout, .lightMasterLow, .lightPreviewing,
            ])
        #expect(found.map(\.severity) == [.shouldFix, .shouldFix, .shouldFix, .shouldFix, .info])
        #expect(found[1].subject == "2")
        #expect(found[3].subject == "5")
        #expect(!found.contains { $0.severity == .blocking })
        let quiet = try await MachineFactsCheck(facts: facts).run(without)
        #expect(quiet.first { $0.kind == .lightCableMissing }?.severity == .info)
        facts.lighting = .init(cableConnected: true)
        #expect(try await MachineFactsCheck(facts: facts).run(withActions).isEmpty)
    }
}
