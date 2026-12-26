import Foundation
import Testing

@testable import CoreModel

/// Cảnh đầu ra nhiều lớp và bộ lọc trong `SceneResolver` (TB.3 PR 2). Thư viện `ResolverLibrary`: mẫu 1280x720,
/// nền video; `photo` là ảnh PNG, `clip` là video, `missing` không có tệp.
@MainActor @Suite("SceneResolver: nhiều lớp và bộ lọc")
struct SceneResolverLayerTests {
    static let canvas = PixelSize.fullHD
    static let zoom = InputRef(id: .zoomWindow, crop: UnitRect(x: 0, y: 0.08, width: 1, height: 0.82))
    static let logoFrame = UnitRect(x: 0.77, y: 0.03, width: 0.2, height: 0.2)

    static func look(_ regions: [LookRegion], id: Int = 950) -> OutputLook {
        OutputLook(id: fixedID(id), name: "Nhiều lớp", canvasSize: canvas, regions: regions)
    }

    static func region(_ number: Int, _ component: LookComponent, _ frame: UnitRect = .full) -> LookRegion {
        LookRegion(id: fixedID(number), component: component, frame: frame)
    }

    /// Đang chiếu trang đầu bài hát với bố cục `look`; `pinZoom` thì ghim Nguồn Zoom.
    static func harness(_ look: OutputLook, pinZoom: Bool = false) -> ResolverHarness {
        let harness = ResolverHarness()
        harness.library.provider.inputs[.zoomWindow] = zoom
        harness.library.provider.looks = [look.id: look]
        harness.controller.send(.setLook(.program, lookID: look.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        if pinZoom {
            harness.controller.send(.setInputLive(.zoomWindow, true))
        }
        return harness
    }

    static func layer(_ key: Int, in scene: RenderScene) -> RenderLayer? {
        scene.layers.first { $0.key == fixedID(key) }
    }

    // MARK: - Chọn đường

    @Test("Bố cục dựng sẵn và bố cục không có lớp thêm, không lọc: đường cũ")
    func plainLooksUseOldPath() {
        for look in OutputLook.builtIns(canvas: Self.canvas) {
            #expect(!SceneResolver.usesLayers(look))
        }
        let plain = Self.look([Self.region(1, .background), Self.region(2, .slide)])
        #expect(!SceneResolver.usesLayers(plain))
        var filtered = plain
        filtered.regions[0].filters.saturation = 0
        #expect(SceneResolver.usesLayers(filtered))
        var faded = plain
        faded.regions[1].opacity = 0.5
        #expect(SceneResolver.usesLayers(faded))
        for extra in [LookComponent.foreground, .image("x"), .color(.black)] {
            #expect(SceneResolver.usesLayers(Self.look(plain.regions + [Self.region(3, extra)])))
        }
        let twoInputs = Self.look([
            Self.region(1, .input(.zoomWindow)), Self.region(2, .input(.zoomWindow)),
        ])
        #expect(SceneResolver.usesLayers(twoInputs))
    }

    @Test("Nhân bản vùng nền: video nhỏ trên nền phủ kín làm tối, hai lớp cùng một lần phát")
    func duplicatedBackground() throws {
        var look = Self.look([Self.region(1, .background), Self.region(2, .slide)])
        #expect(!SceneResolver.usesLayers(look))
        let copy = look.duplicateRegion(fixedID(1))
        let copyID = try #require(copy)
        look.setPixelFrame(PixelRect(x: 960, y: 270, width: 480, height: 270), of: copyID)
        var dim = look.regions[0].filters
        dim.brightness = -0.4
        look.setFilters(dim, of: fixedID(1))
        #expect(look.regions(for: .background).count == 2)
        #expect(SceneResolver.usesLayers(look))
        #expect(look.repaired().look.regions.count == 3)
        let scene = Self.harness(look).program
        #expect(scene.layers.map(\.key) == [fixedID(1), copyID, fixedID(2)])
        let full = try #require(Self.layer(1, in: scene))
        let small = try #require(scene.layers.first { $0.key == copyID })
        guard case .video(let fullVideo, let fullFrame, _)? = full.items.first,
            case .video(let smallVideo, let smallFrame, _)? = small.items.first
        else {
            Issue.record("Thiếu nền video ở hai vùng")
            return
        }
        // Cùng mã phát lại: bộ dựng hình giải mã một lần cho cả hai vùng.
        #expect(fullVideo.playbackID == smallVideo.playbackID)
        #expect(fullFrame == PixelRect(size: Self.canvas))
        #expect(smallFrame == PixelRect(x: 960, y: 270, width: 480, height: 270))
        #expect(full.effects?.colorAdjust?.brightness == -0.4)
        #expect(small.effects == nil)
    }

    // MARK: - Lớp ảnh, mảng màu

    @Test("Logo góc phải trên nền video: ba lớp theo thứ tự vùng, mỗi lớp mang mã vùng")
    func logoOverBackground() throws {
        let look = Self.look([
            Self.region(1, .background), Self.region(2, .slide),
            Self.region(3, .image(ResolverLibrary().photo), Self.logoFrame),
        ])
        let scene = Self.harness(look).program
        #expect(scene.layers.map(\.kind) == [.background, .slide, .overlay])
        #expect(scene.layers.map(\.key) == [fixedID(1), fixedID(2), fixedID(3)])
        #expect(scene.layers.allSatisfy { $0.effects == nil })
        let logo = try #require(Self.layer(3, in: scene))
        let frame = Self.logoFrame.pixelRect(in: Self.canvas)
        #expect(logo.items == [.image(MediaRef(id: ResolverLibrary().photo), frame: frame, fit: .fit)])
    }

    @Test("Ảnh mất hoặc là video: bỏ lớp, không vẽ ô trống")
    func missingImageDropped() {
        let library = ResolverLibrary()
        let look = Self.look([
            Self.region(1, .background), Self.region(2, .image(library.missing), Self.logoFrame),
            Self.region(3, .image(library.clip), Self.logoFrame), Self.region(4, .slide),
        ])
        let harness = Self.harness(look)
        #expect(harness.program.layers.map(\.key) == [fixedID(1), fixedID(4)])
        #expect(harness.logSink.entries.contains { $0.message.contains(library.missing.rawValue) })
    }

    @Test("Mảng màu đặt giữa nền và trang chiếu, phụ đề vẫn trên cùng")
    func colorPlateBelowSlide() throws {
        let plate = UnitRect(x: 0, y: 0.8, width: 1, height: 0.2)
        let look = Self.look([
            Self.region(1, .background), Self.region(2, .color(LookComponent.defaultColor), plate),
            Self.region(3, .slide), Self.region(4, .captions, OutputLook.defaultCaptionFrame),
        ])
        let harness = Self.harness(look)
        harness.controller.send(.setCaptionsRunning(true))
        harness.controller.send(.setCaptionsVisible(.program, true))
        harness.controller.send(.updateCaptions(CaptionFrameSnapshot(lines: ["vi": ["A-men"]])))
        let scene = harness.program
        #expect(scene.layers.map(\.kind) == [.background, .overlay, .slide, .message])
        #expect(scene.layers.map(\.key) == [1, 2, 3, 4].map(fixedID))
        let color = try #require(Self.layer(2, in: scene))
        #expect(color.items == [.color(LookComponent.defaultColor, frame: plate.pixelRect(in: Self.canvas))])
    }

    // MARK: - Bộ lọc

    @Test("Bộ lọc thành effects: độ mờ, chỉnh màu, bán kính mờ theo khung cao 1080, bo góc theo cạnh ngắn")
    func effectsFromFilters() throws {
        var background = Self.region(1, .background)
        background.filters = LookFilters(brightness: 0.1, saturation: 0, blurRadius: 20)
        var logo = Self.region(2, .image(ResolverLibrary().photo), Self.logoFrame)
        logo.opacity = 0.8
        logo.filters = LookFilters(cornerRadius: 0.2)
        let look = Self.look([background, Self.region(3, .slide), logo])
        let scene = Self.harness(look).program
        let back = try #require(Self.layer(1, in: scene)?.effects)
        #expect(back.colorAdjust == ColorAdjust(brightness: 0.1, contrast: 1, saturation: 0))
        #expect(back.blurRadius == 20)
        #expect(back.clip == PixelRect(size: Self.canvas))
        #expect(back.opacity == 1)
        let front = try #require(Self.layer(2, in: scene)?.effects)
        let frame = Self.logoFrame.pixelRect(in: Self.canvas)
        #expect(front.opacity == 0.8)
        #expect(front.colorAdjust == nil)
        #expect(front.blurRadius == 0)
        #expect(abs(front.cornerRadius - 0.2 * min(frame.width, frame.height)) < 1e-9)
        #expect(front.clip == frame)
        #expect(Self.layer(3, in: scene)?.effects == nil)
    }

    @Test("Viền và bóng: theo khung cao 1080, nhân lên ở 4K; độ dày 0 hay bóng tắt thì không có")
    func borderAndShadow() throws {
        var logo = Self.region(2, .image(ResolverLibrary().photo), Self.logoFrame)
        logo.filters = LookFilters(cornerRadius: 0.1, borderWidth: 2, shadowRadius: 24, shadowOffset: 8)
        var look = Self.look([Self.region(1, .background), logo])
        look.canvasSize = PixelSize(width: 3840, height: 2160)
        let effects = try #require(Self.layer(2, in: Self.harness(look).program)?.effects)
        #expect(effects.border == LayerBorder(width: 4, color: LookFilters.defaultBorderColor))
        #expect(effects.shadow == LayerShadow(radius: 48, offset: 16, opacity: 0.45))
        var plain = Self.region(2, .image(ResolverLibrary().photo), Self.logoFrame)
        plain.filters = LookFilters(
            cornerRadius: 0.1, borderWidth: 2, borderColor: .clear, shadowRadius: 20, shadowOpacity: 0)
        let plainLook = Self.look([Self.region(1, .background), plain])
        let none = try #require(Self.layer(2, in: Self.harness(plainLook).program)?.effects)
        #expect(none.border == nil)
        #expect(none.shadow == nil)
    }

    @Test("Viền, bóng: tệp cũ không có khoá thì mặc định; chỉ ghi khoá khác mặc định; kẹp khoảng")
    func borderShadowCoding() throws {
        let old = try JSONDecoder().decode(LookFilters.self, from: Data(#"{"cornerRadius":0.1}"#.utf8))
        #expect(old.borderWidth == 0)
        #expect(old.shadowRadius == 0)
        #expect(old.borderColor == LookFilters.defaultBorderColor)
        let filters = LookFilters(borderWidth: 3, borderColor: .white, shadowRadius: 20)
        let data = try JSONEncoder().encode(filters)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("borderWidth"))
        #expect(!text.contains("shadowOffset"))
        #expect(try JSONDecoder().decode(LookFilters.self, from: data) == filters)
        let wild = LookFilters(borderWidth: 99, shadowRadius: -5, shadowOffset: .nan, shadowOpacity: 3).clamped()
        #expect(wild.borderWidth == 20)
        #expect(wild.shadowRadius == 0)
        #expect(wild.shadowOffset == 12)
        #expect(wild.shadowOpacity == 1)
    }

    @Test("Bán kính mờ nhân theo khung vẽ: 4K gấp đôi 1080")
    func blurScalesWithCanvas() throws {
        var background = Self.region(1, .background)
        background.filters.blurRadius = 10
        var look = Self.look([background, Self.region(2, .slide)])
        look.canvasSize = PixelSize(width: 3840, height: 2160)
        let effects = try #require(Self.layer(1, in: Self.harness(look).program)?.effects)
        #expect(effects.blurRadius == 20)
    }

    @Test("Chỉ đổi thông số bộ lọc: contentID và key giữ nguyên (không hoà tan lại)")
    func filterChangeKeepsContentID() {
        var logo = Self.region(2, .image(ResolverLibrary().photo), Self.logoFrame)
        let before = Self.look([Self.region(1, .background), logo])
        logo.filters = LookFilters(saturation: 0.3, cornerRadius: 0.1)
        let after = Self.look([Self.region(1, .background), logo])
        let first = Self.harness(before).program
        let second = Self.harness(after).program
        #expect(first.layers.map(\.contentID) == second.layers.map(\.contentID))
        #expect(first.layers.map(\.key) == second.layers.map(\.key))
        #expect(first.layers.map(\.effects) != second.layers.map(\.effects))
    }

    @Test("Trang chiếu: tệp sửa tay có làm mờ, lật thì vẫn không mờ, không lật")
    func slideNeverBlurs() throws {
        var slide = Self.region(2, .slide)
        slide.filters = LookFilters(blurRadius: 30, flipHorizontal: true)
        let look = Self.look([Self.region(1, .background), slide])
        let scene = Self.harness(look).program
        #expect(Self.layer(2, in: scene)?.effects == nil)
        #expect(Self.layer(2, in: scene)?.items.isEmpty == false)
    }

    @Test("Cắt và lật ngang: vùng nguồn của mục ảnh; lật là bề rộng âm")
    func cropAndFlipAsSource() throws {
        var logo = Self.region(2, .image(ResolverLibrary().photo), Self.logoFrame)
        logo.filters = LookFilters(crop: EdgeInsets(top: 0.1, right: 0.2, bottom: 0, left: 0.1), flipHorizontal: true)
        let scene = Self.harness(Self.look([Self.region(1, .background), logo])).program
        let item = try #require(Self.layer(2, in: scene)?.items.first)
        guard case .image(let media, _, _) = item else {
            Issue.record("Thiếu mục ảnh")
            return
        }
        let source = try #require(media.source)
        #expect(abs(source.x - 0.8) < 1e-9)
        #expect(abs(source.width + 0.7) < 1e-9)
        #expect(abs(source.y - 0.1) < 1e-9)
        #expect(abs(source.height - 0.9) < 1e-9)
        // Cắt, lật không làm thành effects khi không có bộ lọc khác.
        #expect(Self.layer(2, in: scene)?.effects == nil)
        #expect(SceneResolver.sourceRect(.none) == nil)
    }

    @Test("Cắt mảng màu: thu vùng cắt của lớp, vì màu không có vùng nguồn")
    func cropColorClips() throws {
        var plate = Self.region(2, .color(.black), UnitRect(x: 0, y: 0.5, width: 1, height: 0.5))
        plate.filters.crop = EdgeInsets(top: 0, right: 0.25, bottom: 0, left: 0.25)
        let scene = Self.harness(Self.look([Self.region(1, .background), plate])).program
        let effects = try #require(Self.layer(2, in: scene)?.effects)
        #expect(effects.clip == PixelRect(x: 480, y: 540, width: 960, height: 540))
    }

    // MARK: - Nguồn vào nhiều vùng

    @Test("Hai vùng cùng Nguồn Zoom cạnh nhau, bo góc: hai lớp riêng, mã vùng khác nhau, đưa lên trên chữ")
    func twoInputsSideBySide() throws {
        var left = Self.region(2, .input(.zoomWindow), UnitRect(x: 0.03, y: 0.1, width: 0.45, height: 0.6))
        var right = Self.region(3, .input(.zoomWindow), UnitRect(x: 0.52, y: 0.1, width: 0.45, height: 0.6))
        left.filters.cornerRadius = 0.05
        right.filters.cornerRadius = 0.05
        let look = Self.look([Self.region(1, .background), left, right, Self.region(4, .slide)])
        let scene = Self.harness(look, pinZoom: true).program
        // Vùng nguồn đặt dưới vùng chữ vẫn ra trên chữ (T1.25), giữ thứ tự giữa hai vùng.
        #expect(scene.layers.map(\.key) == [1, 4, 2, 3].map(fixedID))
        #expect(scene.layers.map(\.kind) == [.background, .slide, .zoom, .zoom])
        let first = try #require(Self.layer(2, in: scene))
        let second = try #require(Self.layer(3, in: scene))
        #expect(first.contentID != second.contentID)
        #expect(first.contentID == SceneResolver.contentID(SceneResolver.inputContentID(.zoomWindow), in: look))
        #expect(first.items == [.input(Self.zoom, frame: left.frame.pixelRect(in: Self.canvas), fit: .fill)])
        #expect(second.items == [.input(Self.zoom, frame: right.frame.pixelRect(in: Self.canvas), fit: .fill)])
        #expect(first.effects?.cornerRadius ?? 0 > 0)
    }

    @Test("Nguồn chưa bật: bỏ lớp nguồn, nền theo trang vẫn vẽ")
    func inputOffDropsLayers() {
        let look = Self.look([
            Self.region(1, .background),
            Self.region(2, .input(.zoomWindow), UnitRect(x: 0, y: 0, width: 0.5, height: 1)),
            Self.region(3, .input(.zoomWindow), UnitRect(x: 0.5, y: 0, width: 0.5, height: 1)),
        ])
        let scene = Self.harness(look).program
        #expect(scene.layers.map(\.key) == [fixedID(1)])
    }

    @Test("Nguồn phủ kín, đặc, nằm trên nền: không vẽ nền trang bên dưới; Zoom trên chữ, dưới mảng màu của bố cục")
    func fullInputSkipsBackground() {
        let look = Self.look([
            Self.region(1, .background), Self.region(2, .input(.zoomWindow)), Self.region(3, .slide),
            Self.region(4, .color(.black), UnitRect(x: 0, y: 0.8, width: 1, height: 0.2)),
        ])
        let scene = Self.harness(look, pinZoom: true).program
        #expect(scene.layers.map(\.key) == [3, 2, 4].map(fixedID))
    }

    @Test("P7: nguồn phủ kín nhưng bật Khoá màu: vẫn vẽ nền trang bên dưới")
    func keyedInputKeepsBackground() {
        let look = Self.look([
            Self.region(1, .background), Self.region(2, .input(.zoomWindow)), Self.region(3, .slide),
        ])
        let harness = Self.harness(look)
        harness.library.provider.keyedInputs = [.zoomWindow]
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.program.layers.map(\.kind) == [.background, .slide, .zoom])
    }

    @Test("Bố cục không có vùng cho nguồn: nguồn ghim không bị nền trang che, kể cả sau khi tắt trang chiếu")
    func inputWithoutRegionStaysVisible() throws {
        let look = Self.look([
            Self.region(1, .background), Self.region(2, .slide),
            Self.region(3, .color(.black), UnitRect(x: 0, y: 0.8, width: 1, height: 0.2)),
        ])
        let harness = Self.harness(look, pinZoom: true)
        let isInput: (RenderLayer) -> Bool = { layer in
            layer.items.contains { if case .input = $0 { return true } else { return false } }
        }
        // Phủ kín khung vẽ: không vẽ nền trang; nguồn ngay trên chữ, dưới mảng màu của bố cục (T1.25).
        #expect(harness.program.layers.map(\.kind) == [.slide, .zoom, .overlay])
        #expect(harness.program.layers.dropFirst().first.map(isInput) == true)
        #expect(!harness.program.layers.contains { $0.key == fixedID(1) })
        harness.controller.send(.clearLayer(.slide))
        let cleared = harness.program
        #expect(cleared.layers.first.map(isInput) == true)
        #expect(!cleared.layers.contains { $0.key == fixedID(1) })
    }

    @Test("Mọi vùng của nguồn đang ẩn: như không ghim, nền theo trang")
    func hiddenInputRegions() {
        var left = Self.region(2, .input(.zoomWindow), UnitRect(x: 0, y: 0, width: 0.5, height: 1))
        var right = Self.region(3, .input(.zoomWindow), UnitRect(x: 0.5, y: 0, width: 0.5, height: 1))
        left.visible = false
        right.visible = false
        let look = Self.look([Self.region(1, .background), left, right, Self.region(4, .slide)])
        let scene = Self.harness(look, pinZoom: true).program
        #expect(scene.layers.map(\.key) == [fixedID(1), fixedID(4)])
    }

    // MARK: - Lớp phủ

    @Test("Vùng lớp phủ: media ghim ở Lớp phủ nằm đúng vùng và thứ tự của vùng")
    func foregroundRegionPlacesOverlay() throws {
        let library = ResolverLibrary()
        let frame = UnitRect(x: 0.6, y: 0.6, width: 0.35, height: 0.35)
        let look = Self.look([
            Self.region(1, .background), Self.region(2, .foreground, frame), Self.region(3, .slide),
        ])
        let harness = Self.harness(look)
        #expect(harness.controller.send(.setLayerMedia(.overlay, library.photo)) == .applied)
        let scene = harness.program
        #expect(scene.layers.map(\.kind) == [.background, .overlay, .slide])
        let overlay = try #require(Self.layer(2, in: scene))
        #expect(overlay.items.map(\.frame) == [frame.pixelRect(in: Self.canvas)])
    }

    @Test("Bố cục nhiều lớp không có vùng lớp phủ: lớp phủ phủ kín khung, trên mọi lớp vùng, không mang mã")
    func overlayWithoutRegion() throws {
        let library = ResolverLibrary()
        let look = Self.look([Self.region(1, .background), Self.region(2, .color(.black)), Self.region(3, .slide)])
        let harness = Self.harness(look)
        harness.controller.send(.setLayerMedia(.overlay, library.photo))
        let overlay = try #require(harness.program.layers.last)
        #expect(overlay.kind == .overlay)
        #expect(overlay.key == nil)
        #expect(overlay.items.map(\.frame) == [PixelRect(size: Self.canvas)])
    }

    @Test("Lớp Clip: ngay trên lớp chữ, dưới lớp phủ phủ kín; nền đen rồi media, phủ kín khung")
    func clipAboveSlideBelowOverlay() throws {
        let library = ResolverLibrary()
        let look = Self.look([Self.region(1, .background), Self.region(2, .color(.black)), Self.region(3, .slide)])
        let harness = Self.harness(look)
        #expect(harness.controller.send(.setLayerMedia(.clip, library.photo)) == .applied)
        harness.controller.send(.setLayerMedia(.overlay, library.photo))
        let scene = harness.program
        #expect(scene.layers.map(\.kind) == [.background, .overlay, .slide, .clip, .overlay])
        let clip = try #require(scene.layers.first { $0.kind == .clip })
        let full = PixelRect(size: Self.canvas)
        #expect(clip.items.map(\.frame) == [full, full])
        #expect(clip.items.first == .color(.black, frame: full))
    }

    @Test("Vùng Clip nhân bản: hai lớp Clip theo vùng, cùng nội dung (một lần giải mã), mã vùng riêng, không nền đen")
    func clipRegionsDuplicate() throws {
        let library = ResolverLibrary()
        let small = UnitRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        var look = Self.look([
            Self.region(1, .background), Self.region(2, .slide), Self.region(3, .clip), Self.region(4, .clip, small),
            Self.region(5, .foreground),
        ])
        look.regions[2].filters.brightness = -0.45
        #expect(SceneResolver.usesLayers(look))
        let harness = Self.harness(look)
        harness.controller.send(.setLayerMedia(.clip, library.photo))
        let scene = harness.program
        let big = try #require(Self.layer(3, in: scene))
        let copy = try #require(Self.layer(4, in: scene))
        #expect(big.kind == .clip && copy.kind == .clip)
        #expect(big.contentID == copy.contentID)
        #expect(copy.items.map(\.frame) == [small.pixelRect(in: Self.canvas)])
        #expect(scene.layers.filter { $0.kind == .clip }.count == 2)
        #expect(scene.layers.map(\.key) == [1, 2, 3, 4].map(fixedID))
    }

    @Test("Vùng Clip đang ẩn: clip không hiện, không về phủ kín khung")
    func hiddenClipRegion() {
        let library = ResolverLibrary()
        var clip = Self.region(3, .clip)
        clip.visible = false
        let look = Self.look([
            Self.region(1, .background), Self.region(2, .slide), clip, Self.region(4, .color(.black)),
        ])
        let harness = Self.harness(look)
        harness.controller.send(.setLayerMedia(.clip, library.photo))
        #expect(!harness.program.layers.contains { $0.kind == .clip })
    }

    @Test("Thêm vùng Clip: ngay trên trang chiếu, dưới lớp phủ; chỉ một lần; nhân bản được")
    func addClipRegion() throws {
        var look = Self.look([Self.region(1, .background), Self.region(2, .slide), Self.region(3, .foreground)])
        let added = look.addRegion(.clip)
        let id = try #require(added)
        #expect(look.regions.map(\.component) == [.background, .slide, .clip, .foreground])
        let second = look.addRegion(.clip)
        #expect(second == nil)
        let copy = look.duplicateRegion(id)
        #expect(copy != nil)
        let data = try JSONEncoder().encode(look)
        #expect(try JSONDecoder().decode(OutputLook.self, from: data) == look)
    }

    // MARK: - Phụ đề

    @Test("Phụ đề trong bố cục nhiều lớp: mang mã vùng; độ mờ của vùng thành effects, vùng là dải phụ đề")
    func captionsStyled() throws {
        var captions = Self.region(4, .captions, OutputLook.defaultCaptionFrame)
        captions.opacity = 0.9
        let look = Self.look([Self.region(1, .background), Self.region(2, .color(.black)), captions])
        let harness = Self.harness(look)
        harness.controller.send(.setCaptionsRunning(true))
        harness.controller.send(.setCaptionsVisible(.program, true))
        harness.controller.send(.updateCaptions(CaptionFrameSnapshot(lines: ["vi": ["A-men"]])))
        let layer = try #require(harness.program.layers.last)
        #expect(layer.kind == .message)
        #expect(layer.key == fixedID(4))
        #expect(layer.effects?.opacity == 0.9)
        #expect(layer.effects?.clip == SceneResolver.bounds(of: layer.items))
    }
}

/// Hợp đồng `RenderScene` cộng thêm của TB.3: trường mới bỏ khỏi JSON khi `nil`.
@Suite("RenderScene: key, effects, vùng nguồn")
struct RenderLayerContractTests {
    static func json(_ value: some Encodable) throws -> String {
        String(decoding: try ShowCommand.makeEncoder().encode(value), as: UTF8.self)
    }

    @Test("Lớp không mã, không lọc; media, nguồn vào không vùng nguồn: JSON như trước TB.3")
    func unchangedJSON() throws {
        let layer = RenderLayer(
            kind: .overlay, contentID: fixedID(1), items: [.image(MediaRef(id: "a"), frame: .zero, fit: .fit)])
        let text = try Self.json(layer)
        #expect(!text.contains("key"))
        #expect(!text.contains("effects"))
        #expect(!text.contains("source"))
        #expect(try !Self.json(InputRef(id: .zoomWindow)).contains("source"))
    }

    @Test("Mã khe, bộ lọc, vùng nguồn lật khứ hồi qua JSON")
    func roundTrip() throws {
        let flipped = UnitRect(x: 0.8, y: 0.1, width: -0.7, height: 0.9)
        let effects = LayerEffects(
            opacity: 0.8, colorAdjust: ColorAdjust(saturation: 0), blurRadius: 12, cornerRadius: 24,
            clip: PixelRect(x: 10, y: 20, width: 300, height: 200))
        let layer = RenderLayer(
            kind: .overlay, contentID: fixedID(2),
            items: [
                .image(MediaRef(id: "a", source: flipped), frame: .zero, fit: .fit),
                .input(InputRef(id: .zoomWindow, source: flipped), frame: .zero, fit: .fill),
            ],
            key: fixedID(3), effects: effects)
        let data = try ShowCommand.makeEncoder().encode(layer)
        #expect(try JSONDecoder().decode(RenderLayer.self, from: data) == layer)
        let old = #"{"contentID":"00000000-0000-4000-8000-000000000002","items":[],"kind":"slide"}"#
        let decoded = try JSONDecoder().decode(RenderLayer.self, from: Data(old.utf8))
        #expect(decoded.key == nil && decoded.effects == nil)
    }
}
