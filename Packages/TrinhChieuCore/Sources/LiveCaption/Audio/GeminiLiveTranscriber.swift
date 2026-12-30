import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Một kết nối WebSocket gửi, nhận tin chữ (JSON).
public protocol WebSocketConnection: Sendable {
    func send(_ data: Data) async throws
    /// Tin kế tiếp; ném lỗi khi kết nối đóng.
    func receive() async throws -> Data
    func close()
}

/// Mở kết nối WebSocket. Test dùng bản giả.
public protocol WebSocketConnecting: Sendable {
    func connect(_ url: URL) -> any WebSocketConnection
}

#if canImport(Darwin)
    /// WebSocket của `URLSession`.
    public struct URLSessionWebSocketConnector: WebSocketConnecting {
        public init() {}

        public func connect(_ url: URL) -> any WebSocketConnection {
            let task = URLSession.shared.webSocketTask(with: url)
            task.maximumMessageSize = 16 * 1_024 * 1_024
            task.resume()
            return URLSessionWebSocketConnection(task: task)
        }
    }

    struct URLSessionWebSocketConnection: WebSocketConnection, @unchecked Sendable {
        let task: URLSessionWebSocketTask

        func send(_ data: Data) async throws {
            try await task.send(.string(String(decoding: data, as: UTF8.self)))
        }

        func receive() async throws -> Data {
            switch try await task.receive() {
            case .data(let data): return data
            case .string(let text): return Data(text.utf8)
            @unknown default: return Data()
            }
        }

        func close() {
            task.cancel(with: .normalClosure, reason: nil)
        }
    }
#endif

/// Tình trạng đường nhận dạng, cho bảng Phiên dịch.
public enum TranscriberState: Sendable, Hashable {
    case idle
    case connecting
    /// Đang nghe.
    case live
    /// Mất kết nối, thử lại lần `attempt` sau `retryIn` giây.
    case reconnecting(attempt: Int, retryIn: TimeInterval)
    /// Chưa đặt khoá Gemini.
    case missingKey
    /// Dịch vụ từ chối (khoá sai, hết hạn mức): `message` đã cắt ngắn, không chứa khoá.
    case rejected(message: String)
}

/// Bộ nhận dạng Gemini Live qua WebSocket (TP.2): gửi âm thanh 16 kHz, nhận lời nháp và đoạn chốt.
///
/// - Độ bền: mất mạng, dịch vụ đóng phiên (`goAway`, giới hạn khoảng 10 phút một phiên) thì tự nối lại theo
///   ``ReconnectPolicy`` bằng mã nối phiên, gửi bù tối đa 5 giây âm thanh giữ trong ``AudioRingBuffer``. Không bao giờ
///   ném lỗi ra dòng sự kiện vì mạng: dòng chỉ kết thúc khi ``finish()``. Khoá sai (lỗi 4xx của dịch vụ hay đóng
///   kết nối ngay khi cấu hình nhiều lần liền) thì báo ``TranscriberState/rejected(message:)`` và vẫn thử lại thưa.
/// - Khoá đọc qua ``SecretProviding`` mỗi lần nối, chỉ nằm trong địa chỉ kết nối, không ghi ra đâu.
public actor GeminiLiveTranscriber: SpeechTranscribing {
    /// Tên nhà cung cấp hiện ở Cài đặt › Phiên dịch › Dịch vụ (TP.4m, Phuoc duyệt 2026-12-02): tên riêng, không dịch.
    public static let providerName = "Gemini Live (Google)"

    public private(set) var state = TranscriberState.idle
    /// Số lần đã nối lại từ lúc bắt đầu, cho bảng của người trực.
    public private(set) var reconnects = 0

    private let secrets: any SecretProviding
    private let secretName: String
    private let connector: any WebSocketConnecting
    private let clock: any CaptionClock
    private let model: String
    private let origin: Date
    private var policy: ReconnectPolicy
    private var decoder = GeminiLiveDecoder()
    private var buffer = AudioRingBuffer(seconds: 5)
    private var connection: (any WebSocketConnection)?
    private var ready = false
    /// Số của kết nối hiện tại và của kết nối đang được bơm âm thanh: chỉ một vòng bơm cho mỗi kết nối, để âm thanh
    /// gửi bù sau khi nối lại không chen lẫn với âm thanh mới (K20).
    private var connectionSerial = 0
    private var pumpingSerial: Int?
    private var handle: String?
    private var languages: [CaptionLanguage] = []
    private var hints: [String] = []
    private var continuation: AsyncThrowingStream<TranscriptSegment, any Error>.Continuation?
    private var loop: Task<Void, Never>?
    private var finished = false
    private var generation = 0
    /// Gửi mã của mọi ngôn ngữ trong cặp; tắt khi dịch vụ từ chối tin cấu hình có nhiều mã.
    private var restrictLanguages = true
    private var stateObservers: [@Sendable (TranscriberState) -> Void] = []

    /// Giây chờ tin `setupComplete` trước khi coi là lỗi và nối lại.
    public static let setupTimeout: TimeInterval = 15

    /// - Parameter origin: mốc giây 0 của lời gốc, phải trùng mốc của ``CaptionSession``.
    public init(
        secrets: any SecretProviding, secretName: String = "gemini", connector: any WebSocketConnecting,
        clock: any CaptionClock = SystemCaptionClock(), origin: Date, model: String = GeminiLiveMessages.defaultModel,
        policy: ReconnectPolicy = ReconnectPolicy()
    ) {
        self.secrets = secrets
        self.secretName = secretName
        self.connector = connector
        self.clock = clock
        self.origin = origin
        self.model = model
        self.policy = policy
    }

    /// Gọi `observer` mỗi lần tình trạng đổi (từ actor này, không phải luồng chính).
    public func observeState(_ observer: @escaping @Sendable (TranscriberState) -> Void) {
        stateObservers.append(observer)
        observer(state)
    }

    public func start(
        languages: [CaptionLanguage], hints: [String]
    ) async throws -> AsyncThrowingStream<TranscriptSegment, any Error> {
        stopLoop()
        finished = false
        self.languages = languages
        self.hints = hints
        handle = nil
        restrictLanguages = true
        decoder = GeminiLiveDecoder()
        buffer.removeAll()
        let (stream, continuation) = AsyncThrowingStream<TranscriptSegment, any Error>.makeStream(
            bufferingPolicy: .bufferingNewest(512))
        self.continuation = continuation
        generation += 1
        let generation = self.generation
        loop = Task { await self.run(generation) }
        return stream
    }

    public func append(_ samples: [Int16]) async {
        guard !finished, !samples.isEmpty else { return }
        buffer.append(samples)
        guard ready, let connection else { return }
        await pump(connection, serial: connectionSerial)
    }

    public func finish() async {
        guard !finished else { return }
        finished = true
        if ready, let connection {
            try? await connection.send(GeminiLiveMessages.audioStreamEnd)
        }
        stopLoop()
        continuation?.finish()
        continuation = nil
        setState(.idle)
    }

    // MARK: - Vòng kết nối

    private func stopLoop() {
        generation += 1
        loop?.cancel()
        loop = nil
        connection?.close()
        connection = nil
        ready = false
    }

    private func run(_ generation: Int) async {
        var quickFailures = 0
        while !Task.isCancelled, generation == self.generation, !finished {
            guard let key = await secrets.secret(named: secretName), !key.isEmpty,
                let url = GeminiLiveMessages.url(key: key)
            else {
                setState(.missingKey)
                // Chờ người trực đặt khoá rồi thử lại.
                guard await pause(5, generation) else { return }
                continue
            }
            setState(.connecting)
            let outcome = await session(url: url, generation: generation)
            guard generation == self.generation, !finished else { return }
            switch outcome {
            case .rejected(let message):
                if restrictLanguages, languages.count > 1 {
                    // Dịch vụ không nhận nhiều mã ngôn ngữ: nối lại ngay, để dịch vụ tự nhận, Hệ thống vẫn chỉ gắn
                    // nhãn trong cặp đang chọn.
                    restrictLanguages = false
                    continue
                }
                quickFailures += 1
                setState(.rejected(message: message))
                guard await pause(min(30, 5 * Double(quickFailures)), generation) else { return }
                continue
            case .closed(let wasLive):
                if wasLive { quickFailures = 0 } else { quickFailures += 1 }
            }
            reconnects += 1
            decoder.startNewConnection()
            let delay = policy.nextDelay()
            setState(.reconnecting(attempt: policy.attempts, retryIn: delay))
            guard await pause(delay, generation) else { return }
        }
    }

    enum Outcome {
        /// Kết nối đóng; `wasLive`: đã nghe được (không phải lỗi ngay khi cấu hình).
        case closed(wasLive: Bool)
        case rejected(String)
    }

    /// Một kết nối: cấu hình, chờ sẵn sàng, nhận tin tới khi đóng.
    private func session(url: URL, generation: Int) async -> Outcome {
        let connection = connector.connect(url)
        self.connection = connection
        connectionSerial += 1
        let serial = connectionSerial
        ready = false
        defer {
            connection.close()
            if generation == self.generation {
                self.connection = nil
                ready = false
            }
        }
        let setup = GeminiLiveMessages.setup(
            model: model, languages: languages, hints: hints, resumption: handle,
            restrictLanguages: restrictLanguages)
        do {
            try await connection.send(setup)
        } catch {
            return .closed(wasLive: false)
        }
        let watchdog = Task { [clock] in
            try? await clock.sleep(for: Self.setupTimeout)
            guard !Task.isCancelled else { return }
            await self.setupExpired(generation: generation, connection: connection)
        }
        defer { watchdog.cancel() }
        var wasLive = false
        while !Task.isCancelled, generation == self.generation {
            let data: Data
            do {
                data = try await connection.receive()
            } catch {
                return .closed(wasLive: wasLive)
            }
            let events = decoder.decode(data, at: clock.now.timeIntervalSince(origin))
            for event in events {
                switch event {
                case .ready:
                    watchdog.cancel()
                    wasLive = true
                    ready = true
                    policy.succeeded()
                    setState(.live)
                    await pump(connection, serial: serial)
                case .segment(var segment):
                    segment.language = Self.label(segment.language, among: languages)
                    continuation?.yield(segment)
                case .resumption(let handle):
                    self.handle = handle
                case .goAway:
                    // Nối phiên mới ngay bằng mã nối; âm thanh gần nhất được gửi bù.
                    return .closed(wasLive: true)
                case .serviceError(let code, let message):
                    if let code, (400..<500).contains(code), code != 429 {
                        return .rejected(message)
                    }
                    return .closed(wasLive: wasLive)
                case .malformed:
                    continue
                }
            }
        }
        return .closed(wasLive: wasLive)
    }

    /// Nhãn ngôn ngữ chỉ trong cặp đang chọn: một ngôn ngữ thì luôn là ngôn ngữ đó; nhãn ngoài cặp thành chưa rõ để
    /// ``CaptionSession`` đoán trong cặp.
    static func label(_ language: CaptionLanguage, among languages: [CaptionLanguage]) -> CaptionLanguage {
        if languages.count == 1, let only = languages.first { return only }
        return languages.contains(language) ? language : .undetermined
    }

    private func setupExpired(generation: Int, connection: any WebSocketConnection) {
        guard generation == self.generation, !ready else { return }
        connection.close()
    }

    /// Gửi hết âm thanh đang giữ theo đúng thứ tự. Đang có vòng bơm cho kết nối này thì chỉ để âm thanh trong bộ
    /// giữ: vòng đang chạy sẽ gửi tiếp sau phần trước (actor cho chạy xen khi chờ `send`, nên không được gửi song
    /// song). Lỗi gửi: vòng nhận sẽ thấy và nối lại; phần đã lấy ra thì mất (quá 5 giây cũng vô ích).
    private func pump(_ connection: any WebSocketConnection, serial: Int) async {
        guard pumpingSerial != serial else { return }
        pumpingSerial = serial
        defer { if pumpingSerial == serial { pumpingSerial = nil } }
        while serial == connectionSerial, !finished {
            let pending = buffer.drain()
            if pending.isEmpty { return }
            for message in GeminiLiveMessages.audio(pending) {
                guard (try? await connection.send(message)) != nil else { return }
            }
        }
    }

    /// Chờ `seconds`; `false` khi bị dừng trong lúc chờ.
    private func pause(_ seconds: TimeInterval, _ generation: Int) async -> Bool {
        try? await clock.sleep(for: seconds)
        return !Task.isCancelled && generation == self.generation && !finished
    }

    private func setState(_ next: TranscriberState) {
        guard next != state else { return }
        state = next
        for observer in stateObservers { observer(next) }
    }
}
