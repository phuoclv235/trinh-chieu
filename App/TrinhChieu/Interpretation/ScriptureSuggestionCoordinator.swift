import AppKit
import CoreModel
import Foundation
import LiveCaption
import Observation
import Scripture
import os

private let suggestionLog = Logger(.caption, "ScriptureSuggestion")

/// Một thẻ gợi ý trên màn điều khiển: gợi ý của lõi kèm chữ câu (bản dịch mặc định) để người trực đọc lướt.
struct SuggestionCard: Identifiable, Equatable, Sendable {
    var suggestion: ScriptureSuggestion
    /// Chữ của câu theo bản dịch hiển thị; rỗng khi bản dịch không có câu đó.
    var text: String

    var id: UUID { suggestion.id }

    /// Nhãn loại trên thẻ (mẫu `design/live.html`, "Gợi ý câu").
    var kindTitle: String {
        if suggestion.kind == .paraphrase { return "Diễn ý" }
        if suggestion.level == .likely { return "Chưa chắc" }
        switch suggestion.kind {
        case .spokenReference: return String(localized: "Nghe địa chỉ")
        case .followUp: return String(localized: "Nói tiếp")
        case .quote: return String(localized: "Đọc nguyên văn")
        case .paraphrase: return String(localized: "Diễn ý")
        }
    }

    /// Lý do, hiện khi rê chuột lên thẻ.
    var reason: String {
        let heard = suggestion.heard.trimmingCharacters(in: .whitespacesAndNewlines)
        switch suggestion.kind {
        case .paraphrase:
            return heard.isEmpty
                ? String(localized: "AI đoán đoạn Mục sư đang diễn ý, đã so từ với nguyên văn")
                : UIText.s("AI đoán từ lời \u{201C}%@\u{201D}, đã so từ với nguyên văn", "\(heard)")
        case .quote:
            return suggestion.level == .likely
                ? String(localized: "Nghe đọc nguyên văn, có thể là câu này nhưng chưa chắc")
                : String(localized: "Nghe đọc nguyên văn câu này")
        case .followUp:
            return heard.isEmpty
                ? String(localized: "Nói tiếp từ câu trước")
                : UIText.s("Nói tiếp: nghe được \u{201C}%@\u{201D}", "\(heard)")
        case .spokenReference:
            return heard.isEmpty
                ? String(localized: "Nghe được địa chỉ câu") : UIText.s("Nghe được \u{201C}%@\u{201D}", "\(heard)")
        }
    }

    /// "4 giây", "1 phút".
    static func age(_ seconds: TimeInterval) -> String {
        let value = max(0, Int(seconds.rounded(.down)))
        return value < 60 ? UIText.s("%@ giây", "\(value)") : UIText.s("%@ phút", "\(value / 60)")
    }
}

/// Phần nặng của gợi ý câu, chạy ngoài luồng chính: giữ ``ScriptureSuggester``, nhận câu lời gốc theo đúng thứ tự,
/// tra chữ câu cho thẻ. Mọi lỗi chỉ làm mất gợi ý, không bao giờ ném ra ngoài.
actor SuggestionWorker {
    private var suggester: ScriptureSuggester
    private let origin: Date
    private var display: BibleTranslation?
    private var texts: [UUID: String] = [:]
    /// Tăng mỗi khi danh sách đổi, để luồng chính chỉ lấy lại khi cần.
    private(set) var version = 0
    /// Diễn ý (TA.1 PR 4): `nil` khi công tắc tắt. Cổng quyết câu nào được hỏi; nguyên văn kiểm theo bản dịch của
    /// đúng ngôn ngữ nói, không có thì bỏ.
    private var hinter: (any ScriptureHintRequesting)?
    private var gate = ParaphraseGate()
    private var spokenTranslations: [CaptionLanguage: BibleTranslation] = [:]
    /// Tăng khi `reset`, để trả lời của lời gọi cũ về muộn bị bỏ.
    private var paraphraseEpoch = 0

    init(limits: ScriptureSuggester.Limits, origin: Date) {
        suggester = ScriptureSuggester(limits: limits)
        self.origin = origin
    }

    private var now: TimeInterval { Date().timeIntervalSince(origin) }

    func configure(bounds: ScriptureBounds?, display: BibleTranslation?) {
        suggester.setBounds(bounds)
        self.display = display
    }

    func setIndex(_ index: VerseQuoteIndex?, for language: CaptionLanguage) {
        suggester.setIndex(index, for: language)
    }

    func configureParaphrase(
        hinter: any ScriptureHintRequesting, translations: [CaptionLanguage: BibleTranslation]
    ) {
        self.hinter = hinter
        spokenTranslations = translations
    }

    func observe(_ unit: SourceUnit) {
        let events = suggester.observe(unit)
        apply(events)
        guard let hinter else { return }
        let local = events.contains { event in
            if case .added(let suggestion) = event { return suggestion.unitID == unit.id }
            return false
        }
        guard case .ask(let text, _) = gate.consider(unit, hadLocalSuggestion: local, now: now) else { return }
        suggester.noteParaphraseAsked()
        let epoch = paraphraseEpoch
        // Không chờ ngay trong `observe`: câu sau vẫn được xét trong lúc lời gọi chạy (cổng chỉ cho một lời gọi).
        Task {
            let hints = await hinter.hints(for: text, language: unit.language)
            self.offerParaphrase(hints, text: text, unit: unit, epoch: epoch)
        }
    }

    private func offerParaphrase(_ hints: [ScriptureHint], text: String, unit: SourceUnit, epoch: Int) {
        guard epoch == paraphraseEpoch else { return }
        gate.finish()
        guard !hints.isEmpty else { return }
        let translation = spokenTranslations[unit.language]
        apply(
            suggester.offerParaphrase(
                hints, spoken: text, unitID: unit.id, language: unit.language, at: unit.endTime,
                verseText: { reference in
                    guard let translation, let verses = try? translation.verses(reference), !verses.isEmpty else {
                        return nil
                    }
                    return verses.map(\.text).joined(separator: " ")
                }))
    }

    func tick() {
        guard !suggester.suggestions.isEmpty else { return }
        apply(suggester.tick(now: now))
    }

    func noteOnAir(_ reference: ScriptureReference?) {
        apply(suggester.noteOnAir(reference, at: now))
    }

    func accept(_ id: UUID) {
        apply(suggester.accept(id, at: now))
    }

    func dismiss(_ id: UUID) {
        apply(suggester.dismiss(id, at: now))
    }

    func newSpeaker() {
        suggester.newSpeaker()
    }

    func reset() {
        suggester.reset()
        gate.reset()
        paraphraseEpoch &+= 1
        texts = [:]
        version &+= 1
    }

    /// Thẻ hiện tại, mới nhất trước.
    func cards() -> [SuggestionCard] {
        suggester.suggestions.map { SuggestionCard(suggestion: $0, text: texts[$0.id] ?? "") }
    }

    func stats() -> ScriptureSuggester.Stats { suggester.stats }

    private func apply(_ events: [ScriptureSuggestionEvent]) {
        guard !events.isEmpty else { return }
        for event in events {
            switch event {
            case .added(let suggestion), .updated(let suggestion):
                texts[suggestion.id] = text(for: suggestion.reference)
            case .removed(let id, _):
                texts[id] = nil
            }
        }
        version &+= 1
    }

    private func text(for reference: ScriptureReference) -> String {
        guard let display, let verses = try? display.verses(reference), !verses.isEmpty else { return "" }
        let joined = verses.prefix(6).map(\.text).joined(separator: " ")
        return joined.count > 240 ? String(joined.prefix(240)) + "…" : joined
    }
}

/// Gợi ý câu Kinh Thánh khi nghe lời giảng (TA.1), lớp mỏng trên luồng chính cho giao diện.
///
/// Gợi ý chỉ ở màn điều khiển, không bao giờ tự lên đầu ra: không có đường nào từ đây tới `ShowCommand` ngoài
/// ``goLive(_:environment:)`` do người trực bấm. Lỗi dựng chỉ mục chỉ tắt lớp dò câu đọc nguyên văn và hiện một cảnh báo
/// nhẹ; phiên dịch, phụ đề và trình chiếu chạy như thường.
@MainActor @Observable final class ScriptureSuggestionCoordinator {
    /// Đang nghe (phiên dịch Bật hoặc "Chỉ nghe để gợi ý câu"); tắt thì dải gợi ý ẩn.
    private(set) var isListening = false
    /// Chỉ nghe, không dịch: dòng nguồn của dải ghi khác.
    private(set) var listensOnly = false
    /// Mới nhất trước, tối đa 4.
    private(set) var cards: [SuggestionCard] = []
    /// Thẻ đang xem trước (bấm một lần).
    private(set) var picked: UUID?
    /// Địa chỉ cần đưa vào ô địa chỉ của tab Kinh Thánh; tab đọc rồi xoá.
    var previewReference: String?
    /// Mốc giây 0 của phiên nghe, để tính tuổi thẻ.
    private(set) var origin = Date()

    @ObservationIgnored private var worker: SuggestionWorker?
    @ObservationIgnored private var units: AsyncStream<SourceUnit>.Continuation?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// Chỉ mục đã dựng theo mã bản dịch; giữ qua các lần Bật để không dựng lại.
    @ObservationIgnored private var indexes: [String: VerseQuoteIndex] = [:]
    /// Mã bản dịch dựng chỉ mục thất bại và lúc thất bại: không thử lại liên tục, nhưng qua ``indexRetryAfter`` thì
    /// thử lại (Z26: một lần quá hạn lúc máy bận không được tắt hẳn dò câu tới khi mở lại app).
    @ObservationIgnored private var failedIndexes: [String: Date] = [:]
    /// Chỉ mục đang dựng theo mã bản dịch. Không huỷ khi Tắt: Bật lại giữa chừng thì chờ tiếp, không dựng lại từ đầu
    /// (Z26).
    @ObservationIgnored private var building: [String: Task<VerseQuoteIndex?, Never>] = [:]
    /// Sau ngần này giây kể từ lần dựng hỏng thì cho dựng lại.
    static let indexRetryAfter: TimeInterval = 600
    @ObservationIgnored private var lastOnAir: String?

    /// Hạn dựng chỉ mục một bản dịch; quá hạn thì tắt lớp dò câu đọc nguyên văn.
    nonisolated static let indexDeadline: Duration = .seconds(5)
    /// Đẩy danh sách về giao diện không quá 4 lần mỗi giây.
    static let pushInterval: Duration = .milliseconds(250)

    /// Bật gợi ý cho một lần nghe. Gọi lại khi đang nghe thì chỉ đổi chế độ hiển thị.
    func begin(
        environment: AppEnvironment, origin: Date, listensOnly: Bool, useQuotes: Bool = true,
        useParaphrase: Bool = false
    ) {
        self.listensOnly = listensOnly
        guard !isListening else { return }
        isListening = true
        self.origin = origin
        picked = nil
        cards = []
        lastOnAir = nil
        var limits = ScriptureSuggester.Limits()
        limits.useQuotes = useQuotes
        limits.useParaphrase = useParaphrase
        let worker = SuggestionWorker(limits: limits, origin: origin)
        self.worker = worker

        let (stream, continuation) = AsyncStream.makeStream(of: SourceUnit.self, bufferingPolicy: .bufferingNewest(64))
        units = continuation
        let codes = Self.translationCodes(environment)
        let display =
            environment.bibleTranslation(environment.settings.value.defaultTranslation)
            ?? codes[.vietnamese].flatMap(environment.bibleTranslation)
        let bySpoken = codes.compactMapValues { environment.bibleTranslation($0) }
        let boundsSource = bySpoken[.vietnamese] ?? display
        let warnings = environment.warnings

        // Câu lời gốc theo đúng thứ tự nhận (bản sửa của lớp chốt sớm cùng `id` phải tới sau bản cũ).
        tasks.append(
            Task(priority: .utility) {
                let bounds = boundsSource.map { ScriptureBounds(translation: $0) }
                await worker.configure(bounds: bounds, display: display)
                if useParaphrase {
                    let hinter = ClaudeScriptureHinter(transport: URLSessionTransport(), secrets: KeychainSecrets())
                    await worker.configureParaphrase(hinter: hinter, translations: bySpoken)
                }
                for await unit in stream {
                    await worker.observe(unit)
                }
            })
        // Dựng chỉ mục dò câu đọc nguyên văn ở nền; trong lúc dựng, địa chỉ nói rõ vẫn gợi ý được.
        if useQuotes {
            for (language, translation) in bySpoken {
                buildIndex(translation, language: language, worker: worker, warnings: warnings)
            }
        }
        // Nhịp đẩy về giao diện, gỡ thẻ quá hạn mỗi giây, theo dõi câu đang trên màn.
        tasks.append(
            Task { [weak self] in
                var shown = -1
                var ticks = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: Self.pushInterval)
                    guard let self, self.worker === worker else { return }
                    ticks += 1
                    if ticks % 4 == 0 { await worker.tick() }
                    self.followOnAir(environment, worker: worker)
                    let version = await worker.version
                    guard version != shown else { continue }
                    shown = version
                    let cards = await worker.cards()
                    guard self.worker === worker else { return }
                    self.cards = cards
                    if let picked = self.picked, !cards.contains(where: { $0.id == picked }) { self.picked = nil }
                }
            })
    }

    /// Đầu nhận câu lời gốc cho phiên đang chạy, để `InterpretationEngine.onUnit` gọi ngoài luồng chính.
    var unitSink: AsyncStream<SourceUnit>.Continuation? { units }

    /// Tắt phiên nghe: xoá gợi ý, mốc và trí nhớ chống lặp. Giữ chỉ mục đã dựng.
    func end() {
        guard isListening else { return }
        isListening = false
        listensOnly = false
        units?.finish()
        units = nil
        for task in tasks { task.cancel() }
        tasks = []
        if let worker {
            Task { await worker.reset() }
        }
        worker = nil
        cards = []
        picked = nil
    }

    // MARK: - Thao tác của người trực

    /// Bấm thẻ: mở câu trong tab Kinh Thánh để xem trước. LED không đổi.
    func preview(_ card: SuggestionCard, environment: AppEnvironment) {
        picked = card.id
        previewReference = card.suggestion.reference.canonical
        guard let code = Self.liveTranslation(environment) else { return }
        environment.send(.selectItem(.scripture(translation: code, reference: card.suggestion.reference.canonical)))
    }

    /// `Enter` hoặc bấm đúp: đưa câu lên màn bằng bản dịch mặc định, như `⌘Enter` ở tab Kinh Thánh.
    func goLive(_ card: SuggestionCard, environment: AppEnvironment) {
        guard let code = Self.liveTranslation(environment) else { return }
        let source = LiveSource.scripture(translation: code, reference: card.suggestion.reference.canonical)
        environment.send(.selectItem(source))
        environment.goToFirst()
        remove(card.id)
        if let worker {
            Task { await worker.accept(card.id) }
        }
    }

    /// Bỏ thẻ: câu này không gợi ý lại trong 10 phút.
    func dismiss(_ card: SuggestionCard) {
        remove(card.id)
        if let worker {
            Task { await worker.dismiss(card.id) }
        }
    }

    /// Người nói mới: quên mốc nghe được của người trước.
    func newSpeaker() {
        guard let worker else { return }
        Task { await worker.newSpeaker() }
    }

    /// `⌥G`: mở gợi ý mới nhất; đang xem trước đúng thẻ đó thì đưa lên màn. Trả về `false` khi không có thẻ nào.
    @discardableResult func quickPick(environment: AppEnvironment) -> Bool {
        guard let newest = cards.first else { return false }
        if picked == newest.id {
            goLive(newest, environment: environment)
        } else {
            preview(newest, environment: environment)
        }
        return true
    }

    /// Chỉ cho test: đặt thẻ mà không cần phiên nghe.
    func replaceCardsForTesting(_ cards: [SuggestionCard], listening: Bool = true) {
        self.cards = cards
        isListening = listening
    }

    private func remove(_ id: UUID) {
        cards.removeAll { $0.id == id }
        if picked == id { picked = nil }
    }

    // MARK: - Bản dịch

    /// Mã bản dịch cho từng ngôn ngữ lời nói: tiếng Việt là bản mặc định nếu là tiếng Việt, không thì `vi1925`, không
    /// thì bản tiếng Việt đầu tiên; tiếng Anh như bối cảnh dịch (`kjv` hay bản song ngữ tiếng Anh).
    static func translationCodes(_ environment: AppEnvironment) -> [CaptionLanguage: String] {
        let infos = environment.translations
        func isVietnamese(_ info: TranslationInfo) -> Bool { info.language.lowercased().hasPrefix("vi") }
        var codes: [CaptionLanguage: String] = [:]
        if let preferred = environment.settings.value.defaultTranslation,
            let info = infos.first(where: { $0.code == preferred }), isVietnamese(info)
        {
            codes[.vietnamese] = info.code
        } else if let info = infos.first(where: { $0.code.lowercased() == "vi1925" })
            ?? infos.first(where: isVietnamese)
        {
            codes[.vietnamese] = info.code
        }
        if let english = environment.englishTranslationCode { codes[.english] = english }
        return codes
    }

    /// Bản dịch lên màn: bản mặc định của tab Kinh Thánh.
    static func liveTranslation(_ environment: AppEnvironment) -> String? {
        let available = environment.translations
        if let preferred = environment.settings.value.defaultTranslation,
            available.contains(where: { $0.code == preferred })
        {
            return preferred
        }
        return available.first?.code
    }

    // MARK: - Chỉ mục dò câu đọc nguyên văn

    private func buildIndex(
        _ translation: BibleTranslation, language: CaptionLanguage, worker: SuggestionWorker, warnings: WarningCenter
    ) {
        let code = translation.info.code.lowercased()
        if let index = indexes[code] {
            tasks.append(Task { await worker.setIndex(index, for: language) })
            return
        }
        if let failed = failedIndexes[code], Date().timeIntervalSince(failed) < Self.indexRetryAfter { return }
        let build = building[code] ?? startBuild(translation, code: code, language: language, warnings: warnings)
        // Lần nghe này chỉ chờ kết quả; Tắt huỷ việc chờ, không huỷ việc dựng.
        tasks.append(
            Task {
                guard let index = await build.value, !Task.isCancelled else { return }
                await worker.setIndex(index, for: language)
            })
    }

    private func startBuild(
        _ translation: BibleTranslation, code: String, language: CaptionLanguage, warnings: WarningCenter
    ) -> Task<VerseQuoteIndex?, Never> {
        let name = translation.info.name
        let yields = Self.underMeetingLoad()
        let build = Task { [weak self] () -> VerseQuoteIndex? in
            let started = Date()
            let index = await Self.index(translation, language: language, yields: yields)
            guard let self else { return index }
            self.building[code] = nil
            let seconds = Date().timeIntervalSince(started)
            if let index {
                self.indexes[code] = index
                self.failedIndexes[code] = nil
                suggestionLog.notice(
                    "Chỉ mục dò câu \(code, privacy: .public): \(index.verseCount) câu, \(seconds, format: .fixed(precision: 2)) giây"
                )
            } else {
                self.failedIndexes[code] = Date()
                warnings.scriptureQuoteProblem =
                    UIText.s(
                        "Chưa dò được câu đọc nguyên văn: bản dịch %@ không đọc được. Địa chỉ nói rõ vẫn được gợi ý.",
                        "\(name)")
                suggestionLog.error(
                    "Không dựng được chỉ mục dò câu \(code, privacy: .public) sau \(seconds, format: .fixed(precision: 2)) giây; thử lại sau \(Int(Self.indexRetryAfter)) giây"
                )
            }
            return index
        }
        building[code] = build
        return build
    }

    /// Dựng ở nền ưu tiên thấp, tối đa ``indexDeadline``; quá hạn hay bản dịch hỏng thì `nil`.
    nonisolated static func index(
        _ translation: BibleTranslation, language: CaptionLanguage, yields: Bool,
        deadline: Duration = indexDeadline
    ) async -> VerseQuoteIndex? {
        let build = Task.detached(priority: .utility) { () -> VerseQuoteIndex? in
            let verses = YieldingVerses(base: translation.allVerses(), yields: yields)
            return VerseQuoteIndex(verses: verses, language: language)
        }
        let timer = Task {
            try? await Task.sleep(for: deadline)
        }
        return await withTaskGroup(of: VerseQuoteIndex?.self) { group in
            group.addTask { await build.value }
            group.addTask {
                await timer.value
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            timer.cancel()
            build.cancel()
            return first
        }
    }

    /// Có cuộc họp trên máy (phần mềm họp chạy hoặc Hệ thống đang trong phòng Zoom): dựng chỉ mục chậm lại, nhường
    /// máy cho hình và tiếng.
    private static func underMeetingLoad() -> Bool {
        MeetingLoadProbe.shared.current().hasMeeting
    }

    // MARK: - Câu đang trên màn

    /// Nguồn đang lên màn là Kinh Thánh thì thành mốc ("câu kế" tính từ đó) và gỡ thẻ trùng.
    private func followOnAir(_ environment: AppEnvironment, worker: SuggestionWorker) {
        let reference = Self.onAirReference(environment)
        let key = reference?.canonical
        guard key != lastOnAir else { return }
        lastOnAir = key
        if let reference { cards.removeAll { $0.suggestion.reference == reference } }
        Task { await worker.noteOnAir(reference) }
    }

    /// Địa chỉ của trang Kinh Thánh đang lên màn (nhãn trang nếu đọc được, không thì địa chỉ của cả mục).
    static func onAirReference(_ environment: AppEnvironment) -> ScriptureReference? {
        guard let state = environment.show?.state, state.layers[.slide] != nil, let live = state.live else {
            return nil
        }
        var itemReference: String?
        switch live.source {
        case .scripture(_, let reference):
            itemReference = reference
        case .planItem(let planID, let itemID):
            if case .scripture(let item)? = environment.library?.plans[planID]?.items.first(where: { $0.id == itemID })
            {
                itemReference = item.reference
            }
        default:
            return nil
        }
        let parser = ReferenceParser()
        if let sequence = environment.sequence(for: live.source), let index = sequence.index(of: live),
            sequence.slides.indices.contains(index), let label = sequence.slides[index].slide.label,
            case .reference(let reference) = parser.parse(label)
        {
            return reference
        }
        guard let itemReference, case .reference(let reference) = parser.parse(itemReference) else { return nil }
        return reference
    }
}

/// Câu của bản dịch, nhường máy mỗi 2 000 câu khi đang dưới tải họp.
private struct YieldingVerses: Sequence {
    let base: AnySequence<Verse>
    let yields: Bool

    func makeIterator() -> Iterator {
        Iterator(base: base.makeIterator(), yields: yields)
    }

    struct Iterator: IteratorProtocol {
        var base: AnySequence<Verse>.Iterator
        let yields: Bool
        var count = 0

        mutating func next() -> Verse? {
            count += 1
            if yields, count % 2_000 == 0 {
                Thread.sleep(forTimeInterval: 0.02)
            }
            return base.next()
        }
    }
}
