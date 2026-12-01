import Foundation
import Testing

@testable import CoreModel

/// Lệnh và trạng thái phụ đề trong `ShowController` (TP.1 PR 2), với bộ dựng cảnh giả.
@MainActor @Suite("ShowController: phụ đề")
struct CaptionControllerTests {
    static let frame = CaptionFrameSnapshot(lines: ["vi": ["Ân điển của Chúa"], "en": ["Grace of the Lord"]])

    @Test("Mặc định: tắt, không nơi nào hiện, ngôn ngữ vi, en, vi, kiểu Dải ngang")
    func defaults() {
        let state = ShowState().captions
        #expect(!state.isRunning && !state.isPaused)
        #expect(state.visible.isEmpty)
        #expect(state.language == [.program: "vi", .broadcast: "en", .stage: "vi"])
        #expect(state.frame.isEmpty)
        #expect(OutputTarget.allCases.map { state.style(for: $0) } == [.band, .band, .band])
    }

    @Test("Khung mới bị bỏ qua khi phiên dịch tắt hoặc tạm dừng; không xuất cảnh")
    func updateNeedsRunning() {
        let harness = ControllerHarness()
        #expect(harness.controller.send(.updateCaptions(Self.frame)) == .ignored(.notLiveable))
        #expect(harness.sink.callCount == 0)
        #expect(harness.controller.send(.setCaptionsRunning(true)) == .applied)
        #expect(harness.controller.send(.updateCaptions(Self.frame)) == .applied)
        #expect(harness.state.captions.frame == Self.frame)
        #expect(harness.controller.send(.setCaptionsPaused(true)) == .applied)
        #expect(harness.state.captions.frame.isEmpty)
        let calls = harness.sink.callCount
        #expect(harness.controller.send(.updateCaptions(Self.frame)) == .ignored(.notLiveable))
        #expect(harness.sink.callCount == calls)
        #expect(harness.controller.send(.setCaptionsPaused(false)) == .applied)
        #expect(harness.controller.send(.updateCaptions(Self.frame)) == .applied)
    }

    @Test("Tắt phiên dịch xoá khung và bỏ tạm dừng")
    func stopClears() {
        let harness = ControllerHarness()
        harness.controller.send(.setCaptionsRunning(true))
        harness.controller.send(.updateCaptions(Self.frame))
        harness.controller.send(.setCaptionsPaused(true))
        harness.controller.send(.setCaptionsRunning(false))
        #expect(!harness.state.captions.isRunning)
        #expect(!harness.state.captions.isPaused)
        #expect(harness.state.captions.frame.isEmpty)
    }

    @Test("Nhật ký: bật, tắt, tạm dừng, tiếp tục, mỗi lần đổi một sự kiện; không ghi nội dung phụ đề")
    func logsStateChanges() {
        let harness = ControllerHarness()
        harness.controller.send(.setCaptionsRunning(true))
        harness.controller.send(.setCaptionsRunning(true))
        harness.controller.send(.updateCaptions(Self.frame))
        harness.controller.send(.setCaptionsPaused(true))
        harness.controller.send(.setCaptionsPaused(false))
        harness.controller.send(.setCaptionsRunning(false))
        let events = harness.log.events
        #expect(events.map(\.type) == [.captionsStart, .captionsPause, .captionsPause, .captionsStop])
        #expect(events.map(\.enabled) == [nil, true, false, nil])
        for event in events {
            #expect(event.lookName == nil && event.itemID == nil && event.slideID == nil)
        }
    }

    @Test("Nơi hiện, ngôn ngữ, kiểu của từng nơi")
    func perTargetSettings() {
        let harness = ControllerHarness()
        harness.controller.send(.setCaptionsVisible(.program, true))
        harness.controller.send(.setCaptionsVisible(.broadcast, true))
        harness.controller.send(.setCaptionsVisible(.program, false))
        #expect(harness.state.captions.visible == [.broadcast])
        harness.controller.send(.setCaptionLanguage(.broadcast, "vi"))
        #expect(harness.state.captions.language[.broadcast] == "vi")
        harness.controller.send(.setCaptionStyle(.program, .outline))
        #expect(harness.state.captions.style(for: .program) == .outline)
        #expect(harness.state.captions.style(for: .broadcast) == .band)
    }

    @Test("Dòng của một nơi: phải bật nơi đó và có dòng cho ngôn ngữ của nó; bỏ dòng rỗng")
    func linesForTarget() {
        var captions = CaptionState(isRunning: true, visible: [.program, .stage])
        captions.frame = CaptionFrameSnapshot(lines: ["vi": ["  ", "Ha-lê-lu-gia"], "en": ["Hallelujah"]])
        #expect(captions.lines(for: .program) == ["Ha-lê-lu-gia"])
        #expect(captions.lines(for: .broadcast).isEmpty)
        captions.language[.stage] = "fr"
        #expect(captions.lines(for: .stage).isEmpty)
        #expect(CaptionFrameSnapshot(lines: ["vi": [" "]]).isEmpty)
    }

    @Test("clearAll và clearLayer(.message) xoá chữ phụ đề, phiên dịch vẫn chạy")
    func clearCommands() {
        let harness = ControllerHarness()
        harness.controller.send(.setCaptionsRunning(true))
        #expect(harness.controller.send(.clearLayer(.message)) == .ignored(.nothingLive))
        harness.controller.send(.updateCaptions(Self.frame))
        #expect(harness.controller.send(.clearLayer(.message)) == .applied)
        #expect(harness.state.captions.frame.isEmpty)
        #expect(harness.state.captions.isRunning)

        harness.controller.send(.updateCaptions(Self.frame))
        #expect(harness.controller.send(.clearAll) == .applied)
        #expect(harness.state.captions.frame.isEmpty)
        #expect(harness.state.captions.isRunning)

        harness.controller.send(.updateCaptions(Self.frame))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.controller.send(.clearLayer(.slide)) == .applied)
        #expect(harness.state.captions.frame == Self.frame)
        #expect(harness.controller.send(.clearCaptions) == .applied)
        #expect(harness.state.captions.frame.isEmpty)
    }

    @Test("Phụ đề nên nghỉ khi mục đang chiếu là bài hát")
    func restsDuringSongs() {
        let harness = ControllerHarness()
        #expect(!harness.controller.captionsShouldRest)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.controller.captionsShouldRest)
        harness.controller.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(!harness.controller.captionsShouldRest)
        harness.controller.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        #expect(harness.controller.captionsShouldRest)
        harness.controller.send(.goLive(harness.library.planItem(206), slideIndex: 0))
        #expect(!harness.controller.captionsShouldRest)
        harness.controller.send(.clearAll)
        #expect(!harness.controller.captionsShouldRest)
    }

    @Test("Khung phụ đề mã hoá thành từ điển phẳng và giải mã lại")
    func snapshotCoding() throws {
        let data = try ShowCommand.makeEncoder().encode(Self.frame)
        #expect(String(decoding: data, as: UTF8.self) == #"{"en":["Grace of the Lord"],"vi":["Ân điển của Chúa"]}"#)
        #expect(try JSONDecoder().decode(CaptionFrameSnapshot.self, from: data) == Self.frame)
    }
}

/// `ScenePublication` thêm cửa sổ phát (TP.1 PR 2): bản cũ thiếu trường vẫn đọc được.
@Suite("ScenePublication: cửa sổ phát")
struct ScenePublicationBroadcastTests {
    static let program = RenderScene.empty(canvas: .fullHD)
    static let stage = RenderScene(canvasSize: .fullHD, layers: [])

    @Test("Bản cũ thiếu broadcast: lấy bằng program")
    func decodesOldPublication() throws {
        let program = try Self.json(Self.program)
        let stage = try Self.json(Self.stage)
        let old = #"{"program":\#(program),"stage":\#(stage)}"#
        let decoded = try JSONDecoder().decode(ScenePublication.self, from: Data(old.utf8))
        #expect(decoded.broadcast == decoded.program)
        #expect(decoded.stage == Self.stage)
    }

    @Test("broadcast giống program thì không ghi; khác thì ghi và đọc lại đúng")
    func encodesOnlyWhenDifferent() throws {
        let same = ScenePublication(program: Self.program, stage: Self.stage)
        let sameJSON = try Self.json(same)
        #expect(!sameJSON.contains("broadcast"))
        #expect(try JSONDecoder().decode(ScenePublication.self, from: Data(sameJSON.utf8)) == same)

        let other = ScenePublication(program: Self.program, broadcast: Self.stage, stage: Self.stage)
        let otherJSON = try Self.json(other)
        #expect(otherJSON.contains("broadcast"))
        #expect(try JSONDecoder().decode(ScenePublication.self, from: Data(otherJSON.utf8)) == other)
    }

    static func json<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try ShowCommand.makeEncoder().encode(value), as: UTF8.self)
    }
}
