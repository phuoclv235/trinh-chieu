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
// Không đưa bản chép lời của buổi nhóm thật vào repo.

import CaptionWeb
import Foundation
import LiveCaption
import Scripture

let usage = """
    Cách dùng: caption-replay [--targets vi,en] [--mode machine|interleaved]
                              [--translator echo|table:<tệp json>|delay:<giây>]
                              [--bible <thư mục bibles>] [--glossary <tệp json>] [--sse vi|en|src]
                              [--stabilize] [--stats]
                              [tệp.jsonl]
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
        case "-h", "--help":
            print(usage)
            exit(0)
        default:
            if argument.hasPrefix("--") { fail("Không hiểu tham số \(argument).") }
            options.input = URL(fileURLWithPath: argument)
        }
        index += 1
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

// MARK: - Chạy

struct ReplayFrame: Encodable {
    var t: Double
    var lines: [String: [String]]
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
if let directory = options.bible {
    let store = BibleStore(directory: directory)
    let translations = (try? await store.translations()) ?? []
    var codes: [CaptionLanguage: String] = [:]
    for info in translations where codes[CaptionLanguage(rawValue: info.language)] == nil {
        codes[CaptionLanguage(rawValue: info.language)] = info.code
    }
    scripture = BibleDirectoryScripture(store: store, codes: codes)
} else {
    scripture = NoScripture()
}

let session = CaptionSession(
    configuration: CaptionSessionConfiguration(targets: options.targets, mode: options.mode),
    translator: translator, scripture: scripture, glossary: glossary, clock: clock, origin: origin)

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
    for _ in 0..<20 { await Task.yield() }
    await session.tick()
    let frame = await session.frame()
    guard frame != lastFrame else { return }
    lastFrame = frame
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
FileHandle.standardError.write(Data((report.joined(separator: "\n") + "\n").utf8))
