import CoreModel
import Foundation
import LocalWeb

/// Phục vụ một yêu cầu `/node/…` đã đọc xong trên một kết nối của máy chủ web nội bộ (TM.5), phần không đụng mạng:
/// hỏi `NodeRouter`, ghi trả lời một lần, giữ luồng SSE tới khi luồng dừng hay máy con đi, hoặc đọc tệp media theo
/// từng khúc ở hàng đợi riêng rồi ghi ra. Tầng mạng chỉ đưa hàm ghi byte (`send`) và đóng kết nối sau khi hàm này
/// trả. Không ném lỗi: tệp mất, tệp đổi, đọc lỗi chỉ làm hỏng lượt tải đó.
public enum NodeConnection {
    /// Kết quả của một kết nối, cho nhật ký và test (không mang mã thiết bị).
    public enum Outcome: Sendable, Hashable {
        /// Đã trả một lần với mã này.
        case answered(Int)
        /// Đã giữ luồng sự kiện rồi đóng.
        case streamed
        /// Đã gửi tệp media: mã HTTP và số byte thân đã ghi.
        case media(status: Int, bytes: Int)
        /// Luồng Nguồn vào (TM.9) hay tiếng chương trình (TM.15): mã HTTP và số byte thân đã ghi.
        case input(status: Int, bytes: Int)
        /// Camera máy con gửi về (TM.12): mã HTTP và số byte đã đọc sau `101`.
        case uplink(status: Int, bytes: Int)
    }

    /// Ghi byte ra kết nối; `false` khi máy kia đã đi.
    public typealias Send = @Sendable (Data) async -> Bool
    /// Đọc tiếp tối đa chừng ấy byte; `nil` khi kết nối đã đóng (TM.12, chỉ đường `uplink` cần).
    public typealias Receive = @Sendable (Int) async -> [UInt8]?
    /// Đóng kết nối (một lần `Receive` đang chờ phải trả `nil`).
    public typealias Close = @Sendable () async -> Void

    /// Kết nối này là của máy con đã xác thực (TM.14); `false` khi máy con đã đủ kết nối.
    public typealias Identify = @Sendable (NodeID) async -> Bool

    /// Cỡ một khúc đọc tệp.
    public static let chunkSize = 256 * 1024
    /// Giây máy con chờ trước khi hỏi lại khi máy chủ đang bận chép (`503`).
    public static let busyRetryAfter = 5

    /// `identify`, `sent` (TM.14, tầng ứng dụng chỉ đưa cho máy con đường xa): hỏi trần kết nối theo mã thiết bị trước khi
    /// mở luồng hay gửi tệp (đủ thì `503 busy`), và đếm byte đã ghi của các trả lời đó.
    public static func serve(
        _ request: HTTPRequest,
        peer: NodePeer,
        router: NodeRouter,
        files: NodeMediaFiles,
        inputs: (any NodeInputServing)? = nil,
        uplinks: (any NodeUplinkServing)? = nil,
        programAudio: (any NodeProgramAudioServing)? = nil,
        now: Date,
        receive: Receive? = nil,
        close: Close? = nil,
        identify: Identify? = nil,
        sent: NodeSendLedger? = nil,
        library: StandbyLibraryFiles? = nil,
        send rawSend: @escaping Send
    ) async -> Outcome {
        let response = await router.respond(to: request, from: peer, now: now)
        var send = rawSend
        if let nodeID = response.nodeID {
            if let identify, !(await identify(nodeID)) {
                if case .eventStream(_, let subscription) = response {
                    await router.hub.unsubscribe(subscription)
                }
                _ = await answerError(503, "busy", retryAfter: busyRetryAfter, send: rawSend)
                return .answered(503)
            }
            if let sent {
                send = { data in
                    let ok = await rawSend(data)
                    if ok {
                        sent.record(bytes: data.count, nodeID: nodeID)
                    }
                    return ok
                }
            }
        }
        switch response {
        case .full(let status, let headers, let body):
            _ = await send(HTTPHead.full(status: status, headers: headers, body: body))
            return .answered(status)
        case .eventStream(let headers, let subscription):
            let hub = router.hub
            if await send(HTTPHead.data(status: 200, headers: headers, contentLength: nil)) {
                for await message in await hub.messages(subscription) {
                    guard await send(Data(message.text.utf8)) else {
                        break
                    }
                }
            }
            await hub.unsubscribe(subscription)
            return .streamed
        case .media(let nodeID, let media):
            let item = await router.hub.manifestItem(media.id)
            return await serveMedia(
                media, item: item, files: files, farNode: peer.link == .far ? nodeID : nil, send: send)
        case .input(let nodeID, let source, let profile):
            return await serveInput(source, nodeID: nodeID, profile: profile, inputs: inputs, send: send)
        case .uplink(let nodeID, let source):
            return await serveUplink(
                source, nodeID: nodeID, uplinks: uplinks, receive: receive, close: close, send: send)
        case .programAudio(let nodeID):
            return await serveProgramAudio(nodeID: nodeID, programAudio: programAudio, close: close, send: send)
        case .standbyFile(_, let file):
            return await serveLibraryFile(file, library: library, files: files, send: send)
        }
    }

    /// Luồng tiếng chương trình (TM.15): `200` `application/x-trinhchieu-audio` không `Content-Length`, tới khi hàng đóng
    /// hay máy con đi. Hàng đóng (tắt gửi, máy con mở kết nối mới) thì đóng luôn kết nối qua `close`, để lần gửi đang kẹt
    /// vì mạng đứt trả về và trả chỗ. Nguồn chưa chạy `404 {"error":"not-running"}`; quá trần kết nối `503` kèm
    /// `Retry-After`.
    public static func serveProgramAudio(
        nodeID: NodeID, programAudio: (any NodeProgramAudioServing)?, close: Close? = nil, send: Send
    ) async -> Outcome {
        switch await programAudio?.open(for: nodeID) ?? .notRunning {
        case .notRunning:
            _ = await answerError(404, "not-running", retryAfter: nil, send: send)
            return .input(status: 404, bytes: 0)
        case .busy(let retryAfter):
            _ = await answerError(503, "busy", retryAfter: retryAfter, send: send)
            return .input(status: 503, bytes: 0)
        case .stream(let outbox):
            if let close {
                outbox.onClose { Task { await close() } }
            }
            var headers = NodeRouter.securityHeaders
            headers["Content-Type"] = NodeProgramAudioRecord.contentType
            var written = 0
            if await send(HTTPHead.data(status: 200, headers: headers, contentLength: nil)) {
                while let chunk = await outbox.next() {
                    guard await send(chunk) else {
                        break
                    }
                    written += chunk.count
                }
            }
            outbox.finish()
            return .input(status: 200, bytes: written)
        }
    }

    /// Camera máy con gửi về (TM.12, `POST /node/uplink/<id>`): hỏi ``NodeUplinkServing``; nhận thì ghi `101`, lệnh xin
    /// khung khoá, rồi đọc bản ghi vào phiên tới khi máy con đóng, dữ liệu hỏng hay im quá lâu (nhịp kiểm mỗi
    /// `checkInterval` giây đóng kết nối qua `close`). Lệnh `K` phát sinh giữa chừng (bộ giải nén lỗi) được ghi sau lần
    /// đọc kế tiếp hay nhịp kiểm kế tiếp. Không có bên nhận hay không đọc được kết nối: `404 not-requested`; nguồn đã có
    /// kết nối `409 {"error":"conflict"}`; quá ngân sách `503 {"error":"busy"}` kèm `Retry-After`.
    public static func serveUplink(
        _ source: InputSourceID,
        nodeID: NodeID,
        uplinks: (any NodeUplinkServing)?,
        receive: Receive?,
        close: Close?,
        checkInterval: TimeInterval = 1,
        send: @escaping Send
    ) async -> Outcome {
        guard let uplinks, let receive else {
            _ = await answerError(404, "not-requested", retryAfter: nil, send: send)
            return .uplink(status: 404, bytes: 0)
        }
        let session: NodeUplinkSession
        switch await uplinks.open(source, from: nodeID) {
        case .notRequested:
            _ = await answerError(404, "not-requested", retryAfter: nil, send: send)
            return .uplink(status: 404, bytes: 0)
        case .conflict:
            _ = await answerError(409, "conflict", retryAfter: nil, send: send)
            return .uplink(status: 409, bytes: 0)
        case .busy(let retryAfter):
            _ = await answerError(503, "busy", retryAfter: retryAfter, send: send)
            return .uplink(status: 503, bytes: 0)
        case .accept(let accepted):
            session = accepted
        }
        var head = NodeUplinkCommands.switchingHead()
        head.append(session.start())
        guard await send(head) else {
            session.close()
            return .uplink(status: 101, bytes: 0)
        }
        let interval = checkInterval.isFinite ? min(max(checkInterval, 0.01), 60) : 1
        let watchdog = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled {
                    break
                }
                if session.expired() {
                    await close?()
                    break
                }
                let pending = session.takeCommands()
                if !pending.isEmpty, !(await send(pending)) {
                    await close?()
                    break
                }
            }
        }
        var read = 0
        while let bytes = await receive(64 * 1024) {
            guard !bytes.isEmpty else {
                continue
            }
            read += bytes.count
            let result = session.receive(Data(bytes))
            if !result.commands.isEmpty, !(await send(result.commands)) {
                break
            }
            if result.close {
                break
            }
        }
        watchdog.cancel()
        session.close()
        return .uplink(status: 101, bytes: read)
    }

    /// Luồng bản ghi của một Nguồn vào (TM.9): `200` `application/x-trinhchieu-input` không `Content-Length`, gửi từng
    /// bản ghi từ hàng chờ riêng của kết nối tới khi hàng đóng hay máy con đi. Máy chủ không chuyển tiếp nguồn đó (hay
    /// không có bộ nén) `404 {"error":"not-relayed"}`; quá ngân sách kết nối `503 {"error":"busy"}` kèm `Retry-After`; nguồn
    /// không có hồ sơ được xin (TM.17) `409 {"error":"no-profile"}`.
    public static func serveInput(
        _ source: InputSourceID, nodeID: NodeID, profile: NodeInputProfile = .lan, inputs: (any NodeInputServing)?,
        send: Send
    ) async -> Outcome {
        guard let inputs else {
            _ = await answerError(404, "not-relayed", retryAfter: nil, send: send)
            return .input(status: 404, bytes: 0)
        }
        switch await inputs.open(source, for: nodeID, profile: profile) {
        case .noProfile:
            _ = await answerError(409, "no-profile", retryAfter: nil, send: send)
            return .input(status: 409, bytes: 0)
        case .notRelayed:
            _ = await answerError(404, "not-relayed", retryAfter: nil, send: send)
            return .input(status: 404, bytes: 0)
        case .busy(let retryAfter):
            _ = await answerError(503, "busy", retryAfter: retryAfter, send: send)
            return .input(status: 503, bytes: 0)
        case .stream(let outbox):
            var headers = NodeRouter.securityHeaders
            headers["Content-Type"] = NodeInputRecord.contentType
            var written = 0
            if await send(HTTPHead.data(status: 200, headers: headers, contentLength: nil)) {
                while let chunk = await outbox.next() {
                    guard await send(chunk) else {
                        break
                    }
                    written += chunk.count
                }
            }
            outbox.close()
            return .input(status: 200, bytes: written)
        }
    }

    /// Trả một tệp media theo mục của Danh sách cần có. Tách riêng để test không cần bảng đường. `farNode`: máy con ở
    /// đường xa (TM.14), chép theo ``NodeFarMediaThrottle``.
    public static func serveMedia(
        _ request: NodeMediaRequest,
        item: MediaManifestItem?,
        files: NodeMediaFiles,
        farNode: NodeID? = nil,
        send: Send
    ) async -> Outcome {
        let reply = NodeMediaResponse.plan(
            item: item, rangeHeader: request.range, ifRange: request.ifRange, ifNoneMatch: request.ifNoneMatch)
        return await serveFile(
            reply, url: item.flatMap { files.url($0.id) }, byteCount: item?.byteCount ?? 0, files: files,
            farNode: farNode, onStale: { if let item { files.onStale?(item.id) } }, send: send)
    }

    /// Trả một tệp thư viện cho máy dự phòng (TM.11), cùng cách đọc và cùng bộ hãm với media. Tầng ứng dụng không đưa
    /// `library` (chưa hỗ trợ), hay tệp đã đổi, mất sau khi lập danh sách: `503`, máy dự phòng hỏi lại sau.
    public static func serveLibraryFile(
        _ request: StandbyFileRequest, library: StandbyLibraryFiles?, files: NodeMediaFiles, send: Send
    ) async -> Outcome {
        let item = request.item
        let reply = NodeMediaResponse.plan(
            byteCount: item.byteCount, etag: item.etag, rangeHeader: request.range, ifRange: request.ifRange,
            ifNoneMatch: request.ifNoneMatch)
        return await serveFile(
            reply, url: library?.url(item.path), byteCount: item.byteCount, files: files, farNode: nil,
            onStale: { library?.onStale?(item.path) }, send: send)
    }

    private static func serveFile(
        _ reply: NodeMediaReply, url: URL?, byteCount: Int, files: NodeMediaFiles, farNode: NodeID?,
        onStale: () -> Void, send: Send
    ) async -> Outcome {
        guard reply.length > 0 else {
            // Lỗi JSON, 304, 416, tệp rỗng: không đọc tệp.
            _ = await send(HTTPHead.full(status: reply.status, headers: reply.headers, body: reply.body))
            return .media(status: reply.status, bytes: 0)
        }
        let far = farNode.flatMap { nodeID in files.farThrottle.map { (nodeID: nodeID, limiter: $0) } }
        if let far, !(await far.limiter.admits(far.nodeID)) {
            return await answerError(503, "busy", retryAfter: NodeFarMediaThrottle.weakRetryAfter, send: send)
        }
        guard let url,
            let reader = NodeMediaFileReader(url: url, queue: files.queue),
            await reader.size() == byteCount
        else {
            // Tệp ở máy chủ đã mất hay đã đổi sau khi lập Danh sách cần có: báo để lập lại, máy con hỏi lại sau.
            onStale()
            return await answerError(503, "stale", retryAfter: busyRetryAfter, send: send)
        }
        let throttle: NodeMediaThrottle?
        if let far {
            throttle = await far.limiter.throttle(for: far.nodeID)
        } else {
            throttle = files.throttle
        }
        let chunkSize = far == nil ? Self.chunkSize : NodeFarMediaThrottle.chunkSize
        if let throttle, !(await throttle.acquire()) {
            reader.close()
            return await answerError(503, "busy", retryAfter: busyRetryAfter, send: send)
        }
        var written = 0
        if await send(HTTPHead.data(status: reply.status, headers: reply.headers, contentLength: reply.length)) {
            var offset = reply.offset
            var remaining = reply.length
            while remaining > 0 {
                // Đường xa yếu đi giữa buổi: thôi chép, máy con nối tiếp sau từ byte đã nhận.
                if let far, !(await far.limiter.admits(far.nodeID)) {
                    break
                }
                let count = min(chunkSize, remaining)
                guard let chunk = await reader.read(offset: offset, count: count), !chunk.isEmpty else {
                    // Tệp cụt giữa chừng: đóng kết nối; máy con thấy thiếu byte và nối tiếp sau.
                    onStale()
                    break
                }
                guard await send(chunk) else {
                    break
                }
                written += chunk.count
                offset += chunk.count
                remaining -= chunk.count
                if let throttle {
                    let wait = await throttle.delay(afterSending: chunk.count)
                    if wait > 0 {
                        try? await Task.sleep(nanoseconds: UInt64(min(wait, 5) * 1_000_000_000))
                    }
                }
            }
        }
        reader.close()
        await throttle?.release()
        return .media(status: reply.status, bytes: written)
    }

    static func answerError(_ status: Int, _ code: String, retryAfter: Int?, send: Send) async -> Outcome {
        var headers = NodeRouter.securityHeaders
        headers["Content-Type"] = "application/json; charset=utf-8"
        if let retryAfter {
            headers["Retry-After"] = String(retryAfter)
        }
        let body = Data((NodeCoding.encodeLine(NodeErrorBody(error: code)) ?? "{}").utf8)
        _ = await send(HTTPHead.full(status: status, headers: headers, body: body))
        return .media(status: status, bytes: 0)
    }
}

/// Tệp media của máy chủ cho `GET /node/media/<MediaID>`: tra tệp theo mã (bảng media của thư viện, an toàn đa luồng),
/// bộ hãm tốc độ khi đang chiếu, và báo khi tệp không còn khớp Danh sách cần có.
public struct NodeMediaFiles: Sendable {
    public var url: @Sendable (MediaID) -> URL?
    public var throttle: NodeMediaThrottle?
    /// Bộ hãm riêng cho máy con ở đường xa (TM.14); `nil` thì chúng dùng chung `throttle`.
    public var farThrottle: NodeFarMediaThrottle?
    /// Tệp mất hay đổi so với Danh sách cần có (tầng ứng dụng lập lại danh sách).
    public var onStale: (@Sendable (MediaID) -> Void)?
    /// Hàng đợi đọc tệp: không đọc trên luồng chính, vòng dựng hình hay luồng của Swift Concurrency (ổ NAS chậm có thể
    /// giữ một lần đọc lâu).
    public var queue: DispatchQueue

    public init(
        url: @escaping @Sendable (MediaID) -> URL?,
        throttle: NodeMediaThrottle? = nil,
        farThrottle: NodeFarMediaThrottle? = nil,
        onStale: (@Sendable (MediaID) -> Void)? = nil,
        queue: DispatchQueue = DispatchQueue(label: "app.trinhchieu.node.media", qos: .utility)
    ) {
        self.url = url
        self.throttle = throttle
        self.farThrottle = farThrottle
        self.onStale = onStale
        self.queue = queue
    }
}

/// Đọc một tệp theo khúc trên một hàng đợi riêng. Mọi lần chạm `FileHandle` đều trên `queue`.
final class NodeMediaFileReader: @unchecked Sendable {
    private let handle: FileHandle
    private let queue: DispatchQueue

    init?(url: URL, queue: DispatchQueue) {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        self.handle = handle
        self.queue = queue
    }

    /// Số byte hiện có của tệp; -1 khi đọc lỗi.
    func size() async -> Int {
        await withCheckedContinuation { continuation in
            queue.async {
                let end = (try? self.handle.seekToEnd()).map { Int(clamping: $0) } ?? -1
                continuation.resume(returning: end)
            }
        }
    }

    /// Đọc tối đa `count` byte từ `offset`; `nil` khi đọc lỗi.
    func read(offset: Int, count: Int) async -> Data? {
        await withCheckedContinuation { continuation in
            queue.async {
                do {
                    try self.handle.seek(toOffset: UInt64(max(offset, 0)))
                    continuation.resume(returning: try self.handle.read(upToCount: max(count, 0)) ?? Data())
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    func close() {
        queue.async {
            try? self.handle.close()
        }
    }
}

/// Hãm việc chép media sang máy con để không tranh với buổi nhóm (kế hoạch giai đoạn 2b mục 5): khi nút LIVE bật chỉ
/// một lượt tải cùng lúc và giới hạn tốc độ chung; khi không chiếu cho vài lượt, không giới hạn tốc độ. Thuần, đồng hồ
/// truyền vào.
public actor NodeMediaThrottle {
    public struct Limits: Sendable, Hashable {
        public var maxConcurrent: Int
        /// Byte mỗi giây cho mọi lượt tải cộng lại; `nil` là không giới hạn.
        public var bytesPerSecond: Double?

        public init(maxConcurrent: Int, bytesPerSecond: Double?) {
            self.maxConcurrent = max(maxConcurrent, 1)
            self.bytesPerSecond = bytesPerSecond.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        }

        /// Không chiếu: 3 lượt cùng lúc, không giới hạn tốc độ.
        public static let idle = Limits(maxConcurrent: 3, bytesPerSecond: nil)
        /// Nút LIVE bật: 1 lượt, 8 MB mỗi giây (khoảng 64 Mbit/s, dưới một phần mười mạng dây gigabit).
        public static let live = Limits(maxConcurrent: 1, bytesPerSecond: 8_000_000)
    }

    /// Cho gửi trước chừng này giây mà không chờ (gửi theo khúc nên cần chút khoảng thở).
    public static let burst: TimeInterval = 0.25

    public private(set) var limits: Limits
    public private(set) var active = 0
    private let clock: @Sendable () -> Date
    /// Lúc sớm nhất byte kế tiếp được đi để giữ tốc độ.
    private var nextAllowed: Date?

    public init(limits: Limits = .idle, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.limits = limits
        self.clock = clock
    }

    public func setLimits(_ limits: Limits) {
        self.limits = limits
        if limits.bytesPerSecond == nil {
            nextAllowed = nil
        }
    }

    /// Xin một lượt tải; `false` khi đã đủ lượt (máy con hỏi lại sau).
    public func acquire() -> Bool {
        guard active < limits.maxConcurrent else {
            return false
        }
        active += 1
        return true
    }

    public func release() {
        active = max(active - 1, 0)
    }

    /// Vừa gửi `bytes` byte: số giây nên chờ trước khúc kế tiếp (0 khi không giới hạn).
    public func delay(afterSending bytes: Int) -> TimeInterval {
        guard let rate = limits.bytesPerSecond, bytes > 0 else {
            return 0
        }
        let now = clock()
        let start = max(nextAllowed ?? now, now)
        let next = start.addingTimeInterval(Double(bytes) / rate)
        nextAllowed = next
        return max(next.timeIntervalSince(now) - Self.burst, 0)
    }
}
