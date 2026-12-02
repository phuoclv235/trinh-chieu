import CoreModel
import Foundation
import Testing
import ZIPFoundation

@testable import LibraryStore

/// Thao tác nhanh trong thư viện (`macros/<uuid>.json`, TD.4 PR 1): đọc, ghi, thùng rác, theo dõi, gói.
@Suite("LibraryStore: Thao tác nhanh")
@MainActor
struct MacroStoreTests {
    static func makeMacro(_ name: String = "Bắt đầu giảng") -> Macro {
        Macro(
            name: name,
            steps: [
                .setLook(.program, lookID: OutputLook.BuiltIn.textCaptions.id), .stopAudio(fade: 2),
                .setTimer(1, .countdown(duration: 1_800)), .startTimer(1),
            ])
    }

    static func path(_ id: UUID) -> String {
        "macros/\(id.uuidString).json"
    }

    @Test("Lưu, đóng, mở lại: giống hệt, ở macros/<uuid>.json")
    func roundTrip() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(fileExists(dir.url.appendingPathComponent("macros")))
        let macro = Self.makeMacro()
        store.save(macro)
        #expect(store.macros[macro.id] == macro)
        #expect(store.documentKind(of: macro.id) == .macro)
        await store.close()
        #expect(fileExists(dir.url.appendingPathComponent(Self.path(macro.id))))

        let reopened = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(reopened.macros == [macro.id: macro])
        #expect(reopened.loadProblems.isEmpty)
        await reopened.close()
    }

    @Test("Tệp hỏng vào danh sách vấn đề; mã trong tệp khác tên tệp thì bỏ qua")
    func unreadableAndMismatch() async throws {
        let dir = try TemporaryDirectory()
        let folder = try dir.child("macros")
        try Data("{ không phải JSON".utf8).write(to: folder.appendingPathComponent("\(UUID().uuidString).json"))
        try writeDocument(Self.makeMacro(), to: dir.url, path: Self.path(UUID()))
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        #expect(store.macros.isEmpty)
        #expect(Set(store.loadProblems.map(\.kind)) == [.unreadable, .idMismatch])
        await store.close()
    }

    @Test("Xoá vào thùng rác rồi khôi phục")
    func trashAndRestore() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let macro = Self.makeMacro()
        store.save(macro)
        await store.flush()
        let ticket = try store.moveToTrash([macro.id])
        #expect(ticket.entries.map(\.kind) == [.macro])
        #expect(store.macros[macro.id] == nil)
        #expect(!fileExists(dir.url.appendingPathComponent(Self.path(macro.id))))
        try store.restore(ticket)
        #expect(store.macros[macro.id] == macro)
        await store.close()
    }

    @Test("Tệp đổi ngoài Hệ thống: nạp lại; tệp bị xoá thì bỏ khỏi bộ nhớ")
    func watchesExternalChanges() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
        let macro = Self.makeMacro()
        store.save(macro)
        await store.flush()
        let url = dir.url.appendingPathComponent(Self.path(macro.id))

        var external = macro
        external.name = "Bắt đầu giảng (máy khác sửa)"
        try writeDocument(external, to: dir.url, path: Self.path(macro.id))
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 1)
        #expect(store.macros[macro.id] == external)

        try FileManager.default.removeItem(at: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 2)
        #expect(store.macros[macro.id] == nil)
        await store.close()
    }

    @Test("Gói chương trình không mang Thao tác nhanh")
    func bundleSkipsMacros() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: try dir.child("nguon"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        store.save(Self.makeMacro())
        let plan = ServicePlan(title: "Chúa Nhật", date: "2026-12-06")
        store.save(plan)
        let bundle = try dir.child("xuat").appendingPathComponent("chua-nhat.tcbundle")
        try await store.exportBundle(planID: plan.id, to: bundle)
        let paths = Set(try Archive(url: bundle, accessMode: .read).map(\.path))
        #expect(!paths.contains { $0.hasPrefix("macros/") })
        await store.close()
    }
}
