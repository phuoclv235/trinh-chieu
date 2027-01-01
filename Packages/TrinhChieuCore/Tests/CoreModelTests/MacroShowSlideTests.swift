import Foundation
import Testing

@testable import CoreModel

/// TD.10: bước "Đưa trang lên" của Thao tác nhanh và lưu đang chiếu thành Thao tác nhanh.
@MainActor @Suite("TD.10: Thao tác nhanh đưa trang lên, lưu đang chiếu")
struct MacroShowSlideTests {
    private func world(
        slides: [Slide] = [actionSlide(1), actionSlide(2)], steps: (ActionWorld) -> [SlideAction]
    ) -> ActionWorld {
        let world = ActionWorld(slides: slides)
        world.library.provider.macros[world.macroID] = Macro(id: world.macroID, name: "Mở đầu", steps: steps(world))
        return world
    }

    @Test("Bước đưa trang lên đúng trang của bài, cùng các bước khác")
    func showsSlideWithOtherSteps() {
        let world = world { w in
            [.showSlide(document: w.boardID, slideID: fixedID(802)), .playAudio(w.audio, loop: true)]
        }
        #expect(world.controller.send(.runMacro(world.macroID)) == .applied)
        #expect(world.liveSlide == fixedID(802))
        #expect(world.state.live?.source == world.source)
        #expect(world.state.audio?.mediaID == world.audio)
        #expect(world.state.failedActions.isEmpty)
    }

    @Test("Trang hay bài đã xoá: bước ghi cảnh báo, các bước sau vẫn chạy, cảnh báo trước không mất")
    func missingSlideIsIsolated() {
        let world = world { w in
            [
                .setLook(.program, lookID: fixedID(0)),
                .showSlide(document: w.boardID, slideID: fixedID(899)),
                .showSlide(document: fixedID(898), slideID: fixedID(801)),
                .playAudio(w.audio, loop: false),
            ]
        }
        #expect(world.controller.send(.runMacro(world.macroID)) == .applied)
        #expect(world.liveSlide == nil)
        #expect(world.state.audio?.mediaID == world.audio)
        #expect(world.state.failedActions.count == 3)
    }

    @Test("Cảnh báo của bước trước giữ lại khi trang lên màn")
    func keepsEarlierWarnings() {
        let world = world { w in
            [.setLook(.program, lookID: fixedID(0)), .showSlide(document: w.boardID, slideID: fixedID(801))]
        }
        world.controller.send(.runMacro(world.macroID))
        #expect(world.liveSlide == fixedID(801))
        #expect(world.state.failedActions == [.setLook(.program, lookID: fixedID(0))])
    }

    @Test("Trang lên chạy hành động riêng, trừ Thao tác nhanh lồng; tắt được hành động của trang")
    func slideActionsWithoutNestedMacro() {
        let other = fixedID(711)
        let slides = [actionSlide(1, [.runMacro(other), .setLayerMedia(.overlay, "0123456789ab")])]
        let runs = world(slides: slides) { w in [.showSlide(document: w.boardID, slideID: fixedID(801))] }
        runs.library.provider.macros[other] = Macro(
            id: other, name: "Lồng", steps: [.setTimer(1, .countUp), .startTimer(1)])
        runs.controller.send(.runMacro(runs.macroID))
        #expect(runs.state.overlayMedia == "0123456789ab")
        #expect(runs.state.timers[1]?.isRunning != true)
        #expect(runs.state.failedActions.isEmpty)

        let quiet = world(slides: slides) { w in
            [.showSlide(document: w.boardID, slideID: fixedID(801), runActions: false)]
        }
        quiet.controller.send(.runMacro(quiet.macroID))
        #expect(quiet.liveSlide == fixedID(801))
        #expect(quiet.state.overlayMedia == nil)
    }

    @Test("Không vòng lặp: trang tự chạy chính Thao tác nhanh đưa nó lên")
    func noLoop() {
        let world = ActionWorld(slides: [actionSlide(1, [.runMacro(fixedID(710))])])
        world.library.provider.macros[world.macroID] = Macro(
            id: world.macroID, name: "Vòng",
            steps: [
                .showSlide(document: world.boardID, slideID: fixedID(801)), .setTimer(2, .countUp), .startTimer(2),
            ])
        #expect(world.controller.send(.runMacro(world.macroID)) == .applied)
        #expect(world.liveSlide == fixedID(801))
        #expect(world.state.timers[2]?.isRunning == true)
        // Bấm trang đó bằng tay: hành động của trang chạy Thao tác nhanh, bước đưa trang bị bỏ (đang đổi trang dở).
        world.controller.send(.goLive(world.source, slideIndex: 0))
        #expect(world.liveSlide == fixedID(801))
    }

    @Test("Bước đưa trang chỉ có trong Thao tác nhanh: trang và mục bỏ khi đọc")
    func macroOnly() {
        let step = SlideAction.showSlide(document: fixedID(1), slideID: fixedID(2))
        #expect(SlideAction.normalizedForSlide([step, .startTimer(1)]).actions == [.startTimer(1)])
        #expect(SlideAction.normalizedForItem([step]).actions.isEmpty)
        #expect(Macro(name: "A", steps: [step]).steps == [step])
    }

    @Test("JSON: khoá type showSlide, chỉ ghi runActions khi tắt; bản cũ không đọc được thì bỏ bước")
    func coding() throws {
        let on = SlideAction.showSlide(document: fixedID(1), slideID: fixedID(2))
        let off = SlideAction.showSlide(document: fixedID(1), slideID: fixedID(2), runActions: false)
        let onJSON = String(decoding: try JSONEncoder().encode(on), as: UTF8.self)
        #expect(onJSON.contains("\"showSlide\""))
        #expect(!onJSON.contains("runActions"))
        for action in [on, off] {
            let data = try JSONEncoder().encode(action)
            #expect(try JSONDecoder().decode(SlideAction.self, from: data) == action)
        }
        // Thiếu mã trang: phần tử hỏng bị bỏ, các bước khác vẫn đọc.
        let json = """
            {"schemaVersion":1,"id":"\(fixedID(9).uuidString)","name":"X","steps":[
            {"type":"showSlide","document":"\(fixedID(1).uuidString)"},{"type":"startTimer","slot":1}]}
            """
        let macro = try JSONDecoder().decode(Macro.self, from: Data(json.utf8))
        #expect(macro.steps == [.startTimer(1)])
    }

    @Test("Ghim lớp Clip là bước dùng được")
    func clipStep() {
        #expect(SlideAction.setLayerMedia(.clip, "0123456789ab").validated != nil)
        #expect(SlideAction.setLayerMedia(.slide, "0123456789ab").validated == nil)
    }

    // MARK: - Lưu đang chiếu

    @Test("Lưu đang chiếu: trang, lớp phủ, nhạc tích sẵn; lớp trống thành bước dọn; bấm lại ra như cũ")
    func captureRoundTrip() {
        let world = ActionWorld(slides: [actionSlide(1), actionSlide(2)])
        world.show(1)
        world.controller.send(.setLayerMedia(.overlay, world.image))
        world.controller.send(.playAudio(world.audio, loop: true))
        world.controller.send(.setStageMessage("Còn 5 phút"))
        let capture = MacroCapture.capture(state: world.state, provider: world.library.provider)
        let parts = capture.entries.map(\.part)
        #expect(parts.contains(.slide))
        #expect(parts.contains(.overlay))
        #expect(parts.contains(.audio))
        #expect(capture.entries.first { $0.part == .stageMessage }?.isDefaultOn == false)
        #expect(capture.emptyParts.contains(.clip))
        let steps = capture.steps(including: capture.defaultParts, clearEmpty: true)
        #expect(
            steps == [
                .showSlide(document: world.boardID, slideID: fixedID(802)), .clearLayer(.clip),
                .setLayerMedia(.overlay, world.image), .playAudio(world.audio, loop: true),
            ])
        #expect(!steps.contains(.setStageMessage("Còn 5 phút")))
        #expect(capture.steps(including: capture.defaultParts, clearEmpty: false).count == 3)

        // Dọn rồi bấm Thao tác nhanh vừa lưu: ra đúng như lúc lưu.
        world.show(0)
        world.controller.send(.setLayerMedia(.overlay, nil))
        world.controller.send(.stopAudio(fade: 0))
        world.library.provider.macros[world.macroID] = Macro(id: world.macroID, name: "Lưu", steps: steps)
        world.controller.send(.runMacro(world.macroID))
        #expect(world.liveSlide == fixedID(802))
        #expect(world.state.overlayMedia == world.image)
        #expect(world.state.audio?.mediaID == world.audio)
    }

    @Test("Kinh Thánh gõ tay không lưu được, đồng hồ đang chạy báo không lưu")
    func captureUnavailable() {
        let world = ActionWorld(slides: [actionSlide(1)])
        world.controller.send(.setTimer(1, .countUp))
        world.controller.send(.startTimer(1))
        let capture = MacroCapture.capture(state: world.state, provider: world.library.provider)
        #expect(capture.unavailable.contains(.runningTimers))
        #expect(!capture.entries.contains { $0.part == .slide })
    }

    @Test("Chưa chiếu gì: không có phần nào lưu được")
    func captureEmpty() {
        let world = ActionWorld(slides: [actionSlide(1)])
        let capture = MacroCapture.capture(state: world.state, provider: world.library.provider)
        #expect(capture.isEmpty)
        #expect(capture.steps(including: [], clearEmpty: false).isEmpty)
        // Chỉ còn bước dọn lớp trống thì vẫn là không có gì để lưu (nút Lưu tắt).
        #expect(capture.steps(including: [], clearEmpty: true).isEmpty)
        #expect(capture.steps(including: capture.defaultParts, clearEmpty: true).isEmpty)
    }

    @Test("Bỏ tích mọi phần đang lên: không còn bước nào, kể cả bước dọn lớp trống")
    func captureNothingTicked() {
        let world = ActionWorld(slides: [actionSlide(1)])
        world.controller.send(.setLayerMedia(.overlay, world.image))
        let capture = MacroCapture.capture(state: world.state, provider: world.library.provider)
        #expect(!capture.isEmpty)
        #expect(!capture.emptyParts.isEmpty)
        #expect(capture.steps(including: [], clearEmpty: true).isEmpty)
    }

    @Test("Giờ của tên gợi ý luôn 24 giờ HH:mm")
    func timeLabel() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let evening = Date(timeIntervalSince1970: 21 * 3600 + 25 * 60)
        let morning = Date(timeIntervalSince1970: 9 * 3600 + 5 * 60)
        #expect(MacroCapture.timeLabel(evening, calendar: calendar) == "21:25")
        #expect(MacroCapture.timeLabel(morning, calendar: calendar) == "09:05")
    }
}
