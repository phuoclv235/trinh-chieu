import CorruptCorpus
import Foundation
import Importers
import Testing

@testable import ComposeAssistant

/// Ngân sách hiệu năng TA.2 mục 9. Chạy riêng (tên có "PerformanceTests").
///
/// Ngưỡng của đặc tả là cho bản build tối ưu (ứng dụng phát hành build tối ưu) trên CI Linux; đo bằng
/// `swift test -c release -Xswiftc -enable-testing --filter ComposeAssistantPerformanceTests`. `swift test` mặc định
/// build gỡ lỗi, chậm hơn 4 đến 10 lần với mã xử lý chuỗi, nên bản gỡ lỗi nhân ngưỡng với 8: vẫn bắt được lần chậm đi
/// cả bậc. Máy Mac của CI chậm và nhiễu hơn nên nới thêm gấp đôi.
@Suite("Trợ lý soạn: hiệu năng", .serialized)
struct ComposeAssistantPerformanceTests {
    #if DEBUG
        static let buildFactor = 8.0
    #else
        static let buildFactor = 1.0
    #endif
    #if os(Linux)
        static let slack = buildFactor
    #else
        static let slack = buildFactor * 2
    #endif

    static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    /// Thời gian từng lần chạy (mili giây), sau một lần khởi động.
    static func samples(_ count: Int, _ body: () -> Void) -> [Double] {
        body()
        let clock = ContinuousClock()
        return (0..<count).map { _ in
            let start = clock.now
            body()
            return milliseconds(start.duration(to: clock.now))
        }
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    }

    static func report(_ name: String, _ values: [Double]) {
        let line = String(
            format: "ĐO HIỆU NĂNG: %@ trung vị %.2f ms, lớn nhất %.2f ms\n", name, median(values),
            values.max() ?? 0)
        FileHandle.standardError.write(Data(line.utf8))
    }

    static var limit: Double { slack * CorpusBudget.timeFactor }

    static let song80: String = (1...8).map { section in
        let label = section % 2 == 0 ? "[Điệp khúc]" : "[Câu \(section / 2 + 1)]"
        let lines = (1...9).map { "Sáng nay con đến trước mặt Ngài, dòng \(section) số \($0)" }
        return ([label] + lines).joined(separator: "\n")
    }.joined(separator: "\n\n")

    static let songAtLimit: String = {
        let section =
            (1...4).map { "Lời thứ \($0) của đoạn này" } + ["//"]
            + (1...4).map { "Morning light line \($0)" }
        var lines: [String] = []
        var index = 0
        while lines.count < ComposeLimits.maxLines - 12 {
            index += 1
            lines.append("[Câu \(index)]")
            lines += section
            lines.append("")
        }
        return String(lines.joined(separator: "\n").prefix(ComposeLimits.maxCharacters))
    }()

    static func catalog(_ count: Int) -> [SongCatalog.Entry] {
        let words = [
            "Ánh", "Sáng", "Ban", "Mai", "Bình", "An", "Ngợi", "Khen", "Chúa", "Dòng", "Sông", "Yêu", "Thương",
        ]
        return (0..<count).map { index in
            let title = (0..<4).map { words[(index / (1 << ($0 * 3)) + $0) % words.count] }.joined(separator: " ")
            return SongCatalog.Entry(
                id: UUID(hashing: "perf:\(index)"), title: "\(title) \(index)", number: String(index % 900 + 1),
                hymnal: index % 3 == 0 ? "Tôn Vinh Ca" : "Thánh Ca")
        }
    }

    static func planText(_ lines: Int) -> String {
        let patterns = [
            "8:00 Chào mừng (Anh Cường)", "8:05 Tôn vinh: TC 12, TC 34", "8:20 Đọc Kinh Thánh: Giăng 3:16-18",
            "8:25 Đặc ca \"Ngợi Khen Chúa Bình An\" - Ban hát", "8:30 Sứ điệp - Mục sư Bình (30')",
            "9:00 Rô-ma 8:28; 12:1-2", "9:05 Thông báo", "9:10 Một dòng lạ không khớp gì",
        ]
        return (0..<lines).map { patterns[$0 % patterns.count] }.joined(separator: "\n")
    }

    @Test("Lời bài hát 80 dòng: trung vị dưới 2 ms, lớn nhất dưới 10 ms")
    func lyrics80() {
        let values = Self.samples(30) { _ = LyricsComposer.compose(Self.song80) }
        Self.report("compose 80 dòng", values)
        #expect(Self.median(values) < 2 * Self.limit)
        #expect((values.max() ?? 0) < 10 * Self.limit)
    }

    @Test("Lời bài hát ở giới hạn (600 dòng, song ngữ): dưới 30 ms")
    func lyricsAtLimit() {
        let values = Self.samples(5) { _ = LyricsComposer.compose(Self.songAtLimit) }
        Self.report("compose giới hạn", values)
        #expect(Self.median(values) < 30 * Self.limit)
    }

    @Test("Dựng danh mục 5 000 bài: dưới 150 ms, ước lượng bộ nhớ không quá 4 MB")
    func catalog5000() {
        let entries = Self.catalog(5_000)
        var built: SongCatalog?
        let values = Self.samples(5) { built = SongCatalog(entries: entries) }
        Self.report("danh mục 5 000 bài", values)
        #expect(Self.median(values) < 150 * Self.limit)
        #expect(built?.count == 5_000)
        let bytes = built?.estimatedByteCount ?? 0
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: danh mục 5 000 bài khoảng \(bytes / 1_024) KB\n".utf8))
        #expect(bytes <= 4 * 1_024 * 1_024)
    }

    @Test("Chương trình 60 dòng, danh mục 5 000 bài: trung vị dưới 10 ms")
    func plan60() {
        let catalog = SongCatalog(entries: Self.catalog(5_000))
        let text = Self.planText(60)
        let options = PlanComposeOptions(today: "2026-12-10")
        let values = Self.samples(20) {
            _ = PlanComposer.compose(text, catalog: catalog, bounds: testBounds, options: options)
        }
        Self.report("chương trình 60 dòng", values)
        #expect(Self.median(values) < 10 * Self.limit)
    }

    @Test("Chương trình ở giới hạn (600 dòng, danh mục 20 000 bài): dưới 250 ms")
    func planAtLimit() {
        let catalog = SongCatalog(entries: Self.catalog(ComposeLimits.maxSongCatalog))
        let text = Self.planText(ComposeLimits.maxLines)
        let options = PlanComposeOptions(today: "2026-12-10")
        let values = Self.samples(3) {
            _ = PlanComposer.compose(text, catalog: catalog, bounds: testBounds, options: options)
        }
        Self.report("chương trình giới hạn", values)
        #expect(Self.median(values) < 250 * Self.limit)
    }

    @Test("20 hạt giống mỗi bộ soạn, mỗi lần chạy trong thời hạn")
    func seeds() {
        for seed in 0..<20 {
            var random = SeededRandom(seed: UInt64(seed))
            let text = PastedText.decode(Data(random.bytes(count: 20_000)))
            let lyrics = Self.samples(1) { _ = LyricsComposer.compose(text) }
            let planTimes = Self.samples(1) { _ = plan(text) }
            #expect((lyrics.first ?? 0) < 100 * Self.limit, "hạt giống \(seed)")
            #expect((planTimes.first ?? 0) < 250 * Self.limit, "hạt giống \(seed)")
        }
    }
}
