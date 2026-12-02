import Foundation
import Testing

@testable import CoreModel

/// Thư viện cho test chạy hành động theo trang (TD.4): thư viện mẫu, thêm một tệp nhạc, một ảnh, một Thao tác nhanh
/// và một bộ "Thông báo" có trang do test đặt.
@MainActor struct ActionWorld {
    let library = SampleLibrary()
    let sink = RecordingSink()
    let log = InMemoryServiceLog()
    let clock = FakeClock()
    let controller: ShowController
    let audio: MediaID = "fedcba987654"
    let image: MediaID = "0123456789ab"
    let missing: MediaID = "999999999999"
    let boardID = fixedID(700)
    let macroID = fixedID(710)
    let look = OutputLook.BuiltIn.allCases.map(\.id).first ?? fixedID(720)

    init(slides: [Slide], macroSteps: [SlideAction] = []) {
        library.provider.mediaURLs[audio] = URL(fileURLWithPath: "/tmp/fedcba987654.mp3")
        library.provider.mediaURLs[image] = URL(fileURLWithPath: "/tmp/0123456789ab.png")
        library.provider.macros[macroID] = Macro(id: macroID, name: "Mở đầu", steps: macroSteps)
        let group = SlideGroup(
            id: fixedID(701), label: GroupLabel(kind: .custom, custom: "Thông báo"), slides: slides)
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let board = Presentation(
            id: boardID, kind: .generic, title: "Thông báo", createdAt: created, modifiedAt: created, groups: [group])
        library.provider.presentations[board.id] = board
        controller = ShowController(
            provider: library.provider, sink: sink, resolver: FakeResolver(), log: log, clock: clock)
    }

    var source: LiveSource { .presentation(id: boardID, arrangementID: nil) }
    var state: ShowState { controller.state }

    @discardableResult
    func show(_ index: Int, runActions: Bool = true) -> CommandResult {
        controller.send(.goLive(source, slideIndex: index, runActions: runActions))
    }

    /// Mã trang đang chiếu.
    var liveSlide: UUID? { state.live?.slideID }

    /// Trôi `seconds` giây rồi gọi một nhịp.
    func wait(_ seconds: TimeInterval) {
        clock.advance(by: seconds)
        controller.tick()
    }
}

func actionSlide(_ number: Int, enabled: Bool = true, _ actions: [SlideAction] = []) -> Slide {
    Slide(id: fixedID(800 + number), enabled: enabled, actions: actions)
}

@MainActor @Suite("TD.4: chạy hành động theo trang")
struct SlideActionRunTests {
    @Test("Hành động chạy đúng thứ tự khi trang lên màn, một lần xuất cảnh cho cả chuỗi")
    func runsInOrderWithOnePublish() {
        let actions: [SlideAction] = [
            .setLook(.program, lookID: fixedID(0)), .setLayerMedia(.overlay, "0123456789ab"),
            .playAudio("fedcba987654", loop: true), .setLayerMedia(.overlay, nil),
        ]
        let world = ActionWorld(slides: [actionSlide(1, actions)])
        let before = world.sink.outputs.count
        #expect(world.show(0) == .applied)
        #expect(world.sink.outputs.count == before + 1)
        // Ghim rồi bỏ ghim lớp phủ: thứ tự giữ đúng nên lớp phủ trống.
        #expect(world.state.layers[.overlay] == nil)
        #expect(world.state.audio?.mediaID == world.audio)
        #expect(world.state.audio?.loop == true)
        // Cảnh đầu ra không tồn tại: bỏ qua, có cảnh báo.
        #expect(world.state.failedActions == [.setLook(.program, lookID: fixedID(0))])
        #expect(world.state.looks[.program] == nil)
    }

    @Test("Một hành động lỗi không chặn hành động sau; giữ chuyển cảnh của trang")
    func failureIsIsolated() {
        let actions: [SlideAction] = [
            .setLayerMedia(.background, "999999999999"), .playAudio("999999999999", loop: false),
            .setTimer(1, .countUp), .startTimer(1), .setLook(.program, lookID: fixedID(0)),
            .clearLayer(.overlay),
        ]
        let world = ActionWorld(slides: [actionSlide(1, actions)])
        world.controller.send(.setLook(.program, lookID: world.look))
        world.controller.send(.setLayerMedia(.overlay, world.image))
        world.show(0)
        #expect(world.state.timers[1]?.isRunning == true)
        #expect(world.state.layers[.overlay] == nil)
        #expect(world.state.failedActions.count == 3)
        // Xoá lớp phủ đặt mờ chéo cho lần xuất kế; trong chuỗi hành động thì chuyển cảnh của trang thắng.
        #expect(world.sink.outputs.last?.program.transition == .cut)
        #expect(world.state.looks[.program] == world.look)
    }

    @Test("Chiếu trần (⌥) và công tắc tổng tắt: không hành động nào chạy, không hẹn giờ")
    func bareAndMasterSwitch() {
        let actions: [SlideAction] = [.playAudio("fedcba987654", loop: false), .autoAdvance(after: 2, then: .next)]
        let world = ActionWorld(slides: [actionSlide(1, actions), actionSlide(2)])
        world.show(0, runActions: false)
        #expect(world.state.audio == nil)
        #expect(world.state.autoAdvance == nil)

        var settings = world.state.settings
        settings.runSlideActions = false
        world.controller.updateSettings(settings)
        world.show(0)
        #expect(world.state.audio == nil)
        #expect(world.state.autoAdvance == nil)
        world.wait(10)
        #expect(world.liveSlide == fixedID(801))
    }

    @Test("Tập dượt: nhạc trong hành động bị giữ lại như bấm tay, không tính là lỗi")
    func rehearsal() {
        let world = ActionWorld(slides: [actionSlide(1, [.playAudio("fedcba987654", loop: false)])])
        world.controller.send(.setRehearsal(true))
        world.show(0)
        #expect(world.state.audio == nil)
        #expect(world.state.failedActions.isEmpty)
    }

    @Test("Nhật ký ghi hành động với nguồn theo trang; lệnh bấm tay không đánh dấu")
    func logMarksSlideActions() {
        let world = ActionWorld(slides: [
            actionSlide(1, [.playAudio("fedcba987654", loop: false), .autoAdvance(after: 1, then: .next)]),
            actionSlide(2),
        ])
        world.show(0)
        let goLive = world.log.events.first { $0.type == .goLive }
        let audio = world.log.events.first { $0.type == .audioPlay }
        #expect(goLive?.fromSlide == nil)
        #expect(audio?.fromSlide == true)
        world.wait(1)
        #expect(world.liveSlide == fixedID(802))
        #expect(world.log.events.last { $0.type == .goLive }?.fromSlide == true)
        world.controller.send(.stopAudio(fade: 0))
        #expect(world.log.events.last?.type == .audioStop)
        #expect(world.log.events.last?.fromSlide == nil)
    }
}

@MainActor @Suite("TD.4: tự sang trang")
struct AutoAdvanceTests {
    @Test("Tới hạn thì sang trang kế; chưa tới thì đứng yên")
    func advancesWhenDue() {
        let world = ActionWorld(slides: [actionSlide(1, [.autoAdvance(after: 5, then: .next)]), actionSlide(2)])
        world.show(0)
        #expect(world.state.autoAdvance?.slideID == fixedID(801))
        world.wait(4.5)
        #expect(world.liveSlide == fixedID(801))
        world.wait(0.5)
        #expect(world.liveSlide == fixedID(802))
        #expect(world.state.autoAdvance == nil)
    }

    @Test("Bấm tay sang trang khác huỷ hẹn giờ; F1 huỷ; huỷ bằng lệnh")
    func manualCancels() {
        let slides = [
            actionSlide(1, [.autoAdvance(after: 5, then: .next)]), actionSlide(2),
            actionSlide(3, [.autoAdvance(after: 5, then: .next)]),
        ]
        let world = ActionWorld(slides: slides)
        world.show(0)
        world.controller.send(.next)
        #expect(world.state.autoAdvance == nil)
        world.wait(10)
        #expect(world.liveSlide == fixedID(802))

        world.show(0)
        world.controller.send(.clearAll)
        #expect(world.state.autoAdvance == nil)

        world.show(0)
        world.controller.send(.clearLayer(.slide, fade: 0))
        #expect(world.state.autoAdvance == nil)

        world.show(0)
        #expect(world.controller.send(.cancelAutoAdvance) == .applied)
        #expect(world.controller.send(.cancelAutoAdvance) == .ignored(.nothingLive))
        world.wait(10)
        #expect(world.liveSlide == fixedID(801))
    }

    @Test("Đóng băng dừng hẹn giờ, bỏ Đóng băng chạy tiếp đúng phần còn lại")
    func freezePauses() {
        let world = ActionWorld(slides: [actionSlide(1, [.autoAdvance(after: 5, then: .next)]), actionSlide(2)])
        world.show(0)
        world.wait(2)
        world.controller.send(.setFreeze(true))
        #expect(world.state.autoAdvance?.isPaused == true)
        #expect(world.state.autoAdvance?.remaining == 3)
        world.wait(100)
        #expect(world.liveSlide == fixedID(801))
        world.controller.send(.setFreeze(false))
        world.wait(2.5)
        #expect(world.liveSlide == fixedID(801))
        world.wait(0.5)
        #expect(world.liveSlide == fixedID(802))
    }

    @Test("Trang lên màn khi đang Đóng băng: hẹn giờ chờ tới khi bỏ Đóng băng")
    func scheduledWhileFrozen() {
        let world = ActionWorld(slides: [actionSlide(1, [.autoAdvance(after: 2, then: .next)]), actionSlide(2)])
        world.controller.send(.setFreeze(true))
        world.show(0)
        #expect(world.state.autoAdvance?.isPaused == true)
        world.wait(10)
        #expect(world.liveSlide == fixedID(801))
        world.controller.send(.setFreeze(false))
        world.wait(2)
        #expect(world.liveSlide == fixedID(802))
    }

    @Test("Người trực tạm dừng: bỏ Đóng băng không tự chạy tiếp; chạy tiếp bằng lệnh")
    func userPause() {
        let world = ActionWorld(slides: [actionSlide(1, [.autoAdvance(after: 5, then: .next)]), actionSlide(2)])
        #expect(world.controller.send(.setAutoAdvancePaused(true)) == .ignored(.nothingLive))
        world.show(0)
        world.wait(1)
        #expect(world.controller.send(.setAutoAdvancePaused(true)) == .applied)
        world.controller.send(.setFreeze(true))
        world.controller.send(.setFreeze(false))
        world.wait(60)
        #expect(world.liveSlide == fixedID(801))
        #expect(world.state.autoAdvance?.remaining == 4)
        world.controller.send(.setAutoAdvancePaused(false))
        world.wait(4)
        #expect(world.liveSlide == fixedID(802))
    }

    @Test("Về trang đầu của mục: lặp ba vòng đúng thứ tự, bỏ qua trang tắt")
    func loopsThroughItem() {
        let world = ActionWorld(slides: [
            actionSlide(1, [.autoAdvance(after: 2, then: .next)]),
            actionSlide(2, enabled: false, [.autoAdvance(after: 2, then: .next)]),
            actionSlide(3, [.autoAdvance(after: 2, then: .next)]),
            actionSlide(4, [.autoAdvance(after: 2, then: .firstSlideOfItem)]),
        ])
        world.show(0)
        var seen: [UUID?] = [world.liveSlide]
        for _ in 0..<9 {
            world.wait(2)
            seen.append(world.liveSlide)
        }
        let round: [UUID?] = [fixedID(801), fixedID(803), fixedID(804)]
        let expected: [UUID?] = Array([round, round, round, [fixedID(801)]].joined())
        #expect(seen == expected)
    }

    @Test("Cuối chương trình với trang kế: hẹn giờ mất, không làm gì")
    func endOfProgram() {
        let world = ActionWorld(slides: [actionSlide(1), actionSlide(2, [.autoAdvance(after: 1, then: .next)])])
        world.show(1)
        world.wait(1)
        #expect(world.liveSlide == fixedID(802))
        #expect(world.state.autoAdvance == nil)
    }

    @Test("Đồng hồ nhảy 10 phút: chỉ sang một trang")
    func noCatchUp() {
        let world = ActionWorld(slides: [
            actionSlide(1, [.autoAdvance(after: 1, then: .next)]),
            actionSlide(2, [.autoAdvance(after: 1, then: .next)]),
            actionSlide(3),
        ])
        world.show(0)
        world.wait(600)
        #expect(world.liveSlide == fixedID(802))
        #expect(world.state.autoAdvance?.dueAt == world.clock.now.addingTimeInterval(1))
    }

    @Test("Trang đang chiếu đổi ngoài lệnh điều hướng: hẹn giờ mất ở nhịp kế")
    func staleTimerDropped() {
        let world = ActionWorld(slides: [actionSlide(1, [.autoAdvance(after: 1, then: .next)]), actionSlide(2)])
        world.show(0)
        world.library.provider.presentations[world.boardID] = nil
        world.controller.send(.contentDidChange(ids: [world.boardID]))
        #expect(world.state.live == nil)
        #expect(world.state.autoAdvance == nil)
    }

    @Test("Mở lại sau crash: hẹn giờ ở trạng thái tạm dừng với phần còn lại")
    func restoredPaused() throws {
        let world = ActionWorld(slides: [actionSlide(1, [.autoAdvance(after: 10, then: .next)]), actionSlide(2)])
        world.show(0)
        world.clock.advance(by: 4)
        let snapshot = ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "test")
        let decoded = try #require(ShowSnapshot.decode(try snapshot.encoded()))
        #expect(decoded == snapshot)
        let later = world.clock.now.addingTimeInterval(120)
        let (state, dropped) = decoded.restoredState(provider: world.library.provider, now: later)
        #expect(dropped.isEmpty)
        let auto = try #require(state.autoAdvance)
        #expect(auto.isPaused)
        #expect(auto.isPausedByUser)
        #expect(auto.remaining == 6)
        #expect(state.failedActions.isEmpty)
    }

    @Test("Ảnh chụp: hẹn giờ hỏng hoặc của trang khác thì bỏ")
    func restoreDropsInvalid() throws {
        let world = ActionWorld(slides: [actionSlide(1, [.autoAdvance(after: 10, then: .next)]), actionSlide(2)])
        world.show(0)
        var snapshot = ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "test")
        snapshot.autoAdvance?.slideID = fixedID(802)
        #expect(snapshot.restoredState(provider: world.library.provider, now: world.clock.now).state.autoAdvance == nil)

        snapshot.autoAdvance = AutoAdvanceState(slideID: fixedID(801), dueAt: nil, remaining: 1e9, then: .next)
        let decoded = try #require(ShowSnapshot.decode(try snapshot.encoded()))
        #expect(decoded.autoAdvance == nil)
    }
}

@MainActor @Suite("TD.4: dữ liệu lạ và mất nguồn")
struct AutoAdvanceRobustnessTests {
    nonisolated static let corruptAutoAdvance = [
        #"5"#, #"{"slideID":"x","remaining":3,"then":"next","isPausedByUser":false}"#,
        #"{"slideID":"00000000-0000-4000-8000-000000000321","remaining":3,"then":"moon","isPausedByUser":false}"#,
        #"{"slideID":"00000000-0000-4000-8000-000000000321","remaining":-2,"then":"next","isPausedByUser":true}"#,
        #"{"slideID":"00000000-0000-4000-8000-000000000321","then":"next"}"#,
    ]

    @Test("Ảnh chụp có autoAdvance hỏng: bỏ hẹn giờ, phần còn lại vẫn mở lại", arguments: corruptAutoAdvance)
    func corruptSnapshotField(raw: String) throws {
        let world = ActionWorld(slides: [actionSlide(1, [.autoAdvance(after: 10, then: .next)])])
        world.show(0)
        let data = try ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "test").encoded()
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["autoAdvance"] = try JSONSerialization.jsonObject(with: Data(raw.utf8), options: .fragmentsAllowed)
        let patched = try JSONSerialization.data(withJSONObject: object)
        let decoded = try #require(ShowSnapshot.decode(patched))
        #expect(decoded.autoAdvance == nil)
        #expect(decoded.live?.slideID == fixedID(801))
    }

    @Test("Bộ trình chiếu bị xoá khi đang tự chạy: nhịp kế không sập, hẹn giờ mất, không sang đâu")
    func sourceRemovedWhileLooping() {
        let slides = [actionSlide(1, [.autoAdvance(after: 1, then: .firstSlideOfItem)])]
        let world = ActionWorld(slides: slides)
        world.show(0)
        world.library.provider.presentations[world.boardID] = nil
        world.wait(1)
        #expect(world.state.autoAdvance == nil)
        #expect(world.liveSlide == fixedID(801))
        world.wait(5)
        #expect(world.liveSlide == fixedID(801))
    }

    @Test("Thao tác nhanh bị xoá giữa hai vòng lặp: vòng sau có cảnh báo, vòng lặp vẫn chạy")
    func macroRemovedWhileLooping() {
        let slides = [
            actionSlide(1, [.runMacro(fixedID(710)), .autoAdvance(after: 1, then: .next)]),
            actionSlide(2, [.autoAdvance(after: 1, then: .firstSlideOfItem)]),
        ]
        let world = ActionWorld(slides: slides, macroSteps: [.setTimer(1, .countUp)])
        world.show(0)
        #expect(world.state.failedActions.isEmpty)
        world.library.provider.macros[world.macroID] = nil
        world.wait(1)
        world.wait(1)
        #expect(world.liveSlide == fixedID(801))
        #expect(world.state.failedActions == [.runMacro(fixedID(710))])
        world.wait(1)
        #expect(world.liveSlide == fixedID(802))
    }

    @Test("Media của hành động bị xoá khỏi đĩa giữa buổi: hành động đó cảnh báo, trang vẫn lên")
    func mediaRemoved() {
        let actions: [SlideAction] = [
            .setLayerMedia(.overlay, "0123456789ab"), .playAudio("fedcba987654", loop: false),
        ]
        let world = ActionWorld(slides: [actionSlide(1, actions)])
        world.library.provider.mediaURLs[world.image] = nil
        world.library.provider.mediaURLs[world.audio] = URL(fileURLWithPath: "/tmp/fedcba987654.xyz")
        #expect(world.show(0) == .applied)
        #expect(world.liveSlide == fixedID(801))
        #expect(world.state.failedActions.count == 2)
        #expect(world.state.audio == nil)
    }
}

@MainActor @Suite("TD.4: Thao tác nhanh")
struct MacroRunTests {
    @Test("Chạy Thao tác nhanh: các bước theo thứ tự, một lần xuất cảnh")
    func runs() {
        let steps: [SlideAction] = [.setTimer(2, .countUp), .startTimer(2), .playAudio("fedcba987654", loop: false)]
        let world = ActionWorld(slides: [actionSlide(1)], macroSteps: steps)
        let before = world.sink.outputs.count
        #expect(world.controller.send(.runMacro(world.macroID)) == .applied)
        #expect(world.sink.outputs.count == before + 1)
        #expect(world.state.timers[2]?.isRunning == true)
        #expect(world.state.audio?.mediaID == world.audio)
        #expect(world.controller.send(.runMacro(fixedID(999))) == .ignored(.notFound))
    }

    @Test("Thao tác nhanh trên trang; Thao tác nhanh đã xoá cho cảnh báo, việc khác vẫn chạy")
    func onSlide() {
        let world = ActionWorld(
            slides: [actionSlide(1, [.runMacro(fixedID(710)), .runMacro(fixedID(999)), .startTimer(3)])],
            macroSteps: [.setTimer(3, .countdown(duration: 60))])
        world.show(0)
        #expect(world.state.timers[3]?.isRunning == true)
        #expect(world.state.failedActions == [.runMacro(fixedID(999))])
    }

    @Test("Tệp Thao tác nhanh cố ý lồng runMacro và tự sang trang: bị bỏ khi đọc, không lồng nhau")
    func noNesting() throws {
        let json = """
            {"schemaVersion":1,"id":"\(fixedID(710).uuidString)","name":"Vòng","steps":[
            {"type":"runMacro","macro":"\(fixedID(710).uuidString)"},
            {"type":"autoAdvance","after":1,"then":"next"},
            {"type":"startTimer","slot":1}]}
            """
        let macro = try JSONDecoder().decode(Macro.self, from: Data(json.utf8))
        #expect(macro.steps == [.startTimer(1)])
        let world = ActionWorld(slides: [actionSlide(1)])
        world.library.provider.macros[macro.id] = macro
        world.controller.send(.setTimer(1, .countUp))
        #expect(world.controller.send(.runMacro(macro.id)) == .applied)
        #expect(world.state.autoAdvance == nil)
    }

    @Test("Trần lệnh nội bộ: 16 Thao tác nhanh 32 bước vẫn kết thúc, phần vượt trần có cảnh báo")
    func budget() {
        let steps = Array(repeating: SlideAction.setTimer(1, .countUp), count: Macro.maxSteps)
        let actions = Array(repeating: SlideAction.runMacro(fixedID(710)), count: SlideAction.maxPerSlide)
        let world = ActionWorld(slides: [actionSlide(1, actions)], macroSteps: steps)
        world.show(0)
        // 3 Thao tác nhanh đủ (99 lệnh), lệnh thứ 100 là runMacro thứ tư: 32 bước của nó và 12 runMacro còn lại bỏ.
        #expect(world.state.failedActions.count == Macro.maxSteps + 12)
        #expect(world.state.timers[1] != nil)
    }
}
