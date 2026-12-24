import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Chỉnh vị trí khối Zoom và phụ đề (TB.8)")
@MainActor
struct LivePlacementEditorTests {
    private func makeEnvironment() throws -> (AppEnvironment, UserDefaults, String) {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (AppEnvironment(settings: SettingsStore(defaults: defaults)), defaults, suite)
    }

    @Test("Kéo dở chỉ vào thiết lập của lõi; thả chuột mới ghi cài đặt; Hoàn tác về bước trước; Đặt lại theo Cảnh")
    func draftCommitUndo() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        let look = UUID()
        let frame = UnitRect(x: 0.6, y: 0.05, width: 0.35, height: 0.4)
        environment.dragLivePlacement(frame, layer: .zoom, lookID: look, bleed: false)
        #expect(environment.settings.value.livePlacements.isEmpty)
        #expect(environment.showSettings.livePlacements.placement(look: look, layer: .zoom)?.frame == frame)
        environment.commitLivePlacementDraft()
        #expect(environment.settings.value.livePlacements.placement(look: look, layer: .zoom)?.frame == frame)
        #expect(environment.livePlacementEditor.canUndo)
        environment.setLivePlacement(nil, layer: .zoom, lookID: look)
        #expect(environment.settings.value.livePlacements.isEmpty)
        environment.undoLivePlacement()
        #expect(environment.settings.value.livePlacements.placement(look: look, layer: .zoom)?.frame == frame)
        environment.undoLivePlacement()
        #expect(environment.settings.value.livePlacements.isEmpty)
        #expect(!environment.livePlacementEditor.canUndo)
    }

    @Test("Vị trí lưu theo máy: mở lại cài đặt vẫn còn")
    func persists() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        let look = UUID()
        let placement = LivePlacement(frame: UnitRect(x: 0.05, y: 0.03, width: 0.9, height: 0.2))
        environment.setLivePlacement(placement, layer: .captions, lookID: look)
        let reloaded = SettingsStore.load(from: defaults)
        #expect(reloaded.livePlacements.placement(look: look, layer: .captions) == placement)
    }

    @Test("Chế độ Chỉnh vị trí giữ mũi tên, Esc, Z cho mình; thoát thì trả phím cho chế độ Trực tiếp")
    func keyCapture() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        environment.toggleLivePlacementEditing()
        #expect(LivePlacementEditor.capturesKeys)
        environment.toggleLivePlacementEditing()
        #expect(!LivePlacementEditor.capturesKeys)
    }

    @Test("Đặt sẵn nằm trong vùng xem chính; kéo mép quá cỡ tối thiểu giữ mép đối diện")
    func presetsAndMinimum() {
        for preset in LivePlacementPreset.allCases {
            #expect(LivePlacement(frame: preset.frame).frame == preset.frame, "\(preset.title)")
        }
        let shrunk = LivePlacementOverlay.keepingMinimum(
            UnitRect(x: 0.5, y: 0.2, width: 0.01, height: 0.3), edges: .left)
        #expect(shrunk.width == LivePlacement.minimumSide)
        #expect(abs(shrunk.x + shrunk.width - 0.51) < 1e-9)
    }
}
