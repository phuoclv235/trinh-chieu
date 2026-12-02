import CoreModel
import Foundation

/// Tự chốt sớm phần đã ổn định của bản nháp nhận dạng, cắt ở ranh giới cụm (đặc tả TP.3b mục 3.1).
///
/// Đứng giữa bộ nhận dạng và ``SentenceAssembler``. Vào: mọi ``TranscriptSegment`` (nháp và chốt) của bộ nhận dạng.
/// Ra: các đoạn `isFinal == true` do chính nó chốt (``Output/commit(_:)``), cộng sự kiện sửa
/// (``Output/revise(id:text:)``) khi đoạn chốt thật của bộ nhận dạng khác nhiều so với cụm đã chốt.
///
/// Giả định về bộ nhận dạng: mọi bản nháp của một lời mang cùng `id`, và chữ của bản nháp là **toàn bộ** lời tính
/// từ đầu tới lúc đó (bộ chuyển đổi nhận dạng tự cộng dồn nếu dịch vụ gửi từng mẩu). Đoạn chốt thật mang cùng `id`.
///
/// Quy tắc theo thứ tự:
/// 1. Mỗi lời giữ: số từ đã chốt, các cụm đã chốt còn trong `reviseWindow`, và phần đuôi chưa chốt kèm mốc thời gian
///    mỗi từ lần cuối đổi. Bản nháp mới được ghép với phần đã chốt theo vài từ chốt gần nhất (bộ nhận dạng có đổi
///    hay bớt từ cũ thì phần đuôi vẫn đúng chỗ).
/// 2. **Phần ổn định** là đoạn đầu dài nhất của phần đuôi mà mọi từ không đổi trong `stableFor`.
/// 3. Chốt phần ổn định khi: một từ kết thúc bằng dấu kết câu; hoặc đủ `minWords` và tới dấu phẩy, chấm phẩy, hai
///    chấm; hoặc đạt `maxWords` (cắt ở ranh giới cụm gần nhất phía trước); hoặc từ đầu đã chờ quá `maxHold` và phần
///    ổn định đủ `minWords`. Không bao giờ cắt giữa một mục bảng thuật ngữ hay một địa chỉ Kinh Thánh mà
///    ``SpokenReferenceDetector`` nhận ra.
/// 4. Lặng `silence` (không có bản nháp mới của lời đó): chốt toàn bộ phần đuôi.
/// 5. Đoạn chốt thật tới: so với các cụm đã tự chốt (căn theo khoảng cách sửa từ). Phần chưa chốt thì chốt nốt. Cụm
///    đã chốt khác quá `reviseThreshold` (so theo từ, bỏ qua hoa thường và dấu câu) và còn trong `reviseWindow`:
///    phát ``Output/revise(id:text:)``. Khác ít: bỏ qua, giữ bản đã hiện.
/// 6. Bất biến: nối các từ của mọi `commit` (sau khi áp `revise`) không lặp và không sót từ nào so với chữ chốt cuối
///    cùng của bộ nhận dạng, trừ sai khác dưới ngưỡng ở quy tắc 5.
/// 7. Đoạn chốt thật tới khi lời chưa có cụm nào được tự chốt: cho qua nguyên vẹn (cùng `id`), không thêm trễ.
///
/// Mốc `now` cùng thang giây với `startTime`, `endTime` của đoạn (giây tính từ đầu phiên). Thời gian lùi được coi như
/// đứng yên. Bộ nhớ có trần: tối đa ``maxUtterances`` lời, mỗi lời giữ tối đa ``maxTailWords`` từ chưa chốt.
public struct DraftStabilizer: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        /// Phần đầu không đổi qua các bản nháp trong ngần này thì coi là ổn định.
        public var stableFor: TimeInterval = 0.7
        /// Không chốt cụm ngắn hơn, trừ khi có dấu kết câu hoặc lặng.
        public var minWords = 4
        /// Phần ổn định dài tới đây thì chốt dù chưa có dấu.
        public var maxWords = 14
        /// Chữ chờ quá lâu thì chốt phần ổn định hiện có. Đặc tả ghi 2,5 giây; mô phỏng kiểu Gemini (3 đến 4 từ mỗi
        /// giây) cho trung vị trễ chốt 1,6 giây, trượt mục tiêu 1,5 giây, nên hạ còn 2 giây (trung vị 1,4 giây).
        public var maxHold: TimeInterval = 2
        /// Không có bản nháp mới trong ngần này: chốt hết phần còn lại.
        public var silence: TimeInterval = 0.6
        /// Tỉ lệ từ khác đi để phát sự kiện sửa.
        public var reviseThreshold = 0.25
        /// Chỉ sửa cụm đã chốt trong khoảng này.
        public var reviseWindow: TimeInterval = 8

        public init(
            stableFor: TimeInterval = 0.7, minWords: Int = 4, maxWords: Int = 14, maxHold: TimeInterval = 2,
            silence: TimeInterval = 0.6, reviseThreshold: Double = 0.25, reviseWindow: TimeInterval = 8
        ) {
            self.stableFor = stableFor
            self.minWords = minWords
            self.maxWords = maxWords
            self.maxHold = maxHold
            self.silence = silence
            self.reviseThreshold = reviseThreshold
            self.reviseWindow = reviseWindow
        }
    }

    public enum Output: Sendable, Hashable {
        /// `isFinal == true`, id mới tất định (trừ đoạn cho qua nguyên vẹn ở quy tắc 7).
        case commit(TranscriptSegment)
        /// Cụm đã chốt nay khác nhiều; `text` có thể rỗng khi bộ nhận dạng bỏ hết các từ của cụm.
        case revise(id: UUID, text: String)
    }

    /// Số đo cho `caption-replay --stats` và test.
    public struct Stats: Sendable, Hashable {
        /// Từ lúc mỗi từ xuất hiện lần đầu trong bản nháp tới lúc cụm chứa nó được chốt; giữ ``maxDelays`` số gần nhất.
        public var commitDelays: [TimeInterval] = []
        /// Số cụm tự chốt (kể cả phần chốt nốt khi đoạn chốt thật tới).
        public var commits = 0
        /// Số đoạn chốt thật cho qua nguyên vẹn (quy tắc 7).
        public var passedThrough = 0
        public var revisions = 0

        public static let maxDelays = 5_000

        public init() {}
    }

    public private(set) var limits: Limits
    public private(set) var stats = Stats()
    private let detector: SpokenReferenceDetector
    private let splitter: CaptionLineSplitter
    private var utterances: [UUID: Utterance] = [:]
    /// Mốc lớn nhất đã thấy: thời gian lùi coi như đứng yên.
    private var clock: TimeInterval = -.infinity

    /// Số lời giữ trạng thái tối đa; quá thì bỏ lời lâu không có tin mới nhất.
    public static let maxUtterances = 64
    /// Phần đuôi chưa chốt dài quá thì chốt bớt phần đầu dù chưa ổn định (bộ nhớ có trần).
    public static let maxTailWords = 256
    /// Số khoá từ đã chốt gần nhất giữ lại để ghép bản nháp sau.
    static let recentKeyLimit = 64
    /// Ghép bản nháp với phần đã chốt: xét lệch tối đa ngần này từ, so tối đa ngần này từ.
    static let anchorRadius = 8
    /// Căn đoạn chốt thật theo khoảng cách sửa từ chỉ khi bảng tính không quá ngần này ô.
    static let maxAlignmentCells = 250_000
    /// Lời đã xong (đã có đoạn chốt thật) giữ dấu ngần này giây để bỏ qua bản nháp tới muộn cùng `id`.
    static let finishedRetention: TimeInterval = 120

    public init(
        limits: Limits = .init(), glossary: Glossary = .standard, detector: SpokenReferenceDetector = .init()
    ) {
        self.limits = limits
        self.detector = detector
        self.splitter = CaptionLineSplitter(budget: 0, glossary: glossary)
    }

    /// Đổi giới hạn; áp từ lần gọi sau.
    public mutating func update(_ limits: Limits) {
        self.limits = limits
    }

    /// Bỏ mọi lời đang theo dõi (đặt lại phiên). Số đo giữ nguyên.
    public mutating func reset() {
        utterances.removeAll()
    }

    /// Số lời đang giữ trạng thái (cho test).
    var trackedUtterances: Int { utterances.count }

    /// Còn lời có phần chưa chốt.
    public var hasPendingWords: Bool { utterances.values.contains { !$0.tail.isEmpty } }

    /// Đưa một đoạn (nháp hoặc chốt) của bộ nhận dạng vào.
    public mutating func ingest(_ segment: TranscriptSegment, now: TimeInterval) -> [Output] {
        let now = advanceClock(now)
        if let existing = utterances[segment.id], existing.finished {
            return []
        }
        var outputs: [Output]
        if segment.isFinal {
            if var utterance = utterances[segment.id], utterance.committedCount > 0 {
                outputs = finalize(&utterance, with: segment, now: now)
                utterances[segment.id] = utterance
            } else {
                // Quy tắc 7: chưa có gì tự chốt, cho qua nguyên vẹn.
                if let waiting = utterances[segment.id] {
                    recordDelays(waiting.tail, now: now)
                }
                var done = Utterance(id: segment.id, segment: segment, now: now)
                done.finished = true
                utterances[segment.id] = done
                stats.passedThrough += 1
                outputs = TextWords.pieces(segment.text).isEmpty ? [] : [.commit(segment)]
            }
        } else {
            var utterance = utterances[segment.id] ?? Utterance(id: segment.id, segment: segment, now: now)
            absorb(segment, into: &utterance, now: now)
            outputs = evaluate(&utterance, now: now)
            utterances[segment.id] = utterance
        }
        evict(now: now)
        return outputs
    }

    /// Gọi theo nhịp 100 ms: chốt phần đã ổn định theo thời gian, chốt hết lời đã lặng.
    public mutating func flush(now: TimeInterval) -> [Output] {
        let now = advanceClock(now)
        var outputs: [Output] = []
        let ordered = utterances.values.filter { !$0.finished && !$0.tail.isEmpty }
            .sorted { ($0.startTime, $0.id.uuidString) < ($1.startTime, $1.id.uuidString) }
        for item in ordered {
            guard var utterance = utterances[item.id] else { continue }
            if now - utterance.lastUpdate >= limits.silence {
                outputs.append(commit(&utterance, count: utterance.tail.count, now: now))
            } else {
                outputs += evaluate(&utterance, now: now)
            }
            utterances[item.id] = utterance
        }
        evict(now: now)
        return outputs
    }

    // MARK: - Trạng thái một lời

    struct TailWord: Sendable {
        var text: String
        var key: String
        /// Lần cuối từ ở vị trí này đổi.
        var changedAt: TimeInterval
        /// Lần đầu vị trí này có từ.
        var firstSeen: TimeInterval
        /// Ước lượng lúc nói xong từ (thang giây của đoạn).
        var endTime: TimeInterval
    }

    struct Chunk: Sendable {
        var id: UUID
        var keys: [String]
        var committedAt: TimeInterval
    }

    struct Utterance: Sendable {
        var id: UUID
        var language: CaptionLanguage
        var confidence: Double?
        var startTime: TimeInterval
        var lastUpdate: TimeInterval
        var committedCount = 0
        var recentKeys: [String] = []
        var chunks: [Chunk] = []
        var tail: [TailWord] = []
        var nextChunk = 0
        var committedEnd: TimeInterval
        var finished = false

        init(id: UUID, segment: TranscriptSegment, now: TimeInterval) {
            self.id = id
            self.language = segment.language
            self.confidence = segment.confidence
            self.startTime = segment.startTime
            self.lastUpdate = now
            self.committedEnd = segment.startTime
        }
    }

    // MARK: - Bản nháp

    private mutating func absorb(_ segment: TranscriptSegment, into utterance: inout Utterance, now: TimeInterval) {
        let pieces = TextWords.pieces(segment.text)
        // Chỉ cần khoá từ quanh chỗ hết phần đã chốt trở đi: bản nháp dài không phải gộp dấu lại từ đầu mỗi lần.
        let skip = min(pieces.count, max(0, utterance.committedCount - 2 * Self.anchorRadius))
        let keys = pieces.indices.map { $0 < skip ? "" : TextWords.key(pieces[$0]) }
        let start = Self.anchor(keys, committed: utterance.committedCount, recent: utterance.recentKeys)
        let old = utterance.tail
        var tail: [TailWord] = []
        tail.reserveCapacity(max(0, pieces.count - start))
        let duration = max(0, segment.endTime - segment.startTime)
        let count = Double(max(1, pieces.count))
        for index in start..<pieces.count {
            let offset = index - start
            let estimate = segment.startTime + duration * Double(index + 1) / count
            if offset < old.count, old[offset].key == keys[index] {
                var word = old[offset]
                word.text = pieces[index]
                word.endTime = estimate
                tail.append(word)
            } else {
                let firstSeen = offset < old.count ? old[offset].firstSeen : now
                tail.append(
                    TailWord(
                        text: pieces[index], key: keys[index], changedAt: now, firstSeen: firstSeen, endTime: estimate))
            }
        }
        utterance.tail = tail
        utterance.lastUpdate = now
        utterance.language = segment.language
        utterance.confidence = segment.confidence
    }

    /// Vị trí trong bản mới (khoá `keys`) ứng với chỗ hết phần đã chốt: so vài khoá chốt gần nhất quanh vị trí
    /// `committed`, lấy chỗ khớp nhiều nhất, hoà thì gần `committed` nhất. Không khớp gì: `committed`.
    static func anchor(_ keys: [String], committed: Int, recent: some Collection<String>) -> Int {
        guard committed > 0 else { return 0 }
        let recent = Array(recent)
        let lower = max(0, committed - anchorRadius)
        let upper = min(keys.count, committed + anchorRadius)
        guard lower <= upper else { return keys.count }
        var best = (score: 0, distance: Int.max, position: min(committed, keys.count))
        for position in lower...upper {
            var score = 0
            for back in 0..<min(anchorRadius, recent.count, position)
            where recent[recent.count - 1 - back] == keys[position - 1 - back] {
                score += 1
            }
            let distance = abs(position - committed)
            if score > best.score || (score == best.score && score > 0 && distance < best.distance) {
                best = (score, distance, position)
            }
        }
        return best.position
    }

    // MARK: - Chốt

    /// Chốt lần lượt các cụm đủ điều kiện theo quy tắc 2, 3.
    private mutating func evaluate(_ utterance: inout Utterance, now: TimeInterval) -> [Output] {
        var outputs: [Output] = []
        if utterance.tail.count > Self.maxTailWords {
            outputs.append(commit(&utterance, count: utterance.tail.count - Self.maxTailWords, now: now))
        }
        while !utterance.tail.isEmpty {
            let stable = utterance.tail.prefix { now - $0.changedAt >= limits.stableFor }.count
            guard stable > 0, let count = cutLength(utterance, stable: stable, now: now) else { break }
            outputs.append(commit(&utterance, count: count, now: now))
        }
        return outputs
    }

    /// Số từ đầu phần đuôi nên chốt bây giờ, hoặc `nil`.
    private func cutLength(_ utterance: Utterance, stable: Int, now: TimeInterval) -> Int? {
        let tail = utterance.tail
        var blocked: Set<Int>?
        func allowed(_ position: Int) -> Bool {
            if position >= tail.count { return true }
            let set = blocked ?? blockedBreaks(tail, language: utterance.language)
            blocked = set
            return !set.contains(position)
        }

        // Dấu kết câu.
        for index in 0..<stable where isSentenceEnd(tail, at: index) && allowed(index + 1) {
            return index + 1
        }
        // Dấu phẩy, chấm phẩy, hai chấm khi đủ dài.
        if stable >= limits.minWords {
            for index in (max(1, limits.minWords) - 1)..<stable {
                guard let mark = SentenceAssembler.stripClosing(tail[index].text).last,
                    SentenceAssembler.softTerminators.contains(mark), allowed(index + 1)
                else { continue }
                return index + 1
            }
        }
        // Đủ `maxWords`: cắt ở ranh giới cụm gần nhất phía trước.
        let maxWords = max(1, limits.maxWords)
        if stable >= maxWords {
            return phraseCut(tail, upTo: maxWords, floor: max(1, maxWords / 2), language: utterance.language)
                ?? (1...stable).first(where: allowed)
        }
        // Chờ quá lâu.
        if now - tail[0].firstSeen >= limits.maxHold, stable >= max(1, limits.minWords) {
            let floor = max(1, limits.minWords)
            if stable == tail.count || allowed(stable) {
                // Ưu tiên ranh giới cụm khi phần ổn định chưa phải hết phần đuôi.
                if stable < tail.count,
                    let phrase = phraseCut(tail, upTo: stable, floor: floor, language: utterance.language)
                {
                    return phrase
                }
                return stable
            }
            return (floor...stable).last(where: allowed)
        }
        return nil
    }

    /// Chỗ ngắt có thưởng (sau dấu câu, trước từ nối) xa nhất trong `floor...upTo`; không có thì chỗ ngắt được phép xa
    /// nhất trong `1...upTo`.
    private func phraseCut(_ tail: [TailWord], upTo limit: Int, floor: Int, language: CaptionLanguage) -> Int? {
        let words = TextWords.split(tail.map(\.text).joined(separator: " "))
        let blocked = blockedBreaks(tail, language: language)
        let allowed = (1...max(1, min(limit, words.count))).filter { $0 >= words.count || !blocked.contains($0) }
        let bonusLanguage: CaptionLanguage = language == .english ? .english : .vietnamese
        if let phrase = allowed.last(where: {
            $0 >= floor && $0 < words.count && splitter.bonus(before: $0, words: words, language: bonusLanguage) > 0
        }) {
            return phrase
        }
        return allowed.last
    }

    /// Các vị trí không được cắt (giữa mục bảng thuật ngữ nhiều từ, giữa địa chỉ Kinh Thánh).
    private func blockedBreaks(_ tail: [TailWord], language: CaptionLanguage) -> Set<Int> {
        guard tail.count > 1 else { return [] }
        let text = tail.map(\.text).joined(separator: " ")
        let words = TextWords.split(text)
        let languages: [CaptionLanguage] =
            language == .vietnamese || language == .english ? [language] : [.vietnamese, .english]
        var blocked = Set<Int>()
        for candidate in languages {
            let allowed = Set(splitter.allowedBreaks(in: words, language: candidate))
            for position in 1..<words.count where !allowed.contains(position) {
                blocked.insert(position)
            }
            for reference in detector.detect(in: text, language: candidate) {
                for position in 1..<words.count
                where words[position - 1].range.upperBound > reference.range.lowerBound
                    && words[position].range.lowerBound < reference.range.upperBound
                {
                    blocked.insert(position)
                }
            }
        }
        return blocked
    }

    /// Từ thứ `index` kết thúc câu: dấu `.`, `?`, `!`, `…`, trừ chữ viết tắt và số có dấu chấm đứng trước một số.
    private func isSentenceEnd(_ tail: [TailWord], at index: Int) -> Bool {
        let stripped = SentenceAssembler.stripClosing(tail[index].text)
        guard let mark = stripped.last, SentenceAssembler.terminators.contains(mark) else { return false }
        if SentenceAssembler.abbreviations.contains(SentenceAssembler.stripOpening(stripped)) { return false }
        if mark == ".", index + 1 < tail.count, SentenceAssembler.isNumberWithDot(stripped),
            tail[index + 1].text.first.map(SpokenTokenizer.isDigit) == true
        {
            return false
        }
        return true
    }

    /// Chốt `count` từ đầu phần đuôi thành một cụm.
    private mutating func commit(_ utterance: inout Utterance, count: Int, now: TimeInterval) -> Output {
        let count = min(max(1, count), utterance.tail.count)
        let words = Array(utterance.tail.prefix(count))
        utterance.tail.removeFirst(count)
        recordDelays(words, now: now)
        let id = UUID(hashing: "draft-stabilizer:\(utterance.id.uuidString):\(utterance.nextChunk)")
        utterance.nextChunk += 1
        let start = utterance.committedEnd
        let end = max(start, words.last?.endTime ?? start)
        utterance.committedEnd = end
        let keys = words.map(\.key)
        utterance.committedCount += count
        utterance.recentKeys = Array((utterance.recentKeys + keys).suffix(Self.recentKeyLimit))
        utterance.chunks.append(Chunk(id: id, keys: keys, committedAt: now))
        stats.commits += 1
        return .commit(
            TranscriptSegment(
                id: id, language: utterance.language, text: words.map(\.text).joined(separator: " "), isFinal: true,
                startTime: start, endTime: end, confidence: utterance.confidence))
    }

    // MARK: - Đoạn chốt thật

    /// Quy tắc 5: căn đoạn chốt thật với các cụm đã chốt, phát `revise` cho cụm khác nhiều, chốt nốt phần còn lại.
    private mutating func finalize(
        _ utterance: inout Utterance, with segment: TranscriptSegment, now: TimeInterval
    ) -> [Output] {
        let pieces = TextWords.pieces(segment.text)
        let keys = pieces.map { TextWords.key($0) }
        utterance.chunks.removeAll { now - $0.committedAt > limits.reviseWindow }
        let recentWords = utterance.chunks.flatMap(\.keys)
        let frozenCount = utterance.committedCount - recentWords.count
        let frozenRecent = utterance.recentKeys.dropLast(min(recentWords.count, utterance.recentKeys.count))
        let base = Self.anchor(keys, committed: frozenCount, recent: frozenRecent)

        var outputs: [Output] = []
        var end = base
        let rest = Array(keys[base...])
        if !recentWords.isEmpty {
            if recentWords.count * (rest.count + 1) <= Self.maxAlignmentCells {
                let alignment = Self.align(recentWords, rest)
                var offset = 0
                for (index, chunk) in utterance.chunks.enumerated() {
                    let lower = index == 0 ? 0 : alignment.positions[offset]
                    offset += chunk.keys.count
                    let upper = index == utterance.chunks.count - 1 ? alignment.end : alignment.positions[offset]
                    let span = Array(rest[lower..<max(lower, upper)])
                    let difference = Self.editDistance(chunk.keys, span)
                    let ratio = Double(difference) / Double(max(1, chunk.keys.count, span.count))
                    if ratio > limits.reviseThreshold {
                        let text = pieces[(base + lower)..<(base + max(lower, upper))].joined(separator: " ")
                        outputs.append(.revise(id: chunk.id, text: text))
                        stats.revisions += 1
                    }
                }
                end = base + alignment.end
            } else {
                end = Self.anchor(keys, committed: utterance.committedCount, recent: utterance.recentKeys)
            }
        }

        // Phần chưa chốt: lấy theo đoạn chốt thật.
        recordDelays(utterance.tail, now: now)
        utterance.tail = []
        if end < pieces.count {
            let id = UUID(hashing: "draft-stabilizer:\(utterance.id.uuidString):\(utterance.nextChunk)")
            utterance.nextChunk += 1
            let start = utterance.committedEnd
            stats.commits += 1
            outputs.append(
                .commit(
                    TranscriptSegment(
                        id: id, language: segment.language, text: pieces[end...].joined(separator: " "),
                        isFinal: true, startTime: start, endTime: max(start, segment.endTime),
                        confidence: segment.confidence ?? utterance.confidence)))
        }
        utterance.finished = true
        utterance.chunks = []
        utterance.recentKeys = []
        utterance.lastUpdate = now
        return outputs
    }

    /// Căn `source` (phải dùng hết) với một đoạn đầu của `target` theo khoảng cách sửa từ. `positions[i]`: vị trí
    /// trong `target` ứng với chỗ trước từ `i` của `source` (i = 0...source.count); `end`: số từ của `target` được
    /// dùng.
    static func align(_ source: [String], _ target: [String]) -> (positions: [Int], end: Int) {
        let rows = source.count
        let columns = target.count
        var cost = Array(repeating: Array(repeating: 0, count: columns + 1), count: rows + 1)
        for column in 0...columns { cost[0][column] = column }
        if rows > 0 {
            for row in 1...rows {
                cost[row][0] = row
                if columns > 0 {
                    for column in 1...columns {
                        let substitute = cost[row - 1][column - 1] + (source[row - 1] == target[column - 1] ? 0 : 1)
                        cost[row][column] = min(substitute, cost[row - 1][column] + 1, cost[row][column - 1] + 1)
                    }
                }
            }
        }
        var end = 0
        for column in 0...columns {
            let current = cost[rows][column]
            let best = cost[rows][end]
            if current < best || (current == best && abs(column - rows) < abs(end - rows)) {
                end = column
            }
        }
        var positions = Array(repeating: 0, count: rows + 1)
        positions[rows] = end
        var row = rows
        var column = end
        while row > 0 || column > 0 {
            if row > 0, column > 0,
                cost[row][column] == cost[row - 1][column - 1] + (source[row - 1] == target[column - 1] ? 0 : 1)
            {
                row -= 1
                column -= 1
            } else if row > 0, cost[row][column] == cost[row - 1][column] + 1 {
                row -= 1
            } else {
                column -= 1
            }
            positions[row] = column
        }
        return (positions, end)
    }

    /// Khoảng cách sửa theo từ.
    static func editDistance(_ a: [String], _ b: [String]) -> Int {
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        var current = previous
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }

    // MARK: - Phụ

    private mutating func advanceClock(_ now: TimeInterval) -> TimeInterval {
        if now.isFinite, now > clock { clock = now }
        return clock.isFinite ? clock : 0
    }

    private mutating func recordDelays(_ words: some Collection<TailWord>, now: TimeInterval) {
        for word in words {
            stats.commitDelays.append(max(0, now - word.firstSeen))
        }
        if stats.commitDelays.count > Stats.maxDelays {
            stats.commitDelays.removeFirst(stats.commitDelays.count - Stats.maxDelays)
        }
    }

    /// Bỏ cụm đã quá `reviseWindow`, bỏ lời xong lâu, giữ tối đa ``maxUtterances`` lời.
    private mutating func evict(now: TimeInterval) {
        for (id, utterance) in utterances {
            if utterance.finished, now - utterance.lastUpdate > Self.finishedRetention {
                utterances[id] = nil
            } else if utterance.chunks.contains(where: { now - $0.committedAt > limits.reviseWindow }) {
                utterances[id]?.chunks.removeAll { now - $0.committedAt > limits.reviseWindow }
            }
        }
        guard utterances.count > Self.maxUtterances else { return }
        let oldest = utterances.values.sorted { ($0.lastUpdate, $0.id.uuidString) < ($1.lastUpdate, $1.id.uuidString) }
        for utterance in oldest.prefix(utterances.count - Self.maxUtterances) {
            utterances[utterance.id] = nil
        }
    }
}
