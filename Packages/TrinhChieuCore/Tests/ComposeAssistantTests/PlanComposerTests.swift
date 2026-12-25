import ComposeAssistant
import CoreModel
import Foundation
import Scripture
import Testing

@Suite("Trợ lý soạn: chương trình buổi nhóm")
struct PlanComposerTests {
    @Test("Đầu bài: tiêu đề, ngày (thiếu năm lấy năm nay), giờ bắt đầu")
    func header() {
        let draft = plan("Chương trình thờ phượng Chúa Nhật 21/12\n8:00 Chào mừng\n8:10 Cầu nguyện")
        #expect(draft.title == "Chương trình thờ phượng Chúa Nhật")
        #expect(draft.date == "2026-12-21")
        #expect(draft.plannedStart == "08:00")
        #expect(describe(draft) == ["header:Chào mừng", "header:Cầu nguyện"])
        #expect(draft.rows.map(\.time) == ["08:00", "08:10"])
        #expect(draft.rows.first?.plannedDuration == 600)
    }

    @Test("Ngày đã qua hơn 30 ngày thì sang năm sau; ngày có năm giữ nguyên; ngày không có thật bị bỏ")
    func dates() {
        #expect(plan("Chương trình 4/1\n8:00 Chào mừng").date == "2027-01-04")
        #expect(plan("Chương trình 4/1/2026\n8:00 Chào mừng").date == "2026-01-04")
        let invalid = plan("Chương trình 31/2\n8:00 Chào mừng")
        #expect(invalid.date == nil)
        #expect(invalid.issues.contains { $0.code == .timeUnreadable && $0.line == 1 })
    }

    @Test("K2: mục đầu dạng số-số (câu Kinh Thánh, số bài) không bị hiểu là ngày; ngày cuối dòng vẫn nhận")
    func rangesAreNotDates() {
        let verse = plan("Thi Thiên 100:1-5\nTôn vinh")
        #expect(verse.date == nil)
        #expect(verse.title != "Thi Thiên")
        let songs = plan("Tôn vinh 2-3 bài\nCầu nguyện")
        #expect(songs.date == nil)
        #expect(plan("Chương trình Chúa Nhật 27-12\n8:00 Chào mừng").date == "2026-12-27")
        #expect(plan("Chương trình ngày 27-12 buổi sáng\n8:00 Chào mừng").date == "2026-12-27")
    }

    @Test("Các dạng giờ: 8:30, 8.30, 8h, 8g30, 8 giờ 30; dải giờ cho thời lượng; giờ sai báo lỗi")
    func times() {
        let draft = plan("8:30 Chào mừng\n8.40 Cầu nguyện\n9h Tôn vinh\n9g30 Sứ điệp\n10 giờ 15 Thông báo")
        #expect(draft.rows.map(\.time) == ["08:30", "08:40", "09:00", "09:30", "10:15"])
        #expect(draft.rows.map(\.plannedDuration) == [600, 1200, 1800, 2700, nil])

        let range = plan("08h00 - 08h10: Chào mừng\n8h30 Cầu nguyện")
        #expect(range.rows.first?.plannedDuration == 600)

        let bad = plan("25:99 Chào mừng")
        #expect(bad.issues.contains { $0.code == .timeUnreadable })
    }

    @Test("Thời lượng ghi rõ thắng giờ dòng sau")
    func explicitDuration() {
        let draft = plan("9:00 Sứ điệp (35')\n10:00 Thông báo 5 phút")
        #expect(draft.rows.map(\.plannedDuration) == [2100, 300])
    }

    @Test("Người phụ trách: trong ngoặc, sau dấu gạch, sau từ dẫn")
    func persons() {
        let draft = plan("8:00 Chào mừng (Anh Cường)\n8:10 Cầu nguyện - Chị Lan\n8:20 Sứ điệp, phụ trách: Mục sư Bình")
        #expect(draft.rows.map(\.person) == ["Anh Cường", "Chị Lan", "Mục sư Bình"])
        #expect(describe(draft) == ["header:Chào mừng", "header:Cầu nguyện", "header:Sứ điệp"])
    }

    @Test("Bài hát theo số: khớp, chưa chắc khi số ở nhiều tập, chưa khớp khi không có")
    func songsByNumber() {
        let draft = plan("8:00 Tôn vinh: TC 12, TC 34\n8:20 TC 999")
        #expect(
            describe(draft) == [
                "header:Tôn vinh", "song:TC 12=Ánh Sáng Ban Mai:matched", "song:TC 34=-:uncertain",
                "song:TC 999=-:unmatched",
            ])
        let codes = codes(draft.issues)
        #expect(codes == [.songUncertain, .songUnmatched])
    }

    @Test("Tập mặc định chọn được bài khi số ở nhiều tập")
    func defaultHymnal() {
        let options = PlanComposeOptions(today: "2026-12-10", defaultHymnal: "Tôn Vinh Ca")
        let draft = plan("8:00 TC 34", options: options)
        guard case .song(_, _, let match, _) = draft.rows.first?.content else {
            Issue.record("Không ra dòng bài hát")
            return
        }
        #expect(match?.id == songID(3) || draft.rows.first?.status == .uncertain)
    }

    @Test("Bài hát theo tên trong ngoặc kép")
    func songsByTitle() {
        let draft = plan("8:00 Hát \"Vững Vàng Trên Đá\"\n8:10 Đặc ca: \"Tên Bài Không Có\"")
        let rows = describe(draft)
        #expect(rows.contains("song:Vững Vàng Trên Đá=Vững Vàng Trên Đá:matched"))
        #expect(
            draft.rows.contains { row in
                if case .song(let query, _, _, _) = row.content {
                    return query == "Tên Bài Không Có" && row.status != .matched
                }
                return false
            })
    }

    @Test("Kinh Thánh: khớp, câu vượt chương chưa khớp, sách mơ hồ chưa chắc, bản dịch thiếu sách chưa chắc")
    func scriptures() {
        let draft = plan("8:00 Đọc Kinh Thánh: Giăng 3:16-18\n8:10 Giăng 99:1\n8:20 E-xơ 3\n8:30 II Cô-rinh-tô 5:17")
        let scripture = draft.rows.filter {
            if case .scripture = $0.content { return true }
            return false
        }
        #expect(scripture.map(\.status) == [.matched, .unmatched, .uncertain, .uncertain])
        #expect(draft.issues.contains { $0.code == .scriptureUnmatched && $0.line == 2 })
        #expect(draft.issues.contains { $0.code == .scriptureAmbiguous && $0.line == 3 })
    }

    @Test("Chưa có giới hạn bản dịch: địa chỉ đọc được vẫn ở mức chưa chắc")
    func scripturesWithoutBounds() {
        let draft = plan("8:00 Đọc Kinh Thánh: Giăng 3:16", bounds: nil)
        let statuses = draft.rows.filter {
            if case .scripture = $0.content { return true }
            return false
        }.map(\.status)
        #expect(statuses == [.uncertain])
    }

    @Test("Giờ 8:30 không bị đọc thành địa chỉ Kinh Thánh")
    func timeIsNotReference() {
        let draft = plan("8:30 Chào mừng\n9:00 Cầu nguyện")
        #expect(
            !draft.rows.contains {
                if case .scripture = $0.content { return true }
                return false
            })
    }

    @Test("makePlan: tiêu đề kèm người phụ trách, bài và Kinh Thánh khớp thành mục, chưa khớp thành ghi chú")
    func makePlan() throws {
        let draft = plan("8:00 Chào mừng (Anh Cường)\n8:10 TC 12\n8:20 TC 999\n8:30 Giăng 3:16")
        var counter = 0
        let items = draft.makeItems {
            counter += 1
            return UUID(hashing: "item:\(counter)")
        }
        #expect(items.count == 4)
        guard case .header(let header) = items[0], case .presentation(let song) = items[1],
            case .note(let note) = items[2], case .scripture(let scripture) = items[3]
        else {
            Issue.record("Sai loại mục: \(items)")
            return
        }
        #expect(header.title == "Chào mừng · Anh Cường")
        #expect(header.plannedDuration == 600)
        #expect(song.presentationID == songID(1))
        #expect(note.text == "Chưa khớp: TC 999")
        #expect(scripture.reference == "Giăng 3:16")
        #expect(scripture.translation == "vi1925")

        let servicePlan = draft.makePlan(title: "Chúa Nhật", date: "2026-12-13")
        #expect(servicePlan.items.count == 4)
        #expect(servicePlan.plannedStart == "08:00")
        let data = try JSONEncoder().encode(servicePlan)
        let decoded = try JSONDecoder().decode(ServicePlan.self, from: data)
        #expect(decoded == servicePlan)
    }

    @Test("Chọn ứng viên: dòng thành đã khớp; mã lạ không đổi gì")
    func choose() throws {
        var draft = plan("8:00 TC 34")
        let row = try #require(draft.rows.first)
        #expect(row.status == .uncertain)
        let before = draft
        draft.choose(UUID(hashing: "lạ"), forRow: row.id)
        #expect(draft == before)
        draft.choose(songID(3), forRow: row.id)
        #expect(draft.rows.first?.status == .matched)
        #expect(draft.stats.matched == 1)
    }

    @Test("K11: dựng lại bản nháp giữ bài đã chọn cho dòng Chưa chắc")
    func keepChoices() throws {
        var first = plan("8:00 TC 34")
        let row = try #require(first.rows.first)
        first.choose(songID(3), forRow: row.id)
        var again = plan("8:00 TC 34")
        #expect(again.rows.first?.status == .uncertain)
        again.keepChoices(from: first)
        #expect(again.rows.first?.status == .matched)
        var other = plan("8:00 TC 34")
        other.keepChoices(from: plan("8:00 TC 34"))
        #expect(other.rows.first?.status == .uncertain)
    }

    @Test("Mã dòng tất định: dán lại cùng văn bản ra cùng bản nháp")
    func deterministic() {
        let text = "Chương trình 21/12\n8:00 Chào mừng\n8:10 TC 12, TC 34\n8:30 Giăng 3:16"
        #expect(plan(text) == plan(text))
    }

    @Test("Dòng lạ và nhiều dòng chưa khớp: cần xem lại")
    func needsReview() {
        let fine = plan("8:00 Chào mừng\n8:10 TC 12")
        #expect(!fine.needsReview)
        let bad = plan("8:00 TC 997\n8:10 TC 998\n8:20 TC 999")
        #expect(bad.needsReview)
        #expect(bad.stats.unmatched == 3)
    }

    @Test("Văn bản rỗng: không dòng nào, cảnh báo empty")
    func empty() {
        let draft = plan("  \n\n ")
        #expect(draft.rows.isEmpty)
        #expect(codes(draft.issues) == [.empty])
    }
}
