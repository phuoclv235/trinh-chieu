import Foundation
import Testing

@testable import CoreModel

/// Chương trình mẫu (TD.1 PR 1): khứ hồi JSON, lưu từ chương trình, tạo chương trình, ngày mặc định, mẫu dựng sẵn.
@Suite("PlanTemplate: chương trình mẫu")
struct PlanTemplateTests {
    static let song = fixedID(500)

    static func samplePlan() -> ServicePlan {
        ServicePlan(
            id: fixedID(400), title: "Chúa Nhật 6/12", date: "2026-12-06", plannedStart: "09:00",
            items: [
                .header(PlanHeaderItem(id: fixedID(401), title: "Ca ngợi", plannedDuration: 1_200)),
                .presentation(
                    PlanPresentationItem(
                        id: fixedID(402), presentationID: song, arrangementID: fixedID(510), themeID: fixedID(520),
                        plannedDuration: 300)),
                .scripture(PlanScriptureItem(id: fixedID(403), reference: "Giăng 3:16", translation: "vi1925")),
                .media(PlanMediaItem(id: fixedID(404), mediaID: "abcdef012345", plannedDuration: 180)),
                .note(PlanNoteItem(id: fixedID(405), text: "Mời Hội Thánh đứng", plannedDuration: 60)),
            ])
    }

    /// Bộ cấp mã tuần tự cho test.
    final class Counter {
        var next = 1_000
        func make() -> UUID {
            next += 1
            return fixedID(next)
        }
    }

    @Test("Khứ hồi JSON giữ nguyên mẫu; có schemaVersion, không có ngày")
    func codable() throws {
        let plan = Self.samplePlan()
        let template = PlanTemplate(from: plan, name: "Chúa Nhật thường", keepContent: true, id: fixedID(1))
        let data = try DocumentCoding.encode(template)
        #expect(try DocumentCoding.decode(PlanTemplate.self, from: data) == template)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["schemaVersion"] as? Int == 1)
        #expect(object["date"] == nil)
        #expect(object["plannedStart"] as? String == "09:00")
    }

    @Test("Lưu từ chương trình, giữ nội dung: mọi mục như cũ")
    func keepContent() {
        let plan = Self.samplePlan()
        let template = PlanTemplate(from: plan, name: "Mẫu", keepContent: true)
        #expect(template.items == plan.items)
        #expect(template.plannedStart == "09:00")
        #expect(template.name == "Mẫu")
    }

    @Test("Lưu từ chương trình, không giữ nội dung: bài hát, Kinh Thánh, media thành ghi chú giữ chỗ cùng thời lượng")
    func placeholders() {
        let plan = Self.samplePlan()
        let template = PlanTemplate(from: plan, name: "Khung", keepContent: false)
        #expect(
            template.items == [
                plan.items[0],
                .note(PlanNoteItem(id: fixedID(402), text: "Bài hát", plannedDuration: 300)),
                .note(PlanNoteItem(id: fixedID(403), text: "Kinh Thánh", plannedDuration: nil)),
                .note(PlanNoteItem(id: fixedID(404), text: "Video", plannedDuration: 180)),
                plan.items[4],
            ])
        #expect(template.items.allSatisfy { !$0.isLiveable })
    }

    @Test("Tạo chương trình: mã mới không trùng nhau và khác mẫu, giữ thứ tự, thời lượng, giờ bắt đầu")
    func makePlan() {
        let template = PlanTemplate(from: Self.samplePlan(), name: "Mẫu", keepContent: true)
        let counter = Counter()
        let plan = template.makePlan(title: "Chúa Nhật 13/12", date: "2026-12-13", makeID: counter.make)
        #expect(plan.title == "Chúa Nhật 13/12")
        #expect(plan.date == "2026-12-13")
        #expect(plan.plannedStart == "09:00")
        #expect(plan.items.count == template.items.count)
        let ids = [plan.id] + plan.items.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(Set(ids).isDisjoint(with: template.items.map(\.id)))
        #expect(plan.items.map(\.plannedDuration) == template.items.map(\.plannedDuration))
        guard case .presentation(let item) = plan.items[1] else {
            Issue.record("Mục thứ hai phải là bộ trình chiếu")
            return
        }
        #expect(item.presentationID == Self.song)
        #expect(item.arrangementID == fixedID(510) && item.themeID == fixedID(520))
        // Hai lần tạo cho hai chương trình khác mã.
        let again = template.makePlan(title: "Lần hai", date: "2026-12-20")
        #expect(Set(again.items.map(\.id)).isDisjoint(with: plan.items.map(\.id)))
    }

    @Test("Tạo từ mẫu trỏ tới bộ trình chiếu đã xoá: mục vẫn được tạo")
    func missingReferenceKept() {
        let template = PlanTemplate(
            name: "Mẫu", items: [.presentation(PlanPresentationItem(presentationID: fixedID(999)))])
        let plan = template.makePlan(title: "Chúa Nhật", date: "2026-12-06")
        guard case .presentation(let item) = plan.items.first else {
            Issue.record("Thiếu mục")
            return
        }
        #expect(item.presentationID == fixedID(999))
    }

    @Test("Tên mặc định: <tên mẫu> dd/MM/yyyy")
    func defaultTitle() {
        let template = PlanTemplate(name: "Tiệc Thánh")
        #expect(template.defaultTitle(date: "2026-12-06") == "Tiệc Thánh 06/12/2026")
        #expect(template.defaultTitle(date: "lạ") == "Tiệc Thánh lạ")
    }

    /// Thứ Hai 30/11/2026 đến Chúa Nhật 6/12/2026.
    static let week = [30, 1, 2, 3, 4, 5, 6]

    @Test("Ngày mặc định: Chúa Nhật gần nhất, hôm nay là Chúa Nhật thì là hôm nay", arguments: week)
    func defaultDate(day: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 7 * 3_600))
        // 23 giờ theo giờ Việt Nam: ngày theo lịch của máy, không theo UTC.
        let month = day == 30 ? 11 : 12
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 23)))
        #expect(PlanTemplate.defaultDate(from: date, calendar: calendar) == "2026-12-06")
    }

    @Test("Ngày mặc định qua tháng và qua năm")
    func defaultDateCrossesYear() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 7 * 3_600))
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 8)))
        #expect(PlanTemplate.defaultDate(from: date, calendar: calendar) == "2027-01-03")
    }

    @Test("Ba mẫu dựng sẵn: mã cố định, chỉ có tiêu đề phần, thời lượng theo phút")
    func builtIns() {
        let first = PlanTemplate.builtIns
        let second = PlanTemplate.builtIns
        #expect(first == second)
        #expect(first.map(\.name) == ["Chúa Nhật thường", "Tiệc Thánh", "Giáng Sinh"])
        #expect(first.map(\.id) == first.map { PlanTemplate.builtInID(name: $0.name) })
        #expect(first[0].id.uuidString == UUID(hashing: "plan-template:builtin:Chúa Nhật thường").uuidString)
        #expect(first.allSatisfy { template in template.items.allSatisfy { !$0.isLiveable } })
        let ids = first.flatMap { [$0.id] + $0.items.map(\.id) }
        #expect(Set(ids).count == ids.count)
        #expect(first[0].items.count == 9)
        #expect(first[0].items.compactMap(\.plannedDuration).reduce(0, +) == 83 * 60)
        #expect(first[1].items.count == 10)
        guard case .header(let communion) = first[1].items[6] else {
            Issue.record("Tiệc Thánh phải ngay sau Giảng luận")
            return
        }
        #expect(communion.title == "Tiệc Thánh" && communion.plannedDuration == 900)
        #expect(first[2].items.count == 7)
        #expect(PlanTemplate.isBuiltIn(first[2].id))
        #expect(!PlanTemplate.isBuiltIn(fixedID(1)))
    }
}
