import CoreModel
import Foundation
import LibraryStore
import NodeSync
import os

/// Sổ trạng thái kèm bản gửi máy dự phòng (TM.11): sổ thật nhận trước, y như cũ; máy dự phòng nhận cùng `ShowState`.
final class StandbyJournalTee: ShowJournaling {
    private let journal: any ShowJournaling
    private let feed: StandbyStateFeed

    init(journal: any ShowJournaling, feed: StandbyStateFeed) {
        self.journal = journal
        self.feed = feed
    }

    func record(_ state: ShowState) {
        journal.record(state)
        feed.record(state)
    }
}

/// Gửi ảnh chụp trạng thái buổi nhóm cho máy dự phòng: giữ bản mới nhất, gộp tối thiểu 400 ms, mã hoá ngoài luồng chính bằng
/// đúng `ShowSnapshot.encoded()` mà `ShowJournal` dùng. Chưa có máy dự phòng thì ``record(_:)`` trả về ngay.
actor StandbyStateFeed {
    static let minInterval: Duration = .milliseconds(400)
    /// Nhạc đang phát chỉ đổi vị trí: gửi lại thưa hơn, như sổ.
    static let audioRefresh: Duration = .seconds(2)

    private struct Slot: Sendable {
        var isActive = false
        var state: ShowState?
        var isScheduled = false
        var sent: [StandbyAckMark] = []
    }

    private let slot = OSAllocatedUnfairLock(initialState: Slot())
    private let logger = Logger(.node, "StandbyStateFeed")
    private var hub: NodeHub?
    private var sequence: UInt64 = 0
    private var lastSnapshot: ShowSnapshot?
    private var lastSentAt: ContinuousClock.Instant?
    private var reportedFailure = false

    /// Gọi trên luồng chính mỗi lần trạng thái đổi; chỉ đặt vào ô chờ.
    nonisolated func record(_ state: ShowState) {
        let schedule = slot.withLock { slot -> Bool in
            guard slot.isActive else { return false }
            slot.state = state
            guard !slot.isScheduled else { return false }
            slot.isScheduled = true
            return true
        }
        if schedule {
            Task(priority: .utility) { await self.drain() }
        }
    }

    /// Bắt đầu gửi cho máy dự phòng của `hub`, mở đầu bằng `state`.
    func activate(hub: NodeHub, state: ShowState?) {
        self.hub = hub
        lastSnapshot = nil
        sequence = max(sequence, StandbySequence.start(now: Date()))
        slot.withLock {
            $0.isActive = true
            $0.sent = []
        }
        if let state { record(state) }
    }

    func deactivate() {
        hub = nil
        lastSnapshot = nil
        slot.withLock {
            $0.isActive = false
            $0.state = nil
            $0.sent = []
        }
    }

    /// Các bản đã gửi từ lần hỏi trước, để tính độ trễ.
    nonisolated func takeSent() -> [StandbyAckMark] {
        slot.withLock { slot in
            let sent = slot.sent
            slot.sent = []
            return sent
        }
    }

    /// Gửi ngay bản đang chờ (trước khi chuyển quyền có chủ ý).
    func flush() async {
        await send()
    }

    private func drain() async {
        var delay = Self.minInterval
        if let lastSentAt {
            delay = max(.milliseconds(20), Self.minInterval - lastSentAt.duration(to: .now))
        }
        try? await Task.sleep(for: delay)
        slot.withLock { $0.isScheduled = false }
        await send()
    }

    private func send() async {
        let state = slot.withLock { slot -> ShowState? in
            defer { slot.state = nil }
            return slot.state
        }
        guard let state, let hub else { return }
        let snapshot = ShowSnapshot(state: state, savedAt: Date(), appBuild: Self.build)
        if let lastSnapshot, lastSnapshot.sameContent(as: snapshot) {
            guard snapshot.hasRunningAudio, let lastSentAt, lastSentAt.duration(to: .now) >= Self.audioRefresh else {
                return
            }
        }
        sequence &+= 1
        guard let data = try? snapshot.encoded(),
            let envelope = StandbyStateEnvelope(term: hub.term, seq: sequence, snapshot: data)
        else {
            if !reportedFailure {
                reportedFailure = true
                logger.error("Không mã hoá được ảnh chụp trạng thái cho máy dự phòng (hay quá 2 MB)")
            }
            return
        }
        lastSnapshot = snapshot
        lastSentAt = .now
        let mark = StandbyAckMark(seq: sequence, at: Date())
        slot.withLock {
            guard $0.isActive else { return }
            $0.sent.append(mark)
            if $0.sent.count > 64 { $0.sent.removeFirst() }
        }
        await hub.setStandbyState(envelope)
    }

    private static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
}

/// Thư viện đang mở mà đường `/node/standby/file/…` đọc, đổi được khi đang chạy; kèm địa chỉ máy dự phòng gọi lần cuối.
final class StandbyAccess: Sendable {
    private struct State: Sendable {
        var files: StandbyLibraryFiles?
        var address: String?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var files: StandbyLibraryFiles? {
        get { state.withLock { $0.files } }
        set { state.withLock { $0.files = newValue } }
    }

    var address: String? { state.withLock { $0.address } }

    /// Đổi máy dự phòng: địa chỉ của máy cũ không dùng cho máy mới.
    func forgetAddress() {
        state.withLock { $0.address = nil }
    }

    /// Yêu cầu vừa được phục vụ: báo cáo của máy dự phòng (đã qua kiểm mã) cho biết địa chỉ của nó.
    func served(path: String, status: Int, address: String) {
        guard path == StandbyPath.ack, status == 200, !address.isEmpty else { return }
        state.withLock { $0.address = address }
    }
}

/// Theo dõi thư mục thư viện và dựng danh sách tệp cho máy dự phòng: quét lại 1 giây sau thay đổi cuối, và ít nhất mỗi 30
/// giây (ổ mạng không báo thay đổi). Quét, dựng, mã hoá ở hàng đợi nền có thời hạn; lượt quét còn kẹt (ổ NAS treo) thì
/// không mở thêm lượt mới.
final class StandbyLibraryFeed: Sendable {
    static let debounce: Duration = .seconds(1)
    static let rescan: TimeInterval = 30
    static let scanTimeout: TimeInterval = 120

    private struct State: Sendable {
        var isScanning = false
        /// Số phiên bản máy dự phòng cần có; 0 là chưa dựng xong lần nào.
        var version: UInt64 = 0
        var task: Task<Void, Never>?
        var signal: AsyncStream<Void>.Continuation?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let logger = Logger(.node, "StandbyLibraryFeed")

    var version: UInt64 { state.withLock { $0.version } }

    func start(root: URL, hub: NodeHub) {
        stop()
        let (signals, signal) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let task = Task.detached(priority: .utility) { [self] in
            await watch(root: root, hub: hub, signals: signals, signal: signal)
        }
        state.withLock {
            $0.task = task
            $0.signal = signal
        }
        signal.yield()
    }

    func stop() {
        let old = state.withLock { state -> (Task<Void, Never>?, AsyncStream<Void>.Continuation?) in
            defer {
                state.task = nil
                state.signal = nil
            }
            return (state.task, state.signal)
        }
        old.0?.cancel()
        old.1?.finish()
    }

    /// Một tệp không còn khớp danh sách: quét lại sớm.
    func setNeedsScan() {
        _ = state.withLock { $0.signal }?.yield()
    }

    private func watch(
        root: URL, hub: NodeHub, signals: AsyncStream<Void>, signal: AsyncStream<Void>.Continuation
    ) async {
        let changes = Task.detached(priority: .utility) {
            for await _ in FSEventsWatcher().changes(in: root) { signal.yield() }
        }
        let lastScan = OSAllocatedUnfairLock(initialState: Self.rescan)
        let timer = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                // Thư viện quét lâu (ổ mạng, rất nhiều tệp) thì quét thưa theo, để không quét liên tục.
                try? await Task.sleep(for: .seconds(max(Self.rescan, lastScan.withLock { $0 } * 10)))
                signal.yield()
            }
        }
        defer {
            changes.cancel()
            timer.cancel()
        }
        lastScan.withLock { $0 = 0 }
        var previous: LibraryManifest?
        for await _ in signals {
            // Quét lâu thì nghỉ ít nhất bằng chừng ấy, để đĩa còn rảnh cho buổi nhóm.
            if previous != nil { try? await Task.sleep(for: max(Self.debounce, .seconds(lastScan.withLock { $0 }))) }
            guard !Task.isCancelled else { return }
            let began = ContinuousClock.now
            let result = await scan(root: root, previous: previous)
            let took = Self.seconds(began.duration(to: .now))
            lastScan.withLock { $0 = took }
            guard !Task.isCancelled else { return }
            guard let result else { continue }
            previous = result.manifest
            await hub.setStandbyLibrary(result.bundle)
            state.withLock { $0.version = result.manifest.version }
            logger.info(
                "Danh sách thư viện cho máy dự phòng: \(result.manifest.items.count, privacy: .public) tệp, quét \(Int(took * 1000), privacy: .public) ms"
            )
        }
    }

    private static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    private struct Scan: Sendable {
        var manifest: LibraryManifest
        var bundle: StandbyLibraryBundle
    }

    /// `nil` khi không có gì mới, thư mục không đọc được, quá hạn, hay lượt trước còn kẹt.
    private func scan(root: URL, previous: LibraryManifest?) async -> Scan? {
        let free = state.withLock { state -> Bool in
            guard !state.isScanning else { return false }
            state.isScanning = true
            return true
        }
        guard free else { return nil }
        let floor = max(version &+ 1, StandbySequence.start(now: Date()))
        return await StandbyBackground.run(timeout: Self.scanTimeout, fallback: nil) { [self] in
            defer { state.withLock { $0.isScanning = false } }
            guard
                var manifest = LibraryManifestBuilder.build(
                    scan: LibraryFileScanner.scan(root: root), previous: previous)?.manifest
            else {
                logger.warning("Không đọc được thư mục thư viện để lập danh sách cho máy dự phòng")
                return nil
            }
            if let previous, manifest.version == previous.version { return nil }
            // Thư viện vừa mở: số phải lớn hơn mọi số đã gửi trước đó.
            if previous == nil { manifest.version = floor }
            return StandbyLibraryBundle(manifest).map { Scan(manifest: manifest, bundle: $0) }
        }
    }
}
