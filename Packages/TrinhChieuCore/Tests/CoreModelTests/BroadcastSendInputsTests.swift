import Foundation
import Testing

@testable import CoreModel

/// "Gửi cả nguồn vào lên Zoom" (Phuoc 2026-12-23, phương án A): nguồn ở lớp Zoom của LED lên cả hình gửi Zoom khi công
/// tắc bật; nguồn Zoom và Nguồn bắt hình chụp cửa sổ phần mềm họp không bao giờ lên hình gửi Zoom.
@MainActor @Suite("SceneResolver: gửi cả nguồn vào lên Zoom")
struct BroadcastSendInputsTests {
    /// Chụp cửa sổ trình duyệt.
    static let browser = InputRef(id: InputSourceID("capture-browser"))
    /// Chụp cửa sổ app Zoom bằng Nguồn bắt hình (không phải nguồn Zoom dựng sẵn).
    static let zoomApp = InputRef(id: InputSourceID("capture-zoom-app"))
    static let camera = InputRef(id: InputSourceID("camera-a"))

    func harness(sendInputs: Bool) -> ResolverHarness {
        let harness = ResolverHarness()
        let provider = harness.library.provider
        for ref in [Self.browser, Self.zoomApp, Self.camera, InputRef(id: .zoomWindow)] {
            provider.inputs[ref.id] = ref
        }
        provider.meetingCaptures = [Self.zoomApp.id]
        provider.broadcastOverrides = BroadcastOverrides(sendInputs: sendInputs)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        return harness
    }

    func inputs(_ scene: RenderScene) -> Set<InputSourceID> {
        Set(InputDemand.inputs(in: scene))
    }

    @Test("Mặc định: chụp cửa sổ ở lớp Zoom chỉ lên LED, hình gửi Zoom theo bố cục gửi đi")
    func defaultKeepsZoomLayerOffBroadcast() {
        let harness = harness(sendInputs: false)
        harness.controller.send(.setLayerInput(.zoom, Self.browser.id))
        #expect(inputs(harness.program).contains(Self.browser.id))
        #expect(!inputs(harness.broadcast).contains(Self.browser.id))
    }

    @Test("Bật công tắc: chụp cửa sổ, camera ở lớp Zoom lên cả hình gửi Zoom, cùng chỗ như LED")
    func sendInputsCarriesZoomLayer() throws {
        let harness = harness(sendInputs: true)
        for ref in [Self.browser, Self.camera] {
            harness.controller.send(.setLayerInput(.zoom, ref.id))
            #expect(inputs(harness.broadcast).contains(ref.id))
            let led = try #require(harness.layer(.zoom, in: harness.program))
            let sent = try #require(harness.layer(.zoom, in: harness.broadcast))
            #expect(led.items == sent.items)
        }
    }

    @Test(
        "Bật công tắc, cùng Cảnh: hình gửi Zoom dùng lại cảnh LED; nguồn họp thì dựng riêng")
    func sendInputsSharesLook() {
        let harness = harness(sendInputs: true)
        harness.controller.send(.setLayerInput(.zoom, Self.browser.id))
        #expect(SceneResolver.broadcastSharesLook(state: harness.controller.state, provider: harness.library.provider))
        harness.controller.send(.setLayerInput(.zoom, Self.zoomApp.id))
        #expect(!SceneResolver.broadcastSharesLook(state: harness.controller.state, provider: harness.library.provider))
    }

    @Test(
        "Bật công tắc: nguồn Zoom và cửa sổ app Zoom vẫn bị chặn ở mọi lớp (không quay vòng)",
        arguments: [
            LayerKind.zoom, .background, .overlay,
        ])
    func meetingNeverLoops(layer: LayerKind) {
        for sendInputs in [false, true] {
            for id in [InputSourceID.zoomWindow, Self.zoomApp.id] {
                let harness = harness(sendInputs: sendInputs)
                harness.controller.send(.setLayerInput(layer, id))
                #expect(inputs(harness.program).contains(id))
                #expect(!inputs(harness.broadcast).contains(id))
            }
        }
    }

    @Test("Chụp cửa sổ không phải họp ở Nền, Lớp phủ: lên hình gửi Zoom như trước, công tắc bật hay tắt")
    func pinnedLayersUnchanged() {
        for sendInputs in [false, true] {
            for layer in [LayerKind.background, .overlay] {
                let harness = harness(sendInputs: sendInputs)
                harness.controller.send(.setLayerInput(layer, Self.browser.id))
                #expect(inputs(harness.broadcast).contains(Self.browser.id))
            }
        }
    }

    @Test("Đổi công tắc khi nguồn đang lên: nhịp mỗi giây xuất lại hình gửi Zoom")
    func toggleRepublishesOnTick() {
        let harness = harness(sendInputs: false)
        harness.controller.send(.setLayerInput(.zoom, Self.browser.id))
        #expect(!inputs(harness.broadcast).contains(Self.browser.id))
        harness.library.provider.broadcastOverrides = BroadcastOverrides(sendInputs: true)
        harness.controller.tick()
        #expect(inputs(harness.broadcast).contains(Self.browser.id))
        harness.library.provider.broadcastOverrides = BroadcastOverrides()
        harness.controller.tick()
        #expect(!inputs(harness.broadcast).contains(Self.browser.id))
    }

    @Test("Màn hình nhắc không đổi theo công tắc: không có vùng cho nguồn thì không vẽ")
    func stageUnaffected() {
        let harness = harness(sendInputs: true)
        harness.controller.send(.setLayerInput(.zoom, Self.browser.id))
        #expect(!inputs(harness.stage).contains(Self.browser.id))
    }

    @Test("Nhận ra nguồn chụp phần mềm họp theo mã gói; bắt cả màn hình thì không")
    func meetingAppDetection() {
        let window = InputSource(
            id: InputSource.newID(), name: "Zoom",
            kind: .window(bundleID: "us.zoom.xos", lastTitle: "Zoom Meeting", lastSize: nil))
        let app = InputSource(
            id: InputSource.newID(), name: "Teams", kind: .application(bundleID: "com.microsoft.teams2"))
        let browser = InputSource(
            id: InputSource.newID(), name: "Safari",
            kind: .window(bundleID: "com.apple.Safari", lastTitle: "Trang", lastSize: nil))
        let display = InputSource(id: InputSource.newID(), name: "Màn 2", kind: .display(stableID: "x"))
        #expect(window.showsMeetingApp && app.showsMeetingApp)
        #expect(!browser.showsMeetingApp && !display.showsMeetingApp)
    }

    /// Cảnh nhiều lớp (đường dựng ``SceneResolver`` theo lớp), không có vùng camera.
    static let layered = OutputLook(
        id: fixedID(970), name: "Nhiều lớp", canvasSize: .fullHD,
        regions: [
            LookRegion(id: fixedID(1), component: .background),
            LookRegion(id: fixedID(2), component: .slide),
            LookRegion(
                id: fixedID(3), component: .color(.black), frame: UnitRect(x: 0, y: 0.9, width: 1, height: 0.1)),
        ])

    @Test("Camera ghim đã Chỉnh vị trí: LED có camera đúng chỗ, lên Zoom hay không theo đúng công tắc (N5)")
    func placedCameraObeysSwitch() throws {
        #expect(SceneResolver.usesLayers(Self.layered))
        for lookID in [OutputLook.fullScreenID, Self.layered.id] {
            for sendInputs in [false, true] {
                let harness = harness(sendInputs: sendInputs)
                harness.library.provider.looks = [Self.layered.id: Self.layered]
                harness.controller.send(.setLook(.program, lookID: lookID))
                harness.controller.send(.setLook(.broadcast, lookID: lookID))
                harness.controller.send(.setLayerInput(.zoom, Self.camera.id))
                let frame = UnitRect(x: 0.5, y: 0.1, width: 0.4, height: 0.4)
                var settings = harness.controller.state.settings
                settings.livePlacements.set(LivePlacement(frame: frame), look: lookID, layer: .zoom)
                harness.controller.updateSettings(settings)
                harness.controller.tick()

                let cameras = harness.program.layers.flatMap(\.items).compactMap { item -> PixelRect? in
                    if case .input(let ref, let rect, _) = item, ref.id == Self.camera.id { return rect }
                    return nil
                }
                #expect(cameras == [frame.pixelRect(in: harness.program.canvasSize)], "vẽ một lần, đúng khối")
                #expect(inputs(harness.broadcast).contains(Self.camera.id) == sendInputs)
            }
        }
    }

    @Test("Vị trí đã lưu vào Cảnh: bỏ ghim camera thì camera không tự hiện lại (N5)")
    func savedPlacementIsNotACameraRegion() {
        let harness = harness(sendInputs: false)
        let placed = Self.layered.applying(
            [.zoom: LivePlacement(frame: UnitRect(x: 0.5, y: 0.1, width: 0.4, height: 0.4))],
            zoomInput: Self.camera.id)
        harness.library.provider.looks = [placed.id: placed]
        harness.controller.send(.setLook(.program, lookID: placed.id))
        harness.controller.send(.setLook(.broadcast, lookID: placed.id))
        #expect(!inputs(harness.program).contains(Self.camera.id))
        harness.controller.send(.setLayerInput(.zoom, Self.camera.id))
        #expect(inputs(harness.program).contains(Self.camera.id))
        #expect(!inputs(harness.broadcast).contains(Self.camera.id))
    }
}
