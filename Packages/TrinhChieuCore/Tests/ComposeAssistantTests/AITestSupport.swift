import ComposeAssistant
import Foundation
import LiveCaption

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Lời mẫu tự soạn (không chép lời có bản quyền).
let sampleVietnamese = """
    Câu 1
    Sáng nay con đến trước mặt Ngài, lòng con dâng lên lời cảm tạ
    Ngài là ánh sáng soi đường con đi

    Điệp khúc
    Hát lên, hát lên ca ngợi Chúa
    Tình yêu Ngài còn mãi muôn đời
    """

let sampleEnglish = """
    Morning light, I come to You, my heart gives thanks to You
    You are the light that guides my way

    Sing out, sing out and praise the Lord
    Your love endures forever more
    """

/// Trả lời đúng cho lời mẫu, mức 4 dòng mỗi trang (2 dòng mỗi thứ tiếng).
let goodPlan = BilingualPlan(sections: [
    .init(
        label: "Câu 1",
        pages: [
            .init(vi: [[1, 0, 6], [1, 7, 13]], en: [[1, 0, 5], [1, 6, 11]]),
            .init(vi: [[2, 0, 7]], en: [[2, 0, 7]]),
        ]),
    .init(label: "Điệp khúc", pages: [.init(vi: [[3, 0, 6], [4, 0, 6]], en: [[3, 0, 7], [4, 0, 4]])]),
])

let sampleSource = BilingualSource(vietnamese: sampleVietnamese, english: sampleEnglish)
let sampleRules = LyricsComposer.compose(sampleVietnamese)

/// Thân trả lời Messages với một khối chữ.
func messageBody(
    text: String?, stop: String = "end_turn", input: Int = 1_500, output: Int = 900, model: String = "claude-sonnet-5-5"
) -> Data {
    var content: [[String: Any]] = [["type": "thinking", "thinking": ""]]
    if let text { content.append(["type": "text", "text": text]) }
    let object: [String: Any] = [
        "id": "msg_test", "type": "message", "role": "assistant", "model": model, "content": content,
        "stop_reason": stop,
        "usage": [
            "input_tokens": input, "output_tokens": output, "cache_read_input_tokens": 0,
            "cache_creation_input_tokens": 0,
        ],
    ]
    return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
}

func planText(_ plan: BilingualPlan) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return String(decoding: (try? encoder.encode(plan)) ?? Data(), as: UTF8.self)
}

func ok(_ plan: BilingualPlan) -> FakeTransport.Step {
    .response(HTTPResponse(status: 200, body: messageBody(text: planText(plan))))
}

/// Đường gửi giả: trả lần lượt các bước đã định; hết bước thì lặp bước cuối. Ghi lại các yêu cầu.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    enum Step {
        case response(HTTPResponse)
        case failure(URLError.Code)
        /// Không bao giờ trả lời (chỉ dừng khi bị huỷ).
        case hang
    }

    private let lock = NSLock()
    private var steps: [Step]
    private var recorded: [URLRequest] = []

    init(_ steps: [Step]) {
        self.steps = steps
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let step = lock.withLock {
            recorded.append(request)
            return steps.count > 1 ? steps.removeFirst() : steps.first
        }
        switch step {
        case .response(let response): return response
        case .failure(let code): throw URLError(code)
        case .hang, .none:
            try await Task.sleep(nanoseconds: 3_600_000_000_000)
            throw CancellationError()
        }
    }
}

/// Đồng hồ giả: giờ đặt được; chờ ngắn (nhịp thử lại) trả ngay; chờ dài (hẹn giờ thời hạn) treo tới khi bị huỷ, trừ
/// khi `expireTimers` bật thì trả ngay (giả hết giờ, không phải chờ thật).
final class FakeClock: CaptionClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_800_000_000)
    private var expire: Bool
    private var shortSleeps: [TimeInterval] = []

    init(expireTimers: Bool = false) {
        self.expire = expireTimers
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    var retrySleeps: [TimeInterval] {
        lock.lock()
        defer { lock.unlock() }
        return shortSleeps
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }

    func sleep(for seconds: TimeInterval) async throws {
        let expire = lock.withLock {
            if seconds <= 5 { shortSleeps.append(seconds) }
            return self.expire
        }
        if seconds <= 5 || expire { return }
        try await Task.sleep(nanoseconds: 3_600_000_000_000)
    }
}

func arranger(
    _ transport: FakeTransport, clock: FakeClock = FakeClock(), key: String? = "khoa-gia",
    configuration: BilingualArrangerConfiguration = .init()
) -> BilingualArranger {
    let secrets = StaticSecrets(key.map { ["anthropic": $0] } ?? [:])
    return BilingualArranger(configuration: configuration, transport: transport, secrets: secrets, clock: clock)
}

/// Lỗi ném ra từ một lần sắp, hoặc `nil` khi thành công.
func arrangeError(
    _ arranger: BilingualArranger, source: BilingualSource = sampleSource, rules: LyricsDraft = sampleRules
) async -> (any Error)? {
    do {
        _ = try await arranger.arrange(source, rules: rules, options: LyricsComposeOptions())
        return nil
    } catch {
        return error
    }
}
