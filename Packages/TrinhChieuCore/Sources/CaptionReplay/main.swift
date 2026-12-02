// caption-replay: phát lại một bản chép lời qua CaptionSession, không chờ thời gian thật (TP.3a).
//
//   swift run --package-path Packages/TrinhChieuCore caption-replay [tham số] <tệp.jsonl>
//
// Vào: tệp JSONL, mỗi dòng một TranscriptSegment (không có tệp thì đọc stdin).
// Ra: JSONL các khung phụ đề trên stdout (mỗi lần khung đổi, kèm giây), bảng thống kê trên stderr.
// `--sse <vi|en|src>`: thay vào đó in đúng luồng SSE một người xem trang điện thoại nhận (TP.7).
// `--stabilize`: bật lớp chốt sớm bản nháp (TP.3b), nhịp 0,1 giây; thống kê thêm trễ chốt cụm và số lần sửa.
// Không đưa bản chép lời của buổi nhóm thật vào repo.

import CaptionWeb
import Foundation
import LiveCaption
import Scripture

let usage = """
    Cách dùng: caption-replay [--targets vi,en] [--mode machine|interleaved]
                              [--translator echo|table:<tệp json>|delay:<giây>]
                              [--bible <thư mục bibles>] [--glossary <tệp json>] [--sse vi|en|src]
                              [--stabilize]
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

let decoder = JSONDecoder()
var segments: [TranscriptSegment] = []
for (number, line) in String(decoding: inputData, as: UTF8.self).split(separator: "\n").enumerated() {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { continue }
    do {
        segments.append(try decoder.decode(TranscriptSegment.self, from: Data(trimmed.utf8)))
    } catch {
        fail("Dòng \(number + 1) không phải TranscriptSegment: \(error)")
    }
}
segments.sort { $0.endTime < $1.endTime }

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
    configuration: CaptionSessionConfiguration(
        targets: options.targets, mode: options.mode, stabilizer: options.stabilize ? .init() : nil),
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

/// Nhịp gọi `tick`: lớp chốt sớm cần nhịp 0,1 giây để đo độ ổn định của bản nháp.
let cadence = options.stabilize ? 0.1 : 0.25
var now: TimeInterval = 0
for segment in segments {
    while now + cadence < segment.endTime {
        now += cadence
        await step(to: now)
    }
    now = max(now, segment.endTime)
    clock.set(origin.addingTimeInterval(now))
    await session.ingest(segment)
    if viewer != nil, segment.isFinal {
        originals.append(CaptionLine(id: segment.id, text: segment.text, origin: .passthrough, readyAt: clock.now))
        originals = Array(originals.suffix(2))
        await hub.update(original: originals)
        await printSSE()
    }
    await step(to: now)
}
// Chạy thêm 15 giây giả cho câu cuối và các lời gọi còn dở.
for _ in 0..<Int((15 / cadence).rounded()) {
    now += cadence
    await step(to: now)
}

if viewer != nil {
    await hub.setStatus(.ended)
    await printSSE()
}

let stats = await session.stats
let stabilizerStats = await session.stabilizerStats()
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
if options.stabilize {
    let delays = stabilizerStats.commitDelays.sorted()
    func at(_ fraction: Double) -> String {
        guard !delays.isEmpty else { return "-" }
        return String(format: "%.2f s", delays[min(delays.count - 1, Int(Double(delays.count) * fraction))])
    }
    report.append("Cụm tự chốt          \(stabilizerStats.commits)")
    report.append("Đoạn chốt cho qua    \(stabilizerStats.passedThrough)")
    report.append("Sự kiện sửa          \(stabilizerStats.revisions)")
    report.append("Dòng sửa tại chỗ     \(stats.revised)")
    report.append("Sửa bị bỏ            \(stats.revisionsSkipped)")
    report.append("Trễ chốt trung vị    \(at(0.5))")
    report.append("Trễ chốt p95         \(at(0.95))")
}
FileHandle.standardError.write(Data((report.joined(separator: "\n") + "\n").utf8))
