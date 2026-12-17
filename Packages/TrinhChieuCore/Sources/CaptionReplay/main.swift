// caption-replay: phát lại một bản chép lời qua CaptionSession, không chờ thời gian thật (TP.3a).
//
//   swift run --package-path Packages/TrinhChieuCore caption-replay [tham số] <tệp.jsonl>
//
// Vào: tệp JSONL, mỗi dòng một TranscriptSegment (không có tệp thì đọc stdin).
// Ra: JSONL các khung phụ đề trên stdout (mỗi lần khung đổi, kèm giây), bảng thống kê trên stderr.
// `--sse <vi|en|src>`: thay vào đó in đúng luồng SSE một người xem trang điện thoại nhận (TP.7).
// `--stabilize`: cho các đoạn qua DraftStabilizer (TP.3b) trước phiên; trường tuỳ chọn `receivedAt` của mỗi dòng là
// giây đoạn tới (đoạn chốt của Gemini tới muộn hơn `endTime` nhiều). `--stats` in thêm trễ chốt cụm, số cụm mỗi
// phút, số lần sửa và số địa chỉ Kinh Thánh bị lỡ so với chế độ TP.3a.
// `--plan <tệp json>` và `--slide-times <tệp>` (TP.8): chạy kèm trang chiếu. Tệp chương trình dạng
// `{"title": "...", "slides": [{"lines": ["..."], "notes": "...", "song": false}]}`; tệp mốc mỗi dòng
// `<giây> <chỉ số trang từ 0>` (dòng bắt đầu bằng # bỏ qua). In thêm tỉ lệ cụm nói tự do, số ký tự bối cảnh gửi đi
// và chi phí ước tính có và không có bối cảnh. `--no-prepared`: tắt dịch sẵn dòng của trang (TP.8 lớp 2) để so
// cấu hình "lớp 1 và 4" với "cả bốn lớp".
// `--zoom-url <mã API phụ đề>` (TP.6): gửi dòng phụ đề đã chốt vào nút CC của một cuộc họp Zoom thật, phát lại theo
// thời gian thật để thử tay. Ngôn ngữ gửi: tiếng Anh nếu có trong `--targets`, không thì ngôn ngữ đích đầu tiên. Mã
// chỉ đọc từ dòng lệnh, không lưu, không in ra.
// `--suggest <tệp ra>` (TA.1): cho các câu của phiên qua bộ gợi ý câu Kinh Thánh, ghi mỗi sự kiện gợi ý một dòng JSON.
// Có `--bible` thì kiểm địa chỉ và dò câu đọc nguyên văn theo bản dịch đầu tiên của mỗi ngôn ngữ. `--suggest-expect
// <tệp>`: tệp JSONL `{"at": giây, "reference": "Giăng 3:16", "kind": "spokenReference"}`, in số đúng, sót, thừa theo
// từng loại cùng thời gian dựng chỉ mục và thời gian xét mỗi câu. `--no-quotes`: tắt dò câu đọc nguyên văn.
// `--paraphrase` (TA.1 PR 4, cần `--suggest` và `--bible`): bật gợi ý diễn ý. `--key-env <tên biến>` thì hỏi Claude thật
// bằng khoá trong biến môi trường đó; không thì trả lời giả đọc từ `--hints <tệp.json>` (mảng
// `{"contains": "chữ trong câu", "refs": ["Luke 15:11"]}`), để chạy lại tất định.
// Không đưa bản chép lời của buổi nhóm thật vào repo.

import CaptionWeb
import CoreModel
import Foundation
import LiveCaption
import Scripture
import VietText

let usage = """
    Cách dùng: caption-replay [--targets vi,en] [--mode machine|interleaved]
                              [--translator echo|table:<tệp json>|delay:<giây>]
                              [--bible <thư mục bibles>] [--glossary <tệp json>] [--sse vi|en|src]
                              [--stabilize] [--stats] [--plan <tệp json> --slide-times <tệp>]
                              [--no-prepared] [--zoom-url <mã API phụ đề Zoom>]
                              [--suggest <tệp ra> [--suggest-expect <tệp>] [--no-quotes]
                               [--paraphrase [--key-env <biến>] [--hints <tệp json>]]] [tệp.jsonl]
           caption-replay --follow <bộ trình chiếu.json> (--transcript <bản chép.jsonl> --truth <mốc thật.json>
                              | --synthetic <hạt giống>) [--sweep] [--manual-only]
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n\n" + usage + "\n").utf8))
    exit(64)
}

// MARK: - Tham số

struct Options {
    var targets: Set<CaptionLanguage> = [.vietnamese, .english]
    var mode = InterpretationMode.machine
    var translator = "echo"
    var bible: URL?
    var glossary: URL?
    var input: URL?
    var sse: WebLanguage?
    var stabilize = false
    var stats = false
    var plan: URL?
    var slideTimes: URL?
    var prepared = true
    var zoom: ZoomCaptionEndpoint?
    var suggest: URL?
    var suggestExpect: URL?
    var quotes = true
    var paraphrase = false
    var keyEnv: String?
    var hints: URL?
}

func parseOptions(_ arguments: [String]) -> Options {
    var options = Options()
    var index = 0
    func value() -> String {
        index += 1
        guard index < arguments.count else { fail("Thiếu giá trị cho \(arguments[index - 1]).") }
        return arguments[index]
    }
    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "--targets":
            let codes = value().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            options.targets = Set(codes.filter { !$0.isEmpty }.map { CaptionLanguage(rawValue: $0) })
            if options.targets.isEmpty { fail("--targets cần ít nhất một ngôn ngữ.") }
        case "--mode":
            guard let mode = InterpretationMode(rawValue: value()) else {
                fail("--mode chỉ nhận machine hoặc interleaved.")
            }
            options.mode = mode
        case "--translator":
            options.translator = value()
        case "--bible":
            options.bible = URL(fileURLWithPath: value())
        case "--glossary":
            options.glossary = URL(fileURLWithPath: value())
        case "--sse":
            guard let language = WebLanguage(rawValue: value()) else {
                fail("--sse chỉ nhận vi, en hoặc src.")
            }
            options.sse = language
        case "--stabilize":
            options.stabilize = true
        case "--stats":
            options.stabilize = true
            options.stats = true
        case "--plan":
            options.plan = URL(fileURLWithPath: value())
        case "--slide-times":
            options.slideTimes = URL(fileURLWithPath: value())
        case "--no-prepared":
            options.prepared = false
        case "--zoom-url":
            do {
                options.zoom = try ZoomCaptionEndpoint(pasted: value())
            } catch {
                fail("--zoom-url: \(error)")
            }
        case "--suggest":
            options.suggest = URL(fileURLWithPath: value())
        case "--suggest-expect":
            options.suggestExpect = URL(fileURLWithPath: value())
        case "--no-quotes":
            options.quotes = false
        case "--paraphrase":
            options.paraphrase = true
        case "--key-env":
            options.keyEnv = value()
        case "--hints":
            options.hints = URL(fileURLWithPath: value())
        case "-h", "--help":
            print(usage)
            exit(0)
        default:
            if argument.hasPrefix("--") { fail("Không hiểu tham số \(argument).") }
            options.input = URL(fileURLWithPath: argument)
        }
        index += 1
    }
    if options.suggest == nil, options.suggestExpect != nil || !options.quotes || options.paraphrase {
        fail("--suggest-expect, --no-quotes và --paraphrase cần --suggest.")
    }
    if !options.paraphrase, options.keyEnv != nil || options.hints != nil {
        fail("--key-env và --hints cần --paraphrase.")
    }
    if (options.plan == nil) != (options.slideTimes == nil) {
        fail("--plan và --slide-times phải đi cùng nhau.")
    }
    return options
}

// MARK: - Đồng hồ giả

/// Đồng hồ giả: chỉ tiến khi công cụ gọi `advance`; `sleep` chờ tới khi đồng hồ qua hạn.
final class ReplayClock: CaptionClock, @unchecked Sendable {
    private struct Sleeper {
        var due: Date
        var continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
    private var current: Date
    private var sleepers: [Sleeper] = []

    init(_ start: Date) {
        current = start
    }

    var now: Date { locked { current } }

    func sleep(for seconds: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            locked {
                let due = current.addingTimeInterval(seconds)
                if due <= current {
                    continuation.resume()
                } else {
                    sleepers.append(Sleeper(due: due, continuation: continuation))
                }
            }
        }
    }

    func set(_ date: Date) {
        let due: [Sleeper] = locked {
            current = date
            let ready = sleepers.filter { $0.due <= date }
            sleepers.removeAll { $0.due <= date }
            return ready
        }
        for sleeper in due { sleeper.continuation.resume() }
    }
}

// MARK: - Bộ dịch và Kinh Thánh

/// Tra bản dịch theo chữ nguồn trong một tệp JSON `{ "chữ nguồn": "bản dịch" }`; không có thì báo lỗi.
struct TableTranslator: TextTranslating {
    struct Missing: Error {}
    var table: [String: String]

    func translate(_ request: TranslationRequest) async throws -> String {
        guard let text = table[request.text] else { throw Missing() }
        return text
    }
}

/// Nguyên văn từ thư mục `bibles/`: bản dịch đầu tiên (theo tên) có đúng mã ngôn ngữ.
struct BibleDirectoryScripture: ScriptureTextProviding {
    let store: BibleStore
    let codes: [CaptionLanguage: String]

    func text(for reference: ScriptureReference, language: CaptionLanguage) async -> String? {
        guard let code = codes[language], let translation = try? await store.open(code),
            let verses = try? translation.verses(reference), !verses.isEmpty
        else { return nil }
        return verses.map(\.text).joined(separator: " ")
    }

    func translationCode(for language: CaptionLanguage) -> String {
        codes[language] ?? language.rawValue
    }
}

struct NoScripture: ScriptureTextProviding {
    func text(for reference: ScriptureReference, language: CaptionLanguage) async -> String? { nil }
}

/// Đếm ký tự lời nhắc gửi đi (TP.8): phần bối cảnh trang và phần còn lại, để ước tính chi phí có và không có bối
/// cảnh.
final class PromptMeter: TextTranslating, @unchecked Sendable {
    let base: any TextTranslating
    private let lock = NSLock()
    private var counts = (requests: 0, prompt: 0, slide: 0, output: 0)

    init(_ base: any TextTranslating) {
        self.base = base
    }

    var totals: (requests: Int, prompt: Int, slide: Int, output: Int) {
        lock.lock()
        defer { lock.unlock() }
        return counts
    }

    /// Hàm đồng bộ bọc khoá: không khoá trong hàm async.
    private func record(_ request: TranslationRequest) {
        let prompt = TranslationPrompt.make(request)
        lock.lock()
        defer { lock.unlock() }
        counts.requests += 1
        counts.prompt += prompt.system.count + prompt.request.count
        counts.slide += prompt.slide.count
        counts.output += request.text.count
    }

    func translate(_ request: TranslationRequest) async throws -> String {
        record(request)
        return try await base.translate(request)
    }
}

// MARK: - Trang chiếu (TP.8)

struct ReplayPlan: Decodable {
    struct Page: Decodable {
        var lines: [String]
        var notes: String?
        var song: Bool?
    }
    var title: String?
    var slides: [Page]
}

/// Mốc đổi trang, theo giây tăng dần.
func loadSlides(
    _ options: Options
) -> (sequence: SlideSequence, title: String?, songs: Set<Int>, times: [(at: Double, index: Int)])? {
    guard let planURL = options.plan, let timesURL = options.slideTimes else { return nil }
    guard let data = try? Data(contentsOf: planURL), let plan = try? JSONDecoder().decode(ReplayPlan.self, from: data)
    else { fail("Không đọc được tệp chương trình \(planURL.path).") }
    guard let text = try? String(contentsOf: timesURL, encoding: .utf8) else {
        fail("Không đọc được tệp mốc đổi trang \(timesURL.path).")
    }
    var times: [(at: Double, index: Int)] = []
    for (number, line) in text.split(whereSeparator: \.isNewline).enumerated() {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
        let parts = trimmed.split(whereSeparator: \.isWhitespace)
        guard parts.count == 2, let at = Double(parts[0]), at.isFinite, let index = Int(parts[1]),
            plan.slides.indices.contains(index)
        else { fail("Dòng \(number + 1) của tệp mốc không phải \"<giây> <chỉ số trang>\".") }
        times.append((at, index))
    }
    times.sort { $0.at < $1.at }
    let slides = plan.slides.map { page in
        let elements = page.lines.enumerated().map { offset, line in
            let frame = PixelRect(x: 0, y: Double(offset) * 100, width: 1_000, height: 100)
            return Element.text(TextElement(frame: frame, text: line))
        }
        return SequencedSlide(
            slide: Slide(notes: page.notes ?? "", elements: elements), groupID: nil, groupLabel: nil, indexInGroup: 0,
            presentationID: nil)
    }
    let songs = Set(plan.slides.indices.filter { plan.slides[$0].song == true })
    let sequence = SlideSequence(
        source: .presentation(id: UUID(), arrangementID: nil), title: plan.title ?? "", slides: slides)
    return (sequence, plan.title, songs, times)
}

// MARK: - Chạy

struct ReplayFrame: Encodable {
    var t: Double
    var lines: [String: [String]]
}

if CommandLine.arguments.contains("--follow") {
    // TA.7: đo bộ dò theo lời hát, chế độ riêng không chạy phiên dịch.
    FollowCommand.run(Array(CommandLine.arguments.dropFirst()))
}
let options = parseOptions(Array(CommandLine.arguments.dropFirst()))

let inputData: Data
do {
    inputData = try options.input.map { try Data(contentsOf: $0) } ?? FileHandle.standardInput.readDataToEndOfFile()
} catch {
    fail("Không đọc được tệp vào: \(error.localizedDescription)")
}

/// Giây đoạn tới công cụ: trường `receivedAt` nếu có, không thì `endTime`.
struct Arrival: Decodable {
    var receivedAt: Double?
}

let decoder = JSONDecoder()
var arrivals: [(segment: TranscriptSegment, at: TimeInterval)] = []
for (number, line) in String(decoding: inputData, as: UTF8.self).split(separator: "\n").enumerated() {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { continue }
    do {
        let segment = try decoder.decode(TranscriptSegment.self, from: Data(trimmed.utf8))
        // Không chốt sớm thì giữ thứ tự theo giờ trong bản chép (`endTime`) như trước; `receivedAt` chỉ có nghĩa với
        // bản nháp.
        let received = (try? decoder.decode(Arrival.self, from: Data(trimmed.utf8)))?.receivedAt
        let arrival = options.stabilize ? received.flatMap { $0.isFinite ? $0 : nil } : nil
        let at = arrival ?? segment.endTime
        arrivals.append((segment, at.isFinite ? at : 0))
    } catch {
        fail("Dòng \(number + 1) không phải TranscriptSegment: \(error)")
    }
}
// Sắp xếp ổn định theo lúc tới.
arrivals = arrivals.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map { $0.element }
let segments = arrivals.map { $0.segment }

let origin = Date(timeIntervalSinceReferenceDate: 0)
let clock = ReplayClock(origin)

let translator: any TextTranslating
switch options.translator {
case "echo":
    translator = EchoTranslator()
case let value where value.hasPrefix("delay:"):
    guard let seconds = Double(value.dropFirst("delay:".count)), seconds >= 0 else {
        fail("--translator delay:<giây> cần một số không âm.")
    }
    translator = EchoTranslator(delay: seconds, clock: clock)
case let value where value.hasPrefix("table:"):
    let url = URL(fileURLWithPath: String(value.dropFirst("table:".count)))
    guard let data = try? Data(contentsOf: url), let table = try? decoder.decode([String: String].self, from: data)
    else { fail("Không đọc được bảng dịch \(url.path).") }
    translator = TableTranslator(table: table)
default:
    fail("--translator chỉ nhận echo, table:<tệp> hoặc delay:<giây>.")
}

var glossary = Glossary.standard
if let url = options.glossary {
    guard let data = try? Data(contentsOf: url), let decoded = try? decoder.decode(Glossary.self, from: data) else {
        fail("Không đọc được bảng thuật ngữ \(url.path).")
    }
    glossary = decoded
}

let scripture: any ScriptureTextProviding
var bibleStore: BibleStore?
var bibleCodes: [CaptionLanguage: String] = [:]
if let directory = options.bible {
    let store = BibleStore(directory: directory)
    let translations = (try? await store.translations()) ?? []
    for info in translations where bibleCodes[CaptionLanguage(rawValue: info.language)] == nil {
        bibleCodes[CaptionLanguage(rawValue: info.language)] = info.code
    }
    bibleStore = store
    scripture = BibleDirectoryScripture(store: store, codes: bibleCodes)
} else {
    scripture = NoScripture()
}

let meter = PromptMeter(translator)
let session = CaptionSession(
    configuration: CaptionSessionConfiguration(
        targets: options.targets, mode: options.mode, usePreparedLines: options.prepared),
    translator: meter, scripture: scripture, glossary: glossary, clock: clock, origin: origin)

let slides = loadSlides(options)

// MARK: - Gợi ý câu Kinh Thánh (TA.1)

/// Câu lời gốc của phiên, nhận từ luồng sự kiện ở nền, lấy ra theo thứ tự ở mỗi nhịp.
final class UnitInbox: @unchecked Sendable {
    private let lock = NSLock()
    private var units: [SourceUnit] = []

    func push(_ unit: SourceUnit) {
        lock.lock()
        defer { lock.unlock() }
        units.append(unit)
    }

    func drain() -> [SourceUnit] {
        lock.lock()
        defer { lock.unlock() }
        let taken = units
        units = []
        return taken
    }
}

struct SuggestionLine: Encodable {
    var type: String
    var t: Double
    var suggestion: ScriptureSuggestion?
    var id: UUID?
    var reason: String?
}

struct ExpectedSuggestion: Decodable {
    var at: Double
    var reference: String
    var kind: ScriptureSuggestion.Kind?
}

/// Trả lời giả cho gợi ý diễn ý: câu chứa `contains` (so không dấu) thì trả `refs`.
struct FileScriptureHints: ScriptureHintRequesting {
    struct Rule: Decodable {
        var contains: String
        var refs: [String]
    }
    var rules: [Rule]
    let parser = ReferenceParser()

    func hints(for text: String, language: CaptionLanguage) async -> [ScriptureHint] {
        let folded = VietText.foldLoose(text)
        guard let rule = rules.first(where: { folded.contains(VietText.foldLoose($0.contains)) }),
            let reply = try? JSONSerialization.data(withJSONObject: ["refs": rule.refs])
        else { return [] }
        return ScriptureHintPrompt.parse(String(decoding: reply, as: UTF8.self), parser: parser)
    }
}

var suggester = ScriptureSuggester()
var paraphraseGate = ParaphraseGate()
var hinter: (any ScriptureHintRequesting)?
var paraphraseTranslations: [CaptionLanguage: BibleTranslation] = [:]
var suggestionLines: [SuggestionLine] = []
var observeDurations: [Duration] = []
var indexReport: [String] = []
let unitInbox = UnitInbox()
var unitReader: Task<Void, Never>?
if options.suggest != nil {
    var limits = ScriptureSuggester.Limits()
    limits.useQuotes = options.quotes
    limits.useParaphrase = options.paraphrase
    suggester = ScriptureSuggester(limits: limits)
    if options.paraphrase {
        if let name = options.keyEnv {
            guard let key = ProcessInfo.processInfo.environment[name], !key.isEmpty else {
                fail("Biến môi trường \(name) chưa có khoá.")
            }
            hinter = ClaudeScriptureHinter(transport: URLSessionTransport(), secrets: StaticSecrets(["anthropic": key]))
        } else if let url = options.hints {
            guard let data = try? Data(contentsOf: url),
                let rules = try? JSONDecoder().decode([FileScriptureHints.Rule].self, from: data)
            else { fail("Không đọc được tệp --hints \(url.path).") }
            hinter = FileScriptureHints(rules: rules)
        } else {
            fail("--paraphrase cần --key-env hoặc --hints.")
        }
    }
    if let bibleStore {
        var boundsSet = false
        for language in [CaptionLanguage.vietnamese, .english] {
            guard let code = bibleCodes[language], let translation = try? await bibleStore.open(code) else { continue }
            paraphraseTranslations[language] = translation
            if !boundsSet {
                suggester.setBounds(ScriptureBounds(translation: translation))
                boundsSet = true
            }
            guard options.quotes else { continue }
            let started = ContinuousClock.now
            let index = VerseQuoteIndex(verses: translation.allVerses(), language: language)
            let elapsed = ContinuousClock.now - started
            suggester.setIndex(index, for: language)
            indexReport.append(
                "Chỉ mục \(code)".padding(toLength: 21, withPad: " ", startingAt: 0)
                    + "\(index?.verseCount ?? 0) câu, \(index?.byteCount ?? 0) byte, dựng \(elapsed)")
        }
    }
    let events = session.events
    let inbox = unitInbox
    unitReader = Task {
        for await event in events {
            if case .unit(let unit) = event { inbox.push(unit) }
        }
    }
}

/// Cho các câu mới qua bộ gợi ý và ghi sự kiện.
@MainActor func feedSuggester(at seconds: TimeInterval) async {
    guard options.suggest != nil else { return }
    let t = (seconds * 1000).rounded() / 1000
    var events: [ScriptureSuggestionEvent] = []
    for unit in unitInbox.drain() {
        let started = ContinuousClock.now
        let observed = suggester.observe(unit)
        observeDurations.append(ContinuousClock.now - started)
        events += observed
        guard let hinter else { continue }
        let local = observed.contains { event in
            if case .added(let suggestion) = event { return suggestion.unitID == unit.id }
            return false
        }
        guard case .ask(let text, _) = paraphraseGate.consider(unit, hadLocalSuggestion: local, now: seconds) else {
            continue
        }
        suggester.noteParaphraseAsked()
        let hints = await hinter.hints(for: text, language: unit.language)
        paraphraseGate.finish()
        let translation = paraphraseTranslations[unit.language]
        events += suggester.offerParaphrase(
            hints, spoken: text, unitID: unit.id, language: unit.language, at: unit.startTime,
            verseText: { reference in
                (try? translation?.verses(reference))?.map(\.text).joined(separator: " ")
            })
    }
    events += suggester.tick(now: seconds)
    for event in events {
        switch event {
        case .added(let suggestion):
            suggestionLines.append(SuggestionLine(type: "added", t: t, suggestion: suggestion))
        case .updated(let suggestion):
            suggestionLines.append(SuggestionLine(type: "updated", t: t, suggestion: suggestion))
        case .removed(let id, let reason):
            suggestionLines.append(SuggestionLine(type: "removed", t: t, id: id, reason: reason.rawValue))
        }
    }
}
var nextSlideChange = 0
var slideRevision = 0
/// Đưa bối cảnh của các mốc đổi trang đã tới vào phiên.
@MainActor func applySlideChanges(upTo seconds: TimeInterval) async {
    guard let slides else { return }
    while nextSlideChange < slides.times.count, slides.times[nextSlideChange].at <= seconds {
        let index = slides.times[nextSlideChange].index
        nextSlideChange += 1
        slideRevision += 1
        let context = SlideContextExtractor.context(
            sequence: slides.sequence, index: index, itemTitle: slides.title,
            kind: slides.songs.contains(index) ? .song : .generic, revision: slideRevision)
        await session.update(slideContext: context)
    }
}

// Phụ đề gốc của Zoom (TP.6): đồng hồ thật, gửi thật.
var zoomLanguage = CaptionLanguage.english
if !options.targets.contains(.english), let first = options.targets.sorted(by: { $0.rawValue < $1.rawValue }).first {
    zoomLanguage = first
}
let zoomSender: ZoomCaptionSender? = options.zoom.map { _ in ZoomCaptionSender(transport: URLSessionTransport()) }
if let zoomSender {
    await zoomSender.setLanguage(zoomLanguage)
    await zoomSender.setEndpoint(options.zoom)
    FileHandle.standardError.write(
        Data("Gửi phụ đề \(zoomLanguage.rawValue) tới \(options.zoom?.host ?? "-"), phát lại theo giờ thật.\n".utf8))
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
var lastFrame = CaptionFrame()

// Trang phụ đề (TP.7): một người xem nối từ đầu; lời gốc lấy từ các đoạn đã chốt, giữ 2 câu gần nhất như khung.
let hub = CaptionBroadcastHub(clock: clock)
var viewer: CaptionBroadcastHub.Subscription?
var originals: [CaptionLine] = []
if let language = options.sse, case .subscribed(let subscription) = await hub.subscribe(language: language) {
    viewer = subscription
    await hub.setStatus(.live)
}

/// In các sự kiện SSE đang chờ của người xem.
@MainActor func printSSE() async {
    guard let viewer else { return }
    for event in await hub.takePending(viewer) {
        FileHandle.standardOutput.write(Data(event.sse.utf8))
    }
}

/// Một nhịp 0,25 giây: thả lời gọi tới hạn, cho chúng chạy, rồi tick và ghi khung nếu đổi.
@MainActor func step(to seconds: TimeInterval) async {
    clock.set(origin.addingTimeInterval(seconds))
    await applySlideChanges(upTo: seconds)
    for _ in 0..<20 { await Task.yield() }
    await session.tick()
    await feedSuggester(at: seconds)
    let frame = await session.frame()
    guard frame != lastFrame else { return }
    lastFrame = frame
    await zoomSender?.update(frame: frame)
    if viewer != nil {
        await hub.update(frame: frame)
        await printSSE()
        return
    }
    var lines: [String: [String]] = [:]
    for (language, captionLines) in frame.lines { lines[language.rawValue] = captionLines.map(\.text) }
    if let data = try? encoder.encode(ReplayFrame(t: (seconds * 1000).rounded() / 1000, lines: lines)) {
        print(String(decoding: data, as: UTF8.self))
    }
}

/// Đưa một đoạn đã chốt vào phiên (và lời gốc của trang phụ đề).
@MainActor func deliver(_ segment: TranscriptSegment) async {
    await session.ingest(segment)
    if viewer != nil, segment.isFinal {
        originals.append(CaptionLine(id: segment.id, text: segment.text, origin: .passthrough, readyAt: clock.now))
        originals = Array(originals.suffix(2))
        await hub.update(original: originals)
        await printSSE()
    }
}

var stabilizer = DraftStabilizer(glossary: glossary)
var stabilizerStats = StabilizerStats()

/// Kết quả của bộ chốt sớm: ghi thống kê, đưa cụm vào phiên.
@MainActor func handle(_ outputs: [DraftStabilizer.Output], at seconds: TimeInterval) async {
    for output in outputs {
        stabilizerStats.record(output, at: seconds)
        switch output {
        case .commit(let segment):
            await deliver(segment)
        case .revise(let id, let text):
            await session.revise(id: id, text: text)
            // Lời gốc trên trang phụ đề cũng đổi theo (chữ rỗng: bỏ dòng).
            if viewer != nil, let index = originals.firstIndex(where: { $0.id == id }) {
                if text.isEmpty {
                    originals.remove(at: index)
                } else {
                    originals[index].text = text
                }
                await hub.update(original: originals)
                await printSSE()
            }
        }
    }
}

/// Nhịp của bộ chốt sớm: 100 ms; phiên vẫn tick mỗi 0,25 giây.
let tickInterval = options.stabilize ? 0.1 : 0.25
var now: TimeInterval = 0
@MainActor func advance(to seconds: TimeInterval) async {
    if zoomSender != nil {
        try? await Task.sleep(nanoseconds: UInt64((seconds - now) * 1_000_000_000))
    }
    now = seconds
    if options.stabilize {
        clock.set(origin.addingTimeInterval(now))
        await handle(stabilizer.flush(now: now), at: now)
    }
    await step(to: now)
}

for (segment, at) in arrivals {
    while now + tickInterval < at {
        await advance(to: now + tickInterval)
    }
    now = max(now, at)
    clock.set(origin.addingTimeInterval(now))
    await applySlideChanges(upTo: now)
    if options.stabilize {
        stabilizerStats.observe(segment, at: now)
        await handle(stabilizer.ingest(segment, now: now), at: now)
    } else {
        await deliver(segment)
    }
    await step(to: now)
}
// Chạy thêm 15 giây giả cho câu cuối và các lời gọi còn dở.
for _ in 0..<Int((15 / tickInterval).rounded()) {
    await advance(to: now + tickInterval)
}

if viewer != nil {
    await hub.setStatus(.ended)
    await printSSE()
}

// Chờ phụ đề Zoom gửi nốt (tối đa 15 giây thật).
var zoomReport: [String] = []
if let zoomSender {
    for _ in 0..<150 {
        guard await zoomSender.pending > 0 else { break }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }
    let zoomStats = await zoomSender.stats
    let zoomStatus = await zoomSender.status
    zoomReport = [
        "Zoom: dòng gửi được  \(zoomStats.sent) (thử lại \(zoomStats.retries), quá tuổi \(zoomStats.droppedStale))",
        "Zoom: trạng thái     \(zoomStatus)",
    ]
    await zoomSender.setEndpoint(nil)
}

let stats = await session.stats
await session.finish()
let sortedLatencies = stats.latencies.sorted()
@MainActor func percentile(_ fraction: Double) -> String {
    guard !sortedLatencies.isEmpty else { return "-" }
    let index = min(sortedLatencies.count - 1, Int((Double(sortedLatencies.count - 1) * fraction).rounded()))
    return String(format: "%.2f s", sortedLatencies[index])
}
let summary = [
    ("Đoạn vào", segments.count), ("Câu", stats.units), ("Dòng dịch máy", stats.translated),
    ("Dòng Kinh Thánh", stats.scripture), ("Dòng giữ nguyên", stats.passthrough), ("Lỗi bộ dịch", stats.failed),
    ("Hết giờ", stats.timedOut), ("Bỏ vì trễ", stats.droppedLate), ("Bỏ vì không hợp lệ", stats.droppedInvalid),
    ("Câu được gộp", stats.merged), ("Thiếu thuật ngữ", stats.glossaryMisses),
]
var report = summary.map { "\($0.0.padding(toLength: 20, withPad: " ", startingAt: 0)) \($0.1)" }
report.append("Độ trễ trung vị      \(percentile(0.5))")
report.append("Độ trễ p95           \(percentile(0.95))")
if options.stats {
    report += stabilizerStats.report(finals: segments.filter(\.isFinal), duration: max(now - 15, 1))
}
if slides != nil {
    let observed = stats.slideContextUnits + stats.freeSpeechUnits
    let freeShare = observed == 0 ? 0 : Double(stats.freeSpeechUnits) / Double(observed) * 100
    // Ước tính thô: 4 ký tự một token, giá của model mặc định, chưa trừ phần đọc từ lưu đệm.
    let prices = ClaudeTranslatorConfiguration.prices(for: ClaudeTranslatorConfiguration.haiku)
    let totals = meter.totals
    func cost(_ inputCharacters: Int) -> String {
        let usd = (Double(inputCharacters) * prices.input + Double(totals.output) * prices.output) / 4 / 1_000_000
        return String(format: "%.4f USD", usd)
    }
    let share = String(format: "%.1f%%", freeShare)
    report.append("Cụm nói tự do        \(share) (\(stats.freeSpeechUnits)/\(observed))")
    report.append("Ký tự bối cảnh gửi   \(stats.slideCharactersSent)")
    report.append("Chi phí không bối cảnh \(cost(totals.prompt))")
    report.append("Chi phí có bối cảnh    \(cost(totals.prompt + totals.slide))")
    report.append(
        "Dòng dịch sẵn        \(stats.preparedLines) (gửi \(stats.preparedRequests), lỗi \(stats.preparedFailed))")
    report.append("Câu dùng dịch sẵn    \(stats.preparedUsed) (rút lại \(stats.preparedRetracted))")
    report.append("Ký tự dịch sẵn gửi   \(stats.preparedCharactersSent)")
}
report += zoomReport
if let url = options.suggest {
    for _ in 0..<50 { await Task.yield() }
    await feedSuggester(at: now)
    unitReader?.cancel()
    let lineEncoder = JSONEncoder()
    lineEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let body = suggestionLines.compactMap { line in
        (try? lineEncoder.encode(line)).map { String(decoding: $0, as: UTF8.self) }
    }.joined(separator: "\n")
    do {
        try Data((body.isEmpty ? "" : body + "\n").utf8).write(to: url)
    } catch {
        fail("Không ghi được tệp gợi ý \(url.path): \(error.localizedDescription)")
    }
    report += indexReport
    let sortedObserve = observeDurations.sorted()
    let medianObserve = sortedObserve.isEmpty ? Duration.zero : sortedObserve[sortedObserve.count / 2]
    let largestObserve = sortedObserve.last ?? .zero
    report.append(
        "Gợi ý: câu xét       \(observeDurations.count), trung vị \(medianObserve), lớn nhất \(largestObserve)")
    let added = suggestionLines.compactMap { $0.type == "added" ? $0.suggestion : nil }
    let updatedCount = suggestionLines.filter { $0.type == "updated" }.count
    report.append("Gợi ý: thêm          \(added.count) (cập nhật \(updatedCount))")
    if options.paraphrase {
        let stats = suggester.stats
        report.append(
            "Gợi ý diễn ý         hỏi \(stats.paraphraseAsked), ra thẻ \(stats.paraphraseOffered), "
                + "bỏ \(stats.paraphraseRejected)")
    }
    if let expectURL = options.suggestExpect {
        guard let text = try? String(contentsOf: expectURL, encoding: .utf8) else {
            fail("Không đọc được tệp gợi ý mong đợi \(expectURL.path).")
        }
        var expected: [ExpectedSuggestion] = []
        for (number, line) in text.split(whereSeparator: \.isNewline).enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            guard let item = try? decoder.decode(ExpectedSuggestion.self, from: Data(trimmed.utf8)) else {
                fail("Dòng \(number + 1) của tệp mong đợi không đúng dạng.")
            }
            expected.append(item)
        }
        // Một gợi ý khớp một dòng mong đợi khi cùng địa chỉ (tên gốc hoặc sau khi nối dải) và tới trong 15 giây sau.
        var used = Set<UUID>()
        var hits: [String: Int] = [:]
        var misses: [String: Int] = [:]
        for item in expected {
            let kind = item.kind?.rawValue ?? "any"
            let match = suggestionLines.first { line in
                guard let suggestion = line.suggestion, !used.contains(suggestion.id), line.t >= item.at - 1,
                    line.t <= item.at + 15
                else { return false }
                return suggestion.reference.canonical == item.reference
                    && (item.kind == nil || item.kind == suggestion.kind)
            }
            if let suggestion = match?.suggestion {
                used.insert(suggestion.id)
                hits[kind, default: 0] += 1
            } else {
                misses[kind, default: 0] += 1
            }
        }
        let extra = added.filter { !used.contains($0.id) }
        var extraByKind: [String: Int] = [:]
        for suggestion in extra { extraByKind[suggestion.kind.rawValue, default: 0] += 1 }
        for kind in Set(hits.keys).union(misses.keys).union(extraByKind.keys).sorted() {
            let hit = hits[kind] ?? 0
            let miss = misses[kind] ?? 0
            let more = extraByKind[kind] ?? 0
            let precision = hit + more == 0 ? "-" : String(format: "%.0f%%", Double(hit) / Double(hit + more) * 100)
            let recall = hit + miss == 0 ? "-" : String(format: "%.0f%%", Double(hit) / Double(hit + miss) * 100)
            report.append(
                "Gợi ý \(kind)".padding(toLength: 21, withPad: " ", startingAt: 0)
                    + "đúng \(hit), sót \(miss), thừa \(more), chính xác \(precision), phủ \(recall)")
        }
    }
}
FileHandle.standardError.write(Data((report.joined(separator: "\n") + "\n").utf8))
