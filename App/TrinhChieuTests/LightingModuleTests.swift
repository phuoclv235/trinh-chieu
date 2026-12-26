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
        // P15: cảnh khởi đầu tên "Nghỉ" (hay tên đã dịch) vẫn được tìm khi chưa chọn cảnh.
        let rest = LightScene(name: "Nghỉ")
        let other = LightScene(name: "Giảng")
        #expect(
            LightingSettingsText.restScene(scenes: [rest.id: rest, other.id: other], exitMode: .hold)?.id == rest.id)
        let translated = LightScene(name: LightingUIText.t("Nghỉ"))
        #expect(
            LightingSettingsText.restScene(scenes: [translated.id: translated], exitMode: .hold)?.id == translated.id)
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

    // MARK: - TL.5 PR 4: ô Đèn ở Trực tiếp

    @Test("Ô Đèn: bấm cảnh nền nhớ cảnh trước, cảnh chồng bấm lại là nhả, cần tổng kẹp, Tắt đèn và Bật lại đèn")
    func liveBlock() async throws {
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
        let scenes = session.controller.state.scenes
        let bases = scenes.filter { $0.stacking == .base }
        try #require(bases.count >= 2)
        fixture.module.pressScene(bases[0].id)
        fixture.module.pressScene(bases[1].id)
        #expect(session.controller.state.base?.sceneID == bases[1].id)
        #expect(fixture.module.previousBaseName == bases[0].name)

        if let overlay = scenes.first(where: { $0.stacking == .overlay }) {
            fixture.module.pressScene(overlay.id)
            #expect(session.controller.state.overlays.contains { $0.sceneID == overlay.id })
            fixture.module.pressScene(overlay.id)
            #expect(
                !session.controller.state.overlays.contains { $0.sceneID == overlay.id && $0.releasingSince == nil })
        }
        fixture.module.setGrandMaster(1.4)
        #expect(session.controller.state.grandMaster == 1)
        fixture.module.setGrandMaster(0.6)
        #expect(session.controller.state.grandMaster == 0.6)
        fixture.module.setBlackout(true)
        #expect(session.controller.state.isBlackout)
        fixture.module.setBlackout(false)
        #expect(!session.controller.state.isBlackout)
        await fixture.module.shutdown()
    }

    @Test("Chữ ô Đèn theo mẫu")
    func liveTexts() throws {
        #expect(LightingLiveText.fadeText(elapsed: 1.2, total: 2) == "1,2 / 2 giây")
        #expect(LightingLiveText.fadeText(elapsed: 5, total: 2) == "2 / 2 giây")
        #expect(LightingLiveText.baseName(previous: "Giảng luận", current: "Thờ phượng") == "Giảng luận → Thờ phượng")
        #expect(LightingLiveText.baseName(previous: nil, current: "Thờ phượng") == "Thờ phượng")
        #expect(LightingLiveText.tileTag(stacking: .overlay, isOn: true) == "Nhả")
        #expect(LightingLiveText.tileTag(stacking: .overlay, isOn: false) == "Chồng")
        #expect(LightingLiveText.tileTag(stacking: .base, isOn: true) == nil)
        #expect(LightingLiveText.tileHelp(stacking: .base, isOn: false, fade: 2) == "Cảnh đèn nền: mờ chéo 2 giây")
        #expect(LightingLiveText.percent(0.6) == "60%")
        #expect(LightingLiveText.routeKind(.sending("EN1")) == .ok)
        #expect(LightingLiveText.routeKind(.dropped("EN1", since: Date())) == .late)
        #expect(LightingLiveText.routeKind(.noCable) == .idle)
        #expect(LightingLiveText.hasNoRoute(.noCable))
        #expect(!LightingLiveText.hasNoRoute(.ready("EN1")))
        #expect(LightingLiveText.droppedText(since: Date()).rest.hasPrefix(" Đèn giữ cảnh cuối."))

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9)))
        let old = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 8)))
        #expect(
            LightingLiveText.offerDetail(savedAt: old, now: now, calendar: calendar).hasSuffix(
                "hôm qua, quá 12 giờ nên đèn chưa tự bật."))
        let recent = now.addingTimeInterval(-3_600)
        #expect(
            LightingLiveText.offerDetail(savedAt: recent, now: now, calendar: calendar).hasSuffix(
                "Mảng Đèn vừa bật lại nên đèn chưa tự đổi."))
    }
}
