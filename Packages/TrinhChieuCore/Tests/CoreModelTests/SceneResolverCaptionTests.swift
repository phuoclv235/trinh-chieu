import Foundation
import Testing

@testable import CoreModel

/// Lớp phụ đề trong `SceneResolver` và cửa sổ phát (TP.1 PR 2). Thư viện `ResolverLibrary`: mẫu 1280x720.
@MainActor @Suite("SceneResolver: phụ đề")
struct SceneResolverCaptionTests {
    static let canvas = PixelSize(width: 1280, height: 720)
    static let frame = CaptionFrameSnapshot(lines: [
        "vi": ["Vì Đức Chúa Trời yêu thương thế gian", "đến nỗi đã ban Con một của Ngài"],
        "en": ["For God so loved the world"],
    ])
    /// Bố cục có vùng phụ đề lệch phải, cao 30% khung (kiểu Khối như một mô-đun trên LED).
    static let moduleLook = OutputLook(
        id: fixedID(700), name: "Khối phụ đề bên phải", canvasSize: canvas,
        regions: [
            LookRegion(component: .background),
            LookRegion(component: .slide, frame: UnitRect(x: 0.03, y: 0.05, width: 0.6, height: 0.9)),
            LookRegion(component: .captions, frame: UnitRect(x: 0.66, y: 0.6, width: 0.31, height: 0.3)),
        ])

    /// Đang chiếu trang đầu của bài hát, phiên dịch chạy, đã có khung phụ đề.
    static func running(_ harness: ResolverHarness, visible: [OutputTarget] = [.program]) {
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setCaptionsRunning(true))
        for target in visible {
            harness.controller.send(.setCaptionsVisible(target, true))
        }
        harness.controller.send(.updateCaptions(frame))
    }

    func captionLayer(_ scene: RenderScene) -> RenderLayer? {
        scene.layers.first { $0.kind == .message }
    }

    func withoutRevision(_ publication: ScenePublication) -> ScenePublication {
        var publication = publication
        publication.program.revision = 0
        publication.broadcast.revision = 0
        publication.stage.revision = 0
        return publication
    }

    @Test("Mặc định: cảnh giống hệt khi không có trạng thái phụ đề; cửa sổ phát bằng đầu ra chính")
    func defaultUnchanged() {
        let library = ResolverLibrary()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let live = LivePosition(source: library.songSource, slideIndex: 0, slideID: fixedID(1), wentLiveAt: start)
        let layers: [LayerKind: LayerState] = [
            .background: .background(library.theme.background, origin: library.theme.id),
            .slide: .slide(slideID: fixedID(1)),
        ]
        let plain = ShowState(live: live, layers: layers)
        var running = plain
        running.captions.isRunning = true
        running.captions.frame = Self.frame
        let before = SceneResolver().resolve(state: plain, provider: library.provider, now: start)
        let after = SceneResolver().resolve(state: running, provider: library.provider, now: start)
        #expect(after == before)
        #expect(before.broadcast == before.program)
        #expect(captionLayer(before.program) == nil)
    }

    @Test("Dải ngang trên đầu ra chính: lớp message ở cuối, dải than chì 70% suốt bề rộng, chữ căn giữa trong vùng")
    func bandOnProgram() throws {
        let harness = ResolverHarness()
        Self.running(harness)
        let program = harness.program
        #expect(program.layers.map(\.kind) == [.background, .slide, .message])
        let layer = try #require(captionLayer(program))
        let r = OutputLook.defaultCaptionFrame.pixelRect(in: Self.canvas)
        let band = PixelRect(x: 0, y: r.y, width: 1280, height: r.height)
        #expect(layer.items.first == .color(SceneResolver.captionBandColor, frame: band))
        // Mỗi dòng một mục chữ, ô cao cỡ chữ nhân giãn dòng, cả nhóm căn giữa dọc trong vùng.
        let texts = layer.items.compactMap { item -> (TextBlock, PixelRect)? in
            if case .text(let block, let frame) = item { return (block, frame) }
            return nil
        }
        #expect(texts.map(\.0.string) == ["Vì Đức Chúa Trời yêu thương thế gian", "đến nỗi đã ban Con một của Ngài"])
        let block = try #require(texts.first?.0)
        let box = 720 * 0.042 * block.style.lineHeight
        let top = r.y + (r.height - 2 * box) / 2
        let expected = [
            PixelRect(x: r.x, y: top, width: r.width, height: box),
            PixelRect(x: r.x, y: top + box, width: r.width, height: box),
        ]
        #expect(texts.map(\.1) == expected)
        #expect(texts.allSatisfy { $0.0.autoFit == AutoFit(mode: .shrink, minScale: 0.7) && $0.0.maxLines == 1 })
        #expect(block.style.fontSize == 720 * 0.042)
        #expect(block.style.alignment == .center)
        #expect(block.style.color == harness.library.theme.slots.body.style.color)
        #expect(block.style.fontFamily == harness.library.theme.slots.body.style.fontFamily)
        #expect(captionLayer(harness.sink.outputs.last!.broadcast) == nil)
        #expect(harness.stageTexts().values.contains("Chậm lại"))
    }

    @Test("Hai cột: trái tiếng Việt, phải tiếng Anh, mỗi cột một ô chữ căn trái có nền bo góc; cột rỗng thì trống")
    func columnsOnProgram() throws {
        let harness = ResolverHarness()
        Self.running(harness)
        harness.controller.send(.setCaptionStyle(.program, .columns))
        let layer = try #require(captionLayer(harness.program))
        let texts = layer.items.compactMap { item -> (TextBlock, PixelRect)? in
            if case .text(let block, let frame) = item { return (block, frame) }
            return nil
        }
        let vietnamese = "Vì Đức Chúa Trời yêu thương thế gian\nđến nỗi đã ban Con một của Ngài"
        #expect(texts.map(\.0.string) == [vietnamese, "For God so loved the world"])
        let r = OutputLook.defaultCaptionFrame.pixelRect(in: Self.canvas)
        #expect(texts[0].1.x < r.x + r.width / 2 && texts[1].1.x > r.x + r.width / 2)
        #expect(texts.allSatisfy { $0.0.style.alignment == .left && $0.0.style.fontWeight == 400 })
        #expect(texts[0].0.style.box.color == SceneResolver.captionColumnColor)
        harness.controller.send(.updateCaptions(CaptionFrameSnapshot(lines: ["en": ["A", "B", "C", "D"]])))
        let only = try #require(captionLayer(harness.program))
        #expect(only.items.count == 1)
        if case .text(let block, _) = only.items.first {
            #expect(block.string == "B\nC\nD")
        }
    }

    @Test("Lớp hiệu ứng: cảnh không vẽ phụ đề, vùng phụ đề vẫn tra được cho ứng dụng")
    func overlayLeavesSceneEmpty() throws {
        let harness = ResolverHarness()
        Self.running(harness)
        harness.controller.send(.setCaptionStyle(.program, .overlay))
        #expect(captionLayer(harness.program) == nil)
        let placement = try #require(
            SceneResolver().captionPlacement(
                for: .program, state: harness.controller.state, provider: harness.library.provider))
        #expect(placement.frame == OutputLook.defaultCaptionFrame.pixelRect(in: Self.canvas))
        #expect(placement.canvas == Self.canvas)
    }

    @Test("Chữ viền: không dải; viền đen 6% và bóng đen 60%, bán kính 8% cỡ chữ")
    func outlineOnProgram() throws {
        let harness = ResolverHarness()
        harness.controller.send(.setCaptionStyle(.program, .outline))
        Self.running(harness)
        let layer = try #require(captionLayer(harness.program))
        #expect(layer.items.count == 2)
        guard case .text(let block, let textFrame)? = layer.items.first else {
            Issue.record("Thiếu khối chữ")
            return
        }
        let size = 720 * 0.042
        let r = OutputLook.defaultCaptionFrame.pixelRect(in: Self.canvas)
        #expect(textFrame.x == r.x && textFrame.width == r.width && textFrame.height == size * block.style.lineHeight)
        #expect(block.style.stroke == TextStroke(color: .black, width: size * 0.06))
        let shadow = TextShadow(color: SceneResolver.captionShadowColor, radius: size * 0.08, offset: .zero)
        #expect(block.style.shadow == shadow)
    }

    @Test("Khối ở vùng lệch phải cao 30%: ô than chì 85% phủ đúng vùng, chữ trừ lề 4%, dòng mới ở đáy, co tới 70%")
    func blockInModuleRegion() throws {
        let harness = ResolverHarness()
        harness.library.provider.looks[Self.moduleLook.id] = Self.moduleLook
        harness.controller.send(.setLook(.program, lookID: Self.moduleLook.id))
        harness.controller.send(.setCaptionStyle(.program, .block))
        Self.running(harness)
        let layer = try #require(captionLayer(harness.program))
        let r = Self.moduleLook.captionFrame(canvas: Self.canvas)
        #expect(layer.items.first == .color(SceneResolver.captionBlockColor, frame: r))
        guard case .text(let block, let textFrame)? = layer.items.last else {
            Issue.record("Thiếu khối chữ")
            return
        }
        let inset = PixelRect(
            x: r.x + r.width * 0.04, y: r.y + r.height * 0.04, width: r.width - 2 * (r.width * 0.04),
            height: r.height - 2 * (r.height * 0.04))
        #expect(textFrame == inset)
        #expect(block.style.verticalAlignment == .bottom)
        #expect(block.autoFit == AutoFit(mode: .shrink, minScale: 0.7))
        let contentID = SceneResolver.contentID(SceneResolver.captionContentID(.program), in: Self.moduleLook)
        #expect(layer.contentID == contentID)
    }

    @Test("Bố cục không có vùng phụ đề mà kiểu Khối: dùng dải mặc định, không mất phụ đề")
    func blockWithoutRegionFallsBack() throws {
        var look = Self.moduleLook
        look.id = fixedID(701)
        look.regions.removeAll { $0.component == .captions }
        let harness = ResolverHarness()
        harness.library.provider.looks[look.id] = look
        harness.controller.send(.setLook(.program, lookID: look.id))
        harness.controller.send(.setCaptionStyle(.program, .block))
        Self.running(harness)
        let layer = try #require(captionLayer(harness.program))
        let fallback = look.captionFrame(canvas: Self.canvas)
        #expect(fallback == OutputLook.defaultCaptionFrame.pixelRect(in: Self.canvas))
        #expect(layer.items.first == .color(SceneResolver.captionBlockColor, frame: fallback))
    }

    @Test("Vùng phụ đề của bố cục đang ẩn: nơi đó không hiện phụ đề")
    func hiddenRegionHidesCaptions() {
        var look = Self.moduleLook
        look.id = fixedID(702)
        look.regions[2].visible = false
        let harness = ResolverHarness()
        harness.library.provider.looks[look.id] = look
        harness.controller.send(.setLook(.program, lookID: look.id))
        Self.running(harness)
        #expect(captionLayer(harness.program) == nil)
    }

    @Test("Lớp hiệu ứng: cảnh ẩn vùng phụ đề thì vẫn có dải phụ đề mặc định")
    func overlayFallsBackWhenRegionHidden() throws {
        var look = Self.moduleLook
        look.id = fixedID(703)
        look.regions[2].visible = false
        let harness = ResolverHarness()
        harness.library.provider.looks[look.id] = look
        harness.controller.send(.setLook(.program, lookID: look.id))
        Self.running(harness)
        harness.controller.send(.setCaptionStyle(.program, .overlay))
        let placement = try #require(
            SceneResolver().captionPlacement(
                for: .program, state: harness.controller.state, provider: harness.library.provider))
        #expect(placement.frame == OutputLook.defaultCaptionFrame.pixelRect(in: look.canvasSize))
    }

    @Test("Chỉ trên cửa sổ phát: tiếng Anh ở đó, đầu ra chính không có phụ đề")
    func broadcastOnly() throws {
        let harness = ResolverHarness()
        Self.running(harness, visible: [.broadcast])
        let publication = harness.sink.outputs.last!
        #expect(captionLayer(publication.program) == nil)
        let layer = try #require(captionLayer(publication.broadcast))
        guard case .text(let block, _)? = layer.items.last else {
            Issue.record("Thiếu khối chữ")
            return
        }
        #expect(block.string == "For God so loved the world")
        var broadcastWithoutCaptions = publication.broadcast
        broadcastWithoutCaptions.layers.removeLast()
        #expect(broadcastWithoutCaptions == publication.program)
    }

    @Test("Cửa sổ phát có bố cục riêng: dựng theo bố cục đó; đầu ra chính giữ nguyên")
    func broadcastOwnLook() {
        let harness = ResolverHarness()
        harness.library.provider.looks[Self.moduleLook.id] = Self.moduleLook
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let before = harness.program
        harness.controller.send(.setLook(.broadcast, lookID: Self.moduleLook.id))
        let publication = harness.sink.outputs.last!
        #expect(publication.program.layers == before.layers)
        #expect(publication.broadcast.layers != publication.program.layers)
        let slide = publication.broadcast.layers.first { $0.kind == .slide }
        #expect(slide?.contentID == SceneResolver.contentID(fixedID(1), in: Self.moduleLook))
    }

    @Test("Chữ đổi: lớp phụ đề giữ contentID (cắt, không hoà tan); lớp trang không đổi")
    func newLinesKeepContentID() throws {
        let harness = ResolverHarness()
        Self.running(harness)
        let first = harness.program
        harness.controller.send(.updateCaptions(CaptionFrameSnapshot(lines: ["vi": ["A-men"]])))
        let second = harness.program
        #expect(captionLayer(first)?.contentID == captionLayer(second)?.contentID)
        #expect(captionLayer(first)?.items != captionLayer(second)?.items)
        #expect(harness.layer(.slide, in: first) == harness.layer(.slide, in: second))
    }

    @Test("Tập dượt: phụ đề không ra đầu ra chính và cửa sổ phát, vẫn ra xem trước")
    func rehearsalKeepsCaptionsOffOutputs() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setRehearsal(true))
        Self.running(harness, visible: [.program, .broadcast])
        let output = harness.sink.outputs.last!
        #expect(captionLayer(output.program) == nil)
        #expect(captionLayer(output.broadcast) == nil)
        let preview = try #require(harness.sink.previews.last)
        #expect(captionLayer(preview.program) != nil)
        #expect(captionLayer(preview.broadcast) != nil)
    }

    @Test("Đóng băng: dòng mới không đổi đầu ra chính và cửa sổ phát")
    func freezeHoldsCaptions() {
        let harness = ResolverHarness()
        Self.running(harness, visible: [.program, .broadcast])
        let held = harness.sink.outputs.last!
        harness.controller.send(.setFreeze(true))
        harness.controller.send(.updateCaptions(CaptionFrameSnapshot(lines: ["vi": ["Dòng mới"], "en": ["New line"]])))
        let frozen = harness.sink.outputs.last!
        #expect(frozen.program.layers == held.program.layers)
        #expect(frozen.broadcast.layers == held.broadcast.layers)
        harness.controller.send(.setFreeze(false))
        #expect(captionLayer(harness.program) != captionLayer(held.program))
    }

    @Test("Màn hình nhắc có phụ đề: ghi chú nhường chỗ, chữ trang kế nằm trên vùng phụ đề")
    func stageYieldsNotes() throws {
        let harness = ResolverHarness()
        Self.running(harness, visible: [.stage])
        let stage = harness.stage
        let layer = try #require(captionLayer(stage))
        #expect(stage.layers.last == layer)
        let texts = harness.stageTexts()
        #expect(!texts.values.contains("Chậm lại"))
        let r = OutputLook.defaultCaptionFrame.pixelRect(in: StageLayout.canvas)
        // Các dòng phụ đề (mỗi dòng một khối, TP.5) nằm trọn trong vùng phụ đề; chữ khác dưới vùng trang kế phải ở
        // trên vùng phụ đề.
        func isCaptionLine(_ frame: PixelRect) -> Bool {
            frame.y >= r.y - 1e-6 && frame.y + frame.height <= r.y + r.height + 1e-6 && frame.x >= r.x - 1e-6
                && frame.x + frame.width <= r.x + r.width + 1e-6
        }
        for (frame, _) in texts where frame.y >= StageLayout.Region.next.frame.y && !isCaptionLine(frame) {
            #expect(frame.y + frame.height <= r.y)
        }
        #expect(captionLayer(harness.program) == nil)
    }

    @Test("Mục dòng phụ đề: vùng rất thấp chia đều, vùng rỗng, cỡ 0, giãn dòng hỏng không sập và không tràn vùng")
    func captionLineItemEdges() {
        let style = ResolvedTextStyle(
            fontFamily: "Inter", fontWeight: 400, fontSize: 30, color: .white, alignment: .center,
            verticalAlignment: .middle, lineHeight: 1.2, letterSpacing: 0, stroke: .none, shadow: .none, box: .none)
        let low = PixelRect(x: 10, y: 100, width: 500, height: 20)
        let items = SceneResolver.captionLineItems(["Một", "Hai"], style: style, frame: low)
        #expect(items.count == 2)
        for case .text(_, let frame) in items {
            #expect(frame.y >= low.y && frame.y + frame.height <= low.y + low.height + 1e-9)
            #expect(frame.height == 10)
        }
        let narrow = PixelRect(x: 0, y: 0, width: 0, height: 50)
        #expect(SceneResolver.captionLineItems(["Một"], style: style, frame: narrow).isEmpty)
        #expect(SceneResolver.captionLineItems([], style: style, frame: low).isEmpty)
        var zero = style
        zero.fontSize = 0
        #expect(SceneResolver.captionLineItems(["Một"], style: zero, frame: low).isEmpty)
        var broken = style
        broken.lineHeight = .nan
        let fallback = SceneResolver.captionLineItems(["Một"], style: broken, frame: low)
        #expect(fallback.count == 1)
    }
}
