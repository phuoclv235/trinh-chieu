import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Trạng thái của phụ đề gốc Zoom, cho đèn trạng thái (TP.4).
public enum ZoomCaptionStatus: Sendable, Hashable {
    /// Chưa dán mã.
    case idle
    /// Đang chạy, số dòng đã gửi.
    case sending(sent: Int)
    /// Lỗi tạm, đang thử lại.
    case retrying(since: Date)
    /// Dừng hẳn, cần người trực dán mã mới.
    case stopped(ZoomCaptionError)
}

/// Gửi phụ đề đã chốt vào nút "CC" của chính Zoom qua mã API phụ đề bên thứ ba (TP.6).
///
/// Chỉ đọc khung phụ đề: ``update(frame:)`` chỉ xếp hàng rồi trả về ngay; việc gửi chạy riêng nên Zoom chậm hay hỏng
/// không làm chậm phiên dịch, màn chiếu hay trang điện thoại. Mỗi ``CaptionLine/id`` gửi đúng một lần (Zoom không cho
/// sửa dòng đã gửi). Giao thức theo bài "Integrating a third-party closed captioning service" của Zoom: `POST` chữ
/// thuần UTF-8, tham số `seq` tăng một giữa hai dòng mới, giữ nguyên khi thử lại; `GET …/seq` trả số cuối đã nhận.
public actor ZoomCaptionSender {
    public struct Limits: Sendable, Hashable {
        /// Ký tự mỗi lần gửi; dòng dài hơn cắt ở ranh giới từ thành nhiều lần gửi.
        public var maxLineLength: Int
        /// Giây giữa hai lần gửi.
        public var minInterval: TimeInterval
        /// Thời hạn một yêu cầu.
        public var requestTimeout: TimeInterval
        /// Quá thì bỏ dòng cũ nhất chưa gửi.
        public var maxQueue: Int
        /// Dòng chờ lâu hơn thì bỏ: chữ trễ vô ích.
        public var maxAge: TimeInterval
        /// Chờ trước các lần thử lại, rồi mỗi ``retryInterval`` giây.
        public var retryDelays: [TimeInterval]
        public var retryInterval: TimeInterval
        /// Số lần Zoom từ chối mã liền nhau (401, 403, 404, 405, 410) thì dừng hẳn. Zoom khuyên thử lại mọi mã lỗi
        /// nên không dừng ngay lần đầu; dừng hẳn để không gửi mãi vào một cuộc họp đã đóng.
        public var rejectionsToStop: Int

        public init(
            maxLineLength: Int = 200, minInterval: TimeInterval = 0.3, requestTimeout: TimeInterval = 3,
            maxQueue: Int = 8, maxAge: TimeInterval = 8, retryDelays: [TimeInterval] = [0.5, 1, 2],
            retryInterval: TimeInterval = 5, rejectionsToStop: Int = 3
        ) {
            self.maxLineLength = max(maxLineLength, 20)
            self.minInterval = Self.seconds(minInterval, fallback: 0.3)
            self.requestTimeout = max(Self.seconds(requestTimeout, fallback: 3), 0.1)
            self.maxQueue = max(maxQueue, 1)
            self.maxAge = max(Self.seconds(maxAge, fallback: 8), 0.1)
            self.retryDelays = retryDelays.map { Self.seconds($0, fallback: 1) }
            self.retryInterval = max(Self.seconds(retryInterval, fallback: 5), 0.1)
            self.rejectionsToStop = max(rejectionsToStop, 1)
        }

        private static func seconds(_ value: TimeInterval, fallback: TimeInterval) -> TimeInterval {
            value.isFinite && value >= 0 ? value : fallback
        }
    }

    /// Số đếm cho thống kê và test.
    public struct Stats: Sendable, Hashable {
        /// Lần gửi Zoom nhận (mỗi phần của dòng dài tính một).
        public var sent = 0
        /// Yêu cầu đã gửi đi, kể cả thử lại và hỏi số thứ tự.
        public var requests = 0
        public var retries = 0
        /// Phần bị bỏ vì chờ quá ``Limits/maxAge``.
        public var droppedStale = 0
        /// Phần bị bỏ vì hàng chờ đầy.
        public var droppedOverflow = 0
        /// Dòng không gửi vì đã gửi trước đó mà chữ đổi (bản sửa của lớp chốt sớm).
        public var revisionsIgnored = 0

        public init() {}
    }

    struct Piece: Sendable {
        var id: Int
        var text: String
        var enqueuedAt: Date
    }

    public let limits: Limits
    public nonisolated let statuses: AsyncStream<ZoomCaptionStatus>
    private let statusContinuation: AsyncStream<ZoomCaptionStatus>.Continuation
    private let transport: any HTTPTransport
    private let clock: any CaptionClock

    private var endpoint: ZoomCaptionEndpoint?
    private var language: CaptionLanguage = .english
    private var lastFrame = CaptionFrame()
    /// Chữ đã gửi theo mã dòng (giữ ``maxRemembered`` dòng gần nhất).
    private var sentText: [UUID: String] = [:]
    private var sentOrder: [UUID] = []
    private var queue: [Piece] = []
    private var nextPieceID = 0
    /// Số thứ tự của lần gửi thành công cuối; `nil` khi chưa hỏi Zoom.
    private var lastSeq: Int?
    private var worker: Task<Void, Never>?
    /// Tăng mỗi lần đổi mã, tắt hay dừng: việc gửi của lượt cũ bỏ kết quả.
    private var generation = 0
    public private(set) var status = ZoomCaptionStatus.idle
    public private(set) var stats = Stats()

    static let maxRemembered = 1_024

    public init(
        transport: any HTTPTransport, clock: any CaptionClock = SystemCaptionClock(), limits: Limits = .init()
    ) {
        self.transport = transport
        self.clock = clock
        self.limits = limits
        let (stream, continuation) = AsyncStream.makeStream(
            of: ZoomCaptionStatus.self, bufferingPolicy: .bufferingNewest(16))
        statuses = stream
        statusContinuation = continuation
    }

    deinit {
        worker?.cancel()
        statusContinuation.finish()
    }

    // MARK: - Điều khiển

    /// Đặt mã của cuộc họp. `nil`: dừng, xoá mã khỏi bộ nhớ. Mã mới: hỏi lại số thứ tự, chỉ gửi dòng mới từ lúc này.
    public func setEndpoint(_ endpoint: ZoomCaptionEndpoint?) {
        stopWorker()
        queue.removeAll()
        lastSeq = nil
        self.endpoint = endpoint
        markVisibleAsSent()
        setStatus(endpoint == nil ? .idle : .sending(sent: stats.sent))
    }

    /// Ngôn ngữ gửi lên Zoom (ngôn ngữ của "Cửa sổ phát và Zoom"). Đổi giữa chừng: bỏ hàng chờ, chỉ gửi dòng mới.
    public func setLanguage(_ language: CaptionLanguage) {
        guard language != self.language else { return }
        self.language = language
        queue.removeAll()
        markVisibleAsSent()
    }

    /// Khung mới của phiên: xếp hàng các dòng chưa gửi của ngôn ngữ đang chọn. Trả về ngay, không chờ mạng.
    public func update(frame: CaptionFrame) {
        lastFrame = frame
        guard endpoint != nil, !isStopped else { return }
        for line in frame.lines[language] ?? [] {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if let sent = sentText[line.id] {
                if sent != text {
                    stats.revisionsIgnored += 1
                    sentText[line.id] = text
                }
                continue
            }
            remember(line.id, text: text)
            let now = clock.now
            for piece in Self.split(text, maxLength: limits.maxLineLength) {
                queue.append(Piece(id: nextPieceID, text: piece, enqueuedAt: now))
                nextPieceID += 1
            }
        }
        if queue.count > limits.maxQueue {
            stats.droppedOverflow += queue.count - limits.maxQueue
            queue.removeFirst(queue.count - limits.maxQueue)
        }
        startWorkerIfNeeded()
    }

    /// Phiên Tắt: xoá hàng chờ, giữ mã và số thứ tự.
    public func reset() {
        stopWorker()
        queue.removeAll()
        if !isStopped, endpoint != nil { setStatus(.sending(sent: stats.sent)) }
    }

    /// Số phần đang chờ gửi (cho test và công cụ thử tay).
    public var pending: Int { queue.count }

    /// Đang có việc gửi chạy (cho test).
    var isWorking: Bool { worker != nil }

    // MARK: - Gửi

    private var isStopped: Bool {
        if case .stopped = status { return true }
        return false
    }

    private func startWorkerIfNeeded() {
        guard worker == nil, !queue.isEmpty, endpoint != nil, !isStopped else { return }
        let generation = self.generation
        worker = Task { await self.run(generation: generation) }
    }

    private func stopWorker() {
        generation += 1
        worker?.cancel()
        worker = nil
    }

    private func run(generation: Int) async {
        defer {
            if generation == self.generation { worker = nil }
        }
        if lastSeq == nil {
            let seq = await fetchSeq()
            guard generation == self.generation, !Task.isCancelled else { return }
            lastSeq = seq ?? Self.clockSeq(clock.now)
        }
        var rejections = 0
        var attempt = 0
        var failingSince: Date?
        while generation == self.generation, !Task.isCancelled, let piece = queue.first {
            guard let endpoint else { return }
            if clock.now.timeIntervalSince(piece.enqueuedAt) > limits.maxAge {
                queue.removeFirst()
                stats.droppedStale += 1
                continue
            }
            let seq = (lastSeq ?? 0) + 1
            let outcome = await post(piece.text, seq: seq, endpoint: endpoint)
            guard generation == self.generation, !Task.isCancelled else { return }
            switch outcome {
            case .success:
                lastSeq = seq
                stats.sent += 1
                queue.removeAll { $0.id == piece.id }
                rejections = 0
                attempt = 0
                failingSince = nil
                setStatus(.sending(sent: stats.sent))
                if !queue.isEmpty { try? await clock.sleep(for: limits.minInterval) }
                continue
            case .rejected(let error):
                rejections += 1
                if rejections >= limits.rejectionsToStop {
                    queue.removeAll()
                    setStatus(.stopped(error))
                    return
                }
            case .retry:
                rejections = 0
            }
            // Thử lại cùng số thứ tự; dòng quá tuổi bị bỏ ở vòng sau.
            let since = failingSince ?? clock.now
            failingSince = since
            setStatus(.retrying(since: since))
            stats.retries += 1
            let delay = attempt < limits.retryDelays.count ? limits.retryDelays[attempt] : limits.retryInterval
            attempt += 1
            try? await clock.sleep(for: delay)
        }
    }

    enum Outcome: Sendable, Hashable {
        case success
        case retry
        case rejected(ZoomCaptionError)
    }

    private func post(_ text: String, seq: Int, endpoint: ZoomCaptionEndpoint) async -> Outcome {
        guard let url = endpoint.postURL(seq: seq, languageTag: ZoomCaptionEndpoint.languageTag(for: language))
        else { return .rejected(.malformed) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = limits.requestTimeout
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "content-type")
        request.httpBody = Data(text.utf8)
        stats.requests += 1
        guard let response = await send(request) else { return .retry }
        return Self.outcome(status: response.status)
    }

    /// Phân loại mã trả lời. Zoom khuyên thử lại mọi mã (400 nghĩa là cuộc họp chưa bắt đầu); chỉ mã cho thấy địa chỉ
    /// không còn dùng được mới tính vào lần từ chối dẫn tới dừng hẳn.
    static func outcome(status: Int) -> Outcome {
        switch status {
        case 200..<300: .success
        case 404, 410: .rejected(.meetingEnded)
        case 401, 403, 405: .rejected(.rejected(status: status))
        default: .retry
        }
    }

    /// Hỏi số thứ tự cuối Zoom đã nhận; không hỏi được thì `nil`.
    private func fetchSeq() async -> Int? {
        guard let url = endpoint?.seqURL() else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = limits.requestTimeout
        stats.requests += 1
        guard let response = await send(request), (200..<300).contains(response.status) else { return nil }
        let text = String(decoding: response.body.prefix(64), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(text), value >= 0 else { return nil }
        return value
    }

    /// Gửi có thời hạn: trả `nil` khi lỗi mạng, quá hạn hay bị huỷ, kể cả khi đường gửi treo không chịu huỷ.
    private func send(_ request: URLRequest) async -> HTTPResponse? {
        await DeadlineRequest.send(request, via: transport, within: limits.requestTimeout, clock: clock)
    }

    // MARK: - Riêng

    private func setStatus(_ status: ZoomCaptionStatus) {
        guard status != self.status else { return }
        self.status = status
        statusContinuation.yield(status)
    }

    /// Các dòng đang hiện coi như đã gửi: dán mã hay đổi ngôn ngữ giữa chừng chỉ gửi dòng mới.
    private func markVisibleAsSent() {
        for line in lastFrame.lines[language] ?? [] where sentText[line.id] == nil {
            remember(line.id, text: line.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func remember(_ id: UUID, text: String) {
        sentText[id] = text
        sentOrder.append(id)
        if sentOrder.count > Self.maxRemembered {
            for old in sentOrder.prefix(sentOrder.count - Self.maxRemembered) { sentText[old] = nil }
            sentOrder.removeFirst(sentOrder.count - Self.maxRemembered)
        }
    }

    /// Mốc đếm của số thứ tự dự phòng: 2024-01-01 00:00 UTC.
    static let clockSeqEpoch: TimeInterval = 1_704_067_200

    /// Số thứ tự khi không hỏi được Zoom: số giây kể từ một mốc cố định nhân 10, để không lùi khi mở lại app.
    /// Không đếm từ nửa đêm UTC: nửa đêm UTC là 7 giờ sáng giờ VN, giữa buổi nhóm số sẽ lùi về gần 0 và Zoom bỏ dòng
    /// (K23).
    static func clockSeq(_ date: Date) -> Int {
        let seconds = date.timeIntervalSince1970 - clockSeqEpoch
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int(min(seconds * 10, Double(Int32.max) * 1_000))
    }

    /// Cắt chữ thành các phần không quá `maxLength` ký tự, ở ranh giới từ; từ dài hơn thì cắt giữa từ (theo ký tự
    /// hiển thị, không tách dấu tổ hợp khỏi chữ).
    static func split(_ text: String, maxLength: Int) -> [String] {
        guard text.count > maxLength else { return [text] }
        var pieces: [String] = []
        var current = ""
        for word in text.split(whereSeparator: \.isWhitespace) {
            var word = word
            while word.count > maxLength {
                if !current.isEmpty {
                    pieces.append(current)
                    current = ""
                }
                let cut = word.index(word.startIndex, offsetBy: maxLength)
                pieces.append(String(word[..<cut]))
                word = word[cut...]
            }
            if word.isEmpty { continue }
            if current.isEmpty {
                current = String(word)
            } else if current.count + 1 + word.count <= maxLength {
                current += " " + word
            } else {
                pieces.append(current)
                current = String(word)
            }
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }
}

/// Gửi HTTP có thời hạn theo đồng hồ của phiên: kết quả đầu tiên thắng; quá hạn thì huỷ đường gửi và trả `nil` ngay,
/// không chờ đường gửi treo.
enum DeadlineRequest {
    static func send(
        _ request: URLRequest, via transport: any HTTPTransport, within seconds: TimeInterval, clock: any CaptionClock
    ) async -> HTTPResponse? {
        let race = Race()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<HTTPResponse?, Never>) in
                let work = Task {
                    // Hết hạn hay bị huỷ trước khi việc gửi kịp chạy thì không gửi nữa: một yêu cầu cũ gửi muộn
                    // sẽ tới Zoom sau các dòng mới hơn, làm số thứ tự lùi.
                    guard !race.isFinished, !Task.isCancelled else { return }
                    race.finish(try? await transport.send(request))
                }
                let timer = Task {
                    try? await clock.sleep(for: seconds)
                    race.finish(nil)
                }
                race.onFinish {
                    work.cancel()
                    timer.cancel()
                }
                // Gắn continuation sau cùng: quá hạn thì việc gửi đã bị huỷ trước khi người gọi chạy tiếp và gửi lại,
                // nên yêu cầu cũ chưa kịp đi không còn đi muộn sau lần gửi lại (số thứ tự lùi, test chập chờn 15/12).
                race.install(continuation)
            }
        } onCancel: {
            race.finish(nil)
        }
    }

    /// Kết quả đầu tiên thắng; continuation được trả đúng một lần.
    private final class Race: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<HTTPResponse?, Never>?
        private var result: HTTPResponse??
        private var cleanup: (@Sendable () -> Void)?
        private var done = false

        /// Đã có kết quả (xong, quá hạn hay bị huỷ).
        var isFinished: Bool {
            lock.withLock { done }
        }

        func install(_ continuation: CheckedContinuation<HTTPResponse?, Never>) {
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(returning: result)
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

        func finish(_ outcome: HTTPResponse?) {
            lock.lock()
            guard !done else {
                lock.unlock()
                return
            }
            done = true
            let continuation = self.continuation
            self.continuation = nil
            if continuation == nil { result = .some(outcome) }
            let cleanup = self.cleanup
            self.cleanup = nil
            lock.unlock()
            // Huỷ việc gửi và đồng hồ trước khi trả kết quả, cùng lý do như trên.
            cleanup?()
            continuation?.resume(returning: outcome)
        }
    }
}
