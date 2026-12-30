import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Cấu hình bộ dịch Claude (đặc tả TP.3b mục 4).
public struct ClaudeTranslatorConfiguration: Sendable, Hashable, Codable {
    /// Mặc định Haiku: kết quả TP.0 cho trễ trung vị 0,8 đến 1,6 giây, rẻ hơn Sonnet khoảng 19 lần.
    public static let haiku = "claude-haiku-5-5"
    /// Lựa chọn thứ hai trong Cài đặt.
    public static let sonnet = "claude-sonnet-5-5"

    public var model: String
    public var endpoint: URL
    /// Phiên bản API gửi ở tiêu đề `anthropic-version`.
    public var apiVersion: String
    /// Tên khoá đọc qua ``SecretProviding``.
    public var secretName: String
    /// Thời hạn cho một cụm, gồm cả các lần thử lại.
    public var timeout: TimeInterval
    public var maxConcurrent: Int
    /// Hàng chờ chưa gửi quá ngần này cụm thì bỏ cụm cũ nhất (chữ trễ vô ích hơn chữ thiếu).
    public var maxQueue: Int
    /// Nhịp lùi khi gặp 429, 5xx; số phần tử là số lần thử lại tối đa.
    public var retryDelays: [TimeInterval]
    /// Mất mạng: không gọi lại trong ngần này giây, rồi thử lại.
    public var offlineRetryInterval: TimeInterval
    public var maxTokens: Int
    /// Bảng giá theo triệu token, USD.
    public var inputPricePerMillion: Double
    public var outputPricePerMillion: Double
    /// Bối cảnh buổi nhóm do người điều khiển nhập (chủ đề, tên riêng, thuật ngữ); nối vào lời nhắc hệ thống có lưu
    /// đệm, nên không làm chậm từng câu.
    public var eventContext: String

    public init(
        model: String = ClaudeTranslatorConfiguration.haiku,
        endpoint: URL = URL(string: "https://api.anthropic.com/v1/messages")!, apiVersion: String = "2026-10-21",
        secretName: String = "anthropic", timeout: TimeInterval = 3, maxConcurrent: Int = 4, maxQueue: Int = 6,
        retryDelays: [TimeInterval] = [0.5, 1], offlineRetryInterval: TimeInterval = 5, maxTokens: Int = 1_024,
        inputPricePerMillion: Double? = nil, outputPricePerMillion: Double? = nil, eventContext: String = ""
    ) {
        let prices = Self.prices(for: model)
        self.model = model
        self.endpoint = endpoint
        self.apiVersion = apiVersion
        self.secretName = secretName
        self.timeout = timeout
        self.maxConcurrent = maxConcurrent
        self.maxQueue = maxQueue
        self.retryDelays = retryDelays
        self.offlineRetryInterval = offlineRetryInterval
        self.maxTokens = maxTokens
        self.inputPricePerMillion = inputPricePerMillion ?? prices.input
        self.outputPricePerMillion = outputPricePerMillion ?? prices.output
        self.eventContext = eventContext
    }

    /// Giá công bố (USD mỗi triệu token vào, ra) của model đã biết; model lạ tính theo giá Sonnet để không báo thấp.
    public static func prices(for model: String) -> (input: Double, output: Double) {
        switch model {
        case haiku: (0.10, 0.50)
        case sonnet: (2, 10)
        default: (2, 10)
        }
    }
}

/// Lỗi của bộ dịch Claude. Không bao giờ chứa khoá API hay chữ của buổi nhóm.
public enum ClaudeTranslatorError: Error, Sendable, Hashable {
    /// Chưa đặt khoá API.
    case missingKey
    /// Khoá API không hợp lệ (401, 403): dừng thử lại tới khi đổi khoá.
    case invalidKey
    /// Mất kết nối dịch: không gọi lại trong lúc chờ nhịp thử lại.
    case offline
    /// Quá thời hạn của cụm.
    case timedOut
    /// Cụm bị bỏ vì hàng chờ đầy.
    case dropped
    /// 429 hoặc 5xx còn lại sau các lần thử.
    case unavailable(status: Int)
    /// Lỗi khác của dịch vụ (4xx).
    case rejected(status: Int)
    /// Trả lời không đọc được, hoặc dài bất thường.
    case malformed
    /// Mô hình từ chối dịch (`stop_reason: refusal`).
    case refused
}

/// Trạng thái đường dịch cho bảng Phiên dịch.
public enum TranslatorHealth: String, Sendable, Codable {
    case ok
    /// "Mất kết nối dịch": tự thử lại mỗi `offlineRetryInterval` giây.
    case offline
    /// "Khoá API không hợp lệ".
    case invalidKey
    /// Chưa đặt khoá.
    case missingKey
}

/// Số đo dùng của bộ dịch.
public struct TranslatorUsage: Sendable, Hashable, Codable {
    public var requests = 0
    public var succeeded = 0
    public var failed = 0
    public var retries = 0
    public var dropped = 0
    public var inputTokens = 0
    public var outputTokens = 0
    public var cacheReadTokens = 0
    public var cacheWriteTokens = 0
    public var estimatedCostUSD = 0.0

    public init() {}
}

/// Bộ dịch gọi API Messages của Anthropic (đặc tả TP.3b mục 4).
///
/// - Lời nhắc dựng từ ``TranslationPrompt``: phần hệ thống cố định đặt đầu (đánh dấu bộ đệm lời nhắc; dưới kích thước
///   tối thiểu thì dịch vụ bỏ qua, không lỗi), chữ buổi nhóm ở lượt người dùng. Không gửi gì khác: không tên Hội Thánh,
///   không thông tin máy.
/// - Độ bền: thời hạn mỗi cụm (gồm cả thử lại); tối đa `maxConcurrent` yêu cầu đồng thời, hàng chờ quá `maxQueue`
///   thì bỏ cụm cũ nhất; 429, 5xx lùi dần theo `retryDelays` nếu còn trong thời hạn; mất mạng thì báo
///   ``TranslatorHealth/offline`` và không gọi lại trong `offlineRetryInterval`; 401, 403 thì dừng hẳn tới
///   ``resetKey()``. Trả lời rỗng thì trả chữ rỗng (phiên coi là không có dòng); trả lời rác hoặc dài hơn 4 lần chữ
///   nguồn thì ném ``ClaudeTranslatorError/malformed``.
/// - Khoá đọc qua ``SecretProviding`` mỗi lần gọi, chỉ nằm ở tiêu đề `x-api-key`.
public actor ClaudeTranslator: TextTranslating {
    /// Tên nhà cung cấp hiện ở Cài đặt › Phiên dịch › Dịch vụ (TP.4m, Phuoc duyệt 2026-12-02): tên riêng, không dịch.
    public static let providerName = "Claude (Anthropic)"

    public private(set) var configuration: ClaudeTranslatorConfiguration
    public private(set) var usage = TranslatorUsage()
    public private(set) var health = TranslatorHealth.ok

    private let transport: any HTTPTransport
    private let secrets: any SecretProviding
    private let clock: any CaptionClock
    private var running = 0
    private var waiters: [(id: Int, continuation: CheckedContinuation<Void, any Error>)] = []
    private var nextWaiter = 0
    private var offlineUntil: Date?
    private var keyRejected = false

    public init(
        configuration: ClaudeTranslatorConfiguration = .init(), transport: any HTTPTransport = URLSessionTransport(),
        secrets: any SecretProviding, clock: any CaptionClock = SystemCaptionClock()
    ) {
        self.configuration = configuration
        self.transport = transport
        self.secrets = secrets
        self.clock = clock
    }

    /// Đổi cấu hình (model, bảng giá); áp từ lời gọi sau.
    public func update(_ configuration: ClaudeTranslatorConfiguration) {
        self.configuration = configuration
    }

    /// Khoá vừa được đổi: bỏ trạng thái "khoá không hợp lệ" và thử lại.
    public func resetKey() {
        keyRejected = false
        if health == .invalidKey || health == .missingKey { health = .ok }
    }

    public func translate(_ request: TranslationRequest) async throws -> String {
        let deadline = clock.now.addingTimeInterval(configuration.timeout)
        try checkAvailable()
        try await acquire(deadline: deadline)
        defer { release() }
        // Trong lúc chờ hàng, cụm khác có thể đã gặp khoá sai hay mất mạng: không gửi tiếp bằng khoá đã bị từ chối.
        try checkAvailable()
        do {
            return try await perform(request, deadline: deadline)
        } catch {
            usage.failed += 1
            throw error
        }
    }

    private func checkAvailable() throws {
        if keyRejected { throw ClaudeTranslatorError.invalidKey }
        if let until = offlineUntil, clock.now < until { throw ClaudeTranslatorError.offline }
    }

    // MARK: - Hàng chờ

    /// Chờ tới lượt, không quá `deadline`: quá hạn thì ném ``ClaudeTranslatorError/timedOut`` và rời hàng.
    private func acquire(deadline: Date) async throws {
        if running < max(1, configuration.maxConcurrent) {
            running += 1
            return
        }
        let id = nextWaiter
        nextWaiter += 1
        let clock = self.clock
        let wait = max(0, deadline.timeIntervalSince(clock.now))
        // Hẹn giờ chỉ chạy sau khi cụm đã vào hàng (actor đang bận tới lúc đó).
        let timer = Task { [weak self] in
            try? await clock.sleep(for: wait)
            guard !Task.isCancelled else { return }
            await self?.expireWaiter(id)
        }
        defer { timer.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                waiters.append((id, continuation))
                while waiters.count > max(0, configuration.maxQueue) {
                    let oldest = waiters.removeFirst()
                    usage.dropped += 1
                    oldest.continuation.resume(throwing: ClaudeTranslatorError.dropped)
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
    }

    private func expireWaiter(_ id: Int) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(throwing: ClaudeTranslatorError.timedOut)
    }

    private func cancelWaiter(_ id: Int) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(throwing: CancellationError())
    }

    /// Nhường chỗ cho cụm chờ lâu nhất; chỗ được giữ nguyên (không giảm `running`) khi có người chờ.
    private func release() {
        if waiters.isEmpty {
            running = max(0, running - 1)
        } else {
            waiters.removeFirst().continuation.resume()
        }
    }

    // MARK: - Gọi dịch vụ

    private func perform(_ request: TranslationRequest, deadline: Date) async throws -> String {
        guard let key = await secrets.secret(named: configuration.secretName), !key.isEmpty else {
            health = .missingKey
            throw ClaudeTranslatorError.missingKey
        }
        let body = try Self.body(for: request, configuration: configuration)
        var attempt = 0
        while true {
            try Task.checkCancellation()
            let remaining = deadline.timeIntervalSince(clock.now)
            guard remaining > 0 else { throw ClaudeTranslatorError.timedOut }
            var urlRequest = URLRequest(url: configuration.endpoint)
            urlRequest.httpMethod = "POST"
            urlRequest.timeoutInterval = remaining
            urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
            urlRequest.setValue(configuration.apiVersion, forHTTPHeaderField: "anthropic-version")
            urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
            urlRequest.httpBody = body
            usage.requests += 1

            let response: HTTPResponse
            do {
                response = try await send(urlRequest, within: remaining)
            } catch let error as ClaudeTranslatorError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Self.isOffline(error) {
                    health = .offline
                    offlineUntil = clock.now.addingTimeInterval(configuration.offlineRetryInterval)
                    throw ClaudeTranslatorError.offline
                }
                throw ClaudeTranslatorError.timedOut
            }
            offlineUntil = nil
            if health == .offline { health = .ok }

            switch response.status {
            case 200..<300:
                let text = try decode(response.body, source: request.text, target: request.target)
                usage.succeeded += 1
                if health != .ok { health = .ok }
                return text
            case 401, 403:
                keyRejected = true
                health = .invalidKey
                throw ClaudeTranslatorError.invalidKey
            case 408, 429, 500..<600:
                let delays = configuration.retryDelays
                let retryable = response.headers["x-should-retry"]?.lowercased() != "false"
                guard retryable, attempt < delays.count else {
                    throw ClaudeTranslatorError.unavailable(status: response.status)
                }
                let advised = response.headers["retry-after"].flatMap { TimeInterval($0) } ?? 0
                let delay = max(delays[attempt], min(advised, 5))
                guard deadline.timeIntervalSince(clock.now) > delay else {
                    throw ClaudeTranslatorError.unavailable(status: response.status)
                }
                attempt += 1
                usage.retries += 1
                try await clock.sleep(for: delay)
            default:
                throw ClaudeTranslatorError.rejected(status: response.status)
            }
        }
    }

    /// Gửi với thời hạn: đua với đồng hồ, hết hạn thì huỷ lời gọi.
    /// Gửi, trả về muộn nhất sau `seconds` dù đường gửi có chịu huỷ hay không (đường gửi treo không giữ cụm quá hạn).
    private func send(_ request: URLRequest, within seconds: TimeInterval) async throws -> HTTPResponse {
        let transport = self.transport
        let clock = self.clock
        let race = Race()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HTTPResponse, any Error>) in
                race.install(continuation)
                let work = Task {
                    do {
                        race.finish(.success(try await transport.send(request)))
                    } catch {
                        race.finish(.failure(error))
                    }
                }
                let timer = Task {
                    try? await clock.sleep(for: seconds)
                    race.finish(.failure(ClaudeTranslatorError.timedOut))
                }
                race.onFinish {
                    work.cancel()
                    timer.cancel()
                }
            }
        } onCancel: {
            race.finish(.failure(CancellationError()))
        }
    }

    /// Kết quả đầu tiên thắng; continuation được trả đúng một lần.
    private final class Race: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<HTTPResponse, any Error>?
        private var result: Result<HTTPResponse, any Error>?
        private var cleanup: (@Sendable () -> Void)?
        private var done = false

        func install(_ continuation: CheckedContinuation<HTTPResponse, any Error>) {
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(with: result)
                return
            }
            self.continuation = continuation
            lock.unlock()
        }

        func onFinish(_ action: @escaping @Sendable () -> Void) {
            lock.lock()
            if done {
                lock.unlock()
                action()
                return
            }
            cleanup = action
            lock.unlock()
        }

        func finish(_ outcome: Result<HTTPResponse, any Error>) {
            lock.lock()
            guard !done else {
                lock.unlock()
                return
            }
            done = true
            let continuation = self.continuation
            self.continuation = nil
            if continuation == nil { result = outcome }
            let cleanup = self.cleanup
            self.cleanup = nil
            lock.unlock()
            continuation?.resume(with: outcome)
            cleanup?()
        }
    }

    static func isOffline(_ error: any Error) -> Bool {
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return true
        default:
            return false
        }
    }

    // MARK: - Thân yêu cầu và trả lời

    struct MessagesRequest: Encodable {
        struct Block: Encodable {
            var type = "text"
            var text: String
            var cacheControl: CacheControl?

            enum CodingKeys: String, CodingKey {
                case type, text
                case cacheControl = "cache_control"
            }
        }
        struct CacheControl: Encodable {
            var type = "ephemeral"
        }
        struct Message: Encodable {
            var role = "user"
            /// Một chuỗi khi không có khối `SLIDE` (như trước TP.8); có thì hai khối, mốc lưu đệm sau khối `SLIDE`.
            var content: [Block]

            enum CodingKeys: String, CodingKey {
                case role, content
            }

            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(role, forKey: .role)
                if content.count == 1, let only = content.first, only.cacheControl == nil {
                    try container.encode(only.text, forKey: .content)
                } else {
                    try container.encode(content, forKey: .content)
                }
            }
        }
        struct Thinking: Encodable {
            var type: String
        }
        struct OutputConfig: Encodable {
            var effort: String
        }

        var model: String
        var maxTokens: Int
        var system: [Block]
        var messages: [Message]
        var thinking: Thinking?
        var outputConfig: OutputConfig

        enum CodingKeys: String, CodingKey {
            case model, system, messages, thinking
            case maxTokens = "max_tokens"
            case outputConfig = "output_config"
        }
    }

    /// Thân JSON của yêu cầu. Dịch một cụm không cần suy nghĩ: mức nỗ lực thấp; Haiku tắt hẳn (`disabled`), Sonnet
    /// 5.5 dùng `between_tools` (Sonnet 5.5 từ chối `disabled`), model khác để mặc định.
    static func body(for request: TranslationRequest, configuration: ClaudeTranslatorConfiguration) throws -> Data {
        let prompt = TranslationPrompt.make(request)
        let thinking: MessagesRequest.Thinking? =
            switch configuration.model {
            case ClaudeTranslatorConfiguration.haiku: .init(type: "disabled")
            case ClaudeTranslatorConfiguration.sonnet: .init(type: "between_tools")
            default: nil
            }
        // Cùng một trang thì `system` + khối `SLIDE` giống hệt từng byte: mốc lưu đệm thứ hai đặt sau khối `SLIDE`
        // (model Claude 5.5 lưu đệm từ 512 token; ngắn hơn thì dịch vụ bỏ qua mốc, không lỗi).
        let content: [MessagesRequest.Block] =
            prompt.slide.isEmpty
            ? [.init(text: prompt.request)]
            : [.init(text: prompt.slide, cacheControl: .init()), .init(text: prompt.request)]
        // Bối cảnh buổi nhóm nằm trong khối hệ thống có lưu đệm: chỉ lần đầu tốn thời gian đọc.
        let system = prompt.system + TranslationPrompt.event(configuration.eventContext)
        let body = MessagesRequest(
            model: configuration.model, maxTokens: configuration.maxTokens,
            system: [.init(text: system, cacheControl: .init())], messages: [.init(content: content)],
            thinking: thinking, outputConfig: .init(effort: "low"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(body)
    }

    struct MessagesResponse: Decodable {
        struct Block: Decodable {
            var type: String
            var text: String?
        }
        struct Usage: Decodable {
            var inputTokens: Int?
            var outputTokens: Int?
            var cacheReadInputTokens: Int?
            var cacheCreationInputTokens: Int?

            enum CodingKeys: String, CodingKey {
                case inputTokens = "input_tokens"
                case outputTokens = "output_tokens"
                case cacheReadInputTokens = "cache_read_input_tokens"
                case cacheCreationInputTokens = "cache_creation_input_tokens"
            }
        }

        var content: [Block]
        var stopReason: String?
        var usage: Usage?

        enum CodingKeys: String, CodingKey {
            case content, usage
            case stopReason = "stop_reason"
        }
    }

    /// Đọc trả lời, cộng số token và tiền; kiểm hình thức.
    private func decode(_ data: Data, source: String, target: CaptionLanguage) throws -> String {
        guard let response = try? JSONDecoder().decode(MessagesResponse.self, from: data) else {
            throw ClaudeTranslatorError.malformed
        }
        if let usage = response.usage {
            record(usage)
        }
        if response.stopReason == "refusal" {
            throw ClaudeTranslatorError.refused
        }
        let text = response.content.filter { $0.type == "text" }.compactMap(\.text).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > max(4 * source.count, 40) {
            throw ClaudeTranslatorError.malformed
        }
        return Self.isMetaReply(text) ? "" : Self.tidied(Self.strippingEditorialBrackets(text), target: target)
    }

    /// Dọn bản dịch (thử trên Mac 2026-12-03: "10 Mời mọi người ngồi." ra "Please, everyone, be seated. Yes, please be
    /// seated, everyone. Chủ đề"):
    /// - dịch sang tiếng Anh mà có cụm câu toàn chữ tiếng Việt (có dấu) thì bỏ cụm đó;
    /// - câu lặp lại gần y câu trước trong cùng lời đáp (từ 3 từ, trùng ít nhất 80% từ) thì bỏ câu sau.
    static func tidied(_ text: String, target: CaptionLanguage) -> String {
        var kept: [String] = []
        var seen: [Set<String>] = []
        for sentence in sentences(text) {
            let words = sentence.split(whereSeparator: \.isWhitespace).map(String.init)
            if target == .english, isMostlyVietnamese(sentence) { continue }
            let key = Set(words.map { $0.lowercased().filter { $0.isLetter || $0.isNumber } }.filter { !$0.isEmpty })
            let repeated = seen.contains { Double($0.intersection(key).count) / Double($0.union(key).count) >= 0.8 }
            if key.count >= 3, repeated { continue }
            seen.append(key)
            kept.append(sentence)
        }
        let result = kept.joined(separator: " ")
        // Bản dịch sang tiếng Anh mà toàn tiếng Việt (mô hình chép lại lời gốc): bỏ hẳn, không hiện ở cột tiếng Anh.
        if result.isEmpty, target == .english, isMostlyVietnamese(text) { return "" }
        return result.isEmpty ? text : result
    }

    /// Đoạn chữ là tiếng Việt: có từ mang dấu riêng của tiếng Việt và điểm tiếng Việt của ``LanguageGuesser`` cao hơn
    /// điểm tiếng Anh (tên riêng như "Pastor Nguyễn" trong câu Anh vẫn giữ). Thử trên Mac 2026-12-03: câu Việt có nhiều
    /// từ không dấu ("cho", "con") lọt qua bộ lọc cũ đòi mọi từ đều có dấu.
    public static func isMostlyVietnamese(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.contains(where: isVietnameseWord) else { return false }
        let score = LanguageGuesser.score(text)
        return score.vietnamese > score.english
    }

    /// Tách câu sau dấu kết câu (giữ dấu); phần cuối không dấu cũng là một câu.
    static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var previous: Character?
        for character in text {
            if character.isWhitespace, let last = previous, ".!?…".contains(last) {
                let trimmed = current.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { result.append(trimmed) }
                current = ""
            } else {
                current.append(character)
            }
            previous = character
        }
        let trimmed = current.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { result.append(trimmed) }
        return result
    }

    /// Từ mang dấu riêng của tiếng Việt (đ, ă, â, ê, ô, ơ, ư hay dấu thanh).
    static func isVietnameseWord(_ word: String) -> Bool {
        let letters = word.filter(\.isLetter)
        guard !letters.isEmpty else { return false }
        if letters.contains(where: { "đĐ".contains($0) }) { return true }
        return letters.decomposedStringWithCanonicalMapping.unicodeScalars.contains {
            (0x0300...0x0323).contains($0.value)
        }
    }

    /// Ngoặc vuông mô hình chen vào giữa câu (thử trên Mac 2026-12-03: "the Word [of the] Lord"): chữ thêm cho rõ nghĩa
    /// thì giữ chữ, bỏ ngoặc; ghi chú về âm thanh ("[inaudible]", "[laughter]") thì bỏ hẳn. Khoảng trắng dồn lại.
    static func strippingEditorialBrackets(_ text: String) -> String {
        guard text.contains("[") || text.contains("]") else { return text }
        var result = ""
        var inside: String?
        for character in text {
            if character == "[" {
                inside = ""
            } else if character == "]", let note = inside {
                if !annotationNotes.contains(note.lowercased().trimmingCharacters(in: .whitespaces)) {
                    result += note
                }
                inside = nil
            } else if character == "]" {
                continue
            } else if inside != nil {
                inside?.append(character)
            } else {
                result.append(character)
            }
        }
        if let note = inside { result += note }
        let words = result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var cleaned = ""
        for character in words {
            if ",.;:!?".contains(character), cleaned.last == " " { cleaned.removeLast() }
            cleaned.append(character)
        }
        return cleaned.trimmingCharacters(in: .whitespaces)
    }

    /// Ghi chú về âm thanh trong ngoặc vuông: bỏ hẳn khỏi bản dịch.
    static let annotationNotes: Set<String> = [
        "inaudible", "unclear", "laughter", "laughs", "music", "applause", "pause", "silence", "crosstalk", "sic",
        "không nghe rõ", "tiếng cười", "nhạc", "vỗ tay", "im lặng",
    ]

    /// Lời đáp nói về đầu vào thay vì dịch nó (thử trên Mac 2026-12-02: "à ờ ờ" ra dòng "Empty string."): coi như
    /// trả lời rỗng, không bao giờ lên màn.
    static func isMetaReply(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = trimmed.first, let last = trimmed.last, "([".contains(first), ")]".contains(last) {
            return true
        }
        let key = trimmed.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
            .split(separator: " ").joined(separator: " ")
        if key.isEmpty { return true }
        return metaReplies.contains(key)
    }

    /// Chỉ những câu rõ là lời ghi chú (không gồm "Nothing", "None": có thể là bản dịch thật của "Không có gì").
    static let metaReplies: Set<String> = [
        "empty string", "an empty string", "empty reply", "empty response", "empty output", "no translation",
        "no translation needed", "nothing to translate", "no output", "na", "null", "chuỗi rỗng",
        "không có gì để dịch",
    ]

    private func record(_ reported: MessagesResponse.Usage) {
        let input = max(0, reported.inputTokens ?? 0)
        let output = max(0, reported.outputTokens ?? 0)
        let read = max(0, reported.cacheReadInputTokens ?? 0)
        let write = max(0, reported.cacheCreationInputTokens ?? 0)
        usage.inputTokens += input
        usage.outputTokens += output
        usage.cacheReadTokens += read
        usage.cacheWriteTokens += write
        // Đọc bộ đệm tính 0,1 lần giá vào, ghi bộ đệm 5 phút tính 1,25 lần.
        let inputPrice = configuration.inputPricePerMillion
        let inputCost = Double(input) * inputPrice
        let outputCost = Double(output) * configuration.outputPricePerMillion
        let cacheCost = Double(read) * inputPrice * 0.1 + Double(write) * inputPrice * 1.25
        usage.estimatedCostUSD += (inputCost + outputCost + cacheCost) / 1_000_000
    }
}
