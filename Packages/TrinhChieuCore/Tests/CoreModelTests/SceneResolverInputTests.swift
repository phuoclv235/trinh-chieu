import Foundation
import Testing

@testable import CoreModel

/// Nguồn vào ghim ở lớp Zoom trong `SceneResolver` (TZ.3 PR 1; lớp riêng trên chữ từ T1.25). Thư viện `ResolverLibrary`: mẫu 1280x720, nền video.
@MainActor @Suite("SceneResolver: nguồn vào")
struct SceneResolverInputTests {
    static let canvas = PixelSize(width: 1280, height: 720)
    static let zoom = InputRef(id: .zoomWindow, crop: UnitRect(x: 0, y: 0.08, width: 1, height: 0.82))

    /// Đang chiếu trang đầu của bài hát (chữ có ô mẫu), Nguồn Zoom ghim làm nền.
    static func pinned(lookID: UUID? = nil, extraLook: OutputLook? = nil) -> ResolverHarness {
        let harness = ResolverHarness()
        harness.library.provider.inputs[.zoomWindow] = zoom
        if let extraLook {
            harness.library.provider.looks[extraLook.id] = extraLook
        }
        if let lookID {
            harness.controller.send(.setLook(.program, lookID: lookID))
        }
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        return harness
    }

    func inputItems(_ scene: RenderScene) -> [RenderItem] {
        scene.layers.flatMap(\.items).filter { item in
            if case .input = item {
                return true
            }
            return false
        }
    }

    @Test("Toàn màn: lớp Zoom chỉ có nguồn phủ kín khung, nằm trên chữ; nguồn đục nên khỏi vẽ nền trang")
    func fullScreenInput() throws {
        let harness = Self.pinned()
        let program = harness.program
        #expect(program.layers.map(\.kind) == [.slide, .zoom])
        let zoom = try #require(harness.layer(.zoom))
        #expect(zoom.items == [.input(Self.zoom, frame: PixelRect(size: Self.canvas), fit: .fill)])
        #expect(zoom.contentID == SceneResolver.inputContentID(.zoomWindow))
        #expect(harness.layer(.slide)?.contentID == fixedID(1))
    }

    @Test("Luồng Zoom phủ kín vẫn giữ nền trang bên dưới, chữ đè lên trên (Zoom trên lớp nền)")
    func zoomFeedKeepsPageBackground() throws {
        let stage = InputRef(id: .zoomFeed(.stage))
        let harness = ResolverHarness()
        harness.library.provider.inputs[stage.id] = stage
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(stage.id, true))
        #expect(harness.program.layers.map(\.kind) == [.background, .slide, .zoom])
        let background = try #require(harness.layer(.background))
        guard case .video(let video, _, _) = background.items.first else {
            Issue.record("Nền trang không nằm dưới Sân khấu Zoom")
            return
        }
        #expect(video.media.id == harness.library.bgVideo)
        #expect(harness.layer(.zoom)?.items == [.input(stage, frame: PixelRect(size: Self.canvas), fit: .fill)])
    }

    @Test("Nguồn bên trái: nền của trang vẽ dưới (lớp riêng), nguồn trong vùng của nó ở lớp Zoom trên chữ")
    func sourceLeftKeepsPageBackground() throws {
        let look = OutputLook.BuiltIn.sourceLeft.look(canvas: Self.canvas)
        let harness = Self.pinned(lookID: look.id)
        #expect(harness.program.layers.map(\.kind) == [.background, .slide, .zoom])
        let background = try #require(harness.layer(.background))
        guard background.items.count == 1, case .video(let video, let frame, _) = background.items[0] else {
            Issue.record("Nền trang không phải một video")
            return
        }
        #expect(video.media.id == harness.library.bgVideo)
        #expect(frame == PixelRect(size: Self.canvas))
        let zoom = try #require(harness.layer(.zoom))
        let region = look.inputFrame(for: .zoomWindow, canvas: Self.canvas)
        #expect(zoom.items == [.input(Self.zoom, frame: region, fit: .fill)])
        #expect(zoom.contentID == SceneResolver.contentID(SceneResolver.inputContentID(.zoomWindow), in: look))
    }

    @Test("Bố cục không có vùng cho nguồn: nguồn phủ kín, ngay trên chữ, dưới Clip và lớp phủ")
    func lookWithoutInputRegion() throws {
        let look = OutputLook(
            id: fixedID(710), name: "Chữ và nền", canvasSize: Self.canvas,
            regions: [LookRegion(component: .background), LookRegion(component: .slide)])
        let harness = Self.pinned(lookID: look.id, extraLook: look)
        #expect(harness.program.layers.map(\.kind) == [.slide, .zoom])
        let zoom = try #require(harness.layer(.zoom))
        #expect(zoom.items == [.input(Self.zoom, frame: PixelRect(size: Self.canvas), fit: .fill)])
    }

    @Test("Thứ tự chồng T1.25: Nền, Trang chiếu, Zoom, Clip, Lớp phủ (Sân khấu Zoom giữ nền trang)")
    func stackOrderWithClipAndOverlay() throws {
        let stage = InputRef(id: .zoomFeed(.stage))
        let harness = ResolverHarness()
        harness.library.provider.inputs[stage.id] = stage
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(stage.id, true))
        harness.controller.send(.setLayerMedia(.clip, harness.library.bgImage))
        harness.controller.send(.setLayerMedia(.overlay, harness.library.photo))
        #expect(harness.program.layers.map(\.kind) == [.background, .slide, .zoom, .clip, .overlay])
        // Không có trang chiếu: Zoom ngay trên nền.
        harness.controller.send(.clearLayer(.slide, fade: 0))
        #expect(harness.program.layers.map(\.kind) == [.background, .zoom, .clip, .overlay])
    }

    @Test("Vùng nguồn đang ẩn: không vẽ nguồn, nền theo trang")
    func hiddenInputRegion() throws {
        var look = OutputLook.BuiltIn.fullScreen.look(canvas: Self.canvas)
        look.id = fixedID(711)
        look.builtIn = false
        look.regions[1].visible = false
        let harness = Self.pinned(lookID: look.id, extraLook: look)
        #expect(inputItems(harness.program).isEmpty)
        guard case .video? = harness.layer(.background)?.items.first else {
            Issue.record("Thiếu nền trang")
            return
        }
    }

    @Test("Cửa sổ phát không mang nguồn vào: nền theo trang, như khi không ghim")
    func broadcastDropsInput() throws {
        let harness = Self.pinned()
        let publication = try #require(harness.sink.outputs.last)
        #expect(!inputItems(publication.program).isEmpty)
        #expect(inputItems(publication.broadcast).isEmpty)

        let plain = ResolverHarness()
        plain.controller.send(.goLive(plain.library.songSource, slideIndex: 0))
        let expected = try #require(plain.sink.outputs.last).program
        #expect(publication.broadcast.layers == expected.layers)
    }

    @Test("Màn hình nhắc không vẽ nguồn, tiêu đề báo đang chiếu Nguồn Zoom")
    func stageShowsLabel() {
        let harness = Self.pinned()
        #expect(inputItems(harness.stage).isEmpty)
        let title = harness.stageTexts()[StageLayout.Region.title.frame]
        #expect(title == "Đang chiếu: Nguồn Zoom · Chúa Là Đá Muôn Đời · Câu 1")
    }

    @Test("Màn hình nhắc khi chưa chiếu trang: chỉ dòng báo nguồn")
    func stageLabelWhenIdle() {
        let harness = ResolverHarness()
        harness.library.provider.inputs[.zoomWindow] = Self.zoom
        harness.controller.send(.setInputLive(.zoomWindow, true))
        #expect(harness.stageTexts()[StageLayout.Region.title.frame] == "Đang chiếu: Nguồn Zoom")
        #expect(harness.program.layers.map(\.kind) == [.zoom])
    }

    @Test("Bỏ ghim: cảnh giống hệt khi chưa từng ghim")
    func unpinMatchesNeverPinned() throws {
        let harness = Self.pinned()
        harness.controller.send(.setInputLive(.zoomWindow, false))
        let plain = ResolverHarness()
        plain.controller.send(.goLive(plain.library.songSource, slideIndex: 0))
        #expect(harness.program.layers == plain.program.layers)
    }

    @Test("Đổi vùng cắt hay đổi trang: lớp Zoom giữ contentID (không hoà tan)")
    func stableContentID() throws {
        let harness = Self.pinned()
        let before = try #require(harness.layer(.zoom))
        harness.library.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow)
        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.next)
        let after = try #require(harness.layer(.zoom))
        #expect(after.contentID == before.contentID)
        #expect(after.items != before.items)
    }
}
