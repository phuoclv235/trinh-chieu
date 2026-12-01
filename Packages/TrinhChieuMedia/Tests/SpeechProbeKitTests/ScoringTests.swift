import Foundation
import Testing

@testable import SpeechProbeKit

@Suite("Chấm bản chép")
struct ScoringTests {
    @Test("Chuẩn hoá: NFC, chữ thường, bỏ dấu câu, gạch nối tách âm tiết, bỏ dấu nháy")
    func normalizes() {
        let decomposed = "Đức Gie\u{302}-ho\u{302}-va, don't!"
        #expect(ScoringText.words(decomposed) == ["đức", "giê", "hô", "va", "dont"])
        #expect(ScoringText.words("  Giăng 3:16.  ") == ["giăng", "3", "16"])
        #expect(ScoringText.words("…") == [])
    }

    @Test("Tỉ lệ sai chữ: trùng khớp bằng 0")
    func identical() {
        let words = ScoringText.words("Đức Chúa Trời yêu thương thế gian")
        let result = ErrorRate.compute(reference: words, hypothesis: words)
        #expect(result.errors == 0 && result.rate == 0 && result.referenceCount == 6)
    }

    @Test("Tỉ lệ sai chữ: đếm thay, thiếu, thừa")
    func countsEachKind() {
        let reference = ["a", "b", "c", "d"]
        #expect(ErrorRate.compute(reference: reference, hypothesis: ["a", "x", "c", "d"]).substitutions == 1)
        let missing = ErrorRate.compute(reference: reference, hypothesis: ["a", "c", "d"])
        #expect(missing.deletions == 1 && missing.errors == 1)
        let extra = ErrorRate.compute(reference: reference, hypothesis: ["a", "b", "b", "c", "d"])
        #expect(extra.insertions == 1 && extra.errors == 1)
        #expect(extra.rate == 0.25)
    }

    @Test("Tỉ lệ sai chữ: bản chuẩn hoặc bản nhận dạng rỗng")
    func empty() {
        #expect(ErrorRate.compute(reference: [], hypothesis: []).rate == 0)
        #expect(ErrorRate.compute(reference: [], hypothesis: ["a"]).rate == 1)
        let none = ErrorRate.compute(reference: ["a", "b"], hypothesis: [])
        #expect(none.deletions == 2 && none.rate == 1)
    }

    @Test("Nhớ thuật ngữ: khớp dài trước, không đếm lồng; đếm thuật ngữ sót")
    func termRecall() {
        let terms = ["Đức Chúa Jêsus Christ", "Christ", "Hội Thánh", "ân điển"]
        let reference = "Đức Chúa Jêsus Christ yêu Hội Thánh. Ân điển của Christ đủ cho Hội Thánh."
        let hypothesis = "Đức Chúa Giê-xu Christ yêu Hội Thánh. Ân điển của Christ đủ cho hội thánh."
        let recall = TermRecall.compute(reference: reference, hypothesis: hypothesis, terms: terms)
        // Bản chuẩn: 1 "Đức Chúa Jêsus Christ", 1 "Christ" riêng, 2 "Hội Thánh", 1 "ân điển".
        #expect(recall.expected == 5)
        // Bản nhận dạng: "Đức Chúa Giê-xu Christ" sai, nên "Christ" của nó đếm thành "Christ" riêng (2 lần, cần 1).
        #expect(recall.found == 4)
        #expect(recall.missed == ["Đức Chúa Jêsus Christ": 1])
        #expect(recall.rate == 0.8)
    }

    @Test("Nhớ thuật ngữ: bản chuẩn không có thuật ngữ thì không có tỉ lệ")
    func noTerms() {
        let recall = TermRecall.compute(reference: "xin chào", hypothesis: "xin chào", terms: ["Hội Thánh"])
        #expect(recall.expected == 0 && recall.rate == nil)
    }

    @Test("Trung vị và p95 theo hạng gần nhất")
    func latencySummary() throws {
        #expect(LatencySummary.summarize([]) == nil)
        let odd = try #require(LatencySummary.summarize([3, 1, 2]))
        #expect(odd.median == 2 && odd.p95 == 3 && odd.max == 3 && odd.count == 3)
        let values = (1...20).map(Double.init)
        let summary = try #require(LatencySummary.summarize(values))
        #expect(summary.median == 10.5)
        #expect(summary.p95 == 19)
    }
}

@Suite("Âm thanh đo")
struct ProbeAudioTests {
    @Test("Khối 100 ms, byte little-endian, khối cuối ngắn")
    func chunks() {
        var samples = [Int16](repeating: 0, count: 1_700)
        samples[0] = 0x0102
        samples[1] = -2
        let chunks = ProbeAudio(samples: samples).chunks()
        #expect(chunks.map(\.count) == [3_200, 200])
        #expect(Array(chunks[0].prefix(4)) == [0x02, 0x01, 0xFE, 0xFF])
        #expect(ProbeAudio(samples: samples).duration == 1_700.0 / 16_000)
    }

    @Test("Mức âm: lặng hoàn toàn rất thấp, toàn thang gần 0 dBFS")
    func levels() throws {
        let silent = ProbeAudio(samples: [Int16](repeating: 0, count: 1_600)).levels()
        #expect(silent == [-120])
        let loud = try #require(ProbeAudio(samples: [Int16](repeating: .max, count: 1_600)).levels().first)
        #expect(abs(loud) < 0.01)
    }

    @Test("Bản đồ lặng: khoảng lặng từ 1 giây, chữ trong lặng, mốc kết thúc tiếng nói gần nhất")
    func activity() {
        // 0–1 s tiếng, 1–2,5 s lặng, 2,5–3 s tiếng, 3–3,5 s lặng (ngắn, không tính).
        var levels = [Double](repeating: -20, count: 10)
        levels += [Double](repeating: -60, count: 15)
        levels += [Double](repeating: -20, count: 5)
        levels += [Double](repeating: -60, count: 5)
        let activity = SpeechActivity(levels: levels)
        #expect(activity.silences.count == 1)
        #expect(activity.isInSilence(start: 1.2, end: 2.0))
        #expect(!activity.isInSilence(start: 0.8, end: 1.5))
        #expect(activity.lastSpeechEnd(before: 2.0) == 1.0)
        #expect(activity.lastSpeechEnd(before: 2.8) == 2.8)
        #expect(activity.lastSpeechEnd(before: 0) == nil)
    }
}
