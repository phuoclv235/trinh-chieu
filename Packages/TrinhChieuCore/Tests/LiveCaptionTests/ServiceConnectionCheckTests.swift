import Foundation
import Testing

@testable import LiveCaption

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private let testKey = "khoa-gia-chi-de-test"

@Suite("Kiểm tra kết nối dịch vụ phiên dịch")
struct ServiceConnectionCheckTests {
    @Test("Khoá đúng: Đã kết nối, khoá ở tiêu đề, không ở địa chỉ")
    func connected() async {
        let transport = FakeTransport([.response(HTTPResponse(status: 200))])
        let result = await ServiceConnectionCheck.gemini(
            secrets: StaticSecrets(["gemini": testKey]), transport: transport)
        guard case .connected(let latency) = result else {
            Issue.record("Kết quả \(result)")
            return
        }
        #expect(latency >= 0)
        let request = transport.requests.first
        #expect(request?.httpMethod == "GET")
        #expect(request?.value(forHTTPHeaderField: "x-goog-api-key") == testKey)
        #expect(request?.url?.absoluteString.contains(testKey) == false)
    }

    @Test("Claude: tiêu đề khoá và phiên bản API, đọc danh sách model không tốn tiền")
    func anthropicHeaders() async {
        let transport = FakeTransport([.response(HTTPResponse(status: 200))])
        let result = await ServiceConnectionCheck.anthropic(
            secrets: StaticSecrets(["anthropic": testKey]), transport: transport)
        #expect(result != .keyRejected)
        let request = transport.requests.first
        #expect(request?.url?.path == "/v1/models")
        #expect(request?.value(forHTTPHeaderField: "x-api-key") == testKey)
        #expect(request?.value(forHTTPHeaderField: "anthropic-version") != nil)
    }

    @Test("Chưa có khoá hay khoá rỗng: không gửi gì")
    func missingKey() async {
        let transport = FakeTransport([])
        #expect(await ServiceConnectionCheck.gemini(secrets: StaticSecrets([:]), transport: transport) == .missingKey)
        #expect(
            await ServiceConnectionCheck.anthropic(secrets: StaticSecrets(["anthropic": "  \n"]), transport: transport)
                == .missingKey)
        #expect(transport.requests.isEmpty)
    }

    @Test("Mã trả lời: 400, 401, 403 là khoá bị từ chối; 429 vẫn là kết nối; 5xx là không trả lời")
    func statuses() async {
        for (status, expected) in [(400, ServiceCheckResult.keyRejected), (401, .keyRejected), (403, .keyRejected)] {
            let transport = FakeTransport([.response(HTTPResponse(status: status))])
            #expect(
                await ServiceConnectionCheck.gemini(secrets: StaticSecrets(["gemini": testKey]), transport: transport)
                    == expected)
        }
        if case .connected = ServiceConnectionCheck.classify(status: 429, latency: 0.1) {
        } else {
            Issue.record("429 phải là đã kết nối")
        }
        #expect(ServiceConnectionCheck.classify(status: 503, latency: 0.1) == .noResponse)
    }

    @Test("Mất mạng: Không có mạng; quá hạn: Dịch vụ không trả lời")
    func offlineAndTimeout() async {
        let offline = FakeTransport([.failure(.notConnectedToInternet)])
        #expect(
            await ServiceConnectionCheck.gemini(secrets: StaticSecrets(["gemini": testKey]), transport: offline)
                == .offline)
        let timedOut = FakeTransport([.failure(.timedOut)])
        #expect(
            await ServiceConnectionCheck.gemini(secrets: StaticSecrets(["gemini": testKey]), transport: timedOut)
                == .noResponse)
    }

    @Test("Đường gửi treo không chịu huỷ: vẫn trả kết quả đúng hạn")
    func stubbornTransportHonoursDeadline() async {
        // Không đo giờ thật (máy CI bận làm lịch trễ hàng chục giây, 30/12): đường gửi sẽ trả 200 sau 30 giây, nên
        // kết quả "không trả lời" chứng tỏ hạn 0,2 giây thắng mà không chờ đường gửi.
        let transport = FakeTransport([.stubborn(30, HTTPResponse(status: 200))])
        let result = await ServiceConnectionCheck.anthropic(
            secrets: StaticSecrets(["anthropic": testKey]), transport: transport, timeout: 0.2)
        #expect(result == .noResponse)
    }
}

@Suite("Ước chi phí mỗi giờ phiên dịch")
struct InterpretationCostEstimateTests {
    @Test("Nhận dạng: giá công khai Gemini 3.5 Transcribe Live, model lạ chưa có giá")
    func recognition() {
        let perHour = InterpretationCostEstimate.recognitionUSDPerHour(model: GeminiLiveMessages.defaultModel)
        #expect(perHour.map { abs($0 - 0.54) < 0.0001 } == true)
        #expect(InterpretationCostEstimate.recognitionUSDPerHour(model: "model-la") == nil)
    }

    @Test("Dịch: đo từ buổi đủ dài; buổi ngắn hay số hỏng thì chưa ước")
    func translation() {
        let perHour = InterpretationCostEstimate.translationUSDPerHour(sessionCostUSD: 0.3, duration: 1800)
        #expect(perHour.map { abs($0 - 0.6) < 0.0001 } == true)
        #expect(InterpretationCostEstimate.translationUSDPerHour(sessionCostUSD: 0.3, duration: 120) == nil)
        #expect(InterpretationCostEstimate.translationUSDPerHour(sessionCostUSD: .nan, duration: 3600) == nil)
        #expect(InterpretationCostEstimate.totalUSDPerHour(recognition: 0.54, translation: nil) == nil)
        #expect(InterpretationCostEstimate.totalUSDPerHour(recognition: 0.54, translation: 0.6) == 0.54 + 0.6)
    }
}
