import Foundation
import Testing

@testable import SpeechProbeKit

@Suite("Báo cáo đo")
struct ReportTests {
    static let info = ProbeRunInfo(
        vendor: .soniox, model: "stt-rt-v6", translation: .haiku, language: .vi, audioName: "V.m4a",
        audioDuration: 60, date: Date(timeIntervalSince1970: 0), termCount: 120, asrUSDPerHour: 0.12)

    static func record(_ sequence: Int, latency: TimeInterval, error: String? = nil) -> TranslationRecord {
        TranslationRecord(
            sequence: sequence, source: "nguồn", sourceLanguage: "vi", targetLanguage: "en",
            translation: error == nil ? "source" : "", audioEnd: 10, requestedAt: 10, at: 10 + latency,
            usage: TokenUsage(input: 100, output: 20, cacheRead: 600), glossaryMisses: error == nil ? ["God"] : [],
            error: error)
    }

    @Test("Số đo: sai chữ, nhớ thuật ngữ, trễ, chữ bịa, nhãn ngôn ngữ, chi phí")
    func summary() throws {
        // 0–2 s tiếng, 2–4 s lặng, 4–5 s tiếng.
        var levels = [Double](repeating: -20, count: 20)
        levels += [Double](repeating: -70, count: 20)
        levels += [Double](repeating: -20, count: 10)
        let events = [
            ProbeEvent(kind: .partial, at: 1, text: "Hội"),
            ProbeEvent(
                kind: .final, at: 2.5, text: "Hội Thánh nhóm lại", language: "vi", audioStart: 0, audioEnd: 2),
            ProbeEvent(kind: .final, at: 3.5, text: "cảm ơn", language: "vi", audioStart: 2.5, audioEnd: 3.2),
            // Không mốc giờ: ước theo mức âm, tiếng nói gần nhất kết thúc lúc 5 s.
            ProbeEvent(kind: .final, at: 6, text: "Amen", language: "en"),
            ProbeEvent(kind: .error, at: 7, text: "", detail: "goAway"),
        ]
        let records = [Self.record(0, latency: 1), Self.record(1, latency: 3, error: "x")]
        let summary = ProbeSummary(
            info: Self.info, events: events, records: records,
            reference: "Hội Thánh nhóm lại. Amen.", terms: ["Hội Thánh"], activity: SpeechActivity(levels: levels))
        #expect(summary.transcript == "Hội Thánh nhóm lại cảm ơn Amen")
        let errorRate = try #require(summary.errorRate)
        #expect(errorRate.insertions == 2 && errorRate.referenceCount == 5)
        #expect(summary.termRecall?.rate == 1)
        #expect(summary.finalLatency?.count == 3 && summary.estimatedLatencies == 1)
        #expect(summary.finalLatency?.max == 1)
        #expect(summary.hallucinations == 1)
        #expect(summary.languages == ["vi": 2, "en": 1])
        #expect(summary.partialCount == 1 && summary.finalCount == 3)
        #expect(summary.translationCount == 2 && summary.translationFailures == 1 && summary.glossaryMisses == 1)
        #expect(summary.translationLatency?.median == 1)
        #expect(summary.errors == ["goAway"])
        let cost = try #require(summary.translationUSDPerHour)
        #expect(cost.cached < cost.uncached)

        let markdown = summary.markdown()
        #expect(markdown.contains("| Tỉ lệ sai chữ | 40.0% (thay 0, thiếu 0, thừa 2 trên 5) |"))
        #expect(markdown.contains("| Chữ bịa (chữ chốt trong khoảng lặng) | 1 |"))
        #expect(markdown.contains("| Chi phí nhận dạng | 0.120 USD mỗi giờ |"))
        #expect(markdown.contains("- goAway"))
        let row = summary.summaryRow()
        #expect(row.components(separatedBy: " | ").count == 11)
        let headerCells = try #require(ProbeSummary.summaryHeader.split(separator: "\n").first)
        #expect(headerCells.components(separatedBy: " | ").count == 11)
    }

    @Test("Không có bản chép chuẩn, không dịch: báo cáo ghi rõ")
    func withoutReference() {
        var info = Self.info
        info.translation = .none
        info.asrUSDPerHour = nil
        let summary = ProbeSummary(
            info: info, events: [], records: [], reference: nil, terms: [], activity: SpeechActivity(levels: []))
        #expect(summary.errorRate == nil && summary.translationUSDPerHour == nil)
        let markdown = summary.markdown()
        #expect(markdown.contains("chưa có bản chép chuẩn"))
        #expect(markdown.contains("chưa nhập giá"))
        #expect(!markdown.contains("Trễ bản dịch"))
    }
}
