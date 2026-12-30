import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Kết quả nút "Kiểm tra kết nối" ở Cài đặt › Phiên dịch › Dịch vụ (TP.4 mục 3, mẫu TP.4m `settings-translation.html`).
public enum ServiceCheckResult: Sendable, Hashable {
    /// Dịch vụ nhận khoá; `latency` là thời gian một lượt hỏi đáp, giây.
    case connected(latency: TimeInterval)
    /// Chưa đặt khoá: không gửi gì.
    case missingKey
    /// Dịch vụ từ chối khoá (400 khoá sai của Google, 401, 403).
    case keyRejected
    /// Không có mạng hay không tới được máy chủ.
    case offline
    /// Quá thời hạn hay dịch vụ trả lỗi máy chủ.
    case noResponse
}

/// Kiểm khoá của hai dịch vụ phiên dịch bằng một yêu cầu nhỏ nhất có thể và **không tốn tiền**: đọc danh sách model
/// (`GET …/models`), không gửi tiếng hay chữ nào của buổi nhóm. Thời hạn mặc định 5 giây. Khoá chỉ nằm ở tiêu đề xác
/// thực, không ở địa chỉ, không vào kết quả hay nhật ký.
public enum ServiceConnectionCheck {
    public static let defaultTimeout: TimeInterval = 5

    /// Gemini (nhận dạng tiếng nói). Khoá gửi ở tiêu đề `x-goog-api-key`.
    public static func gemini(
        secrets: any SecretProviding, transport: any HTTPTransport = URLSessionTransport(),
        clock: any CaptionClock = SystemCaptionClock(), timeout: TimeInterval = defaultTimeout,
        secretName: String = "gemini"
    ) async -> ServiceCheckResult {
        guard let key = await usableKey(secrets, secretName) else { return .missingKey }
        var request = URLRequest(url: geminiModelsURL)
        request.httpMethod = "GET"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = timeout
        return await run(request, transport: transport, clock: clock, timeout: timeout)
    }

    /// Claude (dịch). Khoá gửi ở tiêu đề `x-api-key`.
    public static func anthropic(
        secrets: any SecretProviding, transport: any HTTPTransport = URLSessionTransport(),
        clock: any CaptionClock = SystemCaptionClock(), timeout: TimeInterval = defaultTimeout,
        configuration: ClaudeTranslatorConfiguration = ClaudeTranslatorConfiguration()
    ) async -> ServiceCheckResult {
        guard let key = await usableKey(secrets, configuration.secretName) else { return .missingKey }
        var request = URLRequest(url: anthropicModelsURL)
        request.httpMethod = "GET"
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(configuration.apiVersion, forHTTPHeaderField: "anthropic-version")
        request.timeoutInterval = timeout
        return await run(request, transport: transport, clock: clock, timeout: timeout)
    }

    // swift-format-ignore: NeverForceUnwrap
    static let geminiModelsURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1")!
    // swift-format-ignore: NeverForceUnwrap
    static let anthropicModelsURL = URL(string: "https://api.anthropic.com/v1/models?limit=1")!

    /// Đổi mã trả lời thành kết quả. 429 (quá hạn mức) nghĩa là khoá đúng, dịch vụ có trả lời.
    static func classify(status: Int, latency: TimeInterval) -> ServiceCheckResult {
        switch status {
        case 200..<300, 429: .connected(latency: latency)
        case 400, 401, 403: .keyRejected
        default: .noResponse
        }
    }

    private static func usableKey(_ secrets: any SecretProviding, _ name: String) async -> String? {
        guard let key = await secrets.secret(named: name)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !key.isEmpty
        else { return nil }
        return key
    }

    private static func run(
        _ request: URLRequest, transport: any HTTPTransport, clock: any CaptionClock, timeout: TimeInterval
    ) async -> ServiceCheckResult {
        let started = clock.now
        let race = CheckRace()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ServiceCheckResult, Never>) in
                race.onFinish { continuation.resume(returning: $0) }
                let work = Task {
                    do {
                        let response = try await transport.send(request)
                        race.finish(classify(status: response.status, latency: clock.now.timeIntervalSince(started)))
                    } catch let error as URLError where error.code == .timedOut {
                        race.finish(.noResponse)
                    } catch {
                        race.finish(.offline)
                    }
                }
                let timer = Task {
                    // im-lang: sleep chỉ ném khi bị huỷ, tức đường gửi đã về đích trước; kết quả bị bỏ qua.
                    try? await clock.sleep(for: timeout)
                    race.finish(.noResponse)
                }
                race.onCancel {
                    work.cancel()
                    timer.cancel()
                }
            }
        } onCancel: {
            race.finish(.noResponse)
        }
    }
}

/// Lần về đích đầu tiên thắng; các lần sau bỏ qua. Đường gửi không chịu huỷ cũng không giữ người gọi quá thời hạn.
private final class CheckRace: @unchecked Sendable {
    private let lock = NSLock()
    private var result: ServiceCheckResult?
    private var finishHandler: (@Sendable (ServiceCheckResult) -> Void)?
    private var cancelHandler: (@Sendable () -> Void)?

    func onFinish(_ handler: @escaping @Sendable (ServiceCheckResult) -> Void) {
        lock.lock()
        if let result {
            lock.unlock()
            handler(result)
            return
        }
        finishHandler = handler
        lock.unlock()
    }

    func onCancel(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        if result != nil {
            lock.unlock()
            handler()
            return
        }
        cancelHandler = handler
        lock.unlock()
    }

    func finish(_ value: ServiceCheckResult) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = value
        let finish = finishHandler
        let cancel = cancelHandler
        finishHandler = nil
        cancelHandler = nil
        lock.unlock()
        finish?(value)
        cancel?()
    }
}
