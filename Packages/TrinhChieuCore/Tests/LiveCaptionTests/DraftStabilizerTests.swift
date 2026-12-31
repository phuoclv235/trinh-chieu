import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import LiveCaption

private let utteranceID = UUID(uuidString: "00000000-0000-4000-8000-0000000D0001")!

private func draft(_ text: String, at time: TimeInterval, id: UUID = utteranceID, final: Bool = false) -> DraftEvent {
    DraftEvent(
        segment: TranscriptSegment(
            id: id, language: .vietnamese, text: text, isFinal: final, startTime: 0, endTime: time),
        at: time)
}

/// Bản nháp lớn dần từng từ, mỗi `gap` giây một từ, bắt đầu lúc `start`.
private func growing(
    _ sentence: String, start: TimeInterval = 0, gap: TimeInterval = 0.25, id: UUID = utteranceID
) -> [DraftEvent] {
    let words = TextWords.pieces(sentence)
    return words.indices.map { draft(words[...$0].joined(separator: " "), at: start + gap * Double($0), id: id) }
}

@Suite("Chốt sớm bản nháp")
struct DraftStabilizerTests {
    @Test("Đoạn chốt tới trước khi có gì để tự chốt: cho qua nguyên vẹn, ngay lập tức (quy tắc 7)")
    func fastFinalPassesThrough() {
        var stabilizer = DraftStabilizer()
        let segment = TranscriptSegment(
            id: utteranceID, language: .english, text: "Good morning church.", isFinal: true, startTime: 1,
            endTime: 2.5, confidence: 0.8)
        let outputs = stabilizer.ingest(segment, now: 2.6)
        #expect(outputs == [.commit(segment)])
        #expect(stabilizer.openUtterances == 0)
    }

    @Test("Bản nháp vài từ rồi đoạn chốt tới ngay: cho qua nguyên vẹn, không lặp")
    func shortDraftsThenFinal() {
        let events = growing("Xin chào anh chị", gap: 0.1) + [draft("Xin chào anh chị em.", at: 0.4, final: true)]
        let outcome = runDrafts(events)
        #expect(outcome.commits.count == 1)
        #expect(outcome.commits.first?.id == utteranceID)
        #expect(outcome.words(of: utteranceID) == ["Xin", "chào", "anh", "chị", "em."])
    }

    @Test("Dấu kết câu: chốt khi phần đó ổn định, kể cả cụm ngắn")
    func sentenceEndCommits() {
        let outcome = runDrafts(growing("Chào buổi sáng. Hôm nay"), extra: 0.9)
        let first = outcome.outputs.first
        guard case .commit(let segment)? = first?.output else {
            Issue.record("Không có cụm nào được chốt")
            return
        }
        #expect(segment.text == "Chào buổi sáng.")
        #expect(segment.isFinal)
        #expect(segment.id == DraftStabilizer.chunkID(utterance: utteranceID, firstWord: 0))
        // Từ "sáng." xuất hiện lúc 0,5 giây, ổn định sau 0,6 giây.
        #expect(abs((first?.at ?? 0) - 1.1) < 0.05)
    }

    @Test("Dấu phẩy chốt khi đủ minWords, không chốt cụm hai từ")
    func softTerminatorNeedsMinWords() {
        let short = runDrafts(growing("Chúa ơi, xin thương xót"), extra: 0.7)
        #expect(!short.commits.contains { $0.text == "Chúa ơi," })

        let long = runDrafts(growing("Chúng ta cảm tạ Chúa, vì Ngài"), extra: 0.7)
        #expect(long.commits.first?.text == "Chúng ta cảm tạ Chúa,")
    }

    @Test("Chờ quá maxHold: chốt phần ổn định hiện có")
    func maxHoldCommitsStablePrefix() {
        // Từ mới cứ 0,5 giây một lần: phần ổn định luôn thiếu từ cuối.
        let events = growing("anh chị em thân mến hôm nay chúng ta", gap: 0.5)
        let outcome = runDrafts(events, extra: 0)
        let first = outcome.outputs.first
        guard case .commit(let segment)? = first?.output else {
            Issue.record("Không có cụm nào được chốt")
            return
        }
        // Từ đầu xuất hiện lúc 0; chốt lúc 1,8 giây, các từ tới lúc 1,0 giây đã ổn định.
        #expect(abs((first?.at ?? 0) - 1.8) < 0.05)
        #expect(segment.text == "anh chị em")
    }

    @Test("Đạt maxWords: cắt ở ranh giới cụm, không xé mục bảng thuật ngữ")
    func maxWordsCutsAtPhraseBoundary() {
        let text =
            "chúng ta cùng nhau cảm tạ Đức Chúa Jêsus Christ vì tình yêu thương lớn lao mà Ngài dành cho mọi người"
        var stabilizer = DraftStabilizer()
        _ = stabilizer.ingest(draft(text, at: 0).segment, now: 0)
        // Cùng chữ tới lại lúc 0,6 giây (chưa lặng): cả câu đã ổn định.
        let outputs = stabilizer.ingest(draft(text, at: 0.6).segment, now: 0.6)
        guard case .commit(let segment)? = outputs.first else {
            Issue.record("Không có cụm nào được chốt")
            return
        }
        let words = TextWords.pieces(segment.text)
        #expect(words.count <= 14)
        #expect(words.count >= 7)
        #expect(!segment.text.hasSuffix("Đức Chúa"))
        #expect(!segment.text.hasSuffix("Đức Chúa Jêsus"))
        #expect(!segment.text.hasSuffix("Đức"))
    }

    @Test("Lặng: chốt hết phần còn lại, kể cả từ chưa ổn định")
    func silenceCommitsEverything() {
        var stabilizer = DraftStabilizer()
        _ = stabilizer.ingest(draft("xin mời Hội", at: 0).segment, now: 0)
        _ = stabilizer.ingest(draft("xin mời Hội Thánh", at: 0.3).segment, now: 0.3)
        #expect(stabilizer.flush(now: 0.8).isEmpty)
        let outputs = stabilizer.flush(now: 0.95)
        guard case .commit(let segment)? = outputs.first else {
            Issue.record("Không chốt khi lặng")
            return
        }
        #expect(segment.text == "xin mời Hội Thánh")
        #expect(!stabilizer.hasPendingText)
    }

    @Test("Đoạn chốt thật: chốt nốt phần chưa chốt, không lặp, không sót")
    func finalCompletesRemainder() {
        var events = growing("Hôm nay chúng ta học Lời Chúa.")
        events.append(draft("Hôm nay chúng ta học Lời Chúa. Xin", at: 3.25))
        events.append(draft("Hôm nay chúng ta học Lời Chúa. Xin cùng", at: 3.5))
        events.append(draft("Hôm nay chúng ta học Lời Chúa. Xin cùng cầu nguyện.", at: 3.6, final: true))
        let outcome = runDrafts(events)
        #expect(outcome.revises == 0)
        #expect(
            outcome.words(of: utteranceID) == TextWords.pieces("Hôm nay chúng ta học Lời Chúa. Xin cùng cầu nguyện."))
        #expect(outcome.commits.contains { $0.text.hasSuffix("Lời Chúa.") })
        #expect(outcome.commits.last?.text == "Xin cùng cầu nguyện.")
    }

    @Test("Đoạn chốt khác ít: giữ bản đã hiện; khác nhiều trong reviseWindow: sửa; quá reviseWindow: bỏ qua")
    func revisionRules() {
        // "Phao lô viết thư cho" chốt lúc 1,8 giây (chờ quá maxHold); "Hội Thánh tại" khi lặng lúc 2,6 giây; "Rô-ma."
        // trùng tên sách đứng cuối nên chờ tới 5,6 giây (hai lần maxHold) hoặc tới đoạn chốt.
        let drafts = growing("Phao lô viết thư cho Hội Thánh tại Rô-ma.")

        let small = runDrafts(drafts + [draft("Phao-lô viết thư cho Hội Thánh tại Rô-ma.", at: 4, final: true)])
        #expect(small.revises == 0)

        let large = runDrafts(drafts + [draft("Phao-lô viết thơ gửi Hội Thánh ở Rô-ma.", at: 4, final: true)])
        // Cụm đầu khác 2 trên 5 âm tiết, cụm sau 1 trên 3: sửa cả hai.
        #expect(large.revises == 2)
        #expect(large.words(of: utteranceID) == TextWords.pieces("Phao-lô viết thơ gửi Hội Thánh ở Rô-ma."))

        let late = runDrafts(drafts + [draft("Phao-lô viết thơ gửi Hội Thánh ở Rô-ma.", at: 12, final: true)])
        #expect(late.revises == 0)
    }

    @Test("Bản nháp và đoạn chốt tới sau khi lời đã đóng: bỏ")
    func lateSegmentsAreIgnored() {
        var stabilizer = DraftStabilizer()
        let final = draft("Amen.", at: 1, final: true).segment
        #expect(stabilizer.ingest(final, now: 1).count == 1)
        #expect(stabilizer.ingest(draft("Amen", at: 1.1).segment, now: 1.1).isEmpty)
        #expect(stabilizer.ingest(final, now: 1.2).isEmpty)
        #expect(stabilizer.flush(now: 5).isEmpty)
    }

    @Test("Lời nối tiếp sau quãng lặng dài hơn reviseWindow (cùng mã lời): chữ mới vẫn được chốt, không lặp")
    func utteranceContinuesAfterLongPause() {
        var events = growing("Lắng nghe Lời Chúa câu 16")
        events += growing("Lắng nghe Lời Chúa câu 16 God so loved the world", start: 12).suffix(5)
        let outcome = runDrafts(events)
        let words = outcome.words(of: utteranceID)
        #expect(words.suffix(5) == ["God", "so", "loved", "the", "world"])
        #expect(words.filter { $0 == "16" }.count == 1)
    }

    @Test("Bản nháp đổi vài từ đã chốt: không lặp, không sót từ")
    func committedWordsReshuffled() {
        var events = growing("Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài", gap: 0.2)
        // Bộ nhận dạng gộp "thế gian," thành một từ trong bản nháp sau.
        events.append(draft("Đức Chúa Trời yêu thương thế-gian, đến nỗi đã ban Con một của Ngài cho", at: 4))
        events.append(draft("Đức Chúa Trời yêu thương thế-gian, đến nỗi đã ban Con một của Ngài cho chúng", at: 4.2))
        let outcome = runDrafts(events)
        let words = outcome.words(of: utteranceID)
        #expect(words.last == "chúng")
        #expect(words.filter { $0 == "Ngài" }.count == 1)
        #expect(words.filter { $0 == "Đức" }.count == 1)
    }
}

@Suite("Chốt sớm: địa chỉ Kinh Thánh")
struct DraftStabilizerReferenceTests {
    @Test(
        "Nhận địa chỉ đang đọc dở",
        arguments: [
            ("Xin mở Kinh Thánh ra sách Giăng", true), ("ra sách Giăng đoạn", true), ("đọc Giăng ba", true),
            ("đọc Giăng ba câu", true), ("Giăng ba câu mười", true), ("đọc Sáng thế", true),
            ("Thi Thiên hai mươi ba câu", true), ("Giăng ba câu mười sáu", false), ("Giăng ba mười sáu", false),
            ("Giăng nói rằng", false), ("chúng ta cảm tạ Chúa", false), ("", false), ("đọc Thi", false),
            ("Giăng ba câu mười sáu và", false),
        ])
    func openReferenceVietnamese(text: String, expected: Bool) {
        #expect(SpokenReferenceDetector().endsInsideReference(text, language: .vietnamese) == expected)
    }

    @Test(
        "Nhận địa chỉ đang đọc dở, tiếng Anh",
        arguments: [
            ("Turn with me to John chapter", true), ("John three verse", true), ("Romans eight twenty", true),
            ("John three verse sixteen", false), ("Psalm twenty three verse four", false), ("the love of God", false),
        ])
    func openReferenceEnglish(text: String, expected: Bool) {
        #expect(SpokenReferenceDetector().endsInsideReference(text, language: .english) == expected)
    }

    @Test("\"Giăng ba\" rồi \"mười sáu\": không chốt giữa địa chỉ, bộ nhận địa chỉ thấy đủ câu")
    func referenceIsNotTorn() {
        // "Giăng ba" ổn định từ lúc 1,9 giây; "mười sáu" tới sau 1,1 giây ngập ngừng.
        var events = growing("Hôm nay chúng ta đọc sách Giăng ba", gap: 0.25)
        events += [
            draft("Hôm nay chúng ta đọc sách Giăng ba mười", at: 2.9),
            draft("Hôm nay chúng ta đọc sách Giăng ba mười sáu", at: 3.1),
            draft("Hôm nay chúng ta đọc sách Giăng ba mười sáu cùng nhau", at: 3.4),
        ]
        let outcome = runDrafts(events)
        var position = 0
        var boundaries: [Int] = []
        for commit in outcome.commits {
            position += TextWords.pieces(commit.text).count
            boundaries.append(position)
        }
        // "ba" là từ thứ 8: không có cụm nào kết thúc ở đó.
        #expect(!boundaries.contains(8))
        #expect(!boundaries.contains(7))

        // Bộ nhận địa chỉ trên cụm nối đuôi 6 từ của cụm trước thấy Giăng 3:16.
        let detector = SpokenReferenceDetector()
        var context: [String] = []
        var found: [String] = []
        for commit in outcome.commits {
            let text = (context + [commit.text]).joined(separator: " ")
            found += detector.detect(in: text, language: .vietnamese).map(\.reference.canonical)
            context = Array((context + TextWords.pieces(commit.text)).suffix(DraftStabilizer.referenceContextWords))
        }
        #expect(found.contains("Giăng 3:16"))
    }

    @Test("Địa chỉ đang đọc dở không chờ mãi: quá hai lần maxHold thì chốt")
    func openReferenceHoldIsBounded() {
        var stabilizer = DraftStabilizer()
        _ = stabilizer.ingest(draft("sách Giăng ba", at: 0).segment, now: 0)
        var committedAt: [String: TimeInterval] = [:]
        // Bản nháp giữ nguyên chữ mỗi 0,1 giây (không lặng), tới 5 giây.
        for tick in 1...50 {
            let now = Double(tick) / 10
            let outputs =
                stabilizer.ingest(draft("sách Giăng ba", at: now).segment, now: now) + stabilizer.flush(now: now)
            for case .commit(let segment) in outputs where committedAt[segment.text] == nil {
                committedAt[segment.text] = now
            }
        }
        // "sách" chốt riêng khi chờ quá maxHold; "Giăng ba" chờ tới hai lần maxHold.
        #expect(committedAt["sách"].map { abs($0 - 1.8) < 0.05 } == true)
        #expect(committedAt["Giăng ba"].map { abs($0 - 3.6) < 0.05 } == true)
    }
}

@Suite("Chốt sớm: kịch bản kiểu Gemini")
struct DraftStabilizerScenarioTests {
    @Test("Bài giảng 30 câu, bản nháp kiểu Gemini: trễ chốt trung vị dưới 1,5 giây, p95 dưới 3 giây")
    func geminiLatency() throws {
        let sermon = try fixtureLines("sermon-vi")
        var all: [TimeInterval] = []
        for seed: UInt64 in 1...3 {
            let script = GeminiScript(sermon, seed: seed)
            let outcome = runDrafts(script.events)
            all += outcome.latencies(script.events)
            for id in script.ids {
                #expect(draftKeys(outcome.words(of: id)) == draftKeys(script.finals[id] ?? []))
            }
        }
        let median = percentile(all, 0.5)
        let p95 = percentile(all, 0.95)
        print("Trễ chốt cụm kiểu Gemini: trung vị \(median) s, p95 \(p95) s, \(all.count) từ")
        #expect(median < 1.5)
        #expect(p95 < 3)
    }

    @Test("Kịch bản có nghe nhầm và đoạn chốt tới sớm: có sửa, tỉ lệ sửa dưới 10%")
    func reviseRate() throws {
        let sermon = try fixtureLines("sermon-vi")
        let misheard: [Int: [Int: String]] = [3: [1: "Rô", 2: "Mai", 3: "Nam"], 17: [4: "ba", 5: "tơ", 6: "hai"]]
        let script = GeminiScript(sermon, seed: 9, finalDelay: 0.5...3, misheard: misheard)
        let outcome = runDrafts(script.events)
        let rate = Double(outcome.revises) / Double(max(1, outcome.commits.count))
        print("Sửa \(outcome.revises) trên \(outcome.commits.count) cụm")
        #expect(outcome.revises >= 1)
        #expect(rate < 0.1)
        for id in script.ids {
            let words = draftKeys(outcome.words(of: id))
            let final = draftKeys(script.finals[id] ?? [])
            #expect(DraftStabilizer.difference(words, final) <= 0.25)
        }
    }

    @Test("Tệp mẫu phien-nhap-gemini.jsonl: mọi lời ghép lại đủ từ, không lặp")
    func fixtureFile() throws {
        let url = try #require(
            Bundle.module.url(forResource: "phien-nhap-gemini", withExtension: "jsonl", subdirectory: "Fixtures"))
        struct Line: Decodable {
            var receivedAt: Double
        }
        let decoder = JSONDecoder()
        var events: [DraftEvent] = []
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
            let data = Data(line.utf8)
            events.append(
                DraftEvent(
                    segment: try decoder.decode(TranscriptSegment.self, from: data),
                    at: try decoder.decode(Line.self, from: data).receivedAt))
        }
        let finals = events.filter(\.segment.isFinal).map(\.segment)
        #expect(finals.count == 12)
        let outcome = runDrafts(events)
        for final in finals {
            let words = draftKeys(outcome.words(of: final.id))
            let expected = draftKeys(TextWords.pieces(final.text))
            #expect(words.count == expected.count)
            #expect(DraftStabilizer.difference(words, expected) <= 0.25)
        }
    }

    @Test("1.000 kịch bản ngẫu nhiên không nghe nhầm: ghép lại đúng chữ chốt, không sửa (bất biến 6)")
    func randomExactScenarios() {
        let vocabulary = [
            "Đức", "Chúa", "Trời", "yêu", "thương,", "Hội", "Thánh", "cầu", "nguyện.", "và", "Giê-ru-sa-lem",
            "ân", "điển", "Giăng", "ba", "mười", "sáu", "đoạn", "câu", "the", "Lord", "is", "good.", "Amen.",
            "chúng", "ta", "hôm", "nay", "Zoom", "anh", "chị", "em", "Rô-ma", "tám:",
        ]
        var random = SeededGenerator(state: 3026)
        for run in 0..<CorpusBudget.rounds(1000, tsan: 100) {
            var sentences: [String] = []
            for _ in 0..<Int.random(in: 1...3, using: &random) {
                let count = Int.random(in: 1...24, using: &random)
                let words = (0..<count).map { _ in vocabulary.randomElement(using: &random)! }
                sentences.append(words.joined(separator: " "))
            }
            let delay = Double.random(in: 0.2...14, using: &random)
            let script = GeminiScript(sentences, seed: UInt64(run), finalDelay: delay...(delay + 1))
            let outcome = runDrafts(script.events)
            #expect(outcome.revises == 0)
            for id in script.ids {
                let words = draftKeys(outcome.words(of: id))
                let final = draftKeys(script.finals[id] ?? [])
                if words != final {
                    Issue.record("Lượt \(run): \(outcome.words(of: id)) khác \(script.finals[id] ?? [])")
                    return
                }
            }
        }
    }

    @Test("1.000 kịch bản ngẫu nhiên có nghe nhầm, thêm, bớt từ: không sập, sai khác có trần")
    func randomRevisedScenarios() {
        let vocabulary = ["Chúa", "Trời", "yêu", "thương", "Hội", "Thánh", "và", "ân", "điển", "Lord", "grace"]
        var random = SeededGenerator(state: 4026)
        let limits = DraftStabilizer.Limits(reviseWindow: 1_000_000)
        for run in 0..<CorpusBudget.rounds(1000, tsan: 100) {
            let count = Int.random(in: 1...30, using: &random)
            var words = (0..<count).map { _ in vocabulary.randomElement(using: &random)! }
            var misheard: [Int: String] = [:]
            for index in words.indices where Double.random(in: 0..<1, using: &random) < 0.15 {
                misheard[index] = "nhầm\(index)"
            }
            if Bool.random(using: &random), words.count > 2 {
                words.remove(at: Int.random(in: 0..<words.count, using: &random))
            }
            let delay = Double.random(in: 0.2...14, using: &random)
            let script = GeminiScript(
                [words.joined(separator: " ")], seed: UInt64(run), finalDelay: delay...(delay + 1),
                misheard: [0: misheard])
            let outcome = runDrafts(script.events, limits: limits)
            for id in script.ids {
                let result = draftKeys(outcome.words(of: id))
                let final = draftKeys(script.finals[id] ?? [])
                if DraftStabilizer.difference(result, final) > 0.5 {
                    Issue.record("Lượt \(run): \(outcome.words(of: id)) quá khác \(script.finals[id] ?? [])")
                    return
                }
            }
        }
    }
}

@Suite("Chốt sớm: độ bền")
struct DraftStabilizerRobustnessTests {
    @Test("Chuỗi rỗng, khoảng trắng: không ra gì, không sập")
    func emptyText() {
        var stabilizer = DraftStabilizer()
        #expect(stabilizer.ingest(draft("", at: 0).segment, now: 0).isEmpty)
        #expect(stabilizer.ingest(draft("   ", at: 0.1).segment, now: 0.1).isEmpty)
        #expect(stabilizer.flush(now: 2).isEmpty)
        #expect(stabilizer.ingest(draft(" ", at: 2.1, final: true).segment, now: 2.1).isEmpty)
    }

    @Test("Một từ dài 100.000 ký tự: cắt, không sập")
    func hugeWord() {
        var stabilizer = DraftStabilizer()
        let word = String(repeating: "a", count: 100_000)
        _ = stabilizer.ingest(draft(word, at: 0).segment, now: 0)
        let outputs = stabilizer.flush(now: 1) + stabilizer.ingest(draft(word, at: 1.1, final: true).segment, now: 1.1)
        for case .commit(let segment) in outputs {
            #expect(segment.text.count <= DraftStabilizer.maxTextLength)
        }
        #expect(!outputs.isEmpty)
    }

    @Test("Lời nói liền vượt 4.000 ký tự: phần sau vẫn được chốt, không lặp, đoạn chốt không sửa cụm đầu (K10)")
    func longUtteranceKeepsCommitting() {
        var stabilizer = DraftStabilizer()
        var sentences: [String] = []
        var index = 0
        while sentences.joined(separator: " ").utf8.count < 6_000 {
            sentences.append("Câu số \(index) nói về tình yêu thương của Chúa dành cho mọi người.")
            index += 1
        }
        var committed: [String] = []
        var draftText = ""
        var now = 0.0
        for sentence in sentences {
            draftText += (draftText.isEmpty ? "" : " ") + sentence
            now += 1
            for output in stabilizer.ingest(draft(draftText, at: now).segment, now: now)
                + stabilizer.flush(now: now + 0.9)
            {
                if case .commit(let segment) = output { committed.append(segment.text) }
            }
        }
        let all = committed.joined(separator: " ")
        // Câu gần cuối (sau mốc 4.000 ký tự) đã được chốt.
        #expect(all.contains("Câu số \(index - 3) "), "\(all.suffix(200))")
        // Không lặp câu.
        #expect(all.components(separatedBy: "Câu số 5 ").count == 2)
        now += 1
        let final = stabilizer.ingest(draft(draftText, at: now, final: true).segment, now: now)
        #expect(!final.contains { if case .revise = $0 { return true } else { return false } })
    }

    @Test("10.000 bản nháp cho một lời: bộ nhớ có trần, chữ không lặp")
    func manyDrafts() {
        var stabilizer = DraftStabilizer()
        let words = TextWords.pieces("anh chị em thân mến chúng ta cùng cảm tạ Chúa vì một tuần lễ bình an")
        var committed = 0
        for index in 0..<CorpusBudget.rounds(10_000, tsan: 1_000) {
            let now = Double(index) / 10
            // Bản nháp co giãn liên tục: lúc dài lúc ngắn.
            let count = 1 + (index * 7) % words.count
            let text = words.prefix(count).joined(separator: " ")
            for output in stabilizer.ingest(draft(text, at: now).segment, now: now) + stabilizer.flush(now: now) {
                if case .commit(let segment) = output { committed += TextWords.pieces(segment.text).count }
            }
        }
        #expect(stabilizer.openUtterances <= 1)
        #expect(committed <= words.count)
    }

    @Test("Nhiều lời không bao giờ chốt: tối đa maxUtterances lời mở, lời cũ bị chốt hết")
    func manyUtterances() {
        var stabilizer = DraftStabilizer()
        var committed = 0
        for index in 0..<1000 {
            let id = UUID(hashing: "many:\(index)")
            let now = Double(index) * 0.05
            for output in stabilizer.ingest(draft("lời số \(index)", at: now, id: id).segment, now: now) {
                if case .commit = output { committed += 1 }
            }
            #expect(stabilizer.openUtterances <= DraftStabilizer.maxUtterances)
        }
        #expect(committed >= 1000 - DraftStabilizer.maxUtterances)
    }

    @Test("Thời gian lùi, NaN, vô hạn: không sập, không chốt lùi")
    func timeGoingBackwards() {
        var stabilizer = DraftStabilizer()
        _ = stabilizer.ingest(draft("xin chào anh chị em", at: 5).segment, now: 5)
        _ = stabilizer.ingest(draft("xin chào anh chị em thân", at: 2).segment, now: 2)
        _ = stabilizer.flush(now: .nan)
        _ = stabilizer.flush(now: -.infinity)
        var segment = draft("xin chào anh chị em thân mến", at: 3).segment
        segment.startTime = .nan
        segment.endTime = .infinity
        _ = stabilizer.ingest(segment, now: 3)
        let outputs = stabilizer.flush(now: 10)
        for case .commit(let committed) in outputs {
            #expect(committed.startTime.isFinite)
            #expect(committed.endTime.isFinite)
        }
        #expect(!stabilizer.hasPendingText)
    }

    @Test("Giới hạn hỏng về mặc định")
    func invalidLimits() {
        let limits = DraftStabilizer.Limits(
            stableFor: -1, minWords: 0, maxWords: -3, maxHold: .nan, silence: .infinity, reviseThreshold: 9,
            reviseWindow: -2
        ).validated
        let defaults = DraftStabilizer.Limits()
        #expect(limits.stableFor == defaults.stableFor)
        #expect(limits.minWords == 1)
        #expect(limits.maxWords == 1)
        #expect(limits.maxHold == defaults.maxHold)
        #expect(limits.silence == defaults.silence)
        #expect(limits.reviseThreshold == 1)
        #expect(limits.reviseWindow == defaults.reviseWindow)
    }

    @Test("Khoảng cách sửa và căn cụm theo chữ chốt")
    func alignmentHelpers() {
        #expect(DraftStabilizer.distance(["a", "b", "c"], ["a", "x", "c", "d"]) == 2)
        #expect(DraftStabilizer.difference([], []) == 0)
        // Ba cụm "a b" "c d" "e"; chữ chốt bỏ "c", thêm "f" cuối.
        let ends = DraftStabilizer.chunkBoundaries(
            [2, 2, 1], committed: ["a", "b", "c", "d", "e"], final: ["a", "b", "d", "e", "f"])
        #expect(ends == [2, 3, 4])
        #expect(DraftStabilizer.committedEnd(["a", "b", "c"], in: ["a", "b", "c", "d"]) == 3)
        #expect(DraftStabilizer.committedEnd(["Đức", "thế", "gian,"], in: ["Đức", "thế-gian,", "đến"]) == 2)
        #expect(DraftStabilizer.committedEnd(["Phao-lô", "viết"], in: ["Phao", "lô", "viết", "thư"]) == 3)
        #expect(DraftStabilizer.committedEnd(["a", "b", "c"], in: ["a"]) == 1)
    }
}
