import Foundation
import Testing

@testable import LiveCaption

/// Bản nháp (hoặc đoạn chốt) của một lời cho test lớp chốt sớm.
func draft(
    _ text: String, id: UUID, start: TimeInterval = 0, end: TimeInterval = 1, final: Bool = false,
    language: CaptionLanguage = .vietnamese
) -> TranscriptSegment {
    TranscriptSegment(id: id, language: language, text: text, isFinal: final, startTime: start, endTime: end)
}

extension DraftStabilizer.Output {
    var committed: TranscriptSegment? {
        if case .commit(let segment) = self { return segment }
        return nil
    }

    var revision: (id: UUID, text: String)? {
        if case .revise(let id, let text) = self { return (id, text) }
        return nil
    }
}

/// Áp các `revise` lên các `commit` theo thứ tự, trả chữ cuối cùng của từng cụm.
func reconstruct(_ outputs: [DraftStabilizer.Output]) -> [(id: UUID, text: String)] {
    var order: [UUID] = []
    var texts: [UUID: String] = [:]
    for output in outputs {
        switch output {
        case .commit(let segment):
            order.append(segment.id)
            texts[segment.id] = segment.text
        case .revise(let id, let text):
            texts[id] = text
        }
    }
    return order.map { ($0, texts[$0] ?? "") }
}

extension DraftStabilizer {
    /// Gửi lại cùng bản nháp mỗi 0,1 giây từ `from` tới `to` (như bộ nhận dạng kiểu Gemini), gọi `flush` xen kẽ.
    mutating func hold(_ segment: TranscriptSegment, from: TimeInterval, to: TimeInterval) -> [Output] {
        var outputs: [Output] = []
        var step = 0
        while from + Double(step) * 0.1 <= to + 1e-9 {
            let now = from + Double(step) * 0.1
            outputs += ingest(segment, now: now)
            outputs += flush(now: now)
            step += 1
        }
        return outputs
    }
}

func keys(_ text: String) -> [String] {
    TextWords.pieces(text).map { TextWords.key($0) }
}

/// Kịch bản bản nháp tự soạn: lời nói đều `rate` từ mỗi giây, bản nháp mỗi 0,1 giây chứa toàn bộ lời tới lúc đó, có
/// lúc từ cuối (hoặc kế cuối) nhận sai rồi sửa ở bản sau; đoạn chốt thật tới sau `finalDelay` giây (kiểu Gemini) hoặc
/// ngay khi nói xong (kiểu chốt nhanh, `finalDelay == 0` và không có bản nháp).
struct DraftScenario {
    var utterances: [[String]]
    var rate = 3.5
    var errorRate = 0.0
    var finalDelay: ClosedRange<TimeInterval> = 10...15
    var pause: ClosedRange<TimeInterval> = 0.2...1.0
    var draftsOnly = false

    struct Event {
        var time: TimeInterval
        var segment: TranscriptSegment
    }

    func events(seed: UInt64) -> [Event] {
        var random = SeededGenerator(state: seed)
        var events: [Event] = []
        var time: TimeInterval = 0
        for (index, words) in utterances.enumerated() where !words.isEmpty {
            let id = UUID(hashing: "scenario:\(seed):\(index)")
            let start = time
            let spoken = words.indices.map { start + Double($0 + 1) / rate }
            let end = spoken[spoken.count - 1]
            if finalDelay.upperBound > 0 {
                var tick = start + 0.1
                while tick <= end + 0.3 {
                    let count = spoken.filter { $0 <= tick }.count
                    var heard = Array(words.prefix(count))
                    if count > 0, Double.random(in: 0..<1, using: &random) < errorRate {
                        heard[count - 1] += "x"
                    }
                    if count > 1, Double.random(in: 0..<1, using: &random) < errorRate / 3 {
                        heard[count - 2] = "sai"
                    }
                    if !heard.isEmpty {
                        events.append(
                            Event(
                                time: tick,
                                segment: draft(heard.joined(separator: " "), id: id, start: start, end: tick)))
                    }
                    tick += 0.1
                }
            }
            if !draftsOnly {
                let delay = Double.random(in: finalDelay, using: &random)
                events.append(
                    Event(
                        time: end + delay,
                        segment: draft(words.joined(separator: " "), id: id, start: start, end: end, final: true)))
            }
            time = end + Double.random(in: pause, using: &random)
        }
        return events.sorted { $0.time < $1.time }
    }

    /// Chạy kịch bản qua lớp chốt sớm, `flush` mỗi 0,1 giây, thêm 10 giây cuối.
    func run(seed: UInt64, limits: DraftStabilizer.Limits = .init()) -> (DraftStabilizer, [DraftStabilizer.Output]) {
        var stabilizer = DraftStabilizer(limits: limits)
        var outputs: [DraftStabilizer.Output] = []
        var tick: TimeInterval = 0
        let events = events(seed: seed)
        for event in events {
            while tick + 0.1 <= event.time {
                tick += 0.1
                outputs += stabilizer.flush(now: tick)
            }
            outputs += stabilizer.ingest(event.segment, now: event.time)
        }
        for _ in 0..<100 {
            tick += 0.1
            outputs += stabilizer.flush(now: tick)
        }
        return (stabilizer, outputs)
    }
}

let sermonWords = """
    Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài, hầu cho hễ ai tin Con ấy không bị hư mất \
    mà được sự sống đời đời. Hôm nay chúng ta cùng nhau suy gẫm về tình yêu của Chúa dành cho mỗi người trong Hội \
    Thánh và cho cả thế gian này. Khi chúng ta cầu nguyện, Chúa lắng nghe; khi chúng ta yếu đuối, Ngài ban sức mới \
    cho chúng ta mỗi ngày. Anh chị em thân mến hãy mở Kinh Thánh ra và cùng đọc với tôi lời Chúa trong sách Giăng
    """.split(separator: " ").map(String.init)

func percentile(_ values: [TimeInterval], _ fraction: Double) -> TimeInterval {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count) * fraction))]
}

@Suite("Lớp chốt sớm bản nháp")
struct DraftStabilizerTests {
    // MARK: Quy tắc 7: bộ nhận dạng chốt nhanh

    @Test("Đoạn chốt tới trước khi có bản nháp: cho qua nguyên vẹn, cùng id")
    func fastFinalPassesThrough() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        let segment = draft("Xin chào anh chị em.", id: id, final: true)
        let outputs = stabilizer.ingest(segment, now: 1)
        #expect(outputs == [.commit(segment)])
        #expect(stabilizer.stats.passedThrough == 1)
    }

    @Test("Đoạn chốt tới khi bản nháp chưa có gì để chốt: cho qua nguyên vẹn, bản nháp sau đó bị bỏ")
    func finalBeforeAnyCommitPassesThrough() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        #expect(stabilizer.ingest(draft("Xin chào", id: id), now: 0.1).isEmpty)
        let final = draft("Xin chào anh chị em.", id: id, final: true)
        #expect(stabilizer.ingest(final, now: 0.3) == [.commit(final)])
        #expect(stabilizer.ingest(draft("Xin chào anh chị em. Hôm", id: id), now: 0.4).isEmpty)
        #expect(stabilizer.flush(now: 5).isEmpty)
    }

    // MARK: Quy tắc 2, 3: phần ổn định và chỗ cắt

    @Test("Câu trọn chỉ chốt khi đã ổn định đủ stableFor")
    func sentenceCommitsWhenStable() throws {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        let sentence = draft("Chúa yêu thương thế gian.", id: id, end: 1.5)
        #expect(stabilizer.hold(sentence, from: 1.5, to: 2.0).isEmpty)
        let outputs = stabilizer.ingest(sentence, now: 2.25)
        let segment = try #require(outputs.first?.committed)
        #expect(outputs.count == 1)
        #expect(segment.text == "Chúa yêu thương thế gian.")
        #expect(segment.isFinal)
        #expect(segment.id != id)
        #expect(segment.language == .vietnamese)
    }

    @Test("Từ đổi giữa chừng làm phần ổn định ngắn lại")
    func changedWordResetsStability() throws {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        _ = stabilizer.ingest(draft("Chúng ta cầu nguyện.", id: id), now: 0)
        _ = stabilizer.ingest(draft("Chúng ta cầu xin.", id: id), now: 0.5)
        #expect(stabilizer.flush(now: 0.8).isEmpty)
        let outputs = stabilizer.flush(now: 1.2)
        #expect(outputs.compactMap(\.committed).map(\.text) == ["Chúng ta cầu xin."])
    }

    @Test("Dấu phẩy chỉ cắt khi đủ minWords")
    func commaNeedsMinWords() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        let outputs = stabilizer.hold(draft("Hôm nay, chúng ta cùng nhau,", id: id), from: 0, to: 0.8)
        #expect(outputs.compactMap(\.committed).map(\.text) == ["Hôm nay, chúng ta cùng nhau,"])
    }

    @Test("Phần ổn định đạt maxWords: cắt ở ranh giới cụm phía trước")
    func maxWordsCutsAtPhrase() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        let text = filler(9) + " và " + filler(10)
        let outputs = stabilizer.hold(draft(text, id: id), from: 0, to: 0.8)
        let first = outputs.compactMap(\.committed).first?.text
        #expect(first == filler(9))
    }

    @Test("Không cắt giữa mục bảng thuật ngữ")
    func maxWordsKeepsGlossaryEntry() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        let text = filler(12) + " Đức Chúa Jêsus Christ " + filler(6)
        let outputs = stabilizer.hold(draft(text, id: id), from: 0, to: 0.8)
        let texts = outputs.compactMap(\.committed).map(\.text)
        #expect(texts.first == filler(12))
        #expect(!texts.contains { $0.hasSuffix("Đức") || $0.hasSuffix("Chúa") || $0.hasSuffix("Jêsus") })
    }

    @Test("Không cắt giữa địa chỉ Kinh Thánh")
    func keepsScriptureReference() {
        var stabilizer = DraftStabilizer(limits: .init(minWords: 2, maxWords: 6, maxHold: 100))
        let id = UUID()
        var outputs = stabilizer.hold(draft("Hãy đọc sách Giăng đoạn 3 câu 16 với tôi", id: id), from: 0, to: 0.8)
        outputs += stabilizer.flush(now: 2)
        let texts = outputs.compactMap(\.committed).map(\.text)
        #expect(texts.joined(separator: " ") == "Hãy đọc sách Giăng đoạn 3 câu 16 với tôi")
        #expect(texts.contains { $0.contains("Giăng đoạn 3 câu 16") })
    }

    @Test("Chờ quá maxHold: chốt phần ổn định hiện có khi đủ minWords")
    func maxHoldCommits() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        _ = stabilizer.ingest(draft("chúng ta cùng nhau", id: id), now: 0)
        _ = stabilizer.ingest(draft("chúng ta cùng nhau suy", id: id), now: 0.4)
        _ = stabilizer.ingest(draft("chúng ta cùng nhau suy gẫm", id: id), now: 1.8)
        #expect(stabilizer.flush(now: 1.9).isEmpty)
        let outputs = stabilizer.ingest(draft("chúng ta cùng nhau suy gẫm về", id: id), now: 2.0)
        #expect(outputs.compactMap(\.committed).map(\.text) == ["chúng ta cùng nhau suy"])
    }

    @Test("Cụm ngắn không dấu chưa tới maxHold thì chờ")
    func shortPhraseWaits() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        _ = stabilizer.ingest(draft("chúng ta cùng", id: id), now: 0)
        _ = stabilizer.ingest(draft("chúng ta cùng nhau", id: id), now: 0.5)
        #expect(stabilizer.flush(now: 1.0).isEmpty)
    }

    // MARK: Quy tắc 4: lặng

    @Test("Lặng quá silence: chốt hết phần đuôi, kể cả cụm ngắn")
    func silenceCommitsAll() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        _ = stabilizer.ingest(draft("Xin chào", id: id), now: 0)
        #expect(stabilizer.flush(now: 0.5).isEmpty)
        #expect(stabilizer.flush(now: 0.6).compactMap(\.committed).map(\.text) == ["Xin chào"])
        #expect(!stabilizer.hasPendingWords)
    }

    // MARK: Quy tắc 1: ghép bản nháp với phần đã chốt

    @Test("Bộ nhận dạng đổi từ đã chốt: phần đuôi vẫn đúng chỗ, không lặp")
    func anchorsAfterChangedCommittedWord() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        var outputs = stabilizer.ingest(draft("Vì Đức Chúa Trời yêu thương thế gian,", id: id), now: 0)
        outputs += stabilizer.flush(now: 0.8)
        outputs += stabilizer.ingest(draft("Vì Đức Chúa Trời yêu thương thế giới, đến nỗi đã ban", id: id), now: 1)
        outputs += stabilizer.flush(now: 2)
        let final = "Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài."
        outputs += stabilizer.ingest(draft(final, id: id, final: true), now: 3)
        let texts = reconstruct(outputs).map(\.text)
        #expect(texts.joined(separator: " ") == final)
        #expect(outputs.allSatisfy { $0.revision == nil })
    }

    @Test("Bộ nhận dạng bớt từ cuối đã chốt: không sinh từ lặp")
    func shorterDraftDoesNotDuplicate() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        var outputs = stabilizer.ingest(draft("Chúng ta hãy cầu nguyện.", id: id), now: 0)
        outputs += stabilizer.flush(now: 0.8)
        outputs += stabilizer.ingest(draft("Chúng ta hãy", id: id), now: 1)
        outputs += stabilizer.ingest(draft("Chúng ta hãy cầu nguyện. Amen", id: id), now: 1.2)
        outputs += stabilizer.flush(now: 2)
        #expect(reconstruct(outputs).map(\.text) == ["Chúng ta hãy cầu nguyện.", "Amen"])
    }

    // MARK: Quy tắc 5: đoạn chốt thật

    @Test("Đoạn chốt thật dài hơn: chỉ chốt nốt phần mới")
    func finalAddsRemainder() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        var outputs = stabilizer.ingest(draft("Chúa là Đấng chăn giữ tôi.", id: id), now: 0)
        outputs += stabilizer.flush(now: 0.8)
        let final = draft("Chúa là Đấng chăn giữ tôi. Tôi sẽ chẳng thiếu thốn gì.", id: id, end: 4, final: true)
        outputs += stabilizer.ingest(final, now: 12)
        #expect(reconstruct(outputs).map(\.text) == ["Chúa là Đấng chăn giữ tôi.", "Tôi sẽ chẳng thiếu thốn gì."])
        #expect(outputs.allSatisfy { $0.revision == nil })
        let last = outputs.compactMap(\.committed).last
        #expect(last?.endTime == 4)
    }

    @Test("Cụm đã chốt khác nhiều trong reviseWindow: phát revise với chữ mới")
    func reviseWhenDifferent() throws {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        var outputs = stabilizer.ingest(draft("Chúng ta hãy cầu nguyện cho Hội Thánh.", id: id), now: 0)
        outputs += stabilizer.flush(now: 0.8)
        let chunk = try #require(outputs.first?.committed)
        let final = draft("Chúng ta hãy cầu xin cho đất nước.", id: id, final: true)
        let more = stabilizer.ingest(final, now: 5)
        #expect(more == [.revise(id: chunk.id, text: "Chúng ta hãy cầu xin cho đất nước.")])
        #expect(stabilizer.stats.revisions == 1)
    }

    @Test("Khác dưới ngưỡng (hoa thường, dấu câu, một từ): không revise")
    func smallDifferenceIgnored() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        var outputs = stabilizer.ingest(draft("chúng ta hãy cầu nguyện cho hội thánh.", id: id), now: 0)
        outputs += stabilizer.flush(now: 0.8)
        let final = draft("Chúng ta hãy cầu nguyện cho Hội Thánh!", id: id, final: true)
        #expect(stabilizer.ingest(final, now: 5).isEmpty)
        var other = DraftStabilizer()
        let second = UUID()
        _ = other.ingest(draft("Chúng ta hãy cầu nguyện cho Hội Thánh.", id: second), now: 0)
        _ = other.flush(now: 0.8)
        #expect(other.ingest(draft("Chúng ta hãy cầu nguyện với Hội Thánh.", id: second, final: true), now: 5).isEmpty)
    }

    @Test("Quá reviseWindow: không revise, không lặp phần đã chốt")
    func noReviseAfterWindow() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        var outputs = stabilizer.ingest(draft("Chúng ta hãy cầu nguyện cho Hội Thánh.", id: id), now: 0)
        outputs += stabilizer.flush(now: 0.8)
        let final = draft("Chúng ta hãy cầu xin cho đất nước. Amen.", id: id, final: true)
        outputs += stabilizer.ingest(final, now: 20)
        #expect(outputs.allSatisfy { $0.revision == nil })
        #expect(reconstruct(outputs).map(\.text) == ["Chúng ta hãy cầu nguyện cho Hội Thánh.", "Amen."])
    }

    @Test("Bộ nhận dạng đổi hết một cụm: revise thay cả cụm")
    func reviseToEmpty() throws {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        var outputs = stabilizer.ingest(draft("Ừm à, chúng ta hãy cầu nguyện.", id: id), now: 0)
        outputs += stabilizer.flush(now: 0.8)
        #expect(outputs.compactMap(\.committed).count == 1)
        let final = draft("Xin chào.", id: id, final: true)
        let more = stabilizer.ingest(final, now: 3)
        let revision = try #require(more.first?.revision)
        #expect(revision.text == "Xin chào.")
    }

    @Test("id cụm tất định: cùng chuỗi vào cho cùng id")
    func deterministicIDs() {
        let scenario = DraftScenario(utterances: [Array(sermonWords.prefix(30))], errorRate: 0.1)
        let first = scenario.run(seed: 3).1.compactMap(\.committed).map(\.id)
        let second = scenario.run(seed: 3).1.compactMap(\.committed).map(\.id)
        #expect(first == second)
        #expect(Set(first).count == first.count)
    }

    // MARK: Quy tắc 6: bất biến

    @Test("Bất biến trên kịch bản kiểu Gemini, kiểu chốt nhanh, không có đoạn chốt")
    func invariantOnScenarios() {
        let utterances = stride(from: 0, to: sermonWords.count, by: 25).map {
            Array(sermonWords[$0..<min(sermonWords.count, $0 + 25)])
        }
        let expected = sermonWords.map { TextWords.key($0) }
        for scenario in [
            DraftScenario(utterances: utterances),
            DraftScenario(utterances: utterances, finalDelay: 0.05...0.2),
            DraftScenario(utterances: utterances, draftsOnly: true),
            DraftScenario(utterances: utterances, finalDelay: 0...0),
        ] {
            let outputs = scenario.run(seed: 1).1
            let words = reconstruct(outputs).flatMap { keys($0.text) }
            #expect(words == expected)
        }
    }

    @Test("Bất biến trên 1.000 kịch bản ngẫu nhiên có hạt giống")
    func invariantOnRandomScenarios() {
        let limit = ProcessInfo.processInfo.environment["TRINHCHIEU_FUZZ_LIMIT"].flatMap { Int($0) }.map { $0 * 50 }
        let runs = min(limit ?? 1_000, 1_000)
        for seed in 0..<UInt64(runs) {
            var random = SeededGenerator(state: seed &* 7_919)
            let count = Int.random(in: 1...40, using: &random)
            let start = Int.random(in: 0..<(sermonWords.count - count), using: &random)
            let words = Array(sermonWords[start..<(start + count)])
            let split = Int.random(in: 1...count, using: &random)
            let utterances = [Array(words[..<split]), Array(words[split...])].filter { !$0.isEmpty }
            let errorRate = [0, 0, 0.1, 0.3][Int.random(in: 0..<4, using: &random)]
            let delay = [0.0, 0.2, 3, 12][Int.random(in: 0..<4, using: &random)]
            let scenario = DraftScenario(
                utterances: utterances, rate: Double.random(in: 2...5, using: &random), errorRate: errorRate,
                finalDelay: delay...delay)
            let outputs = scenario.run(seed: seed).1
            let got = reconstruct(outputs).flatMap { keys($0.text) }
            let expected = words.map { TextWords.key($0) }
            if errorRate == 0 {
                #expect(got == expected, "hạt giống \(seed)")
            } else {
                // Sai khác dưới ngưỡng được giữ (quy tắc 5): tối đa một phần tư số từ, không lặp cả cụm.
                let distance = DraftStabilizer.editDistance(got, expected)
                #expect(Double(distance) <= 0.25 * Double(expected.count) + 1, "hạt giống \(seed)")
                #expect(got.count <= expected.count + expected.count / 4 + 1, "hạt giống \(seed)")
            }
        }
    }

    // MARK: Trễ và số lần dịch

    @Test("Kịch bản kiểu Gemini: trễ chốt trung vị dưới 1,5 giây, phân vị 95 dưới 3 giây")
    func latencyOnGeminiStyle() {
        let utterances = stride(from: 0, to: sermonWords.count, by: 40).map {
            Array(sermonWords[$0..<min(sermonWords.count, $0 + 40)])
        }
        var delays: [TimeInterval] = []
        var commits = 0
        var revisions = 0
        for seed in 0..<5 as Range<UInt64> {
            for rate in [3.0, 4.0] {
                let scenario = DraftScenario(utterances: utterances, rate: rate, errorRate: 0.15)
                let (stabilizer, _) = scenario.run(seed: seed)
                delays += stabilizer.stats.commitDelays
                commits += stabilizer.stats.commits
                revisions += stabilizer.stats.revisions
            }
        }
        let median = percentile(delays, 0.5)
        let p95 = percentile(delays, 0.95)
        print("Trễ chốt cụm: trung vị \(median) s, p95 \(p95) s, \(commits) cụm, \(revisions) lần sửa")
        #expect(median < 1.5)
        #expect(p95 < 3)
        #expect(Double(revisions) < 0.1 * Double(commits))
    }

    // MARK: Độ bền

    @Test("Chuỗi rỗng, khoảng trắng, đoạn chốt rỗng: không ra gì, không sập")
    func emptyInput() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        #expect(stabilizer.ingest(draft("", id: id), now: 0).isEmpty)
        #expect(stabilizer.ingest(draft("   ", id: id), now: 0.1).isEmpty)
        #expect(stabilizer.flush(now: 5).isEmpty)
        #expect(stabilizer.ingest(draft("", id: UUID(), final: true), now: 6).isEmpty)
    }

    @Test("Một từ dài 100.000 ký tự")
    func hugeWord() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        let word = String(repeating: "a", count: 100_000)
        _ = stabilizer.ingest(draft(word, id: id), now: 0)
        let outputs = stabilizer.flush(now: 1)
        #expect(outputs.compactMap(\.committed).map(\.text) == [word])
    }

    @Test("10.000 bản nháp cho một lời: bộ nhớ có trần, không sập")
    func manyDrafts() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        var words: [String] = []
        var outputs: [DraftStabilizer.Output] = []
        for index in 0..<10_000 {
            if index.isMultiple(of: 50) { words.append("lời\(index / 50)") }
            let now = Double(index) * 0.01
            outputs += stabilizer.ingest(draft(words.joined(separator: " "), id: id), now: now)
            if index.isMultiple(of: 10) { outputs += stabilizer.flush(now: now) }
        }
        outputs += stabilizer.flush(now: 200)
        let got = reconstruct(outputs).flatMap { keys($0.text) }
        #expect(got == words.map { TextWords.key($0) })
        #expect(stabilizer.stats.commitDelays.count <= DraftStabilizer.Stats.maxDelays)
    }

    @Test("Bản nháp không ổn định mãi: phần đuôi có trần maxTailWords")
    func tailIsBounded() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        var outputs: [DraftStabilizer.Output] = []
        for index in 0..<400 {
            // Mỗi bản nháp đổi hết từ: không bao giờ ổn định.
            let text = (0...index).map { "w\($0)v\(index)" }.joined(separator: " ")
            outputs += stabilizer.ingest(draft(text, id: id), now: Double(index) * 0.05)
        }
        let committed = outputs.compactMap(\.committed).reduce(0) { $0 + TextWords.pieces($1.text).count }
        #expect(committed >= 400 - DraftStabilizer.maxTailWords)
    }

    @Test("Thời gian lùi: coi như đứng yên, không sập, không chốt sai")
    func timeGoingBackwards() {
        var stabilizer = DraftStabilizer()
        let id = UUID()
        _ = stabilizer.ingest(draft("Chúa yêu thương thế gian.", id: id), now: 10)
        #expect(stabilizer.flush(now: 5).isEmpty)
        #expect(stabilizer.flush(now: -.infinity).isEmpty)
        #expect(stabilizer.flush(now: .nan).isEmpty)
        #expect(stabilizer.flush(now: 10.8).compactMap(\.committed).map(\.text) == ["Chúa yêu thương thế gian."])
    }

    @Test("Nhiều lời song song quá trần: bỏ lời cũ nhất, không sập")
    func manyUtterances() {
        var stabilizer = DraftStabilizer()
        for index in 0..<(DraftStabilizer.maxUtterances * 3) {
            _ = stabilizer.ingest(draft("lời số \(index)", id: UUID()), now: Double(index) * 0.01)
        }
        #expect(stabilizer.trackedUtterances <= DraftStabilizer.maxUtterances)
    }
}
