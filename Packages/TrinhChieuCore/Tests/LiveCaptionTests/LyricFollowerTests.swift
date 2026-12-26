import CoreModel
import Foundation
import Testing

@testable import LiveCaption

/// Bài mẫu tự đặt, 8 trang (lời viết cho test, không phải bài có bản quyền).
enum SampleHymn {
    static let lines: [[String]] = [
        ["Sáng mai thức dậy nghe tiếng chim ca", "Lòng con dâng lên khúc hát tạ ơn"],
        ["Bước chân qua đồi xanh mát yên vui", "Nắng hồng soi sáng lối nhỏ quê hương"],
        ["Hãy cất tiếng hát vang lừng muôn nơi", "Tình yêu thương lớn lao tràn khắp đất"],
        ["Chiều buông trên sông gió nhẹ thổi qua", "Thuyền con trôi êm giữa dòng nước bạc"],
        ["Hãy cất tiếng hát vang lừng muôn nơi", "Tình yêu thương lớn lao tràn khắp đất"],
        ["Đêm khuya sao sáng lấp lánh trên cao", "Bình an phủ kín mái nhà thân thương"],
        ["Mai kia khi về quê thật vinh quang", "Gặp nhau trong tiếng nhạc vui đời đời"],
        ["Hãy cất tiếng hát vang lừng muôn nơi", "Tình yêu thương lớn lao tràn khắp đất"],
    ]

    static let chorusID = UUID(hashing: "hymn:chorus")

    /// Điệp khúc (trang 2, 4, 7) là cùng một trang, lần xuất hiện 0, 1, 2.
    static var pages: [LyricFollower.Page] {
        var occurrence = 0
        return lines.enumerated().map { index, lines in
            if index == 2 || index == 4 || index == 7 {
                defer { occurrence += 1 }
                return LyricFollower.Page(slideID: chorusID, occurrence: occurrence, lines: lines)
            }
            return LyricFollower.Page(slideID: UUID(hashing: "hymn:\(index)"), lines: lines)
        }
    }
}

@Suite("TA.7: bộ dò theo lời hát")
struct LyricFollowerTests {
    /// Bản chép hoàn hảo: không rơi, không sai, trễ cố định.
    static var perfect: SyntheticSinging {
        var singing = SyntheticSinging()
        singing.dropRate = 0
        singing.substituteRate = 0
        singing.delay = 0.6...0.6
        return singing
    }

    @Test("Bản chép hoàn hảo: gợi ý đúng cả 7 lần sang trang, không sai")
    func perfectTranscript() {
        let output = Self.perfect.make(pages: SampleHymn.pages, seed: 1)
        let report = LyricFollowEvaluation.run(pages: SampleHymn.pages, heard: output.heard, truth: output.truth)
        #expect(report.transitions == 7)
        #expect(report.hint.correct == 7, "\(report)")
        #expect(report.hint.wrong == 0 && report.hint.early == 0)
    }

    @Test("Bản tổng hợp rơi 50% từ, 20 hạt giống: gợi ý đúng từ 80% trung bình, sai không quá 5%")
    func droppedWords() {
        var correct = 0
        var wrong = 0
        var transitions = 0
        for seed in 1...20 {
            let output = SyntheticSinging().make(pages: SampleHymn.pages, seed: UInt64(seed))
            let report = LyricFollowEvaluation.run(pages: SampleHymn.pages, heard: output.heard, truth: output.truth)
            correct += report.hint.correct
            wrong += report.hint.wrong
            transitions += report.transitions
        }
        let rate = Double(correct) / Double(transitions)
        #expect(rate >= 0.8, "đúng \(correct)/\(transitions)")
        #expect(Double(wrong) / Double(transitions) <= 0.05, "sai \(wrong)/\(transitions)")
    }

    /// Đưa lời của trang `index` vào bộ dò, mỗi từ cách nhau 0,5 giây từ `start`. Trả các sự kiện.
    static func sing(
        _ follower: inout LyricFollower, page index: Int, from start: TimeInterval, words count: Int? = nil
    ) -> [LyricFollower.Event] {
        let words = SampleHymn.lines[index].flatMap { $0.split(separator: " ").map(String.init) }
        let segment = UUID()
        var events: [LyricFollower.Event] = []
        let used = words.prefix(count ?? words.count)
        for position in used.indices {
            let text = used[...position].joined(separator: " ")
            events += follower.heard(text, segmentID: segment, at: start + Double(position) * 0.5)
        }
        return events
    }

    @Test("Người trực bấm tay: 4 giây sau đó không có sự kiện")
    func manualHold() {
        var follower = LyricFollower(pages: SampleHymn.pages, autoAdvance: true)
        follower.setCurrent(index: 0, manual: true, at: 0)
        // Hát nhanh cả trang trong chưa tới 4 giây.
        let words = SampleHymn.lines[0].flatMap { $0.split(separator: " ").map(String.init) }
        var events: [LyricFollower.Event] = []
        for position in words.indices {
            let text = words[...position].joined(separator: " ")
            events += follower.heard(text, segmentID: fixedSegment, at: Double(position) * 0.2)
        }
        #expect(events.isEmpty)
        #expect(follower.stats.blockedByManual > 0)
        // Hết 4 giây: được phát.
        #expect(follower.tick(now: 4.1).contains(.hint(index: 1, confidence: 0.7)) || follower.stats.hints == 1)
    }

    let fixedSegment = UUID(hashing: "segment:fixed")

    @Test("Chưa đủ minDwell: không nhảy liền trong 2 giây")
    func minDwell() {
        var follower = LyricFollower(pages: SampleHymn.pages, autoAdvance: true)
        follower.setCurrent(index: 0, manual: false, at: 0)
        let words = SampleHymn.lines[0].flatMap { $0.split(separator: " ").map(String.init) }
        var events: [LyricFollower.Event] = []
        for position in words.indices {
            events += follower.heard(
                words[...position].joined(separator: " "), segmentID: fixedSegment, at: Double(position) * 0.1)
        }
        #expect(events.isEmpty)
        #expect(follower.stats.blockedByDwell > 0)
        let later = follower.tick(now: 2.1)
        #expect(later.contains { if case .hint(1, _) = $0 { return true } else { return false } })
    }

    @Test("200 lần chạy ngẫu nhiên: không bao giờ trỏ lùi hay xa hơn trang kế")
    func neverBackOrSkip() {
        var random = SplitMix64(seed: 99)
        for run in 0..<200 {
            var follower = LyricFollower(pages: SampleHymn.pages, autoAdvance: true)
            var current = Int(random.next() % 8)
            follower.setCurrent(index: current, manual: false, at: 0)
            var time = 0.0
            for _ in 0..<60 {
                time += Double(random.next() % 1_000) / 1_000
                let page = Int(random.next() % 8)
                let words = SampleHymn.lines[page].flatMap { $0.split(separator: " ").map(String.init) }
                let start = Int(random.next() % UInt64(words.count))
                let text = words[start...].prefix(Int(random.next() % 6) + 1).joined(separator: " ")
                for event in follower.heard(text, segmentID: UUID(), at: time) {
                    switch event {
                    case .hint(let index, _), .advance(let index, _):
                        #expect(index == current + 1, "lần \(run)")
                    case .lost:
                        break
                    }
                }
                if random.next() % 5 == 0 {
                    current = Int(random.next() % 8)
                    follower.setCurrent(index: current, manual: random.next() % 2 == 0, at: time)
                }
            }
        }
    }

    @Test("Điệp khúc sau trang có dòng đầu trùng: không phát sớm khi mới nghe dòng đầu")
    func repeatedOpening() {
        let first = ["Hãy cất tiếng hát vang lừng muôn nơi", "Ngày xuân hoa nở khắp đồi mênh mông"]
        let chorus = ["Hãy cất tiếng hát vang lừng muôn nơi", "Tình yêu thương lớn lao tràn khắp đất"]
        let pages = [
            LyricFollower.Page(slideID: UUID(hashing: "r:1"), lines: first),
            LyricFollower.Page(slideID: UUID(hashing: "r:2"), lines: chorus),
            LyricFollower.Page(slideID: UUID(hashing: "r:3"), lines: ["Đêm khuya sao sáng lấp lánh trên cao"]),
        ]
        var follower = LyricFollower(pages: pages, autoAdvance: true)
        follower.setCurrent(index: 0, manual: false, at: 0)
        let events = follower.heard("Hãy cất tiếng hát vang lừng muôn nơi", segmentID: fixedSegment, at: 3)
        #expect(events.isEmpty)
        #expect(follower.tick(now: 4).isEmpty)
    }

    @Test("Trang toàn từ dừng hoặc một từ lặp: bộ dò im")
    func silentPages() {
        let pages = [
            LyricFollower.Page(slideID: UUID(hashing: "s:1"), lines: ["Ha-lê-lu-gia Ha-lê-lu-gia Ha-lê-lu-gia"]),
            LyricFollower.Page(slideID: UUID(hashing: "s:2"), lines: ["và là của có không những các một"]),
            LyricFollower.Page(slideID: UUID(hashing: "s:3"), lines: ["Ha-lê-lu-gia"]),
        ]
        var follower = LyricFollower(pages: pages, autoAdvance: true)
        follower.setCurrent(index: 0, manual: false, at: 0)
        var events = follower.heard("Ha-lê-lu-gia Ha-lê-lu-gia và là của có", segmentID: fixedSegment, at: 5)
        for second in 6...40 {
            events += follower.tick(now: Double(second))
        }
        #expect(events.isEmpty)
    }

    @Test("Bản nháp dài dần của cùng một đoạn: không đếm trùng từ")
    func growingDraft() {
        var follower = LyricFollower(pages: SampleHymn.pages, autoAdvance: true)
        follower.setCurrent(index: 0, manual: false, at: 0)
        // Nghe đi nghe lại hai từ đầu của trang kế trong cùng một đoạn: chỉ hai từ, dưới ngưỡng đầu trang (cần 3 từ
        // phân biệt cho chắc, 2 từ chỉ đủ gợi ý khi không trùng phần đầu trang hiện tại).
        for repeatCount in 0..<10 {
            _ = follower.heard("Bước chân", segmentID: fixedSegment, at: 3 + Double(repeatCount) * 0.1)
        }
        #expect(follower.stats.advances == 0)
    }

    @Test("Hát liền một mạch, bản nháp vượt 400 ký tự: vẫn sang đủ trang, không mất dấu (K6)")
    func longDraftKeepsFollowing() {
        var follower = LyricFollower(pages: SampleHymn.pages, autoAdvance: true)
        follower.setCurrent(index: 0, manual: false, at: 0)
        let segment = UUID()
        var draft = ""
        var time = 1.0
        for page in SampleHymn.lines {
            for line in page {
                for word in line.split(separator: " ") {
                    draft += (draft.isEmpty ? "" : " ") + word
                    time += 0.5
                    for event in follower.heard(draft, segmentID: segment, at: time) {
                        if case .advance(let index, _) = event {
                            follower.setCurrent(index: index, manual: false, at: time)
                        }
                    }
                }
            }
        }
        #expect(draft.count > LyricFollower.maxHeardCharacters)
        #expect(follower.current == SampleHymn.lines.count - 1, "\(follower.stats)")
    }

    @Test("Tắt tự chuyển: không bao giờ có advance")
    func noAdvanceWhenOff() {
        let output = Self.perfect.make(pages: SampleHymn.pages, seed: 3)
        let report = LyricFollowEvaluation.run(
            pages: SampleHymn.pages, heard: output.heard, truth: output.truth, autoAdvance: false)
        #expect(report.advance.proposals == 0 && report.stats.advances == 0)
        #expect(report.hint.correct > 0)
    }

    @Test("Trang cuối: không sự kiện; 20 giây không khớp: một lost")
    func lastPageAndLost() {
        var follower = LyricFollower(pages: SampleHymn.pages, autoAdvance: true)
        follower.setCurrent(index: 7, manual: false, at: 0)
        var events = Self.sing(&follower, page: 7, from: 1)
        #expect(events.isEmpty)

        follower.setCurrent(index: 1, manual: false, at: 100)
        events = []
        for second in 101...150 {
            events += follower.tick(now: Double(second))
        }
        #expect(events == [.lost])
        #expect(follower.stats.lost == 1)
    }

    @Test("Đầu vào xấu: chữ rỗng, 100 000 ký tự, toàn ký hiệu, bài 0 trang, giờ không phải số: không sập")
    func badInput() {
        var empty = LyricFollower(pages: [], autoAdvance: true)
        empty.setCurrent(index: 5, manual: true, at: 0)
        #expect(empty.heard("Bước chân qua đồi", segmentID: UUID(), at: 1).isEmpty)
        #expect(empty.tick(now: 30).isEmpty)

        var follower = LyricFollower(pages: SampleHymn.pages, autoAdvance: true)
        follower.setCurrent(index: 0, manual: false, at: 0)
        _ = follower.heard("", segmentID: UUID(), at: 1)
        _ = follower.heard(String(repeating: "Bước chân qua đồi xanh ", count: 5_000), segmentID: UUID(), at: 2)
        _ = follower.heard("!!! ??? ... ---", segmentID: UUID(), at: 3)
        _ = follower.heard("Bước", segmentID: UUID(), at: .nan)
        _ = follower.tick(now: .infinity)
        var limits = LyricFollower.Limits()
        limits.minDwell = .nan
        limits.tailWords = -4
        let clamped = LyricFollower(pages: SampleHymn.pages, limits: limits, autoAdvance: false).limits
        #expect(clamped.minDwell == 2 && clamped.tailWords == 1)
        let huge = (0..<1_000).map { LyricFollower.Page(slideID: UUID(), lines: ["Trang \($0) bài rất dài"]) }
        var big = LyricFollower(pages: huge, autoAdvance: true)
        big.setCurrent(index: 10_000, manual: false, at: 0)
        #expect(big.current == LyricFollower.maxPages - 1)
    }

    @Test("Chấm điểm: đúng, sớm, trễ, sai, sót")
    func scoring() {
        let truth = [
            LyricFollowEvaluation.Transition(index: 1, at: 10), LyricFollowEvaluation.Transition(index: 2, at: 30),
            LyricFollowEvaluation.Transition(index: 3, at: 50),
        ]
        let proposals: [(index: Int, at: TimeInterval)] = [(1, 9), (2, 26), (2, 32), (3, 70)]
        let counts = LyricFollowEvaluation.score(proposals, truth: truth)
        #expect(counts.correct == 1 && counts.early == 1 && counts.late == 1 && counts.wrong == 1)
        #expect(counts.missed == 2)
    }
}

@Suite("TA.7: hiệu năng bộ dò (chỉ cảnh báo)")
struct LyricFollowerPerformanceTests {
    @Test("heard dưới 200 micro giây với bài 100 trang (bản debug nới 20 lần)")
    func heardSpeed() {
        let pages = (0..<100).map { index in
            LyricFollower.Page(
                slideID: UUID(), lines: SampleHymn.lines[index % 8].map { $0 + " trang \(index) số \(index * 7)" })
        }
        var follower = LyricFollower(pages: pages, autoAdvance: true)
        follower.setCurrent(index: 40, manual: false, at: 0)
        let words = pages[41].lines.joined(separator: " ").split(separator: " ").map(String.init)
        let clock = ContinuousClock()
        let rounds = 2_000
        let elapsed = clock.measure {
            for round in 0..<rounds {
                let text = words.prefix(round % words.count + 1).joined(separator: " ")
                _ = follower.heard(text, segmentID: UUID(), at: 10 + Double(round) * 0.01)
            }
        }
        let perCall =
            Double(elapsed.components.attoseconds) / 1e12 / Double(rounds)
            + Double(elapsed.components.seconds) * 1e6 / Double(rounds)
        #if DEBUG
            let budget = 200.0 * 20
        #else
            let budget = 200.0
        #endif
        if perCall > budget {
            Issue.record("heard \(perCall) µs, trần \(budget) µs")
        }
    }
}
