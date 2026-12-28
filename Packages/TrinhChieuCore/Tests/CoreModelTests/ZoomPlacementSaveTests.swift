import Foundation
import Testing

@testable import CoreModel

/// "Lưu vào Cảnh…" cho khối Zoom khi Cảnh chưa có vùng cho nguồn Zoom (Phuoc 2026-12-28: "Lưu cảnh nhưng ko đc"): thêm
/// vùng "chỗ lớp Zoom", chỉ giữ chỗ, không tự hiện Zoom, không xin hiện ở màn nhắc, đổi nguồn vẫn theo.
@Suite("Lưu vị trí Zoom vào Cảnh chưa có vùng Zoom")
@MainActor
struct ZoomPlacementSaveTests {
    static let frame = UnitRect(x: 0.5, y: 0.1, width: 0.4, height: 0.4)

    /// Cảnh tự tạo chỉ có nền và chữ, như Cảnh Phuoc lưu thử.
    static func plainLook() -> OutputLook {
        OutputLook(
            id: fixedID(820), name: "Nền và chữ", canvasSize: LivePlacementSceneTests.canvas,
            regions: [LookRegion(component: .background), LookRegion(component: .slide)])
    }

    /// Như ``AppEnvironment/saveLivePlacementToLook(_:)``: áp vị trí rồi ghi Cảnh.
    static func saved(zoomInput: InputSourceID = LivePlacementSceneTests.stage.id) -> OutputLook {
        plainLook().savingLivePlacements([.zoom: LivePlacement(frame: frame)], zoomInput: zoomInput)
    }

    static func harness(look: OutputLook) -> ResolverHarness {
        let harness = LivePlacementSceneTests.harness()
        harness.library.provider.looks[look.id] = look
        harness.controller.send(.setLook(.program, lookID: look.id))
        harness.controller.send(.setLook(.stage, lookID: look.id))
        harness.controller.tick()
        return harness
    }

    func zoomFrame(_ scene: RenderScene) -> PixelRect? {
        LivePlacementSceneTests().zoomFrame(scene)
    }

    @Test("Lưu thêm đúng một vùng chỗ lớp Zoom, trên chữ; lưu lại chỉ dời vùng đó, không thêm vùng")
    func addsOneSlot() throws {
        let look = Self.saved()
        let slots = look.regions.filter(OutputLook.isZoomPlacementRegion)
        #expect(slots.count == 1)
        let slot = try #require(slots.first)
        #expect(slot.component == .input(LivePlacementSceneTests.stage.id))
        #expect(slot.frame == Self.frame)
        #expect(look.regions.map(\.component).firstIndex(of: .slide)! < look.regions.firstIndex(of: slot)!)
        let moved = UnitRect(x: 0, y: 0, width: 0.3, height: 0.3)
        let again = look.savingLivePlacements([.zoom: LivePlacement(frame: moved)], zoomInput: .zoomWindow)
        #expect(again.regions.count == look.regions.count)
        #expect(again.regions.filter(OutputLook.isZoomPlacementRegion).map(\.frame) == [moved])
    }

    @Test("Tệp Cảnh đã lưu đọc lại nguyên vẹn; vùng mới là vùng nguồn vào thường, bản app cũ cũng đọc được")
    func roundTrip() throws {
        let look = Self.saved()
        let data = try JSONEncoder().encode(look)
        let decoded = try JSONDecoder().decode(OutputLook.self, from: data)
        #expect(decoded.regions.map(\.id) == look.regions.map(\.id))
        #expect(decoded.regions.map(\.component) == look.regions.map(\.component))
        #expect(decoded.regions.map(\.frame) == look.regions.map(\.frame))
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"input\""))
        #expect(decoded.schemaVersion == Self.plainLook().schemaVersion)
    }

    @Test("Lớp Zoom chưa bật thì không có gì hiện; bật thì Zoom vào đúng chỗ đã lưu, màn nhắc vẫn không có Zoom")
    func slotNeverShowsByItself() {
        let harness = Self.harness(look: Self.saved())
        #expect(zoomFrame(harness.program) == nil)
        #expect(!harness.program.layers.contains { $0.kind == .zoom })
        harness.controller.send(.setInputLive(LivePlacementSceneTests.stage.id, true))
        harness.controller.tick()
        #expect(zoomFrame(harness.program) == Self.frame.pixelRect(in: LivePlacementSceneTests.canvas))
        #expect(zoomFrame(harness.stage) == nil)
    }

    @Test("Đổi nguồn lớp Zoom (Cửa sổ Zoom thay Sân khấu): vùng đã lưu vẫn giữ chỗ")
    func slotFollowsZoomSource() {
        let harness = Self.harness(look: Self.saved())
        let window = InputRef(id: .zoomWindow)
        harness.library.provider.inputs[window.id] = window
        harness.controller.send(.setInputLive(window.id, true))
        harness.controller.tick()
        #expect(zoomFrame(harness.program) == Self.frame.pixelRect(in: LivePlacementSceneTests.canvas))
    }

    @Test("Cảnh đã có vùng riêng cho nguồn thì vùng đó thắng, vùng chỗ lớp Zoom không bị đổi nguồn")
    func explicitRegionWins() {
        var look = Self.saved()
        let own = UnitRect(x: 0, y: 0, width: 0.25, height: 0.25)
        look.regions.append(LookRegion(component: .input(.zoomWindow), frame: own))
        let retargeted = look.retargetingZoomPlacement(to: .zoomWindow)
        #expect(retargeted == look)
        #expect(look.retargetingZoomPlacement(to: nil) == look)
    }

    /// Cảnh Phuoc soạn: nền, chữ, một vùng "Nguồn Zoom" (cửa sổ Zoom); lớp Zoom đang là Sân khấu qua Cầu nối.
    static func meetingLook() -> OutputLook {
        OutputLook(
            id: fixedID(821), name: "Zoom góc phải", canvasSize: LivePlacementSceneTests.canvas,
            regions: [
                LookRegion(component: .background), LookRegion(component: .slide),
                LookRegion(component: .input(.zoomWindow), frame: UnitRect(x: 0.6, y: 0, width: 0.4, height: 0.4)),
            ])
    }

    @Test(
        "Cảnh có Nguồn Zoom, lớp Zoom là Sân khấu: Sân khấu vào vùng Nguồn Zoom (trước đây phủ kín, lưu báo thiếu vùng)"
    )
    func meetingRegionHoldsStage() {
        let look = Self.meetingLook()
        let harness = Self.harness(look: look)
        #expect(zoomFrame(harness.program) == nil)
        harness.controller.send(.setInputLive(LivePlacementSceneTests.stage.id, true))
        harness.controller.tick()
        #expect(
            zoomFrame(harness.program) == look.regions[2].frame.pixelRect(in: LivePlacementSceneTests.canvas))
        #expect(zoomFrame(harness.stage) == nil)
    }

    @Test("Lưu Cảnh có Nguồn Zoom khi lớp Zoom là Sân khấu: dời đúng vùng đó, vẫn là Nguồn Zoom, không thêm vùng")
    func savingKeepsAuthoredSource() {
        let look = Self.meetingLook()
        let saved = look.savingLivePlacements(
            [.zoom: LivePlacement(frame: Self.frame)], zoomInput: LivePlacementSceneTests.stage.id)
        #expect(saved.regions.count == look.regions.count)
        #expect(saved.regions[2].id == look.regions[2].id)
        #expect(saved.regions[2].component == .input(.zoomWindow))
        #expect(saved.regions[2].frame == Self.frame)
        #expect(!saved.regions.contains(where: OutputLook.isZoomPlacementRegion))
    }

    @Test("Nhiều vùng: đúng mã nguồn thắng, rồi vùng chỗ lớp Zoom, rồi vùng nguồn Zoom đầu tiên; camera không bị lấy")
    func regionChoiceOrder() {
        var look = Self.meetingLook()
        let stage = LivePlacementSceneTests.stage.id
        #expect(look.zoomPlacementIndex(for: stage) == 2)
        look.regions.append(LookRegion(component: .input(stage), frame: UnitRect(x: 0, y: 0, width: 0.2, height: 0.2)))
        #expect(look.zoomPlacementIndex(for: stage) == 3)
        let slotted = Self.meetingLook().savingLivePlacements(
            [.zoom: LivePlacement(frame: Self.frame)], zoomInput: .zoomWindow)
        #expect(slotted.zoomPlacementIndex(for: stage) == 2)
        let camera = InputSourceID("camera-a")
        #expect(Self.plainLook().zoomPlacementIndex(for: camera) == nil)
        #expect(Self.meetingLook().zoomPlacementIndex(for: camera) == nil)
    }

    @Test(
        "Ca của Phuoc trọn vòng: Cảnh có Nguồn Zoom, lớp Zoom là Sân khấu; lưu, ghi tệp, đọc lại, Sân khấu vào chỗ mới")
    func phuocCaseRoundTrip() throws {
        let stage = LivePlacementSceneTests.stage.id
        let saved = Self.meetingLook().savingLivePlacements([.zoom: LivePlacement(frame: Self.frame)], zoomInput: stage)
        let reopened = try JSONDecoder().decode(OutputLook.self, from: JSONEncoder().encode(saved))
        #expect(reopened.regions[2].component == .input(.zoomWindow))
        let harness = Self.harness(look: reopened)
        harness.controller.send(.setInputLive(stage, true))
        harness.controller.tick()
        #expect(zoomFrame(harness.program) == Self.frame.pixelRect(in: LivePlacementSceneTests.canvas))
    }
}
