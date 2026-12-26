import CoreModel
import Foundation
import VietText

/// Tự chốt sớm phần đã ổn định của bản nháp nhận dạng (TP.3b), để không phải chờ bộ nhận dạng chốt câu (Gemini Live
/// chốt sau 10 đến 30 giây).
///
/// Đứng giữa bộ nhận dạng và ``SentenceAssembler``. Vào: mọi ``TranscriptSegment`` (nháp và chốt); mỗi lời là các
/// đoạn cùng `id`, bản nháp sau thay bản trước. Ra: các cụm `isFinal == true` do chính nó chốt (`id` tất định) và
/// sự kiện sửa cụm đã chốt.
///
/// Quy tắc theo thứ tự (đặc tả TP.3b mục 3.1):
/// 1. Mỗi lời giữ các từ đã chốt và phần đuôi chưa chốt, mỗi từ của đuôi kèm mốc lần cuối đổi và mốc xuất hiện.
/// 2. Phần ổn định: đoạn đầu dài nhất của đuôi mà mọi từ không đổi trong `stableFor`.
/// 3. Chốt phần ổn định khi: có dấu kết câu; đủ `minWords` và dừng ở `,` `;` `:`; đạt `maxWords` (cắt ở ranh giới
///    cụm của ``CaptionLineSplitter``, không xé mục bảng thuật ngữ hay địa chỉ Kinh Thánh); hoặc từ đầu đã chờ quá
///    `maxHold`. Cụm dừng giữa một địa chỉ đang đọc ("Giăng ba" rồi "mười sáu") thì chờ thêm tối đa `maxHold`.
/// 4. Lặng `silence` (lời không có bản nháp mới): chốt toàn bộ đuôi (phần dừng giữa địa chỉ đang đọc thì chờ như trên).
/// 5. Đoạn chốt thật của bộ nhận dạng: chốt nốt phần chưa chốt; cụm đã chốt mà khác quá `reviseThreshold` (so
///    theo từ, bỏ qua hoa thường và dấu câu) và chốt chưa quá `reviseWindow` thì phát ``Output/revise(id:text:)``.
/// 6. Bất biến: nối từ của mọi cụm (sau khi áp sửa) bằng chữ chốt cuối của bộ nhận dạng, trừ sai khác dưới ngưỡng ở
///    quy tắc 5.
/// 7. Đoạn chốt tới khi lời chưa có cụm nào tự chốt: cho qua nguyên vẹn, không thêm trễ.
///
/// Bộ nhớ có trần: tối đa ``maxUtterances`` lời đang mở; lời đã chốt hết và không có bản nháp mới quá `reviseWindow`
/// thì bỏ, trừ lời mới nhất (giữ tới ``maxIdle``). Thời gian lùi được coi như đứng yên. Không bao giờ ném lỗi.
public struct DraftStabilizer: Sendable {
    /// Mặc định theo đặc tả trừ `stableFor` (0,7 → 0,6) và `maxHold` (2,5 → 1,8): mô phỏng bản nháp kiểu Gemini cho
    /// trễ chốt trung vị 1,6 đến 1,8 giây với giá trị đặc tả, trên ngưỡng 1,5 giây của tiêu chí nghiệm thu.
    public struct Limits: Sendable, Hashable, Codable {
        /// Phần đầu không đổi qua các bản nháp trong ngần này thì coi là ổn định.
        public var stableFor: TimeInterval
        /// Không chốt cụm ngắn hơn, trừ khi có dấu kết câu, lặng, hoặc chờ quá `maxHold`.
        public var minWords: Int
        /// Phần ổn định dài tới đây thì chốt dù chưa có dấu.
        public var maxWords: Int
        /// Chữ chờ quá lâu thì chốt phần ổn định hiện có.
        public var maxHold: TimeInterval
        /// Không có bản nháp mới trong ngần này: chốt hết phần còn lại.
        public var silence: TimeInterval
        /// Tỉ lệ từ khác đi để phát sự kiện sửa.
        public var reviseThreshold: Double
        /// Chỉ sửa cụm đã chốt trong khoảng này.
        public var reviseWindow: TimeInterval

        public init(
            stableFor: TimeInterval = 0.6, minWords: Int = 4, maxWords: Int = 14, maxHold: TimeInterval = 1.8,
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

        /// Giá trị hỏng (âm, NaN, vô hạn) về mặc định; `maxWords` ít nhất 1 và không nhỏ hơn `minWords`.
        public var validated: Limits {
            let defaults = Limits()
            func time(_ value: TimeInterval, _ fallback: TimeInterval) -> TimeInterval {
                value.isFinite && value >= 0 ? value : fallback
            }
            var result = Limits(
                stableFor: time(stableFor, defaults.stableFor), minWords: max(1, minWords),
                maxWords: max(1, maxWords), maxHold: time(maxHold, defaults.maxHold),
                silence: time(silence, defaults.silence),
                reviseThreshold: reviseThreshold.isFinite ? min(1, max(0, reviseThreshold)) : defaults.reviseThreshold,
                reviseWindow: time(reviseWindow, defaults.reviseWindow))
            result.maxWords = max(result.maxWords, result.minWords)
            return result
        }
    }

    public enum Output: Sendable, Hashable {
        /// Một cụm đã chốt: `isFinal == true`, `id` tất định theo lời và vị trí từ đầu cụm.
        case commit(TranscriptSegment)
        /// Cụm `id` đã chốt nay khác nhiều so với chữ chốt của bộ nhận dạng; `text` là chữ mới (có thể rỗng).
        case revise(id: UUID, text: String)
    }

    /// Số lời đang mở tối đa; lời mới vượt trần thì lời cũ nhất bị chốt hết và đóng.
    public static let maxUtterances = 16
    /// Nhớ chừng này lời đã đóng để bỏ bản nháp, đoạn chốt tới muộn.
    public static let maxClosed = 256
    /// Chữ của một đoạn dài hơn chừng này ký tự thì cắt (bộ nhận dạng hỏng).
    public static let maxTextLength = 4_000
    /// Số từ của cụm trước nối vào khi xét địa chỉ Kinh Thánh đang đọc dở.
    public static let referenceContextWords = 6

    public private(set) var limits: Limits
    private let detector: SpokenReferenceDetector
    private let splitter: CaptionLineSplitter
    private var utterances: [Utterance] = []
    private var closedOrder: [UUID] = []
    private var closed: Set<UUID> = []
    /// Lời đã bị bỏ phần đầu khi nghỉ (``skipOpen()``): bản nháp tới sau coi chữ đang có là đã chốt.
    private var skipped: Set<UUID> = []
    private var lastNow = -Double.greatestFiniteMagnitude
    /// Các từ cuối của cụm chốt gần nhất (tối đa ``referenceContextWords``).
    public private(set) var recentWords: [String] = []
    /// Còn từ đã nghe mà chưa chốt (người nói đang nói dở): cụm sau sắp tới.
    public var hasPendingWords: Bool { utterances.contains { !$0.tail.isEmpty } }

    public init(
        limits: Limits = .init(), glossary: Glossary = .standard, detector: SpokenReferenceDetector = .init()
    ) {
        self.limits = limits.validated
        self.detector = detector
        self.splitter = CaptionLineSplitter(budget: 0, glossary: glossary)
    }

    /// Mã của cụm bắt đầu ở từ thứ `firstWord` của lời `utterance`: tất định, để phát lại và test đối chiếu được.
    public static func chunkID(utterance: UUID, firstWord: Int) -> UUID {
        UUID(hashing: "draft:\(utterance.uuidString):\(firstWord)")
    }

    /// Đổi giới hạn; áp từ lần gọi sau.
    public mutating func update(_ limits: Limits) {
        self.limits = limits.validated
    }

    /// Lời mới nhất đã chốt hết vẫn chờ bản nháp nối tiếp tối đa ngần này giây.
    public static let maxIdle: TimeInterval = 120

    /// Số lời đang mở (cho test bộ nhớ).
    public var openUtterances: Int { utterances.count }

    /// Còn chữ chưa chốt.
    public var hasPendingText: Bool { utterances.contains { !$0.tail.isEmpty } }

    /// Đưa một đoạn (nháp hoặc chốt) vào lúc `now` (giây, cùng thang với ``flush(now:)``).
    public mutating func ingest(_ segment: TranscriptSegment, now: TimeInterval) -> [Output] {
        let now = advance(now)
        guard !closed.contains(segment.id) else { return [] }
        if skipped.remove(segment.id) != nil {
            return resumeSkipped(segment, now: now)
        }
        let isLong = segment.text.utf8.count > Self.maxTextLength
        // K10: lời rất dài (4 đến 5 phút nói liền) xét phần đuôi để chữ mới vẫn được chốt; lời chưa từng mở thì vẫn cắt
        // phần đầu như cũ.
        let known = utterances.contains { $0.id == segment.id && !$0.committedWords.isEmpty }
        let pieces = isLong && known ? Self.tailPieces(segment.text) : Self.pieces(segment.text)
        if segment.isFinal {
            if isLong, known {
                return finalizeLong(segment, pieces: pieces, now: now)
            }
            return finalize(segment, pieces: pieces, now: now)
        }
        var outputs: [Output] = []
        let index: Int
        if let found = utterances.firstIndex(where: { $0.id == segment.id }) {
            index = found
        } else {
            if utterances.count >= Self.maxUtterances {
                outputs += commitAll(0, now: now)
                close(utterances.removeFirst().id)
            }
            utterances.append(Utterance(segment, now: now))
            index = utterances.count - 1
        }
        utterances[index].update(with: segment, pieces: pieces, now: now)
        outputs += evaluate(index, now: now)
        return outputs
    }

    /// Gọi theo nhịp 100 ms: chốt phần đã ổn định, chốt hết lời đã lặng, bỏ lời cũ.
    public mutating func flush(now: TimeInterval) -> [Output] {
        let now = advance(now)
        var outputs: [Output] = []
        for index in utterances.indices {
            if now - utterances[index].lastDraftAt >= limits.silence {
                outputs += commitSilent(index, now: now)
            } else {
                outputs += evaluate(index, now: now)
            }
        }
        let window = limits.reviseWindow
        // Lời mới nhất vẫn mở tới khi có đoạn chốt hay lời sau (tối đa ``maxIdle``): bộ nhận dạng có thể nối tiếp cùng
        // lời sau một quãng lặng dài (cổng tiếng nói ngừng gửi âm thanh nên dịch vụ không thấy hết lượt). Đóng sớm thì
        // mọi chữ sau đó của lời bị bỏ (thử trên Mac 2026-12-03: mất trọn câu tiếng Anh sau câu tiếng Việt).
        let newest = utterances.last?.id
        let expired = utterances.filter { utterance in
            let idle = now - utterance.lastDraftAt
            guard utterance.tail.isEmpty, idle > max(window, limits.silence) else { return false }
            return utterance.id != newest || idle > Self.maxIdle
        }
        for utterance in expired { close(utterance.id) }
        utterances.removeAll { utterance in expired.contains { $0.id == utterance.id } }
        return outputs
    }

    /// Chốt hết mọi chữ còn chờ (kết thúc phiên). Lời vẫn mở để đoạn chốt thật tới sau còn sửa được.
    public mutating func drain(now: TimeInterval) -> [Output] {
        let now = advance(now)
        var outputs: [Output] = []
        for index in utterances.indices { outputs += commitAll(index, now: now) }
        return outputs
    }

    /// Bỏ chữ đã nghe của mọi lời đang mở nhưng không đóng lời (nghỉ khi chiếu bài hát, K9): bản nháp sau của cùng lời
    /// chỉ chốt phần nói thêm sau lần nháp đầu tiên tới sau lúc nghỉ; phần nói trong lúc nghỉ bị bỏ.
    public mutating func skipOpen() {
        for utterance in utterances where !closed.contains(utterance.id) { markSkipped(utterance.id) }
        utterances.removeAll()
        recentWords.removeAll()
    }

    private mutating func markSkipped(_ id: UUID) {
        guard skipped.insert(id).inserted else { return }
        if skipped.count > Self.maxClosed { skipped.removeAll() }
    }

    /// Bỏ mọi lời đang mở (phiên đặt lại). Các lời đã thấy vẫn được nhớ để bỏ đoạn tới muộn.
    public mutating func reset() {
        for utterance in utterances { close(utterance.id) }
        utterances.removeAll()
        recentWords.removeAll()
    }

    // MARK: - Lời

    struct TailWord: Sendable {
        var text: String
        var key: String
        /// Lần cuối từ ở vị trí này đổi.
        var changedAt: TimeInterval
        /// Lần đầu có từ ở vị trí này.
        var firstSeen: TimeInterval
    }

    struct Chunk: Sendable {
        var id: UUID
        var words: [String]
        var keys: [String]
        var committedAt: TimeInterval
    }

    struct Utterance: Sendable {
        var id: UUID
        var language: CaptionLanguage
        var startTime: TimeInterval
        var endTime: TimeInterval
        var confidence: Double?
        var chunks: [Chunk] = []
        /// Các từ đã chốt và khoá của chúng, theo thứ tự.
        var committedWords: [String] = []
        var committedKeys: [String] = []
        var tail: [TailWord] = []
        /// Số từ của bản nháp mới nhất, để ước thời điểm từng từ.
        var draftWords = 0
        var lastDraftAt: TimeInterval
        /// Lời nói tiếp sau lúc nghỉ (K9): phần đầu đã bỏ, không phát.
        var resumed = false

        init(_ segment: TranscriptSegment, now: TimeInterval) {
            id = segment.id
            language = segment.language
            startTime = segment.startTime.isFinite ? segment.startTime : 0
            endTime = segment.endTime.isFinite ? max(startTime, segment.endTime) : startTime
            lastDraftAt = now
        }

        /// Áp bản nháp mới: tìm chỗ phần đã chốt kết thúc trong bản nháp, phần sau là đuôi mới.
        mutating func update(with segment: TranscriptSegment, pieces: [String], now: TimeInterval) {
            language = segment.language
            if segment.startTime.isFinite { startTime = min(startTime, segment.startTime) }
            if segment.endTime.isFinite { endTime = max(endTime, segment.endTime) }
            confidence = segment.confidence
            lastDraftAt = now
            draftWords = pieces.count
            let split =
                segment.text.utf8.count > DraftStabilizer.maxTextLength
                ? DraftStabilizer.committedEndAnywhere(committedWords, in: pieces)
                : DraftStabilizer.committedEnd(committedWords, in: pieces)
            var tail: [TailWord] = []
            tail.reserveCapacity(pieces.count - split)
            for (offset, text) in pieces[split...].enumerated() {
                let key = TextWords.key(text)
                if offset < self.tail.count {
                    let old = self.tail[offset]
                    tail.append(
                        TailWord(
                            text: text, key: key, changedAt: old.key == key ? old.changedAt : now,
                            firstSeen: old.firstSeen))
                } else {
                    tail.append(TailWord(text: text, key: key, changedAt: now, firstSeen: now))
                }
            }
            self.tail = tail
        }
    }

    // MARK: - Chốt

    /// Chốt các cụm đủ điều kiện ở quy tắc 2 và 3 của lời `index`.
    private mutating func evaluate(_ index: Int, now: TimeInterval) -> [Output] {
        var outputs: [Output] = []
        while true {
            let tail = utterances[index].tail
            let stable = tail.prefix { now - $0.changedAt >= limits.stableFor }.count
            guard stable > 0, let cut = commitCut(utterances[index], stable: stable, now: now) else { break }
            outputs.append(commit(index, count: cut, now: now))
        }
        return outputs
    }

    /// Số từ đầu của đuôi nên chốt lúc này, hoặc `nil` (quy tắc 3).
    private func commitCut(_ utterance: Utterance, stable: Int, now: TimeInterval) -> Int? {
        let words = utterance.tail.prefix(stable).map(\.text)
        let waited = now - utterance.tail[0].firstSeen
        var cut: Int?
        var byTime = false
        for (offset, word) in words.enumerated() {
            let stripped = SentenceAssembler.stripClosing(word)
            guard let mark = stripped.last else { continue }
            if SentenceAssembler.terminators.contains(mark) {
                if SentenceAssembler.abbreviations.contains(SentenceAssembler.stripOpening(stripped)) { continue }
                if mark == ".", SentenceAssembler.isNumberWithDot(stripped) {
                    // "3." có thể là "3.16" bị tách: chờ từ sau.
                    if offset + 1 >= utterance.tail.count { break }
                    if utterance.tail[offset + 1].text.first.map(SpokenTokenizer.isDigit) == true { continue }
                }
                cut = offset + 1
                break
            }
            if SentenceAssembler.softTerminators.contains(mark), offset + 1 >= limits.minWords {
                cut = offset + 1
                break
            }
        }
        if cut == nil, stable >= limits.maxWords {
            cut = lengthCut(utterance, words: Array(words.prefix(limits.maxWords)))
        }
        if cut == nil, waited >= limits.maxHold {
            cut = stable
            byTime = true
        }
        guard let chosen = cut else { return nil }
        guard isReferenceOpen(utterance, words: words, at: chosen) else { return chosen }
        // Dừng giữa một địa chỉ đang đọc: lùi về trước địa chỉ nếu đã chờ quá lâu, không thì chờ thêm.
        if byTime || chosen > 1 {
            for earlier in stride(from: chosen - 1, through: 1, by: -1)
            where !isReferenceOpen(utterance, words: words, at: earlier) {
                return waited >= limits.maxHold ? earlier : nil
            }
        }
        return waited >= 2 * limits.maxHold ? chosen : nil
    }

    /// Cụm đạt `maxWords`: chỗ ngắt ranh giới cụm gần nhất phía trước, không xé mục thuật ngữ hay địa chỉ.
    private func lengthCut(_ utterance: Utterance, words: [String]) -> Int {
        let split = TextWords.split(words.joined(separator: " "))
        let language = utterance.language == .english ? CaptionLanguage.english : .vietnamese
        let breaks = splitter.allowedBreaks(in: split, language: language)
        let floor = max(1, words.count / 2)
        let phrase = breaks.reversed().first {
            $0 >= floor && splitter.bonus(before: $0, words: split, language: language) > 0
                && !isReferenceOpen(utterance, words: words, at: $0)
        }
        if let phrase { return phrase }
        if let open = breaks.reversed().first(where: { !isReferenceOpen(utterance, words: words, at: $0) }) {
            return open
        }
        return breaks.last ?? words.count
    }

    /// Cắt sau `count` từ đầu của `words` thì xé một địa chỉ đang đọc.
    private func isReferenceOpen(_ utterance: Utterance, words: [String], at count: Int) -> Bool {
        let context = recentWords + words.prefix(count)
        guard endsInsideReference(context.joined(separator: " "), language: utterance.language) else { return false }
        guard count < utterance.tail.count else { return true }
        // Từ ngay sau chỗ cắt còn là một phần của địa chỉ thì đang xé; không thì địa chỉ đã dừng ở đó.
        let extended = context + [utterance.tail[count].text]
        if endsInsideReference(extended.joined(separator: " "), language: utterance.language) { return true }
        let following = utterance.tail[count..<min(utterance.tail.count, count + 4)].map(\.text)
        let prefix = context.joined(separator: " ")
        let text = ([prefix] + following).joined(separator: " ")
        let boundary = prefix.utf8.count
        for language in Self.languages(for: utterance.language) {
            for found in detector.detect(in: text, language: language) {
                let lower = text.utf8.distance(from: text.startIndex, to: found.range.lowerBound)
                let upper = text.utf8.distance(from: text.startIndex, to: found.range.upperBound)
                if lower < boundary && upper > boundary { return true }
            }
        }
        return false
    }

    private func endsInsideReference(_ text: String, language: CaptionLanguage) -> Bool {
        Self.languages(for: language).contains { detector.endsInsideReference(text, language: $0) }
    }

    /// Ngôn ngữ để xét địa chỉ: chưa rõ thì xét cả hai.
    private static func languages(for language: CaptionLanguage) -> [CaptionLanguage] {
        switch language {
        case .english: [.english]
        case .vietnamese: [.vietnamese]
        default: [.vietnamese, .english]
        }
    }

    /// Lặng (quy tắc 4): chốt toàn bộ đuôi, trừ khi đuôi dừng giữa một địa chỉ đang đọc ("Giăng ba" rồi ngập ngừng
    /// trước "mười sáu"): khi đó chốt phần trước địa chỉ, phần địa chỉ chờ thêm tới hai lần `maxHold`.
    private mutating func commitSilent(_ index: Int, now: TimeInterval) -> [Output] {
        let utterance = utterances[index]
        guard let first = utterance.tail.first else { return [] }
        let words = utterance.tail.map(\.text)
        guard now - first.firstSeen < 2 * limits.maxHold,
            isReferenceOpen(utterance, words: words, at: words.count)
        else { return commitAll(index, now: now) }
        for earlier in stride(from: words.count - 1, through: 1, by: -1)
        where !isReferenceOpen(utterance, words: words, at: earlier) {
            return [commit(index, count: earlier, now: now)]
        }
        return []
    }

    /// Chốt toàn bộ đuôi của lời `index`.
    private mutating func commitAll(_ index: Int, now: TimeInterval) -> [Output] {
        guard !utterances[index].tail.isEmpty else { return [] }
        return [commit(index, count: utterances[index].tail.count, now: now)]
    }

    /// Chốt `count` từ đầu của đuôi thành một cụm.
    private mutating func commit(_ index: Int, count: Int, now: TimeInterval) -> Output {
        var utterance = utterances[index]
        let taken = Array(utterance.tail.prefix(count))
        utterance.tail.removeFirst(taken.count)
        let segment = makeSegment(
            &utterance, words: taken.map(\.text), keys: taken.map(\.key), total: utterance.draftWords, now: now)
        utterances[index] = utterance
        return .commit(segment)
    }

    /// Ghi một cụm mới vào lời và dựng đoạn ra; thời điểm ước theo vị trí từ trong lời.
    private mutating func makeSegment(
        _ utterance: inout Utterance, words: [String], keys: [String], total: Int, now: TimeInterval
    ) -> TranscriptSegment {
        let first = utterance.committedKeys.count
        let id = Self.chunkID(utterance: utterance.id, firstWord: first)
        let count = max(total, first + words.count, 1)
        let span = max(0, utterance.endTime - utterance.startTime)
        let start = utterance.startTime + span * Double(first) / Double(count)
        let end = min(utterance.endTime, utterance.startTime + span * Double(first + words.count) / Double(count))
        utterance.chunks.append(Chunk(id: id, words: words, keys: keys, committedAt: now))
        utterance.committedWords += words
        utterance.committedKeys += keys
        recentWords = Array((recentWords + words).suffix(Self.referenceContextWords))
        return TranscriptSegment(
            id: id, language: utterance.language, text: words.joined(separator: " "), isFinal: true,
            startTime: start.isFinite ? start : 0, endTime: max(start, end).isFinite ? max(start, end) : 0,
            confidence: utterance.confidence)
    }

    /// Đoạn chốt thật của bộ nhận dạng (quy tắc 5 và 7).
    private mutating func finalize(_ segment: TranscriptSegment, pieces: [String], now: TimeInterval) -> [Output] {
        close(segment.id)
        guard let index = utterances.firstIndex(where: { $0.id == segment.id }) else {
            return pieces.isEmpty ? [] : [.commit(Self.passthrough(segment, pieces: pieces))]
        }
        var utterance = utterances.remove(at: index)
        // Lời bị bỏ phần đầu khi nghỉ (K9) chưa có cụm nào nhưng đã có chữ coi như chốt: chỉ chốt phần sau đó.
        guard !utterance.chunks.isEmpty || !utterance.committedWords.isEmpty else {
            return pieces.isEmpty ? [] : [.commit(Self.passthrough(segment, pieces: pieces))]
        }
        utterance.language = segment.language
        if segment.startTime.isFinite { utterance.startTime = min(utterance.startTime, segment.startTime) }
        if segment.endTime.isFinite { utterance.endTime = max(utterance.endTime, segment.endTime) }
        utterance.confidence = segment.confidence

        let keys = pieces.map(TextWords.key)
        let boundaries = Self.chunkBoundaries(
            utterance.chunks.map(\.keys.count), committed: utterance.committedKeys, final: keys)
        var outputs: [Output] = []
        // Lời bị bỏ phần đầu khi nghỉ (K9): các cụm không căn được từ đầu lời nên không sửa; chỉ chốt phần còn lại.
        var start = utterance.resumed ? Self.committedEnd(utterance.committedWords, in: pieces) : 0
        for (chunk, end) in zip(utterance.chunks, boundaries) where !utterance.resumed {
            let changed = Self.difference(Self.syllables(chunk.words), Self.syllables(pieces[start..<end]))
            if changed > limits.reviseThreshold, now - chunk.committedAt <= limits.reviseWindow {
                outputs.append(.revise(id: chunk.id, text: pieces[start..<end].joined(separator: " ")))
            }
            start = end
        }
        if start < pieces.count {
            let rest = Array(pieces[start...])
            let segment = makeSegment(
                &utterance, words: rest, keys: Array(keys[start...]), total: pieces.count, now: now)
            outputs.append(.commit(segment))
        }
        return outputs
    }

    /// Đoạn chốt của lời quá ``maxTextLength`` (K10): `pieces` là phần đuôi, không căn lại được với các cụm đã chốt ở đầu
    /// lời nên không sửa cụm nào; chỉ chốt phần sau chữ đã chốt.
    private mutating func finalizeLong(_ segment: TranscriptSegment, pieces: [String], now: TimeInterval) -> [Output] {
        close(segment.id)
        guard let index = utterances.firstIndex(where: { $0.id == segment.id }) else { return [] }
        var utterance = utterances.remove(at: index)
        utterance.language = segment.language
        if segment.endTime.isFinite { utterance.endTime = max(utterance.endTime, segment.endTime) }
        utterance.confidence = segment.confidence
        let split = Self.committedEndAnywhere(utterance.committedWords, in: pieces)
        guard split < pieces.count else { return [] }
        let rest = Array(pieces[split...])
        let made = makeSegment(
            &utterance, words: rest, keys: rest.map(TextWords.key), total: pieces.count, now: now)
        return [.commit(made)]
    }

    /// Đoạn đầu tiên của lời đã bị bỏ khi nghỉ: chữ đang có là lời nói trong lúc nghỉ, coi như đã chốt mà không phát.
    /// Đoạn chốt thì đóng lời luôn.
    private mutating func resumeSkipped(_ segment: TranscriptSegment, now: TimeInterval) -> [Output] {
        if segment.isFinal {
            close(segment.id)
            return []
        }
        let pieces =
            segment.text.utf8.count > Self.maxTextLength ? Self.tailPieces(segment.text) : Self.pieces(segment.text)
        var outputs: [Output] = []
        if utterances.count >= Self.maxUtterances {
            outputs += commitAll(0, now: now)
            close(utterances.removeFirst().id)
        }
        var utterance = Utterance(segment, now: now)
        utterance.resumed = true
        utterance.committedWords = pieces
        utterance.committedKeys = pieces.map(TextWords.key)
        utterance.draftWords = pieces.count
        utterances.append(utterance)
        return outputs
    }

    private static func passthrough(_ segment: TranscriptSegment, pieces: [String]) -> TranscriptSegment {
        var result = segment
        if segment.text.count > maxTextLength { result.text = pieces.joined(separator: " ") }
        return result
    }

    private mutating func close(_ id: UUID) {
        guard closed.insert(id).inserted else { return }
        closedOrder.append(id)
        if closedOrder.count > Self.maxClosed {
            closed.remove(closedOrder.removeFirst())
        }
    }

    private mutating func advance(_ now: TimeInterval) -> TimeInterval {
        guard now.isFinite else { return max(lastNow, 0) }
        lastNow = max(lastNow, now)
        return lastNow
    }

    // MARK: - So khớp từ

    /// Các từ của `text`, cắt ở ``maxTextLength`` ký tự.
    static func pieces(_ text: String) -> [String] {
        guard text.utf8.count > maxTextLength else { return TextWords.pieces(text) }
        return TextWords.pieces(String(text.prefix(maxTextLength)))
    }

    /// Các từ của ``maxTextLength`` ký tự cuối của `text`, bỏ từ đầu (có thể bị cắt giữa chừng) (K10).
    static func tailPieces(_ text: String) -> [String] {
        var bytes = 0
        var start = text.endIndex
        while start > text.startIndex {
            let previous = text.index(before: start)
            bytes += text[previous].utf8.count
            if bytes > maxTextLength { break }
            start = previous
        }
        return Array(TextWords.pieces(String(text[start...])).dropFirst())
    }

    /// Như ``committedEnd(_:in:)`` nhưng tìm khắp `pieces` (K10): với phần đuôi của lời rất dài, chỗ phần đã chốt kết
    /// thúc không còn nằm gần số từ đã chốt. Không thấy chỗ khớp đủ tin thì coi mọi từ là đã chốt (không lặp chữ).
    static func committedEndAnywhere(_ committed: [String], in pieces: [String]) -> Int {
        guard !committed.isEmpty, !pieces.isEmpty else { return 0 }
        // Cửa sổ dài (24 từ) để câu lặp ý ("… của Chúa dành cho mọi người.") không khớp nhầm ở chỗ khác.
        let window = min(24, committed.count)
        let reference = syllables(committed.suffix(window))
        var best = pieces.count
        var bestCost = Int.max
        for position in 1...pieces.count {
            let slice = syllables(pieces[max(0, position - window - 2)..<position])
            let cost = suffixDistance(reference, slice)
            if cost < bestCost {
                best = position
                bestCost = cost
            }
        }
        return bestCost <= max(1, reference.count / 4) ? best : pieces.count
    }

    /// Âm tiết đã gộp dấu của các từ: "thế-gian," → "the", "gian". So theo âm tiết thì bản nháp gộp hay tách gạch
    /// nối ("Phao lô" và "Phao-lô") không bị coi là khác từ.
    static func syllables(_ words: some Sequence<String>) -> [String] {
        words.flatMap { VietText.foldLoose($0).split(separator: " ").map(String.init) }
    }

    /// Vị trí trong `pieces` nơi phần đã chốt kết thúc: so âm tiết của khoảng 8 từ cuối đã chốt với phần kết thúc ở
    /// các vị trí lân cận, để bản nháp tách hay gộp vài từ cũ không làm lặp hay sót từ.
    static func committedEnd(_ committed: [String], in pieces: [String]) -> Int {
        let count = committed.count
        guard count > 0 else { return 0 }
        guard pieces.count > max(0, count - 3) else { return pieces.count }
        let window = min(8, count)
        let reference = syllables(committed.suffix(window))
        var best = min(count, pieces.count)
        var bestCost = Int.max
        for position in max(0, count - 3)...min(pieces.count, count + 3) {
            let slice = syllables(pieces[max(0, position - window - 2)..<position])
            let cost = suffixDistance(reference, slice)
            if cost < bestCost || (cost == bestCost && abs(position - count) < abs(best - count)) {
                best = position
                bestCost = cost
            }
        }
        return best
    }

    /// Vị trí kết thúc trong `final` của từng cụm (độ dài `sizes`, nối lại là `committed`): căn hai dãy khoá theo
    /// khoảng cách sửa, phần cuối thừa của `final` là chữ chưa chốt.
    static func chunkBoundaries(_ sizes: [Int], committed: [String], final: [String]) -> [Int] {
        let rows = committed.count
        let columns = final.count
        var ends: [Int] = []
        // Quá lớn để căn (bộ nhận dạng hỏng): căn theo vị trí.
        guard rows > 0, columns > 0, rows * columns <= 1_000_000 else {
            var total = 0
            for size in sizes {
                total += size
                ends.append(min(total, columns))
            }
            return ends
        }
        let width = columns + 1
        var cost = [Int](repeating: 0, count: (rows + 1) * width)
        for column in 0...columns { cost[column] = column }
        for row in 1...rows {
            cost[row * width] = row
            for column in 1...columns {
                let same = committed[row - 1] == final[column - 1]
                cost[row * width + column] = min(
                    cost[(row - 1) * width + column - 1] + (same ? 0 : 1),
                    cost[(row - 1) * width + column] + 1, cost[row * width + column - 1] + 1)
            }
        }
        // Chỗ dừng trong `final`: chi phí nhỏ nhất ở hàng cuối, hoà thì gần độ dài đã chốt nhất.
        var stop = 0
        for column in 0...columns {
            let value = cost[rows * width + column]
            let current = cost[rows * width + stop]
            if value < current || (value == current && abs(column - rows) < abs(stop - rows)) { stop = column }
        }
        // Lần ngược: boundary[r] là vị trí trong `final` ứng với hết `r` từ đầu đã chốt.
        var boundary = [Int](repeating: 0, count: rows + 1)
        var row = rows
        var column = stop
        boundary[rows] = stop
        while row > 0 {
            let here = cost[row * width + column]
            let same = column > 0 && committed[row - 1] == final[column - 1]
            if column > 0, here == cost[(row - 1) * width + column - 1] + (same ? 0 : 1) {
                row -= 1
                column -= 1
            } else if here == cost[(row - 1) * width + column] + 1 {
                row -= 1
            } else {
                column -= 1
                continue
            }
            boundary[row] = column
        }
        var total = 0
        for size in sizes {
            total += size
            ends.append(boundary[min(total, rows)])
        }
        return ends
    }

    /// Tỉ lệ từ khác nhau giữa hai dãy khoá: khoảng cách sửa chia cho dãy dài hơn.
    static func difference(_ left: [String], _ right: [String]) -> Double {
        let longest = max(left.count, right.count)
        guard longest > 0 else { return 0 }
        return Double(distance(left, right)) / Double(longest)
    }

    /// Khoảng cách sửa nhỏ nhất giữa `reference` và một đoạn cuối bất kỳ của `text` (bỏ phần đầu tuỳ ý).
    static func suffixDistance(_ reference: [String], _ text: [String]) -> Int {
        guard !reference.isEmpty else { return 0 }
        guard !text.isEmpty else { return reference.count }
        var previous = [Int](repeating: 0, count: text.count + 1)
        var current = [Int](repeating: 0, count: text.count + 1)
        for (row, word) in reference.enumerated() {
            current[0] = row + 1
            for (column, other) in text.enumerated() {
                current[column + 1] = min(
                    previous[column] + (word == other ? 0 : 1), previous[column + 1] + 1, current[column] + 1)
            }
            swap(&previous, &current)
        }
        return previous[text.count]
    }

    /// Khoảng cách sửa (Levenshtein) theo từ.
    static func distance(_ left: [String], _ right: [String]) -> Int {
        if left.isEmpty { return right.count }
        if right.isEmpty { return left.count }
        var previous = Array(0...right.count)
        var current = [Int](repeating: 0, count: right.count + 1)
        for (row, word) in left.enumerated() {
            current[0] = row + 1
            for (column, other) in right.enumerated() {
                current[column + 1] = min(
                    previous[column] + (word == other ? 0 : 1), previous[column + 1] + 1, current[column] + 1)
            }
            swap(&previous, &current)
        }
        return previous[right.count]
    }
}
