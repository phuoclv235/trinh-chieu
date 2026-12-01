import CoreModel
import Foundation
import LibraryIndex
import Testing
import ZIPFoundation

@testable import LibraryStore

/// Nghiệm thu 5 của TB.1: cảnh đầu ra tự tạo trong thư viện (`looks/<uuid>.json`): đọc, ghi khứ hồi, sửa ràng buộc
/// khi đọc, thùng rác, theo dõi thay đổi, gói mang đi.
@Suite("LibraryStore: cảnh đầu ra tự tạo")
@MainActor
struct LookStoreTests {
    static func makeLook(_ name: String = "Màn LED hội trường") -> OutputLook {
        OutputLook(
            name: name, canvasSize: PixelSize(width: 3840, height: 2160),
            regions: [
                LookRegion(component: .background),
                LookRegion(
                    component: .input(.zoomWindow), frame: UnitRect(x: 0.03, y: 0.05, width: 0.62, height: 0.62)),
                LookRegion(component: .slide, frame: UnitRect(x: 0.67, y: 0.05, width: 0.3, height: 0.9)),
                LookRegion(component: .captions, frame: UnitRect(x: 0.03, y: 0.72, width: 0.62, height: 0.2)),
            ])
    }

    static func path(_ id: UUID) -> String {
        "looks/\(id.uuidString).json"
    }

    @Test("Lưu, đóng, mở lại: cảnh giống hệt, nằm ở looks/<uuid>.json, không vào chỉ mục tìm kiếm")
    func roundTrip() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(fileExists(dir.url.appendingPathComponent("looks")))
        let look = Self.makeLook()
        store.save(look)
        #expect(store.looks[look.id] == look)
        await store.close()
        #expect(fileExists(dir.url.appendingPathComponent(Self.path(look.id))))

        let reopened = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(reopened.looks == [look.id: look])
        #expect(reopened.loadProblems.isEmpty)
        await reopened.waitForIndexing()
        #expect(await reopened.search("hoi truong", kinds: Set(IndexKind.allCases)).isEmpty)
        await reopened.close()
    }

    @Test("Tệp sai ràng buộc: sửa khi đọc, ghi log, không báo lỗi, không từ chối, tệp trên đĩa giữ nguyên")
    func repairsOnLoad() async throws {
        let dir = try TemporaryDirectory()
        var broken = Self.makeLook()
        broken.builtIn = true
        broken.regions.append(LookRegion(component: .slide))
        broken.regions[2].frame = UnitRect(x: 0.9, y: -0.2, width: 0.5, height: 0.001)
        try writeDocument(broken, to: dir.url, path: Self.path(broken.id))
        let original = try Data(contentsOf: dir.url.appendingPathComponent(Self.path(broken.id)))

        let log = InMemoryLogSink()
        var configuration = testConfiguration(clock: FakeClock())
        configuration.log = log
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: configuration)
        let look = try #require(store.looks[broken.id])
        #expect(!look.builtIn)
        #expect(look.regions.count == 4)
        #expect(look.regions.allSatisfy { $0.frame.isClamped })
        #expect(look == broken.repaired().look.with(builtIn: false))
        #expect(store.loadProblems.isEmpty)
        let warnings = log.entries.filter { $0.level == .warning && $0.message.contains(Self.path(broken.id)) }
        #expect(warnings.count == 1)
        await store.close()
        #expect(try Data(contentsOf: dir.url.appendingPathComponent(Self.path(broken.id))) == original)
    }

    @Test("Tệp hỏng vào danh sách vấn đề như tài liệu khác; mã trong tệp khác tên tệp thì bỏ qua")
    func unreadableAndMismatch() async throws {
        let dir = try TemporaryDirectory()
        let looks = try dir.child("looks")
        let bad = UUID()
        try Data("{ không phải JSON".utf8).write(to: looks.appendingPathComponent("\(bad.uuidString).json"))
        let look = Self.makeLook()
        try writeDocument(look, to: dir.url, path: Self.path(UUID()))
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        #expect(store.looks.isEmpty)
        #expect(Set(store.loadProblems.map(\.kind)) == [.unreadable, .idMismatch])
        await store.close()
    }

    @Test("Lưu sửa ràng buộc; mã của bố cục dựng sẵn thì bỏ qua (dựng sẵn không sửa, chỉ nhân bản)")
    func saveRepairsAndRejectsBuiltIn() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        var look = Self.makeLook()
        look.regions[1].opacity = 3
        store.save(look)
        #expect(store.looks[look.id]?.regions[1].opacity == 1)

        let builtIn = OutputLook.BuiltIn.textCaptions.look(canvas: .fullHD)
        store.save(builtIn)
        #expect(store.looks[builtIn.id] == nil)
        await store.close()
        #expect(!fileExists(dir.url.appendingPathComponent(Self.path(builtIn.id))))
    }

    @Test("Xoá vào thùng rác rồi khôi phục: cảnh về lại bộ nhớ và đĩa, phát thay đổi")
    func trashAndRestore() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let look = Self.makeLook()
        store.save(look)
        await store.flush()
        let ticket = try store.moveToTrash([look.id])
        #expect(ticket.entries.map(\.kind) == [.look])
        #expect(store.looks[look.id] == nil)
        #expect(!fileExists(dir.url.appendingPathComponent(Self.path(look.id))))
        try store.restore(ticket)
        #expect(store.looks[look.id] == look)
        #expect(fileExists(dir.url.appendingPathComponent(Self.path(look.id))))
        await store.close()
    }

    @Test("Tệp đổi ngoài Hệ thống: nạp lại (đã sửa ràng buộc), phát thay đổi; tệp bị xoá thì bỏ khỏi bộ nhớ")
    func watchesExternalChanges() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
        let look = Self.makeLook()
        store.save(look)
        await store.flush()
        let url = dir.url.appendingPathComponent(Self.path(look.id))

        var external = look
        external.name = "Dải LED sân khấu"
        external.regions[2].frame = UnitRect(x: 0.5, y: 0.5, width: 0.9, height: 0.9)
        try writeDocument(external, to: dir.url, path: Self.path(look.id))
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 1)
        #expect(store.looks[look.id] == external.repaired().look)

        try FileManager.default.removeItem(at: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 2)
        #expect(store.looks[look.id] == nil)
        await store.close()
    }

    @Test("Gói chương trình mang theo cảnh đầu ra; nhập vào thư viện trống; trùng mã khác nội dung thì hỏi")
    func bundleCarriesLooks() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await LibraryStore.open(
            at: try dir.child("nguon"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let look = Self.makeLook()
        source.save(look)
        let plan = ServicePlan(title: "Chúa Nhật 6/12/2026", date: "2026-12-06", plannedStart: "09:00", items: [])
        source.save(plan)
        let bundle = try dir.child("xuat").appendingPathComponent("chua-nhat.tcbundle")
        try await source.exportBundle(planID: plan.id, to: bundle)
        let paths = Set(try Archive(url: bundle, accessMode: .read).map(\.path))
        #expect(paths.contains(Self.path(look.id)))

        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let inspection = try await target.inspectBundle(at: bundle)
        #expect(inspection.looks == [look])
        #expect(inspection.conflicts.isEmpty)
        try await target.importBundle(at: bundle, resolutions: [:])
        #expect(target.looks[look.id] == look)

        var changed = look
        changed.name = "Màn LED (đã chỉnh)"
        target.save(changed)
        let again = try await target.inspectBundle(at: bundle)
        #expect(again.conflicts.map(\.kind) == [.look])
        try await target.importBundle(at: bundle, resolutions: [look.id: .keepBoth])
        #expect(target.looks.count == 2)
        #expect(target.looks[look.id] == changed)
        #expect(target.looks.values.contains { $0.name == "Màn LED hội trường (bản sao)" })
        await source.close()
        await target.close()
    }

    @Test("Nguồn nội dung trả cảnh tự tạo; setLook với cảnh tự tạo được áp")
    func providerServesLook() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let look = Self.makeLook()
        store.save(look)
        let provider = LibraryContentProvider(store: store)
        #expect(provider.look(look.id) == look)
        #expect(provider.look(UUID()) == nil)
        let controller = ShowController(
            provider: provider, sink: LastSceneSink(), resolver: SceneResolver(), log: InMemoryServiceLog(),
            clock: ManualShowClock(now: Date(timeIntervalSince1970: 1_800_000_000)))
        #expect(controller.send(.setLook(.program, lookID: look.id)) == .applied)
        await store.close()
    }
}

extension OutputLook {
    fileprivate func with(builtIn: Bool) -> OutputLook {
        var copy = self
        copy.builtIn = builtIn
        return copy
    }
}
