import Foundation
import Testing

@testable import CoreModel

/// Xem thử (T1.28): cảnh thử bằng cảnh thật sau khi bấm thẻ (trừ video thay bằng ảnh), trạng thái không đổi.
@MainActor @Suite("SceneResolver: Xem thử")
struct ShowPreviewTests {
    static func harness() -> ResolverHarness {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(.presentation(id: harness.library.song.id, arrangementID: nil), slideIndex: 0))
        return harness
    }

    @Test("Ảnh lên Nền, Lớp phủ: cảnh thử bằng cảnh thật sau lệnh; state không đổi; không ghi nhật ký")
    func imageMatchesRealCommand() {
        for layer in [LayerKind.background, .overlay] {
            let harness = Self.harness()
            let before = harness.controller.state
            let logged = harness.logSink.entries.count
            let now = harness.clock.now
            let preview = harness.resolver.previewScene(
                .layerMedia(layer, harness.library.photo), target: .program, state: before,
                provider: harness.library.provider, now: now)
            #expect(preview.isApplied)
            #expect(harness.controller.state == before)
            #expect(harness.logSink.entries.count == logged)
            harness.controller.send(.setLayerMedia(layer, harness.library.photo))
            var real = SceneResolver.replacingVideos(in: harness.program).0
            real.revision = preview.scene.revision
            #expect(preview.scene == real)
        }
    }

    @Test("Video lên Clip: mục video thay bằng ảnh cùng khung, báo media cần ảnh đại diện")
    func videoBecomesStill() throws {
        let harness = Self.harness()
        let clip = harness.library.clip
        let preview = harness.resolver.previewScene(
            .layerMedia(.clip, clip), target: .program, state: harness.controller.state,
            provider: harness.library.provider, now: harness.clock.now)
        #expect(preview.videoStills.contains(clip))
        let items = preview.scene.layers.flatMap(\.items)
        #expect(!items.contains { if case .video = $0 { return true } else { return false } })
        harness.controller.send(.setLayerMedia(.clip, clip))
        var real = SceneResolver.replacingVideos(in: harness.program).0
        real.revision = preview.scene.revision
        #expect(preview.scene == real)
        #expect(harness.program.layers.flatMap(\.items).contains { if case .video = $0 { true } else { false } })
    }

    @Test("Thẻ Cảnh: cảnh thử bằng cảnh thật sau setLook")
    func lookMatchesRealCommand() {
        let harness = Self.harness()
        let look = OutputLook.BuiltIn.cameraLowerThird.id
        let preview = harness.resolver.previewScene(
            .look(.program, look), target: .program, state: harness.controller.state,
            provider: harness.library.provider, now: harness.clock.now)
        #expect(preview.isApplied)
        harness.controller.send(.setLook(.program, lookID: look))
        var real = SceneResolver.replacingVideos(in: harness.program).0
        real.revision = preview.scene.revision
        #expect(preview.scene == real)
    }

    @Test("Media thiếu tệp, tệp âm thanh, Cảnh không còn, lớp không ghim được: không dựng thay đổi, không ném lỗi")
    func missingTargets() {
        let harness = Self.harness()
        let state = harness.controller.state
        let provider = harness.library.provider
        let current = harness.resolver.previewScene(
            .layerMedia(.slide, harness.library.photo), target: .program, state: state, provider: provider,
            now: harness.clock.now)
        #expect(!current.isApplied)
        for change in [
            PreviewChange.layerMedia(.background, harness.library.missing),
            .look(.program, UUID(hashing: "test:mat")),
        ] {
            let preview = harness.resolver.previewScene(
                change, target: .program, state: state, provider: provider, now: harness.clock.now)
            #expect(!preview.isApplied)
            #expect(preview.scene == current.scene)
        }
        #expect(harness.controller.state == state)
    }

    @Test("Chưa có trang trên màn: cảnh thử chỉ có nền")
    func nothingLive() {
        let harness = ResolverHarness()
        let preview = harness.resolver.previewScene(
            .layerMedia(.background, harness.library.photo), target: .program, state: ShowState(),
            provider: harness.library.provider, now: harness.clock.now)
        #expect(preview.isApplied)
        #expect(preview.scene.layers.map(\.kind) == [.background])
    }
}
