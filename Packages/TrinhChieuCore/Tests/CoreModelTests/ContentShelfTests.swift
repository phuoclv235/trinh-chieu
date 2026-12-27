import Foundation
import Testing

@testable import CoreModel

/// Lịch cố định múi giờ Việt Nam (không đổi giờ mùa hè) để test không phụ thuộc máy.
func vietnamCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? TimeZone(secondsFromGMT: 7 * 3600)!
    return calendar
}

/// Giờ địa phương `yyyy-MM-dd HH:mm` theo `calendar`.
func localDate(_ text: String, _ calendar: Calendar = vietnamCalendar()) -> Date {
    let parts = text.split(whereSeparator: { $0 == "-" || $0 == " " || $0 == ":" }).compactMap { Int($0) }
    let components = DateComponents(
        year: parts[0], month: parts[1], day: parts[2], hour: parts.count > 3 ? parts[3] : 0,
        minute: parts.count > 4 ? parts[4] : 0)
    return calendar.date(from: components)!
}

private func item(
    _ n: Int, _ title: String, kind: PresentationKind = .generic, tags: [String] = [],
    category: PresentationCategory? = nil, pinned: Bool = false, modified: String
) -> ContentShelfItem {
    ContentShelfItem(
        id: fixedID(n), kind: kind, title: title, tags: tags, category: category, pinned: pinned,
        modifiedAt: localDate(modified))
}

@Suite("T1.26: đoán loại nội dung")
struct ContentClassifierTests {
    @Test("Đoán theo tên không dấu và thẻ")
    func suggests() {
        #expect(ContentClassifier.suggest(title: "Thông báo Chúa Nhật 13/12", tags: []) == .announcement)
        #expect(ContentClassifier.suggest(title: "THÔNG-BÁO tuần", tags: []) == .announcement)
        #expect(ContentClassifier.suggest(title: "Bài giảng Giăng 1", tags: []) == .sermon)
        #expect(ContentClassifier.suggest(title: "Giảng luận Rô-ma", tags: []) == .sermon)
        #expect(ContentClassifier.suggest(title: "Sứ điệp Giáng Sinh", tags: []) == .sermon)
        #expect(ContentClassifier.suggest(title: "Vòng chờ", tags: [PreServiceLoop.tag]) == .talk)
        #expect(ContentClassifier.suggest(title: "Báo cáo ban Thanh niên", tags: []) == nil)
    }

    @Test("Trường đã ghi thắng loại đoán; bài hát không có loại")
    func storedWins() {
        let stored = ContentClassifier.classify(item(1, "Thông báo", category: .sermon, modified: "2026-12-01"))
        #expect(stored == ContentClassification(category: .sermon, categoryIsSuggested: false, pinned: false))
        let guessed = ContentClassifier.classify(item(2, "Thông báo", modified: "2026-12-01"))
        #expect(guessed == ContentClassification(category: .announcement, categoryIsSuggested: true, pinned: false))
        let loop = ContentClassifier.classify(item(3, "Vòng", tags: [PreServiceLoop.tag], modified: "2026-12-01"))
        #expect(loop.pinned && loop.category == .talk)
        let song = ContentClassifier.classify(item(4, "Thông báo", kind: .song, pinned: true, modified: "2026-12-01"))
        #expect(song == ContentClassification(category: nil, categoryIsSuggested: false, pinned: false))
    }
}

@Suite("T1.26: kệ Nội dung xếp theo tuần")
struct ContentShelfTests {
    let calendar = vietnamCalendar()
    /// Thứ Sáu 18/12/2026; Chúa Nhật sắp tới 20/12; Tuần này từ thứ Hai 14/12.
    let now = localDate("2026-12-18 10:00")

    @Test("Chúa Nhật sắp tới và đầu tuần, qua nửa đêm Chúa Nhật")
    func sundayBoundaries() {
        #expect(ContentShelf.upcomingSunday(now: now, calendar: calendar) == localDate("2026-12-20"))
        #expect(ContentShelf.weekStart(now: now, calendar: calendar) == localDate("2026-12-14"))
        let sundayNight = localDate("2026-12-20 23:59")
        #expect(ContentShelf.upcomingSunday(now: sundayNight, calendar: calendar) == localDate("2026-12-20"))
        let mondayMidnight = localDate("2026-12-21 00:00")
        #expect(ContentShelf.upcomingSunday(now: mondayMidnight, calendar: calendar) == localDate("2026-12-27"))
        #expect(ContentShelf.weekStart(now: mondayMidnight, calendar: calendar) == localDate("2026-12-21"))
        // Bộ của Chúa Nhật 20/12 sang thứ Hai thành "Tuần trước".
        let anchor = localDate("2026-12-20")
        #expect(ContentShelf.groupKind(for: anchor, now: sundayNight, calendar: calendar) == .thisWeek)
        #expect(ContentShelf.groupKind(for: anchor, now: mondayMidnight, calendar: calendar) == .lastWeek)
    }

    @Test("Ngày đổi giờ mùa hè không làm lệch Chúa Nhật")
    func daylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        // Chúa Nhật 8/3/2026 đồng hồ nhảy từ 2:00 lên 3:00.
        let saturday = localDate("2026-03-07 23:30", calendar)
        let sunday = ContentShelf.upcomingSunday(now: saturday, calendar: calendar)
        #expect(calendar.component(.day, from: sunday) == 8)
        #expect(calendar.component(.hour, from: sunday) == 0)
        let start = ContentShelf.weekStart(now: saturday, calendar: calendar)
        #expect(calendar.component(.day, from: start) == 2)
        #expect(calendar.component(.weekday, from: start) == 2)
    }

    @Test("Nhóm theo thứ tự, Giữ lâu dài bất kể ngày, bài hát bị bỏ")
    func groupsInOrder() {
        let items = [
            item(1, "Thông báo Chúa Nhật 20/12", modified: "2026-12-17"),
            item(2, "Ánh sáng thật", category: .sermon, modified: "2026-12-10"),
            item(3, "Giới thiệu Hội Thánh", category: .talk, pinned: true, modified: "2026-01-01"),
            item(4, "Thông báo Chúa Nhật 13/12", modified: "2026-12-13"),
            item(5, "Thông báo Chúa Nhật 29/11", modified: "2026-11-29"),
            item(6, "Báo cáo quý 3", modified: "2026-10-11"),
            item(7, "Chúa ở cùng", kind: .song, modified: "2026-12-17"),
        ]
        // Bài giảng 2 sửa từ 10/12 nhưng có trong chương trình 20/12: mốc là ngày chương trình.
        let plans = [ContentShelfPlan(date: "2026-12-20", presentationIDs: [fixedID(2), fixedID(1)])]
        let groups = ContentShelf.groups(items: items, plans: plans, now: now, calendar: calendar)
        #expect(groups.map(\.kind) == [.thisWeek, .pinned, .lastWeek, .thisMonth, .older])
        #expect(groups[0].entries.map(\.id) == [fixedID(1), fixedID(2)])
        #expect(groups[0].entries.allSatisfy { $0.inPlan })
        #expect(groups[1].entries.map(\.id) == [fixedID(3)])
        #expect(groups[2].entries.map(\.id) == [fixedID(4)])
        #expect(groups[3].entries.map(\.id) == [fixedID(5)])
        #expect(groups[4].entries.map(\.id) == [fixedID(6)])
        #expect(ContentShelf.cleanupCandidates(groups) == [fixedID(6)])
        #expect(!groups.flatMap(\.entries).contains { $0.id == fixedID(7) })
    }

    @Test("Chỉ có lịch đã qua: lịch gần nhất làm mốc; ngày chương trình sai dạng bị bỏ")
    func nearestPlan() {
        let items = [item(1, "Bài giảng", modified: "2026-01-01")]
        let plans = [
            ContentShelfPlan(date: "2026-10-04", presentationIDs: [fixedID(1)]),
            ContentShelfPlan(date: "2026-12-13", presentationIDs: [fixedID(1)]),
            ContentShelfPlan(date: "hỏng", presentationIDs: [fixedID(1)]),
            ContentShelfPlan(date: "2026-02-31", presentationIDs: [fixedID(1)]),
        ]
        let groups = ContentShelf.groups(items: items, plans: plans, now: now, calendar: calendar)
        #expect(groups.map(\.kind) == [.lastWeek])
        #expect(groups[0].entries[0].anchor == localDate("2026-12-13"))
        #expect(ContentShelf.planDate("2026-02-31", calendar: calendar) == nil)
    }

    @Test("Lịch sắp tới luôn thắng lịch đã qua dù xa hơn: nằm ở Tuần này, không bị gợi ý Dọn (R16, Phuoc chọn A)")
    func upcomingPlanWins() {
        let items = [item(1, "Bài giảng", modified: "2026-01-01"), item(2, "Thông báo", modified: "2026-01-01")]
        let plans = [
            ContentShelfPlan(date: "2026-10-04", presentationIDs: [fixedID(1), fixedID(2)]),
            ContentShelfPlan(date: "2027-03-07", presentationIDs: [fixedID(1)]),
            ContentShelfPlan(date: "2027-02-07", presentationIDs: [fixedID(1)]),
        ]
        let groups = ContentShelf.groups(items: items, plans: plans, now: now, calendar: calendar)
        #expect(groups.map(\.kind) == [.thisWeek, .older])
        #expect(groups[0].entries.map(\.id) == [fixedID(1)])
        #expect(groups[0].entries[0].anchor == localDate("2027-02-07"))
        #expect(groups[0].entries[0].inPlan)
        #expect(ContentShelf.cleanupCandidates(groups) == [fixedID(2)])
    }

    @Test("Trong nhóm: Thông báo, Bài giảng, Trình bày, Khác rồi theo tên không dấu; lọc theo loại")
    func sortingAndFilter() {
        let items = [
            item(1, "Zeta", modified: "2026-12-17"),
            item(2, "Đêm Giáng Sinh", category: .talk, modified: "2026-12-17"),
            item(3, "Bài giảng B", modified: "2026-12-17"),
            item(4, "Ánh sáng", category: .sermon, modified: "2026-12-17"),
            item(5, "Thông báo", modified: "2026-12-17"),
            item(6, "Danh sách", category: .talk, modified: "2026-12-17"),
        ]
        let groups = ContentShelf.groups(items: items, plans: [], now: now, calendar: calendar)
        #expect(groups[0].entries.map(\.id) == [5, 4, 3, 6, 2, 1].map(fixedID))
        let talks = ContentShelf.groups(items: items, plans: [], now: now, calendar: calendar, category: .talk)
        #expect(talks.flatMap(\.entries).map(\.id) == [6, 2].map(fixedID))
    }
}

@Suite("T1.26: tạo, nhân bản, đổi loại")
struct ContentEditsTests {
    let calendar = vietnamCalendar()
    let now = localDate("2026-12-18 10:00")

    @Test("Bộ mới mang loại và tên với ngày Chúa Nhật sắp tới")
    func newContent() {
        let notice = Presentation.newContent(category: .announcement, now: now, calendar: calendar)
        #expect(notice.title == "Thông báo Chúa Nhật 20/12")
        #expect(notice.kind == .generic && notice.category == .announcement && !notice.pinned)
        #expect(
            Presentation.newContent(category: nil, now: now, calendar: calendar).title == "Nội dung Chúa Nhật 20/12")
        let early = localDate("2027-01-02 09:00")
        #expect(
            Presentation.defaultContentTitle(category: .sermon, now: early, calendar: calendar)
                == "Bài giảng Chúa Nhật 03/01")
        #expect(Presentation.newContent(category: .talk, title: "Riêng", now: now).title == "Riêng")
    }

    @Test("Nhân bản cho tuần này: mã mới, ngày mới, bỏ Giữ lâu dài, thứ tự hát theo đoạn mới")
    func duplicate() {
        var original = Presentation.newContent(
            category: .sermon, title: "Ánh sáng thật · Chúa Nhật 13/12", now: localDate("2026-12-10"),
            calendar: calendar)
        original.pinned = true
        let arrangement = Arrangement(name: "A", groupIDs: original.groups.map(\.id))
        original.arrangements = [arrangement]
        original.activeArrangementID = arrangement.id
        let copy = original.duplicatedForThisWeek(id: fixedID(77), now: now, calendar: calendar)
        #expect(copy.id == fixedID(77))
        #expect(copy.title == "Ánh sáng thật · Chúa Nhật 20/12")
        #expect(copy.category == .sermon && !copy.pinned)
        #expect(copy.createdAt == now && copy.modifiedAt == now)
        #expect(copy.groups.count == original.groups.count)
        #expect(Set(copy.groups.map(\.id)).isDisjoint(with: original.groups.map(\.id)))
        let oldSlides = Set(original.groups.flatMap(\.slides).map(\.id))
        #expect(copy.groups.flatMap { $0.slides }.allSatisfy { !oldSlides.contains($0.id) })
        #expect(copy.arrangements[0].groupIDs == copy.groups.map(\.id))
        #expect(copy.activeArrangementID == copy.arrangements[0].id)
    }

    @Test(
        "Đổi ngày trong tên",
        arguments: [
            ("Thông báo Chúa Nhật 13/12", "Thông báo Chúa Nhật 20/12"),
            ("Thông báo 6/12 (bản 2)", "Thông báo 20/12 (bản 2)"),
            ("Bánh hằng sống · Giăng 6", "Bánh hằng sống · Giăng 6 · Chúa Nhật 20/12"),
            ("Lịch 1/2/2026", "Lịch 1/2/2026 · Chúa Nhật 20/12"),
            ("Giăng 1:1-14", "Giăng 1:1-14 · Chúa Nhật 20/12"),
            ("", "Chúa Nhật 20/12"),
        ])
    func retitle(pair: (String, String)) {
        #expect(Presentation.retitled(pair.0, sunday: "20/12") == pair.1)
    }

    @Test("Đổi loại chỉ với Nội dung; Chuyển thành Bài hát bỏ loại và thêm thứ tự hát")
    func categoryAndConvert() {
        var content = Presentation.newContent(category: .talk, now: now, calendar: calendar)
        content.pinned = true
        content.setCategory(.announcement)
        #expect(content.category == .announcement)
        content.convertToSong()
        #expect(content.kind == .song && content.category == nil && !content.pinned)
        #expect(content.song == SongInfo())
        #expect(content.arrangements.count == 1)
        #expect(content.activeArrangementID == content.arrangements[0].id)
        #expect(content.orderedGroups().map(\.id) == content.groups.map(\.id))
        content.setCategory(.sermon)
        #expect(content.category == nil)
    }

    @Test("Bộ từ loạt ảnh mặc định là Trình bày")
    func imagesAreTalks() {
        #expect(Presentation.fromImages([], title: "Ảnh").category == .talk)
    }
}
