import Foundation

/// Vì sao thư viện bản sao chưa chép tiếp được (giao diện và nhật ký).
public enum StandbySyncProblem: String, Sendable, Hashable {
    /// Không nối được máy chính, hay đứt giữa chừng.
    case network
    /// Máy chính đang bận (LIVE) hay tệp vừa đổi: chờ theo lời máy chính.
    case busy
    /// Không ghi được: đầy ổ, mất quyền, ổ rớt.
    case disk
    /// Mã thiết bị sai (`401`).
    case unauthorized
    /// Máy chính trả lỗi khác (ví dụ `403 not-standby`: máy này không còn là máy dự phòng).
    case refused
    /// Có tệp bị bỏ qua: máy chính không còn, hay chỗ đặt tệp bị chắn.
    case skipped
}

/// Tình trạng chép thư viện, gửi lên tầng ứng dụng.
public struct StandbyLibraryStatus: Sendable, Equatable {
    public var manifestVersion: UInt64 = 0
    /// Phần `library` của ``StandbyAck``.
    public var progress = StandbyAck.Library()
    /// Bản sao đủ và danh sách của máy chính đáng tin: phần thư viện của "sẵn sàng".
    public var isComplete = false
    /// Đường dẫn đang tải; `nil` khi rảnh.
    public var downloading: String?
    public var problem: StandbySyncProblem?
    /// Số tệp đã chuyển vào thùng rác vì máy chính không còn (từ lúc mở).
    public var trashed = 0
    /// Số tệp thừa giữ lại vì danh sách chưa đáng tin.
    public var heldTrash = 0

    public init() {}
}

/// Kết quả một bước của ``StandbyLibrarySyncer``.
public enum StandbySyncStep: Sendable, Equatable {
    /// Chưa có danh sách, máy chính hay mã thiết bị.
    case idle
    case upToDate
    case waiting(until: Date)
    case finished(String)
    /// Lượt tải dừng giữa chừng (nguồn hay danh sách đổi, dải lệch): bước kế làm lại.
    case interrupted
    case skipped(String)
}

/// Kéo thư viện của máy chính về ``StandbyLibraryStore`` (TM.11 mục 4.1). Cùng khuôn với ``NodeMediaSyncer``: mạng qua
/// ``NodeMediaTransport`` của tầng ứng dụng, luật trả lời ở ``NodeMediaSyncRules`` (`Range`, `If-Range`, `200` lúc nối tiếp
/// thì tải lại từ 0, `503` chờ `Retry-After` có trần), lỗi chờ theo ``NodeReconnectPolicy``. Khác ở chỗ thư mục có thể tới
/// 100 000 tệp: quét và lập kế hoạch một lần mỗi danh sách rồi đi hết hàng đợi, không quét lại sau mỗi tệp.
///
/// Một tệp hỏng không chặn các tệp khác: hỏng nhiều lần liền thì xuống cuối hàng (tệp dở vẫn giữ để nối tiếp).
public actor StandbyLibrarySyncer {
    /// Báo tiến độ tối đa một lần mỗi chừng này giây (xong, lỗi, chờ thì báo ngay).
    public static let progressInterval: TimeInterval = 1

    /// Số lần `503` liền của một tệp trước khi nhường chỗ.
    static let maxBusy = 3

    private let store: StandbyLibraryStore
    private let transport: any NodeMediaTransport
    private let now: @Sendable () -> Date
    private let onChange: @Sendable (StandbyLibraryStatus) async -> Void
    private let signal = NodeWakeSignal()

    private var endpoint: NodeMasterEndpoint?
    private var token: String?
    private var manifest: LibraryManifest?
    private var urgent: [String] = []
    /// Đổi mỗi lần nguồn hay danh sách đổi: lượt tải đang chạy thấy khác thì dừng.
    private var generation = 0

    private var planned = false
    private var queue: [LibraryDownload] = []
    private var head = 0
    private var have = 0
    /// Tổng số byte của các tệp chưa xong, và phần đã nằm ở tệp dở.
    private var unfinishedBytes = 0
    private var onDisk: [String: Int] = [:]
    private var attempts: [String: Int] = [:]
    private var skippedCount = 0

    private var waitUntil: Date?
    private var backoff = NodeReconnectPolicy()
    private var status = StandbyLibraryStatus()
    private var published: StandbyLibraryStatus?
    private var publishedAt: Date?

    public init(
        store: StandbyLibraryStore,
        transport: any NodeMediaTransport,
        now: @escaping @Sendable () -> Date = { Date() },
        onChange: @escaping @Sendable (StandbyLibraryStatus) async -> Void
    ) {
        self.store = store
        self.transport = transport
        self.now = now
        self.onChange = onChange
    }

    // MARK: - Đầu vào

    /// Máy chính và mã thiết bị; `nil` thì thôi chép (mất vai dự phòng, sắp nhận quyền).
    public func setSource(endpoint: NodeMasterEndpoint?, token: String?) {
        guard endpoint != self.endpoint || token != self.token else {
            return
        }
        self.endpoint = endpoint
        self.token = token
        restart()
    }

    /// Danh sách mới từ `GET /node/standby/library`.
    public func setManifest(_ manifest: LibraryManifest) {
        guard manifest != self.manifest else {
            return
        }
        self.manifest = manifest
        restart()
    }

    /// Media đang lên màn (đường dẫn trong thư viện): tải ngay sau tài liệu. Không ngắt tệp đang tải.
    public func setUrgent(_ paths: [String]) {
        guard paths != urgent else {
            return
        }
        urgent = paths
        if planned, head < queue.count {
            queue = LibrarySyncPlanner.prioritized(queue[head...], urgent: paths)
            head = 0
        }
        signal.wake()
    }

    /// Quét lại thư mục và so từ đầu (đổi thư mục, nghi có ai sửa tay).
    public func rescan() {
        restart()
    }

    private func restart() {
        generation += 1
        planned = false
        waitUntil = nil
        backoff.reset()
        signal.wake()
    }

    // MARK: - Vòng chạy

    /// Chạy tới khi bị huỷ. Huỷ giữa chừng thì tệp dở giữ lại để lần sau nối tiếp.
    public func run(idlePoll: TimeInterval = 5) async {
        while !Task.isCancelled {
            switch await step() {
            case .finished, .interrupted, .skipped:
                continue
            case .idle, .upToDate:
                await signal.sleep(seconds: idlePoll)
            case .waiting(let until):
                await signal.sleep(seconds: min(max(until.timeIntervalSince(now()), 0.05), idlePoll))
            }
        }
        await store.flush()
    }

    /// Một bước, tối đa một tệp. Test gọi thẳng, không cần `run`.
    public func step() async -> StandbySyncStep {
        guard let manifest, let endpoint, let token else {
            return .idle
        }
        if let waitUntil, waitUntil > now() {
            return .waiting(until: waitUntil)
        }
        waitUntil = nil
        let started = generation
        if !planned {
            guard await makePlan(manifest, generation: started) else {
                return started == generation ? await failed(.disk) : .interrupted
            }
        }
        guard head < queue.count else {
            status.downloading = nil
            status.problem = skippedCount > 0 ? .skipped : nil
            await store.flush()
            await publish(force: true)
            return .upToDate
        }
        let download = queue[head]
        let item = download.item
        status.downloading = item.path
        switch await store.begin(item) {
        case .refused:
            return started == generation ? skip(item) : .interrupted
        case .ioFailure:
            return started == generation ? await failed(.disk) : .interrupted
        case .complete:
            guard started == generation else {
                return .interrupted
            }
            return await finish(item, generation: started)
        case .resume(let offset):
            guard started == generation else {
                return .interrupted
            }
            onDisk[item.path] = offset
            await publish()
            let request = NodeMediaFetch(
                endpoint: endpoint, path: StandbyPath.file(item.path),
                headers: NodeMediaSyncRules.headers(token: token, etag: item.etag, offset: offset))
            let response = await transport.fetch(request)
            guard started == generation else {
                return .interrupted
            }
            guard let response else {
                return await failed(.network)
            }
            return await receive(response, item: item, offset: offset, generation: started)
        }
    }

    /// Quét, lập kế hoạch, dọn. `false` khi không đọc được thư mục gốc hay danh sách đã đổi giữa chừng.
    private func makePlan(_ manifest: LibraryManifest, generation started: Int) async -> Bool {
        let date = now()
        guard let replica = await store.snapshot(), started == generation else {
            return false
        }
        let plan = LibrarySyncPlanner.plan(manifest: manifest, replica: replica, urgent: urgent)
        await store.discardPartials(plan.discardPartials)
        let trashed = plan.trash.isEmpty ? 0 : await store.moveToTrash(plan.trash, at: date)
        await store.purgeTrash(now: date)
        status.trashed += trashed
        guard started == generation else {
            return false
        }
        planned = true
        queue = plan.downloads
        head = 0
        have = plan.have
        attempts = [:]
        skippedCount = 0
        onDisk = [:]
        unfinishedBytes = 0
        for download in plan.downloads {
            unfinishedBytes = MediaSyncPlanner.saturatingAdd(unfinishedBytes, download.item.byteCount)
            if download.resumeOffset > 0 {
                onDisk[download.item.path] = download.resumeOffset
            }
        }
        status.manifestVersion = manifest.version
        status.heldTrash = plan.heldTrash
        status.problem = nil
        await publish(force: true)
        return started == generation
    }

    private func receive(
        _ response: NodeMediaFetchResponse, item: LibraryManifestItem, offset: Int, generation started: Int
    ) async -> StandbySyncStep {
        let action = NodeMediaSyncRules.action(
            status: response.status, headers: response.headers, resumeOffset: offset)
        switch action {
        case .append, .restartWithBody:
            // Máy chính trả phiên bản khác với danh sách đang theo: đừng ghi, chờ danh sách mới.
            if let etag = response.headers["etag"], !etag.contains(item.etag) {
                giveWay(item, after: Self.maxBusy)
                return await failed(.busy)
            }
            if action == .restartWithBody {
                await store.discardPartials([item.path])
                onDisk[item.path] = nil
                guard await store.begin(item) == .resume(at: 0) else {
                    return started == generation ? await failed(.disk) : .interrupted
                }
            }
            return await write(response.body, item: item, generation: started)
        case .discardAndRetry:
            await store.discardPartials([item.path])
            onDisk[item.path] = nil
            return await retryLater(item, problem: .refused, generation: started)
        case .wait(let seconds):
            // `503` có thể là cả máy chính bận, hay chỉ tệp này đổi liên tục (nhật ký đang ghi).
            giveWay(item, after: Self.maxBusy)
            let until = now().addingTimeInterval(seconds)
            waitUntil = until
            status.problem = .busy
            await publish(force: true)
            return .waiting(until: until)
        case .skip:
            return skip(item)
        case .unauthorized:
            // `NodeClient` tự về ghép; có mã mới thì tầng ứng dụng gọi `setSource`.
            self.token = nil
            status.problem = .unauthorized
            status.downloading = nil
            await publish(force: true)
            return .idle
        case .failed:
            return await failed(.refused)
        }
    }

    private func write(
        _ body: AsyncThrowingStream<Data, any Error>, item: LibraryManifestItem, generation started: Int
    ) async -> StandbySyncStep {
        do {
            for try await chunk in body {
                if Task.isCancelled || started != generation {
                    return .interrupted
                }
                let result = await store.append(chunk, to: item.path)
                guard started == generation else {
                    return .interrupted
                }
                switch result {
                case .written(let bytes):
                    onDisk[item.path] = bytes
                    await publish()
                case .overflow, .notStarted:
                    onDisk[item.path] = nil
                    return await retryLater(item, problem: .refused, generation: started)
                case .ioFailure:
                    return await failed(.disk)
                }
            }
        } catch {
            guard started == generation else {
                return .interrupted
            }
            giveWay(item, after: 1)
            return await failed(.network)
        }
        guard started == generation, !Task.isCancelled else {
            return .interrupted
        }
        return await finish(item, generation: started)
    }

    private func finish(_ item: LibraryManifestItem, generation started: Int) async -> StandbySyncStep {
        let result = await store.finish(item, trashedAt: now())
        guard started == generation else {
            return .interrupted
        }
        switch result {
        case .finished:
            have += 1
            settle(item)
            backoff.reset()
            status.downloading = nil
            status.problem = nil
            await publish()
            return .finished(item.path)
        case .incomplete:
            giveWay(item, after: 1)
            return await failed(.network)
        case .overflow, .notStarted:
            onDisk[item.path] = nil
            return await retryLater(item, problem: .refused, generation: started)
        case .ioFailure:
            return await failed(.disk)
        }
    }

    // MARK: - Hàng đợi

    /// Tệp ở đầu hàng đã xong.
    private func settle(_ item: LibraryManifestItem) {
        unfinishedBytes = max(unfinishedBytes - item.byteCount, 0)
        onDisk[item.path] = nil
        attempts[item.path] = nil
        advance(item)
    }

    /// Bỏ tệp khỏi hàng. `setUrgent` có thể đã xếp lại hàng trong lúc tải nên tìm theo đường dẫn.
    private func advance(_ item: LibraryManifestItem) {
        if head < queue.count, queue[head].item.path == item.path {
            head += 1
        } else if let index = queue[min(head, queue.count)...].firstIndex(where: { $0.item.path == item.path }) {
            queue.remove(at: index)
        }
        if head > 1_024, head * 2 > queue.count {
            queue.removeFirst(head)
            head = 0
        }
    }

    /// Bỏ qua tới khi danh sách đổi; tệp vẫn tính là còn thiếu nên bản sao không báo "đủ".
    private func skip(_ item: LibraryManifestItem) -> StandbySyncStep {
        skippedCount += 1
        advance(item)
        return .skipped(item.path)
    }

    /// Tệp này hỏng theo cách riêng của nó, đã bỏ tệp dở: lần đầu làm lại ngay, từ lần hai chờ và nhường chỗ.
    private func retryLater(
        _ item: LibraryManifestItem, problem: StandbySyncProblem, generation started: Int
    ) async -> StandbySyncStep {
        guard started == generation else {
            return .interrupted
        }
        guard giveWay(item, after: 1) else {
            return .interrupted
        }
        return await failed(problem)
    }

    /// Đếm một lần hỏng của tệp; quá `limit` lần thì đưa xuống cuối hàng và trả `true`.
    @discardableResult
    private func giveWay(_ item: LibraryManifestItem, after limit: Int) -> Bool {
        let count = (attempts[item.path] ?? 0) + 1
        attempts[item.path] = count
        guard count > limit else {
            return false
        }
        attempts[item.path] = limit
        advance(item)
        queue.append(LibraryDownload(item: item))
        return true
    }

    private func failed(_ problem: StandbySyncProblem) async -> StandbySyncStep {
        let until = now().addingTimeInterval(backoff.nextDelay())
        waitUntil = until
        status.problem = problem
        status.downloading = nil
        await publish(force: true)
        return .waiting(until: until)
    }

    // MARK: - Báo tiến độ

    public var current: StandbyLibraryStatus { status }

    private func publish(force: Bool = false) async {
        if planned, let manifest {
            let partial = onDisk.values.reduce(0, MediaSyncPlanner.saturatingAdd)
            status.progress = StandbyAck.Library(
                have: have, need: manifest.items.count, bytesLeft: unfinishedBytes - partial)
            status.isComplete = manifest.isComplete && have == manifest.items.count && have > 0
        } else {
            status.isComplete = false
        }
        let date = now()
        guard status != published else {
            return
        }
        if !force, let publishedAt, (0..<Self.progressInterval).contains(date.timeIntervalSince(publishedAt)) {
            return
        }
        published = status
        publishedAt = date
        await onChange(status)
    }
}
