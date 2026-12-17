import Foundation
import Scripture
import Testing

@testable import LiveCaption

/// Đồng hồ giả: giây tính từ `Clock.origin`, đặt tay.
final class FakeCaptionClock: CaptionClock, @unchecked Sendable {
    private let lock = NSLock()

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
    private var current: Date

    init(_ seconds: TimeInterval = 0) {
        current = Clock.at(seconds)
    }

    var now: Date { locked { current } }

    var seconds: TimeInterval { now.timeIntervalSince(Clock.origin) }

    func set(_ seconds: TimeInterval) {
        locked { current = Clock.at(seconds) }
    }

    func advance(_ seconds: TimeInterval) {
        locked { current = current.addingTimeInterval(seconds) }
    }

    func sleep(for seconds: TimeInterval) async throws {
        try Task.checkCancellation()
    }
}

/// Bộ dịch giả điều khiển được theo từng câu: trả ngay (mặc định ``EchoTranslator/echo(_:)``), ném lỗi, hoặc giữ
/// tới khi test thả ra. Đếm lời gọi bắt đầu và kết thúc (kể cả bị huỷ).
actor ScriptedTranslator: TextTranslating {
    enum Reply: Sendable {
        case echo
        case text(String)
        case failure
        case hold
    }

    struct Held {
        var id: Int
        var request: TranslationRequest
        var continuation: CheckedContinuation<String, any Error>
    }

    struct Failure: Error {}

    private var replies: [String: Reply] = [:]
    var defaultReply = Reply.echo
    private var held: [Held] = []
    private var cancelledBeforeHold = Set<Int>()
    private var nextID = 0
    private(set) var started = 0
    private(set) var finished = 0
    private(set) var requests: [TranslationRequest] = []

    /// Cách trả cho câu có chữ nguồn bắt đầu bằng `prefix`.
    func set(_ reply: Reply, for prefix: String) {
        replies[prefix] = reply
    }

    func setDefault(_ reply: Reply) {
        defaultReply = reply
    }

    var heldCount: Int { held.count }
    var allFinished: Bool { finished == started }
    var heldTexts: [String] { held.map(\.request.text) }

    func translate(_ request: TranslationRequest) async throws -> String {
        started += 1
        requests.append(request)
        defer { finished += 1 }
        let reply = replies.first { request.text.hasPrefix($0.key) }?.value ?? defaultReply
        switch reply {
        case .echo:
            return EchoTranslator.echo(request)
        case .text(let text):
            return text
        case .failure:
            throw Failure()
        case .hold:
            let id = nextID
            nextID += 1
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    if cancelledBeforeHold.remove(id) != nil {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        held.append(Held(id: id, request: request, continuation: continuation))
                    }
                }
            } onCancel: {
                Task { await self.cancelHold(id) }
            }
        }
    }

    private func cancelHold(_ id: Int) {
        if let index = held.firstIndex(where: { $0.id == id }) {
            held.remove(at: index).continuation.resume(throwing: CancellationError())
        } else {
            cancelledBeforeHold.insert(id)
        }
    }

    /// Thả các lời gọi đang giữ có chữ nguồn bắt đầu bằng `prefix` (và đúng `target` nếu có).
    func release(_ prefix: String, target: CaptionLanguage? = nil, with reply: Reply = .echo) {
        let matching = held.filter { item in
            item.request.text.hasPrefix(prefix) && (target == nil || item.request.target == target)
        }
        held.removeAll { item in matching.contains { $0.id == item.id } }
        for item in matching {
            switch reply {
            case .echo, .hold: item.continuation.resume(returning: EchoTranslator.echo(item.request))
            case .text(let text): item.continuation.resume(returning: text)
            case .failure: item.continuation.resume(throwing: Failure())
            }
        }
    }
}

/// Nguyên văn Kinh Thánh giả: theo chuỗi chuẩn hoá của địa chỉ và ngôn ngữ.
struct FakeScripture: ScriptureTextProviding {
    var texts: [String: [CaptionLanguage: String]] = [:]

    func text(for reference: ScriptureReference, language: CaptionLanguage) async -> String? {
        texts[reference.canonical]?[language]
    }

    func translationCode(for language: CaptionLanguage) -> String {
        language == .vietnamese ? "vi1925" : "kjv"
    }
}

/// Chờ tới khi điều kiện đúng, nhường luồng giữa các lần thử.
///
/// Chờ theo đồng hồ thật: tối đa 10 giây nhân `TRINHCHIEU_TIME_FACTOR` (Thread Sanitizer đặt 10). Trước đây chỉ đếm
/// 20.000 lần nhường luồng nên dưới TSan việc nền chưa kịp chạy đã hết lượt; hạn 2 giây vẫn hết khi máy CI dùng chung
/// chạy song song nhiều test (docs/nhat-ky-loi-ci.md CI-14). Điều kiện đúng thì trả ngay, nên hạn dài chỉ tốn khi lỗi.
func eventually(_ condition: () async -> Bool) async -> Bool {
    let raw = ProcessInfo.processInfo.environment["TRINHCHIEU_TIME_FACTOR"] ?? ""
    let factor = max(1, Double(raw) ?? 1)
    let deadline = ContinuousClock.now + .seconds(10 * factor)
    var spins = 0
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        spins += 1
        if spins.isMultiple(of: 1_000) {
            try? await Task.sleep(for: .milliseconds(1))
        } else {
            await Task.yield()
        }
    }
    return await condition()
}

/// Phiên phụ đề với đồng hồ, bộ dịch và Kinh Thánh giả. Giây 0 của lời gốc là `Clock.origin`.
struct SessionHarness {
    let clock: FakeCaptionClock
    let translator = ScriptedTranslator()
    let session: CaptionSession

    init(
        targets: Set<CaptionLanguage> = [.english], mode: InterpretationMode = .machine,
        scripture: FakeScripture = FakeScripture(), glossary: Glossary = .standard,
        configure: (inout CaptionSessionConfiguration) -> Void = { _ in }
    ) {
        let clock = FakeCaptionClock()
        var configuration = CaptionSessionConfiguration(targets: targets, mode: mode)
        configure(&configuration)
        self.clock = clock
        session = CaptionSession(
            configuration: configuration, translator: translator, scripture: scripture, glossary: glossary,
            clock: clock, origin: Clock.origin)
    }

    /// Đưa một câu trọn (có dấu chấm) vào lúc `end`.
    func say(
        _ text: String, at start: TimeInterval, _ end: TimeInterval? = nil, language: CaptionLanguage = .vietnamese,
        confidence: Double? = nil
    ) async {
        let end = end ?? start + 1
        if clock.seconds < end { clock.set(end) }
        await session.ingest(segment(text, start, end, language: language, confidence: confidence))
    }

    /// Chờ mọi lời gọi đã xong được phiên xử lý (còn đúng `held` lời gọi đang giữ).
    func settle(held: Int = 0) async {
        let done = await eventually {
            let running = await session.runningCalls
            let holding = await translator.heldCount
            return running == held && holding == held
        }
        #expect(done, "Phiên không về trạng thái chờ \(held) lời gọi")
    }

    /// Yêu cầu dịch đầu tiên có đúng chữ nguồn `text` (lời gọi chạy song song nên thứ tự bắt đầu không cố định).
    func request(_ text: String) async -> TranslationRequest? {
        await translator.requests.first { $0.text == text }
    }

    func texts(_ language: CaptionLanguage = .english) async -> [String] {
        (await session.frame().lines[language] ?? []).map(\.text)
    }

    func lines(_ language: CaptionLanguage = .english) async -> [CaptionLine] {
        await session.frame().lines[language] ?? []
    }

    /// Đóng phiên rồi đọc hết sự kiện đã phát.
    func events() async -> [CaptionSessionEvent] {
        await session.finish()
        var result: [CaptionSessionEvent] = []
        for await event in session.events { result.append(event) }
        return result
    }
}
