import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Nghiệm thu 1 và 3 của TB.1: bốn bố cục dựng sẵn ở ba khung vẽ (1920x1080, màn LED thật 3840x2160, dải LED
/// 3840x1152) với thư viện mẫu thật, trang nền riêng có ảnh nhỏ ở góc. Ảnh chụp ở `Fixtures/scenes/bo-cuc-*.json`.
@MainActor @Suite("Cảnh đầu ra: ảnh chụp bốn bố cục dựng sẵn", .serialized)
struct LookSnapshotTests {
    static let canvases: [(String, PixelSize)] = [
        ("1920x1080", .fullHD), ("3840x2160", PixelSize(width: 3840, height: 2160)),
        ("3840x1152", PixelSize(width: 3840, height: 1152)),
    ]

    /// "Chỉ nền" (2026-12-10) chưa có ảnh chụp: cảnh của nó kiểm ở `DynamicTextTests.backgroundOnlyBroadcast`.
    @Test("Bốn bố cục dựng sẵn ở ba khung vẽ", arguments: OutputLook.BuiltIn.allCases.filter { $0 != .backgroundOnly })
    func builtInSnapshots(_ builtIn: OutputLook.BuiltIn) async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await ShowLibraryFixture.make(
            root: try dir.child("thu-vien"), scratch: try dir.child("nguon"), bibles: try dir.child("kinh-thanh"))
        for (label, canvas) in Self.canvases {
            fixture.provider.outputCanvases[.program] = canvas
            let harness = ShowHarness(fixture: fixture)
            harness.controller.send(.setLook(.program, lookID: builtIn.id))
            harness.controller.send(.goLive(fixture.item(201), slideIndex: 2))
            let program = harness.publication.program
            #expect(program.canvasSize == canvas)
            for layer in program.layers {
                for item in layer.items where layer.kind == .background {
                    #expect(Self.frame(of: item).x >= 0 && Self.frame(of: item).y >= 0)
                }
            }
            try expectSnapshot(harness.publication, named: "bo-cuc-\(builtIn.rawValue)-\(label)")
        }
        await fixture.store.close()
    }

    @Test("Toàn màn trên khung vẽ của mẫu: cảnh giống hệt ảnh chụp cũ (không sửa ảnh chụp)")
    func fullScreenMatchesExistingSnapshot() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await ShowLibraryFixture.make(
            root: try dir.child("thu-vien"), scratch: try dir.child("nguon"), bibles: try dir.child("kinh-thanh"))
        fixture.provider.outputCanvases[.program] = .fullHD
        let harness = ShowHarness(fixture: fixture)
        harness.controller.send(.setLook(.program, lookID: OutputLook.fullScreenID))
        harness.controller.send(.goLive(fixture.item(201), slideIndex: 0))
        try expectSnapshot(harness.publication, named: "bai-hat-nen-mau")
        harness.clock.advance(by: 5)
        harness.controller.send(.goLive(fixture.item(201), slideIndex: 2))
        try expectSnapshot(harness.publication, named: "trang-nen-rieng")
        await fixture.store.close()
    }

    static func frame(of item: RenderItem) -> PixelRect {
        switch item {
        case .color(_, let frame), .image(_, let frame, _), .video(_, let frame, _), .text(_, let frame),
            .input(_, let frame, _):
            return frame
        }
    }
}
