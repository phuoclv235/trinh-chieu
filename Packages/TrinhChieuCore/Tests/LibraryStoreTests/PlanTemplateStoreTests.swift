import CoreModel
import Foundation
import LibraryIndex
import Testing
import ZIPFoundation

@testable import LibraryStore

/// Chương trình mẫu trong thư viện (`plan-templates/<uuid>.json`, TD.1 PR 1): đọc, ghi, thùng rác, theo dõi, gói.
@Suite("LibraryStore: chương trình mẫu")
@MainActor
struct PlanTemplateStoreTests {
    static func makeTemplate(_ name: String = "Chúa Nhật Hội Thánh") -> PlanTemplate {
        PlanTemplate(
            name: name, plannedStart: "09:00",
            items: [
                .header(PlanHeaderItem(title: "Ca ngợi", plannedDuration: 1_200)),
                .note(PlanNoteItem(text: "Bài hát", plannedDuration: 300)),
            ])
    }

    static func path(_ id: UUID) -> String {
        "plan-templates/\(id.uuidString).json"
    }

    @Test("Lưu, đóng, mở lại: mẫu giống hệt, ở plan-templates/<uuid>.json, không vào chỉ mục tìm kiếm")
    func roundTrip() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(fileExists(dir.url.appendingPathComponent("plan-templates")))
        let template = Self.makeTemplate()
        store.save(template)
        #expect(store.planTemplates[template.id] == template)
        #expect(store.plans.isEmpty)
        await store.close()
        #expect(fileExists(dir.url.appendingPathComponent(Self.path(template.id))))

        let reopened = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(reopened.planTemplates == [template.id: template])
        #expect(reopened.plans.isEmpty)
        #expect(reopened.loadProblems.isEmpty)
        await reopened.waitForIndexing()
        #expect(await reopened.search("hoi thanh", kinds: Set(IndexKind.allCases)).isEmpty)
        await reopened.close()
    }

    @Test("Mã của mẫu dựng sẵn thì bỏ qua khi lưu")
    func rejectsBuiltIn() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let builtIn = PlanTemplate.builtIns[0]
        store.save(builtIn)
        #expect(store.planTemplates.isEmpty)
        await store.close()
        #expect(!fileExists(dir.url.appendingPathComponent(Self.path(builtIn.id))))
    }

    @Test("Tệp hỏng vào danh sách vấn đề; mã trong tệp khác tên tệp thì bỏ qua")
    func unreadableAndMismatch() async throws {
        let dir = try TemporaryDirectory()
        let folder = try dir.child("plan-templates")
        try Data("{ không phải JSON".utf8).write(to: folder.appendingPathComponent("\(UUID().uuidString).json"))
        try writeDocument(Self.makeTemplate(), to: dir.url, path: Self.path(UUID()))
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        #expect(store.planTemplates.isEmpty)
        #expect(Set(store.loadProblems.map(\.kind)) == [.unreadable, .idMismatch])
        await store.close()
    }

    @Test("Xoá vào thùng rác rồi khôi phục: mẫu về lại bộ nhớ và đĩa")
    func trashAndRestore() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let template = Self.makeTemplate()
        store.save(template)
        await store.flush()
        let ticket = try store.moveToTrash([template.id])
        #expect(ticket.entries.map(\.kind) == [.planTemplate])
        #expect(store.planTemplates[template.id] == nil)
        #expect(!fileExists(dir.url.appendingPathComponent(Self.path(template.id))))
        try store.restore(ticket)
        #expect(store.planTemplates[template.id] == template)
        #expect(fileExists(dir.url.appendingPathComponent(Self.path(template.id))))
        await store.close()
    }

    @Test("Tệp đổi ngoài Hệ thống: nạp lại; tệp bị xoá thì bỏ khỏi bộ nhớ")
    func watchesExternalChanges() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
        let template = Self.makeTemplate()
        store.save(template)
        await store.flush()
        let url = dir.url.appendingPathComponent(Self.path(template.id))

        var external = template
        external.name = "Chúa Nhật (máy khác sửa)"
        try writeDocument(external, to: dir.url, path: Self.path(template.id))
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 1)
        #expect(store.planTemplates[template.id] == external)

        try FileManager.default.removeItem(at: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 2)
        #expect(store.planTemplates[template.id] == nil)
        await store.close()
    }

    @Test("Gói chương trình không mang mẫu; chương trình tạo từ mẫu đi theo gói như thường")
    func bundleSkipsTemplates() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: try dir.child("nguon"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        let template = Self.makeTemplate()
        store.save(template)
        let plan = template.makePlan(title: template.defaultTitle(date: "2026-12-06"), date: "2026-12-06")
        store.save(plan)
        let bundle = try dir.child("xuat").appendingPathComponent("chua-nhat.tcbundle")
        try await store.exportBundle(planID: plan.id, to: bundle)
        let paths = Set(try Archive(url: bundle, accessMode: .read).map(\.path))
        #expect(paths.contains("plans/\(plan.id.uuidString).json"))
        #expect(!paths.contains { $0.hasPrefix("plan-templates/") })
        await store.close()
    }

    @Test("Tạo chương trình từ mẫu của thư viện rồi lưu: là chương trình thường, mẫu không đổi")
    func planFromTemplate() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let template = Self.makeTemplate()
        store.save(template)
        let plan = template.makePlan(title: template.defaultTitle(date: "2026-12-06"), date: "2026-12-06")
        store.save(plan)
        #expect(store.plans[plan.id]?.title == "Chúa Nhật Hội Thánh 06/12/2026")
        #expect(store.planTemplates[template.id] == template)
        #expect(store.documentKind(of: plan.id) == .plan)
        #expect(store.documentKind(of: template.id) == .planTemplate)
        await store.close()
    }
}
