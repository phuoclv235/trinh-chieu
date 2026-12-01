import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// TZ.3 PR 1: ảnh chụp cảnh "Nguồn Zoom làm nền, có chữ đè" với thư viện mẫu thật (câu Kinh Thánh). Cửa sổ phát không
/// mang nguồn vào. Ảnh chụp ở `Fixtures/scenes/nguon-zoom-*.json`.
@MainActor @Suite("Nguồn vào: ảnh chụp cảnh", .serialized)
struct InputSnapshotTests {
    static let zoom = InputRef(id: .zoomWindow, crop: UnitRect(x: 0, y: 0.08, width: 1, height: 0.82))

    @Test("Nguồn Zoom làm nền, Kinh Thánh đè lên; Toàn màn và Nguồn bên trái")
    func zoomBehindScripture() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await ShowLibraryFixture.make(
            root: try dir.child("thu-vien"), scratch: try dir.child("nguon"), bibles: try dir.child("kinh-thanh"))
        fixture.provider.inputs[.zoomWindow] = Self.zoom
        let harness = ShowHarness(fixture: fixture)
        #expect(harness.controller.send(.setInputLive(.zoomWindow, true)) == .applied)
        harness.controller.send(.goLive(fixture.item(203), slideIndex: 0))
        try expectSnapshot(harness.publication, named: "nguon-zoom-nen-co-chu", includesBroadcast: true)

        harness.controller.send(.setLook(.program, lookID: OutputLook.BuiltIn.sourceLeft.id))
        try expectSnapshot(harness.publication, named: "nguon-zoom-ben-trai", includesBroadcast: true)
        await fixture.store.close()
    }
}
