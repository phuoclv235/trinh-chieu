import CoreModel
import Foundation
import Testing

@testable import LiveCaption

/// Đồng hồ cho test kết nối: nhịp chờ ngắn (nối lại) trôi gần như ngay, chờ dài (thời hạn cấu hình) không bao giờ hết.
struct QuickRetryClock: CaptionClock {
    var now: Date { Date() }
    func sleep(for seconds: TimeInterval) async throws {
        let nanoseconds: UInt64 = seconds >= 10 ? 3_600_000_000_000 : 1_000_000
        try await Task.sleep(nanoseconds: nanoseconds)
    }
}

/// Kết nối WebSocket giả: ghi tin gửi đi, test đẩy tin tới hoặc đóng.
final class FakeSocket: WebSocketConnection, @unchecked Sendable {
    private let lock = NSLock()
    private var inbox: [Data] = []
    private var waiters: [CheckedContinuation<Data, any Error>] = []
    private var closed = false
    private var outbox: [Data] = []
    private var delay: UInt64 = 0
    let url: URL

    /// Mỗi lần gửi chờ chừng này (nano giây) rồi mới ghi, để giả mạng chậm.
    var sendDelay: UInt64 {
        get { locked { delay } }
        set { locked { delay = newValue } }
    }

    struct Closed: Error {}

    init(url: URL) {
        self.url = url
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    var sent: [Data] { locked { outbox } }
    var sentTexts: [String] { sent.map { String(decoding: $0, as: UTF8.self) } }
    var isClosed: Bool { locked { closed } }

    func send(_ data: Data) async throws {
        let wait = sendDelay
        if wait > 0 { try? await Task.sleep(nanoseconds: wait) }
        let ok = locked { () -> Bool in
            guard !closed else { return false }
            outbox.append(data)
            return true
        }
        if !ok { throw Closed() }
    }

    func receive() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let action = locked { () -> (() -> Void)? in
                if !inbox.isEmpty {
                    let data = inbox.removeFirst()
                    return { continuation.resume(returning: data) }
                }
                if closed { return { continuation.resume(throwing: Closed()) } }
                waiters.append(continuation)
                return nil
            }
            action?()
        }
    }

    func push(_ text: String) {
        let waiter = locked { () -> CheckedContinuation<Data, any Error>? in
            if waiters.isEmpty {
                inbox.append(Data(text.utf8))
                return nil
            }
            return waiters.removeFirst()
        }
        waiter?.resume(returning: Data(text.utf8))
    }

    func close() {
        let pending = locked { () -> [CheckedContinuation<Data, any Error>] in
            closed = true
            defer { waiters = [] }
            return waiters
        }
        for waiter in pending { waiter.resume(throwing: Closed()) }
    }
}

final class FakeConnector: WebSocketConnecting, @unchecked Sendable {
    private let lock = NSLock()
    private var made: [FakeSocket] = []

    var sockets: [FakeSocket] {
        lock.lock()
        defer { lock.unlock() }
        return made
    }

    func connect(_ url: URL) -> any WebSocketConnection {
        let socket = FakeSocket(url: url)
        lock.lock()
        made.append(socket)
        lock.unlock()
        return socket
    }
}

@Suite("TP.2: bộ nhận dạng Gemini Live qua WebSocket")
struct GeminiLiveTranscriberTests {
    static let ready = #"{"setupComplete":{}}"#

    func transcriber(
        _ connector: FakeConnector, secrets: [String: String] = ["gemini": "khoa-gemini-gia"]
    ) -> GeminiLiveTranscriber {
        GeminiLiveTranscriber(
            secrets: StaticSecrets(secrets), connector: connector, clock: QuickRetryClock(), origin: Date())
    }

    @Test("Cấu hình, sẵn sàng thì gửi bù âm thanh đã giữ, nhận lời chốt thành đoạn")
    func happyPath() async throws {
        let connector = FakeConnector()
        let transcriber = transcriber(connector)
        let stream = try await transcriber.start(languages: [.vietnamese], hints: ["Giê-xu"])
        #expect(await eventually { connector.sockets.count == 1 })
        let socket = try #require(connector.sockets.first)
        #expect(socket.url.absoluteString.contains("key=khoa-gemini-gia"))
        #expect(await eventually { socket.sentTexts.first?.contains("\"setup\"") == true })
        // Âm thanh tới trước khi sẵn sàng: giữ lại.
        await transcriber.append([Int16](repeating: 100, count: 1_600))
        #expect(socket.sent.count == 1)
        socket.push(Self.ready)
        #expect(await eventually { await transcriber.state == .live })
        #expect(await eventually { socket.sent.count == 2 })
        await transcriber.append([Int16](repeating: 100, count: 1_600))
        #expect(socket.sent.count == 3 && socket.sentTexts[2].contains("realtimeInput"))
        socket.push(#"{"serverContent":{"inputTranscription":{"text":"Xin chào Hội Thánh."}}}"#)
        var iterator = stream.makeAsyncIterator()
        let segment = try #require(try await iterator.next())
        #expect(segment.text == "Xin chào Hội Thánh." && segment.isFinal)
        await transcriber.finish()
        #expect(socket.isClosed)
        #expect(await transcriber.state == .idle)
    }

    @Test("K20: âm thanh tới trong lúc gửi bù sau khi sẵn sàng vẫn đi sau phần gửi bù, không chen giữa")
    func flushKeepsOrder() async throws {
        let connector = FakeConnector()
        let transcriber = transcriber(connector)
        _ = try await transcriber.start(languages: [.vietnamese], hints: [])
        try #require(await eventually { connector.sockets.count == 1 })
        let socket = try #require(connector.sockets.first)
        try #require(await eventually { socket.sent.count == 1 })
        // Hai tin gửi bù (mẫu 1), mạng chậm; âm thanh mới (mẫu 2) tới giữa lúc gửi bù.
        await transcriber.append([Int16](repeating: 1, count: GeminiLiveMessages.maxSamplesPerMessage * 2))
        // Mỗi lần gửi chờ 200 ms: máy CI chậm (đo phủ) vẫn kịp chen âm thanh mới vào giữa hai tin gửi bù. So `>=` vì
        // máy chậm có thể nhìn thấy số đếm muộn hơn một nhịp.
        socket.sendDelay = 200_000_000
        socket.push(Self.ready)
        try #require(await eventually { socket.sent.count >= 2 })
        await transcriber.append([Int16](repeating: 2, count: 1_600))
        try #require(await eventually { socket.sent.count >= 4 })
        let audio = socket.sentTexts.dropFirst()
        #expect(audio.prefix(2).allSatisfy { $0.contains("AQAB") && !$0.contains("AgAC") })
        #expect(audio.last?.contains("AgAC") == true)
        socket.sendDelay = 0
        await transcriber.finish()
    }

    @Test("Chưa đặt khoá: báo thiếu khoá, không kết nối, không ném lỗi")
    func missingKey() async throws {
        let connector = FakeConnector()
        let transcriber = transcriber(connector, secrets: [:])
        _ = try await transcriber.start(languages: [.vietnamese], hints: [])
        #expect(await eventually { await transcriber.state == .missingKey })
        #expect(connector.sockets.isEmpty)
        await transcriber.append([1, 2, 3])
        await transcriber.finish()
    }

    @Test("Mất kết nối hay dịch vụ báo đóng phiên: nối lại bằng mã nối phiên, gửi bù âm thanh")
    func reconnects() async throws {
        let connector = FakeConnector()
        let transcriber = transcriber(connector)
        _ = try await transcriber.start(languages: [.vietnamese, .english], hints: [])
        #expect(await eventually { connector.sockets.count == 1 })
        let first = try #require(connector.sockets.first)
        first.push(Self.ready)
        first.push(#"{"sessionResumptionUpdate":{"resumable":true,"newHandle":"ma-noi-1"}}"#)
        #expect(await eventually { await transcriber.state == .live })
        first.close()
        // #require: hết hạn chờ thì dừng test ở đây, không lấy `sockets[1]` rồi sập cả tiến trình (CI-14).
        try #require(await eventually { connector.sockets.count == 2 })
        await transcriber.append([Int16](repeating: 5, count: 800))
        let second = try #require(connector.sockets.dropFirst().first)
        #expect(await eventually { second.sentTexts.first?.contains("ma-noi-1") == true })
        second.push(Self.ready)
        #expect(await eventually { second.sent.count == 2 })
        // goAway: nối phiên mới ngay.
        second.push(#"{"goAway":{"timeLeft":"5s"}}"#)
        #expect(await eventually { connector.sockets.count == 3 })
        #expect(await transcriber.reconnects == 2)
        await transcriber.finish()
    }

    @Test("Dịch vụ từ chối khoá (lỗi 4xx): báo bị từ chối, không lộ khoá, vẫn thử lại thưa")
    func rejected() async throws {
        let connector = FakeConnector()
        let transcriber = transcriber(connector)
        // Đồng hồ thử lại nhanh chỉ chờ 1 ms rồi nối lại, nên trạng thái Bị từ chối có thể đã qua khi test kịp đọc:
        // ghi mọi trạng thái thay vì đọc trạng thái hiện tại.
        let states = StateRecorder()
        await transcriber.observeState { states.append($0) }
        _ = try await transcriber.start(languages: [.english], hints: [])
        #expect(await eventually { connector.sockets.count == 1 })
        try #require(connector.sockets.first).push(#"{"error":{"code":403,"message":"API key not valid"}}"#)
        #expect(await eventually { states.contains(.rejected(message: "API key not valid")) })
        await transcriber.finish()
    }

    @Test("Chỉ nhận trong cặp đang chọn: câu ngôn ngữ thứ ba bị bỏ; dịch vụ từ chối nhiều mã thì nối lại không mã")
    func pairOnly() async throws {
        let connector = FakeConnector()
        let transcriber = transcriber(connector)
        let stream = try await transcriber.start(languages: [.vietnamese, .english], hints: [])
        #expect(await eventually { connector.sockets.first?.sentTexts.first?.contains("en-US") == true })
        try #require(connector.sockets.first).push(#"{"error":{"code":400,"message":"languageCodes"}}"#)
        #expect(await eventually { connector.sockets.count == 2 })
        let socket = try #require(connector.sockets.dropFirst().first)
        #expect(await eventually { socket.sentTexts.first?.contains("\"languageCodes\":[]") == true })
        socket.push(Self.ready)
        socket.push(#"{"serverContent":{"inputTranscription":{"text":"我们今天","languageCode":"zh"}}}"#)
        socket.push(#"{"serverContent":{"inputTranscription":{"text":"Amen.","languageCode":"fr-FR"}}}"#)
        var iterator = stream.makeAsyncIterator()
        let segment = try #require(try await iterator.next())
        #expect(segment.text == "Amen." && segment.language == .undetermined)
        #expect(GeminiLiveTranscriber.label(.english, among: [.vietnamese]) == .vietnamese)
        await transcriber.finish()
    }

    @Test("Tin rác, JSON hỏng: bỏ qua, phiên vẫn nghe")
    func malformed() async throws {
        let connector = FakeConnector()
        let transcriber = transcriber(connector)
        let stream = try await transcriber.start(languages: [.vietnamese], hints: [])
        #expect(await eventually { connector.sockets.count == 1 })
        let socket = try #require(connector.sockets.first)
        socket.push(Self.ready)
        socket.push("{không phải json")
        socket.push("")
        socket.push(#"{"serverContent":{"inputTranscription":{"text":"A-men."}}}"#)
        var iterator = stream.makeAsyncIterator()
        #expect(try await iterator.next()?.text == "A-men.")
        #expect(connector.sockets.count == 1)
        await transcriber.finish()
    }
}

/// Bộ nhận dạng giả: test đẩy đoạn lời gốc.
actor FakeTranscriber: SpeechTranscribing {
    private var continuation: AsyncThrowingStream<TranscriptSegment, any Error>.Continuation?
    private(set) var samples = 0
    private(set) var finished = false

    func start(
        languages: [CaptionLanguage], hints: [String]
    ) async throws -> AsyncThrowingStream<TranscriptSegment, any Error> {
        let (stream, continuation) = AsyncThrowingStream<TranscriptSegment, any Error>.makeStream()
        self.continuation = continuation
        return stream
    }

    func append(_ samples: [Int16]) async {
        self.samples += samples.count
    }

    func finish() async {
        finished = true
        continuation?.finish()
    }

    func push(_ segment: TranscriptSegment) {
        continuation?.yield(segment)
    }
}

final class FrameRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [CaptionFrameSnapshot] = []

    func record(_ frame: CaptionFrameSnapshot) {
        lock.lock()
        recorded.append(frame)
        lock.unlock()
    }

    var frames: [CaptionFrameSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

@Suite("TP.4: bộ máy phiên dịch")
struct InterpretationEngineTests {
    @Test("Lời gốc tới thì khung phụ đề có bản dịch; Tắt thì đẩy khung trống và đóng bộ nhận dạng")
    func translatesToFrames() async throws {
        let transcriber = FakeTranscriber()
        let recorder = FrameRecorder()
        let origin = Date()
        var configuration = CaptionSessionConfiguration(targets: [.english])
        configuration.layout = CaptionLayout(holdBeforeShow: 0)
        let engine = InterpretationEngine(
            configuration: configuration, transcriber: transcriber, translator: EchoTranslator(),
            scripture: FakeScripture(), glossary: .standard, clock: QuickRetryClock(), origin: origin,
            onFrame: { recorder.record($0) })
        await engine.start(languages: [.vietnamese])
        await engine.append([1, 2, 3])
        #expect(await transcriber.samples == 3)
        let now = Date().timeIntervalSince(origin)
        await transcriber.push(
            TranscriptSegment(
                language: .vietnamese, text: "Xin chào cả Hội Thánh.", isFinal: true, startTime: max(0, now - 1),
                endTime: now))
        #expect(await eventually { recorder.frames.contains { !$0.lines(for: "en").isEmpty } })
        let shown = recorder.frames.last { !$0.lines(for: "en").isEmpty }
        #expect(shown?.lines(for: "en") == ["[en] Xin chao ca Hoi Thanh."])
        await engine.stop()
        #expect(await transcriber.finished)
        #expect(recorder.frames.last == CaptionFrameSnapshot(lines: [:]))
        #expect(await !engine.isRunning)
        await engine.shutdown()
    }
}

/// Ghi các trạng thái bộ nhận dạng đã đi qua.
final class StateRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [TranscriberState] = []

    func append(_ state: TranscriberState) {
        lock.withLock { states.append(state) }
    }

    func contains(_ state: TranscriberState) -> Bool {
        lock.withLock { states.contains(state) }
    }
}
