import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import NodeSync

/// TM.8 mục 3.2: một lần dựng cảnh kênh riêng dưới 2 ms với chương trình mẫu. Tên có "PerformanceTests" nên
/// `scripts/check.sh` chạy riêng, tuần tự (CI-13: chỉ cảnh báo, lấy vòng tốt nhất trong 3). Bản debug chậm hơn nhiều
/// lần bản tối ưu nên ngưỡng nới 10 lần (`#if DEBUG`).
@MainActor
@Suite("Máy con: hiệu năng dựng cảnh kênh riêng", .serialized)
struct NodeLookScenesPerformanceTests {
    #if DEBUG
        static let debugFactor = 10.0
    #else
        static let debugFactor = 1.0
    #endif

    @Test("Dựng một kênh riêng (chương trình 40 trang, Cảnh có phụ đề): dưới 2 ms")
    func renderBudget() {
        let library = LookLibrary(slides: 40)
        let scenes = NodeLookScenes()
        let channels: Set<NodeChannel> = [library.withCaptions]
        // Một lượt làm nóng.
        _ = scenes.render(channels: channels, state: library.state, provider: library.provider, now: library.now)
        let clock = ContinuousClock()
        var best = Duration.seconds(100)
        var count = 0
        for _ in 0..<3 {
            let elapsed = clock.measure {
                for _ in 0..<20 {
                    count +=
                        scenes.render(
                            channels: channels, state: library.state, provider: library.provider, now: library.now
                        ).count
                }
            }
            best = min(best, elapsed / 20)
        }
        let milliseconds = Double(best.components.attoseconds) / 1e15 + Double(best.components.seconds) * 1e3
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: dựng một kênh riêng \(milliseconds) ms\n".utf8))
        #expect(count == 60)
        #expect(milliseconds < 2 * Self.debugFactor * CorpusBudget.timeFactor, "\(milliseconds) ms")
    }
}
