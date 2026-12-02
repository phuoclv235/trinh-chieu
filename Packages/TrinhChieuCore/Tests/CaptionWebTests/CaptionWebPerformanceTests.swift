import Foundation
import Testing

@testable import CaptionWeb

/// TP.7 mục 2.5: 300 người xem, 2.000 sự kiện, thời gian phát một sự kiện dưới 5 ms. Tên có "PerformanceTests" nên
/// `scripts/check.sh` chạy riêng, tuần tự, và bỏ khi chạy dưới TSan.
@Suite("Trang phụ đề: hiệu năng", .serialized)
struct CaptionWebPerformanceTests {
    @Test("Phát một sự kiện tới 300 người xem dưới 5 ms (trung bình 2.000 sự kiện)")
    func publishBudget() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        var viewers: [CaptionBroadcastHub.Subscription] = []
        for _ in 0..<300 {
            viewers.append(try #require(await hub.subscribe(language: .vietnamese).subscription))
        }
        let clock = ContinuousClock()
        var total = Duration.zero
        for number in 1...2_000 {
            let next = frame(vi: [line(number, "Dòng phụ đề thứ \(number) của bài giảng sáng Chúa Nhật")])
            total += await clock.measure { await hub.update(frame: next) }
            // Người xem đọc kịp một nửa số lần, nửa còn lại dồn tới khi bị resync.
            if number.isMultiple(of: 2) {
                for viewer in viewers.prefix(150) {
                    _ = await hub.takePending(viewer)
                }
            }
        }
        let average = total / 2_000
        let microseconds = Double(average.components.attoseconds) / 1e12 + Double(average.components.seconds) * 1e6
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: phát một sự kiện tới 300 người \(microseconds) µs\n".utf8))
        #expect(average < .milliseconds(5), "Trung bình \(average)")
    }
}
