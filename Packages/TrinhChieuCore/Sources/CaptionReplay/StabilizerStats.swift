import Foundation
import LiveCaption
import Scripture

/// Thống kê của bộ chốt sớm khi phát lại (`--stats`, TP.3b): trễ từ lúc một từ xuất hiện lần đầu trong bản nháp tới
/// lúc cụm chứa nó được chốt, số cụm mỗi phút, số lần sửa, số địa chỉ Kinh Thánh bị lỡ so với chế độ TP.3a.
struct StabilizerStats {
    /// Lần đầu mỗi vị trí từ của mỗi lời xuất hiện.
    private var firstSeen: [UUID: [TimeInterval]] = [:]
    /// Số từ đã chốt của mỗi lời.
    private var committedWords: [UUID: Int] = [:]
    private var order: [UUID] = []
    private(set) var latencies: [TimeInterval] = []
    private(set) var commits = 0
    private(set) var revises = 0
    private(set) var chunks: [TranscriptSegment] = []

    mutating func observe(_ segment: TranscriptSegment, at seconds: TimeInterval) {
        if committedWords[segment.id] == nil {
            committedWords[segment.id] = 0
            order.append(segment.id)
        }
        var seen = firstSeen[segment.id] ?? []
        let count = segment.text.split(whereSeparator: \.isWhitespace).count
        while seen.count < count { seen.append(seconds) }
        firstSeen[segment.id] = seen
    }

    mutating func record(_ output: DraftStabilizer.Output, at seconds: TimeInterval) {
        switch output {
        case .revise:
            revises += 1
        case .commit(let segment):
            commits += 1
            chunks.append(segment)
            guard let owner = owner(of: segment) else { return }
            let words = segment.text.split(whereSeparator: \.isWhitespace).count
            let start = committedWords[owner] ?? 0
            let seen = firstSeen[owner] ?? []
            for index in start..<(start + words) {
                latencies.append(max(0, seconds - (index < seen.count ? seen[index] : seconds)))
            }
            committedWords[owner] = start + words
        }
    }

    /// Lời của một cụm: đoạn cho qua nguyên vẹn giữ mã lời; cụm tự chốt có mã tất định theo lời và vị trí.
    private func owner(of segment: TranscriptSegment) -> UUID? {
        if committedWords[segment.id] == 0 { return segment.id }
        return order.suffix(64).last { utterance in
            DraftStabilizer.chunkID(utterance: utterance, firstWord: committedWords[utterance] ?? 0) == segment.id
        }
    }

    func report(finals: [TranscriptSegment], duration: TimeInterval) -> [String] {
        let sorted = latencies.sorted()
        func percentile(_ fraction: Double) -> String {
            guard !sorted.isEmpty else { return "-" }
            let index = min(sorted.count - 1, Int((Double(sorted.count - 1) * fraction).rounded()))
            return String(format: "%.2f s", sorted[index])
        }
        let perMinute = Double(commits) / max(duration, 1) * 60
        let reviseRate = commits > 0 ? Double(revises) / Double(commits) * 100 : 0
        let missed = missedReferences(finals: finals)
        return [
            "--- Chốt sớm (TP.3b) ---",
            "Cụm đã chốt         \(commits)",
            String(format: "Cụm mỗi phút        %.1f", perMinute),
            String(format: "Lần sửa             %d (%.1f%%)", revises, reviseRate),
            "Trễ chốt trung vị   \(percentile(0.5))",
            "Trễ chốt p95        \(percentile(0.95))",
            "Địa chỉ bị lỡ       \(missed.missed) / \(missed.total) (so với TP.3a)",
        ]
    }

    /// Địa chỉ Kinh Thánh nhận được khi gom đoạn chốt thành câu (TP.3a) mà không nhận được trên các cụm chốt sớm (mỗi
    /// cụm nối đuôi ``DraftStabilizer/referenceContextWords`` từ của cụm trước).
    private func missedReferences(finals: [TranscriptSegment]) -> (missed: Int, total: Int) {
        let detector = SpokenReferenceDetector()
        var assembler = SentenceAssembler()
        var units: [SourceUnit] = []
        for segment in finals.sorted(by: { $0.endTime < $1.endTime }) {
            units += assembler.flush(at: segment.startTime)
            units += assembler.add(segment)
        }
        units += assembler.flush(at: .greatestFiniteMagnitude)
        var expected: [String: Int] = [:]
        for unit in units {
            for found in detector.detect(in: unit.text, language: unit.language) {
                expected[found.reference.canonical, default: 0] += 1
            }
        }
        var actual: [String: Int] = [:]
        var context: [String] = []
        for chunk in chunks {
            let prefix = context.joined(separator: " ")
            let text = prefix.isEmpty ? chunk.text : prefix + " " + chunk.text
            let boundary = prefix.utf8.count
            for found in detector.detect(in: text, language: chunk.language)
            where text.utf8.distance(from: text.startIndex, to: found.range.upperBound) > boundary {
                actual[found.reference.canonical, default: 0] += 1
            }
            let words = chunk.text.split(whereSeparator: \.isWhitespace).map(String.init)
            context = Array((context + words).suffix(DraftStabilizer.referenceContextWords))
        }
        let total = expected.values.reduce(0, +)
        let missed = expected.reduce(0) { $0 + max(0, $1.value - (actual[$1.key] ?? 0)) }
        return (missed, total)
    }
}
