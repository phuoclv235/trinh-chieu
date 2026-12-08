import Foundation
import Testing

@testable import LiveCaption

/// Bộ dịch giả cho kịch bản ngẫu nhiên: mỗi lời gọi được hạt giống quyết định trả ngay, trả sau một khoảng thời gian
/// giả, ném lỗi, hay trả kết quả hỏng (rỗng, quá dài). Lời gọi chờ được thả khi đồng hồ giả qua hạn.
actor RandomTranslator: TextTranslating {
    struct Waiting {
        var due: Date
        var request: TranslationRequest
        var continuation: CheckedContinuation<String, any Error>
        var id: Int
    }

    private var generator: SeededGenerator
    private var waiting: [Waiting] = []
    private var cancelledEarly = Set<Int>()
    private var nextID = 0
    let clock: FakeCaptionClock
    private(set) var started = 0
    private(set) var finished = 0
    /// Mọi kết quả đã trả (để kiểm dòng dịch máy là một phần chữ của bộ dịch, kể cả khi bị tách dòng).
    private(set) var outputs: [String] = []

    init(seed: UInt64, clock: FakeCaptionClock) {
        generator = SeededGenerator(state: seed)
        self.clock = clock
    }

    func translate(_ request: TranslationRequest) async throws -> String {
        started += 1
        defer { finished += 1 }
        let roll = Int.random(in: 0..<20, using: &generator)
        switch roll {
        case 0: throw ScriptedTranslator.Failure()
        case 1: return ""
        case 2:
            // Quá dài so với câu ngắn thì bị loại; câu dài thì vẫn hợp lệ nên ghi lại như mọi kết quả khác.
            let text = "[\(request.target.rawValue)] " + String(repeating: "garbage ", count: 40)
            outputs.append(text)
            return text
        case 3..<10:
            let text = EchoTranslator.echo(request)
            outputs.append(text)
            return text
        default:
            let delay = Double.random(in: 0.2...6, using: &generator)
            let due = clock.now.addingTimeInterval(delay)
            let id = nextID
            nextID += 1
            let text = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, any Error>) in
                    if cancelledEarly.remove(id) != nil {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        waiting.append(Waiting(due: due, request: request, continuation: continuation, id: id))
                    }
                }
            } onCancel: {
                Task { await self.cancel(id) }
            }
            return text
        }
    }

    private func cancel(_ id: Int) {
        if let index = waiting.firstIndex(where: { $0.id == id }) {
            waiting.remove(at: index).continuation.resume(throwing: CancellationError())
        } else {
            cancelledEarly.insert(id)
        }
    }

    /// Thả các lời gọi đã tới hạn theo đồng hồ giả.
    func releaseDue() {
        let now = clock.now
        let due = waiting.filter { $0.due <= now }
        waiting.removeAll { $0.due <= now }
        for item in due {
            let text = EchoTranslator.echo(item.request)
            outputs.append(text)
            item.continuation.resume(returning: text)
        }
    }

    var waitingCount: Int { waiting.count }
    var allFinished: Bool { finished == started }
}

@Suite("Phiên phụ đề: tính chất")
struct CaptionSessionPropertyTests {
    static let vietnamese = [
        "Chúa", "yêu", "thương", "anh", "em", "Hội", "Thánh", "cầu", "nguyện", "ân", "điển", "và", "của", "lời",
    ]
    static let english = ["God", "loves", "the", "church", "we", "pray", "grace", "and", "word", "of"]
    static let endings = ["", "", "", ",", ".", "?", "!"]

    @Test("300 kịch bản ngẫu nhiên: dòng không đổi chữ, lên đúng thứ tự câu, chữ tiếng đích không phải chữ nguồn")
    func randomScenarios() async {
        var generator = SeededGenerator(state: 0x3A_7E57)
        for scenario in 0..<300 {
            let clock = FakeCaptionClock()
            let translator = RandomTranslator(seed: UInt64(scenario) &* 7919 &+ 17, clock: clock)
            let mode: InterpretationMode = scenario % 7 == 0 ? .interleaved : .machine
            var configuration = CaptionSessionConfiguration(targets: [.vietnamese, .english], mode: mode)
            configuration.maxConcurrentTranslations = Int.random(in: 1...3, using: &generator)
            let session = CaptionSession(
                configuration: configuration, translator: translator, scripture: FakeScripture(),
                glossary: .standard, clock: clock, origin: Clock.origin)

            var shownText: [CaptionLanguage: [UUID: String]] = [:]
            /// Dòng theo thứ tự lần đầu lên khung, mỗi tiếng.
            var appearances: [CaptionLanguage: [CaptionLine]] = [:]
            var violations: [String] = []

            func observe() async {
                let frame = await session.frame()
                for (language, lines) in frame.lines {
                    for line in lines {
                        if let previous = shownText[language]?[line.id], previous != line.text {
                            violations.append("dòng \(line.id) đổi chữ")
                        }
                        if shownText[language]?[line.id] == nil {
                            appearances[language, default: []].append(line)
                        }
                        shownText[language, default: [:]][line.id] = line.text
                    }
                }
            }

            let eventsTask = Task {
                var units: [SourceUnit] = []
                for await event in session.events {
                    if case .unit(let unit) = event { units.append(unit) }
                }
                return units
            }

            var time: TimeInterval = 0
            for _ in 0..<Int.random(in: 3...25, using: &generator) {
                let language: CaptionLanguage = Bool.random(using: &generator) ? .vietnamese : .english
                let vocabulary = language == .vietnamese ? Self.vietnamese : Self.english
                let words = (0..<Int.random(in: 1...10, using: &generator)).map { _ in
                    vocabulary.randomElement(using: &generator)! + Self.endings.randomElement(using: &generator)!
                }
                let duration = Double.random(in: 0.3...2.5, using: &generator)
                let segment = TranscriptSegment(
                    language: language, text: words.joined(separator: " "), isFinal: true, startTime: time,
                    endTime: time + duration)
                // Đi từng nhịp 0,25 giây tới cuối đoạn.
                while clock.seconds + 0.25 < time + duration {
                    clock.advance(0.25)
                    await translator.releaseDue()
                    await session.tick()
                    await observe()
                }
                clock.set(time + duration)
                await session.ingest(segment)
                await session.tick()
                await observe()
                time += duration + Double.random(in: 0...1.5, using: &generator)
            }
            // Chạy tiếp 20 giây giả để mọi lời gọi xong hoặc hết giờ.
            for _ in 0..<80 {
                clock.advance(0.25)
                await translator.releaseDue()
                for _ in 0..<5 { await Task.yield() }
                await session.tick()
                await observe()
            }
            // Bảng id dòng tới câu sinh ra nó lấy từ sự kiện.
            await session.finish()
            let outputs = await translator.outputs
            var units: [UUID: SourceUnit] = [:]
            for unit in await eventsTask.value {
                for index in 0..<12 { units[CaptionComposer.partID(unit.id, index: index)] = unit }
            }
            for (language, lines) in appearances {
                var last = -1
                for line in lines {
                    guard let unit = units[line.id] else {
                        violations.append("dòng không ứng với câu nào")
                        continue
                    }
                    if unit.sequence < last { violations.append("dòng lên sai thứ tự ở \(language.rawValue)") }
                    last = max(last, unit.sequence)
                    switch line.origin {
                    case .passthrough:
                        if unit.language != language { violations.append("giữ nguyên sai tiếng") }
                    case .machine:
                        let fromTranslator = outputs.contains { output in
                            output.hasPrefix("[\(language.rawValue)]") && output.contains(line.text)
                        }
                        if !fromTranslator {
                            violations.append("dòng dịch máy không phải chữ của bộ dịch: \(line.text)")
                        }
                    case .scripture, .prepared:
                        break
                    }
                }
            }
            #expect(violations.isEmpty, "Kịch bản \(scenario): \(violations.prefix(3))")
            let finishedAll = await eventually {
                await translator.allFinished
            }
            #expect(finishedAll, "Kịch bản \(scenario): còn lời gọi bộ dịch chưa kết thúc")
        }
    }
}
