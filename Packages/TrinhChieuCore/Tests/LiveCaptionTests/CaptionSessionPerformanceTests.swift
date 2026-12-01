import Foundation
import Testing

@testable import LiveCaption

/// Đo phát lại bản chép lời tự sinh dài 1 giờ (khoảng 9.000 đoạn) với bộ dịch `echo`. Tên suite có
/// "PerformanceTests" nên `scripts/check.sh` chạy riêng, tuần tự.
@Suite("Phiên phụ đề: hiệu năng", .serialized)
struct CaptionSessionPerformanceTests {
    static let words = [
        "Chúa", "yêu", "thương", "anh", "em", "Hội", "Thánh", "cầu", "nguyện", "ân", "điển", "đức", "tin", "lời",
        "Đức", "Chúa", "Trời", "ban", "sự", "sống", "đời", "đời", "cho", "chúng", "ta",
    ]

    /// 9.000 đoạn, mỗi đoạn 0,4 giây: 1 giờ lời nói. Một phần năm đoạn kết thúc câu.
    static func transcript() -> [TranscriptSegment] {
        var generator = SeededGenerator(state: 0x9000)
        return (0..<9_000).map { index in
            let count = Int.random(in: 3...8, using: &generator)
            var text = (0..<count).map { _ in words.randomElement(using: &generator)! }.joined(separator: " ")
            if index % 5 == 4 { text += "." }
            let start = Double(index) * 0.4
            return TranscriptSegment(
                language: .vietnamese, text: text, isFinal: true, startTime: start, endTime: start + 0.4)
        }
    }

    @Test("1 giờ lời nói (9.000 đoạn), bộ dịch echo: dưới 3 giây")
    func replayOneHour() async {
        let segments = Self.transcript()
        let clock = FakeCaptionClock()
        let session = CaptionSession(
            configuration: CaptionSessionConfiguration(targets: [.english]), translator: EchoTranslator(),
            scripture: FakeScripture(), glossary: .standard, clock: clock, origin: Clock.origin)
        let started = ContinuousClock.now
        for segment in segments {
            clock.set(segment.endTime)
            await session.ingest(segment)
            await session.tick()
            _ = await session.frame()
        }
        clock.advance(5)
        await session.tick()
        _ = await eventually { await session.runningCalls == 0 }
        let elapsed = ContinuousClock.now - started
        let stats = await session.stats
        print("Phát lại 9.000 đoạn: \(elapsed), \(stats.units) câu, \(stats.translated) dòng dịch")
        #expect(stats.units > 1_000)
        #expect(elapsed < .seconds(3))
    }

    // TẠM: đo từng phần để tìm chỗ chậm; bỏ trước khi merge.
    @Test("TẠM: đo từng phần")
    func breakdown() {
        let segments = Self.transcript()
        func measure(_ name: String, _ body: () -> Void) {
            let started = ContinuousClock.now
            body()
            print("Đo \(name): \(ContinuousClock.now - started)")
        }
        var assembler = SentenceAssembler()
        var units: [SourceUnit] = []
        measure("gom câu") { for segment in segments { units += assembler.add(segment) } }
        let detector = SpokenReferenceDetector()
        measure("dò địa chỉ") { for unit in units { _ = detector.detect(in: unit.text, language: .vietnamese) } }
        measure("thuật ngữ") {
            let matcher = GlossaryMatcher(.standard, language: .vietnamese)
            for unit in units { _ = matcher.matches(in: unit.text) }
        }
        let requests = units.map { unit in
            TranslationRequest(text: unit.text, source: .vietnamese, target: .english, context: [], glossary: [])
        }
        var outputs: [String] = []
        measure("echo") { outputs = requests.map(EchoTranslator.echo) }
        measure("kiểm kết quả") {
            for (request, output) in zip(requests, outputs) {
                _ = try? TranslationOutput.validated(output, for: request)
            }
        }
        measure("thiếu thuật ngữ") {
            for (request, output) in zip(requests, outputs) {
                _ = TranslationOutput.glossaryMisses(in: output, for: request)
            }
        }
        var composer = CaptionComposer(layout: CaptionLayout(), glossary: .standard)
        measure("ghép dòng") {
            for (index, output) in outputs.enumerated() {
                let now = Clock.at(Double(index))
                composer.add(CaptionLine(id: UUID(), text: output, readyAt: now), language: .english, at: now)
                _ = composer.frame(at: now)
            }
        }
    }
}
