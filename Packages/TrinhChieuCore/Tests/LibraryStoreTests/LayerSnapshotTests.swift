import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// TB.3 PR 2: ảnh chụp cảnh của ba bố cục nhiều lớp với thư viện mẫu thật. Ảnh chụp ở
/// `Fixtures/scenes/nhieu-lop-*.json`.
@MainActor @Suite("Cảnh đầu ra nhiều lớp: ảnh chụp", .serialized)
struct LayerSnapshotTests {
    static let zoom = InputRef(id: .zoomWindow, crop: UnitRect(x: 0, y: 0.08, width: 1, height: 0.82))

    static func region(_ number: Int, _ component: LookComponent, _ frame: UnitRect = .full) -> LookRegion {
        LookRegion(id: UUID(hashing: "tb3:snapshot:region:\(number)"), component: component, frame: frame)
    }

    static func look(_ name: String, _ regions: [LookRegion]) -> OutputLook {
        OutputLook(
            id: UUID(hashing: "tb3:snapshot:\(name)"), name: name, canvasSize: PixelSize(width: 3840, height: 2160),
            regions: regions)
    }

    @Test("Logo góc phải trên nền video; tấm nền mờ sau phụ đề; hai nguồn vào cạnh nhau có bo góc")
    func layeredSnapshots() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await ShowLibraryFixture.make(
            root: try dir.child("thu-vien"), scratch: try dir.child("nguon"), bibles: try dir.child("kinh-thanh"))
        fixture.provider.inputs[.zoomWindow] = Self.zoom

        var logo = Self.region(3, .image(fixture.image), UnitRect(x: 0.82, y: 0.04, width: 0.14, height: 0.14))
        logo.filters = LookFilters(cornerRadius: 0.2)
        logo.opacity = 0.9
        let logoLook = Self.look("logo", [Self.region(1, .background), Self.region(2, .slide), logo])

        var plate = Self.region(2, .color(LookComponent.defaultColor), UnitRect(x: 0, y: 0.74, width: 1, height: 0.26))
        plate.filters = LookFilters(blurRadius: 12)
        let plateLook = Self.look(
            "tam-nen",
            [
                Self.region(1, .background), plate,
                Self.region(3, .slide, UnitRect(x: 0, y: 0, width: 1, height: 0.74)),
                Self.region(4, .captions, UnitRect(x: 0.05, y: 0.77, width: 0.9, height: 0.18)),
            ])

        var left = Self.region(2, .input(.zoomWindow), UnitRect(x: 0.03, y: 0.08, width: 0.46, height: 0.6))
        var right = Self.region(3, .input(.zoomWindow), UnitRect(x: 0.51, y: 0.08, width: 0.46, height: 0.6))
        left.filters = LookFilters(cornerRadius: 0.05)
        right.filters = LookFilters(crop: EdgeInsets(top: 0, right: 0, bottom: 0, left: 0.2), cornerRadius: 0.05)
        let inputsLook = Self.look(
            "hai-nguon",
            [
                Self.region(1, .background), left, right,
                Self.region(4, .slide, UnitRect(x: 0, y: 0.72, width: 1, height: 0.28)),
            ])

        for look in [logoLook, plateLook, inputsLook] {
            fixture.store.save(look)
        }
        let harness = ShowHarness(fixture: fixture)
        harness.controller.send(.goLive(fixture.item(201), slideIndex: 0))

        harness.controller.send(.setLook(.program, lookID: logoLook.id))
        try expectSnapshot(harness.publication, named: "nhieu-lop-logo")

        harness.controller.send(.setLook(.program, lookID: plateLook.id))
        harness.controller.send(.setCaptionsRunning(true))
        harness.controller.send(.setCaptionsVisible(.program, true))
        harness.controller.send(.updateCaptions(CaptionFrameSnapshot(lines: ["vi": ["Vì Đức Chúa Trời yêu thương"]])))
        try expectSnapshot(harness.publication, named: "nhieu-lop-tam-nen")

        harness.controller.send(.setCaptionsRunning(false))
        harness.controller.send(.setLook(.program, lookID: inputsLook.id))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        try expectSnapshot(harness.publication, named: "nhieu-lop-hai-nguon")
        await fixture.store.close()
    }
}
