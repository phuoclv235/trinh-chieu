import Foundation
import Testing

@testable import CoreModel

/// Cảnh khi bật Zoom (Phuoc 2026-12-16 chọn A): bật Zoom thì Màn LED đổi Cảnh, tắt thì trả về Cảnh cũ.
@MainActor @Suite("Cảnh khi bật Zoom")
struct ZoomLookTests {
    static let zoomLook = OutputLook.BuiltIn.allCases[0].id
    static let songLook = OutputLook.BuiltIn.allCases[1].id
    static let stageFeed = InputRef(id: .zoomFeed(.stage))

    func makeHarness(zoomLook: UUID? = Self.zoomLook) -> ControllerHarness {
        let harness = ControllerHarness()
        harness.library.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow)
        var settings = ShowSettings()
        settings.zoomLookID = zoomLook
        harness.controller.updateSettings(settings)
        return harness
    }

    @Test("Bật Zoom đổi Cảnh, tắt Zoom trả về Cảnh cũ")
    func onAndOff() {
        let harness = makeHarness()
        harness.controller.send(.setLook(.program, lookID: Self.songLook))
        #expect(harness.controller.send(.setInputLive(.zoomWindow, true)) == .applied)
        #expect(harness.state.looks[.program] == Self.zoomLook)
        #expect(harness.state.zoomLookRestore == ZoomLookRestore(previousLookID: Self.songLook, lookID: Self.zoomLook))
        #expect(harness.controller.send(.setInputLive(.zoomWindow, false)) == .applied)
        #expect(harness.state.looks[.program] == Self.songLook)
        #expect(harness.state.zoomLookRestore == nil)
    }

    @Test("Chưa chọn Cảnh khi bật Zoom: Cảnh không đổi (như trước)")
    func notConfigured() {
        let harness = makeHarness(zoomLook: nil)
        harness.controller.send(.setLook(.program, lookID: Self.songLook))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.state.looks[.program] == Self.songLook)
        #expect(harness.state.zoomLookRestore == nil)
    }

    @Test("Trước đó là Cảnh mặc định: tắt Zoom về mặc định")
    func defaultLookRestored() {
        let harness = makeHarness()
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.state.looks[.program] == Self.zoomLook)
        harness.controller.send(.setInputLive(.zoomWindow, false))
        #expect(harness.state.looks[.program] == nil)
    }

    @Test("Đổi Cảnh tay trong lúc Zoom bật: tắt Zoom giữ Cảnh bạn chọn")
    func manualChangeWins() {
        let harness = makeHarness()
        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.setLook(.program, lookID: Self.songLook))
        harness.controller.send(.setInputLive(.zoomWindow, false))
        #expect(harness.state.looks[.program] == Self.songLook)
        #expect(harness.state.zoomLookRestore == nil)
    }

    @Test("Đổi từ cửa sổ Zoom sang Sân khấu: giữ Cảnh cũ ban đầu để trả")
    func switchFeedKeepsOriginal() {
        let harness = makeHarness()
        harness.library.provider.inputs[.zoomFeed(.stage)] = Self.stageFeed
        harness.controller.send(.setLook(.program, lookID: Self.songLook))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.setInputLive(.zoomFeed(.stage), true))
        #expect(harness.state.zoomLookRestore?.previousLookID == Self.songLook)
        harness.controller.send(.setInputLive(.zoomFeed(.stage), false))
        #expect(harness.state.looks[.program] == Self.songLook)
    }

    @Test("Xoá lớp Zoom và F1 cũng trả Cảnh")
    func clearRestores() {
        let harness = makeHarness()
        harness.controller.send(.setLook(.program, lookID: Self.songLook))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.clearLayer(.zoom))
        #expect(harness.state.looks[.program] == Self.songLook)
        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.clearAll)
        #expect(harness.state.looks[.program] == Self.songLook)
        #expect(harness.state.zoomLookRestore == nil)
    }

    @Test("Cảnh khi bật Zoom đã xoá: Zoom vẫn lên, Cảnh giữ nguyên")
    func missingLook() {
        let harness = makeHarness(zoomLook: fixedID(9090))
        harness.controller.send(.setLook(.program, lookID: Self.songLook))
        #expect(harness.controller.send(.setInputLive(.zoomWindow, true)) == .applied)
        #expect(harness.state.looks[.program] == Self.songLook)
        #expect(harness.state.zoomLookRestore == nil)
    }

    @Test("Hành động Bật Zoom: đã vào phòng bằng Cầu nối thì dùng Sân khấu; Tắt Zoom gỡ nguồn Zoom đang lên")
    func actionUsesMeetingFeed() {
        let harness = makeHarness()
        harness.library.provider.inputs[.zoomFeed(.stage)] = Self.stageFeed
        let macro = Macro(id: fixedID(7070), name: "Zoom", steps: [.setInputLive(.zoomWindow, true)])
        harness.library.provider.macros[macro.id] = macro
        harness.controller.send(.runMacro(macro.id))
        #expect(harness.state.pinnedInput?.id == .zoomFeed(.stage))
        #expect(harness.state.looks[.program] == Self.zoomLook)
        let off = Macro(id: fixedID(7071), name: "Tắt", steps: [.setInputLive(.zoomWindow, false)])
        harness.library.provider.macros[off.id] = off
        harness.controller.send(.runMacro(off.id))
        #expect(harness.state.pinnedInput == nil)
        #expect(harness.state.looks[.program] == nil)
    }

    @Test("Khôi phục sau crash: bản ghi trả Cảnh còn khi Zoom vẫn ghim")
    func crashRecovery() throws {
        let harness = makeHarness()
        harness.controller.send(.setLook(.program, lookID: Self.songLook))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        let snapshot = ShowSnapshot(state: harness.state, savedAt: harness.clock.now, appBuild: "1")
        let decoded = try #require(ShowSnapshot.decode(try snapshot.encoded()))
        let (state, _) = decoded.restoredState(provider: harness.library.provider, now: harness.clock.now)
        #expect(state.zoomLookRestore == harness.state.zoomLookRestore)
        #expect(state.settings.zoomLookID == Self.zoomLook)
    }

    @Test("Thiết lập cũ không có zoomLookID: đọc được, mặc định nil")
    func settingsDecodeOld() throws {
        let data = Data(#"{"advanceToNextItem":false}"#.utf8)
        let settings = try JSONDecoder().decode(ShowSettings.self, from: data)
        #expect(settings.zoomLookID == nil)
        #expect(!settings.advanceToNextItem)
    }
}
