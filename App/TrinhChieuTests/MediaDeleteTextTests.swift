import Foundation
import LibraryStore
import Testing

@testable import TrinhChieu

@Suite("Hộp xác nhận xoá media (2026-12-20)")
struct MediaDeleteTextTests {
    @Test("Không nơi nào dùng: nói rõ, kèm cách lấy lại")
    func unused() {
        let text = MediaDeleteText.message(references: [])
        #expect(text.hasPrefix("Không nơi nào đang dùng media này."))
        #expect(text.contains("⌘Z"))
    }

    @Test("Đang dùng: tối đa 3 tên, bỏ trùng, còn lại đếm")
    func used() {
        let references = ["Chúa Nhật", "Bài A", "Chúa Nhật", "Bài B", "Bài C", "Bài D"].map {
            MediaReference(owner: .presentation, title: $0)
        }
        let text = MediaDeleteText.message(references: references)
        #expect(text.hasPrefix("Đang dùng ở: Chúa Nhật, Bài A, Bài B và 2 chỗ khác."))
        #expect(MediaDeleteText.title("logo.png") == "Xoá “logo.png” khỏi thư viện?")
    }
}

@Suite("Ngăn Thùng rác ở khung Media (2026-12-29)")
struct MediaTrashTextTests {
    @Test("Ngày xoá: Hôm nay, Hôm qua kèm giờ; xa hơn chỉ ngày")
    func when() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 17)))
        let today = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9, minute: 5)))
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        let older = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 8)))
        #expect(MediaTrashText.when(today, now: now, calendar: calendar).hasPrefix("Hôm nay, "))
        #expect(MediaTrashText.when(yesterday, now: now, calendar: calendar).hasPrefix("Hôm qua, "))
        #expect(MediaTrashText.when(older, now: now, calendar: calendar).contains("20"))
    }

    @Test("Thời lượng: phút:giây, quá một giờ thì giờ:phút:giây")
    func duration() {
        #expect(MediaTrashText.duration(118) == "1:58")
        #expect(MediaTrashText.duration(3_725) == "1:02:05")
        #expect(MediaTrashText.duration(-3) == "0:00")
    }
}
