import Foundation
import Testing

@testable import CoreModel

/// Vị trí trực tiếp của khối Zoom và khối phụ đề (Phuoc chọn phương án A 2026-12-24, mẫu
/// `design/layer-placement.html`).
@Suite("Vị trí trực tiếp: kiểu, đọc ghi, áp lên Cảnh")
struct LivePlacementModelTests {
    static let look = fixedID(800)

    @Test("Khung kẹp trong vùng, tối thiểu 5%, giá trị không phải số thành 0")
    func clamps() {
        let wide = LivePlacement(frame: UnitRect(x: 0.9, y: -0.2, width: 0.5, height: 0.01))
        #expect(wide.frame == UnitRect(x: 0.5, y: 0, width: 0.5, height: 0.05))
        let broken = LivePlacement(frame: UnitRect(x: .nan, y: .infinity, width: .nan, height: 2))
        #expect(broken.frame == UnitRect(x: 0, y: 0, width: 0.05, height: 1))
    }

    @Test("Đặt, đặt lại theo Cảnh, bỏ Cảnh đã xoá")
    func setResetPrune() {
        var placements = LivePlacements()
        let zoom = LivePlacement(frame: UnitRect(x: 0.5, y: 0.1, width: 0.4, height: 0.4))
        placements.set(zoom, look: Self.look, layer: .zoom)
        #expect(placements.placement(look: Self.look, layer: .zoom) == zoom)
        #expect(placements.placement(look: Self.look, layer: .captions) == nil)
        placements.set(nil, look: Self.look, layer: .zoom)
        #expect(placements.isEmpty)
        placements.set(zoom, look: Self.look, layer: .zoom)
        placements.set(zoom, look: fixedID(801), layer: .captions)
        placements.prune(keeping: [Self.look])
        #expect(placements.byLook.keys.sorted { $0.uuidString < $1.uuidString } == [Self.look])
    }

    @Test("Đọc ghi JSON; Cảnh, khối hay vị trí hỏng chỉ mất phần đó; thiết lập cũ không có trường thì rỗng")
    func codingIsLossy() throws {
        var placements = LivePlacements()
        placements.set(
            LivePlacement(frame: UnitRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4), bleed: true), look: Self.look,
            layer: .zoom)
        let data = try JSONEncoder().encode(placements)
        #expect(try JSONDecoder().decode(LivePlacements.self, from: data) == placements)

        let json = """
            {"\(Self.look.uuidString)": {"zoom": {"frame": [0.1, 0.2, 0.3, 0.4]}, "lạ": {"frame": [0, 0, 1, 1]},
              "captions": {"frame": "hỏng"}},
             "không-phải-mã": {"zoom": {"frame": [0, 0, 1, 1]}},
             "\(UUID().uuidString)": [1, 2]}
            """
        let decoded = try JSONDecoder().decode(LivePlacements.self, from: Data(json.utf8))
        #expect(decoded.placements(look: Self.look).keys.map(\.rawValue) == ["zoom"])
        #expect(decoded.byLook.count == 1)
        #expect(decoded.placement(look: Self.look, layer: .zoom)?.bleed == false)

        let old = try JSONDecoder().decode(ShowSettings.self, from: Data("{}".utf8))
        #expect(old.livePlacements.isEmpty)
        var settings = ShowSettings()
        settings.livePlacements = placements
        let round = try JSONDecoder().decode(ShowSettings.self, from: JSONEncoder().encode(settings))
        #expect(round.livePlacements == placements)
        let broken = try JSONDecoder().decode(ShowSettings.self, from: Data(#"{"livePlacements": 12}"#.utf8))
        #expect(broken.livePlacements.isEmpty)
    }

    @Test("Áp lên Cảnh: chỉnh vùng sẵn có, thêm vùng Zoom ngay trên chữ, phụ đề ẩn vẫn ẩn, mã Cảnh giữ nguyên")
    func applying() {
        let canvas = PixelSize(width: 1920, height: 1080)
        let look = OutputLook(
            id: Self.look, name: "Thử", canvasSize: canvas,
            regions: [
                LookRegion(component: .background),
                LookRegion(component: .slide),
                LookRegion(component: .clip),
                LookRegion(component: .captions, visible: false),
            ])
        let zoomFrame = UnitRect(x: 0.55, y: 0.05, width: 0.4, height: 0.45)
        let captionFrame = UnitRect(x: 0.05, y: 0.02, width: 0.9, height: 0.2)
        let applied = look.applying(
            [
                .zoom: LivePlacement(frame: zoomFrame, bleed: true),
                .captions: LivePlacement(frame: captionFrame, bleed: true),
            ], zoomInput: .zoomFeed(.stage))
        #expect(applied.id == look.id)
        #expect(applied.regions.map(\.component) == [.background, .slide, .input(.zoomFeed(.stage)), .clip, .captions])
        #expect(applied.regions[2].frame == zoomFrame)
        #expect(applied.regions[2].bleed == true)
        #expect(applied.regions[4].frame == captionFrame)
        #expect(applied.regions[4].visible == false)
        // Phụ đề không bao giờ tràn xuống phần khuất.
        #expect(applied.regions[4].bleeds == false)
        // Không có nguồn ở lớp Zoom: khối Zoom không đổi gì.
        let noZoom = look.applying([.zoom: LivePlacement(frame: zoomFrame)], zoomInput: nil)
        #expect(noZoom == look)
    }
}

@MainActor @Suite("SceneResolver: Vị trí trực tiếp")
struct LivePlacementSceneTests {
    static let stage = InputRef(id: .zoomFeed(.stage))
    static let canvas = PixelSize(width: 1280, height: 720)

    static func harness() -> ResolverHarness {
        let harness = ResolverHarness()
        harness.library.provider.inputs[stage.id] = stage
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        return harness
    }

    static func place(_ harness: ResolverHarness, _ layer: PlacedLayer, _ frame: UnitRect) {
        var settings = harness.controller.state.settings
        settings.livePlacements.set(LivePlacement(frame: frame), look: OutputLook.fullScreenID, layer: layer)
        harness.controller.updateSettings(settings)
        harness.controller.tick()
    }

    func zoomFrame(_ scene: RenderScene) -> PixelRect? {
        for layer in scene.layers where layer.kind == .zoom {
            for case .input(_, let frame, _) in layer.items {
                return frame
            }
        }
        return nil
    }

    @Test("Sân khấu Zoom lên đúng khối đã kéo, chữ vẫn dưới Zoom; đặt lại thì phủ kín như cũ")
    func zoomFollowsPlacement() throws {
        let harness = Self.harness()
        harness.controller.send(.setInputLive(Self.stage.id, true))
        #expect(zoomFrame(harness.program) == PixelRect(size: Self.canvas))
        let frame = UnitRect(x: 0.55, y: 0.05, width: 0.4, height: 0.45)
        Self.place(harness, .zoom, frame)
        #expect(zoomFrame(harness.program) == frame.pixelRect(in: Self.canvas))
        let kinds = harness.program.layers.map(\.kind)
        let zoom = try #require(kinds.firstIndex(of: .zoom))
        let slide = try #require(kinds.firstIndex(of: .slide))
        #expect(slide < zoom)
        var settings = harness.controller.state.settings
        settings.livePlacements.set(nil, look: OutputLook.fullScreenID, layer: .zoom)
        harness.controller.updateSettings(settings)
        harness.controller.tick()
        #expect(zoomFrame(harness.program) == PixelRect(size: Self.canvas))
    }

    @Test("Vị trí của Cảnh khác không áp lên Cảnh đang dùng")
    func otherLookUntouched() {
        let harness = Self.harness()
        harness.controller.send(.setInputLive(Self.stage.id, true))
        var settings = harness.controller.state.settings
        settings.livePlacements.set(
            LivePlacement(frame: UnitRect(x: 0, y: 0, width: 0.3, height: 0.3)), look: fixedID(899), layer: .zoom)
        harness.controller.updateSettings(settings)
        harness.controller.tick()
        #expect(zoomFrame(harness.program) == PixelRect(size: Self.canvas))
    }

    @Test("Phụ đề: khối dời tới chỗ mới, chữ to theo chiều cao khối; vùng cho lớp hiệu ứng cũng đổi theo")
    func captionsFollowPlacement() throws {
        let harness = ResolverHarness()
        SceneResolverCaptionTests.running(harness)
        harness.controller.send(.setCaptionStyle(.program, .columns))
        let before = try #require(harness.program.layers.first { $0.kind == .message })
        guard case .text(let oldBlock, _)? = before.items.first else {
            Issue.record("Thiếu chữ phụ đề")
            return
        }
        #expect(oldBlock.style.fontSize == Self.canvas.height * SceneResolver.captionColumnFontRatio)
        let frame = UnitRect(x: 0.05, y: 0.03, width: 0.9, height: 0.36)
        Self.place(harness, .captions, frame)
        let after = try #require(harness.program.layers.first { $0.kind == .message })
        guard case .text(let block, let textFrame)? = after.items.first else {
            Issue.record("Thiếu chữ phụ đề")
            return
        }
        let r = frame.pixelRect(in: Self.canvas)
        #expect(textFrame.y < r.y + r.height && textFrame.y >= r.y)
        // Khối cao gấp đôi dải mặc định (36% so với 18%): chữ to gấp đôi.
        #expect(abs(block.style.fontSize - oldBlock.style.fontSize * 2) < 0.001)
        let placement = try #require(
            SceneResolver().captionPlacement(
                for: .program, state: harness.controller.state, provider: harness.library.provider))
        #expect(placement.frame == r)
        #expect(
            SceneResolver().hasLivePlacement(
                .captions, for: .program, state: harness.controller.state, provider: harness.library.provider))
        #expect(
            !SceneResolver().hasLivePlacement(
                .zoom, for: .program, state: harness.controller.state, provider: harness.library.provider))
    }

    @Test("Khối phụ đề rất thấp: chữ không nhỏ hơn 1,2% chiều cao khung")
    func captionFontFloor() {
        let size = SceneResolver.captionFontSize(
            ratio: SceneResolver.captionColumnFontRatio, frame: PixelRect(x: 0, y: 0, width: 500, height: 10),
            canvas: Self.canvas, followsBlock: true)
        #expect(size == Self.canvas.height * SceneResolver.captionMinimumFontRatio)
        let fixed = SceneResolver.captionFontSize(
            ratio: 0.042, frame: PixelRect(x: 0, y: 0, width: 500, height: 10), canvas: Self.canvas,
            followsBlock: false)
        #expect(fixed == Self.canvas.height * 0.042)
        // P9: khối co 5/6 theo vùng xem chính thì chữ giữ cỡ của khối chưa co.
        let shrunk = PixelRect(x: 0, y: 0, width: 500, height: Self.canvas.height * 0.18 * 5 / 6)
        let kept = SceneResolver.captionFontSize(
            ratio: 0.042, frame: shrunk, canvas: Self.canvas, followsBlock: true, areaScale: 5.0 / 6.0)
        #expect(abs(kept - Self.canvas.height * 0.042) < 0.001)
    }
}

@MainActor @Suite("SceneResolver: hình học của chế độ Chỉnh vị trí")
struct LivePlacementGeometryTests {
    @Test("Zoom: chưa có nguồn thì không chỉnh được; có nguồn thì phủ kín vùng xem chính, đổi qua lại điểm ảnh")
    func zoomGeometry() throws {
        let harness = LivePlacementSceneTests.harness()
        harness.library.provider.viewingAreas[.program] = .hallLED
        let resolver = SceneResolver()
        let state = { harness.controller.state }
        #expect(resolver.livePlacementGeometry(.zoom, state: state(), provider: harness.library.provider) == nil)
        harness.controller.send(.setInputLive(LivePlacementSceneTests.stage.id, true))
        let geometry = try #require(
            resolver.livePlacementGeometry(.zoom, state: state(), provider: harness.library.provider))
        #expect(geometry.lookID == OutputLook.fullScreenID)
        #expect(geometry.isBuiltIn)
        #expect(geometry.frame == .full)
        #expect(!geometry.isPlaced)
        #expect(geometry.area == ViewingArea.hallLED.rect(in: LivePlacementSceneTests.canvas))
        let pixels = PixelRect(x: 640, y: 60, width: 512, height: 288)
        let unit = geometry.unitFrame(pixels)
        var moved = geometry
        moved.frame = unit
        #expect(abs(moved.pixelFrame.x - pixels.x) < 0.001 && abs(moved.pixelFrame.height - pixels.height) < 0.001)
        LivePlacementSceneTests.place(harness, .zoom, unit)
        let placed = try #require(
            resolver.livePlacementGeometry(.zoom, state: state(), provider: harness.library.provider))
        #expect(placed.isPlaced)
        #expect(placed.frame == LivePlacement(frame: unit).frame)
    }

    @Test("Phụ đề: mặc định dải dưới; Cảnh ẩn vùng phụ đề thì không chỉnh được")
    func captionGeometry() throws {
        let harness = ResolverHarness()
        SceneResolverCaptionTests.running(harness)
        let resolver = SceneResolver()
        let provider = harness.library.provider
        let geometry = try #require(
            resolver.livePlacementGeometry(.captions, state: harness.controller.state, provider: provider))
        #expect(geometry.frame == OutputLook.defaultCaptionFrame)
        var look = SceneResolverCaptionTests.moduleLook
        look.id = fixedID(810)
        look.regions[2].visible = false
        harness.library.provider.looks[look.id] = look
        harness.controller.send(.setLook(.program, lookID: look.id))
        let hidden = resolver.livePlacementGeometry(
            .captions, state: harness.controller.state, provider: harness.library.provider)
        #expect(hidden == nil)
    }
}

@Suite("Vị trí trực tiếp: dóng khi kéo")
struct LivePlacementSnapTests {
    @Test("Dời khối: mép gần mép vùng hay tâm thì hút, xa thì giữ nguyên")
    func moveSnaps() {
        let near = LivePlacementSnap.snap(UnitRect(x: 0.008, y: 0.3, width: 0.3, height: 0.2), edges: .move)
        #expect(near.frame.x == 0)
        #expect(near.verticalGuides == [0])
        let center = LivePlacementSnap.snap(UnitRect(x: 0.355, y: 0.3, width: 0.3, height: 0.2), edges: .move)
        #expect(abs(center.frame.x - 0.35) < 1e-9)
        let far = LivePlacementSnap.snap(UnitRect(x: 0.2, y: 0.3, width: 0.25, height: 0.17), edges: .move)
        #expect(far.frame == UnitRect(x: 0.2, y: 0.3, width: 0.25, height: 0.17))
        #expect(far.verticalGuides.isEmpty && far.horizontalGuides.isEmpty)
    }

    @Test("Kéo mép: chỉ mép đang kéo hút, mép đối diện đứng yên; hút cả vào khối kia")
    func edgeSnaps() {
        let other = UnitRect(x: 0.6, y: 0.1, width: 0.3, height: 0.3)
        let right = LivePlacementSnap.snap(
            UnitRect(x: 0.1, y: 0.1, width: 0.495, height: 0.2), edges: .right, others: [other])
        #expect(right.frame.x == 0.1)
        #expect(abs(right.frame.width - 0.5) < 1e-9)
        let top = LivePlacementSnap.snap(
            UnitRect(x: 0.1, y: 0.405, width: 0.2, height: 0.2), edges: .top, others: [other])
        #expect(abs(top.frame.y - 0.4) < 1e-9)
        #expect(abs(top.frame.y + top.frame.height - 0.605) < 1e-9)
    }
}
