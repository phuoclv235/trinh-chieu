import CoreModel
import Foundation
import Testing

@testable import LiveCaption

/// Một đoạn của kịch bản, tới bộ chốt sớm lúc `at` (giây).
struct DraftEvent {
    var segment: TranscriptSegment
    var at: TimeInterval
}

/// Kết quả chạy một kịch bản qua ``DraftStabilizer``.
struct DraftOutcome {
    var outputs: [(output: DraftStabilizer.Output, at: TimeInterval)]

    var commits: [TranscriptSegment] {
        outputs.compactMap { item -> TranscriptSegment? in
            guard case .commit(let segment) = item.output else { return nil }
            return segment
        }
    }

    var revises: Int {
        outputs.filter { item in
            guard case .revise = item.output else { return false }
            return true
        }.count
    }

    /// Các từ của lời `utterance` ghép từ mọi cụm của nó, sau khi áp các lần sửa.
    func words(of utterance: UUID) -> [String] {
        var texts: [UUID: String] = [:]
        var counts: [UUID: Int] = [:]
        for (output, _) in outputs {
            switch output {
            case .commit(let segment):
                if counts[segment.id] == nil { counts[segment.id] = TextWords.pieces(segment.text).count }
                texts[segment.id] = segment.text
            case .revise(let id, let text):
                texts[id] = text
            }
        }
        if let whole = texts[utterance] { return TextWords.pieces(whole) }
        var result: [String] = []
        var first = 0
        while true {
            let id = DraftStabilizer.chunkID(utterance: utterance, firstWord: first)
            guard let text = texts[id], let count = counts[id], count > 0 else { break }
            result += TextWords.pieces(text)
            first += count
        }
        return result
    }

    /// Trễ của từng từ: từ lúc vị trí từ đó xuất hiện lần đầu trong bản nháp tới lúc cụm chứa nó được chốt.
    func latencies(_ events: [DraftEvent]) -> [TimeInterval] {
        var firstSeen: [UUID: [TimeInterval]] = [:]
        var order: [UUID] = []
        for event in events.sorted(by: { $0.at < $1.at }) where !event.segment.isFinal {
            if firstSeen[event.segment.id] == nil { order.append(event.segment.id) }
            var seen = firstSeen[event.segment.id] ?? []
            while seen.count < TextWords.pieces(event.segment.text).count { seen.append(event.at) }
            firstSeen[event.segment.id] = seen
        }
        var committed: [UUID: Int] = [:]
        var result: [TimeInterval] = []
        for (output, at) in outputs {
            guard case .commit(let segment) = output else { continue }
            // Cụm tự chốt có mã tất định theo lời và vị trí; đoạn cho qua nguyên vẹn giữ mã lời.
            let owner =
                order.first { DraftStabilizer.chunkID(utterance: $0, firstWord: committed[$0] ?? 0) == segment.id }
                ?? segment.id
            let start = committed[owner] ?? 0
            let count = TextWords.pieces(segment.text).count
            let seen = firstSeen[owner] ?? []
            for index in start..<(start + count) {
                result.append(at - (index < seen.count ? seen[index] : at))
            }
            committed[owner] = start + count
        }
        return result
    }
}

/// Chạy `events` qua bộ chốt sớm: đoạn tới đúng lúc của nó, `flush` mỗi 100 ms, tới `extra` giây sau đoạn cuối.
func runDrafts(
    _ events: [DraftEvent], limits: DraftStabilizer.Limits = .init(), extra: TimeInterval = 5
) -> DraftOutcome {
    var stabilizer = DraftStabilizer(limits: limits)
    let sorted = events.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }
        .map { $0.element }
    var outputs: [(DraftStabilizer.Output, TimeInterval)] = []
    var next = 0
    let stop = (sorted.last?.at ?? 0) + extra
    var tick = 0
    while Double(tick) / 10 <= stop {
        let now = Double(tick) / 10
        while next < sorted.count, sorted[next].at <= now {
            let event = sorted[next]
            outputs += stabilizer.ingest(event.segment, now: event.at).map { ($0, event.at) }
            next += 1
        }
        outputs += stabilizer.flush(now: now).map { ($0, now) }
        tick += 1
    }
    return DraftOutcome(outputs: outputs)
}

/// Khoá so khớp của các từ (bỏ hoa thường, dấu câu, dấu thanh).
func draftKeys(_ words: [String]) -> [String] {
    words.map(TextWords.key)
}

/// Kịch bản bản nháp kiểu Gemini Live (tự soạn theo số đo TP.0, không phải bản ghi dịch vụ thật).
///
/// Mỗi câu là một lời. Khoảng 4 âm tiết mỗi giây; từ hiện trong bản nháp sau 0,3 giây, lúc đầu chỉ nửa từ, đủ từ sau
/// 0,15 giây; bản nháp mỗi 0,1 giây khi chữ đổi; thỉnh thoảng một từ gần cuối đổi rồi đổi lại ở bản sau; bản nháp cuối
/// luôn đủ chữ. Đoạn chốt tới sau `finalDelay` giây. `misheard[câu][từ]`: chữ bộ nhận dạng nghe nhầm trong mọi bản
/// nháp; đoạn chốt có chữ đúng.
struct GeminiScript {
    var events: [DraftEvent] = []
    var finals: [UUID: [String]] = [:]
    var ids: [UUID] = []

    init(
        _ sentences: [String], language: CaptionLanguage = .vietnamese, seed: UInt64,
        finalDelay: ClosedRange<Double> = 10...15, misheard: [Int: [Int: String]] = [:], flicker: Bool = true
    ) {
        var random = SeededGenerator(state: seed)
        var time = 0.5
        for (number, sentence) in sentences.enumerated() {
            let id = UUID(hashing: "utterance:\(seed):\(number)")
            let words = TextWords.pieces(sentence)
            guard !words.isEmpty else { continue }
            ids.append(id)
            finals[id] = words
            var times: [TimeInterval] = []
            for _ in words {
                times.append(time)
                time += Double.random(in: 0.18...0.32, using: &random)
            }
            let end = time
            let start = times[0]
            var previous = ""
            var flickered = false
            var tick = Int((start * 10).rounded(.up))
            let draft = { (text: String, now: TimeInterval) in
                DraftEvent(
                    segment: TranscriptSegment(
                        id: id, language: language, text: text, isFinal: false, startTime: start, endTime: now),
                    at: now)
            }
            while Double(tick) / 10 <= end + 0.35 {
                let now = Double(tick) / 10
                var text: [String] = []
                for (index, word) in words.enumerated() where times[index] + 0.3 <= now + 1e-9 {
                    var shown = misheard[number]?[index] ?? word
                    if now - (times[index] + 0.3) < 0.15 - 1e-9, shown.count > 2 {
                        shown = String(shown.prefix(max(1, shown.count / 2)))
                    }
                    text.append(shown)
                }
                if flicker, !flickered, text.count > 3, Double.random(in: 0..<1, using: &random) < 0.04 {
                    let index = text.count - Int.random(in: 2...3, using: &random)
                    text[index] = text[index].lowercased() + "a"
                    flickered = true
                } else {
                    flickered = false
                }
                let joined = text.joined(separator: " ")
                if !text.isEmpty, joined != previous {
                    events.append(draft(joined, now))
                    previous = joined
                }
                tick += 1
            }
            let clean = words.indices.map { misheard[number]?[$0] ?? words[$0] }.joined(separator: " ")
            if previous != clean { events.append(draft(clean, Double(tick) / 10)) }
            let finalAt = end + Double.random(in: finalDelay, using: &random)
            events.append(
                DraftEvent(
                    segment: TranscriptSegment(
                        id: id, language: language, text: words.joined(separator: " "), isFinal: true,
                        startTime: start, endTime: end, confidence: 0.9),
                    at: finalAt))
            time += Double.random(in: 0.3...1.2, using: &random)
        }
    }
}

/// Đọc một tệp mẫu chữ trong Fixtures, mỗi dòng một câu.
func fixtureLines(_ name: String) throws -> [String] {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Fixtures"))
    return try String(contentsOf: url, encoding: .utf8)
        .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

func percentile(_ values: [Double], _ fraction: Double) -> Double {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return 0 }
    return sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * fraction).rounded()))]
}
