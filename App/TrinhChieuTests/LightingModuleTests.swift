import Foundation
import Lighting
import LightingIO
import Testing

@testable import TrinhChieu

/// TL.5 PR 2: công tắc "Dùng điều khiển đèn" dựng, huỷ phiên đèn; đổi thư viện; thoát. Phiên dùng thư mục tạm, không
/// dây thật, không đường gửi thật.
@Suite("Mảng Đèn: vòng đời trong ứng dụng")
@MainActor
struct LightingModuleTests {
    private struct Fixture {
        let environment: AppEnvironment
        let module: LightingModule
        let defaults: UserDefaults
        let suite: String
        let folder: URL
        var library: URL { folder.appendingPathComponent("thu-vien", isDirectory: true) }

        func cleanUp() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private func makeFixture() throws -> Fixture {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("den-\(UUID().uuidString)")
        let journal = folder.appendingPathComponent("Journal", isDirectory: true)
        try FileManager.default.createDirectory(at: journal, withIntermediateDirectories: true)
        let module = LightingModule(journalDirectory: journal) { root, journal, settings in
            LightingSession(
                libraryRoot: root, journalDirectory: journal, settings: settings,
                makeTransport: { _ in nil },
                cableMonitor: DMXCableMonitor(interval: 0.05, list: { [] }, query: { _ in nil }))
        }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        return Fixture(
            environment: environment, module: module, defaults: defaults, suite: suite, folder: folder)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<500 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @Test("Mặc định tắt: mở ứng dụng, mở thư viện không dựng phiên, không tạo thư mục lighting/")
    func offByDefault() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        await fixture.module.libraryDidChange(root: fixture.library)
        fixture.module.startIfEnabled(fixture.environment)
        #expect(!fixture.module.isEnabled)
        #expect(fixture.module.session == nil)
        let lighting = fixture.library.appendingPathComponent("lighting").path
        #expect(!FileManager.default.fileExists(atPath: lighting))
    }

    @Test("Bật công tắc dựng phiên và lưu; tắt thì huỷ phiên, không còn đường gửi")
    func switchOnOff() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        await fixture.module.libraryDidChange(root: fixture.library)
        fixture.module.startIfEnabled(fixture.environment)
        fixture.module.setEnabled(true, environment: fixture.environment)
        #expect(fixture.environment.settings.value.lighting.isEnabled)
        let session = try #require(fixture.module.session)
        await waitUntil { session.phase == .running }
        #expect(session.phase == .running)
        fixture.module.setEnabled(false, environment: fixture.environment)
        #expect(fixture.module.session == nil)
        #expect(!fixture.environment.settings.value.lighting.isEnabled)
        await fixture.module.shutdown()
        #expect(session.phase == .stopped)
        #expect(session.openTransportCount == 0)
        #expect(!session.cableMonitor.isRunning)
    }

    @Test("Đổi thư viện khi đang bật: phiên cũ dừng, phiên mới dựng với thư viện mới")
    func libraryChange() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        fixture.environment.settings.value.lighting.isEnabled = true
        await fixture.module.libraryDidChange(root: fixture.library)
        fixture.module.startIfEnabled(fixture.environment)
        let first = try #require(fixture.module.session)
        await fixture.module.libraryDidChange(root: nil)
        #expect(fixture.module.session == nil)
        #expect(first.phase == .stopped)
        await fixture.module.libraryDidChange(root: fixture.folder.appendingPathComponent("khac"))
        let second = try #require(fixture.module.session)
        #expect(second !== first)
        await fixture.module.shutdown()
        #expect(second.phase == .stopped)
    }

    @Test("Sau khi thoát: đổi thư viện, công tắc không dựng lại phiên")
    func noSessionAfterShutdown() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        fixture.environment.settings.value.lighting.isEnabled = true
        await fixture.module.libraryDidChange(root: fixture.library)
        fixture.module.startIfEnabled(fixture.environment)
        await fixture.module.shutdown()
        await fixture.module.libraryDidChange(root: fixture.library)
        fixture.module.settingsDidChange()
        #expect(fixture.module.session == nil)
    }

    @Test("Chữ Cài đặt › Đèn: trạng thái dây, lựa chọn cổng, cảnh nghỉ khi thoát")
    func settingsText() {
        #expect(LightingSettingsText.status(nil, loading: false).text == "Đang mở…")
        #expect(LightingSettingsText.status(.noCable, loading: false).text == "Chưa thấy dây")
        #expect(LightingSettingsText.status(.sending("A"), loading: false).lamp == .ok)
        #expect(LightingSettingsText.status(.busy("A"), loading: false).lamp == .late)
        let port = DMXCableCandidate(name: "A1", path: "/dev/cu.usbserial-A1")
        #expect(LightingSettingsText.choiceCandidates(.needsConfirmation([port])) == [port])
        #expect(LightingSettingsText.choiceCandidates(.use(port)).isEmpty)
        let named = DMXCableCandidate(name: "A1", path: "/dev/cu.usbserial-A1", serial: "EN000001")
        #expect(LightingSettingsText.cableDetail(.use(named)).contains("số máy EN000001"))
        #expect(LightingSettingsText.switchDetail(enabled: false).hasPrefix("Đang tắt"))
        #expect(LightingSettingsText.restScene(scenes: [:], exitMode: .hold) == nil)
    }

    // MARK: - TL.5 PR 3: Giàn đèn, Nhóm đèn, Thử kênh

    @Test("Sửa giàn: thêm nhiều đèn vào giàn rỗng thì gom nhóm, Hoàn tác được; địa chỉ sai thì báo, giàn giữ nguyên")
    func rigEditing() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        await fixture.module.libraryDidChange(root: fixture.library)
        fixture.module.setEnabled(true, environment: fixture.environment)
        let session = try #require(fixture.module.session)
        await waitUntil { session.phase == .running }
        let profiles = session.controller.profiles
        let rgb = try #require(profiles[BuiltInProfiles.rgb])
        fixture.module.editRig {
            try RigEditing.addFixtures(
                to: $0, profile: rgb, modeID: rgb.modes[0].id, count: 6, universe: 1, profiles: profiles
            ).rig
        }
        #expect(session.controller.rig.fixtures.count == 6)
        #expect(session.bootstrapMessage == "Đã gom 1 nhóm: RGB (6 đèn).")
        fixture.module.undoRigEdit()
        #expect(session.controller.rig.fixtures.isEmpty)

        fixture.module.editRig { try RigTableText.addOne(to: $0, profiles: profiles) }
        #expect(session.controller.rig.fixtures.first?.name == "Đèn LED RGB 1")
        let before = session.controller.rig
        fixture.module.editRig { try RigEditing.rename($0, fixture: UUID(), to: "x") }
        #expect(fixture.module.rigEditProblem == "Không tìm thấy đèn này trong giàn.")
        #expect(session.controller.rig == before)
        await fixture.module.shutdown()
    }

    @Test("Thử kênh: mở thì Xem thử trên đèn, đèn kế đổi đèn, đóng hoặc tắt công tắc thì nhả")
    func channelTest() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        await fixture.module.libraryDidChange(root: fixture.library)
        fixture.module.setEnabled(true, environment: fixture.environment)
        let session = try #require(fixture.module.session)
        await waitUntil { session.phase == .running }
        fixture.module.openChannelTest()
        #expect(fixture.module.channelTest == nil)
        let profiles = session.controller.profiles
        let rgb = try #require(profiles[BuiltInProfiles.rgb])
        fixture.module.editRig {
            try RigEditing.addFixtures(
                to: $0, profile: rgb, modeID: rgb.modes[0].id, count: 2, universe: 1, profiles: profiles
            ).rig
        }
        fixture.module.openChannelTest()
        let first = try #require(fixture.module.channelTest)
        #expect(session.controller.state.isPreviewing)
        fixture.module.setChannelTest(.green, 300)
        #expect(fixture.module.channelTest?.level(.green) == 255)
        fixture.module.stepChannelTest(forward: true)
        #expect(fixture.module.channelTest?.fixtureID != first.fixtureID)
        fixture.module.closeChannelTest()
        #expect(fixture.module.channelTest == nil)
        #expect(!session.controller.state.isPreviewing)

        fixture.module.openChannelTest()
        fixture.module.setEnabled(false, environment: fixture.environment)
        #expect(fixture.module.channelTest == nil)
        await fixture.module.shutdown()
    }

    @Test("Chữ Giàn đèn, Nhóm đèn, Thử kênh theo mẫu")
    func rigTexts() {
        let address = DMXAddress(universe: 1, channel: 19)
        #expect(
            RigTableText.overlapText(other: "Hai màu 1", mover: "Hai màu 2", channel: address)
                == "Hai màu 1 và Hai màu 2 cùng dùng kênh 1.019. Hai đèn sẽ sáng y nhau.")
        #expect(
            RigTableText.moveTitle(mover: "Hai màu 2", to: DMXAddress(universe: 1, channel: 21))
                == "Dời Hai màu 2 sang 1.021")
        #expect(RigTableText.title(count: 18) == "Giàn đèn · 18 đèn")
        let group = FixtureGroup(name: "RGB", members: (0..<6).map { _ in HeadRef(fixtureID: UUID()) })
        #expect(GroupsText.chip(group) == "RGB · 6 đèn")
        #expect(ChannelTestText.label(name: "RGB 1", part: .red) == "RGB 1 · đỏ")
        #expect(ChannelTestText.linkWarning(.noCable) != nil)
        #expect(ChannelTestText.linkWarning(.sending("EN1")) == nil)
        let storage = LightingNote.storage(LightingStoreNote(file: "lighting/rig.json", message: "tệp hỏng"))
        #expect(LightingSettingsText.storageNotes([storage, .nothingToRestore, storage]) == [storage.message])
    }
}
