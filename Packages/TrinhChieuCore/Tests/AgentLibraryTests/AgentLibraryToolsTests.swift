import AgentLink
import CoreModel
import Foundation
import LibraryStore
import Testing

@testable import AgentLibrary

/// Thư viện tạm cho từng test (xoá khi xong). Ghi đĩa hoãn rất lâu: test chỉ đọc bộ nhớ.
@MainActor
private final class Fixture {
    let url: URL
    let library: LibraryStore
    let tools: AgentLibraryTools
    var changes: [AgentLibraryTools.Change] = []

    init() async throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "AgentLibraryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        library = try await LibraryStore.open(
            at: url, fileWatcher: NoFileWatching(),
            configuration: LibraryStoreConfiguration(writeDelay: .seconds(3_600)))
        // "Hôm nay" cố định 20/12/2026 trưa giờ máy: chương trình mẫu ngày 27/12 nằm trong 30 ngày tới.
        let today = Fixture.noon(2026, 12, 20)
        tools = AgentLibraryTools(library: library, bible: nil, defaultTranslation: { "vi1925" }, now: { today })
        tools.onChange = { [unowned self] in self.changes.append($0) }
    }

    nonisolated static func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    func close() async {
        await library.close()
        try? FileManager.default.removeItem(at: url)
    }

    func song(_ title: String) async -> UUID {
        let outcome = await tools.run(.createSong(title: title, lyrics: "Câu một\nCâu hai\n\nĐiệp khúc", author: nil))
        return UUID(uuidString: outcome.structured["id"]?.stringValue ?? "")!
    }

    func plan() async -> UUID {
        let outcome = await tools.run(.createPlan(title: "Buổi nhóm Chúa Nhật", date: "2026-12-27", start: "09:00"))
        return UUID(uuidString: outcome.structured["id"]?.stringValue ?? "")!
    }
}

@MainActor
@Suite("AgentLibraryTools: công cụ thư viện của Kết nối Claude (TY.1 PR 2)")
struct AgentLibraryToolsTests {
    @Test("Tạo bài mới: là bài hát, có trang, có tác giả, báo thay đổi")
    func createSong() async throws {
        let fixture = try await Fixture()
        let outcome = await fixture.tools.run(
            .createSong(title: "Bài thử", lyrics: "Dòng một\nDòng hai\n\nDòng ba", author: "Tác giả mẫu"))
        #expect(!outcome.isError)
        let id = try #require(UUID(uuidString: outcome.structured["id"]?.stringValue ?? ""))
        let song = try #require(fixture.library.presentations[id])
        #expect(song.kind == .song)
        #expect(song.song?.authors == ["Tác giả mẫu"])
        #expect(fixture.changes == [.songCreated(id)])
        let read = await fixture.tools.run(.getSong(id: id))
        #expect(read.structured["title"]?.stringValue == "Bài thử")
        #expect((read.structured["sections"]?.arrayValue?.count ?? 0) >= 1)
        await fixture.close()
    }

    @Test("Bài mới thiếu lời: từ chối, không lưu gì")
    func createSongEmpty() async throws {
        let fixture = try await Fixture()
        let before = fixture.library.presentations.count
        let outcome = await fixture.tools.run(.createSong(title: "Bài", lyrics: "  \n", author: nil))
        #expect(outcome.isError)
        #expect(fixture.library.presentations.count == before)
        #expect(fixture.changes.isEmpty)
        await fixture.close()
    }

    @Test("Tạo chương trình, thêm mục đúng chỗ, trả mục vừa thêm")
    func addItems() async throws {
        let fixture = try await Fixture()
        let songID = await fixture.song("Cảm tạ")
        let planID = await fixture.plan()
        let outcome = await fixture.tools.run(
            .addPlanItems(
                planID: planID,
                items: [
                    .header(title: "Thờ phượng", minutes: 15), .song(id: songID, minutes: 5), .note(text: "Ghi chú"),
                ],
                position: nil))
        #expect(!outcome.isError)
        #expect(outcome.addedItems.count == 3)
        let plan = try #require(fixture.library.plans[planID])
        #expect(plan.items.count == 3)
        #expect(plan.items[1].plannedDuration == 300)
        let rows = outcome.structured["items"]?.arrayValue ?? []
        #expect(rows[1]["kind"]?.stringValue == "song")
        #expect(rows[1]["title"]?.stringValue == "Cảm tạ")
        await fixture.close()
    }

    @Test("Một mục hỏng: không thêm mục nào (cả gói hay không gì)")
    func addItemsAtomic() async throws {
        let fixture = try await Fixture()
        let planID = await fixture.plan()
        let outcome = await fixture.tools.run(
            .addPlanItems(
                planID: planID, items: [.header(title: "A", minutes: nil), .song(id: UUID(), minutes: nil)],
                position: 0))
        #expect(outcome.isError)
        #expect(fixture.library.plans[planID]?.items.isEmpty == true)
        await fixture.close()
    }

    @Test("Địa chỉ Kinh Thánh lạ: từ chối; hợp lệ: ghi địa chỉ chuẩn và bản dịch mặc định")
    func scriptureItem() async throws {
        let fixture = try await Fixture()
        let planID = await fixture.plan()
        let bad = await fixture.tools.run(
            .addPlanItems(
                planID: planID, items: [.scripture(reference: "xyz", translation: nil, minutes: nil)], position: nil))
        #expect(bad.isError)
        let good = await fixture.tools.run(
            .addPlanItems(
                planID: planID, items: [.scripture(reference: "gi 3 16", translation: nil, minutes: nil)],
                position: nil))
        #expect(!good.isError)
        guard case .scripture(let item) = fixture.library.plans[planID]?.items.first else {
            Issue.record("Không có mục Kinh Thánh")
            await fixture.close()
            return
        }
        #expect(item.translation == "vi1925")
        #expect(item.reference.contains("3:16"))
        await fixture.close()
    }

    @Test("Dời và gỡ mục; chương trình không có: not-found")
    func moveRemove() async throws {
        let fixture = try await Fixture()
        let planID = await fixture.plan()
        _ = await fixture.tools.run(
            .addPlanItems(
                planID: planID, items: [.header(title: "A", minutes: nil), .header(title: "B", minutes: nil)],
                position: nil))
        let items = try #require(fixture.library.plans[planID]?.items)
        _ = await fixture.tools.run(.movePlanItem(planID: planID, itemID: items[1].id, position: 0))
        #expect(fixture.library.plans[planID]?.items.first?.id == items[1].id)
        _ = await fixture.tools.run(.removePlanItem(planID: planID, itemID: items[0].id))
        #expect(fixture.library.plans[planID]?.items.map(\.id) == [items[1].id])
        let missing = await fixture.tools.run(.getPlan(id: UUID()))
        #expect(missing.structured["reason"]?.stringValue == "not-found")
        await fixture.close()
    }

    @Test("Liệt kê chương trình theo khoảng ngày")
    func listPlans() async throws {
        let fixture = try await Fixture()
        _ = await fixture.plan()
        _ = await fixture.tools.run(.createPlan(title: "Cũ", date: "2026-01-04", start: nil))
        let outcome = await fixture.tools.run(.listPlans(from: "2026-12-01", to: nil))
        let titles = outcome.structured["plans"]?.arrayValue?.compactMap { $0["title"]?.stringValue } ?? []
        #expect(titles.contains("Buổi nhóm Chúa Nhật"))
        #expect(!titles.contains("Cũ"))
        await fixture.close()
    }

    @Test("list_plans không ngày: chỉ hôm nay tới 30 ngày tới, không lấy chương trình các năm trước (K17)")
    func listPlansDefaultWindow() async throws {
        let fixture = try await Fixture()
        _ = await fixture.plan()
        _ = await fixture.tools.run(.createPlan(title: "Cũ", date: "2026-01-04", start: nil))
        _ = await fixture.tools.run(.createPlan(title: "Xa", date: "2027-03-01", start: nil))
        _ = await fixture.tools.run(.createPlan(title: "Hôm qua", date: "2026-12-19", start: nil))
        _ = await fixture.tools.run(.createPlan(title: "Hôm nay", date: "2026-12-20", start: nil))
        let outcome = await fixture.tools.run(.listPlans(from: nil, to: nil))
        let titles = Set(outcome.structured["plans"]?.arrayValue?.compactMap { $0["title"]?.stringValue } ?? [])
        #expect(titles == ["Buổi nhóm Chúa Nhật", "Hôm nay"])
        #expect(AgentLibraryTools.dayString(Fixture.noon(2026, 12, 20), offsetDays: 30) == "2027-01-19")
        await fixture.close()
    }

    @Test("Không có Kinh Thánh: get_scripture báo unavailable, không sập")
    func noBible() async throws {
        let fixture = try await Fixture()
        let outcome = await fixture.tools.run(.getScripture(reference: "Giăng 3:16", translation: nil))
        #expect(outcome.structured["reason"]?.stringValue == "unavailable")
        await fixture.close()
    }

    @Test("Công cụ trình chiếu không thuộc thư viện")
    func handles() {
        #expect(!AgentLibraryTools.handles(.preview(.song(id: UUID()))))
        #expect(!AgentLibraryTools.handles(.goLive(slideIndex: 0)))
        #expect(!AgentLibraryTools.handles(.getStatus))
        #expect(AgentLibraryTools.handles(.searchLibrary(query: "a", kinds: [], limit: 1)))
    }
}
