import Foundation
import Testing

@testable import CoreModel

/// T1.26 mục 5: 5.000 bộ xếp theo tuần dưới 20 ms (bản release; bản debug của `swift test` chậm gần gấp ba, hạn
/// 60 ms). Chạy riêng (tên có "PerformanceTests").
@Suite("Kệ Nội dung: hiệu năng", .serialized)
struct ContentShelfPerformanceTests {
    @Test("5.000 bộ xếp theo tuần dưới 20 ms")
    func fiveThousand() {
        let calendar = vietnamCalendar()
        let now = localDate("2026-12-18 10:00")
        let titles = ["Thông báo Chúa Nhật", "Bài giảng Giăng", "Trình bày ban Thanh niên", "Sứ điệp", "Khác"]
        var items: [ContentShelfItem] = []
        for index in 0..<5_000 {
            let kind: PresentationKind = index % 10 == 0 ? .song : .generic
            let title = titles[index % titles.count] + " " + String(index)
            let modified = now.addingTimeInterval(-Double(index) * 3_600)
            items.append(
                ContentShelfItem(
                    id: fixedID(index), kind: kind, title: title, pinned: index % 97 == 0, modifiedAt: modified))
        }
        let plans = (0..<100).map { week in
            ContentShelfPlan(
                date: String(format: "2026-%02d-%02d", 1 + week % 12, 1 + week % 28),
                presentationIDs: Set((0..<20).map { fixedID(week * 20 + $0) }))
        }
        let clock = ContinuousClock()
        var best = Duration.seconds(10)
        var groups: [ContentShelfGroup] = []
        for _ in 0..<5 {
            let start = clock.now
            groups = ContentShelf.groups(items: items, plans: plans, now: now, calendar: calendar)
            best = min(best, start.duration(to: clock.now))
        }
        let milliseconds = Double(best.components.attoseconds) / 1e15 + Double(best.components.seconds) * 1_000
        FileHandle.standardError.write(
            Data(String(format: "ĐO HIỆU NĂNG: Kệ Nội dung 5.000 bộ %.1f ms\n", milliseconds).utf8))
        #expect(groups.flatMap(\.entries).count == 4_500)
        #if DEBUG
            let budget = Duration.milliseconds(60)
        #else
            let budget = Duration.milliseconds(20)
        #endif
        #expect(best < budget)
    }
}
