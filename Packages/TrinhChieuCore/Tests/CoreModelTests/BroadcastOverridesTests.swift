import Foundation
import Testing

@testable import CoreModel

@MainActor @Suite("Ghi đè hình gửi Zoom (TE.1, TV.6)")
struct BroadcastOverridesTests {
    @Test("Chỉ Mờ chéo cho Zoom: hình gửi Zoom bỏ hiệu ứng chữ, LED giữ")
    func textMotionOff() {
        let harness = ResolverHarness()
        var theme = harness.library.theme
        theme.textMotion = TextMotion(kind: .rise)
        harness.library.provider.themes[theme.id] = theme
        harness.library.provider.broadcastOverrides = BroadcastOverrides(textMotion: false)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.layer(.slide)?.textMotion == TextMotion(kind: .rise))
        #expect(harness.layer(.slide, in: harness.broadcast) != nil)
        #expect(harness.layer(.slide, in: harness.broadcast)?.textMotion == nil)
    }

    @Test("Mặc định: hình gửi Zoom giống hệt LED")
    func defaultsKeepScene() {
        let harness = CutoutSceneTests.harness()
        var theme = harness.library.theme
        theme.textMotion = TextMotion(kind: .sweep)
        harness.library.provider.themes[theme.id] = theme
        let look = Self.keepLook(harness)
        harness.controller.send(.setLook(.program, lookID: look))
        harness.controller.send(.setLook(.broadcast, lookID: look))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.layer(.slide, in: harness.broadcast)?.textMotion == TextMotion(kind: .sweep))
        #expect(CutoutSceneTests.cameraRefs(harness.broadcast).map(\.cutout) == [nil])
    }

    @Test("Phông camera: Mờ ở ô Zoom: camera nguyên khung trên hình gửi thành mờ Vừa; LED giữ nguyên")
    func blurCamera() throws {
        let harness = CutoutSceneTests.harness()
        let look = Self.keepLook(harness)
        harness.library.provider.broadcastOverrides = BroadcastOverrides(blurCamera: true)
        harness.controller.send(.setLook(.program, lookID: look))
        harness.controller.send(.setLook(.broadcast, lookID: look))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let sent = CutoutSceneTests.cameraRefs(harness.broadcast)
        #expect(sent.map(\.cutout) == [.blur])
        #expect(sent.map(\.backdropBlur) == [.medium])
        #expect(CutoutSceneTests.cameraRefs(harness.program).map(\.cutout) == [nil])
        let led = try #require(harness.layer(.zoom)?.contentID)
        #expect(harness.layer(.zoom, in: harness.broadcast)?.contentID != led)
        #expect(InputDemand.cutouts(in: [harness.broadcast]) == [CutoutSceneTests.cameraA.id])
    }

    @Test("Phông camera: Mờ: camera chưa cho phép tách thì giữ nguyên khung; vùng đã Bỏ phông giữ")
    func blurCameraRespectsCamera() {
        let off = CutoutSceneTests.harness(allows: false)
        let offLook = Self.keepLook(off)
        off.library.provider.broadcastOverrides = BroadcastOverrides(blurCamera: true)
        off.controller.send(.setLook(.program, lookID: offLook))
        off.controller.send(.setLook(.broadcast, lookID: offLook))
        off.controller.send(.goLive(off.library.songSource, slideIndex: 0))
        #expect(CutoutSceneTests.cameraRefs(off.broadcast).map(\.cutout) == [nil])

        let person = CutoutSceneTests.harness()
        let personLook = Self.keepLook(person, cutout: .person)
        person.library.provider.broadcastOverrides = BroadcastOverrides(blurCamera: true)
        person.controller.send(.setLook(.program, lookID: personLook))
        person.controller.send(.setLook(.broadcast, lookID: personLook))
        person.controller.send(.goLive(person.library.songSource, slideIndex: 0))
        #expect(CutoutSceneTests.cameraRefs(person.broadcast).map(\.cutout) == [.person])
    }

    @Test("Ngưỡng bấm nhanh: 0 là không bao giờ bỏ; ngưỡng lớn hơn bắt được lần cách xa hơn")
    func burstThreshold() {
        #expect(!TextMotionBurst.shouldSnap(previous: 1, now: 1.1, threshold: 0))
        #expect(TextMotionBurst.shouldSnap(previous: 1, now: 1.3, threshold: 0.4))
        #expect(!TextMotionBurst.shouldSnap(previous: 1, now: 1.3, threshold: 0.25))
        #expect(TextMotionBurst.choices.contains(TextMotionBurst.defaultThreshold))
    }

    /// Bố cục "Người cạnh chữ" với vùng camera chọn `cutout` (mặc định Giữ nguyên).
    static func keepLook(_ harness: ResolverHarness, cutout: InputCutout? = nil) -> UUID {
        var look = OutputLook.BuiltIn.personBesideText.look(canvas: .fullHD).duplicated(
            name: "Giữ phông", id: UUID(hashing: "look:keep"))
        if let region = look.regions.first(where: { $0.component == .input(.mainCamera) }) {
            look.setBackdrop(cutout, of: region.id)
        }
        harness.library.provider.looks[look.id] = look
        return look.id
    }
}
