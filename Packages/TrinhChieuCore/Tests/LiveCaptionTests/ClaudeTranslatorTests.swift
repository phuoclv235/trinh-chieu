import Foundation
import Testing

@testable import LiveCaption

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Máy chủ giả trong tiến trình: trả lời theo kịch bản từng lượt, ghi lại mọi yêu cầu.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    enum Reply: Sendable {
        case response(HTTPResponse)
        case delayed(TimeInterval, HTTPResponse)
        case failure(URLError.Code)
        /// Đường gửi treo, không chịu huỷ (trả lời sau `seconds` dù đã bị huỷ).
        case stubborn(TimeInterval, HTTPResponse)
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private let fallback: Reply
    private var recorded: [URLRequest] = []

    init(_ replies: [Reply], fallback: Reply = .response(FakeTransport.ok("Hello"))) {
        self.replies = replies
        self.fallback = fallback
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private func take(_ request: URLRequest) -> Reply {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(request)
        return replies.isEmpty ? fallback : replies.removeFirst()
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let reply = take(request)
        switch reply {
        case .response(let response):
            return response
        case .delayed(let seconds, let response):
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            return response
        case .failure(let code):
            throw URLError(code)
        case .stubborn(let seconds, let response):
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { continuation.resume() }
            }
            return response
        }
    }

    static func ok(
        _ text: String, input: Int = 300, output: Int = 20, cacheRead: Int = 0, stop: String = "end_turn"
    ) -> HTTPResponse {
        let object: [String: Any] = [
            "id": "msg_test", "type": "message", "role": "assistant",
            "content": [["type": "text", "text": text]], "stop_reason": stop,
            "usage": [
                "input_tokens": input, "output_tokens": output, "cache_read_input_tokens": cacheRead,
                "cache_creation_input_tokens": 0,
            ],
        ]
        let body = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return HTTPResponse(status: 200, headers: ["Content-Type": "application/json"], body: body)
    }

    static func status(_ code: Int, headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(status: code, headers: headers, body: Data(#"{"type":"error","error":{"type":"x"}}"#.utf8))
    }
}

let fakeKey = "sk-ant-test-0000-KHOA-GIA"

/// Thời hạn "coi như không có" cho test không thử thời hạn. Dưới Thread Sanitizer cả bộ 4.199 test chạy cùng lúc nên
/// một lần chờ có thể trễ hơn 10 phút; hạn 600 giây cũ hết giữa chừng làm bộ dịch thôi thử lại đúng như thiết kế, và
/// test thử lại chỉ thấy một yêu cầu (docs/nhat-ky-loi-ci.md CI-65). Test nào thử thời hạn thì đặt `timeout` riêng.
let noDeadline: TimeInterval = 86_400

func makeTranslator(
    _ transport: FakeTransport, timeout: TimeInterval = noDeadline, maxConcurrent: Int = 4, maxQueue: Int = 6,
    retryDelays: [TimeInterval] = [0.01, 0.02], offline: TimeInterval = 5,
    model: String = ClaudeTranslatorConfiguration.haiku, secrets: [String: String] = ["anthropic": fakeKey]
) -> ClaudeTranslator {
    ClaudeTranslator(
        configuration: ClaudeTranslatorConfiguration(
            model: model, timeout: timeout, maxConcurrent: maxConcurrent, maxQueue: maxQueue, retryDelays: retryDelays,
            offlineRetryInterval: offline),
        transport: transport, secrets: StaticSecrets(secrets))
}

let viRequest = TranslationRequest(
    text: "Chúng ta hãy cùng cầu nguyện cho Hội Thánh.", source: .vietnamese, target: .english,
    context: ["Xin mời anh chị em đứng dậy."])

func errorOf(_ body: () async throws -> String) async -> (any Error)? {
    do {
        _ = try await body()
        return nil
    } catch {
        return error
    }
}

@Suite("Bộ dịch Claude")
struct ClaudeTranslatorTests {
    @Test("Thành công: trả bản dịch, tiêu đề đúng, khoá chỉ nằm ở tiêu đề xác thực")
    func success() async throws {
        let transport = FakeTransport([.response(FakeTransport.ok(" Let us pray for the church. "))])
        let translator = makeTranslator(transport)
        let text = try await translator.translate(viRequest)
        #expect(text == "Let us pray for the church.")
        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == fakeKey)
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "content-type") == "application/json")
        let body = try #require(request.httpBody)
        let bodyText = String(decoding: body, as: UTF8.self)
        #expect(!bodyText.contains(fakeKey))
        for (name, value) in request.allHTTPHeaderFields ?? [:] where name.lowercased() != "x-api-key" {
            #expect(!value.contains(fakeKey))
        }
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["model"] as? String == "claude-haiku-5-5")
        #expect((json["thinking"] as? [String: Any])?["type"] as? String == "disabled")
        #expect((json["output_config"] as? [String: Any])?["effort"] as? String == "low")
        let system = try #require(json["system"] as? [[String: Any]])
        #expect(system.first?["text"] as? String == TranslationPrompt.vietnameseToEnglish)
        #expect((system.first?["cache_control"] as? [String: Any])?["type"] as? String == "ephemeral")
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages.first?["role"] as? String == "user")
        #expect(messages.first?["content"] as? String == TranslationPrompt.make(viRequest).user)
        let usage = await translator.usage
        #expect(usage.inputTokens == 300 && usage.outputTokens == 20 && usage.succeeded == 1)
        #expect(abs(usage.estimatedCostUSD - (300 * 0.10 + 20 * 0.50) / 1_000_000) < 1e-12)
        #expect(await translator.health == .ok)
    }

    @Test("Sonnet 5.5 dùng between_tools; model lạ không gửi thinking")
    func thinkingPerModel() async throws {
        for (model, expected) in [(ClaudeTranslatorConfiguration.sonnet, "between_tools"), ("claude-x-test", nil)] {
            let transport = FakeTransport([])
            _ = try await makeTranslator(transport, model: model).translate(viRequest)
            let body = try #require(transport.requests.first?.httpBody)
            let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect((json["thinking"] as? [String: Any])?["type"] as? String == expected)
            #expect(json["model"] as? String == model)
        }
    }

    @Test("Bối cảnh buổi nhóm nằm cuối khối hệ thống có lưu đệm, không vào khối người dùng")
    func eventContextInCachedSystem() throws {
        let configuration = ClaudeTranslatorConfiguration(eventContext: "Diễn giả: Mục sư Lee")
        let body = try ClaudeTranslator.body(for: viRequest, configuration: configuration)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let system = try #require(json["system"] as? [[String: Any]])
        let text = try #require(system.first?["text"] as? String)
        #expect(text.hasPrefix(TranslationPrompt.vietnameseToEnglish))
        #expect(text.hasSuffix("Diễn giả: Mục sư Lee"))
        #expect((system.first?["cache_control"] as? [String: Any])?["type"] as? String == "ephemeral")
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.first?["content"] as? String == TranslationPrompt.make(viRequest).user)
    }

    @Test("429 rồi thành công: thử lại một lần")
    func rateLimitThenSuccess() async throws {
        let transport = FakeTransport([
            .response(FakeTransport.status(429, headers: ["retry-after": "0"])), .response(FakeTransport.ok("Amen.")),
        ])
        let translator = makeTranslator(transport)
        #expect(try await translator.translate(viRequest) == "Amen.")
        #expect(transport.requests.count == 2)
        #expect(await translator.usage.retries == 1)
    }

    @Test("500 liên tiếp: thử tối đa 2 lần rồi báo unavailable")
    func repeatedServerErrors() async {
        let transport = FakeTransport([], fallback: .response(FakeTransport.status(500)))
        let translator = makeTranslator(transport)
        let error = await errorOf { try await translator.translate(viRequest) }
        #expect(error as? ClaudeTranslatorError == .unavailable(status: 500))
        #expect(transport.requests.count == 3)
        #expect(await translator.usage.failed == 1)
    }

    @Test("x-should-retry: false thì không thử lại")
    func shouldNotRetry() async {
        let transport = FakeTransport([.response(FakeTransport.status(529, headers: ["x-should-retry": "false"]))])
        let error = await errorOf { try await makeTranslator(transport).translate(viRequest) }
        #expect(error as? ClaudeTranslatorError == .unavailable(status: 529))
        #expect(transport.requests.count == 1)
    }

    @Test("Đứt giữa chừng: báo offline, không treo")
    func connectionLost() async {
        let transport = FakeTransport([.failure(.networkConnectionLost)])
        let error = await errorOf { try await makeTranslator(transport).translate(viRequest) }
        #expect(error as? ClaudeTranslatorError == .offline)
    }

    @Test("Trả lời rác, cụt, sai kiểu: malformed; không sập")
    func garbage() async {
        for body in ["", "not json", "{", #"{"content": 5}"#, #"[1,2,3]"#, String(repeating: "x", count: 100_000)] {
            let transport = FakeTransport([.response(HTTPResponse(status: 200, body: Data(body.utf8)))])
            let error = await errorOf { try await makeTranslator(transport).translate(viRequest) }
            #expect(error as? ClaudeTranslatorError == .malformed, "\(body.prefix(20))")
        }
    }

    @Test("Trả lời dài hơn 4 lần chữ nguồn: malformed")
    func tooLong() async {
        let long = String(repeating: "Let us pray. ", count: 40)
        let transport = FakeTransport([.response(FakeTransport.ok(long))])
        let error = await errorOf { try await makeTranslator(transport).translate(viRequest) }
        #expect(error as? ClaudeTranslatorError == .malformed)
    }

    @Test("Trả lời rỗng: chữ rỗng (phiên coi là không có dòng); từ chối: refused")
    func emptyAndRefusal() async throws {
        let empty = FakeTransport([.response(FakeTransport.ok(""))])
        #expect(try await makeTranslator(empty).translate(viRequest) == "")
        let refusal = FakeTransport([.response(FakeTransport.ok("", stop: "refusal"))])
        let error = await errorOf { try await makeTranslator(refusal).translate(viRequest) }
        #expect(error as? ClaudeTranslatorError == .refused)
    }

    @Test("Khoá sai (401): dừng thử lại, báo invalidKey; đổi khoá thì gọi lại")
    func invalidKey() async throws {
        let transport = FakeTransport(
            [.response(FakeTransport.status(401))], fallback: .response(FakeTransport.ok("Ok.")))
        let translator = makeTranslator(transport)
        let first = await errorOf { try await translator.translate(viRequest) }
        #expect(first as? ClaudeTranslatorError == .invalidKey)
        #expect(await translator.health == .invalidKey)
        let second = await errorOf { try await translator.translate(viRequest) }
        #expect(second as? ClaudeTranslatorError == .invalidKey)
        #expect(transport.requests.count == 1)
        await translator.resetKey()
        #expect(try await translator.translate(viRequest) == "Ok.")
    }

    @Test("Chưa đặt khoá: missingKey, không gửi gì")
    func missingKey() async {
        let transport = FakeTransport([])
        let translator = makeTranslator(transport, secrets: [:])
        let error = await errorOf { try await translator.translate(viRequest) }
        #expect(error as? ClaudeTranslatorError == .missingKey)
        #expect(transport.requests.isEmpty)
        #expect(await translator.health == .missingKey)
    }

    @Test("Lỗi không bao giờ chứa khoá hay chữ buổi nhóm")
    func errorsHaveNoSecrets() {
        let errors: [ClaudeTranslatorError] = [
            .missingKey, .invalidKey, .offline, .timedOut, .dropped, .unavailable(status: 500), .rejected(status: 400),
            .malformed, .refused,
        ]
        for error in errors {
            let text = String(describing: error) + error.localizedDescription
            #expect(!text.contains(fakeKey))
            #expect(!text.contains("Hội Thánh"))
        }
    }

    @Test("Phiên phụ đề với bộ dịch mất mạng: không ném lỗi, không treo, không có dòng dịch")
    func sessionSurvivesNetworkFailure() async {
        let transport = FakeTransport([], fallback: .failure(.notConnectedToInternet))
        // Một yêu cầu một lúc: các cụm sau chờ hàng, tới lượt thì thấy đang mất mạng và không gửi.
        let translator = makeTranslator(transport, maxConcurrent: 1, offline: 60)
        let clock = FakeCaptionClock()
        let session = CaptionSession(
            configuration: CaptionSessionConfiguration(targets: [.english]), translator: translator,
            scripture: FakeScripture(), glossary: .standard, clock: clock, origin: Clock.origin)
        for index in 0..<4 {
            clock.set(Double(index) + 1)
            await session.ingest(segment("Câu số \(index) của bài giảng hôm nay.", Double(index), Double(index) + 1))
        }
        let failed = await eventually { await session.stats.failed >= 4 }
        #expect(failed)
        #expect(await session.frame().lines[.english, default: []].isEmpty)
        #expect(transport.requests.count == 1)
    }
}

/// Test hẹn giờ theo đồng hồ thật: chạy riêng, tuần tự (tên suite có "PerformanceTests", xem `scripts/check.sh`),
/// không chạy dưới Thread Sanitizer vì lịch của máy CI có lúc trễ hàng phút.
@Suite("Bộ dịch Claude: thời hạn và hàng chờ")
struct ClaudeTranslatorPerformanceTests {
    @Test("Chậm quá thời hạn: ném timedOut, không chờ trả lời")
    func slowTimesOut() async {
        let transport = FakeTransport([.delayed(120, FakeTransport.ok("late"))])
        let translator = makeTranslator(transport, timeout: 0.3)
        let started = Date()
        let error = await errorOf { try await translator.translate(viRequest) }
        #expect(error as? ClaudeTranslatorError == .timedOut)
        #expect(Date().timeIntervalSince(started) < 2.5)
    }

    @Test("Hết thời hạn thì không thử lại dù còn lượt")
    func noRetryPastDeadline() async {
        let transport = FakeTransport([], fallback: .response(FakeTransport.status(503)))
        let translator = makeTranslator(transport, timeout: 0.2, retryDelays: [1, 1])
        let error = await errorOf { try await translator.translate(viRequest) }
        #expect(error as? ClaudeTranslatorError == .unavailable(status: 503))
        #expect(transport.requests.count == 1)
    }

    @Test("Mất mạng: báo offline, không gọi lại trong nhịp chờ, hết nhịp thì thử lại và về ok")
    func offlineThenRecover() async throws {
        let transport = FakeTransport(
            [.failure(.notConnectedToInternet)], fallback: .response(FakeTransport.ok("Hi.")))
        let translator = makeTranslator(transport, offline: 0.3)
        let first = await errorOf { try await translator.translate(viRequest) }
        #expect(first as? ClaudeTranslatorError == .offline)
        #expect(await translator.health == .offline)
        let second = await errorOf { try await translator.translate(viRequest) }
        #expect(second as? ClaudeTranslatorError == .offline)
        #expect(transport.requests.count == 1)
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(try await translator.translate(viRequest) == "Hi.")
        #expect(await translator.health == .ok)
    }

    @Test("Hàng chờ quá maxQueue: bỏ cụm cũ nhất chưa gửi")
    func queueDropsOldest() async throws {
        let transport = FakeTransport(
            [.delayed(0.8, FakeTransport.ok("first"))], fallback: .response(FakeTransport.ok("Ok.")))
        let translator = makeTranslator(transport, timeout: noDeadline, maxConcurrent: 1, maxQueue: 2)
        var tasks: [Task<Result<String, ClaudeTranslatorError>, Never>] = []
        for _ in 0..<5 {
            tasks.append(
                Task {
                    do {
                        return .success(try await translator.translate(viRequest))
                    } catch {
                        return .failure(error as? ClaudeTranslatorError ?? .malformed)
                    }
                })
            try await Task.sleep(nanoseconds: 60_000_000)
        }
        var results: [Result<String, ClaudeTranslatorError>] = []
        for task in tasks { results.append(await task.value) }
        #expect(results[0] == .success("first"))
        #expect(results[1] == .failure(.dropped))
        #expect(results[2] == .failure(.dropped))
        #expect(results[3] == .success("Ok."))
        #expect(results[4] == .success("Ok."))
        #expect(await translator.usage.dropped == 2)
        #expect(transport.requests.count == 3)
    }

    @Test("Khoá bị từ chối khi cụm khác đang chờ hàng: cụm chờ không gửi bằng khoá đó")
    func queuedCallsStopAfterInvalidKey() async throws {
        let transport = FakeTransport([.delayed(0.3, FakeTransport.status(401))])
        let translator = makeTranslator(transport, timeout: noDeadline, maxConcurrent: 1)
        let first = Task { try await translator.translate(viRequest) }
        try await Task.sleep(nanoseconds: 50_000_000)
        let second = Task { try await translator.translate(viRequest) }
        _ = await first.result
        let error = await errorOf { try await second.value }
        #expect(error as? ClaudeTranslatorError == .invalidKey)
        #expect(transport.requests.count == 1)
    }

    @Test("Đường gửi treo không chịu huỷ: cụm đang gửi và cụm đang chờ hàng đều thôi đúng thời hạn")
    func stubbornTransportHonoursDeadline() async throws {
        let transport = FakeTransport(
            [.stubborn(120, FakeTransport.ok("late")), .stubborn(120, FakeTransport.ok("late"))],
            fallback: .response(FakeTransport.ok("Ok.")))
        let translator = makeTranslator(transport, timeout: 0.3, maxConcurrent: 1, retryDelays: [])
        let start = Date()
        let first = Task { try await translator.translate(viRequest) }
        try await Task.sleep(nanoseconds: 50_000_000)
        let second = Task { try await translator.translate(viRequest) }
        let firstError = await errorOf { try await first.value }
        let secondError = await errorOf { try await second.value }
        #expect(firstError as? ClaudeTranslatorError == .timedOut)
        #expect(secondError as? ClaudeTranslatorError == .timedOut)
        #expect(Date().timeIntervalSince(start) < 2)
    }

    @Test("Phiên huỷ cụm đang chờ hàng: cụm đó thôi chờ, các cụm khác vẫn chạy")
    func cancelWhileQueued() async throws {
        let transport = FakeTransport(
            [.delayed(0.5, FakeTransport.ok("first"))], fallback: .response(FakeTransport.ok("Ok.")))
        let translator = makeTranslator(transport, timeout: noDeadline, maxConcurrent: 1)
        let first = Task { try await translator.translate(viRequest) }
        try await Task.sleep(nanoseconds: 50_000_000)
        let waiting = Task { try await translator.translate(viRequest) }
        try await Task.sleep(nanoseconds: 50_000_000)
        waiting.cancel()
        let cancelled = await waiting.result
        #expect(throws: (any Error).self) { try cancelled.get() }
        #expect(try await first.value == "first")
        #expect(try await translator.translate(viRequest) == "Ok.")
    }
}
