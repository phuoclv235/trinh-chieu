import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Kệ Nội dung: dòng thư viện và tên loại (T1.26)")
@MainActor struct ContentShelfRowTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Dòng nhóm Giữ lâu dài ghi Giữ lâu dài; nhóm khác ghi ngày; biểu tượng theo loại")
    func entryRow() {
        let id = UUID()
        let pinned = ContentShelfEntry(
            id: id, title: "Giới thiệu Hội Thánh",
            classification: ContentClassification(category: .talk, categoryIsSuggested: false, pinned: true),
            anchor: now, inPlan: false)
        let row = EditorLibraryPane.row(for: pinned, group: .pinned)
        #expect(row.kindLabel == "Giữ lâu dài")
        #expect(row.leading == .symbol(ContentKindStyle.symbol(.talk)))
        #expect(row.presentationID == id)
        let weekly = ContentShelfEntry(
            id: UUID(), title: "Thông báo",
            classification: ContentClassification(category: .announcement, categoryIsSuggested: true, pinned: false),
            anchor: now, inPlan: true)
        let dated = EditorLibraryPane.row(for: weekly, group: .thisWeek)
        #expect(dated.kindLabel == ContentKindStyle.dayMonth(now))
        #expect(dated.subtitle.contains("trong chương trình"))
    }

    @Test("Tên và biểu tượng mỗi loại khác nhau; không loại là Khác")
    func styles() {
        let kinds: [PresentationCategory?] = [.announcement, .sermon, .talk, nil]
        #expect(Set(kinds.map(ContentKindStyle.name)).count == 4)
        #expect(Set(kinds.map(ContentKindStyle.symbol)).count == 4)
        #expect(ContentKindStyle.name(nil) == "Khác")
    }

    @Test("Ngày ngắn dd/MM")
    func dayMonth() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9)) ?? now
        #expect(ContentKindStyle.dayMonth(date, calendar: calendar) == "20/12")
    }
}
