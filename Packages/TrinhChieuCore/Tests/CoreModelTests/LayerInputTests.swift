import Foundation
import Testing

@testable import CoreModel

/// Nguồn vào lên lớp Nền và Lớp phủ (T1.27): lệnh `setLayerInput`, một nguồn một lớp, ảnh chụp, ô bấm nhanh, dựng cảnh.
@MainActor @Suite("ShowController: nguồn vào lên Nền và Lớp phủ")
struct LayerInputControllerTests {
    static let camera = InputRef(id: InputSourceID("camera-a"))
    static let zoom = InputRef(id: .zoomWindow)
    static let photo: MediaID = "111111111111"

    func makeHarness() -> ControllerHarness {
        let harness = ControllerHarness()
        harness.library.provider.inputs[Self.camera.id] = Self.camera
        harness.library.provider.inputs[.zoomWindow] = Self.zoom
        harness.library.provider.mediaURLs[Self.photo] = URL(fileURLWithPath: "/tmp/111111111111.jpg")
        return harness
    }

    func themeBackground(_ harness: ControllerHarness) -> LayerState {
        .background(harness.library.theme.background, origin: harness.library.theme.id)
    }

    @Test("Lên Nền: lớp nền là nguồn, nền trang nằm dưới; gỡ trả nền trang và ghi nhật ký")
    func backgroundInputAndRelease() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.controller.send(.setLayerInput(.background, Self.camera.id)) == .applied)
        #expect(harness.state.layers[.background] == .input(Self.camera))
        #expect(harness.state.backgroundUnderInput == themeBackground(harness))
        #expect(harness.state.isBackgroundPinned)
        #expect(harness.state.layer(holdingInput: Self.camera.id) == .background)
        let on = harness.log.events.last
        #expect(on?.type == .inputLive && on?.enabled == true && on?.layer == .background)

        #expect(harness.controller.send(.setLayerInput(.background, nil)) == .applied)
        #expect(harness.state.layers[.background] == themeBackground(harness))
        #expect(harness.state.backgroundUnderInput == nil && !harness.state.isBackgroundPinned)
        #expect(harness.log.events.last?.enabled == false)
        #expect(harness.controller.send(.setLayerInput(.background, nil)) == .ignored(.nothingLive))
    }

    @Test("L13: Sân khấu Zoom đang ở Nền, bật Dải Zoom thì nguồn rời Nền, không nằm hai lớp")
    func ribbonTakesStageFromBackground() {
        let harness = makeHarness()
        let stage = InputRef(id: .zoomFeed(.stage))
        harness.library.provider.inputs[stage.id] = stage
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.controller.send(.setLayerInput(.background, stage.id)) == .applied)
        #expect(harness.controller.send(.setZoomRibbon(true)) == .applied)
        #expect(harness.state.layers[.zoom] == .input(stage))
        #expect(harness.state.layers[.background] == themeBackground(harness))
    }

    @Test("Nền đang là nguồn: sang trang có nền riêng thì nền dưới đổi theo, nguồn vẫn ở lớp nền")
    func backgroundInputFollowsPages() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerInput(.background, Self.camera.id))
        harness.controller.send(.next)
        harness.controller.send(.next)
        harness.controller.send(.next)
        #expect(harness.state.live?.slideID == fixedID(5))
        #expect(harness.state.layers[.background] == .input(Self.camera))
        #expect(harness.state.backgroundUnderInput == .background(.color(SampleLibrary.red), origin: fixedID(5)))
        harness.controller.send(.setLayerInput(.background, nil))
        #expect(harness.state.layers[.background] == .background(.color(SampleLibrary.red), origin: fixedID(5)))
    }

    @Test("Lên Lớp phủ: lớp phủ là nguồn; xoá lớp gỡ nguồn")
    func overlayInputAndClear() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.controller.send(.setLayerInput(.overlay, Self.camera.id)) == .applied)
        #expect(harness.state.layers[.overlay] == .input(Self.camera))
        #expect(harness.state.layers[.background] == themeBackground(harness))
        #expect(harness.controller.send(.clearLayer(.overlay)) == .applied)
        #expect(harness.state.layers[.overlay] == nil)
        #expect(harness.state.layer(holdingInput: Self.camera.id) == nil)
    }

    @Test("Một nguồn một lớp: chuyển từ Zoom sang Nền sang Lớp phủ và ngược lại, nguồn chỉ ở một lớp")
    func oneLayerPerSource() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(Self.camera.id, true))
        #expect(harness.state.layer(holdingInput: Self.camera.id) == .zoom)

        harness.controller.send(.setLayerInput(.background, Self.camera.id))
        #expect(harness.state.layers[.zoom] == nil && harness.state.pinnedInput == nil)
        #expect(harness.state.layer(holdingInput: Self.camera.id) == .background)

        harness.controller.send(.setLayerInput(.overlay, Self.camera.id))
        #expect(harness.state.layers[.overlay] == .input(Self.camera))
        #expect(harness.state.layers[.background] == themeBackground(harness))
        #expect(harness.state.backgroundUnderInput == nil)

        harness.controller.send(.setLayerInput(.zoom, Self.camera.id))
        #expect(harness.state.layers[.overlay] == nil)
        #expect(harness.state.layers[.zoom] == .input(Self.camera))

        // Hai nguồn khác nhau ở hai lớp cùng lúc được.
        harness.controller.send(.setLayerInput(.background, .zoomWindow))
        #expect(harness.state.layers[.zoom] == .input(Self.camera))
        #expect(harness.state.layers[.background] == .input(Self.zoom))
    }

    @Test("Cùng nguồn đã ở lớp đó: không đổi gì; lớp không nhận nguồn và nguồn lạ bị bỏ qua")
    func ignoredCases() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerInput(.background, Self.camera.id))
        let before = harness.state
        let events = harness.log.events.count
        #expect(harness.controller.send(.setLayerInput(.background, Self.camera.id)) == .applied)
        #expect(harness.state == before && harness.log.events.count == events)
        #expect(harness.controller.send(.setLayerInput(.slide, Self.camera.id)) == .ignored(.notLiveable))
        #expect(harness.controller.send(.setLayerInput(.clip, Self.camera.id)) == .ignored(.notLiveable))
        #expect(harness.controller.send(.setLayerInput(.overlay, InputSourceID("mat-tich"))) == .ignored(.notFound))
        #expect(harness.controller.send(.setLayerInput(.overlay, nil)) == .ignored(.nothingLive))
        #expect(harness.state == before)
    }

    @Test("Media thay nguồn ở Nền và nguồn thay media: nền trang dưới giữ đúng")
    func mediaAndInputReplaceEachOther() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerInput(.background, Self.camera.id))
        #expect(harness.controller.send(.setLayerMedia(.background, Self.photo)) == .applied)
        #expect(harness.state.layers[.background] == .media(Self.photo, startedAt: harness.clock.now))
        #expect(harness.state.backgroundUnderInput == themeBackground(harness))
        #expect(harness.state.layer(holdingInput: Self.camera.id) == nil)

        harness.controller.send(.setLayerInput(.background, Self.camera.id))
        #expect(harness.state.layers[.background] == .input(Self.camera))
        #expect(harness.state.backgroundUnderInput == themeBackground(harness))
        harness.controller.send(.setLayerInput(.background, nil))
        #expect(harness.state.layers[.background] == themeBackground(harness))
    }

    @Test("Bỏ ghim Zoom bằng setLayerInput(.zoom, nil); xoá hết gỡ mọi nguồn")
    func zoomNilAndClearAll() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerInput(.zoom, .zoomWindow))
        #expect(harness.state.pinnedInput == Self.zoom)
        #expect(harness.controller.send(.setLayerInput(.zoom, nil)) == .applied)
        #expect(harness.state.pinnedInput == nil)
        #expect(harness.controller.send(.setLayerInput(.zoom, nil)) == .ignored(.nothingLive))

        harness.controller.send(.setLayerInput(.background, .zoomWindow))
        harness.controller.send(.setLayerInput(.overlay, Self.camera.id))
        harness.controller.send(.clearAll)
        #expect(harness.state.layer(holdingInput: .zoomWindow) == nil)
        #expect(harness.state.layer(holdingInput: Self.camera.id) == nil)
    }

    @Test("Lệnh mã hoá rồi giải mã y nguyên, kể cả khi gỡ (không có nguồn)")
    func commandRoundTrip() throws {
        for command in [ShowCommand.setLayerInput(.overlay, Self.camera.id), .setLayerInput(.background, nil)] {
            let data = try JSONEncoder().encode(command)
            #expect(try JSONDecoder().decode(ShowCommand.self, from: data) == command)
        }
    }
}

/// Ảnh chụp buổi nhóm có nguồn ở Nền, Lớp phủ (T1.27) so với ảnh chụp cũ trước T1.25.
@MainActor @Suite("ShowSnapshot: nguồn vào ở Nền và Lớp phủ")
struct LayerInputSnapshotTests {
    static let savedAt = Date(timeIntervalSince1970: 1_000)
    static let now = Date(timeIntervalSince1970: 2_000)

    @Test("Dạng mới: nguồn ở Nền (lớp Zoom có nguồn khác) và ở Lớp phủ khôi phục y nguyên")
    func newFormatKept() throws {
        let library = SampleLibrary()
        let page = LayerState.background(library.theme.background, origin: library.theme.id)
        var state = ShowState()
        let zoom = InputRef(id: .zoomWindow)
        let camera = InputRef(id: InputSourceID("camera-a"))
        state.pinnedInput = zoom
        state.layers[.zoom] = .input(zoom)
        state.layers[.background] = .input(camera)
        state.backgroundUnderInput = page
        state.layers[.overlay] = .input(InputRef(id: InputSourceID("camera-b")))
        let data = try ShowSnapshot(state: state, savedAt: Self.savedAt, appBuild: "").encoded()
        let snapshot = try #require(ShowSnapshot.decode(data))
        let (restored, dropped) = snapshot.restoredState(provider: library.provider, now: Self.now)
        #expect(dropped.isEmpty)
        #expect(restored == state)
    }

    @Test("Dạng mới không ghim Zoom: nguồn khác ở Nền không bị coi là ảnh chụp cũ")
    func newFormatWithoutZoom() throws {
        let library = SampleLibrary()
        let page = LayerState.background(library.theme.background, origin: library.theme.id)
        var state = ShowState()
        state.layers[.background] = .input(InputRef(id: InputSourceID("camera-a")))
        state.backgroundUnderInput = page
        let data = try ShowSnapshot(state: state, savedAt: Self.savedAt, appBuild: "").encoded()
        let (restored, _) = try #require(ShowSnapshot.decode(data))
            .restoredState(provider: library.provider, now: Self.now)
        #expect(restored == state)
        #expect(restored.isBackgroundPinned)
    }
}

/// Ô bấm nhanh nguồn vào (T1.27): giải mã khoan dung, lệnh bật tắt, trạng thái.
@MainActor @Suite("QuickTarget: ô nguồn vào")
struct QuickInputTargetTests {
    @Test("JSON thiếu layer là lớp Zoom; layer lạ thì ném lỗi (bảng bỏ riêng ô đó)")
    func decoding() throws {
        let decoder = JSONDecoder()
        let plain = Data(#"{"type":"input","input":"camera-a"}"#.utf8)
        #expect(try decoder.decode(QuickTarget.self, from: plain) == .input(InputSourceID("camera-a"), layer: .zoom))
        let overlay = Data(#"{"type":"input","input":"camera-a","layer":"overlay"}"#.utf8)
        #expect(
            try decoder.decode(QuickTarget.self, from: overlay) == .input(InputSourceID("camera-a"), layer: .overlay))
        let odd = Data(#"{"type":"input","input":"camera-a","layer":"slide"}"#.utf8)
        #expect(throws: (any Error).self) { try decoder.decode(QuickTarget.self, from: odd) }
        let target = QuickTarget.input(InputSourceID("camera-a"), layer: .background)
        #expect(try decoder.decode(QuickTarget.self, from: try JSONEncoder().encode(target)) == target)
    }

    @Test("Bấm ô: lên lớp; bấm lại: gỡ; nguồn vắng máy thì ô mờ")
    func toggles() {
        let harness = ControllerHarness()
        let provider = harness.library.provider
        let camera = InputRef(id: InputSourceID("camera-a"))
        let target = QuickTarget.input(camera.id, layer: .overlay)
        let slot = QuickBoardResolver.Slot(
            index: 0, item: QuickItem(target: target), isPinned: true, isAvailable: true, isActive: false)
        #expect(!QuickBoardResolver.isAvailable(target, provider: provider))
        #expect(QuickBoardResolver.commands(for: slot, state: harness.state, provider: provider).isEmpty)
        provider.inputs[camera.id] = camera
        #expect(QuickBoardResolver.isAvailable(target, provider: provider))
        #expect(!QuickBoardResolver.isActive(target, state: harness.state, provider: provider))
        #expect(
            QuickBoardResolver.commands(for: slot, state: harness.state, provider: provider)
                == [.setLayerInput(.overlay, camera.id)])
        harness.controller.send(.setLayerInput(.overlay, camera.id))
        #expect(QuickBoardResolver.isActive(target, state: harness.state, provider: provider))
        let background = QuickTarget.input(camera.id, layer: .background)
        #expect(!QuickBoardResolver.isActive(background, state: harness.state, provider: provider))
        #expect(
            QuickBoardResolver.commands(for: slot, state: harness.state, provider: provider)
                == [.setLayerInput(.overlay, nil)])
    }
}

/// Dựng cảnh khi lớp Nền, Lớp phủ là nguồn vào (T1.27).
@MainActor @Suite("SceneResolver: nguồn vào ở Nền và Lớp phủ")
struct SceneResolverLayerInputTests {
    static let camera = InputRef(id: InputSourceID("camera-a"))

    static func harness() -> ResolverHarness {
        let harness = ResolverHarness()
        harness.library.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow)
        harness.library.provider.inputs[camera.id] = camera
        return harness
    }

    static func inputs(in layer: RenderLayer?) -> [InputSourceID] {
        (layer?.items ?? []).compactMap {
            if case .input(let ref, _, _) = $0 { return ref.id }
            return nil
        }
    }

    @Test("Nền là camera: lớp nền vẽ camera phủ kín, chữ trang vẫn trên")
    func backgroundInputUnderText() throws {
        let harness = Self.harness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerInput(.background, Self.camera.id))
        let background = try #require(harness.layer(.background))
        #expect(Self.inputs(in: background) == [Self.camera.id])
        if case .input(_, let frame, let fit)? = background.items.first {
            #expect(frame == PixelRect(size: harness.program.canvasSize) && fit == .fill)
        }
        let kinds = harness.program.layers.map(\.kind)
        #expect(kinds.firstIndex(of: .background)! < kinds.firstIndex(of: .slide)!)
    }

    @Test("Lớp phủ là camera: vẽ ở lớp phủ, trên chữ trang")
    func overlayInputOnTop() throws {
        let harness = Self.harness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerInput(.overlay, Self.camera.id))
        let overlay = try #require(harness.layer(.overlay))
        #expect(Self.inputs(in: overlay) == [Self.camera.id])
        #expect(harness.program.layers.last?.kind == .overlay)
    }

    @Test("Nguồn Zoom ở Nền: hình gửi Zoom không có Zoom (tránh vòng lặp), LED có")
    func broadcastHidesZoomInput() {
        let harness = Self.harness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerInput(.background, .zoomWindow))
        #expect(InputDemand.inputs(in: harness.program).contains(.zoomWindow))
        #expect(!InputDemand.inputs(in: harness.broadcast).contains(.zoomWindow))
    }
}
