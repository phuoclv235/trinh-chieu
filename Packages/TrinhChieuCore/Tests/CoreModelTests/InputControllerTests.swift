import Foundation
import Testing

@testable import CoreModel

/// Ghim và bỏ ghim nguồn vào ở lớp Zoom (TZ.3 PR 1; lớp riêng từ T1.25) trong `ShowController`, với bộ dựng cảnh giả.
@MainActor @Suite("ShowController: nguồn vào")
struct InputControllerTests {
    static let crop = UnitRect(x: 0, y: 0.08, width: 1, height: 0.82)
    static let zoom = InputRef(id: .zoomWindow, crop: crop)

    func makeHarness() -> ControllerHarness {
        let harness = ControllerHarness()
        harness.library.provider.inputs[.zoomWindow] = Self.zoom
        return harness
    }

    func themeBackground(_ harness: ControllerHarness) -> LayerState {
        .background(harness.library.theme.background, origin: harness.library.theme.id)
    }

    @Test("Nguồn không có trên máy: không tìm thấy, không xuất cảnh")
    func unknownSource() {
        let harness = ControllerHarness()
        #expect(harness.controller.send(.setInputLive(.zoomWindow, true)) == .ignored(.notFound))
        #expect(harness.sink.callCount == 0)
        #expect(harness.state.pinnedInput == nil)
    }

    @Test("Ghim: lớp Zoom là nguồn (kèm vùng cắt), lớp nền giữ nền trang, ghi nhật ký")
    func pinSetsZoomLayer() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.controller.send(.setInputLive(.zoomWindow, true)) == .applied)
        #expect(harness.state.pinnedInput == Self.zoom)
        #expect(harness.state.layers[.zoom] == .input(Self.zoom))
        #expect(harness.state.layers[.background] == themeBackground(harness))
        #expect(!harness.state.isBackgroundPinned && harness.state.backgroundUnderInput == nil)
        #expect(harness.state.layers[.slide] == .slide(slideID: fixedID(1)))
        let event = harness.log.events.last
        #expect(event?.type == .inputLive && event?.enabled == true && event?.inputID == .zoomWindow)
    }

    @Test("Ghim khi chưa chiếu gì: chỉ có lớp Zoom")
    func pinWithNothingLive() {
        let harness = makeHarness()
        #expect(harness.controller.send(.setInputLive(.zoomWindow, true)) == .applied)
        #expect(harness.state.layers == [.zoom: .input(Self.zoom)])
        #expect(harness.state.live == nil)
    }

    @Test("Đang ghim: goLive, next, previous giữ lớp Zoom; lớp nền đổi theo trang như khi không ghim")
    func navigationKeepsInput() {
        let harness = makeHarness()
        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.state.layers[.zoom] == .input(Self.zoom))
        #expect(harness.state.layers[.background] == themeBackground(harness))
        harness.controller.send(.next)
        harness.controller.send(.next)
        #expect(harness.state.live?.slideID == fixedID(3))
        harness.controller.send(.next)
        #expect(harness.state.live?.slideID == fixedID(5))
        #expect(harness.state.layers[.zoom] == .input(Self.zoom))
        let red = LayerState.background(.color(SampleLibrary.red), origin: fixedID(5))
        #expect(harness.state.layers[.background] == red)
        harness.controller.send(.previous)
        #expect(harness.state.layers[.zoom] == .input(Self.zoom))
    }

    @Test("Bỏ ghim: nền dựng lại theo trang đang chiếu (nền mẫu, hoặc nền riêng của trang)")
    func unpinRestoresPageBackground() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.controller.send(.setInputLive(.zoomWindow, false)) == .applied)
        #expect(harness.state.pinnedInput == nil)
        #expect(harness.state.layers[.background] == themeBackground(harness))
        #expect(harness.log.events.last?.enabled == false)

        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        harness.controller.send(.setInputLive(.zoomWindow, false))
        let red = SlideBackground.color(SampleLibrary.red)
        #expect(harness.state.layers[.background] == .background(red, origin: fixedID(5)))
    }

    @Test("Bỏ ghim trả lại nền riêng còn giữ từ trang trước, như khi chưa từng ghim")
    func unpinKeepsRetainedBackground() {
        let harness = makeHarness()
        let red = LayerState.background(.color(SampleLibrary.red), origin: fixedID(5))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        harness.controller.send(.previous)
        #expect(harness.state.layers[.background] == red)
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.state.layers[.background] == red && harness.state.backgroundUnderInput == nil)
        harness.controller.send(.setInputLive(.zoomWindow, false))
        #expect(harness.state.layers[.background] == red)
        #expect(harness.state.backgroundUnderInput == nil)

        // Đổi trang khi đang ghim: lớp nền theo đúng quy tắc giữ nền như khi không ghim.
        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.state.layers[.background] == red)
        harness.controller.send(.setInputLive(.zoomWindow, false))
        #expect(harness.state.layers[.background] == red)
    }

    @Test("Bỏ ghim khi không có trang: lớp nền trống")
    func unpinWithNothingLive() {
        let harness = makeHarness()
        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.setInputLive(.zoomWindow, false))
        #expect(harness.state.layers[.background] == nil)
    }

    @Test("Tắt nguồn không ghim, hoặc nguồn khác: bỏ qua")
    func unpinWrongSource() {
        let harness = makeHarness()
        #expect(harness.controller.send(.setInputLive(.zoomWindow, false)) == .ignored(.nothingLive))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        let other = InputSourceID("cam-1")
        #expect(harness.controller.send(.setInputLive(other, false)) == .ignored(.nothingLive))
        #expect(harness.state.pinnedInput == Self.zoom)
    }

    @Test("Xoá nền để trống lớp nền, Zoom ở yên; trang kế lại lấy nền như thường")
    func clearBackgroundKeepsZoom() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.controller.send(.clearLayer(.background)) == .applied)
        #expect(harness.state.pinnedInput == Self.zoom && harness.state.layers[.zoom] == .input(Self.zoom))
        #expect(harness.state.layers[.background] == nil)
        harness.controller.send(.next)
        #expect(harness.state.layers[.background] == themeBackground(harness))
    }

    @Test("Xoá lớp Zoom: bỏ ghim nguồn, nền và chữ ở yên, ghi nhật ký; lớp trống thì bỏ qua")
    func clearZoomUnpins() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.controller.send(.clearLayer(.zoom, fade: 0)) == .applied)
        #expect(harness.state.pinnedInput == nil && harness.state.layers[.zoom] == nil)
        #expect(harness.state.layers[.background] == themeBackground(harness))
        #expect(harness.state.layers[.slide] == .slide(slideID: fixedID(1)))
        #expect(harness.log.events.last?.type == .clearLayer && harness.log.events.last?.layer == .zoom)
        #expect(harness.controller.send(.clearLayer(.zoom)) == .ignored(.nothingLive))
    }

    @Test("Khoá trả lại khi rời mục (TD.9): xoá lớp Zoom là nguồn vào; xoá nền, ghim nền không đụng nguồn vào")
    func restoreKeysFollowZoomLayer() {
        let none: (UUID) -> Macro? = { _ in nil }
        #expect(SlideAction.clearLayer(.zoom).restoreKeys(macro: none) == [.input])
        #expect(
            SlideAction.clearLayer(.background).restoreKeys(macro: none) == [.layerMedia(.background), .mediaMuted])
        #expect(SlideAction.setLayerMedia(.background, nil).restoreKeys(macro: none) == [.layerMedia(.background)])
        // L2: bật nguồn toàn màn tắt Dải Zoom và rút nguồn khỏi Nền/Lớp phủ, nên rời mục trả lại cả ba.
        let inputKeys: Set<ItemRestoreKey> = [
            .input, .zoomRibbon, .layerInput(.background), .layerInput(.overlay),
        ]
        #expect(SlideAction.setInputLive(.zoomWindow, true).restoreKeys(macro: none) == inputKeys)
    }

    @Test("Ghim media vào nền khi đang có Zoom: Zoom ở yên; bỏ ghim media trả nền trang")
    func pinMediaKeepsZoom() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.controller.send(.setLayerMedia(.background, harness.library.media)) == .applied)
        #expect(harness.state.layers[.zoom] == .input(Self.zoom) && harness.state.pinnedInput == Self.zoom)
        #expect(harness.state.backgroundOverride == harness.library.media)
        #expect(harness.state.backgroundUnderInput == themeBackground(harness))
        harness.controller.send(.setLayerMedia(.background, nil))
        #expect(harness.state.layers[.background] == themeBackground(harness))
        #expect(harness.state.layers[.zoom] == .input(Self.zoom))
    }

    @Test("Xoá tất cả bỏ ghim")
    func clearAllUnpins() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.controller.send(.clearAll) == .applied)
        #expect(harness.state.pinnedInput == nil)
        #expect(harness.state.layers.isEmpty)
    }

    @Test("Đóng băng: ghim đổi trạng thái và xem trước, đầu ra giữ hình tới khi bỏ đóng băng")
    func freezeHoldsOutput() throws {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setFreeze(true))
        let held = try #require(harness.sink.outputs.last?.program)
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.state.layers[.zoom] == .input(Self.zoom))
        #expect(harness.sink.outputs.last?.program == held)
        let inputID = UUID(hashing: "input:zoom-window")
        #expect(harness.sink.previews.last?.program.layers.contains { $0.contentID == inputID } == true)
        harness.controller.send(.setFreeze(false))
        #expect(harness.sink.outputs.last?.program.layers.contains { $0.contentID == inputID } == true)
    }

    @Test("Tập dượt: ghim chỉ ra xem trước, đầu ra giữ hình")
    func rehearsalHoldsOutput() throws {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setRehearsal(true))
        let held = try #require(harness.sink.outputs.last?.program)
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.sink.outputs.last?.program == held)
        let inputID = UUID(hashing: "input:zoom-window")
        #expect(harness.sink.previews.last?.program.layers.contains { $0.contentID == inputID } == true)
    }

    @Test("Nội dung đổi khi đang ghim: lớp Zoom vẫn là nguồn")
    func contentChangeKeepsInput() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.controller.send(.contentDidChange(ids: [harness.library.song.id])) == .applied)
        #expect(harness.state.layers[.zoom] == .input(Self.zoom))
    }

    @Test("L12: danh sách Nguồn vào đổi (báo không kèm mã) thì nguồn đang ghim lấy vùng cắt mới, không cần ghim lại")
    func inputListChangeRefreshesPinned() {
        let harness = makeHarness()
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.controller.send(.contentDidChange(ids: [])) == .ignored(.nothingLive))
        let wider = InputRef(id: .zoomWindow, crop: UnitRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
        harness.library.provider.inputs[.zoomWindow] = wider
        #expect(harness.controller.send(.contentDidChange(ids: [])) == .applied)
        #expect(harness.state.layers[.zoom] == .input(wider))
        #expect(harness.state.pinnedInput == wider)
    }

    @Test("Ghim lại lấy vùng cắt mới của nguồn")
    func repinUpdatesCrop() {
        let harness = makeHarness()
        harness.controller.send(.setInputLive(.zoomWindow, true))
        let wider = InputRef(id: .zoomWindow, crop: UnitRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
        harness.library.provider.inputs[.zoomWindow] = wider
        #expect(harness.controller.send(.setInputLive(.zoomWindow, true)) == .applied)
        #expect(harness.state.layers[.zoom] == .input(wider))
    }

    @Test("Vùng cắt được kẹp trong 0...1")
    func cropIsClamped() {
        let ref = InputRef(id: .zoomWindow, crop: UnitRect(x: -0.2, y: 0.5, width: 1.5, height: 0.9))
        #expect(ref.crop.isClamped)
    }

    @Test("Mục nguồn vào mã hoá JSON ổn định và giải mã lại")
    func inputItemCoding() throws {
        let item = RenderItem.input(Self.zoom, frame: PixelRect(x: 0, y: 0, width: 1920, height: 1080), fit: .fill)
        let data = try ShowCommand.makeEncoder().encode(item)
        let json = String(decoding: data, as: UTF8.self)
        let expected = #"{"fit":"fill","frame":[0,0,1920,1080],"input":{"crop":[0,0.08,1,0.82],"id":"zoom-window"},"#
        #expect(json == expected + #""type":"input"}"#)
        #expect(try JSONDecoder().decode(RenderItem.self, from: data) == item)
    }
}
