import CoreModel
import Foundation
import LiveCaption

#if canImport(FoundationNetworking)
    // Linux: `URLRequest` nằm ở đây. Đây là tệp duy nhất của ComposeAssistant chạm đường mạng (TA.2 mục 8).
    import FoundationNetworking
#endif

/// Cấu hình "Sắp song ngữ bằng AI" (TA.2 mục 8.5).
public struct BilingualArrangerConfiguration: Sendable, Hashable {
    /// Phuoc chọn 2026-12-10: Claude Sonnet 5.5.
    public static let sonnet = "claude-sonnet-5-5"

    public var model: String
    public var endpoint: URL
    public var apiVersion: String
    /// Tên khoá đọc qua `SecretProviding` (Keychain ở ứng dụng).
    public var secretName: String
    /// Thời hạn một lần bấm, gồm cả lần thử lại.
    public var timeout: TimeInterval
    /// Số lần bấm tối đa trong một giờ.
    public var hourlyLimit: Int
    /// Chờ trước lần thử lại duy nhất (lỗi mạng, 5xx, 529).
    public var retryDelay: TimeInterval
    public var maxTokens: Int
    /// `output_config.effort`. "low": lời đã đánh số từng từ nên AI không phải đếm; việc là chọn chỗ ngắt và ghép cặp,
    /// bộ kiểm bắt mọi sai sót; mức thấp giữ lời gọi trong thời hạn 30 giây và chi phí quanh 0,02 USD.
    public var effort: String
    /// Gửi `fallbacks: "default"` (beta `server-side-fallback-2026-07-01`): bị bộ lọc an toàn chặn nhầm thì dịch vụ tự
    /// chạy lại bằng model dự phòng trong cùng lời gọi.
    public var serverFallback: Bool
    /// Bảng giá USD mỗi triệu token.
    public var inputPricePerMillion: Double
    public var outputPricePerMillion: Double
    /// Tổng số từ tối đa gửi đi (hai thứ tiếng).
    public var maxWords: Int

    public init(
        model: String = BilingualArrangerConfiguration.sonnet,
        endpoint: URL = URL(string: "https://api.anthropic.com/v1/messages")!, apiVersion: String = "2026-10-21",
        secretName: String = "anthropic", timeout: TimeInterval = 30, hourlyLimit: Int = 30,
        retryDelay: TimeInterval = 1,
        maxTokens: Int = 8_000, effort: String = "low", serverFallback: Bool = true,
        inputPricePerMillion: Double? = nil,
        outputPricePerMillion: Double? = nil, maxWords: Int = 6_000
    ) {
        let prices = ClaudeTranslatorConfiguration.prices(for: model)
        self.model = model
        self.endpoint = endpoint
        self.apiVersion = apiVersion
        self.secretName = secretName
        self.timeout = timeout
        self.hourlyLimit = hourlyLimit
        self.retryDelay = retryDelay
        self.maxTokens = maxTokens
        self.effort = effort
        self.serverFallback = serverFallback
        self.inputPricePerMillion = inputPricePerMillion ?? prices.input
        self.outputPricePerMillion = outputPricePerMillion ?? prices.output
        self.maxWords = maxWords
    }

    /// Tiêu đề beta của dự phòng phía dịch vụ.
    public static let fallbackBeta = "server-side-fallback-2026-07-01"
}

/// Số token và tiền của một lần gọi, tính từ `usage` dịch vụ trả về.
public struct ComposeAIUsage: Sendable, Hashable, Codable {
    public var inputTokens = 0
    public var outputTokens = 0
    public var cacheReadTokens = 0
    public var cacheWriteTokens = 0
    public var costUSD = 0.0

    public init() {}

    /// Đọc bộ đệm tính 0,1 lần giá vào, ghi bộ đệm 5 phút 1,25 lần (như `ClaudeTranslator`).
    init(reported: MessagesUsage, configuration: BilingualArrangerConfiguration) {
        inputTokens = max(0, reported.inputTokens ?? 0)
        outputTokens = max(0, reported.outputTokens ?? 0)
        cacheReadTokens = max(0, reported.cacheReadInputTokens ?? 0)
        cacheWriteTokens = max(0, reported.cacheCreationInputTokens ?? 0)
        let input = configuration.inputPricePerMillion
        let total =
            Double(inputTokens) * input + Double(outputTokens) * configuration.outputPricePerMillion
            + Double(cacheReadTokens) * input * 0.1 + Double(cacheWriteTokens) * input * 1.25
        costUSD = total / 1_000_000
    }

    static func + (lhs: ComposeAIUsage, rhs: ComposeAIUsage) -> ComposeAIUsage {
        var sum = lhs
        sum.inputTokens += rhs.inputTokens
        sum.outputTokens += rhs.outputTokens
        sum.cacheReadTokens += rhs.cacheReadTokens
        sum.cacheWriteTokens += rhs.cacheWriteTokens
        sum.costUSD += rhs.costUSD
        return sum
    }
}

/// Lỗi của "Sắp song ngữ bằng AI". Không bao giờ chứa khoá API hay chữ lời. Mọi lỗi đều giữ bản theo luật.
public enum BilingualArrangerError: Error, Sendable, Hashable {
    /// Không có lời Việt để sắp.
    case empty
    /// Lời quá dài (quá `maxWords` từ).
    case tooLong
    /// Đang có một lần gọi chưa xong.
    case busy
    /// Đã bấm `hourlyLimit` lần trong một giờ; `retryAfter` giây nữa bấm lại được.
    case hourlyLimit(retryAfter: TimeInterval)
    case missingKey
    /// 401, 403.
    case invalidKey
    /// Mất mạng sau lần thử lại.
    case offline
    case timedOut
    /// 429 của dịch vụ.
    case rateLimited
    /// 5xx, 529 còn lại sau lần thử lại.
    case unavailable(status: Int)
    /// 4xx khác.
    case rejected(status: Int)
    /// `stop_reason: refusal` (cả model dự phòng cũng từ chối).
    case refused
    /// `stop_reason: max_tokens`: trả lời bị cắt.
    case truncated
    /// Thân trả lời không đọc được (rỗng, không phải JSON, không có khối chữ).
    case malformed
    /// Trả lời đúng dạng JSON nhưng sai luật (thiếu, lặp, đảo từ; quá số dòng…): bỏ toàn bộ.
    case unusable(BilingualPlanProblem)

    /// Câu hiện cạnh nút, xưng "Hệ thống" và "bạn".
    public var message: String {
        switch self {
        case .empty: UIText.t("Chưa có lời để AI sắp. Bạn dán lời tiếng Việt trước.")
        case .tooLong: UIText.t("Lời quá dài để gửi AI một lần. Bạn sắp từng phần.")
        case .busy: UIText.t("AI đang sắp lần trước. Bạn chờ xong hoặc bấm Dừng.")
        case .hourlyLimit(let wait):
            UIText.s(
                "Bạn đã dùng AI 30 lần trong một giờ. Bạn thử lại sau khoảng %@ phút.",
                "\(max(1, Int((wait / 60).rounded(.up))))")
        case .missingKey: UIText.t("Chưa có khoá AI. Bạn thêm khoá Anthropic trong Cài đặt.")
        case .invalidKey: UIText.t("Khoá AI không hợp lệ. Bạn kiểm lại khoá Anthropic trong Cài đặt.")
        case .offline: UIText.t("Chưa gọi được AI (mất mạng). Bản theo luật vẫn dùng được; không tốn tiền cho lần này.")
        case .timedOut: UIText.t("AI trả lời quá 30 giây nên Hệ thống dừng. Bản theo luật vẫn dùng được.")
        case .rateLimited, .unavailable:
            UIText.t("Dịch vụ AI đang bận. Bản theo luật vẫn dùng được; bạn thử lại sau ít phút.")
        case .rejected: UIText.t("Dịch vụ AI không nhận yêu cầu này. Bản theo luật vẫn dùng được.")
        case .refused, .truncated, .malformed, .unusable:
            UIText.t("AI chưa giúp được với văn bản này. Bản theo luật vẫn giữ nguyên.")
        }
    }

    /// Lỗi xảy ra trước khi dịch vụ tính tiền.
    public var isFree: Bool {
        switch self {
        case .empty, .tooLong, .busy, .hourlyLimit, .missingKey, .invalidKey, .offline, .rateLimited, .unavailable,
            .rejected:
            true
        case .timedOut, .refused, .truncated, .malformed, .unusable: false
        }
    }
}

/// Kết quả một lần bấm "Sắp song ngữ bằng AI".
public struct BilingualArrangement: Sendable, Hashable {
    /// Bản nháp mới, `origin == .ai`, đánh dấu trang AI đã đổi. Bản theo luật không bị đổi.
    public var draft: LyricsDraft
    public var usage: ComposeAIUsage
    /// Model đã trả lời (khác model yêu cầu khi dịch vụ chuyển sang model dự phòng).
    public var model: String
}

/// "Sắp song ngữ bằng AI" (TA.2 mục 8): gửi lời đã đánh số từng từ tới API Messages của Anthropic, nhận lại vị trí từ
/// theo lược đồ JSON, kiểm bằng `BilingualAssembler` rồi dựng bản nháp mới từ chính các từ gốc.
///
/// - Chỉ chạy khi bạn bấm; mỗi lần bấm một lời gọi (thêm tối đa một lần thử lại khi lỗi mạng, 5xx, 529); tối đa
///   `hourlyLimit` lần mỗi giờ; một lần chạy một lúc.
/// - Thời hạn `timeout` cho cả lần bấm; huỷ `Task` (nút Dừng) thì ném `CancellationError` ngay.
/// - Khoá đọc qua `SecretProviding` mỗi lần gọi, chỉ nằm ở tiêu đề `x-api-key`.
public actor BilingualArranger {
    public let configuration: BilingualArrangerConfiguration
    /// Chi phí lần gọi gần nhất có trả lời (cả khi trả lời bị bỏ), để hiện cạnh nút.
    public private(set) var lastUsage: ComposeAIUsage?
    /// Cộng dồn từ khi mở.
    public private(set) var totalUsage = ComposeAIUsage()

    private let transport: any HTTPTransport
    private let secrets: any SecretProviding
    private let clock: any CaptionClock
    private var calls: [Date] = []
    private var running = false

    public init(
        configuration: BilingualArrangerConfiguration = .init(), transport: any HTTPTransport,
        secrets: any SecretProviding, clock: any CaptionClock = SystemCaptionClock()
    ) {
        self.configuration = configuration
        self.transport = transport
        self.secrets = secrets
        self.clock = clock
    }

    /// Số lần còn bấm được trong giờ này.
    public var remainingCalls: Int {
        let since = clock.now.addingTimeInterval(-3_600)
        return max(0, configuration.hourlyLimit - calls.filter { $0 > since }.count)
    }

    /// Sắp `source` thành bản nháp mới. `rules` là bản theo luật đang hiện (tiêu đề, thứ tự hát, so trang đã đổi).
    public func arrange(
        _ source: BilingualSource, rules: LyricsDraft, options: LyricsComposeOptions
    ) async throws -> BilingualArrangement {
        guard !source.isEmpty else { throw BilingualArrangerError.empty }
        guard source.wordCount <= configuration.maxWords else { throw BilingualArrangerError.tooLong }
        let body = try BilingualPrompt.body(source, options: options, configuration: configuration)
        let reply = try await complete(body)
        guard let data = reply.text.data(using: .utf8),
            let plan = try? JSONDecoder().decode(BilingualPlan.self, from: data)
        else { throw BilingualArrangerError.malformed }
        switch BilingualAssembler.assemble(plan, source: source, rules: rules, options: options) {
        case .success(let draft):
            return BilingualArrangement(draft: draft, usage: reply.usage, model: reply.model)
        case .failure(let problem):
            throw BilingualArrangerError.unusable(problem)
        }
    }

    /// Một lời gọi Messages dùng chung cho mọi việc AI của Trợ lý soạn (song ngữ, Trình bày bằng AI): giới hạn mỗi giờ,
    /// một lần chạy một lúc, khoá, thời hạn, thử lại một lần; trả chữ của các khối chữ.
    func complete(_ body: Data) async throws -> Reply {
        guard !running else { throw BilingualArrangerError.busy }
        let now = clock.now
        calls = calls.filter { $0 > now.addingTimeInterval(-3_600) }
        if calls.count >= max(0, configuration.hourlyLimit) {
            let oldest = calls.first ?? now
            throw BilingualArrangerError.hourlyLimit(retryAfter: max(0, oldest.timeIntervalSince(now) + 3_600))
        }
        guard let key = await secrets.secret(named: configuration.secretName), !key.isEmpty else {
            throw BilingualArrangerError.missingKey
        }
        try Task.checkCancellation()
        guard !running else { throw BilingualArrangerError.busy }
        running = true
        defer { running = false }
        calls.append(now)

        let response: HTTPResponse
        do {
            response = try await post(body, key: key, deadline: now.addingTimeInterval(timeout(for: body)))
        } catch let error as BilingualArrangerError where error == .offline {
            // K13: không tới được dịch vụ (mất mạng) thì không tốn tiền, không tính vào hạn mỗi giờ.
            if let index = calls.lastIndex(of: now) { calls.remove(at: index) }
            throw error
        }
        let reply = try read(response)
        try Task.checkCancellation()
        return reply
    }

    /// K13: thời hạn tăng theo cỡ lời gửi (văn bản dài cần AI viết lâu hơn): thêm 10 giây mỗi 8 KB, tối đa gấp bốn.
    public nonisolated func timeout(for body: Data) -> TimeInterval {
        let base = max(configuration.timeout, 1)
        return min(base + Double(body.count / 8_192) * 10, base * 4)
    }

    // MARK: - Gửi

    private func post(_ body: Data, key: String, deadline: Date) async throws -> HTTPResponse {
        var retried = false
        while true {
            try Task.checkCancellation()
            let remaining = deadline.timeIntervalSince(clock.now)
            guard remaining > 0 else { throw BilingualArrangerError.timedOut }
            var request = URLRequest(url: configuration.endpoint)
            request.httpMethod = "POST"
            request.timeoutInterval = remaining
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.setValue(configuration.apiVersion, forHTTPHeaderField: "anthropic-version")
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            if configuration.serverFallback {
                request.setValue(BilingualArrangerConfiguration.fallbackBeta, forHTTPHeaderField: "anthropic-beta")
            }
            request.httpBody = body

            let canRetry = !retried && deadline.timeIntervalSince(clock.now) > configuration.retryDelay
            let response: HTTPResponse
            do {
                response = try await send(request, within: remaining)
            } catch let error as BilingualArrangerError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                if let urlError = error as? URLError, urlError.code == .timedOut {
                    throw BilingualArrangerError.timedOut
                }
                guard canRetry else { throw BilingualArrangerError.offline }
                retried = true
                try await clock.sleep(for: configuration.retryDelay)
                continue
            }
            switch response.status {
            case 200..<300:
                return response
            case 401, 403:
                throw BilingualArrangerError.invalidKey
            case 429:
                throw BilingualArrangerError.rateLimited
            case 408, 500..<600:
                let retryable = response.headers["x-should-retry"]?.lowercased() != "false"
                guard retryable, canRetry else { throw BilingualArrangerError.unavailable(status: response.status) }
                retried = true
                try await clock.sleep(for: configuration.retryDelay)
            default:
                throw BilingualArrangerError.rejected(status: response.status)
            }
        }
    }

    /// Gửi, trả về muộn nhất sau `seconds` dù đường gửi có chịu huỷ hay không.
    private func send(_ request: URLRequest, within seconds: TimeInterval) async throws -> HTTPResponse {
        let transport = self.transport
        let clock = self.clock
        let race = ResponseRace()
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
                    race.finish(.failure(BilingualArrangerError.timedOut))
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

    // MARK: - Đọc trả lời

    struct Reply {
        var text: String
        var usage: ComposeAIUsage
        var model: String
    }

    /// Kiểm `stop_reason` trước khi đọc nội dung; ghi chi phí ngay khi có `usage` (cả khi trả lời bị bỏ).
    private func read(_ response: HTTPResponse) throws -> Reply {
        guard let message = try? JSONDecoder().decode(MessagesResponse.self, from: response.body) else {
            throw BilingualArrangerError.malformed
        }
        let usage = message.usage.map { ComposeAIUsage(reported: $0, configuration: configuration) } ?? ComposeAIUsage()
        lastUsage = usage
        totalUsage = totalUsage + usage
        switch message.stopReason ?? "end_turn" {
        case "refusal": throw BilingualArrangerError.refused
        case "max_tokens": throw BilingualArrangerError.truncated
        case "end_turn", "stop_sequence": break
        default: throw BilingualArrangerError.malformed
        }
        let text = message.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        guard !text.isEmpty else { throw BilingualArrangerError.malformed }
        return Reply(text: text, usage: usage, model: message.model ?? configuration.model)
    }
}

/// Phần `usage` của trả lời Messages.
struct MessagesUsage: Decodable {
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

/// Trả lời Messages, chỉ các trường cần. Khối không phải chữ (suy nghĩ, khối báo chuyển model dự phòng) bị bỏ qua.
struct MessagesResponse: Decodable {
    struct Block: Decodable {
        var type: String
        var text: String?
    }

    var model: String?
    var content: [Block]
    var stopReason: String?
    var usage: MessagesUsage?

    enum CodingKeys: String, CodingKey {
        case model, content, usage
        case stopReason = "stop_reason"
    }
}

/// Kết quả đầu tiên thắng; continuation được trả đúng một lần.
private final class ResponseRace: @unchecked Sendable {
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
