import Foundation
import Testing

@testable import CoreModel

/// Cảnh "camera + lời" (TV.2): vùng camera luôn bật, hình gửi Zoom giữ camera, "Chữ dàn theo vùng".
@MainActor @Suite("SceneResolver: camera theo vùng và chữ dàn theo vùng")
struct SceneResolverCameraTests {
    static let cameraA = InputRef(id: InputSourceID("camera-a"))
    static let cameraB = InputRef(id: InputSourceID("camera-b"))
    static let lowerThird = OutputLook.BuiltIn.cameraLowerThird.id
    static let cameraOnly = OutputLook.BuiltIn.cameraOnly.id

    /// Máy có Camera chính là `camera-a` (provider thật đổi bí danh ra mã thật qua `InputSourceList.inputRef`).
    static func harness(camera: InputRef? = cameraA) -> ResolverHarness {
        let harness = ResolverHarness()
        harness.library.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow)
        if let camera {
            harness.library.provider.inputs[.mainCamera] = camera
            harness.library.provider.inputs[camera.id] = camera
        }
        return harness
    }

    static func broadcast(_ harness: ResolverHarness) -> RenderScene {
        harness.sink.outputs.last!.broadcast
    }

    static func inputs(_ scene: RenderScene) -> [InputSourceID] {
        InputDemand.inputs(in: scene)
    }

    // MARK: - Camera theo vùng

    @Test("LED ghim Nguồn Zoom, hình gửi đi Camera chữ dải dưới: gửi đi có camera, chữ trên camera, không có Zoom")
    func broadcastKeepsCameraDropsZoom() throws {
        let harness = Self.harness()
        harness.controller.send(.setLook(.broadcast, lookID: Self.lowerThird))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(Self.inputs(harness.program) == [.zoomWindow])
        let sent = Self.broadcast(harness)
        #expect(Self.inputs(sent) == [Self.cameraA.id])
        // Camera phủ kín, đục: không vẽ nền trang; dải chữ nằm trên camera.
        #expect(sent.layers.map(\.kind) == [.zoom, .slide])
        let slide = try #require(sent.layers.last)
        let canvas = sent.canvasSize
        for case .text(_, let frame) in slide.items {
            #expect(frame.y >= canvas.height * 0.68 && frame.y + frame.height <= canvas.height * 0.95 + 0.5)
        }
        // Camera vẫn được tính là "đang cần" để phần Mac bật nó.
        let demand = InputDemand.required(
            program: harness.program, broadcast: sent, preview: nil)
        #expect(demand.active.contains(Self.cameraA.id))
    }

    @Test("Camera kín LED không bật phông Zoom: chữ dải dưới giữ rõ")
    func cameraIsNotZoomBackdrop() throws {
        let harness = Self.harness()
        harness.controller.send(.setLook(.program, lookID: Self.lowerThird))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let program = harness.program
        #expect(Self.inputs(program) == [Self.cameraA.id])
        #expect(program.layers.allSatisfy { $0.effects == nil })
    }

    @Test("Có camera, chưa lên trang: chỉ camera, không hộp nền")
    func cameraWithoutSlide() {
        let harness = Self.harness()
        harness.controller.send(.setLook(.broadcast, lookID: Self.lowerThird))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.clearLayer(.slide))
        let sent = Self.broadcast(harness)
        #expect(!sent.layers.contains { $0.kind == .slide })
        #expect(Self.inputs(sent) == [Self.cameraA.id])
    }

    @Test("Máy không có camera: bỏ vùng camera, nền trang lộ ra, dải chữ vẫn có")
    func noCameraShowsBackground() {
        let harness = Self.harness(camera: nil)
        harness.controller.send(.setLook(.broadcast, lookID: Self.lowerThird))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let sent = Self.broadcast(harness)
        #expect(sent.layers.map(\.kind) == [.background, .slide])
        #expect(Self.inputs(sent).isEmpty)
    }

    @Test("Camera vừa ghim vừa có vùng: chỉ một mục camera, theo vùng")
    func pinnedAndRegionDrawnOnce() {
        let harness = Self.harness()
        harness.controller.send(.setLook(.program, lookID: Self.cameraOnly))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(Self.cameraA.id, true))
        #expect(Self.inputs(harness.program) == [Self.cameraA.id])
    }

    @Test("Đổi Camera chính sang camera khác: contentID của lớp camera đổi; đổi trang thì giữ")
    func mainCameraSwitchChangesContentID() throws {
        let harness = Self.harness()
        harness.controller.send(.setLook(.program, lookID: Self.lowerThird))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let first = try #require(harness.layer(.zoom)?.contentID)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 1))
        #expect(harness.layer(.zoom)?.contentID == first)
        harness.library.provider.inputs[.mainCamera] = Self.cameraB
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let second = try #require(harness.layer(.zoom)?.contentID)
        #expect(second != first)
        #expect(Self.inputs(harness.program) == [Self.cameraB.id])
    }

    @Test("Bố cục nhiều lớp: vùng camera dưới chữ không bị đưa lên trên chữ; Nguồn Zoom ghim thì vẫn lên")
    func layeredCameraStaysBelowText() {
        let look = OutputLook(
            id: fixedID(960), name: "Camera góc", canvasSize: .fullHD,
            regions: [
                LookRegion(id: fixedID(1), component: .background),
                LookRegion(
                    id: fixedID(2), component: .input(.mainCamera),
                    frame: UnitRect(x: 0.7, y: 0.05, width: 0.25, height: 0.25)),
                LookRegion(id: fixedID(3), component: .slide),
                LookRegion(
                    id: fixedID(4), component: .color(.black), frame: UnitRect(x: 0, y: 0.9, width: 1, height: 0.1)),
            ])
        #expect(SceneResolver.usesLayers(look))
        let harness = Self.harness()
        harness.library.provider.looks = [look.id: look]
        harness.controller.send(.setLook(.program, lookID: look.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.program.layers.map(\.key) == [1, 2, 3, 4].map(fixedID))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        // Nguồn Zoom ghim không có vùng: phủ kín, nên nền trang không vẽ (như trước TV.2); camera vẫn dưới chữ.
        let kinds = harness.program.layers.map(\.kind)
        #expect(kinds == [.zoom, .slide, .zoom, .overlay])
        #expect(Self.inputs(harness.program) == [Self.cameraA.id, .zoomWindow])
    }

    @Test("Cảnh khi bật Zoom: bật rồi tắt Zoom không làm mất camera của hình gửi đi")
    func zoomLookKeepsBroadcastCamera() {
        let harness = Self.harness()
        var settings = ShowSettings()
        settings.zoomLookID = OutputLook.BuiltIn.sourceLeft.id
        harness.controller.updateSettings(settings)
        harness.controller.send(.setLook(.broadcast, lookID: Self.lowerThird))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(Self.inputs(Self.broadcast(harness)) == [Self.cameraA.id])
        harness.controller.send(.setInputLive(.zoomWindow, false))
        #expect(Self.inputs(Self.broadcast(harness)) == [Self.cameraA.id])
        #expect(Self.inputs(harness.program).isEmpty)
    }

    // MARK: - Chữ dàn theo vùng

    static let band = PixelRect(x: 96, y: 734, width: 1728, height: 292)

    func bandItems(_ elements: [Element]) -> [RenderItem] {
        let harness = ResolverHarness()
        return harness.resolver.bandItems(
            Slide(id: fixedID(50), elements: elements), theme: harness.library.theme, region: Self.band)
    }

    func text(_ value: String) -> Element {
        .text(TextElement(slot: .body, text: value))
    }

    @Test("Một, bốn, mười hai dòng: một khối căn giữa, cỡ gốc 0,26 chiều cao, co cho vừa, có hộp nền")
    func bandLines() throws {
        for count in [1, 4, 12] {
            let lines = (1...count).map { "Dòng \($0)" }.joined(separator: "\n")
            let items = bandItems([text(lines)])
            #expect(items.count == 1)
            guard case .text(let block, let frame)? = items.first else {
                Issue.record("không phải khối chữ")
                continue
            }
            #expect(block.string == lines)
            #expect(block.style.alignment == .center && block.style.verticalAlignment == .middle)
            #expect(block.style.fontSize == Self.band.height * 0.26)
            #expect(block.autoFit.mode == .shrink && block.maxLines == nil)
            #expect(block.style.box.color.alpha == 140)
            #expect(frame.x == Self.band.x + Self.band.width * 0.04)
            #expect(frame.y == Self.band.y + Self.band.height * 0.08)
            #expect(abs(frame.height - Self.band.height * 0.84) < 0.001)
        }
    }

    @Test("Hai ô chữ gộp, cách một dòng trống; song ngữ giữ hai khối, lời chính trên")
    func bandMergeAndBilingual() throws {
        let merged = bandItems([text("Câu một"), .shape(ShapeElement(frame: .zero, fill: .black)), text("Câu hai")])
        guard case .text(let block, _)? = merged.first, merged.count == 1 else {
            Issue.record("phải có đúng một khối")
            return
        }
        #expect(block.string == "Câu một\n\nCâu hai")
        let bilingual = bandItems([text("Chúa là đá\n//\nThe Rock")])
        #expect(bilingual.count == 2)
        guard case .text(let main, let top)? = bilingual.first, case .text(let english, let bottom)? = bilingual.last
        else {
            return
        }
        #expect(main.string == "Chúa là đá" && english.string == "The Rock")
        #expect(top.y < bottom.y)
    }

    @Test("Trang chỉ có ảnh, chữ chỉ khoảng trắng: không mục nào (kể cả hộp); chữ 10.000 ký tự vẫn một khối")
    func bandEdgeCases() {
        let image = Element.image(ImageElement(frame: .zero, mediaID: "anh"))
        #expect(bandItems([image]).isEmpty)
        #expect(bandItems([text("   \n  ")]).isEmpty)
        #expect(bandItems([]).isEmpty)
        let long = String(repeating: "Ha-lê-lu-gia ", count: 770)
        let items = bandItems([text(long)])
        #expect(items.count == 1)
    }

    // MARK: - Định dạng

    @Test("textLayout: khứ hồi, chỉ ghi khi có, giá trị lạ đọc thành nil, vùng không phải trang chiếu bị bỏ")
    func textLayoutCoding() throws {
        let region = LookRegion(id: fixedID(1), component: .slide, textLayout: .band)
        let data = try JSONEncoder().encode(region)
        #expect(try JSONDecoder().decode(LookRegion.self, from: data) == region)
        let plain = LookRegion(id: fixedID(1), component: .slide)
        #expect(!String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("textLayout"))
        var json = String(decoding: data, as: UTF8.self)
        json = json.replacingOccurrences(of: "\"band\"", with: "\"la\"")
        #expect(try JSONDecoder().decode(LookRegion.self, from: Data(json.utf8)).textLayout == nil)
        let look = OutputLook(
            id: fixedID(961), name: "Sai", canvasSize: .fullHD,
            regions: [LookRegion(id: fixedID(2), component: .background, textLayout: .band), region])
        let (fixed, fixes) = look.repaired()
        #expect(fixed.regions[0].textLayout == nil && fixed.regions[1].textLayout == .band)
        #expect(fixes.count == 1)
    }

    @Test("Hai bố cục dựng sẵn mới nằm cuối, dùng Camera chính; dải dưới dùng Chữ dàn theo vùng")
    func builtIns() {
        let all = OutputLook.BuiltIn.allCases
        #expect(Array(all.suffix(2)) == [.cameraLowerThird, .cameraOnly])
        let lower = OutputLook.BuiltIn.cameraLowerThird.look(canvas: .fullHD)
        #expect(lower.regions.map(\.component) == [.background, .input(.mainCamera), .captions, .slide])
        #expect(lower.regions.last?.textLayout == .band)
        #expect(lower.regions[1].fit == .fill)
        let only = OutputLook.BuiltIn.cameraOnly.look(canvas: .fullHD)
        #expect(only.regions.allSatisfy { $0.textLayout == nil })
        // Bố cục cũ không đổi: không vùng nào có textLayout.
        for kind in all.dropLast(2) {
            #expect(kind.look(canvas: .fullHD).regions.allSatisfy { $0.textLayout == nil })
        }
    }
}
