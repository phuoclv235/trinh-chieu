import Foundation
import Testing

@testable import CoreModel

/// Dải Zoom dưới màn LED (TB.6, Phuoc 2026-12-20).
@Suite("Dải Zoom: chỗ đặt và chuyển động")
struct ZoomRibbonReelTests {
    static let tiles: [StageTileID] = (1...12).map { StageTileID.participant(UInt32($0)) }

    static func at(_ seconds: Double) -> Duration {
        .milliseconds(Int64((seconds * 1000).rounded()))
    }

    @Test("Mặc định: dải ngay trên phần khuất")
    func placementAboveBlindZone() {
        let canvas = PixelSize(width: 3840, height: 2160)
        let placement = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: ZoomRibbonStyle())
        // Vùng xem chính 1800, khe 54, dải 292.
        #expect(placement.band == PixelRect(x: 77, y: 1454, width: 3686, height: 292))
    }

    @Test("Tràn xuống phần khuất: dải sát đáy màn")
    func placementInBlindZone() {
        let canvas = PixelSize(width: 3840, height: 2160)
        let style = ZoomRibbonStyle(tileHeight: 0.12, entersBlindZone: true)
        let placement = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: style)
        #expect(placement.band.y + placement.band.height == 2117)
        #expect(placement.band.y >= 1800)
    }

    @Test("Cỡ khung kẹp trong 8 đến 25%, giá trị hỏng về mặc định")
    func styleClamps() throws {
        #expect(ZoomRibbonStyle(tileHeight: 0.9).tileHeight == 0.25)
        #expect(ZoomRibbonStyle(tileHeight: .nan).tileHeight == ZoomRibbonStyle.defaultTileHeight)
        let decoded = try JSONDecoder().decode(
            ZoomRibbonStyle.self, from: Data(#"{"motion":"lạ","tileHeight":0.2,"speed":"fast"}"#.utf8))
        #expect(decoded.motion == .drift)
        #expect(decoded.tileHeight == 0.2)
        #expect(decoded.speed == .fast)
        let settings = try JSONDecoder().decode(ShowSettings.self, from: Data("{}".utf8))
        #expect(settings.zoomRibbonStyle == ZoomRibbonStyle())
    }

    @Test("Đủ chỗ: đứng yên, canh giữa, kể cả khi chọn Trôi")
    func fitsStaysCentered() {
        var reel = ZoomRibbonReel(size: PixelSize(width: 3686, height: 292))
        reel.update(tiles: Array(Self.tiles.prefix(4)), speaker: nil, at: .zero)
        let first = reel.visuals(at: Self.at(5))
        let later = reel.visuals(at: Self.at(25))
        #expect(first == later)
        #expect(first.count == 4)
        let left = first[0].rect.x
        let right = 3686 - (first[3].rect.x + first[3].rect.width)
        #expect(abs(left - right) < 0.5)
        #expect(!reel.isAnimating(at: Self.at(25)))
    }

    @Test("Trôi: sang trái, hết một vòng thì lặp lại liền mạch")
    func driftLoops() throws {
        var reel = ZoomRibbonReel(size: PixelSize(width: 1800, height: 140))
        reel.update(tiles: Self.tiles, speaker: nil, at: .zero)
        #expect(!reel.fits)
        let start = reel.visuals(at: Self.at(1))
        let moved = reel.visuals(at: Self.at(2))
        let id = try #require(start.first?.id)
        let before = try #require(start.first { $0.id == id }).rect.x
        let after = try #require(moved.filter { $0.id == id }.min { abs($0.rect.x - before) < abs($1.rect.x - before) })
        #expect(after.rect.x < before)
        // Một vòng = 12 khung × bước khung; tốc độ Chậm = 1,2% bề rộng mỗi giây.
        let period = Double(Self.tiles.count) * reel.tileSize.width * (1 + ZoomRibbonReel.gapFraction)
        let lap = period / (ZoomRibbonSpeed.slow.widthsPerSecond * 1800)
        let again = reel.visuals(at: Self.at(1 + lap))
        #expect(Set(again.map(\.id)) == Set(start.map(\.id)))
        for visual in start {
            let match = again.contains { $0.id == visual.id && abs($0.rect.x - visual.rect.x) < 1 }
            #expect(match)
        }
        #expect(reel.isAnimating(at: Self.at(30)))
    }

    @Test("Trôi: khung chạm mép thì mờ dần, khung giữa rõ hẳn")
    func driftFadesAtEdges() {
        var reel = ZoomRibbonReel(size: PixelSize(width: 1800, height: 140))
        reel.update(tiles: Self.tiles, speaker: nil, at: .zero)
        for visual in reel.visuals(at: Self.at(3.3)) {
            let inside = visual.rect.x >= 0 && visual.rect.x + visual.rect.width <= 1800
            if inside {
                #expect(visual.opacity == 1)
            } else {
                #expect(visual.opacity < 1)
            }
        }
    }

    @Test("Tĩnh: từng trang, đổi trang sau số giây đã chọn, có mờ chéo")
    func stillPages() {
        let style = ZoomRibbonStyle(motion: .still, pageSeconds: 8)
        var reel = ZoomRibbonReel(size: PixelSize(width: 1800, height: 140), style: style)
        reel.update(tiles: Self.tiles, speaker: nil, at: .zero)
        let perPage = reel.capacity
        let page0 = reel.visuals(at: Self.at(4)).map(\.id)
        let page1 = reel.visuals(at: Self.at(12)).map(\.id)
        #expect(page0 == Array(Self.tiles.prefix(perPage)))
        #expect(page1 == Array(Self.tiles.dropFirst(perPage).prefix(perPage)))
        #expect(reel.visuals(at: Self.at(4)).allSatisfy { $0.opacity == 1 })
        #expect(reel.visuals(at: Self.at(7.9)).allSatisfy { $0.opacity < 1 })
    }

    @Test("Người vào giữa lúc trôi: khung cũ không giật, người mới mờ rõ dần")
    func updateKeepsPosition() throws {
        var reel = ZoomRibbonReel(size: PixelSize(width: 1800, height: 140))
        reel.update(tiles: Array(Self.tiles.prefix(11)), speaker: nil, at: .zero)
        let now = Self.at(4)
        let before = reel.visuals(at: now)
        reel.update(tiles: Self.tiles, speaker: nil, at: now)
        let after = reel.visuals(at: now)
        for visual in before {
            let match = after.contains { $0.id == visual.id && abs($0.rect.x - visual.rect.x) < 1 }
            #expect(match)
        }
        let newcomer = Self.tiles[11]
        for visual in after where visual.id == newcomer {
            #expect(visual.opacity == 0)
        }
        let settled = reel.visuals(at: Self.at(4 + ZoomRibbonReel.moveSeconds))
        for visual in settled where visual.id == newcomer && visual.rect.x > 200 && visual.rect.x < 1400 {
            #expect(visual.opacity == 1)
        }
    }

    @Test("L5: Trôi sau vòng đầu, người vào thêm: khung đang có không nhảy khi đã ổn định")
    func driftAfterFirstLoopNoJump() {
        let size = PixelSize(width: 1800, height: 140)
        var reel = ZoomRibbonReel(size: size)
        reel.update(tiles: Array(Self.tiles.prefix(11)), speaker: nil, at: .zero)
        var control = reel
        let period = 11 * reel.pitch
        let speed = reel.style.speed.widthsPerSecond * size.width
        let now = Self.at(period * 1.3 / speed)
        reel.update(tiles: Self.tiles, speaker: nil, at: now)
        control.update(tiles: Array(Self.tiles.prefix(11)), speaker: nil, at: now)
        let later = now + .seconds(ZoomRibbonReel.moveSeconds + 0.1)
        let after = reel.visuals(at: later)
        for visual in control.visuals(at: later) where visual.rect.x > 0 && visual.rect.x < 1500 {
            #expect(after.contains { $0.id == visual.id && abs($0.rect.x - visual.rect.x) < 1 })
        }
    }

    @Test("L5: Tĩnh: danh sách đổi không quay về trang 1")
    func stillKeepsPageOnChange() {
        let style = ZoomRibbonStyle(motion: .still, pageSeconds: 8)
        var reel = ZoomRibbonReel(size: PixelSize(width: 1800, height: 140), style: style)
        reel.update(tiles: Self.tiles, speaker: nil, at: .zero)
        let perPage = reel.capacity
        reel.update(tiles: Self.tiles + [.participant(13)], speaker: nil, at: Self.at(10))
        let page = reel.visuals(at: Self.at(12)).map(\.id)
        #expect(page.first == Self.tiles[perPage])
    }

    @Test("Viền người nói theo tuỳ chọn")
    func speakerEmphasis() {
        var reel = ZoomRibbonReel(size: PixelSize(width: 3686, height: 292))
        reel.update(tiles: Array(Self.tiles.prefix(3)), speaker: Self.tiles[1], at: .zero)
        #expect(reel.visuals(at: .zero).map(\.emphasis) == [0, 1, 0])
        reel.setStyle(ZoomRibbonStyle(emphasizesSpeaker: false), at: .zero)
        #expect(reel.visuals(at: .zero).allSatisfy { $0.emphasis == 0 })
    }

    @Test("Kế hoạch nhận: dải xin hình người trong dải, bỏ người tắt camera và chính Cầu nối")
    func planner() {
        let roster = ZoomRoster(participants: [
            ZoomParticipant(id: 1, displayName: "A", hasVideo: true, isTalking: false),
            ZoomParticipant(id: 2, displayName: "B", hasVideo: false, isTalking: false),
            ZoomParticipant(id: 3, displayName: "C", hasVideo: true, isTalking: false),
            ZoomParticipant(id: 9, displayName: "Oneway Studio", hasVideo: true, isTalking: false),
        ])
        let inputs = ZoomDemandInputs(activeFeeds: [.ribbon], roster: roster, ribbon: [1, 2, 3, 9], ownIDs: [9])
        let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: .standard)
        #expect(demands.map(\.target) == [ZoomStreamTarget.participant(1), .participant(3)])
        #expect(demands.allSatisfy { $0.resolution == ZoomSubscriptionPlanner.slotResolution })
    }

    @Test("Mã nguồn và mã hoá của luồng Dải")
    func feedCoding() throws {
        #expect(ZoomFeed.ribbon.inputID == InputSourceID("zoom-ribbon"))
        #expect(InputSourceID("zoom-ribbon").zoomFeed == .ribbon)
        #expect(!ZoomFeed.all.contains(.ribbon))
        let data = try JSONEncoder().encode(ZoomFeed.ribbon)
        #expect(try JSONDecoder().decode(ZoomFeed.self, from: data) == .ribbon)
        let command = ShowCommand.setZoomRibbon(true)
        let encoded = try ShowCommand.makeEncoder().encode(command)
        #expect(try JSONDecoder().decode(ShowCommand.self, from: encoded) == command)
    }
}

@MainActor @Suite("SceneResolver: Dải Zoom trên Màn LED")
struct ZoomRibbonSceneTests {
    static let stage = InputRef(id: .zoomFeed(.stage))

    static func live(inRoom: Bool = true) -> ResolverHarness {
        let harness = ResolverHarness()
        if inRoom {
            harness.library.provider.inputs[stage.id] = stage
        }
        harness.library.provider.viewingAreas[.program] = .hallLED
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        return harness
    }

    static func band(_ harness: ResolverHarness) -> PixelRect {
        ZoomRibbonPlacement.make(
            canvas: harness.program.canvasSize, area: .hallLED, style: harness.controller.state.settings.zoomRibbonStyle
        ).band
    }

    @Test("Bật dải: lớp Zoom là nguồn Dải ở khung dải, chữ giữ nguyên cỡ và chỗ, nền không mờ")
    func ribbonOnLED() throws {
        let harness = Self.live()
        let before = try #require(harness.layer(.slide)).items
        #expect(harness.controller.send(.setZoomRibbon(true)) == .applied)
        #expect(harness.controller.state.pinnedInput == Self.stage)
        let zoom = try #require(harness.layer(.zoom))
        #expect(zoom.items == [.input(InputRef(id: .zoomFeed(.ribbon)), frame: Self.band(harness), fit: .fill)])
        let slide = try #require(harness.layer(.slide))
        // Dải nằm đè (Phuoc 2026-12-31 "khi bật thì không bóp lớp khác"): trang giữ nguyên cỡ chữ và chỗ.
        #expect(slide.items == before)
        #expect(harness.layer(.background)?.effects == nil)
        #expect(slide.effects == nil)
        // Hình gửi Zoom không mang dải.
        let broadcast = try #require(harness.sink.outputs.last?.broadcast)
        #expect(!broadcast.layers.contains { $0.kind == .zoom })
    }

    @Test("Dải đã chỉnh vị trí ở Cảnh đang dùng: lớp Zoom ở khung đã chỉnh, khối Chỉnh vị trí khớp dải")
    func placedRibbon() throws {
        let harness = Self.live()
        harness.controller.send(.setZoomRibbon(true))
        let look = OutputLook.fullScreenID
        var settings = harness.controller.state.settings
        var placements = settings.livePlacements
        placements.set(
            LivePlacement(frame: UnitRect(x: 0.5, y: 0.1, width: 0.4, height: 0.2)), look: look, layer: .ribbon)
        settings.livePlacements = placements
        harness.controller.updateSettings(settings)
        harness.controller.tick()
        let zoom = try #require(harness.layer(.zoom))
        let band = harness.resolver.zoomRibbonBand(
            state: harness.controller.state, provider: harness.library.provider)
        #expect(zoom.items == [.input(InputRef(id: .zoomFeed(.ribbon)), frame: band, fit: .fill)])
        #expect(band.x == harness.program.canvasSize.width * 0.5)
        let geometry = try #require(
            harness.resolver.livePlacementGeometry(
                .ribbon, state: harness.controller.state, provider: harness.library.provider))
        #expect(geometry.isPlaced)
        let shown = geometry.pixelFrame
        #expect(abs(shown.x - band.x) < 0.5 && abs(shown.y - band.y) < 0.5)
        #expect(abs(shown.width - band.width) < 0.5 && abs(shown.height - band.height) < 0.5)
        let canvas = harness.program.canvasSize
        #expect(
            ZoomRibbonPlacement.covers(
                text: harness.program, band: PixelRect(x: 0, y: 0, width: canvas.width, height: canvas.height)))
        #expect(!ZoomRibbonPlacement.covers(text: harness.program, band: PixelRect(x: 0, y: 0, width: 1, height: 1)))
        // Dải tắt thì không còn khối Dải Zoom để chỉnh.
        harness.controller.send(.setZoomRibbon(false))
        #expect(
            harness.resolver.livePlacementGeometry(
                .ribbon, state: harness.controller.state, provider: harness.library.provider) == nil)
    }

    @Test("Dải tràn xuống phần khuất: khối Chỉnh vị trí vẫn trong vùng xem chính, mép dưới ở đáy vùng")
    func bleedGeometryStaysInArea() throws {
        let harness = Self.live()
        harness.controller.send(.setZoomRibbon(true))
        var settings = harness.controller.state.settings
        var placements = settings.livePlacements
        placements.set(
            LivePlacement(frame: UnitRect(x: 0.2, y: 0.85, width: 0.5, height: 0.15), bleed: true),
            look: OutputLook.fullScreenID, layer: .ribbon)
        settings.livePlacements = placements
        harness.controller.updateSettings(settings)
        harness.controller.tick()
        let band = harness.resolver.zoomRibbonBand(
            state: harness.controller.state, provider: harness.library.provider)
        let geometry = try #require(
            harness.resolver.livePlacementGeometry(
                .ribbon, state: harness.controller.state, provider: harness.library.provider))
        // Dải thật xuống quá vùng xem chính (tràn), khối vẽ thì dừng ở đáy vùng, cùng cao với dải.
        #expect(band.y + band.height > geometry.area.y + geometry.area.height)
        #expect(abs(geometry.frame.y + geometry.frame.height - 1) < 1e-9)
        #expect(abs(geometry.frame.height * geometry.area.height - band.height) < 0.5)
        // Kéo góc trên trái từ khối đó (mép dưới giữ ở đáy vùng) thì dải vẫn sát đáy màn, mép dưới đứng yên.
        var dragged = geometry.frame
        dragged.y += 0.05
        dragged.height -= 0.05
        let moved = ZoomRibbonPlacement.make(
            canvas: harness.program.canvasSize, area: .hallLED,
            style: harness.controller.state.settings.zoomRibbonStyle,
            placement: LivePlacement(frame: dragged, bleed: true)
        ).band
        #expect(abs((moved.y + moved.height) - (band.y + band.height)) < 0.5)
        #expect(moved.y < harness.program.canvasSize.height)
        // Một lần phím ↑ (0,5% vùng) là dải rời đáy màn, không kẹt ở chỗ cũ.
        var nudged = geometry.frame
        nudged.y -= 0.005
        let up = ZoomRibbonPlacement.make(
            canvas: harness.program.canvasSize, area: .hallLED,
            style: harness.controller.state.settings.zoomRibbonStyle,
            placement: LivePlacement(frame: nudged, bleed: true)
        ).band
        #expect(up.y < band.y - 1)
    }

    @Test("Báo che chữ theo phần có chữ, không theo cả khung chữ")
    func coversInkOnly() {
        // Khung chữ cao gần hết màn, hai dòng canh giữa: dải ở đáy khung không che chữ, dải ở giữa thì che.
        let style = ResolvedTextStyle(TextStyle(fontSize: 100, verticalAlignment: .middle, lineHeight: 1.2))
        let block = TextBlock(
            string: "Dòng một\nDòng hai", style: style, autoFit: AutoFit(mode: .shrink, minScale: 0.6))
        let frame = PixelRect(x: 100, y: 100, width: 3640, height: 1600)
        let scene = RenderScene(
            canvasSize: PixelSize(width: 3840, height: 2160),
            layers: [RenderLayer(kind: .slide, contentID: UUID(), items: [.text(block, frame: frame)])])
        let ink = ZoomRibbonPlacement.inkFrame(block, in: frame)
        #expect(abs(ink.height - 240) < 0.5)
        #expect(abs(ink.y - (100 + (1600 - 240) / 2)) < 0.5)
        #expect(!ZoomRibbonPlacement.covers(text: scene, band: PixelRect(x: 0, y: 1400, width: 3840, height: 300)))
        #expect(ZoomRibbonPlacement.covers(text: scene, band: PixelRect(x: 0, y: 850, width: 3840, height: 200)))
    }

    @Test("Bật Zoom toàn màn thì thôi dải; tắt dải gỡ lớp Zoom")
    func sharesZoomLayer() {
        let harness = Self.live()
        harness.controller.send(.setZoomRibbon(true))
        harness.controller.send(.setInputLive(Self.stage.id, true))
        #expect(!harness.controller.state.zoomRibbon)
        #expect(harness.controller.send(.setZoomRibbon(false)) == .ignored(.nothingLive))
        harness.controller.send(.setZoomRibbon(true))
        #expect(harness.controller.send(.setZoomRibbon(false)) == .applied)
        #expect(harness.controller.state.layers[.zoom] == nil)
        #expect(harness.controller.state.pinnedInput == nil)
    }

    @Test("Chưa vào phòng bằng Cầu nối: không bật được dải")
    func needsBridge() {
        let harness = Self.live(inRoom: false)
        #expect(harness.controller.send(.setZoomRibbon(true)) == .ignored(.notFound))
        #expect(!harness.controller.state.zoomRibbon)
    }

    @Test("Xoá lớp Zoom hay F1 thì thôi dải; chữ về cỡ cũ")
    func clearResets() throws {
        let harness = Self.live()
        let before = try #require(harness.layer(.slide)).items
        harness.controller.send(.setZoomRibbon(true))
        harness.controller.send(.clearLayer(.zoom, fade: 0))
        #expect(!harness.controller.state.zoomRibbon)
        #expect(try #require(harness.layer(.slide)).items == before)
    }

    @Test("Ảnh chụp khôi phục giữ dải")
    func snapshotKeepsRibbon() throws {
        let harness = Self.live()
        harness.controller.send(.setZoomRibbon(true))
        let snapshot = ShowSnapshot(state: harness.controller.state, savedAt: Date(), appBuild: "test")
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(ShowSnapshot.self, from: data)
        #expect(decoded.zoomRibbon)
    }

    @Test("Phím ⌃⌘U mặc định là Dải Zoom; hành động mã hoá đi về, remote quyền đầy đủ, không trùng phím")
    func controlAction() throws {
        let chord = KeyChord(KeyCode.u, [.control, .command])
        #expect(KeyBindingResolver.action(for: chord) == .toggleZoomRibbon)
        let data = try JSONEncoder().encode(ControlAction.toggleZoomRibbon)
        #expect(String(decoding: data, as: UTF8.self) == #"{"type":"toggleZoomRibbon"}"#)
        #expect(try JSONDecoder().decode(ControlAction.self, from: data) == .toggleZoomRibbon)
        #expect(ControlAction.toggleZoomRibbon.isRemoteSafe)
        #expect(!ControlAction.toggleZoomRibbon.isAdvance)
        let binding = ControlBinding.key(KeyCode.u, [.control, .command], .toggleZoomRibbon)
        #expect(KeyBindingConflicts.check(binding, in: KeyBindingDefaults.table).isEmpty)
    }
}

/// TB.6 PR 2: ô "Dải Zoom" của Bảng bấm nhanh.
@MainActor @Suite("TB.6 PR 2: ô Dải Zoom trên Bảng bấm nhanh")
struct ZoomRibbonQuickTileTests {
    @Test("Mã hoá đi về; loại ô lạ chỉ bỏ ô đó")
    func coding() throws {
        let tile = QuickItem(id: fixedID(902), target: .zoomRibbon, position: 0)
        let board = QuickBoard(pinned: [tile])
        let data = try JSONEncoder().encode(board)
        #expect(String(decoding: data, as: UTF8.self).contains(#""type":"zoomRibbon""#))
        #expect(try JSONDecoder().decode(QuickBoard.self, from: data).pinned == [tile])
    }

    @Test("Bấm ô gửi lệnh bật dải; chưa vào phòng bằng Cầu nối thì lõi bỏ qua, ô không sáng")
    func tapWithoutBridge() {
        let world = QuickWorld()
        #expect(world.tap(.zoomRibbon) == [.setZoomRibbon(true)])
        #expect(!world.state.zoomRibbon)
        let slot = world.slots(QuickBoard(pinned: [QuickWorld.item(1, .zoomRibbon)])).first
        #expect(slot?.isAvailable == true)
        #expect(slot?.isActive == false)
    }
}

@Suite("Dải Zoom: nâng lên, kéo trong chế độ Chỉnh vị trí (TB.8)")
struct ZoomRibbonLiftTests {
    let canvas = PixelSize(width: 3840, height: 2160)

    @Test("Nâng dải (Cảnh chưa chỉnh khối Dải Zoom): dải lên cao, không ra khỏi mép trên")
    func lift() {
        let base = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: ZoomRibbonStyle())
        let raised = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: ZoomRibbonStyle(lift: 0.1))
        #expect(abs(base.band.y - raised.band.y - 216) < 1)
        let top = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: ZoomRibbonStyle(lift: 0.85))
        #expect(top.band.y >= 0)
        #expect(ZoomRibbonStyle(lift: 2).lift == ZoomRibbonStyle.liftRange.upperBound)
        #expect(ZoomRibbonStyle(lift: -1).lift == 0)
    }

    @Test("Tệp cũ không có lift đọc ra 0, ghi rồi đọc lại giữ nguyên")
    func liftCodable() throws {
        let old = try JSONDecoder().decode(ZoomRibbonStyle.self, from: Data(#"{"tileHeight":0.2}"#.utf8))
        #expect(old.lift == 0)
        let style = ZoomRibbonStyle(lift: 0.3)
        let round = try JSONDecoder().decode(ZoomRibbonStyle.self, from: JSONEncoder().encode(style))
        #expect(round == style)
    }
}

/// Dải Zoom kéo tự do như lớp Zoom, không bóp lớp khác (Phuoc 2026-12-31 chọn A "Luôn đè").
@Suite("Dải Zoom: vị trí tự do theo Cảnh")
struct ZoomRibbonFreePlacementTests {
    let canvas = PixelSize(width: 3840, height: 2160)

    @Test("Vị trí đã chỉnh: dải đúng khung trong vùng xem chính, cả bề rộng")
    func placedFrame() {
        let placement = LivePlacement(frame: UnitRect(x: 0.5, y: 0.1, width: 0.4, height: 0.15))
        let band = ZoomRibbonPlacement.make(
            canvas: canvas, area: .hallLED, style: ZoomRibbonStyle(), placement: placement
        ).band
        // Vùng xem chính 3840 × 1800.
        #expect(band == PixelRect(x: 1920, y: 180, width: 1536, height: 270))
    }

    @Test("Cao kẹp theo cỡ khung người dự 8–25%, rộng ít nhất một khung 16:9")
    func clampsSize() {
        let tall = ZoomRibbonPlacement.make(
            canvas: canvas, area: .hallLED, style: ZoomRibbonStyle(),
            placement: LivePlacement(frame: UnitRect(x: 0, y: 0, width: 0.05, height: 0.9))
        ).band
        #expect(tall.height == 540)
        #expect(tall.width == 960)
        let thin = ZoomRibbonPlacement.make(
            canvas: canvas, area: .hallLED, style: ZoomRibbonStyle(),
            placement: LivePlacement(frame: UnitRect(x: 0, y: 0, width: 0.5, height: 0.05))
        ).band
        #expect(thin.height == (2160 * 0.08).rounded())
    }

    @Test("Không tràn: dải không xuống phần khuất; tràn và chạm đáy thì xuống sát đáy màn")
    func bleed() {
        let frame = UnitRect(x: 0.1, y: 0.85, width: 0.8, height: 0.15)
        let kept = ZoomRibbonPlacement.make(
            canvas: canvas, area: .hallLED, style: ZoomRibbonStyle(), placement: LivePlacement(frame: frame)
        ).band
        #expect(kept.y + kept.height <= 1800)
        let bled = ZoomRibbonPlacement.make(
            canvas: canvas, area: .hallLED, style: ZoomRibbonStyle(),
            placement: LivePlacement(frame: frame, bleed: true)
        ).band
        #expect(bled.y + bled.height == 2160 - (2160 * ZoomRibbonPlacement.bottomMargin).rounded())
    }

    @Test("Khối Dải Zoom lưu theo Cảnh, tệp cũ không biết khối này vẫn đọc được phần còn lại")
    func codable() throws {
        let look = UUID()
        var placements = LivePlacements()
        placements.set(
            LivePlacement(frame: UnitRect(x: 0.1, y: 0.1, width: 0.5, height: 0.2)), look: look, layer: .ribbon)
        let round = try JSONDecoder().decode(LivePlacements.self, from: JSONEncoder().encode(placements))
        #expect(round == placements)
        let unknown = #"{"\#(look.uuidString)":{"laLung":{"frame":[0,0,1,1]},"ribbon":{"frame":[0.1,0.1,0.5,0.2]}}}"#
        let parsed = try JSONDecoder().decode(LivePlacements.self, from: Data(unknown.utf8))
        #expect(parsed.placement(look: look, layer: .ribbon) != nil)
    }
}
