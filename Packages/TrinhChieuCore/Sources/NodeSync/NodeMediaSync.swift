import CoreModel
import Foundation

extension NodeMasterEndpoint {
    /// `http://host:port` cho `URLSession`: IPv6 trong ngoặc vuông, `%` của vùng mạng (`fe80::1%en0`) viết `%25`;
    /// cổng ngoài 1...65535 thì `nil`.
    public var baseURLString: String? {
        guard (1...65_535).contains(port), !host.isEmpty, !host.contains("/"), !host.contains(" ") else {
            return nil
        }
        let shown: String
        if host.contains(":") {
            let bare = host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
            shown =
                "[" + bare.replacingOccurrences(of: "%25", with: "%").replacingOccurrences(of: "%", with: "%25")
                + "]"
        } else {
            shown = host
        }
        return "http://\(shown):\(port)"
    }

    /// Địa chỉ nhập tay dạng `host:port`, `host` (cổng 8717) hay `[v6]:port`; hỏng thì `nil`.
    public static func parse(manual text: String) -> NodeMasterEndpoint? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 128 else {
            return nil
        }
        var host = trimmed
        var port = 8_717
        if trimmed.hasPrefix("[") {
            guard let close = trimmed.firstIndex(of: "]") else {
                return nil
            }
            host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            let rest = trimmed[trimmed.index(after: close)...]
            if rest.hasPrefix(":") {
                guard let value = Int(rest.dropFirst()) else {
                    return nil
                }
                port = value
            } else if !rest.isEmpty {
                return nil
            }
        } else if trimmed.filter({ $0 == ":" }).count == 1, let colon = trimmed.firstIndex(of: ":") {
            host = String(trimmed[..<colon])
            guard let value = Int(trimmed[trimmed.index(after: colon)...]) else {
                return nil
            }
            port = value
        }
        let endpoint = NodeMasterEndpoint(masterID: nil, host: host, port: port)
        return endpoint.baseURLString == nil ? nil : endpoint
    }
}

/// Một yêu cầu tải media (`GET /node/media/<MediaID>`).
public struct NodeMediaFetch: Sendable, Hashable {
    public var endpoint: NodeMasterEndpoint
    public var path: String
    public var headers: [String: String]

    public init(endpoint: NodeMasterEndpoint, path: String, headers: [String: String]) {
        self.endpoint = endpoint
        self.path = path
        self.headers = headers
    }
}

/// Trả lời của một yêu cầu tải: mã, tiêu đề (khoá chữ thường) và thân theo khúc.
public struct NodeMediaFetchResponse: Sendable {
    public var status: Int
    public var headers: [String: String]
    public var body: AsyncThrowingStream<Data, any Error>

    public init(status: Int, headers: [String: String], body: AsyncThrowingStream<Data, any Error>) {
        self.status = status
        var lowered: [String: String] = [:]
        for (key, value) in headers {
            lowered[key.lowercased()] = value
        }
        self.headers = lowered
        self.body = body
    }
}

/// Đường tải thật (tầng ứng dụng: `URLSession`, có thời hạn). `nil` khi lỗi mạng trước khi có trả lời.
public protocol NodeMediaTransport: Sendable {
    func fetch(_ request: NodeMediaFetch) async -> NodeMediaFetchResponse?
}

/// Làm gì với trả lời của một lượt tải (TM.6, `docs/giao-thuc-may-con.md` mục "Tải media"). Thuần.
public enum NodeMediaResponseAction: Sendable, Hashable {
    /// Ghi nối thân vào tệp dở từ vị trí đang có (`206` đúng vị trí, hay `200` khi tải từ 0).
    case append
    /// Máy chủ trả cả tệp (`200`) khi đang nối tiếp: bỏ tệp dở rồi ghi thân này từ 0.
    case restartWithBody
    /// Dải lệch (`206` khác vị trí, `416`): bỏ tệp dở, lần sau tải từ 0.
    case discardAndRetry
    /// Chờ rồi thử lại (`503 busy`, `503 stale`, `429`).
    case wait(TimeInterval)
    /// Mã không còn trong Danh sách cần có (`404`): bỏ qua tới khi danh sách đổi.
    case skip
    /// Mã thiết bị sai (`401`): `NodeClient` tự về ghép; thôi tải.
    case unauthorized
    /// Lỗi khác: thử lại theo nhịp chờ.
    case failed
}

public enum NodeMediaSyncRules {
    /// Chờ tối đa theo `Retry-After`.
    public static let maxRetryAfter: TimeInterval = 120

    public static func action(status: Int, headers: [String: String], resumeOffset: Int) -> NodeMediaResponseAction {
        switch status {
        case 200:
            return resumeOffset > 0 ? .restartWithBody : .append
        case 206:
            guard resumeOffset > 0, let start = contentRangeStart(headers["content-range"]), start == resumeOffset
            else {
                return .discardAndRetry
            }
            return .append
        case 416:
            return resumeOffset > 0 ? .discardAndRetry : .skip
        case 404:
            return .skip
        case 401:
            return .unauthorized
        case 429, 503:
            return .wait(retryAfter(headers["retry-after"], default: 5))
        default:
            return .failed
        }
    }

    /// Số đầu của `Content-Range: bytes a-b/n`; hỏng thì `nil`.
    public static func contentRangeStart(_ value: String?) -> Int? {
        guard let value = value?.trimmingCharacters(in: .whitespaces).lowercased(), value.hasPrefix("bytes ") else {
            return nil
        }
        let spec = value.dropFirst(6)
        guard let dash = spec.firstIndex(of: "-") else {
            return nil
        }
        return Int(spec[..<dash])
    }

    public static func retryAfter(_ value: String?, default fallback: TimeInterval) -> TimeInterval {
        guard let text = value?.trimmingCharacters(in: .whitespaces), let number = Double(text), number.isFinite
        else {
            return fallback
        }
        return min(max(number, 0), maxRetryAfter)
    }

    /// Tiêu đề của một lượt tải: mã thiết bị; nối tiếp thì `Range` và `If-Range` (máy chủ đã đổi tệp thì trả `200`).
    public static func headers(token: String, download: MediaDownload, offset: Int) -> [String: String] {
        var headers = ["Authorization": "Bearer " + token]
        if offset > 0 {
            headers["Range"] = "bytes=\(offset)-"
            headers["If-Range"] = "\"\(download.etag)\""
        }
        return headers
    }
}

/// Tình trạng bộ đệm media gửi lên tầng ứng dụng sau mỗi lần đổi.
public struct NodeMediaSyncStatus: Sendable, Equatable {
    /// Tệp đủ theo mã (cho `NodeMediaLocator`, và `NodeClientEvent.mediaChanged`).
    public var files: [MediaID: URL]
    public var report: NodeMediaReport?
    /// Mã đang tải; `nil` khi rảnh.
    public var downloading: MediaID?

    public init(files: [MediaID: URL] = [:], report: NodeMediaReport? = nil, downloading: MediaID? = nil) {
        self.files = files
        self.report = report
        self.downloading = downloading
    }

    public var available: Set<MediaID> { Set(files.keys) }
}

/// Kết quả một bước của ``NodeMediaSyncer``.
public enum NodeMediaSyncStep: Sendable, Equatable {
    /// Chưa có Danh sách cần có, máy chủ hay mã thiết bị.
    case idle
    /// Không còn gì để tải.
    case upToDate
    /// Đang chờ (lỗi, máy chủ bận) tới giờ này.
    case waiting(until: Date)
    /// Một tệp vừa đủ.
    case finished(MediaID)
    /// Lượt tải dừng giữa chừng hay bị bỏ (thử lại ở bước kế).
    case interrupted(MediaID)
    case skipped(MediaID)
}

/// Chép media từ máy chủ vào bộ đệm của máy con (TM.6). Actor: đọc ghi đĩa qua ``NodeMediaStore`` (actor khác), mạng qua
/// ``NodeMediaTransport``; không bao giờ chạy trên luồng chính hay vòng dựng hình.
///
/// Mỗi bước: lập kế hoạch bằng `MediaSyncPlanner` (urgent là media cảnh đang vẽ còn thiếu), dọn tệp, bỏ tệp dở theo kế
/// hoạch, rồi tải đúng một tệp (nối tiếp bằng `Range` khi có tệp dở). `200` khi đang nối tiếp: bỏ tệp dở, ghi lại từ 0.
/// `503`, `429`: chờ theo `Retry-After`. Lỗi mạng: chờ theo `NodeReconnectPolicy`. Tệp chỉ lộ ra khi đủ byte.
public actor NodeMediaSyncer {
    private let store: NodeMediaStore
    private let transport: any NodeMediaTransport
    private let now: @Sendable () -> Date
    private let limits: MediaSyncLimits
    private let onChange: @Sendable (NodeMediaSyncStatus) async -> Void

    private var endpoint: NodeMasterEndpoint?
    private var token: String?
    private var manifest: MediaManifest?
    private var urgent: [MediaID] = []
    private var reconciledVersion: UInt64?
    private var skipped: Set<MediaCacheKey> = []
    private var waitUntil: Date?
    private var backoff = NodeReconnectPolicy()
    /// Đổi mỗi lần nguồn (máy chủ, mã) hay danh sách đổi: lượt tải đang chạy thấy khác thì dừng.
    private var generation = 0
    private var lastStatus: NodeMediaSyncStatus?
    private var wake: CheckedContinuation<Void, Never>?

    private struct MediaCacheKey: Hashable {
        var id: MediaID
        var etag: String
    }

    public init(
        store: NodeMediaStore,
        transport: any NodeMediaTransport,
        limits: MediaSyncLimits = MediaSyncLimits(),
        now: @escaping @Sendable () -> Date = { Date() },
        onChange: @escaping @Sendable (NodeMediaSyncStatus) async -> Void
    ) {
        self.store = store
        self.transport = transport
        self.limits = limits
        self.now = now
        self.onChange = onChange
    }

    // MARK: - Đầu vào

    /// Máy chủ và mã thiết bị; `nil` thì thôi tải (lượt đang chạy dừng).
    public func setSource(endpoint: NodeMasterEndpoint?, token: String?) {
        guard endpoint != self.endpoint || token != self.token else {
            return
        }
        self.endpoint = endpoint
        self.token = token
        generation += 1
        waitUntil = nil
        backoff.reset()
        poke()
    }

    public func setManifest(_ manifest: MediaManifest) {
        guard manifest != self.manifest else {
            return
        }
        self.manifest = manifest
        skipped = []
        generation += 1
        waitUntil = nil
        poke()
    }

    /// Media cảnh đang vẽ còn thiếu (`NodeSceneGate.missingMedia`): tải trước mọi tệp khác.
    public func setUrgent(_ ids: [MediaID]) {
        guard ids != urgent else {
            return
        }
        urgent = ids
        poke()
    }

    /// Đánh dấu vừa đem vẽ (thứ tự dọn bộ đệm).
    public func markUsed(_ ids: [MediaID]) async {
        guard !ids.isEmpty else {
            return
        }
        await store.markUsed(ids, now: now())
    }

    /// Tệp giải mã hỏng (TM.7: lõi dựng hình báo video hỏng hẳn): xoá khỏi bộ đệm để lớp đó được thay như thiếu media.
    /// Lần đầu với phiên bản này thì tải lại một lần; lần hai thì thôi tải tới khi máy chủ có tệp khác (không tải lại
    /// vô hạn). Trả `true` khi sẽ tải lại.
    @discardableResult
    public func quarantine(_ id: MediaID) async -> Bool {
        let retry = await store.quarantine(id)
        await publish(downloading: lastStatus?.downloading, force: true)
        poke()
        return retry
    }

    /// Ghi chỉ mục (khi thoát, hay theo nhịp).
    public func flush() async {
        await store.flush()
    }

    // MARK: - Vòng chạy

    /// Chạy tới khi bị huỷ: mỗi bước tải một tệp; rảnh hay chờ thì ngủ tới khi có việc (tối đa `idlePoll` giây).
    public func run(idlePoll: TimeInterval = 5) async {
        await publish(downloading: nil, force: true)
        while !Task.isCancelled {
            let step = await step()
            switch step {
            case .finished, .interrupted, .skipped:
                continue
            case .idle, .upToDate:
                await sleep(seconds: idlePoll)
            case .waiting(let until):
                await sleep(seconds: min(max(until.timeIntervalSince(now()), 0.05), idlePoll))
            }
        }
        await store.flush()
    }

    private func poke() {
        if let wake {
            self.wake = nil
            wake.resume()
        }
    }

    private func sleep(seconds: TimeInterval) async {
        // Ngủ tới hết giờ, hoặc tới khi có việc mới (`poke`), hoặc khi bị huỷ.
        let timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
            await self?.poke()
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if let old = wake {
                    old.resume()
                }
                wake = continuation
            }
        } onCancel: {
            Task { [weak self] in await self?.poke() }
        }
        timer.cancel()
    }

    /// Một bước. Test gọi thẳng, không cần `run`.
    public func step() async -> NodeMediaSyncStep {
        guard let manifest, let endpoint, let token else {
            return .idle
        }
        if let waitUntil, waitUntil > now() {
            return .waiting(until: waitUntil)
        }
        let started = generation
        if reconciledVersion != manifest.version {
            _ = await store.reconcile(with: manifest)
            reconciledVersion = manifest.version
        }
        let snapshot = await store.snapshot()
        let blocked = await store.blocked(in: manifest)
        let plan = MediaSyncPlanner.plan(
            manifest: manifest, cache: snapshot, urgent: urgent, blocked: blocked, limits: limits)
        if !plan.evictions.isEmpty {
            await store.remove(plan.evictions)
        }
        if !plan.discardPartials.isEmpty {
            await store.discardPartials(plan.discardPartials)
        }
        let report = NodeMediaReport(manifestVersion: manifest.version, plan: plan)
        guard
            let download = plan.downloads.first(where: {
                !skipped.contains(MediaCacheKey(id: $0.id, etag: $0.etag))
            })
        else {
            await publish(downloading: nil, report: report)
            return .upToDate
        }
        await publish(downloading: download.id, report: report)
        guard let offset = await store.beginDownload(download) else {
            skipped.insert(MediaCacheKey(id: download.id, etag: download.etag))
            return .skipped(download.id)
        }
        let request = NodeMediaFetch(
            endpoint: endpoint, path: "/node/media/" + download.id.rawValue,
            headers: NodeMediaSyncRules.headers(token: token, download: download, offset: offset))
        guard let response = await transport.fetch(request) else {
            return failed(download.id)
        }
        guard started == generation else {
            return .interrupted(download.id)
        }
        switch NodeMediaSyncRules.action(status: response.status, headers: response.headers, resumeOffset: offset) {
        case .append:
            return await receive(response.body, download: download, generation: started)
        case .restartWithBody:
            await store.discardPartials([download.id])
            guard await store.beginDownload(download) == 0 else {
                return failed(download.id)
            }
            return await receive(response.body, download: download, generation: started)
        case .discardAndRetry:
            await store.discardPartials([download.id])
            return .interrupted(download.id)
        case .wait(let seconds):
            waitUntil = now().addingTimeInterval(seconds)
            return .waiting(until: now().addingTimeInterval(seconds))
        case .skip:
            skipped.insert(MediaCacheKey(id: download.id, etag: download.etag))
            return .skipped(download.id)
        case .unauthorized:
            // `NodeClient` thấy `401` ở đường khác và về ghép; tầng ứng dụng gọi `setSource(nil)`.
            self.token = nil
            return .idle
        case .failed:
            return failed(download.id)
        }
    }

    private func failed(_ id: MediaID) -> NodeMediaSyncStep {
        let until = now().addingTimeInterval(backoff.nextDelay())
        waitUntil = until
        return .waiting(until: until)
    }

    private func receive(
        _ body: AsyncThrowingStream<Data, any Error>, download: MediaDownload, generation started: Int
    ) async -> NodeMediaSyncStep {
        do {
            for try await chunk in body {
                if Task.isCancelled || started != generation {
                    return .interrupted(download.id)
                }
                switch await store.append(chunk, to: download.id) {
                case .written:
                    continue
                case .overflow, .notStarted:
                    return .interrupted(download.id)
                case .ioFailure:
                    return failed(download.id)
                }
            }
        } catch {
            // Đứt giữa chừng: tệp dở giữ lại, lần sau nối tiếp.
            await publish(downloading: nil)
            return failed(download.id)
        }
        switch await store.finish(download.id, now: now()) {
        case .finished:
            backoff.reset()
            waitUntil = nil
            await publish(downloading: nil, force: true)
            return .finished(download.id)
        case .incomplete:
            return failed(download.id)
        case .overflow, .notStarted:
            return .interrupted(download.id)
        case .ioFailure:
            return failed(download.id)
        }
    }

    private func publish(downloading: MediaID?, report: NodeMediaReport? = nil, force: Bool = false) async {
        var status = lastStatus ?? NodeMediaSyncStatus()
        if force || lastStatus == nil {
            var files: [MediaID: URL] = [:]
            for id in await store.availableIDs {
                if let url = await store.url(for: id) {
                    files[id] = url
                }
            }
            status.files = files
        }
        if let report {
            status.report = report
        }
        status.downloading = downloading
        guard status != lastStatus else {
            return
        }
        lastStatus = status
        await onChange(status)
    }
}
