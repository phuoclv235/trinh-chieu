import Foundation
import Testing

@testable import LiveCaption

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Đồng hồ tay: `sleep` chờ tới khi test đẩy đồng hồ qua hạn (hoặc bị huỷ).
final class ManualClock: CaptionClock, @unchecked Sendable {
    private struct Sleeper {
        var id: Int
        var due: Date
        var continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()
    private var current = Clock.origin
    private var sleepers: [Sleeper] = []
    private var cancelled = Set<Int>()
    private var nextID = 0

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    var seconds: TimeInterval { now.timeIntervalSince(Clock.origin) }

    var sleeping: Int {
        lock.lock()
        defer { lock.unlock() }
        return sleepers.count
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func sleep(for seconds: TimeInterval) async throws {
        try Task.checkCancellation()
        guard seconds > 0 else { return }
        let (id, due) = locked {
            let id = nextID
            nextID += 1
            return (id, current.addingTimeInterval(seconds))
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                lock.lock()
                if cancelled.remove(id) != nil {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                sleepers.append(Sleeper(id: id, due: due, continuation: continuation))
                lock.unlock()
            }
        } onCancel: {
            lock.lock()
            if let index = sleepers.firstIndex(where: { $0.id == id }) {
                let sleeper = sleepers.remove(at: index)
                lock.unlock()
                sleeper.continuation.resume(throwing: CancellationError())
            } else {
                cancelled.insert(id)
                lock.unlock()
            }
        }
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        let now = current
        let due = sleepers.filter { $0.due <= now }
        sleepers.removeAll { $0.due <= now }
        lock.unlock()
        for sleeper in due { sleeper.continuation.resume() }
    }
}

/// Máy chủ Zoom giả: trả theo kịch bản từng yêu cầu, ghi lại mọi yêu cầu.
final class FakeZoom: HTTPTransport, @unchecked Sendable {
    enum Reply: Sendable {
        case status(Int, String = "")
        case failure
        /// Treo tới khi bị huỷ.
        case hang
    }

    struct Recorded: Sendable {
        var method: String
        var url: URL
        var body: String
        var contentType: String?

        var query: [String: String] {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
        }
        var seq: Int? { query["seq"].flatMap(Int.init) }
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private var fallbackPost: Reply
    private var seqReply: Reply
    private var recorded: [Recorded] = []

    init(seq: Reply = .status(200, "41"), posts: [Reply] = [], fallback: Reply = .status(200)) {
        seqReply = seq
        replies = posts
        fallbackPost = fallback
    }

    var requests: [Recorded] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    var posts: [Recorded] { requests.filter { $0.method == "POST" } }

    func setFallback(_ reply: Reply) {
        lock.lock()
        defer { lock.unlock() }
        fallbackPost = reply
    }

    private func take(_ request: URLRequest) -> Reply? {
        lock.lock()
        defer { lock.unlock() }
        // Như URLSession: việc gửi đã bị huỷ (quá hạn) thì không đi. Kiểm trong khoá để thứ tự ghi khớp thứ tự gửi
        // thật: hoặc ghi trước lúc bị huỷ (tức trước lần gửi lại), hoặc không ghi.
        if Task.isCancelled { return nil }
        let method = request.httpMethod ?? "GET"
        recorded.append(
            Recorded(
                method: method, url: request.url ?? URL(fileURLWithPath: "/"),
                body: String(decoding: request.httpBody ?? Data(), as: UTF8.self),
                contentType: request.value(forHTTPHeaderField: "content-type")))
        if method == "GET" { return seqReply }
        return replies.isEmpty ? fallbackPost : replies.removeFirst()
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        guard let reply = take(request) else { throw CancellationError() }
        switch reply {
        case .status(let code, let body):
            return HTTPResponse(status: code, body: Data(body.utf8))
        case .failure:
            throw URLError(.notConnectedToInternet)
        case .hang:
            try await Task.sleep(nanoseconds: 3_600_000_000_000)
            throw CancellationError()
        }
    }
}

@Suite("Phụ đề gốc của Zoom (TP.6)")
struct ZoomCaptionTests {
    static let address =
        "https://wmcc.zoom.us/closedcaption?id=200610693&ns=GZHkEA==&expire=86400&sparams=id%2Cns%2Cexpire"
        + "&signature=SECRETSIG123"

    static func endpoint() throws -> ZoomCaptionEndpoint {
        try ZoomCaptionEndpoint(pasted: address)
    }

    static func frame(_ lines: [CaptionLine], language: CaptionLanguage = .english) -> CaptionFrame {
        CaptionFrame(lines: [language: lines])
    }

    struct Rig {
        let clock = ManualClock()
        let zoom: FakeZoom
        let sender: ZoomCaptionSender

        init(_ zoom: FakeZoom = FakeZoom(), limits: ZoomCaptionSender.Limits = .init()) {
            self.zoom = zoom
            sender = ZoomCaptionSender(transport: zoom, clock: clock, limits: limits)
        }

        /// Đẩy đồng hồ từng bước nhỏ tới khi điều kiện đúng (tối đa `seconds` giây giả).
        func run(upTo seconds: TimeInterval = 60, until condition: () async -> Bool) async -> Bool {
            var elapsed = 0.0
            while elapsed <= seconds {
                for _ in 0..<200 {
                    if await condition() { return true }
                    await Task.yield()
                }
                clock.advance(0.1)
                elapsed += 0.1
            }
            return await condition()
        }

        /// Chờ việc gửi dừng hẳn (hàng chờ rỗng, không còn việc chạy).
        func idle() async -> Bool {
            await run {
                let working = await sender.isWorking
                let pending = await sender.pending
                return !working && pending == 0
            }
        }
    }

    // MARK: Địa chỉ

    @Test("Nhận địa chỉ phụ đề của Zoom, kể cả có khoảng trắng hai đầu và zoomgov")
    func acceptsZoomAddresses() throws {
        let endpoint = try ZoomCaptionEndpoint(pasted: "  \n" + Self.address + "\t ")
        #expect(endpoint.host == "wmcc.zoom.us")
        let gov = try ZoomCaptionEndpoint(pasted: "https://wmcc.zoomgov.com/closedcaption?id=1&signature=x")
        #expect(gov.host == "wmcc.zoomgov.com")
        _ = try ZoomCaptionEndpoint(pasted: "https://ZOOM.US/closedcaption?id=1")
    }

    @Test("Từ chối địa chỉ lạ, giả dạng, hỏng")
    func rejectsOtherAddresses() {
        let notZoom = [
            "http://wmcc.zoom.us/closedcaption?id=1",
            "https://example.com/closedcaption?id=1",
            "https://wmcc.zoom.us.example.com/closedcaption?id=1",
            "https://evilzoom.us/closedcaption?id=1",
            "https://zoom.us.evil.com/?id=1",
            "ftp://wmcc.zoom.us/?id=1",
            "https://user:pass@wmcc.zoom.us/closedcaption?id=1",
        ]
        for address in notZoom {
            #expect(throws: ZoomCaptionError.notAZoomAddress) { try ZoomCaptionEndpoint(pasted: address) }
        }
        let malformed = [
            "", "   ", "https://wmcc.zoom.us/closedcaption", "https://wmcc.zoom.us/closedcaption?id=",
            "https://wmcc.zoom.us/closed caption?id=1", "https://wmcc.zoom.us/closedcaption?id=1\n&ns=2",
            "https://wmcc.zoom.us/closedcaption?id=" + String(repeating: "a", count: 10_000), "zoom.us",
        ]
        for address in malformed {
            #expect(throws: ZoomCaptionError.malformed) { try ZoomCaptionEndpoint(pasted: address) }
        }
    }

    @Test("Địa chỉ gửi thay seq và lang có sẵn, không lặp tham số; địa chỉ seq giữ tham số xác thực")
    func buildsURLs() throws {
        let endpoint = try ZoomCaptionEndpoint(pasted: Self.address + "&seq=5&lang=fr-FR")
        let post = try #require(endpoint.postURL(seq: 7, languageTag: "vi-VN"))
        let items = URLComponents(url: post, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.filter { $0.name == "seq" }.map(\.value) == ["7"])
        #expect(items.filter { $0.name == "lang" }.map(\.value) == ["vi-VN"])
        #expect(items.first { $0.name == "signature" }?.value == "SECRETSIG123")
        let noLang = try #require(endpoint.postURL(seq: 8, languageTag: nil))
        #expect(!noLang.absoluteString.contains("lang="))
        let seq = try #require(endpoint.seqURL())
        #expect(seq.path == "/closedcaption/seq")
        #expect(!seq.absoluteString.contains("seq=") && seq.absoluteString.contains("id=200610693"))
        #expect(ZoomCaptionEndpoint.languageTag(for: .vietnamese) == "vi-VN")
        #expect(ZoomCaptionEndpoint.languageTag(for: .english) == "en-US")
        #expect(ZoomCaptionEndpoint.languageTag(for: CaptionLanguage(rawValue: "ko")) == nil)
    }

    @Test("Mã API không lộ ra mô tả địa chỉ, lỗi hay trạng thái")
    func secretNeverInStrings() throws {
        let endpoint = try Self.endpoint()
        let errors: [ZoomCaptionError] = [
            .notAZoomAddress, .malformed, .rejected(status: 403), .meetingEnded, .network,
        ]
        var strings = [
            "\(endpoint)", String(describing: endpoint), String(reflecting: endpoint), endpoint.host,
        ]
        strings += errors.map { "\($0)" }
        strings += errors.map { String(describing: ZoomCaptionStatus.stopped($0)) }
        for text in strings {
            #expect(!text.contains("SECRETSIG") && !text.contains("200610693") && !text.contains("closedcaption?"))
        }
    }

    // MARK: Cắt dòng

    @Test("Dòng 600 ký tự cắt thành 3 lần gửi ở ranh giới từ")
    func splitsLongLines() {
        let words = (0..<100).map { "từng\($0 % 10)" }
        let text = words.joined(separator: " ")
        let pieces = ZoomCaptionSender.split(text, maxLength: 200)
        #expect(pieces.count == 3 || pieces.count == 4)
        #expect(pieces.allSatisfy { $0.count <= 200 && !$0.hasPrefix(" ") && !$0.hasSuffix(" ") })
        #expect(pieces.joined(separator: " ") == text)
        #expect(ZoomCaptionSender.split("Ngắn.", maxLength: 200) == ["Ngắn."])
    }

    @Test("Dấu tổ hợp tiếng Việt không bị tách khỏi chữ; từ quá dài cắt giữa từ")
    func splitKeepsCombiningMarks() {
        // "Chúa" viết dạng tổ hợp: u + dấu sắc rời.
        let decomposed = "Chu\u{0301}a"
        let word = String(repeating: decomposed, count: 30)
        let pieces = ZoomCaptionSender.split(word, maxLength: 25)
        #expect(pieces.allSatisfy { $0.count <= 25 })
        #expect(pieces.joined() == word)
        #expect(pieces.allSatisfy { $0.unicodeScalars.first?.properties.isGraphemeExtend != true })
    }

    // MARK: Gửi

    @Test("Mỗi dòng gửi một lần dù khung lặp 100 lần; số thứ tự nối từ địa chỉ seq; chữ thuần UTF-8")
    func sendsEachLineOnce() async throws {
        let rig = Rig()
        await rig.sender.setEndpoint(try Self.endpoint())
        let first = captionLine("Chúa yêu thương bạn.")
        let second = captionLine("God loves you.")
        for _ in 0..<100 { await rig.sender.update(frame: Self.frame([first])) }
        for _ in 0..<100 { await rig.sender.update(frame: Self.frame([first, second])) }
        #expect(await rig.idle())
        let posts = rig.zoom.posts
        #expect(posts.map(\.body) == ["Chúa yêu thương bạn.", "God loves you."])
        #expect(posts.map(\.seq) == [42, 43])
        #expect(posts.allSatisfy { $0.query["lang"] == "en-US" && $0.query["signature"] == "SECRETSIG123" })
        #expect(posts.allSatisfy { $0.contentType == "text/plain; charset=utf-8" })
        #expect(rig.zoom.requests.filter { $0.method == "GET" }.count == 1)
        #expect(await rig.sender.stats.sent == 2)
        #expect(await rig.sender.status == .sending(sent: 2))
    }

    @Test("Bản sửa của dòng đã gửi không gửi lại")
    func revisionsNotResent() async throws {
        let rig = Rig()
        await rig.sender.setEndpoint(try Self.endpoint())
        let id = UUID()
        await rig.sender.update(frame: Self.frame([captionLine("We pray.", id: id)]))
        #expect(await rig.idle())
        await rig.sender.update(frame: Self.frame([captionLine("We pray together.", id: id)]))
        #expect(await rig.idle())
        #expect(rig.zoom.posts.map(\.body) == ["We pray."])
        #expect(await rig.sender.stats.revisionsIgnored == 1)
    }

    @Test("Dán mã hay đổi ngôn ngữ giữa chừng: chỉ gửi dòng mới")
    func onlyNewLinesAfterChanges() async throws {
        let rig = Rig()
        let old = captionLine("Old line.")
        await rig.sender.update(frame: Self.frame([old]))
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([old]))
        let shownVi = captionLine("Câu đang hiện.")
        var frame = Self.frame([old])
        frame.lines[.vietnamese] = [shownVi]
        await rig.sender.update(frame: frame)
        await rig.sender.setLanguage(.vietnamese)
        let newVi = captionLine("Câu mới.")
        frame.lines[.vietnamese] = [shownVi, newVi]
        frame.lines[.english] = [old, captionLine("New English.")]
        await rig.sender.update(frame: frame)
        #expect(await rig.idle())
        #expect(rig.zoom.posts.map(\.body) == ["Câu mới."])
        #expect(rig.zoom.posts.first?.query["lang"] == "vi-VN")
    }

    @Test("Không hỏi được số thứ tự: bắt đầu theo đồng hồ, không lùi")
    func seqFallsBackToClock() async throws {
        let rig = Rig(FakeZoom(seq: .status(500)))
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("One."), captionLine("Two.")]))
        #expect(await rig.idle())
        let start = ZoomCaptionSender.clockSeq(Clock.origin)
        let seqs = rig.zoom.posts.compactMap(\.seq)
        #expect(seqs.count == 2)
        #expect(seqs[0] > start && seqs[0] <= start + 10 && seqs[1] == seqs[0] + 1)
        let epoch = ZoomCaptionSender.clockSeqEpoch
        #expect(ZoomCaptionSender.clockSeq(Date(timeIntervalSince1970: epoch + 3_600)) == 36_000)
        // K23: qua nửa đêm UTC (7 giờ sáng VN) số không lùi.
        let beforeMidnight = Date(timeIntervalSince1970: epoch + 400 * 86_400 - 1)
        #expect(
            ZoomCaptionSender.clockSeq(beforeMidnight.addingTimeInterval(2))
                > ZoomCaptionSender.clockSeq(beforeMidnight))
        #expect(ZoomCaptionSender.clockSeq(Date(timeIntervalSince1970: 0)) == 0)
    }

    @Test("Lỗi tạm: thử lại cùng số thứ tự, trạng thái thử lại rồi về gửi")
    func retriesKeepSeq() async throws {
        let rig = Rig(FakeZoom(posts: [.status(500), .failure, .status(429), .status(200)]))
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("Grace.")]))
        #expect(await rig.run { await rig.sender.status.isRetrying })
        #expect(await rig.idle())
        #expect(rig.zoom.posts.map(\.seq) == [42, 42, 42, 42])
        #expect(await rig.sender.stats.retries == 3)
        #expect(await rig.sender.status == .sending(sent: 1))
    }

    @Test("Cuộc họp chưa bắt đầu (400): thử lại, không dừng")
    func meetingNotStartedRetries() async throws {
        let rig = Rig(FakeZoom(fallback: .status(400)))
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("Welcome.")]))
        // Thử ở 0; 0,5; 1,5; 3,5 giây; tới 8,5 giây thì dòng quá tuổi. Không dừng hẳn.
        #expect(await rig.run { rig.zoom.posts.count >= 4 })
        #expect(await rig.sender.status.isRetrying)
    }

    @Test("Zoom từ chối mã liên tục (403): dừng hẳn, không gửi gì nữa tới khi dán mã mới")
    func rejectionStops() async throws {
        let zoom = FakeZoom(fallback: .status(403))
        let rig = Rig(zoom)
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("One.")]))
        #expect(await rig.run { await rig.sender.status == .stopped(.rejected(status: 403)) })
        let count = zoom.requests.count
        await rig.sender.update(frame: Self.frame([captionLine("Two."), captionLine("Three.")]))
        _ = await rig.run(upTo: 20) { false }
        #expect(zoom.requests.count == count)
        #expect(zoom.posts.count == 3)
        // Dán mã mới: chạy lại.
        zoom.setFallback(.status(200))
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("Four.")]))
        #expect(await rig.idle())
        #expect(zoom.posts.last?.body == "Four.")
    }

    @Test("Cuộc họp đã kết thúc (404): dừng với lỗi kết thúc")
    func meetingEndedStops() async throws {
        let rig = Rig(FakeZoom(fallback: .status(404)))
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("Amen.")]))
        #expect(await rig.run { await rig.sender.status == .stopped(.meetingEnded) })
    }

    @Test("Hàng chờ đầy bỏ dòng cũ nhất")
    func overflowDropsOldest() async throws {
        let rig = Rig(limits: .init(maxQueue: 2))
        await rig.sender.setEndpoint(try Self.endpoint())
        let lines = (1...5).map { captionLine("Line \($0).") }
        await rig.sender.update(frame: Self.frame(lines))
        #expect(await rig.idle())
        #expect(rig.zoom.posts.map(\.body) == ["Line 4.", "Line 5."])
        #expect(await rig.sender.stats.droppedOverflow == 3)
    }

    @Test("Dòng chờ quá tuổi bị bỏ khi tới lượt")
    func staleLinesDropped() async throws {
        let zoom = FakeZoom(fallback: .failure)
        let rig = Rig(zoom, limits: .init(maxAge: 2))
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("Late one."), captionLine("Late two.")]))
        #expect(await rig.run { await rig.sender.stats.droppedStale == 2 })
        #expect(await rig.sender.pending == 0)
        #expect(Set(zoom.posts.map(\.body)) == ["Late one."])
    }

    @Test("Zoom treo: mỗi lần gửi hết hạn theo requestTimeout, không kẹt")
    func hangingRequestsTimeOut() async throws {
        let zoom = FakeZoom(seq: .hang, posts: [.hang], fallback: .status(200))
        let rig = Rig(zoom)
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("Peace.")]))
        #expect(await rig.idle())
        #expect(zoom.posts.map(\.body) == ["Peace.", "Peace."])
        #expect(await rig.sender.stats.sent == 1)
    }

    @Test("Xoá mã: dừng gửi, trạng thái chờ; Tắt phiên: bỏ hàng chờ, giữ mã")
    func clearAndReset() async throws {
        let zoom = FakeZoom(fallback: .failure)
        let rig = Rig(zoom)
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("A.")]))
        #expect(await rig.run { zoom.posts.count >= 1 })
        await rig.sender.reset()
        #expect(await rig.sender.pending == 0)
        zoom.setFallback(.status(200))
        await rig.sender.update(frame: Self.frame([captionLine("B.")]))
        #expect(await rig.idle())
        #expect(zoom.posts.last?.body == "B.")
        await rig.sender.setEndpoint(nil)
        #expect(await rig.sender.status == .idle)
        let count = zoom.requests.count
        await rig.sender.update(frame: Self.frame([captionLine("C.")]))
        _ = await rig.run(upTo: 5) { false }
        #expect(zoom.requests.count == count)
    }

    @Test("Trạng thái phát qua luồng statuses")
    func statusStream() async throws {
        let rig = Rig(FakeZoom(posts: [.status(503)]))
        await rig.sender.setEndpoint(try Self.endpoint())
        await rig.sender.update(frame: Self.frame([captionLine("Hi.")]))
        #expect(await rig.idle())
        await rig.sender.setEndpoint(nil)
        var seen: [String] = []
        for await status in rig.sender.statuses {
            switch status {
            case .idle: seen.append("idle")
            case .sending: seen.append("sending")
            case .retrying: seen.append("retrying")
            case .stopped: seen.append("stopped")
            }
            if seen.count == 4 { break }
        }
        #expect(seen == ["sending", "retrying", "sending", "idle"])
    }

    @Test("20 hạt giống khung ngẫu nhiên xen lỗi mạng: không sập, không treo, mỗi dòng gửi tối đa một lần")
    func randomized() async throws {
        let replies: [FakeZoom.Reply] = [
            .status(200), .status(200), .status(500), .failure, .status(429), .status(400),
        ]
        for seed in 0..<20 {
            var random = SeededGenerator(state: UInt64(seed))
            let script = (0..<60).map { _ in replies.randomElement(using: &random) ?? .status(200) }
            let rig = Rig(FakeZoom(posts: script))
            await rig.sender.setEndpoint(try Self.endpoint())
            var lines: [CaptionLine] = []
            for step in 0..<40 {
                if Bool.random(using: &random) {
                    lines.append(captionLine("Seed \(seed) line \(step)."))
                    lines = Array(lines.suffix(3))
                }
                if Int.random(in: 0..<10, using: &random) == 0, let last = lines.indices.last {
                    lines[last].text += " sửa"
                }
                await rig.sender.update(frame: Self.frame(lines))
                rig.clock.advance(Double.random(in: 0...1, using: &random))
                await Task.yield()
            }
            #expect(await rig.idle(), "Hạt giống \(seed) không về trạng thái nghỉ")
            let accepted = rig.zoom.posts
            let seqs = accepted.compactMap(\.seq)
            #expect(seqs == seqs.sorted(), "Hạt giống \(seed): số thứ tự lùi")
            let stats = await rig.sender.stats
            #expect(Set(accepted.map(\.body)).count >= stats.sent)
        }
    }
}

extension ZoomCaptionStatus {
    var isRetrying: Bool {
        if case .retrying = self { return true }
        return false
    }
}

@Suite("Phụ đề gốc của Zoom: tốc độ (ZoomCaptionPerformanceTests)")
struct ZoomCaptionPerformanceTests {
    @Test("update(frame:) trả về dưới 1 ms khi máy chủ treo")
    func updateIsFastWhileHanging() async throws {
        let zoom = FakeZoom(seq: .hang, fallback: .hang)
        let sender = ZoomCaptionSender(transport: zoom, clock: ManualClock())
        await sender.setEndpoint(try ZoomCaptionEndpoint(pasted: ZoomCaptionTests.address))
        let clock = ContinuousClock()
        let elapsed = await clock.measure {
            var lines: [CaptionLine] = []
            for index in 0..<200 {
                lines.append(captionLine("Line \(index)."))
                lines = Array(lines.suffix(3))
                await sender.update(frame: CaptionFrame(lines: [.english: lines]))
            }
        }
        let perCall = elapsed / 200
        #expect(perCall < .milliseconds(1), "Mỗi lần update mất \(perCall)")
        await sender.setEndpoint(nil)
    }
}
