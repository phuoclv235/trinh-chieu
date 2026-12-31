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

    @Test("Mặc định: dải ngay trên phần khuất, chữ co lên trên dải")
    func placementAboveBlindZone() {
        let canvas = PixelSize(width: 3840, height: 2160)
        let placement = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: ZoomRibbonStyle())
        // Vùng xem chính 1800, khe 54, dải 292.
        #expect(placement.band == PixelRect(x: 77, y: 1454, width: 3686, height: 292))
        #expect(abs(placement.textArea.rect(in: canvas).height - 1400) <= 1)
    }

    @Test("Tràn xuống phần khuất: dải gọn trong phần khuất thì chữ giữ nguyên vùng xem chính")
    func placementInBlindZone() {
        let canvas = PixelSize(width: 3840, height: 2160)
        let style = ZoomRibbonStyle(tileHeight: 0.12, entersBlindZone: true)
        let placement = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: style)
        #expect(placement.band.y + placement.band.height == 2117)
        #expect(placement.band.y >= 1800)
        #expect(placement.textArea == .hallLED)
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

    @Test("Bật dải: lớp Zoom là nguồn Dải ở khung dải, chữ nằm trên dải, nền không mờ")
    func ribbonOnLED() throws {
        let harness = Self.live()
        let before = try #require(harness.layer(.slide)).items
        #expect(harness.controller.send(.setZoomRibbon(true)) == .applied)
        #expect(harness.controller.state.pinnedInput == Self.stage)
        let zoom = try #require(harness.layer(.zoom))
        #expect(zoom.items == [.input(InputRef(id: .zoomFeed(.ribbon)), frame: Self.band(harness), fit: .fill)])
        let slide = try #require(harness.layer(.slide))
        // Trang co theo vùng xem chính còn lại (1/6 khuất cộng dải): cỡ chữ nhỏ lại, khối chữ dời lên trên dải.
        let area = try #require(
            SceneResolver.ribbonPlacement(
                state: harness.controller.state, canvas: harness.program.canvasSize, area: .hallLED)
        ).textArea
        let ratio = area.rect(in: harness.program.canvasSize).height / 600
        for (old, new) in zip(before, slide.items) {
            guard case .text(let oldBlock, let oldFrame) = old, case .text(let newBlock, let newFrame) = new else {
                continue
            }
            #expect(abs(newBlock.style.fontSize - oldBlock.style.fontSize * ratio) < 0.01)
            #expect(newFrame.y + newFrame.height / 2 < oldFrame.y + oldFrame.height / 2)
            #expect(newFrame.y + newFrame.height / 2 < Self.band(harness).y)
        }
        #expect(harness.layer(.background)?.effects == nil)
        #expect(slide.effects == nil)
        // Hình gửi Zoom không mang dải.
        let broadcast = try #require(harness.sink.outputs.last?.broadcast)
        #expect(!broadcast.layers.contains { $0.kind == .zoom })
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

    @Test("Nâng dải: dải lên cao, chữ lùi lên trên dải; nâng quá nửa trên thì chữ giữ vùng cũ")
    func lift() {
        let base = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: ZoomRibbonStyle())
        let raised = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: ZoomRibbonStyle(lift: 0.1))
        #expect(abs(base.band.y - raised.band.y - 216) < 1)
        #expect(raised.textArea.bottomInset > base.textArea.bottomInset)
        let top = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: ZoomRibbonStyle(lift: 0.85))
        #expect(top.band.y >= 0)
        #expect(top.textArea == .hallLED)
        #expect(ZoomRibbonStyle(lift: 2).lift == ZoomRibbonStyle.liftRange.upperBound)
        #expect(ZoomRibbonStyle(lift: -1).lift == 0)
    }

    @Test("Kéo dải tới mép trên và độ cao bất kỳ thì ra đúng kiểu; tệp cũ không có lift đọc ra 0")
    func styleForBand() throws {
        let style = ZoomRibbonPlacement.style(
            ZoomRibbonStyle(), top: 400, bandHeight: 300, canvas: canvas, area: .hallLED)
        let placement = ZoomRibbonPlacement.make(canvas: canvas, area: .hallLED, style: style)
        #expect(abs(placement.band.y - 400) <= 1)
        #expect(placement.band.height == 300)
        let old = try JSONDecoder().decode(ZoomRibbonStyle.self, from: Data(#"{"tileHeight":0.2}"#.utf8))
        #expect(old.lift == 0)
        let round = try JSONDecoder().decode(ZoomRibbonStyle.self, from: JSONEncoder().encode(style))
        #expect(round == style)
    }
}
