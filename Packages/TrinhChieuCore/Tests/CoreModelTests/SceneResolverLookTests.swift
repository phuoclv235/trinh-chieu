import Foundation
import Testing

@testable import CoreModel

/// Cảnh đầu ra trong `SceneResolver` và lệnh `setLook` (TB.1). Thư viện `ResolverLibrary`: mẫu 1280x720, nền video.
@MainActor @Suite("SceneResolver: Cảnh đầu ra")
struct SceneResolverLookTests {
    static let led = PixelSize(width: 3840, height: 2160)

    func withoutRevision(_ scene: RenderScene) -> RenderScene {
        var scene = scene
        scene.revision = 0
        return scene
    }

    func items(_ kind: LayerKind, _ harness: ResolverHarness) throws -> [RenderItem] {
        try #require(harness.layer(kind)).items
    }

    @Test("Chọn rõ \"Toàn màn\" cho cảnh giống hệt khi chưa chọn bố cục")
    func explicitFullScreenMatchesDefault() {
        let plain = ResolverHarness()
        let chosen = ResolverHarness()
        #expect(chosen.controller.send(.setLook(.program, lookID: OutputLook.fullScreenID)) == .applied)
        for harness in [plain, chosen] {
            harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        }
        #expect(withoutRevision(plain.program) == withoutRevision(chosen.program))
        #expect(plain.program.canvasSize == PixelSize(width: 1280, height: 720))
        #expect(plain.layer(.slide)?.contentID == fixedID(1))
        #expect(plain.layer(.background)?.contentID == plain.library.theme.id)
    }

    @Test("Toàn màn trên khung vẽ LED 4K: mọi thứ nhân 3 so với mẫu 1280x720, chữ dựng lại ở cỡ đích")
    func fullScreenOnLED() throws {
        let harness = ResolverHarness()
        harness.library.provider.outputCanvases[.program] = Self.led
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.program.canvasSize == Self.led)
        guard case .text(let block, let frame)? = try items(.slide, harness).first else {
            Issue.record("Thiếu khối chữ")
            return
        }
        let body = harness.library.theme.slots.body.frame
        #expect(frame == PixelRect(x: body.x * 3, y: body.y * 3, width: body.width * 3, height: body.height * 3))
        #expect(block.style.fontSize == 270)
        guard case .video(_, let backgroundFrame, let fit)? = try items(.background, harness).first else {
            Issue.record("Thiếu nền video")
            return
        }
        #expect(backgroundFrame == PixelRect(size: Self.led))
        #expect(fit == .fill)
        #expect(harness.layer(.slide)?.contentID == fixedID(1))
    }

    @Test("Mã không có thì không tìm thấy, lệnh bỏ qua không xuất cảnh; màn nhắc nhận Cảnh đầu ra và về mặc định")
    func ignoredCommands() {
        let harness = ResolverHarness()
        #expect(harness.controller.send(.setLook(.program, lookID: fixedID(999))) == .ignored(.notFound))
        #expect(harness.controller.send(.setLook(.stage, lookID: fixedID(999))) == .ignored(.notFound))
        #expect(harness.sink.callCount == 0)
        #expect(harness.controller.state.looks.isEmpty)
        let lookID = OutputLook.BuiltIn.textCaptions.id
        #expect(harness.controller.send(.setLook(.stage, lookID: lookID)) == .applied)
        #expect(harness.controller.state.looks[.stage] == lookID)
        #expect(harness.controller.send(.setLook(.stage, lookID: StageLayout.promptLookID)) == .applied)
        #expect(harness.controller.state.looks[.stage] == nil)
    }

    @Test("Đổi bố cục khi đang chiếu: mã lớp trang và lớp nền đổi (hoà tan); đổi trang trong cùng bố cục như cũ")
    func lookChangeDissolves() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let before = harness.program
        let lookID = OutputLook.BuiltIn.textCaptions.id
        #expect(harness.controller.send(.setLook(.program, lookID: lookID)) == .applied)
        #expect(harness.controller.state.looks == [.program: lookID])
        let after = harness.program
        let look = OutputLook.BuiltIn.textCaptions.look(canvas: before.canvasSize)
        #expect(harness.layer(.slide, in: after)?.contentID == SceneResolver.contentID(fixedID(1), in: look))
        #expect(harness.layer(.slide, in: after)?.contentID != harness.layer(.slide, in: before)?.contentID)
        #expect(harness.layer(.background, in: after)?.contentID != harness.layer(.background, in: before)?.contentID)
        #expect(after.transition == before.transition)

        harness.controller.send(.next)
        let next = harness.program
        #expect(harness.layer(.slide, in: next)?.contentID == SceneResolver.contentID(fixedID(2), in: look))
        #expect(harness.layer(.background, in: next)?.contentID == harness.layer(.background, in: after)?.contentID)
        guard case .video(let first, _, _)? = harness.layer(.background, in: after)?.items.first,
            case .video(let second, _, _)? = harness.layer(.background, in: next)?.items.first
        else {
            Issue.record("Nền không phải video")
            return
        }
        #expect(first.playbackID == second.playbackID)
    }

    @Test("Chữ toàn màn, phụ đề dải dưới: trang co 0,78 vào phần trên, căn giữa ngang")
    func textCaptionsPlacesSlide() throws {
        let harness = ResolverHarness()
        harness.controller.send(.setLook(.program, lookID: OutputLook.BuiltIn.textCaptions.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        guard case .text(let block, let frame)? = try items(.slide, harness).first else {
            Issue.record("Thiếu khối chữ")
            return
        }
        let body = harness.library.theme.slots.body.frame
        let offset = PixelPoint(x: (1280 - 1280 * 0.78) / 2, y: 0)
        #expect(frame == body.transformed(scale: 0.78, offset: offset))
        #expect(block.style.fontSize == 70.2)
    }

    @Test("Nguồn toàn màn: không có vùng nền nên không có lớp nền; trang co vào dải dưới")
    func sourceFullHasNoBackground() throws {
        let harness = ResolverHarness()
        harness.controller.send(.setLook(.program, lookID: OutputLook.BuiltIn.sourceFull.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.program.layers.map(\.kind) == [.slide])
        guard case .text(_, let frame)? = try items(.slide, harness).first else {
            Issue.record("Thiếu khối chữ")
            return
        }
        #expect(frame.y >= 720 * 0.72 - 0.001)
    }

    @Test("Thứ tự lớp theo thứ tự vùng; vùng ẩn không sinh lớp")
    func orderAndVisibility() {
        let harness = ResolverHarness()
        let reversed = OutputLook(
            id: fixedID(700), name: "Trang dưới nền", canvasSize: .fullHD,
            regions: [LookRegion(component: .slide), LookRegion(component: .background)])
        var hidden = reversed
        hidden.id = fixedID(701)
        hidden.regions[0].visible = false
        harness.library.provider.looks = [reversed.id: reversed, hidden.id: hidden]
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLook(.program, lookID: reversed.id))
        #expect(harness.program.layers.map(\.kind) == [.slide, .background])
        harness.controller.send(.setLook(.program, lookID: hidden.id))
        #expect(harness.program.layers.map(\.kind) == [.background])
    }

    @Test("Bố cục tự tạo dùng khung vẽ của chính nó; bị xoá thì về Toàn màn")
    func customLookCanvas() {
        let harness = ResolverHarness()
        let strip = OutputLook(
            id: fixedID(710), name: "Dải LED", canvasSize: PixelSize(width: 3840, height: 1152),
            regions: [LookRegion(component: .background), LookRegion(component: .slide)])
        harness.library.provider.looks = [strip.id: strip]
        harness.library.provider.outputCanvases[.program] = Self.led
        harness.controller.send(.setLook(.program, lookID: strip.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.program.canvasSize == strip.canvasSize)
        harness.library.provider.looks = [:]
        harness.controller.send(.next)
        #expect(harness.program.canvasSize == Self.led)
        #expect(harness.layer(.slide)?.contentID == fixedID(2))
    }

    @Test("Đang Đóng băng: trạng thái đổi, đầu ra giữ hình, xem trước đổi")
    func frozenKeepsOutput() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setFreeze(true))
        let held = harness.program
        harness.controller.send(.setLook(.program, lookID: OutputLook.BuiltIn.textCaptions.id))
        #expect(harness.program == held)
        let preview = try #require(harness.sink.previews.last).program
        #expect(harness.layer(.slide, in: preview)?.contentID != harness.layer(.slide, in: held)?.contentID)
        harness.controller.send(.setFreeze(false))
        #expect(harness.program != held)
    }

    @Test("Nhật ký buổi nhóm ghi đầu ra, mã và tên bố cục")
    func logsLookChange() {
        let library = ResolverLibrary()
        let log = InMemoryServiceLog()
        let clock = FakeClock()
        let controller = ShowController(
            provider: library.provider, sink: RecordingSink(), resolver: SceneResolver(), log: log, clock: clock)
        let lookID = OutputLook.BuiltIn.sourceLeft.id
        controller.send(.setLook(.broadcast, lookID: lookID))
        let name = "Nguồn bên trái, chữ bên phải"
        let event = ServiceLogEvent(at: clock.now, type: .setLook, target: .broadcast, lookID: lookID, lookName: name)
        #expect(log.events == [event])
    }

    @Test("Media đơn vẫn đặt vừa (fit) trong vùng nền của bố cục khác")
    func singleMediaFitsInRegion() throws {
        let harness = ResolverHarness()
        harness.controller.send(.setLook(.program, lookID: OutputLook.BuiltIn.sourceLeft.id))
        harness.controller.send(.goLive(harness.library.planItem(204), slideIndex: 0))
        guard case .image(_, let frame, let fit)? = try items(.background, harness).first else {
            Issue.record("Thiếu nền ảnh")
            return
        }
        #expect(fit == .fit)
        #expect(frame == PixelRect(x: 0, y: 0, width: 1920, height: 1080))
    }
}
