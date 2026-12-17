import Foundation
import Lighting
import LightingIO
import Testing

@testable import TrinhChieu

/// TL.5 PR 5: phép và chữ thuần của cửa sổ Cảnh đèn (`LightSceneEditing`), và các lệnh cảnh của `LightingModule`.
@Suite("Mảng Đèn: cửa sổ Cảnh đèn")
@MainActor
struct LightSceneEditingTests {
    private let profiles = BuiltInProfiles.byID

    /// Giàn 6 đèn RGB + 12 đèn trắng ấm lạnh, gom nhóm tự động như giàn thật.
    private func rig() throws -> LightRig {
        let rgb = try #require(profiles[BuiltInProfiles.rgb])
        let white = try #require(profiles[BuiltInProfiles.warmCoolWhite])
        var rig = LightRig(name: "Giàn thử")
        rig = try RigEditing.addFixtures(
            to: rig, profile: rgb, modeID: rgb.modes[0].id, count: 6, universe: 1, profiles: profiles
        ).rig
        rig = try RigEditing.addFixtures(
            to: rig, profile: white, modeID: white.modes[0].id, count: 12, universe: 1, profiles: profiles
        ).rig
        return RigEditing.regroup(rig, profiles: profiles)
    }

    @Test("Kiểu nhóm, dòng phụ, nhãn Sắc trắng, tóm tắt sửa riêng")
    func groupKindsAndTexts() throws {
        let rig = try rig()
        let kinds = rig.groups.map { LightSceneEditing.kind(of: $0, rig: rig, profiles: profiles) }
        #expect(kinds == [.color, .white])
        #expect(LightSceneEditing.groupSubtitle(count: 6, kind: .color) == "6 đèn · đổi màu")
        #expect(LightSceneEditing.groupSubtitle(count: 12, kind: .white) == "12 đèn · trắng ấm, trắng lạnh")
        #expect(LightSceneEditing.whiteLabel(0.1) == "Ấm")
        #expect(LightSceneEditing.whiteLabel(0.5) == "Trung tính")
        #expect(LightSceneEditing.whiteLabel(0.9) == "Lạnh")
        #expect(LightSceneEditing.overrideSummary(LightLook(intensity: 0)) == "Tắt")
        #expect(
            LightSceneEditing.overrideSummary(LightLook(intensity: 1, tone: .white(balance: 0.5)))
                == "100%, Sắc trắng trung tính")
        #expect(LightSceneEditing.palette.count == 8)
        #expect(LightSceneEditing.isSame(LightSceneEditing.color(hex: 0xFFB36B), LightSceneEditing.palette[1]))
    }

    @Test("Cảnh mới: tên không trùng, mọi nhóm có hàng, đứng cuối; bản sao không trùng tên")
    func newScene() throws {
        let rig = try rig()
        let existing = LightScene(name: "Cảnh mới", rigID: rig.id, position: 4)
        let scene = LightSceneEditing.newScene(rig: rig, profiles: profiles, scenes: [existing])
        #expect(scene.name == "Cảnh mới 2")
        #expect(scene.position == 5)
        #expect(rig.groups.allSatisfy { scene.look(group: $0.id).map { !$0.isEmpty } ?? false })
        #expect(
            SceneValidator.issues(scene: scene, rig: rig, profiles: profiles)
                .allSatisfy { $0.severity != .blocking })
        #expect(LightSceneEditing.copyName(of: "Giảng luận", existing: ["Giảng luận"]) == "Giảng luận (bản sao)")
        #expect(
            LightSceneEditing.copyName(of: "Giảng luận", existing: ["Giảng luận (bản sao)"])
                == "Giảng luận (bản sao 2)")
    }

    @Test("Sơ đồ: chấm theo nhóm, 6 mỗi hàng; sửa riêng thắng nhóm; nhóm bỏ trống là giữ nguyên")
    func plotAndResolve() throws {
        let rig = try rig()
        let rows = LightSceneEditing.plotRows(rig: rig)
        #expect(rows.map(\.count) == [6, 6, 6])
        let rgbGroup = try #require(rig.groups.first)
        let first = try #require(rgbGroup.members.first?.fixtureID)
        var scene = LightScene(name: "A", rigID: rig.id)
        #expect(LightSceneEditing.resolvedLook(fixture: first, scene: scene, rig: rig) == nil)
        #expect(LightSceneEditing.dotColor(nil) == nil)
        let red = LightColor(red: 1, green: 0, blue: 0)
        scene = SceneEditing.setLook(LightLook(intensity: 0.5, tone: .color(red)), group: rgbGroup.id, in: scene)
        #expect(
            LightSceneEditing.dotColor(LightSceneEditing.resolvedLook(fixture: first, scene: scene, rig: rig))?.red
                == 0.5)
        scene = SceneEditing.setLook(LightLook(intensity: 0), fixture: HeadRef(fixtureID: first), in: scene)
        #expect(LightSceneEditing.resolvedLook(fixture: first, scene: scene, rig: rig) == LightLook(intensity: 0))
        let start = LightSceneEditing.startingOverride(current: nil, kind: .white)
        #expect(start == LightLook(intensity: 1, tone: .white(balance: 0.5)))
    }

    @Test("Vấn đề: tên trùng chặn lưu; cảnh chồng có gợi ý nhóm giữ theo cảnh nền")
    func issues() throws {
        let rig = try rig()
        let saved = LightSceneEditing.newScene(rig: rig, profiles: profiles, scenes: [])
        var draft = LightSceneEditing.newScene(rig: rig, profiles: profiles, scenes: [saved])
        draft.name = saved.name
        let found = LightSceneEditing.issues(draft: draft, rig: rig, profiles: profiles, saved: [saved])
        #expect(LightSceneEditing.blocksSave(found))
        #expect(found.contains { $0.message == "Đã có cảnh tên “\(saved.name)”. Đổi tên để lưu." })

        var overlay = LightScene(name: "Chồng", rigID: rig.id, stacking: .overlay)
        let white = try #require(rig.groups.last)
        overlay = SceneEditing.setLook(
            LightLook(intensity: 1, tone: .white(balance: 0.5)), group: white.id, in: overlay)
        let hints = LightSceneEditing.issues(draft: overlay, rig: rig, profiles: profiles, saved: [])
        #expect(!LightSceneEditing.blocksSave(hints))
        #expect(
            hints.contains {
                $0.message
                    == "Cảnh đèn chồng: bật lên trên cảnh nền, nhả ra là về như cũ. Nhóm RGB không nhắc tới nên giữ "
                    + "theo cảnh nền."
            })
    }

    @Test("Số giây gõ tay, đổi thứ tự trong một phần, chữ cửa sổ")
    func inputsAndOrder() {
        #expect(LightSceneEditing.parseSeconds("1,5") == 1.5)
        #expect(LightSceneEditing.parseSeconds(" 2 ") == 2)
        #expect(LightSceneEditing.parseSeconds("abc") == nil)
        #expect(LightSceneEditing.parseSeconds("900") == 300)
        #expect(LightSceneEditing.secondsText(1.5) == "1,5")
        let ids = (0..<4).map { _ in UUID() }
        let summaries = [
            SceneSummary(id: ids[0], name: "A", stacking: .base, swatches: [], issueCount: 0),
            SceneSummary(id: ids[1], name: "B", stacking: .base, swatches: [], issueCount: 0),
            SceneSummary(id: ids[2], name: "C", stacking: .overlay, swatches: [], issueCount: 0),
            SceneSummary(id: ids[3], name: "D", stacking: .overlay, swatches: [], issueCount: 0),
        ]
        #expect(
            LightSceneEditing.reordered(summaries, stacking: .base, from: IndexSet(integer: 1), to: 0)
                == [ids[1], ids[0], ids[2], ids[3]])
        #expect(
            LightSceneEditing.reordered(summaries, stacking: .overlay, from: IndexSet(integer: 0), to: 2)
                == [ids[0], ids[1], ids[3], ids[2]])
        #expect(LightSceneEditing.runHelp(isDirty: false, isNew: true) == "Lưu cảnh trước khi chạy")
        #expect(
            LightSceneEditing.keepLine(group: "RGB", stacking: .base)
                == "Giữ nguyên: đèn RGB giữ như cảnh đang chạy trước đó.")
    }

    @Test("Lệnh cảnh của LightingModule: lưu, chạy, đổi thứ tự, xem thử, xoá; tắt công tắc thì nhả xem thử")
    func moduleSceneCommands() async throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("den-canh-\(UUID().uuidString)")
        let journal = folder.appendingPathComponent("Journal", isDirectory: true)
        try FileManager.default.createDirectory(at: journal, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let module = LightingModule(journalDirectory: journal) { root, journal, settings in
            LightingSession(
                libraryRoot: root, journalDirectory: journal, settings: settings, makeTransport: { _ in nil },
                cableMonitor: DMXCableMonitor(interval: 0.05, list: { [] }, query: { _ in nil }))
        }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        await module.libraryDidChange(root: folder.appendingPathComponent("thu-vien", isDirectory: true))
        module.setEnabled(true, environment: environment)
        let session = try #require(module.session)
        for _ in 0..<500 where session.phase != .running { try? await Task.sleep(nanoseconds: 10_000_000) }
        try #require(session.phase == .running)
        let built = try rig()
        module.editRig { current in
            var replaced = built
            replaced.id = current.id
            return replaced
        }
        let controller = session.controller
        let rig = controller.rig

        var scene = LightSceneEditing.newScene(
            rig: rig, profiles: controller.profiles, scenes: Array(controller.scenes.values))
        #expect(module.saveScene(scene) == nil)
        #expect(controller.scenes[scene.id] == scene)
        module.runScene(scene.id)
        #expect(controller.state.base?.sceneID == scene.id)

        // Tên trùng: lõi vẫn nhận (chặn ở cửa sổ), nhưng tên rỗng thì không lưu.
        scene.name = ""
        #expect(module.saveScene(scene) != nil)

        module.previewScene(scene)
        #expect(controller.state.isPreviewing)
        module.previewScene(nil)
        #expect(!controller.state.isPreviewing)

        let second = LightSceneEditing.newScene(
            rig: rig, profiles: controller.profiles, scenes: Array(controller.scenes.values))
        #expect(module.saveScene(second) == nil)
        let order = Array(controller.state.scenes.map(\.id).reversed())
        #expect(order.count == 2)
        module.reorderScenes(order)
        #expect(controller.state.scenes.map(\.id) == order)

        module.deleteScene(scene.id)
        #expect(controller.scenes[scene.id] == nil)

        // Xem thử nhận cảnh đang soạn (giá trị), kể cả cảnh đã xoá khỏi thư viện.
        module.previewScene(second)
        #expect(controller.state.isPreviewing)
        module.setEnabled(false, environment: environment)
        #expect(module.session == nil)
        await module.shutdown()
    }
}
