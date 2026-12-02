import Foundation
import Testing

@testable import CoreModel

/// TR.4 mục 2: dấu việc và bộ đệm lệnh nằm trên đường nóng của luồng chính, mỗi lần dưới 200 ns ở p95.
///
/// Đo theo lô 100 lần gọi (đồng hồ không đủ mịn để đo một lần gọi), 2.000 lô, lấy p95 của thời gian mỗi lần gọi.
@Suite("Chẩn đoán: đo đường nóng (DiagnosticsPerformanceTests)", .serialized)
struct DiagnosticsPerformanceTests {
    static let budgetNanoseconds = 200.0

    private func p95PerCall(_ body: () -> Void) -> Double {
        let clock = ContinuousClock()
        var samples: [Double] = []
        samples.reserveCapacity(2_000)
        // Làm nóng.
        for _ in 0..<1_000 { body() }
        for _ in 0..<2_000 {
            let start = clock.now
            for _ in 0..<100 { body() }
            let elapsed = start.duration(to: clock.now)
            let nanoseconds =
                Double(elapsed.components.seconds) * 1e9 + Double(elapsed.components.attoseconds) / 1e9
            samples.append(nanoseconds / 100)
        }
        samples.sort()
        return samples[Int(Double(samples.count) * 0.95)]
    }

    @Test("ActivityMarker begin rồi end dưới 200 ns mỗi lần")
    func activityMarker() {
        let marker = ActivityMarker()
        let p95 = p95PerCall {
            let token = marker.begin("lưu bài hát")
            marker.end(token)
        }
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: ActivityMarker begin+end p95 \(Int(p95)) ns\n".utf8))
        #expect(p95 < Self.budgetNanoseconds)
    }

    @Test("CommandBreadcrumbs record dưới 200 ns mỗi lần")
    func breadcrumbs() {
        let crumbs = CommandBreadcrumbs()
        let command = ShowCommand.goLive(.presentation(id: UUID(), arrangementID: nil), slideIndex: 2)
        let p95 = p95PerCall { crumbs.record(command) }
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: CommandBreadcrumbs record p95 \(Int(p95)) ns\n".utf8))
        #expect(p95 < Self.budgetNanoseconds)
    }
}
