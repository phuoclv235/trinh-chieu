import Foundation
import Scripture

/// Nguồn nguyên văn Kinh Thánh cho phiên phụ đề (TP.3b nối `BibleStore`).
public protocol ScriptureTextProviding: Sendable {
    /// Nguyên văn của `reference` trong bản dịch Kinh Thánh dùng cho `language`; `nil` khi không có bản dịch hay không
    /// có câu.
    func text(for reference: ScriptureReference, language: CaptionLanguage) async -> String?
    /// Mã bản dịch dùng cho `language`, ghi vào ``CaptionOrigin/scripture(translation:reference:)``. Mặc định là mã
    /// ngôn ngữ.
    func translationCode(for language: CaptionLanguage) -> String
}

extension ScriptureTextProviding {
    public func translationCode(for language: CaptionLanguage) -> String { language.rawValue }
}

/// Một lần nêu địa chỉ Kinh Thánh: cùng địa chỉ nêu lại sau đó là lần khác, được hiện lại.
struct ScriptureShownKey: Hashable, Sendable {
    var reference: String
    var spokenAt: TimeInterval

    init(_ candidate: ScriptureCandidate) {
        reference = candidate.reference.canonical
        spokenAt = candidate.spokenAt
    }
}

/// Đồng hồ của phiên phụ đề: test và công cụ phát lại dùng đồng hồ giả.
public protocol CaptionClock: Sendable {
    var now: Date { get }
    func sleep(for seconds: TimeInterval) async throws
}

/// Đồng hồ thật.
public struct SystemCaptionClock: CaptionClock {
    public init() {}
    public var now: Date { Date() }
    public func sleep(for seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }
}

/// Cách buổi nhóm dùng ngôn ngữ.
public enum InterpretationMode: String, Sendable, Codable {
    /// Một người nói; mọi ngôn ngữ đích khác lời gốc đều do máy dịch.
    case machine
    /// Có người thông dịch nói xen kẽ: mỗi ngôn ngữ chỉ hiện lời gốc được nói bằng chính ngôn ngữ đó.
    case interleaved
}

public struct CaptionSessionConfiguration: Sendable, Hashable, Codable {
    /// Các ngôn ngữ cần có phụ đề.
    public var targets: Set<CaptionLanguage>
    public var mode: InterpretationMode
    public var sameLanguagePolicy: SameLanguagePolicy
    public var layout: CaptionLayout
    public var limits: SentenceAssembler.Limits
    public var translationTimeout: TimeInterval
    /// Tính từ `endTime` của câu tới lúc có bản dịch.
    public var maxLateness: TimeInterval
    public var maxConcurrentTranslations: Int
    /// Số câu đang chờ dịch (chưa gửi) của một ngôn ngữ đích thì gộp.
    public var backlogMergeThreshold: Int
    public var backlogMergeWords: Int
    /// Lớp chốt sớm bản nháp (TP.3b); `nil`: tắt, chỉ dùng đoạn chốt của bộ nhận dạng như TP.3a.
    public var stabilizer: DraftStabilizer.Limits?
    /// Gửi bối cảnh trang chiếu kèm yêu cầu dịch (TP.8). Tắt thì mọi yêu cầu giống hệt trước TP.8.
    public var useSlideContext: Bool
    public var relevance: ContextRelevance.Limits
    /// Dịch sẵn các dòng của trang đang chiếu và trang kế (TP.8 lớp 2). Chỉ chạy khi ``useSlideContext`` bật và chế
    /// độ dịch máy; tắt thì mọi yêu cầu giống hệt trước TP.8 PR 2.
    public var usePreparedLines: Bool
    public var phraseBook: SlidePhraseBook.Limits

    public init(
        targets: Set<CaptionLanguage>, mode: InterpretationMode = .machine,
        sameLanguagePolicy: SameLanguagePolicy = .showOriginal, layout: CaptionLayout = CaptionLayout(),
        limits: SentenceAssembler.Limits = .init(), translationTimeout: TimeInterval = 4, maxLateness: TimeInterval = 8,
        maxConcurrentTranslations: Int = 2, backlogMergeThreshold: Int = 3, backlogMergeWords: Int = 60,
        stabilizer: DraftStabilizer.Limits? = nil, useSlideContext: Bool = true,
        relevance: ContextRelevance.Limits = .init(), usePreparedLines: Bool = true,
        phraseBook: SlidePhraseBook.Limits = .init()
    ) {
        self.targets = targets
        self.mode = mode
        self.sameLanguagePolicy = sameLanguagePolicy
        self.layout = layout
        self.limits = limits
        self.translationTimeout = translationTimeout
        self.maxLateness = maxLateness
        self.maxConcurrentTranslations = maxConcurrentTranslations
        self.backlogMergeThreshold = backlogMergeThreshold
        self.backlogMergeWords = backlogMergeWords
        self.stabilizer = stabilizer
        self.useSlideContext = useSlideContext
        self.relevance = relevance
        self.usePreparedLines = usePreparedLines
        self.phraseBook = phraseBook
    }

    enum CodingKeys: String, CodingKey {
        case targets, mode, sameLanguagePolicy, layout, limits, translationTimeout, maxLateness
        case maxConcurrentTranslations, backlogMergeThreshold, backlogMergeWords, stabilizer, useSlideContext
        case relevance, usePreparedLines, phraseBook
    }

    /// Trường thêm sau (TP.8) thiếu thì dùng mặc định: dữ liệu cũ vẫn đọc được.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = CaptionSessionConfiguration(targets: [])
        let useSlideContext = try container.decodeIfPresent(Bool.self, forKey: .useSlideContext)
        let relevance = try container.decodeIfPresent(ContextRelevance.Limits.self, forKey: .relevance)
        let usePreparedLines = try container.decodeIfPresent(Bool.self, forKey: .usePreparedLines)
        let phraseBook = try container.decodeIfPresent(SlidePhraseBook.Limits.self, forKey: .phraseBook)
        self.init(
            targets: try container.decode(Set<CaptionLanguage>.self, forKey: .targets),
            mode: try container.decode(InterpretationMode.self, forKey: .mode),
            sameLanguagePolicy: try container.decode(SameLanguagePolicy.self, forKey: .sameLanguagePolicy),
            layout: try container.decode(CaptionLayout.self, forKey: .layout),
            limits: try container.decode(SentenceAssembler.Limits.self, forKey: .limits),
            translationTimeout: try container.decode(TimeInterval.self, forKey: .translationTimeout),
            maxLateness: try container.decode(TimeInterval.self, forKey: .maxLateness),
            maxConcurrentTranslations: try container.decode(Int.self, forKey: .maxConcurrentTranslations),
            backlogMergeThreshold: try container.decode(Int.self, forKey: .backlogMergeThreshold),
            backlogMergeWords: try container.decode(Int.self, forKey: .backlogMergeWords),
            stabilizer: try container.decodeIfPresent(DraftStabilizer.Limits.self, forKey: .stabilizer),
            useSlideContext: useSlideContext ?? defaults.useSlideContext, relevance: relevance ?? defaults.relevance,
            usePreparedLines: usePreparedLines ?? defaults.usePreparedLines,
            phraseBook: phraseBook ?? defaults.phraseBook)
    }
}

public struct CaptionSessionStats: Sendable, Hashable, Codable {
    public var units = 0
    public var translated = 0
    public var scripture = 0
    /// Cụm lời đọc Kinh Thánh khớp một đoạn đã hiện nguyên văn: không hiện lại (K1).
    public var scriptureCovered = 0
    public var passthrough = 0
    public var failed = 0
    public var timedOut = 0
    public var droppedLate = 0
    public var droppedInvalid = 0
    public var merged = 0
    public var glossaryMisses = 0
    /// Dòng đã hiện được sửa tại chỗ vì lớp chốt sớm báo cụm gốc đổi nhiều (TP.3b).
    public var revised = 0
    /// Sự kiện sửa bị bỏ: dòng đã trôi khỏi màn, hoặc dịch lại lỗi, hết giờ.
    public var revisionsSkipped = 0
    /// Câu được dịch kèm bối cảnh trang chiếu (TP.8).
    public var slideContextUnits = 0
    /// Câu có trang chiếu nhưng người giảng đang nói tự do: không gửi bối cảnh.
    public var freeSpeechUnits = 0
    /// Tổng số ký tự chữ của trang đã gửi kèm các yêu cầu dịch.
    public var slideCharactersSent = 0
    /// Dịch sẵn (TP.8 lớp 2): số yêu cầu đã gửi, số dòng dịch xong, số lần lỗi hoặc quá hạn.
    public var preparedRequests = 0
    public var preparedLines = 0
    public var preparedFailed = 0
    /// Câu dùng bản dịch sẵn thay vì gọi bộ dịch.
    public var preparedUsed = 0
    /// Câu đã dùng bản dịch sẵn rồi bị lớp chốt sớm sửa thành chữ không còn khớp dòng: dịch máy lại.
    public var preparedRetracted = 0
    /// Ký tự đã gửi cho dịch sẵn (dòng và bối cảnh trang), để ước tiền dịch sẵn.
    public var preparedCharactersSent = 0
    /// Từ `endTime` của câu tới lúc dòng sẵn sàng; giữ ``maxLatencies`` số gần nhất.
    public var latencies: [TimeInterval] = []

    public static let maxLatencies = 500

    public init() {}
}

public enum CaptionSessionHealth: String, Sendable, Codable {
    case ok, slow, failing
}

public enum CaptionSessionEvent: Sendable, Hashable {
    /// Lời đang nhận dạng, chỉ cho bảng của người trực.
    case partial(TranscriptSegment)
    case unit(SourceUnit)
    case scriptureDetected(ScriptureReference, at: TimeInterval)
    case health(CaptionSessionHealth)
}

/// Một lần chạy phiên dịch, từ lúc Bật tới lúc Tắt: nhận lời gốc, cho ra ``CaptionFrame`` cho mọi ngôn ngữ đích.
///
/// Mỗi câu (``SourceUnit`` của ``SentenceAssembler``), với mỗi ngôn ngữ đích: nhận địa chỉ Kinh Thánh, chọn cách
/// làm (giữ nguyên, nguyên văn Kinh Thánh, dịch máy, bỏ), rồi xếp vào hàng của ngôn ngữ đích đó. Dòng lên
/// ``CaptionComposer`` đúng thứ tự câu; bộ dịch chậm, lỗi hay trả sai chỉ làm mất dòng của câu đó, không bao giờ đưa
/// chữ sai ngôn ngữ hay quá trễ lên màn, không làm kẹt các câu sau. Phiên không bao giờ ném lỗi ra ngoài.
///
/// Hết giờ dịch được kiểm ở ``tick()`` (gọi 4 lần mỗi giây), nên sai số tối đa một nhịp.
public actor CaptionSession {
    public nonisolated let events: AsyncStream<CaptionSessionEvent>
    private let continuation: AsyncStream<CaptionSessionEvent>.Continuation

    private var configuration: CaptionSessionConfiguration
    private let translator: any TextTranslating
    private let scripture: any ScriptureTextProviding
    private var glossary: Glossary {
        didSet { glossaryMatchers = CaptionLineSplitter.matchers(for: glossary) }
    }
    private var glossaryMatchers: [CaptionLanguage: GlossaryMatcher]
    private let detector: SpokenReferenceDetector
    private let clock: any CaptionClock
    /// Mốc của thang giây trong ``TranscriptSegment`` (giây 0 của bộ nhận dạng).
    private let origin: Date

    private var assembler: SentenceAssembler
    private var stabilizer: DraftStabilizer
    private var languages = LanguageTracker()
    /// Ngôn ngữ của cụm gần nhất, làm quán tính cho người đang nói (``labelled(_:)``).
    private var lastLanguage: CaptionLanguage?
    /// Ngôn ngữ ép theo hồ sơ người nói (TA.4); `nil` là để bộ đoán.
    private var speakerLanguage: CaptionLanguage?
    /// Ghi chú của hồ sơ người nói đang nói (TA.4).
    private var speakerNote: String?
    /// Lúc cụm chốt sớm gần nhất tới, và lúc câu đang mở nhận cụm đầu (thang giây của phiên).
    private var lastChunkAt: TimeInterval?
    private var openSince: TimeInterval?
    /// Các từ cuối của câu trước theo ngôn ngữ, nối vào đầu cụm khi nhận địa chỉ Kinh Thánh (lớp chốt sớm có thể cắt
    /// "Giăng ba" và "câu mười sáu" thành hai cụm).
    private var referenceTails: ReferenceTailDetector
    /// Câu gần nhất theo `id` cụm của lớp chốt sớm, để áp sự kiện sửa.
    private var recentUnits: [UUID: SourceUnit] = [:]
    private var recentOrder: [UUID] = []
    private var revisions: [(id: UUID, text: String)] = []
    private var revisionCalls: [Int: (task: Task<Void, Never>, startedAt: Date)] = [:]
    /// Lời gọi dịch lại mới nhất của từng dòng và ngôn ngữ đích: bản dịch của lần sửa cũ hơn không đè bản mới.
    private var latestRevisionCall: [RevisionKey: Int] = [:]
    private var composer: CaptionComposer
    private var tracks: [CaptionLanguage: [Job]] = [:]
    private var calls: [Int: Task<Void, Never>] = [:]
    private var nextCall = 0
    private var incoming: [SourceUnit] = []
    private var isProcessing = false
    /// Câu đang xử lý (có thể đang chờ nguồn Kinh Thánh): sự kiện sửa cho nó chờ tới khi xong.
    private var processingUnitID: UUID?
    private var candidates: [ScriptureCandidate] = []
    /// Đoạn Kinh Thánh đã hiện nguyên văn, theo ngôn ngữ đích (K1): lời đọc bị cắt thành nhiều cụm thì cụm đầu khớp
    /// hiện trọn đoạn, các cụm sau chỉ đánh dấu đã phủ, không hiện lại cả đoạn.
    private var shownScripture: [CaptionLanguage: Set<ScriptureShownKey>] = [:]
    private var history: [CaptionLanguage: [SourceUnit]] = [:]
    private var resting = false
    /// Bối cảnh trang đang chiếu (TP.8) và bộ nhận lúc nói tự do.
    private var slideContext: SlideContext?
    private var relevance: ContextRelevance
    /// Bối cảnh đã gửi kèm câu, để dịch lại khi sửa dùng đúng bối cảnh lúc nói.
    private var unitSlides: [UUID: SlideContext] = [:]
    /// Dịch sẵn dòng của trang (TP.8 lớp 2) và các lời gọi dịch sẵn đang chạy.
    private var phraseBook: SlidePhraseBook
    private var preparationCalls: [Int: (task: Task<Void, Never>, startedAt: Date, lineID: UUID)] = [:]
    /// Tăng mỗi lần đặt lại hay nghỉ: việc đang dở của lần trước bỏ kết quả.
    private var generation = 0

    public private(set) var stats = CaptionSessionStats()
    private var health = CaptionSessionHealth.ok
    private var consecutiveFailures = 0
    private var consecutiveSuccesses = 0
    private var recentTranslationLatencies: [TimeInterval] = []

    /// Số lời gọi bộ dịch đang chạy (cho test).
    var runningCalls: Int { calls.count }
    /// Số lời gọi dịch sẵn đang chạy (cho test).
    var runningPreparations: Int { preparationCalls.count }

    /// Câu cũ hơn chừng này (từ `endTime` của nó tới đầu câu mới) không vào ngữ cảnh.
    static let contextWindow: TimeInterval = 180
    static let maxCandidates = 5
    static let healthWindow = 10
    static let slowMedian: TimeInterval = 3
    static let healthStreak = 3
    static let maxRecentUnits = 64

    /// - Parameter origin: thời điểm ứng với giây 0 của bộ nhận dạng; mặc định là lúc tạo phiên.
    public init(
        configuration: CaptionSessionConfiguration, translator: any TextTranslating,
        scripture: any ScriptureTextProviding, glossary: Glossary, detector: SpokenReferenceDetector = .init(),
        clock: any CaptionClock, origin: Date? = nil
    ) {
        self.configuration = configuration
        self.translator = translator
        self.scripture = scripture
        self.glossary = glossary
        self.glossaryMatchers = CaptionLineSplitter.matchers(for: glossary)
        self.detector = detector
        self.referenceTails = ReferenceTailDetector(detector: detector)
        self.clock = clock
        self.origin = origin ?? clock.now
        self.assembler = SentenceAssembler(limits: configuration.limits, glossary: glossary, detector: detector)
        self.stabilizer = DraftStabilizer(
            limits: configuration.stabilizer ?? .init(), glossary: glossary, detector: detector)
        self.composer = CaptionComposer(layout: configuration.layout, glossary: glossary)
        self.relevance = ContextRelevance(limits: configuration.relevance)
        self.phraseBook = SlidePhraseBook(limits: configuration.phraseBook)
        (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(256))
    }

    // MARK: - Lệnh

    public func ingest(_ segment: TranscriptSegment) async {
        guard !resting else { return }
        if !segment.isFinal {
            continuation.yield(.partial(segment))
        }
        if configuration.stabilizer != nil {
            let now = seconds(clock.now)
            absorb(stabilizer.ingest(segment, now: now), at: now)
        } else if segment.isFinal {
            incoming += assembler.add(labelled(segment))
        }
        await processIncoming()
        applyRevisions()
    }

    /// Gọi 4 lần mỗi giây: cắt câu đang mở khi lặng (`flush`), huỷ lời gọi quá giờ, đưa dòng đã xong lên.
    public func tick() async {
        guard !resting else { return }
        let now = seconds(clock.now)
        if configuration.stabilizer != nil {
            absorb(stabilizer.flush(now: now), at: now)
            closeChunkedSentence(at: now)
        } else {
            incoming += assembler.flush(at: now)
        }
        expireCalls()
        await processIncoming()
        applyRevisions()
        advance()
    }

    // MARK: - Lớp chốt sớm và ngôn ngữ

    /// Gắn ngôn ngữ cho đoạn chốt chưa có nhãn (``CaptionLanguage/undetermined``) bằng ``LanguageGuesser``; chưa có
    /// căn cứ thì tiếng Việt.
    private func labelled(_ segment: TranscriptSegment) -> TranscriptSegment {
        var segment = segment
        if let speakerLanguage {
            segment.language = speakerLanguage
            if speakerLanguage == .vietnamese || speakerLanguage == .english {
                lastLanguage = speakerLanguage
            }
            return segment
        }
        let labelledEnglish = segment.language == .english
        let tracked = languages.label(segment.text)
        if let clear = Self.clearLanguage(segment.text) {
            // Chữ rõ thì theo chữ: bộ nhận dạng gắn nhãn theo cả lời hay để trống, bộ theo dõi giữ ngôn ngữ câu trước
            // (thử trên Mac 2026-12-02 và 12-03: "I will speak in" mang nhãn tiếng Việt, chiều Anh → Việt không chạy).
            segment.language = clear
        } else if segment.language == .undetermined {
            segment.language = Self.unmarkedEnglish(segment.text) ? .english : tracked ?? .vietnamese
        }
        // Quán tính theo người đang nói: đang tiếng Việt thì cụm ngắn tiếng Anh (tên chương trình, tên tổ chức) vẫn
        // thuộc câu tiếng Việt (Phuoc 2026-12-03: "người nói tiếng Việt phải nói cụm từ tiếng Anh như tên chương
        // trình, hoặc tên tổ chức... thì lại bị nhảy sang bảng dịch kia"). Bấm Người nói mới thì bỏ quán tính.
        // Nhãn tiếng Anh do bộ nhận dạng gắn thì giữ.
        if segment.language == .english, !labelledEnglish, lastLanguage == .vietnamese,
            !Self.switchesToEnglish(segment.text)
        {
            segment.language = .vietnamese
        }
        if segment.language == .vietnamese || segment.language == .english {
            lastLanguage = segment.language
        }
        return segment
    }

    /// Cụm đủ căn cứ để đổi từ tiếng Việt sang tiếng Anh: dài từ ``LanguageTracker/decisiveWords`` từ, hoặc có ít nhất
    /// hai từ chức năng tiếng Anh. Từ viết hoa giữa cụm là tên riêng, không tính (từ đầu cụm viết hoa vì đầu câu thì
    /// vẫn tính); danh xưng thường nằm trong tên (Church, God, Lord…) cũng không tính. "Global Leadership Summit",
    /// "Church of God" không đổi; "I will speak in", "Thank you" thì đổi.
    static func switchesToEnglish(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).map { $0.filter(\.isLetter) }.filter { !$0.isEmpty }
        if words.count >= LanguageTracker.decisiveWords { return true }
        var evidence = 0
        for (index, word) in words.enumerated() {
            let lower = word.lowercased()
            guard index == 0 || word == "I" || word.first?.isLowercase == true, !nameWords.contains(lower) else {
                continue
            }
            if LanguageGuesser.englishFunctionWords.contains(lower) { evidence += 1 }
        }
        return evidence >= 2
    }

    /// Từ hay nằm trong tên Hội Thánh, tổ chức, chương trình: không làm căn cứ đổi sang tiếng Anh.
    static let nameWords: Set<String> = ["church", "god", "lord", "jesus", "christ", "word", "people", "life", "love"]

    /// Lời chưa có nhãn, từ hai từ có chữ trở lên mà không từ nào mang dấu tiếng Việt: tiếng Anh. Bộ nhận dạng viết tiếng
    /// Việt có dấu đầy đủ, nên câu Việt hầu như luôn có từ mang dấu (thử trên Mac 2026-12-03: mọi đoạn đều "und", câu
    /// Anh ngắn như "North No." theo câu trước thành tiếng Việt, dịch sai chiều).
    static func unmarkedEnglish(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { $0.contains(where: \.isLetter) }
        return words.count >= 2 && !words.contains(where: ClaudeTranslator.isVietnameseWord)
    }

    /// Ngôn ngữ của `text` khi chữ cho căn cứ rõ: ít nhất ``clearEvidence`` điểm và gấp ba bên kia.
    static func clearLanguage(_ text: String) -> CaptionLanguage? {
        let score = LanguageGuesser.score(text)
        if score.english >= clearEvidence, score.english >= 3 * score.vietnamese { return .english }
        if score.vietnamese >= clearEvidence, score.vietnamese >= 3 * score.english { return .vietnamese }
        return nil
    }

    static let clearEvidence = 4.0

    /// Tiếng đệm (khoá so khớp: bỏ dấu, hoa thường, dấu câu) của tiếng Việt và tiếng Anh.
    static let fillerWords: Set<String> = [
        "a", "o", "u", "e", "um", "uhm", "umm", "uh", "uhh", "ah", "ahh", "oh", "er", "erm", "eh", "hm", "hmm", "mm",
        "ha", "uhhuh",
    ]

    /// Mọi từ của `text` đều là tiếng đệm (hoặc không có từ nào).
    static func isFiller(_ text: String) -> Bool {
        TextWords.pieces(text).map(TextWords.key).allSatisfy { $0.isEmpty || fillerWords.contains($0) }
    }

    /// Lặng ngần này giây sau cụm cuối, không còn từ chờ chốt: người nói đã ngưng, gửi câu đi dịch.
    static let chunkPause: TimeInterval = 0.3
    /// Câu chưa hết mà đã gom cụm quá ngần này giây (tính từ lúc cụm đầu tới) thì gửi đi dịch, giữ trễ thấp.
    static let maxChunkWait: TimeInterval = 3.5

    /// Gom các cụm chốt sớm thành trọn câu rồi mới dịch (thử trên Mac 2026-12-02: mỗi câu bị cắt 4 đến 6 cụm 1 đến 2
    /// giây, dịch riêng từng cụm nên vỡ nghĩa). Câu đóng khi: có dấu kết câu hay dấu phẩy sau đủ dài (bộ gom câu),
    /// người nói ngưng (``chunkPause``), hoặc gom quá ``maxChunkWait``.
    private func closeChunkedSentence(at now: TimeInterval) {
        guard assembler.isOpen, let since = openSince else { return }
        let paused = !stabilizer.hasPendingWords && now - (lastChunkAt ?? since) >= Self.chunkPause
        if paused || now - since >= Self.maxChunkWait {
            take(assembler.closeChunk(), at: now)
        }
        // `maxAge` của bộ gom câu đo từ đầu lời (cụm đầu tới muộn gần 2 giây) nên cắt câu quá sớm; ở đây chỉ còn là
        // đường lùi khi câu chờ địa chỉ Kinh Thánh đọc dở quá lâu.
        if assembler.isOpen, let since = openSince, now - since >= Self.maxChunkWait + Self.referenceGrace {
            take(assembler.flush(at: .greatestFiniteMagnitude, gap: false), at: now)
        }
    }

    /// Chờ thêm ngần này giây cho địa chỉ Kinh Thánh đọc dở ("Giăng đoạn 3" rồi "câu 16").
    static let referenceGrace: TimeInterval = 1.5

    /// Nhận các câu bộ gom vừa đóng; ghi lúc câu đang mở (nếu còn) bắt đầu.
    private func take(_ units: [SourceUnit], at now: TimeInterval) {
        incoming += units
        if !assembler.isOpen {
            openSince = nil
        } else if !units.isEmpty || openSince == nil {
            openSince = now
        }
    }

    /// Đưa kết quả của lớp chốt sớm vào bộ gom câu; câu đóng ở dấu kết câu, hoặc ở ``closeChunkedSentence(at:)``.
    private func absorb(_ outputs: [DraftStabilizer.Output], at now: TimeInterval) {
        for output in outputs {
            switch output {
            case .commit(let segment):
                take(assembler.add(labelled(segment)), at: now)
                lastChunkAt = now
            case .revise(let id, let text):
                revisions.append((id, text))
            }
        }
    }

    private func remember(_ unit: SourceUnit) {
        guard recentUnits[unit.id] == nil else { return }
        recentUnits[unit.id] = unit
        recentOrder.append(unit.id)
        if recentOrder.count > Self.maxRecentUnits {
            let oldest = recentOrder.removeFirst()
            recentUnits[oldest] = nil
            unitSlides[oldest] = nil
        }
    }

    /// Sự kiện sửa của lớp chốt sớm: dòng còn trên màn (hoặc đang chờ) thì thay tại chỗ: lời gốc đúng ngôn ngữ thay
    /// ngay, bản dịch máy dịch lại một lần; dòng đã trôi khỏi màn, dòng Kinh Thánh nguyên văn thì giữ.
    private func applyRevisions() {
        // Nhiều sự kiện sửa cho cùng một cụm: chỉ cái sau cùng có nghĩa.
        var latest: [UUID: Int] = [:]
        for (index, revision) in revisions.enumerated() { latest[revision.id] = index }
        let queued = revisions.enumerated().filter { latest[$0.element.id] == $0.offset }.map(\.element)
        revisions = []
        for (id, text) in queued {
            // Cụm còn chờ xử lý hoặc đang xử lý (chờ nguồn Kinh Thánh): giữ lại, áp sau khi xử lý xong.
            if processingUnitID == id || incoming.contains(where: { $0.segmentIDs.contains(id) }) {
                revisions.append((id, text))
                continue
            }
            guard let unit = recentUnits[id], unit.segmentIDs == [id] else {
                stats.revisionsSkipped += 1
                continue
            }
            // Bản dịch đầu còn đang chạy hoặc chưa lên khung ở một ngôn ngữ: chờ, áp khi dòng đã vào khung (dòng không
            // bao giờ tới thì việc dịch hết giờ hoặc lỗi, rồi sự kiện bị bỏ ở lượt sau).
            let pending = configuration.targets.contains { target in
                (tracks[target] ?? []).contains { job in job.units.contains { $0.id == id } }
            }
            if pending {
                revisions.append((id, text))
                continue
            }
            let targets = configuration.targets.filter { composer.contains(lineID: id, language: $0) }
            guard !targets.isEmpty else {
                stats.revisionsSkipped += 1
                continue
            }
            stats.revised += 1
            var revisedUnit = unit
            revisedUnit.text = text
            recentUnits[id] = revisedUnit
            for target in targets.sorted(by: { $0.rawValue < $1.rawValue }) {
                switch composer.origin(of: id, language: target) {
                case .passthrough:
                    composer.replace(lineID: id, language: target, text: text)
                case .machine:
                    retranslate(revisedUnit, target: target)
                case .prepared:
                    // Chữ sửa vẫn chính là dòng của trang: giữ bản dịch sẵn; không còn khớp thì dịch máy lại.
                    if let line = phraseBook.match(
                        text, language: revisedUnit.language, target: target, mode: relevance.mode),
                        let prepared = line.text
                    {
                        composer.replace(lineID: id, language: target, text: prepared)
                    } else {
                        stats.preparedRetracted += 1
                        retranslate(revisedUnit, target: target)
                    }
                case .scripture, nil:
                    continue
                }
            }
        }
    }

    /// Dịch lại một lần chữ đã sửa; lỗi, hết giờ, sai ngôn ngữ thì giữ dòng cũ.
    private func retranslate(_ unit: SourceUnit, target: CaptionLanguage) {
        guard !unit.text.isEmpty else {
            composer.replace(lineID: unit.id, language: target, text: "")
            return
        }
        let context = (history[unit.language] ?? []).filter { $0.id != unit.id }.suffix(TranslationRequest.maxContext)
        let request = TranslationRequest(
            text: unit.text, source: unit.language, target: target, context: context.map(\.text),
            glossary: glossaryMatches(in: unit.text, language: unit.language), slide: unitSlides[unit.id],
            speakerNote: speakerNote)
        let call = nextCall
        nextCall += 1
        let key = RevisionKey(lineID: unit.id, target: target)
        if let older = latestRevisionCall[key], let entry = revisionCalls.removeValue(forKey: older) {
            entry.task.cancel()
        }
        latestRevisionCall[key] = call
        let translator = self.translator
        let generation = self.generation
        let task = Task {
            let result: Result<String, any Error>
            do {
                result = .success(try await translator.translate(request))
            } catch {
                result = .failure(error)
            }
            self.completeRevision(call: call, generation: generation, request: request, unitID: unit.id, result: result)
        }
        revisionCalls[call] = (task, clock.now)
    }

    private func completeRevision(
        call: Int, generation: Int, request: TranslationRequest, unitID: UUID, result: Result<String, any Error>
    ) {
        guard revisionCalls.removeValue(forKey: call) != nil, generation == self.generation else { return }
        let key = RevisionKey(lineID: unitID, target: request.target)
        guard latestRevisionCall[key] == call else { return }
        latestRevisionCall[key] = nil
        guard case .success(let raw) = result, let text = try? TranslationOutput.validated(raw, for: request) else {
            stats.revisionsSkipped += 1
            return
        }
        composer.replace(lineID: unitID, language: request.target, text: text)
    }

    /// Áp sự kiện sửa của lớp chốt sớm chạy bên ngoài phiên (công cụ `caption-replay` cho bộ chốt sớm riêng chạy
    /// trước phiên): như sự kiện sửa của lớp chốt sớm trong phiên.
    public func revise(id: UUID, text: String) {
        guard !resting else { return }
        revisions.append((id, text))
        applyRevisions()
    }

    /// Địa chỉ Kinh Thánh trong câu. Có lớp chốt sớm: xét cả các từ cuối của câu trước cùng ngôn ngữ, chỉ giữ địa chỉ
    /// chạm tới chữ của câu này và chưa có trong riêng phần nối (``ReferenceTailDetector``).
    private func detectReferences(in unit: SourceUnit) -> [SpokenReference] {
        guard configuration.stabilizer != nil else {
            return detector.detect(in: unit.text, language: unit.language)
        }
        return referenceTails.detect(in: unit.text, language: unit.language)
    }

    /// Khung tại `clock.now`.
    public func frame() -> CaptionFrame {
        composer.frame(at: clock.now)
    }

    /// Dòng đang giữ lại hoặc tin cậy thấp, cho màn điều khiển.
    public func pending() -> [CaptionLanguage: [CaptionLine]] {
        composer.pending(at: clock.now)
    }

    public func block(lineID: UUID) {
        composer.block(lineID: lineID)
    }

    /// Đang chiếu bài hát: bỏ mọi đoạn tới, huỷ lời gọi đang chạy, xoá hàng chờ, giữ ngữ cảnh. Khung tự trống theo
    /// `clearAfterSilence`.
    public func setResting(_ resting: Bool) {
        guard resting != self.resting else { return }
        self.resting = resting
        if resting {
            dropWork(skippingOpenDrafts: true)
        }
    }

    public func update(_ configuration: CaptionSessionConfiguration) {
        let old = self.configuration
        self.configuration = configuration
        assembler.update(configuration.limits)
        if let limits = configuration.stabilizer {
            stabilizer.update(limits)
        } else if old.stabilizer != nil {
            // Tắt lớp chốt sớm: bỏ bản nháp đang giữ, để bật lại sau không chốt ra chữ cũ.
            stabilizer.reset()
            revisions.removeAll()
        }
        if configuration.layout != old.layout {
            composer = CaptionComposer(layout: configuration.layout, glossary: glossary)
        }
        if configuration.relevance != old.relevance {
            relevance = ContextRelevance(limits: configuration.relevance)
        }
        if configuration.phraseBook != old.phraseBook {
            cancelPreparations()
            phraseBook = SlidePhraseBook(limits: configuration.phraseBook)
        }
        if configuration.phraseBook != old.phraseBook || configuration.targets != old.targets
            || configuration.useSlideContext != old.useSlideContext
            || configuration.usePreparedLines != old.usePreparedLines || configuration.mode != old.mode
        {
            refreshPreparation()
        }
        for target in old.targets.subtracting(configuration.targets) {
            for job in tracks[target] ?? [] {
                if case .running(_, _, let call) = job.state { cancel(call) }
            }
            tracks[target] = nil
        }
        advance()
    }

    private func glossaryMatches(in text: String, language: CaptionLanguage) -> [GlossaryEntry] {
        (glossaryMatchers[language] ?? GlossaryMatcher(glossary, language: language)).matches(in: text)
    }

    /// Bối cảnh trang đang chiếu (TP.8), `nil` khi không có (bài hát, Kinh Thánh, media, trang trống). Dùng cho các
    /// câu sau, chỉ khi người giảng đang nói theo trang; đổi trang thì trở lại bám trang.
    public func update(slideContext: SlideContext?) {
        let cleaned = slideContext.flatMap { $0.isEmpty ? nil : $0 }
        guard cleaned != self.slideContext else { return }
        self.slideContext = cleaned
        relevance.reset(to: cleaned)
        refreshPreparation()
        startCalls()
    }

    /// Dịch sẵn đang bật: bối cảnh trang dùng được, chế độ dịch máy.
    private var preparesLines: Bool {
        configuration.useSlideContext && configuration.usePreparedLines && configuration.mode == .machine
    }

    /// Đặt lại hàng chờ dịch sẵn theo trang đang chiếu; tắt thì huỷ lời gọi đang chạy và bỏ dòng chờ.
    private func refreshPreparation() {
        if preparesLines {
            phraseBook.prepare(slideContext, targets: configuration.targets)
        } else {
            cancelPreparations()
            phraseBook.prepare(nil, targets: [])
        }
    }

    /// Bối cảnh gửi kèm các yêu cầu dịch của `unit`; ghi nhận cụm vào bộ nhận lúc nói tự do.
    private func attachedSlide(for unit: SourceUnit) -> SlideContext? {
        guard configuration.useSlideContext, let context = slideContext else { return nil }
        guard relevance.observe(unit, context: context) == .following else {
            stats.freeSpeechUnits += 1
            return nil
        }
        stats.slideContextUnits += 1
        unitSlides[unit.id] = context
        return context
    }

    /// Bảng thuật ngữ mới dùng cho các yêu cầu dịch từ câu sau; cách tách dòng đổi theo sau ``reset()``.
    public func update(glossary: Glossary) {
        self.glossary = glossary
    }

    /// Đổi người nói (người trực bấm khi trao mic): câu sau không mang ngữ cảnh và phong cách nói của người trước.
    /// Câu đang dịch, phụ đề trên màn giữ nguyên. Hai chiều thì mỗi ngôn ngữ vốn đã có ngữ cảnh riêng.
    public func newSpeaker() {
        history = [:]
        lastLanguage = nil
    }

    /// Gợi ý của hồ sơ người nói (TA.4): các câu từ nay dùng `language` thay cho bộ đoán ngôn ngữ (khi có), ghi chú
    /// `contextNote` đi kèm yêu cầu dịch ở khối `SPEAKER` (lời nhắc người dùng, không phá bộ đệm lời nhắc hệ thống).
    /// Gọi với hai `nil` để bỏ. Không gọi thì phiên chạy y như trước.
    public func setSpeakerHint(language: CaptionLanguage?, contextNote: String?) {
        speakerLanguage = language
        let note = contextNote?.trimmingCharacters(in: .whitespacesAndNewlines)
        speakerNote = note.flatMap { $0.isEmpty ? nil : String($0.prefix(SpeakerProfile.maxNote)) }
    }

    /// Xoá khung, hàng chờ, ngữ cảnh; huỷ lời gọi dịch đang chạy. Số liệu thống kê giữ nguyên.
    public func reset() {
        dropWork()
        composer = CaptionComposer(layout: configuration.layout, glossary: glossary)
        assembler = SentenceAssembler(limits: configuration.limits, glossary: glossary, detector: detector)
        languages = LanguageTracker()
        lastLanguage = nil
        lastChunkAt = nil
        openSince = nil
        referenceTails.reset()
        unitSlides = [:]
        relevance.reset(to: slideContext)
        recentUnits = [:]
        recentOrder = []
        history = [:]
        candidates = []
        shownScripture = [:]
        consecutiveFailures = 0
        consecutiveSuccesses = 0
        recentTranslationLatencies = []
        setHealth(.ok)
    }

    /// Kết thúc phiên: huỷ mọi lời gọi và đóng dòng sự kiện.
    public func finish() {
        dropWork()
        continuation.finish()
    }

    // MARK: - Câu

    struct RevisionKey: Hashable, Sendable {
        var lineID: UUID
        var target: CaptionLanguage
    }

    struct Job: Sendable {
        enum State: Sendable {
            case waiting(TranslationRequest)
            case running(TranslationRequest, startedAt: Date, call: Int)
            case done(CaptionLine?)
        }
        /// Các câu của việc này (nhiều câu khi gộp dồn ứ), theo thứ tự.
        var units: [SourceUnit]
        var state: State

        var first: SourceUnit { units[0] }
        var endTime: TimeInterval { units[units.count - 1].endTime }

        var isWaiting: Bool {
            if case .waiting = state { return true }
            return false
        }
    }

    /// Xử lý lần lượt các câu mới; lời gọi lồng (khi đang chờ nguồn Kinh Thánh) chỉ thêm vào hàng.
    private func processIncoming() async {
        guard !isProcessing else { return }
        isProcessing = true
        defer { isProcessing = false }
        while !incoming.isEmpty {
            let unit = incoming.removeFirst()
            await process(unit)
            advance()
        }
    }

    private func process(_ unit: SourceUnit) async {
        // Câu chỉ có tiếng đệm ("ờ", "à", "um"): không dịch, khỏi ra một câu vô nghĩa (Phuoc 2026-12-02).
        guard !Self.isFiller(unit.text) else { return }
        let generation = self.generation
        processingUnitID = unit.id
        defer { processingUnitID = nil }
        stats.units += 1
        remember(unit)
        continuation.yield(.unit(unit))

        // 1. Địa chỉ Kinh Thánh trong câu: nguyên văn bằng ngôn ngữ nguồn thành ứng viên cho các câu sau.
        let references = detectReferences(in: unit)
        for reference in references {
            let text = await scripture.text(for: reference.reference, language: unit.language)
            guard generation == self.generation else { return }
            guard let text else { continue }
            candidates.append(
                ScriptureCandidate(reference: reference.reference, spokenAt: unit.startTime, sourceText: text))
            continuation.yield(.scriptureDetected(reference.reference, at: unit.startTime))
        }
        candidates.removeAll { unit.startTime - $0.spokenAt > CaptionRouting.readingWindow }
        candidates = Array(candidates.suffix(Self.maxCandidates))
        let liveKeys = Set(candidates.map(ScriptureShownKey.init))
        for target in Array(shownScripture.keys) {
            shownScripture[target]?.formIntersection(liveKeys)
        }

        let context = (history[unit.language] ?? [])
            .filter { unit.startTime - $0.endTime <= Self.contextWindow }
            .suffix(TranslationRequest.maxContext).map(\.text)
        history[unit.language, default: []].append(unit)
        history[unit.language] = Array((history[unit.language] ?? []).suffix(TranslationRequest.maxContext))

        let slide = attachedSlide(for: unit)
        let segment = TranscriptSegment(
            id: unit.id, language: unit.language, text: unit.text, isFinal: true, startTime: unit.startTime,
            endTime: unit.endTime, confidence: unit.confidence)
        let targets = configuration.targets.sorted { $0.rawValue < $1.rawValue }
        for target in targets {
            // 2. Chọn cách làm.
            var action: CaptionPlan
            switch configuration.mode {
            case .interleaved:
                action = target == unit.language ? .passthrough : .skip
            case .machine:
                action = plan(
                    for: segment, target: target, policy: configuration.sameLanguagePolicy, references: references,
                    candidates: candidates)
            }
            // TP.8 lớp 2: câu chính là một dòng của trang đã dịch sẵn.
            if case .translate = action, preparesLines,
                let prepared = phraseBook.match(
                    unit.text, language: unit.language, target: target, mode: relevance.mode)
            {
                action = .prepared(prepared.id)
            }
            let request = TranslationRequest(
                text: unit.text, source: unit.language, target: target, context: Array(context),
                glossary: glossaryMatches(in: unit.text, language: unit.language), slide: slide,
                speakerNote: speakerNote)
            switch action {
            case .skip:
                continue
            case .passthrough:
                // 3. Lời gốc đã đúng ngôn ngữ đích.
                stats.passthrough += 1
                append(Job(units: [unit], state: .done(line(unit, text: unit.text, origin: .passthrough))), to: target)
            case .scripture(let reference):
                // 4. Nguyên văn bằng ngôn ngữ đích; thiếu bản dịch đích thì dịch máy. Đoạn đã hiện cho đích này thì
                // cụm đọc tiếp theo chỉ được phủ, không hiện lại (K1).
                let key = candidates.last { $0.reference == reference }.map(ScriptureShownKey.init)
                if let key, shownScripture[target]?.contains(key) == true {
                    stats.scriptureCovered += 1
                    append(Job(units: [unit], state: .done(nil)), to: target)
                    continue
                }
                let text = await scripture.text(for: reference, language: target)
                guard generation == self.generation else { return }
                if let text, !text.isEmpty, text.count <= CaptionRouting.maxScriptureCharacters,
                    configuration.targets.contains(target)
                {
                    stats.scripture += 1
                    let origin = CaptionOrigin.scripture(
                        translation: scripture.translationCode(for: target), reference: reference.canonical)
                    append(Job(units: [unit], state: .done(line(unit, text: text, origin: origin))), to: target)
                    if let key { shownScripture[target, default: []].insert(key) }
                } else {
                    append(Job(units: [unit], state: .waiting(request)), to: target)
                }
            case .prepared(let id):
                // 5a. Bản dịch sẵn: không gọi bộ dịch.
                if let text = phraseBook.line(id: id)?.text {
                    stats.preparedUsed += 1
                    append(Job(units: [unit], state: .done(line(unit, text: text, origin: .prepared))), to: target)
                } else {
                    append(Job(units: [unit], state: .waiting(request)), to: target)
                }
            case .translate:
                // 5. Dịch máy.
                append(Job(units: [unit], state: .waiting(request)), to: target)
            }
        }
    }

    private func append(_ job: Job, to target: CaptionLanguage) {
        guard configuration.targets.contains(target) else { return }
        tracks[target, default: []].append(job)
    }

    private func line(_ unit: SourceUnit, text: String, origin: CaptionOrigin) -> CaptionLine {
        CaptionLine(id: unit.id, text: text, origin: origin, readyAt: clock.now, confidence: unit.confidence)
    }

    // MARK: - Hàng chờ dịch

    /// Đưa dòng đã xong lên bộ ghép dòng đúng thứ tự (6), rồi gửi thêm yêu cầu nếu còn chỗ.
    private func advance() {
        let now = clock.now
        for target in Array(tracks.keys) {
            guard var jobs = tracks[target] else { continue }
            while let first = jobs.first, case .done(let line) = first.state {
                jobs.removeFirst()
                if let line {
                    composer.add(line, language: target, at: now)
                    record(latency: now.timeIntervalSince(origin) - first.endTime)
                }
            }
            tracks[target] = jobs
        }
        startCalls()
    }

    /// Gửi các yêu cầu đang chờ, câu cũ trước, trong giới hạn `maxConcurrentTranslations` chung.
    private func startCalls() {
        let now = clock.now
        let limit = max(1, configuration.maxConcurrentTranslations)
        while calls.count < limit {
            var next: (target: CaptionLanguage, index: Int, sequence: Int)?
            for (target, jobs) in tracks {
                guard let index = jobs.firstIndex(where: \.isWaiting) else { continue }
                let sequence = jobs[index].first.sequence
                let earlier = next.map { (sequence, target.rawValue) < ($0.sequence, $0.target.rawValue) } ?? true
                if earlier {
                    next = (target, index, sequence)
                }
            }
            guard let (target, index, _) = next, var jobs = tracks[target] else { break }
            mergeBacklog(&jobs, from: index)
            var job = jobs[index]
            guard case .waiting(let request) = job.state else { break }
            if now.timeIntervalSince(origin) - job.endTime > configuration.maxLateness {
                // 8. Đã quá trễ trước khi kịp gửi: không gọi bộ dịch.
                stats.droppedLate += 1
                job.state = .done(nil)
                jobs[index] = job
                tracks[target] = jobs
                continue
            }
            // Dịch sẵn chiếm chỗ: nhường ngay cho câu đang nói.
            if calls.count + preparationCalls.count >= limit {
                guard yieldPreparation() else { break }
            }
            let call = nextCall
            nextCall += 1
            job.state = .running(request, startedAt: now, call: call)
            stats.slideCharactersSent += request.slide?.characterCount ?? 0
            jobs[index] = job
            tracks[target] = jobs
            let translator = self.translator
            calls[call] = Task {
                let result: Result<String, any Error>
                do {
                    result = .success(try await translator.translate(request))
                } catch {
                    result = .failure(error)
                }
                self.complete(call: call, result: result)
            }
        }
        startPreparations(limit: limit)
    }

    /// Dịch sẵn dòng của trang bằng chỗ trống còn lại (TP.8 lớp 2), không bao giờ khi có câu đang chờ dịch.
    private func startPreparations(limit: Int) {
        guard preparesLines, !resting, let context = slideContext else { return }
        let hasWaiting = tracks.values.contains { $0.contains(where: \.isWaiting) }
        guard !hasWaiting else { return }
        while calls.count + preparationCalls.count < limit, let line = phraseBook.nextRequest() {
            let request = TranslationRequest(
                text: line.source, source: line.sourceLanguage, target: line.target,
                glossary: glossaryMatches(in: line.source, language: line.sourceLanguage), slide: context)
            stats.preparedRequests += 1
            stats.preparedCharactersSent += line.source.count + context.characterCount
            let call = nextCall
            nextCall += 1
            let translator = self.translator
            let task = Task {
                let result: Result<String, any Error>
                do {
                    result = .success(try await translator.translate(request))
                } catch {
                    result = .failure(error)
                }
                self.completePreparation(call: call, request: request, result: result)
            }
            preparationCalls[call] = (task, clock.now, line.id)
        }
    }

    /// Kết quả dịch sẵn. Lời gọi đã bị huỷ (nhường chỗ, quá hạn, dừng) thì bỏ qua.
    private func completePreparation(call: Int, request: TranslationRequest, result: Result<String, any Error>) {
        guard let entry = preparationCalls.removeValue(forKey: call) else { return }
        if case .success(let raw) = result, let text = try? TranslationOutput.validated(raw, for: request) {
            phraseBook.complete(entry.lineID, text: text)
            stats.preparedLines += 1
        } else {
            // Lỗi, trả rỗng, sai ngôn ngữ: dòng đó dịch máy như thường khi được nói. Không tính vào sức khoẻ phiên.
            phraseBook.complete(entry.lineID, text: nil)
            stats.preparedFailed += 1
        }
        startCalls()
    }

    /// Huỷ lời gọi dịch sẵn bắt đầu gần nhất, đưa dòng về hàng chờ. Không có lời gọi nào thì `false`.
    private func yieldPreparation() -> Bool {
        guard let (call, entry) = preparationCalls.max(by: { $0.value.startedAt < $1.value.startedAt }) else {
            return false
        }
        entry.task.cancel()
        preparationCalls[call] = nil
        phraseBook.requeue(entry.lineID)
        return true
    }

    /// Huỷ mọi lời gọi dịch sẵn; các dòng trở lại hàng chờ.
    private func cancelPreparations() {
        for entry in preparationCalls.values { entry.task.cancel() }
        preparationCalls = [:]
        phraseBook.requeueAll()
    }

    /// 10. Dồn ứ: từ `backlogMergeThreshold` câu chưa gửi thì gộp các câu chưa gửi liền nhau cùng ngôn ngữ nguồn.
    private func mergeBacklog(_ jobs: inout [Job], from index: Int) {
        guard jobs.filter(\.isWaiting).count >= configuration.backlogMergeThreshold,
            case .waiting(let request) = jobs[index].state
        else { return }
        var units = jobs[index].units
        var words = TextWords.pieces(request.text).count
        var end = index + 1
        // Chỉ gộp câu cùng bối cảnh trang (TP.8): câu hai bên một lần đổi trang không dịch chung bối cảnh trang cũ.
        while end < jobs.count, case .waiting(let next) = jobs[end].state, next.source == request.source,
            next.slide == request.slide
        {
            let count = jobs[end].units.reduce(0) { $0 + TextWords.pieces($1.text).count }
            guard words + count <= configuration.backlogMergeWords else { break }
            units += jobs[end].units
            words += count
            end += 1
        }
        guard end > index + 1 else { return }
        stats.merged += end - index - 1
        let text = units.map(\.text).joined(separator: " ")
        let merged = TranslationRequest(
            text: text, source: request.source, target: request.target, context: request.context,
            glossary: glossaryMatches(in: text, language: request.source), slide: request.slide,
            speakerNote: request.speakerNote)
        jobs.replaceSubrange(index..<end, with: [Job(units: units, state: .waiting(merged))])
    }

    /// Kết quả của một lời gọi. Lời gọi đã bị huỷ (hết giờ, đặt lại, nghỉ) thì bỏ qua.
    private func complete(call: Int, result: Result<String, any Error>) {
        guard calls.removeValue(forKey: call) != nil else { return }
        guard let (target, index) = locate(call: call), var jobs = tracks[target],
            case .running(let request, let startedAt, _) = jobs[index].state
        else {
            advance()
            return
        }
        let now = clock.now
        var job = jobs[index]
        switch result {
        case .failure:
            // 14. Lỗi bất kỳ của bộ dịch: như hết giờ.
            stats.failed += 1
            job.state = .done(nil)
            noteFailure()
        case .success(let raw):
            noteSuccess(latency: now.timeIntervalSince(startedAt))
            if now.timeIntervalSince(origin) - job.endTime > configuration.maxLateness {
                // 8. Quá trễ.
                stats.droppedLate += 1
                job.state = .done(nil)
            } else {
                do {
                    let text = try TranslationOutput.validated(raw, for: request)
                    stats.translated += 1
                    stats.glossaryMisses += TranslationOutput.glossaryMisses(in: text, for: request).count
                    job.state = .done(
                        CaptionLine(
                            id: job.first.id, text: text, origin: .machine, readyAt: now,
                            confidence: job.units.compactMap(\.confidence).min()))
                } catch TranslationOutputError.empty {
                    job.state = .done(nil)
                } catch {
                    // 9. Không bao giờ đưa chữ nguồn vào chỗ của ngôn ngữ đích.
                    stats.droppedInvalid += 1
                    job.state = .done(nil)
                }
            }
        }
        jobs[index] = job
        tracks[target] = jobs
        advance()
    }

    /// 7. Hết giờ: huỷ lời gọi, câu đó không có dòng ở ngôn ngữ đích này. Không thử lại.
    private func expireCalls() {
        let now = clock.now
        for (call, entry) in preparationCalls
        where now.timeIntervalSince(entry.startedAt) >= phraseBook.limits.prepareTimeout {
            entry.task.cancel()
            preparationCalls[call] = nil
            phraseBook.complete(entry.lineID, text: nil)
            stats.preparedFailed += 1
        }
        let timeout = configuration.translationTimeout
        for (call, entry) in revisionCalls where now.timeIntervalSince(entry.startedAt) >= timeout {
            entry.task.cancel()
            revisionCalls[call] = nil
            latestRevisionCall = latestRevisionCall.filter { $0.value != call }
            stats.revisionsSkipped += 1
        }
        for target in Array(tracks.keys) {
            guard var jobs = tracks[target] else { continue }
            for index in jobs.indices {
                guard case .running(_, let startedAt, let call) = jobs[index].state,
                    now.timeIntervalSince(startedAt) >= configuration.translationTimeout
                else { continue }
                cancel(call)
                stats.timedOut += 1
                jobs[index].state = .done(nil)
                noteFailure()
            }
            tracks[target] = jobs
        }
    }

    private func locate(call: Int) -> (CaptionLanguage, Int)? {
        for (target, jobs) in tracks {
            if let index = jobs.firstIndex(where: {
                if case .running(_, _, let id) = $0.state { return id == call }
                return false
            }) {
                return (target, index)
            }
        }
        return nil
    }

    private func cancel(_ call: Int) {
        calls.removeValue(forKey: call)?.cancel()
    }

    /// Huỷ mọi lời gọi, xoá hàng chờ và câu đang gom; việc đang dở của lần trước bỏ kết quả.
    /// `skippingOpenDrafts`: nghỉ khi chiếu bài hát; lời đang nói dở không đóng mà bỏ phần đã nghe, để lời nói tiếp
    /// sau lúc nghỉ vẫn lên phụ đề ngay (K9).
    private func dropWork(skippingOpenDrafts: Bool = false) {
        generation += 1
        for task in calls.values { task.cancel() }
        calls = [:]
        cancelPreparations()
        for entry in revisionCalls.values { entry.task.cancel() }
        revisionCalls = [:]
        latestRevisionCall = [:]
        revisions = []
        if skippingOpenDrafts {
            stabilizer.skipOpen()
        } else {
            stabilizer.reset()
        }
        tracks = [:]
        incoming = []
        assembler.reset()
    }

    // MARK: - Sức khoẻ

    private func record(latency: TimeInterval) {
        stats.latencies.append(latency)
        if stats.latencies.count > CaptionSessionStats.maxLatencies {
            stats.latencies.removeFirst(stats.latencies.count - CaptionSessionStats.maxLatencies)
        }
    }

    private func noteFailure() {
        consecutiveFailures += 1
        consecutiveSuccesses = 0
        updateHealth()
    }

    private func noteSuccess(latency: TimeInterval) {
        consecutiveSuccesses += 1
        consecutiveFailures = 0
        recentTranslationLatencies.append(latency)
        if recentTranslationLatencies.count > Self.healthWindow {
            recentTranslationLatencies.removeFirst(recentTranslationLatencies.count - Self.healthWindow)
        }
        updateHealth()
    }

    /// 12. `failing` sau 3 câu liên tiếp lỗi hoặc hết giờ, về sau 3 câu liên tiếp thành công; `slow` khi trung vị
    /// 10 độ trễ dịch gần nhất (từ lúc gửi tới lúc có kết quả) vượt 3 giây.
    private func updateHealth() {
        let next: CaptionSessionHealth
        if consecutiveFailures >= Self.healthStreak
            || (health == .failing && consecutiveSuccesses < Self.healthStreak)
        {
            next = .failing
        } else if Self.median(recentTranslationLatencies) > Self.slowMedian {
            next = .slow
        } else {
            next = .ok
        }
        setHealth(next)
    }

    private func setHealth(_ next: CaptionSessionHealth) {
        guard next != health else { return }
        health = next
        continuation.yield(.health(next))
    }

    static func median(_ values: [TimeInterval]) -> TimeInterval {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    private func seconds(_ date: Date) -> TimeInterval {
        date.timeIntervalSince(origin)
    }
}
