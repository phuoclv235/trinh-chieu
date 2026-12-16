import Foundation
import Testing

@testable import CoreModel

/// Vùng xem chính của đầu ra (TB.4): phần khuất phía dưới màn LED, vị trí vùng, bộ dựng cảnh, trình soạn, mã hoá.
@MainActor @Suite("Vùng xem chính")
struct ViewingAreaTests {
    static let canvases = [
        PixelSize(width: 1920, height: 1080), PixelSize(width: 3840, height: 2160),
        PixelSize(width: 3840, height: 1152),
    ]
    static let led = PixelSize(width: 3840, height: 2160)
    /// Sai số cho phép khi so khung (toạ độ chữ làm tròn 1/1000 điểm ảnh).
    static let tolerance = 0.01

    static func contains(_ outer: PixelRect, _ inner: PixelRect) -> Bool {
        let t = tolerance
        return inner.x >= outer.x - t && inner.y >= outer.y - t
            && inner.x + inner.width <= outer.x + outer.width + t
            && inner.y + inner.height <= outer.y + outer.height + t
    }

    // MARK: - ViewingArea

    @Test("Kẹp giá trị lạ: không phải số thành 0, âm thành 0, quá 0,5 thành 0,5")
    func clamping() {
        #expect(ViewingArea(bottomInset: .nan).bottomInset == 0)
        #expect(ViewingArea(bottomInset: .infinity).bottomInset == 0)
        #expect(ViewingArea(bottomInset: -0.2).bottomInset == 0)
        #expect(ViewingArea(bottomInset: 0.7).bottomInset == 0.5)
        var area = ViewingArea.hallLED
        area.bottomInset = 3
        #expect(area.bottomInset == 0.5)
    }

    @Test("Khung vùng xem chính: LED 4K còn 3840 × 1800, Full HD còn 1920 × 900; khung nhỏ tối thiểu 16 điểm ảnh")
    func rect() {
        #expect(ViewingArea.hallLED.rect(in: Self.led) == PixelRect(x: 0, y: 0, width: 3840, height: 1800))
        #expect(ViewingArea.hallLED.rect(in: .fullHD) == PixelRect(x: 0, y: 0, width: 1920, height: 900))
        #expect(ViewingArea.full.rect(in: Self.led) == PixelRect(size: Self.led))
        let tiny = PixelSize(width: 16, height: 16)
        #expect(ViewingArea(bottomInset: 0.5).rect(in: tiny).height == 16)
    }

    @Test("Đọc cài đặt hỏng không ném lỗi")
    func decodingIsLenient() throws {
        let decoder = JSONDecoder()
        let big = try decoder.decode(ViewingArea.self, from: Data(#"{"bottomInset": 9}"#.utf8))
        #expect(big.bottomInset == 0.5)
        let text = try decoder.decode(ViewingArea.self, from: Data(#"{"bottomInset": "nửa mét"}"#.utf8))
        #expect(text.bottomInset == 0)
        let empty = try decoder.decode(ViewingArea.self, from: Data("{}".utf8))
        #expect(empty == .full)
    }

    // MARK: - Vị trí vùng

    @Test("Không phần khuất, hoặc cảnh dùng cả phần khuất: vị trí y hệt trước TB.4")
    func identityWithoutBlindZone() {
        for canvas in Self.canvases {
            for look in OutputLook.builtIns(canvas: canvas) {
                var blind = look
                blind.usesBlindZone = true
                for region in look.regions {
                    let old = region.frame.pixelRect(in: canvas)
                    #expect(look.placement(of: region, area: .full) == RegionPlacement(old))
                    #expect(blind.placement(of: region, area: .hallLED) == RegionPlacement(old))
                }
                #expect(look.captionFrame(area: .full) == look.captionFrame(canvas: canvas))
                let input = look.inputPlacement(for: .zoomWindow, area: .full).frame
                #expect(input == look.inputFrame(for: .zoomWindow, canvas: canvas))
                for component in [LookComponent.clip, .foreground, .background] {
                    let implicit = look.implicitPlacement(for: component, area: .full)
                    #expect(implicit == RegionPlacement(PixelRect(size: canvas)))
                }
            }
        }
    }

    @Test("Bất biến: vùng không tràn nằm trọn vùng xem chính; vùng tràn chạm đáy kéo tới đáy khung vẽ")
    func randomLooksStayInViewingArea() {
        var random = FuzzRandom(seed: 2026_12_09)
        let components: [LookComponent] = [
            .background, .slide, .captions, .input(.zoomWindow), .foreground, .clip, .image("aaaaaaaaaaaa"),
            .color(.black),
        ]
        var looks = Self.canvases.flatMap { OutputLook.builtIns(canvas: $0) }
        for index in 0..<200 {
            let canvas = Self.canvases[index % Self.canvases.count]
            let regions = (0..<Int.random(in: 1...8, using: &random)).map { _ in
                let width = Double.random(in: 0.02...1, using: &random)
                let height = Double.random(in: 0.02...1, using: &random)
                // Một phần ba vùng chạm đáy, để kiểm vùng tràn.
                let touches = Int.random(in: 0..<3, using: &random) == 0
                let y = touches ? 1 - height : Double.random(in: 0...(1 - height), using: &random)
                let frame = UnitRect(
                    x: Double.random(in: 0...(1 - width), using: &random), y: y, width: width, height: height)
                let bleed: Bool? = [nil, true, false][Int.random(in: 0..<3, using: &random)]
                let component = components[Int.random(in: 0..<components.count, using: &random)]
                return LookRegion(component: component, frame: frame, bleed: bleed)
            }
            looks.append(OutputLook(name: "Ngẫu nhiên \(index)", canvasSize: canvas, regions: regions))
        }
        for look in looks {
            for area in [ViewingArea.hallLED, ViewingArea(bottomInset: 0.3)] {
                let view = area.rect(in: look.canvasSize)
                for region in look.regions {
                    let placement = look.placement(of: region, area: area)
                    #expect(Self.contains(view, placement.safeFrame))
                    let touches = region.frame.y + region.frame.height >= 0.999
                    if region.bleeds && touches {
                        #expect(abs(placement.frame.y + placement.frame.height - look.canvasSize.height) < 1e-6)
                        #expect(placement.frame.y == placement.safeFrame.y)
                    } else {
                        #expect(placement.frame == placement.safeFrame)
                    }
                }
                #expect(Self.contains(view, look.captionFrame(area: area)))
            }
        }
    }

    @Test("Mặc định tràn: chỉ nền; chữ, phụ đề, Clip, Lớp phủ không bao giờ tràn")
    func bleedDefaults() {
        #expect(LookRegion(component: .background).bleeds)
        #expect(!LookRegion(component: .background, bleed: false).bleeds)
        #expect(!LookRegion(component: .color(.black)).bleeds)
        #expect(LookRegion(component: .color(.black), bleed: true).bleeds)
        for component in [LookComponent.slide, .captions, .clip, .foreground] {
            #expect(!LookRegion(component: component, bleed: true).bleeds)
        }
    }

    @Test("Phụ đề dải dưới mặc định nằm trên phần khuất: đáy cách đáy vùng xem chính 5%")
    func defaultCaptionsAboveBlindZone() {
        let look = OutputLook(name: "Chỉ nền", canvasSize: Self.led, regions: [LookRegion(component: .background)])
        let frame = look.captionFrame(area: .hallLED)
        #expect(abs(frame.y + frame.height - 1800 * 0.95) < 1e-6)
    }

    // MARK: - Bộ dựng cảnh

    /// Bài hát đang chiếu ở cảnh `look`, Nguồn Zoom ghim, phụ đề dải dưới bật, trên khung vẽ LED.
    static func harness(look: OutputLook, area: ViewingArea, pinsInput: Bool = true) -> ResolverHarness {
        let harness = ResolverHarness()
        let provider = harness.library.provider
        provider.outputCanvases[.program] = led
        provider.viewingAreas[.program] = area
        provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow)
        if !look.builtIn {
            provider.looks[look.id] = look
        }
        harness.controller.send(.setLook(.program, lookID: look.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        if pinsInput {
            harness.controller.send(.setInputLive(.zoomWindow, true))
        }
        harness.controller.send(.setCaptionsRunning(true))
        harness.controller.send(.setCaptionsVisible(.program, true))
        harness.controller.send(.updateCaptions(SceneResolverCaptionTests.frame))
        return harness
    }

    @Test("Cảnh dùng cả phần khuất trên LED có phần khuất dựng ra y hệt đầu ra không phần khuất")
    func blindZoneLookUnchanged() {
        var look = OutputLook.BuiltIn.fullScreen.look(canvas: Self.led)
        look.id = fixedID(730)
        look.builtIn = false
        look.usesBlindZone = true
        let harness = Self.harness(look: look, area: .hallLED)
        let state = harness.controller.state
        let provider = harness.library.provider
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let hidden = SceneResolver().resolve(state: state, provider: provider, now: now)
        provider.viewingAreas[.program] = .full
        let plain = SceneResolver().resolve(state: state, provider: provider, now: now)
        #expect(hidden == plain)
    }

    @Test("Mọi cảnh dựng sẵn trên LED: nền chạm đáy, mọi mục khác nằm trọn vùng xem chính")
    func builtInsOnLED() throws {
        let view = ViewingArea.hallLED.rect(in: Self.led)
        for builtIn in OutputLook.BuiltIn.allCases {
            let look = builtIn.look(canvas: Self.led)
            for pinsInput in [true, false] {
                let harness = Self.harness(look: look, area: .hallLED, pinsInput: pinsInput)
                let program = harness.program
                #expect(program.layers.contains { $0.kind == .message }, "\(builtIn.rawValue): thiếu phụ đề")
                if look.region(for: .slide) != nil {
                    // "Chỉ nền" không có vùng trang.
                    try checkSlide(look: look, program: program, pinsInput: pinsInput)
                }
                for layer in program.layers where layer.kind != .slide {
                    for item in layer.items {
                        if case .color = item, layer.kind == .message {
                            // Dải phụ đề chạy suốt bề rộng khung vẽ, nhưng vẫn trên phần khuất.
                            #expect(item.frame.y + item.frame.height <= view.height + Self.tolerance)
                            continue
                        }
                        let isPageBackground: Bool
                        if case .input = item {
                            isPageBackground = false
                        } else {
                            isPageBackground = layer.kind == .background
                        }
                        if isPageBackground {
                            #expect(item.frame.y + item.frame.height == Self.led.height, "\(builtIn.rawValue): nền")
                        } else {
                            #expect(Self.contains(view, item.frame), "\(builtIn.rawValue): \(layer.kind) \(item.frame)")
                        }
                    }
                }
            }
        }
    }

    /// Lớp chữ: trang của mẫu (khung vẽ mẫu) được co vào khung an toàn của vùng trang chiếu, nằm trọn vùng xem chính.
    /// Không so từng mục với vùng xem chính vì mẫu thử có ô chữ tràn khỏi khung vẽ mẫu; thay vào đó so mỗi mục với cùng
    /// mục ở đầu ra không phần khuất, đổi qua phép co của vùng.
    func checkSlide(look: OutputLook, program: RenderScene, pinsInput: Bool) throws {
        let region = try #require(look.region(for: .slide))
        let theme = ResolverLibrary().theme.canvasSize
        let view = ViewingArea.hallLED.rect(in: Self.led)
        if region.textLayout == .band {
            // "Chữ dàn theo vùng" (TV.2) dàn chữ lại theo vùng, không co trang của mẫu: chỉ cần mọi mục nằm trọn vùng xem chính.
            for item in program.layers.filter({ $0.kind == .slide }).flatMap(\.items) {
                #expect(Self.contains(view, item.frame), "\(look.name): dải chữ \(item.frame)")
            }
            return
        }
        let led = look.placement(of: region, area: .hallLED).safeFrame
        let ledTransform = RegionTransform(content: theme, region: led, fit: region.fit)
        let placed = PixelRect(
            x: ledTransform.offset.x, y: ledTransform.offset.y, width: theme.width * ledTransform.scale,
            height: theme.height * ledTransform.scale)
        #expect(Self.contains(view, placed), "\(look.name): trang \(placed)")
        let full = look.placement(of: region, area: .full).frame
        let fullTransform = RegionTransform(content: theme, region: full, fit: region.fit)
        let plain = Self.harness(look: look, area: .full, pinsInput: pinsInput).program
        let ledItems = try #require(program.layers.first { $0.kind == .slide }).items
        let plainItems = try #require(plain.layers.first { $0.kind == .slide }).items
        #expect(ledItems.count == plainItems.count)
        for (ledItem, plainItem) in zip(ledItems, plainItems) {
            let source = plainItem.frame
            let scale = ledTransform.scale / fullTransform.scale
            let expected = PixelRect(
                x: (source.x - fullTransform.offset.x) * scale + ledTransform.offset.x,
                y: (source.y - fullTransform.offset.y) * scale + ledTransform.offset.y,
                width: source.width * scale, height: source.height * scale)
            let frame = ledItem.frame
            let close =
                abs(frame.x - expected.x) < Self.tolerance && abs(frame.y - expected.y) < Self.tolerance
                && abs(frame.width - expected.width) < Self.tolerance
                && abs(frame.height - expected.height) < Self.tolerance
            #expect(close, "\(look.name): \(frame) khác \(expected)")
        }
    }

    @Test("Clip không có vùng: nền đen kín khung, clip trọn vùng xem chính; lớp phủ cũng trong vùng xem chính")
    func implicitClipAndOverlay() throws {
        let look = OutputLook.BuiltIn.fullScreen.look(canvas: Self.led)
        let harness = Self.harness(look: look, area: .hallLED, pinsInput: false)
        harness.controller.send(.setLayerMedia(.clip, harness.library.photo))
        harness.controller.send(.setLayerMedia(.overlay, harness.library.photo))
        let clip = try #require(harness.layer(.clip))
        #expect(clip.items.count == 2)
        #expect(clip.items[0].frame == PixelRect(size: Self.led))
        #expect(clip.items[1].frame == PixelRect(x: 0, y: 0, width: 3840, height: 1800))
        let overlay = try #require(harness.layer(.overlay))
        #expect(overlay.items.map(\.frame) == [PixelRect(x: 0, y: 0, width: 3840, height: 1800)])
    }

    @Test("Cửa sổ phát không phần khuất: dựng riêng, phủ kín khung như trước")
    func broadcastKeepsFullCanvas() {
        let look = OutputLook.BuiltIn.fullScreen.look(canvas: Self.led)
        let harness = Self.harness(look: look, area: .hallLED, pinsInput: false)
        harness.library.provider.outputCanvases[.broadcast] = Self.led
        harness.controller.send(.setLook(.broadcast, lookID: look.id))
        let publication = harness.sink.outputs.last
        #expect(publication?.broadcast != publication?.program)
        let broadcastSlide = publication?.broadcast.layers.first { $0.kind == .slide }
        let programSlide = publication?.program.layers.first { $0.kind == .slide }
        #expect(broadcastSlide != nil && broadcastSlide != programSlide)
    }

    @Test("Mảng màu dải dưới bật tràn: kéo tới đáy khung; tắt tràn: nằm trên phần khuất")
    func colorBandBleed() throws {
        let band = UnitRect(x: 0, y: 0.8, width: 1, height: 0.2)
        for bleed in [true, false] {
            let look = OutputLook(
                id: fixedID(731), name: "Dải dưới", canvasSize: Self.led,
                regions: [
                    LookRegion(component: .background),
                    LookRegion(component: .color(.black), frame: band, bleed: bleed),
                    LookRegion(component: .slide),
                ])
            let harness = Self.harness(look: look, area: .hallLED, pinsInput: false)
            let layer = try #require(harness.program.layers.first { $0.key == look.regions[1].id })
            let frame = try #require(layer.items.first?.frame)
            #expect(abs(frame.y - 1440) < 1e-6)
            #expect(abs(frame.y + frame.height - (bleed ? 2160 : 1800)) < 1e-6)
        }
    }

    // MARK: - Trình soạn

    @Test("Trình soạn: hút vào mép vùng an toàn của vùng xem chính, đặt khung theo vùng xem chính")
    func editorUsesViewingArea() throws {
        let region = LookRegion(component: .color(.black), frame: UnitRect(x: 0.25, y: 0.5, width: 0.1, height: 0.1))
        var look = OutputLook(name: "Soạn", canvasSize: Self.led, regions: [region])
        #expect(look.editingCanvas(area: .hallLED) == PixelSize(width: 3840, height: 1800))
        #expect(look.editingCanvas(area: .full) == Self.led)
        // Mép dưới ở 1740: gần mép vùng an toàn 1746 (3% trên đáy vùng xem chính 1800).
        let rect = PixelRect(x: 1000, y: 1540, width: 400, height: 200)
        let snapped = LookEditing.snapMove(rect, in: look, moving: region.id, area: .hallLED).rect
        #expect(abs(snapped.y + snapped.height - 1746) < 1e-6)
        look.setPixelFrame(PixelRect(x: 0, y: 900, width: 3840, height: 900), of: region.id, area: .hallLED)
        #expect(look.regions[0].frame == UnitRect(x: 0, y: 0.5, width: 1, height: 0.5))
        look.align(region.id, to: .bottom, area: .hallLED)
        let aligned = try #require(look.pixelFrame(of: region.id, area: .hallLED))
        #expect(abs(aligned.y - (1746 - 900)) < 1e-6)
    }

    // MARK: - Mã hoá

    @Test("Tệp cũ đọc rồi ghi lại không đổi byte; khoá mặc định không ghi; khứ hồi giữ nguyên")
    func coding() throws {
        let old = OutputLook.BuiltIn.sourceLeft.look(canvas: Self.led)
        var stored = old
        stored.builtIn = false
        let data = try DocumentCoding.makeEncoder().encode(stored)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("bleed"))
        #expect(!text.contains("usesBlindZone"))
        let decoded = try DocumentCoding.makeDecoder().decode(OutputLook.self, from: data)
        #expect(decoded == stored)
        #expect(try DocumentCoding.makeEncoder().encode(decoded) == data)

        var changed = stored
        changed.usesBlindZone = true
        changed.regions[0].bleed = false
        changed.regions[1].bleed = true
        changed.regions[2].bleed = false
        let changedData = try DocumentCoding.makeEncoder().encode(changed)
        let changedText = String(decoding: changedData, as: UTF8.self)
        #expect(changedText.contains("\"usesBlindZone\" : true"))
        let back = try DocumentCoding.makeDecoder().decode(OutputLook.self, from: changedData)
        #expect(back.usesBlindZone)
        #expect(back.regions[0].bleed == false)
        #expect(back.regions[1].bleed == true)
        // Bằng mặc định của thành phần thì không ghi: đọc lại thành `nil`, hiệu lực như nhau.
        #expect(back.regions[2].bleed == nil)
        #expect(back.regions[2].bleeds == changed.regions[2].bleeds)
    }

    // MARK: - Quét mã

    @Test("Bộ dựng cảnh không tự tính vị trí vùng: mọi chỗ đi qua placement")
    func resolverUsesPlacement() throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/CoreModel/Show")
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("SceneResolver") && $0.hasSuffix(".swift") }
        #expect(names.count >= 3)
        for name in names {
            let source = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
            #expect(!source.contains("pixelRect(in: look.canvasSize)"), "\(name)")
            #expect(!source.contains("pixelRect(in: canvas)"), "\(name)")
            #expect(!source.contains("captionFrame(canvas:"), "\(name)")
            #expect(!source.contains("inputFrame(for:"), "\(name)")
        }
    }
}
