import Foundation
import Testing

@testable import CoreModel

/// TD.8: chương trình 200 mục quét dưới 200 ms. Chạy riêng (tên có "PerformanceTests").
@MainActor @Suite("Kiểm tra trước buổi nhóm: hiệu năng", .serialized)
struct PreflightPerformanceTests {
    @Test("Chương trình 200 mục quét dưới 200 ms")
    func twoHundredItems() async throws {
        let fixture = try PreflightFixture()
        var items: [ServicePlanItem] = []
        for index in 0..<200 {
            let id = fixedID(20_000 + index)
            switch index % 4 {
            case 0:
                items.append(.presentation(PlanPresentationItem(id: id, presentationID: fixture.library.song.id)))
            case 1:
                items.append(.scripture(PlanScriptureItem(id: id, reference: "Giăng 3:16", translation: "vi1925")))
            case 2:
                items.append(.media(PlanMediaItem(id: id, mediaID: fixture.library.media)))
            default:
                items.append(.presentation(PlanPresentationItem(id: id, presentationID: fixedID(999))))
            }
        }
        let clock = ContinuousClock()
        var best = Duration.seconds(10)
        var report: PreflightReport?
        for _ in 0..<5 {
            let start = clock.now
            report = await fixture.report(items)
            best = min(best, start.duration(to: clock.now))
        }
        let milliseconds = Double(best.components.attoseconds) / 1e15 + Double(best.components.seconds) * 1_000
        let line = String(format: "ĐO HIỆU NĂNG: Preflight 200 mục %.1f ms\n", milliseconds)
        FileHandle.standardError.write(Data(line.utf8))
        #expect(best < .milliseconds(200))
        #expect(report?.findings.count == 50)
    }
}
