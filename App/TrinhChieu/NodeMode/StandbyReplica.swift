import AppKit
import CoreModel
import Foundation
import NodeSync
import Observation
import SettingsTransfer
import os

/// Máy dự phòng nhìn từ **chính nó** (TM.11 PR 4): chạy trong Chế độ máy con khi máy chính đánh dấu máy này
/// (`.standby(.role(true))`). Giữ bản sao (trạng thái, thư viện, cài đặt, danh sách máy con), báo tiến độ, canh máy chính
/// (`TakeoverPolicy`) và làm các bước nhận điều khiển tới lúc mở lại ứng dụng; phần sau khi mở lại ở ``StandbyTakeover``.
///
/// Mọi việc đĩa, mạng, Keychain ở nền có thời hạn. Bản sao hỏng thế nào thì máy vẫn chiếu như một máy con thường.
@MainActor @Observable final class StandbyReplica {
    /// Máy chính đang đánh dấu máy này.
    private(set) var isActive = false
    private(set) var phase: TakeoverPhase = .inactive
    private(set) var condition: MasterCondition = .normal
    private(set) var strip = StandbyBeatStrip()
    private(set) var troubleSeconds: TimeInterval = 0
    private(set) var autoSecondsLeft: TimeInterval?
    /// Trạng thái buổi nhóm đang giữ.
    private(set) var state = HeldState()
    private(set) var library = StandbyLibraryStatus()
    private(set) var hasSettings = false
    private(set) var deviceSteps = 0
    /// Khoá API đã có ở máy này; `nil` là chưa kiểm.
    private(set) var hasKeys: Bool?
    private(set) var zoomInstalled = false
    private(set) var zoomSignedIn = false
    private(set) var hasMixer = false
    private(set) var folder: URL
    private(set) var folderBytes: Int?
    private(set) var folderFree: Int?
    private(set) var folderUnavailable = false
    /// Lời báo của lần nhận hay chuyển quyền gần nhất.
    private(set) var notice: String?
    /// Máy này là máy chính cũ đang xin lấy lại quyền điều khiển; `nil` là không.
    private(set) var reclaim: StandbyReclaim?

    struct HeldState: Equatable, Sendable {
        var seq: UInt64 = 0
        /// Có ảnh chụp dùng được và đọc được bản mới nhất.
        var isReady = false
        var isUnreadable = false
        var heldAt: Date?
        var lag: TimeInterval?
    }

    /// Phần phải kéo khi số trong `StandbyNotice` đổi.
    private enum Part: CaseIterable {
        case library
        case settings
        case registry

        var path: String {
            switch self {
            case .library: StandbyPath.library
            case .settings: StandbyPath.settings
            case .registry: StandbyPath.registry
            }
        }
    }

    private struct StateEvent: Sendable {
        var envelope: StandbyStateEnvelope
        var connection: Int
        var masterNow: Date?
    }

    /// Cài đặt trước lúc nhận quyền, để trả lại khi không mở lại được ứng dụng.
    private struct Rollback {
        var libraryPath: String?
        var assignments: [OutputAssignment]
        var mainOutputAttached: Bool
    }

    @ObservationIgnored weak var node: NodeModeController?
    /// "Nhập từ tệp .tccfg…" (chỉ khoá API), gắn từ ``TrinhChieuApp`` vì phần nhập cấu hình thuộc chế độ đầy đủ.
    @ObservationIgnored var importKeys: (@MainActor () -> Void)?
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private var policy = TakeoverPolicy()
    @ObservationIgnored private var term = StandbyTermRecord()
    @ObservationIgnored private var http: NodeHTTP?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var stateTask: Task<Void, Never>?
    @ObservationIgnored private var stateEvents: AsyncStream<StateEvent>.Continuation?
    @ObservationIgnored private var stateStore: StandbyStateStore?
    @ObservationIgnored private var connection = 0
    @ObservationIgnored private var syncer: StandbyLibrarySyncer?
    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var openRetryAt: TimeInterval = 0
    @ObservationIgnored private var manifest: LibraryManifest?
    @ObservationIgnored private var pathByEtag: [String: String] = [:]
    @ObservationIgnored private var urgentTags: Set<String> = []
    @ObservationIgnored private var wanted = StandbyNotice()
    @ObservationIgnored private var have: [Part: UInt64] = [:]
    @ObservationIgnored private var pulling: Set<Part> = []
    @ObservationIgnored private var pullRetryAt: [Part: TimeInterval] = [:]
    @ObservationIgnored private var ackBusy = false
    @ObservationIgnored private var ackDirty = false
    @ObservationIgnored private var ackAt: TimeInterval = 0
    @ObservationIgnored private var readiness = false
    @ObservationIgnored private var machineCheckAt: TimeInterval = 0
    @ObservationIgnored private var machineBusy = false
    @ObservationIgnored private var folderCheckAt: TimeInterval = 0
    @ObservationIgnored private var folderBusy = false
    @ObservationIgnored private var noticeUntil: TimeInterval?
    @ObservationIgnored private var rollback: Rollback?
    @ObservationIgnored private let logger = Logger(.node, "StandbyReplica")

    static let pullRetry: TimeInterval = 2
    static let machineCheckInterval: TimeInterval = 10
    static let folderCheckInterval: TimeInterval = 300

    init(settings: SettingsStore) {
        self.settings = settings
        folder = Self.folder(settings.value.nodeMode)
    }

    private static func folder(_ mode: NodeModeSettings) -> URL {
        mode.standbyFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? StandbyFiles.defaultLibrary
    }

    // MARK: - Lúc mở ứng dụng

    /// Nạp hai số nhiệm kỳ trước khi nối. Trả nhiệm kỳ cao nhất từng thấy của máy chủ đã ghép và dấu "mở lại làm máy dự
    /// phòng" nếu máy này vừa thôi làm máy chính.
    func prepare(masterID: UUID?) async -> (seen: Int, marker: StandbyReturnMarker?) {
        // Còn dấu nhận quyền mà lại mở ở Chế độ máy con: lần nhận trước không xong, bỏ dấu.
        await StandbyFiles.removeReplica(StandbyFiles.takeoverName)
        let loaded = await StandbyFiles.loadTerm()
        term = loaded.record
        policy = TakeoverPolicy(term: term.term)
        let marker = await StandbyFiles.loadReturn()
        reclaim = StandbyReclaim(resuming: marker, masterID: masterID, now: Date(), id: UUID())
        if reclaim != nil { logger.notice("Sẽ xin lấy lại quyền điều khiển khi đủ bản sao") }
        let data = await StandbyFiles.loadReplica(StandbyFiles.seenName)
        return (StandbySeenTerm.term(from: data, marker: marker, masterID: masterID), marker)
    }

    /// `NodeClientEffect.termRaised`: ghi cạnh mã thiết bị.
    /// C14: các lần ghi nhiệm kỳ chạy nối tiếp, lần sau không bao giờ bị lần trước ghi đè.
    @ObservationIgnored private var seenWrite: Task<Void, Never>?

    func saveSeen(_ seen: Int) {
        let masterID = node?.masterID
        let previous = seenWrite
        seenWrite = Task {
            await previous?.value
            if seen > 0, let masterID {
                let record = StandbySeenTerm(masterID: masterID, term: seen)
                _ = await StandbyFiles.saveReplica(record.encoded(), StandbyFiles.seenName)
            } else {
                await StandbyFiles.removeReplica(StandbyFiles.seenName)
            }
        }
    }

    // MARK: - Sự kiện của NodeClient

    func receive(_ effect: StandbyClientEffect) {
        switch effect {
        case .role(let on):
            setRole(on)
        case .connected(let next):
            guard isActive else { return }
            connection &+= 1
            handle(.masterConnected(term: next))
            ackDirty = true
        case .beat(let beat):
            guard isActive else { return }
            handle(.beat(beat))
            let stalled = policy.detector.condition == .stalled || beat.uiAge >= MasterLossDetector.stalledUIAge
            strip.beat(stalled: stalled, uptime: NodeSession.now.uptime, at: Date())
        case .state(let envelope):
            guard isActive, !isTakingOver else { return }
            stateEvents?.yield(
                StateEvent(
                    envelope: envelope, connection: connection,
                    masterNow: node?.client?.masterDate(now: NodeSession.now)))
        case .notice(let next):
            guard isActive else { return }
            wanted = next
            handle(.autoTakeoverChanged(next.autoTakeover))
            pull()
        case .handover(let handover):
            guard isActive else { return }
            logger.notice("Máy chính giao quyền, nhiệm kỳ \(handover.term, privacy: .public)")
            handle(.handover(handover, masterNow: node?.client?.masterDate(now: NodeSession.now)))
        }
    }

    func connectionRefused() {
        guard isActive else { return }
        handle(.connectionRefused)
    }

    private func setRole(_ on: Bool) {
        guard on != isActive, !isTakingOver else { return }
        isActive = on
        logger.notice("Vai máy dự phòng: \(on ? "nhận" : "thôi", privacy: .public)")
        if on { begin() }
        handle(.roleChanged(isStandby: on))
        if !on { end() }
    }

    private func begin() {
        strip = StandbyBeatStrip()
        connection &+= 1
        have = [:]
        pulling = []
        pullRetryAt = [:]
        wanted = StandbyNotice()
        machineCheckAt = 0
        http = NodeHTTP()
        openState()
        openLibrary()
        Task { [weak self] in
            let data = await StandbyFiles.loadReplica(StandbyFiles.settingsName)
            self?.noteSettings(data)
        }
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tick()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// Thôi vai: dừng mọi việc, giữ nguyên bản sao trên đĩa (máy chính mở lại thì vai về ngay sau đó).
    private func end() {
        tickTask?.cancel()
        tickTask = nil
        stopState()
        stopLibrary()
        http?.invalidate()
        http = nil
        ackBusy = false
        library = StandbyLibraryStatus()
        manifest = nil
        pathByEtag = [:]
        condition = .normal
        troubleSeconds = 0
        autoSecondsLeft = nil
    }

    /// Rời máy chủ có chủ ý hay mã thiết bị bị xoá: bỏ danh sách máy con nhận được (có mã thiết bị của các máy khác).
    func forget() {
        guard !isTakingOver else { return }
        dropReclaim()
        setRole(false)
        Task { await NodeKeychainStore.clear(account: NodeKeychainStore.standbyAccount) }
    }

    /// Thoát ứng dụng.
    func shutdown() {
        guard isActive else { return }
        tickTask?.cancel()
        stateTask?.cancel()
        syncTask?.cancel()
        http?.invalidate()
    }

    // MARK: - Máy trạng thái

    var isTakingOver: Bool {
        if case .takingOver = policy.phase { return true }
        return false
    }

    /// Bảng lớn đang hiện (mất máy chính hay máy chính đứng, chờ người trực).
    var isAsking: Bool {
        if case .asking = phase { return true }
        return false
    }

    private func handle(_ event: TakeoverPolicy.Event) {
        let effects = policy.handle(event, now: NodeSession.now)
        for effect in effects {
            perform(effect)
        }
        condition = policy.detector.condition
        troubleSeconds = policy.detector.troubleSeconds
        autoSecondsLeft = policy.autoSecondsLeft
    }

    private func perform(_ effect: TakeoverPolicy.Effect) {
        switch effect {
        case .phaseChanged(let next):
            changePhase(next)
        case .confirmTakeover:
            confirm()
        case .perform(let step, let term):
            let task: Task<Void, Never> = Task { [weak self] in await self?.run(step, term: term) }
            _ = task
        case .answerHandover(let term):
            answerHandover(term)
        case .handoverCancelled:
            show(StandbyText.handoverCancelled(masterName: masterName))
            logger.warning("Không nhận bàn giao: quá hạn, máy chính huỷ hay bản sao chưa đủ")
        case .takeoverFailed(let step):
            takeoverFailed(step)
        case .takeoverFinished, .askYield:
            // Chỉ có ở tiến trình đã là máy chính.
            break
        }
    }

    private func changePhase(_ next: TakeoverPhase) {
        let wasAsking = isAsking
        phase = next
        switch next {
        case .asking(let condition):
            guard !wasAsking else { return }
            let kind = condition == .stalled ? "đứng" : "mất liên lạc"
            logger.warning("Máy chính \(kind, privacy: .public): hiện bảng báo")
            node?.presentStandbyAlert()
        case .handingOver:
            show(StandbyText.handoverIncoming(masterName: masterName))
        case .following where wasAsking:
            logger.notice("Máy chính chạy lại bình thường")
        default:
            break
        }
    }

    private func show(_ text: String) {
        notice = text
        noticeUntil = NodeSession.now.uptime + 30
    }

    private func tick() {
        let uptime = NodeSession.now.uptime
        // Nhịp chờ trước, rồi mới xét hạn (TakeoverPolicy).
        handle(.tick)
        strip.tick(uptime: uptime)
        if let noticeUntil, uptime > noticeUntil {
            self.noticeUntil = nil
            notice = nil
        }
        guard !isTakingOver else { return }
        updateSource()
        pull()
        if ackDirty || uptime - ackAt >= StandbyBeat.interval - 0.1 { sendAck(uptime) }
        askForControl(uptime)
        if uptime >= machineCheckAt { checkMachine(uptime) }
        if folderUnavailable, uptime >= openRetryAt { openLibrary() }
        if uptime >= folderCheckAt { measureFolder(uptime) }
    }

    private func updateReadiness() {
        let ready = state.isReady && !state.isUnreadable && library.isComplete && library.progress.need > 0
        guard ready != readiness else { return }
        readiness = ready
        ackDirty = true
        handle(.replicaChanged(ready: ready))
    }

    // MARK: - Trạng thái buổi nhóm

    private func openState() {
        stopState()
        // Bản cũ hơn bỏ được: chỉ bản mới nhất có nghĩa.
        let (stream, continuation) = AsyncStream.makeStream(
            of: StateEvent.self, bufferingPolicy: .bufferingNewest(2))
        stateEvents = continuation
        let directory = StandbyFiles.replicaDirectory
        stateTask = Task.detached(priority: .userInitiated) { [weak self] in
            let store = StandbyStateStore(directory: directory)
            await self?.stateOpened(store)
            var connection = -1
            for await event in stream {
                let isFirst = event.connection != connection
                if isFirst {
                    connection = event.connection
                    await store.masterConnected()
                }
                let outcome = await store.receive(event.envelope, now: Date())
                // Lần đầu sau khi nối là bản cũ gửi lại, tuổi của nó không phải độ trễ.
                let saved = isFirst ? nil : ShowSnapshot.decode(event.envelope.snapshot)?.savedAt
                let lag = saved.flatMap { saved in event.masterNow.map { max($0.timeIntervalSince(saved), 0) } }
                await self?.stateReceived(outcome, store: store, lag: lag ?? 0)
            }
        }
    }

    private func stopState() {
        stateEvents?.finish()
        stateEvents = nil
        stateTask?.cancel()
        stateTask = nil
        stateStore = nil
        state = HeldState()
        updateReadiness()
    }

    private func stateOpened(_ store: StandbyStateStore) async {
        let isReady = await store.isReady
        guard isActive else { return }
        stateStore = store
        state.isReady = isReady
        updateReadiness()
    }

    private func stateReceived(_ outcome: StandbyStateOutcome, store: StandbyStateStore, lag: TimeInterval) async {
        var next = state
        next.seq = await store.seq
        next.isReady = await store.isReady
        next.isUnreadable = await store.isMismatched
        next.heldAt = await store.receivedAt
        guard stateStore === store else { return }
        switch outcome {
        case .kept(let saved):
            next.lag = lag
            if !saved { logger.warning("Không ghi được trạng thái buổi nhóm xuống đĩa; vẫn giữ trong bộ nhớ") }
        case .unreadable:
            if !state.isUnreadable { logger.warning("Không đọc được trạng thái buổi nhóm: hai máy khác bản") }
        case .stale:
            break
        }
        guard next != state else { return }
        state = next
        ackDirty = true
        updateReadiness()
    }

    // MARK: - Thư viện

    private func openLibrary() {
        openTask?.cancel()
        syncTask?.cancel()
        syncTask = nil
        syncer = nil
        folderUnavailable = false
        folderCheckAt = 0
        guard let http else { return }
        let root = folder
        openTask = Task { [weak self] in
            let store = await StandbyBackground.run(timeout: 15, fallback: nil as StandbyLibraryStore?) {
                do {
                    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                } catch {
                    return nil
                }
                guard FileManager.default.isWritableFile(atPath: root.path) else { return nil }
                return StandbyLibraryStore(root: root)
            }
            guard !Task.isCancelled, let self, self.isActive, self.folder == root else { return }
            guard let store else {
                self.folderUnavailable = true
                self.openRetryAt = NodeSession.now.uptime + 30
                self.logger.error("Không mở được thư mục bản sao thư viện")
                return
            }
            let syncer = StandbyLibrarySyncer(
                store: store, transport: NodeHTTPMediaTransport(http: http),
                onChange: { [weak self] status in await self?.libraryChanged(status, root: root) })
            self.syncer = syncer
            self.lastSource = nil
            self.updateSource()
            if let manifest = self.manifest { await syncer.setManifest(manifest) }
            self.syncTask = Task.detached(priority: .utility) {
                await store.purgeTrash(now: Date())
                await syncer.run()
            }
        }
    }

    private func stopLibrary() {
        openTask?.cancel()
        openTask = nil
        syncTask?.cancel()
        syncTask = nil
        syncer = nil
        lastSource = nil
    }

    private func libraryChanged(_ status: StandbyLibraryStatus, root: URL) {
        guard isActive, folder == root, !isTakingOver, status != library else { return }
        if status.problem != library.problem, let problem = status.problem {
            logger.warning("Chép thư viện: \(problem.rawValue, privacy: .public)")
        }
        if status.isComplete, !library.isComplete {
            folderCheckAt = 0
            logger.notice("Thư viện bản sao đã đủ \(status.progress.need, privacy: .public) tệp")
        }
        library = status
        ackDirty = true
        updateReadiness()
    }

    private struct Source: Equatable {
        var endpoint: NodeMasterEndpoint
        var token: String
    }

    @ObservationIgnored private var lastSource: Source?

    /// Máy chính và mã thiết bị đổi (nối lại ở địa chỉ khác) thì báo cho bộ chép.
    private func updateSource() {
        guard let syncer, let endpoint = node?.client?.endpoint, let token = node?.token else { return }
        let source = Source(endpoint: endpoint, token: token)
        guard source != lastSource else { return }
        lastSource = source
        Task { await syncer.setSource(endpoint: source.endpoint, token: source.token) }
    }

    /// Media cảnh đang lên màn mà máy con chưa có (theo dấu tệp, thư viện và danh sách media dùng chung cách tính): chép
    /// trước.
    func setUrgent(_ tags: Set<String>) {
        guard isActive, tags != urgentTags else { return }
        urgentTags = tags
        pushUrgent()
    }

    private func pushUrgent() {
        guard let syncer else { return }
        let paths = urgentTags.compactMap { pathByEtag[$0] }.sorted()
        Task { await syncer.setUrgent(paths) }
    }

    /// Chọn thư mục khác: hộp chọn, quét ở nền, hỏi khi thư mục đang có tệp.
    func chooseFolder() {
        guard !isTakingOver else { return }
        Task { await runChooseFolder() }
    }

    private func runChooseFolder() async {
        while true {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            panel.message = StandbyText.folderTitle
            panel.prompt = StandbyText.chooseFolder
            guard await run(panel) == .OK, let chosen = panel.url else { return }
            let current = folder
            let found = await StandbyBackground.run(timeout: 20, fallback: nil as FolderFacts?) {
                Self.inspect(chosen)
            }
            guard let found else {
                show(StandbyText.folderUnavailable)
                return
            }
            guard found.root != current else { return }
            guard found.files > 0 else {
                useFolder(found.root)
                return
            }
            let line = StandbyText.replaceFolder(
                found.root.lastPathComponent, files: found.files, masterName: masterName)
            let alert = NSAlert()
            alert.messageText = line.title
            alert.informativeText = line.detail
            alert.addButton(withTitle: StandbyText.chooseOtherFolder)
            let replace = alert.addButton(withTitle: StandbyText.replaceFolderButton)
            replace.hasDestructiveAction = true
            alert.addButton(withTitle: String(localized: "Huỷ"))
            switch await run(alert) {
            case .alertFirstButtonReturn: continue
            case .alertSecondButtonReturn:
                useFolder(found.root)
                return
            default: return
            }
        }
    }

    private struct FolderFacts: Sendable {
        var root: URL
        var files: Int
    }

    nonisolated private static func inspect(_ chosen: URL) -> FolderFacts? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: chosen.path) else { return nil }
        let isEmpty = !names.contains { $0 != ".DS_Store" }
        let root = StandbyFolder.root(chosen: chosen, isEmpty: isEmpty, isLibrary: names.contains("library.json"))
        return FolderFacts(root: root, files: LibraryFileScanner.scan(root: root).files.count)
    }

    private func useFolder(_ url: URL) {
        settings.value.nodeMode.standbyFolder = url.path == StandbyFiles.defaultLibrary.path ? nil : url.path
        folder = url
        folderBytes = nil
        folderFree = nil
        library = StandbyLibraryStatus()
        updateReadiness()
        logger.notice("Đổi thư mục bản sao thư viện")
        guard isActive else { return }
        openLibrary()
    }

    private func measureFolder(_ uptime: TimeInterval) {
        guard !folderBusy else { return }
        folderBusy = true
        folderCheckAt = uptime + Self.folderCheckInterval
        let root = folder
        Task { [weak self] in
            let measured = await StandbyBackground.run(timeout: 60, fallback: nil as (Int, Int?)?) {
                let bytes = LibraryFileScanner.scan(root: root).files.reduce(0) { $0 + $1.byteCount }
                let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                return (bytes, values?.volumeAvailableCapacityForImportantUsage.map { Int($0) })
            }
            guard let self else { return }
            self.folderBusy = false
            guard let measured, self.folder == root else { return }
            self.folderBytes = measured.0
            self.folderFree = measured.1
        }
    }

    // MARK: - Kéo thư viện, cài đặt, danh sách máy con

    private func number(_ part: Part) -> UInt64 {
        switch part {
        case .library: wanted.library
        case .settings: wanted.settings
        case .registry: wanted.registry
        }
    }

    private func pull() {
        guard !isTakingOver, let http, let node, node.phase == .online, let client = node.client else { return }
        let uptime = NodeSession.now.uptime
        for part in Part.allCases {
            let version = number(part)
            guard version != 0, have[part] != version, !pulling.contains(part), uptime >= pullRetryAt[part] ?? 0,
                let request = client.standbyRequest(path: part.path)
            else { continue }
            pulling.insert(part)
            Task { [weak self] in
                let reply = await http.send(request, timeout: 20, maxBytes: LibraryManifest.maxBodyBytes)
                let body = reply.flatMap { $0.status == 200 ? $0.body : nil }
                let ok = await self?.store(part, body: body) ?? false
                self?.pulled(part, version: version, ok: ok, status: reply?.status)
            }
        }
    }

    private func pulled(_ part: Part, version: UInt64, ok: Bool, status: Int?) {
        pulling.remove(part)
        guard isActive else { return }
        if ok {
            have[part] = version
        } else {
            pullRetryAt[part] = NodeSession.now.uptime + Self.pullRetry
            logger.warning("Kéo \(part.path, privacy: .public) chưa được, mã \(status ?? 0, privacy: .public)")
        }
    }

    private func store(_ part: Part, body: String?) async -> Bool {
        guard let body, isActive else { return false }
        switch part {
        case .library:
            let read = await StandbyBackground.run(timeout: 20, fallback: nil as (LibraryManifest, [String: String])?) {
                guard let manifest = try? NodeCoding.makeDecoder().decode(LibraryManifest.self, from: Data(body.utf8))
                else { return nil }
                let media = manifest.items.filter { !LibraryPath.isDocument($0.path) }
                return (manifest, Dictionary(media.map { ($0.etag, $0.path) }, uniquingKeysWith: { first, _ in first }))
            }
            guard let read, isActive, !isTakingOver else { return false }
            manifest = read.0
            pathByEtag = read.1
            await syncer?.setManifest(read.0)
            if !urgentTags.isEmpty { pushUrgent() }
            return true
        case .settings:
            let data = Data(body.utf8)
            let isReadable = await StandbyBackground.run(timeout: 5, fallback: false) {
                StandbySettings.decode(data) != nil
            }
            guard isReadable, await StandbyFiles.saveReplica(data, StandbyFiles.settingsName) else { return false }
            noteSettings(data)
            return true
        case .registry:
            let archive = await StandbyBackground.run(timeout: 5, fallback: NodeRegistryArchive.decode("")) {
                NodeRegistryArchive.decode(body)
            }
            // `decode` trả danh sách rỗng khi hỏng.
            guard !archive.nodes.isEmpty || !body.contains("\"token\""), isActive else { return false }
            return await NodeKeychainStore.save(archive, account: NodeKeychainStore.standbyAccount)
        }
    }

    private func noteSettings(_ data: Data?) {
        guard let data, isActive else { return }
        Task { [weak self] in
            let steps = await StandbyBackground.run(timeout: 5, fallback: nil as Int?) {
                StandbySettings.decode(data).map { StandbyDeviceSteps.find(in: $0)?.steps.count ?? 0 }
            }
            guard let self, let steps else { return }
            self.hasSettings = true
            self.deviceSteps = steps
        }
    }

    // MARK: - Báo máy chính

    private func ack(_ term: Int, ready: Bool) -> StandbyAck {
        StandbyAck(
            term: term, seq: state.seq, library: library.progress, ready: ready, hasAPIKeys: hasKeys,
            hasZoomBridge: hasKeys == nil ? nil : zoomInstalled && zoomSignedIn,
            isStateUnreadable: state.isUnreadable, version: NodeModeController.appInfo.version)
    }

    private func sendAck(_ uptime: TimeInterval) {
        guard !ackBusy, let http, let node, node.phase == .online, let client = node.client,
            let request = client.standbyAckRequest(ack(client.highestTerm, ready: readiness))
        else { return }
        ackBusy = true
        ackDirty = false
        ackAt = uptime
        Task { [weak self] in
            _ = await http.send(request, timeout: 3)
            self?.ackBusy = false
        }
    }

    private func answerHandover(_ term: Int) {
        guard let http, let request = node?.client?.standbyAckRequest(ack(term, ready: true)) else {
            // Trả lời ở lượt sau, không gọi lồng vào máy trạng thái.
            Task { [weak self] in self?.handle(.handoverAnswered(.failed)) }
            return
        }
        Task { [weak self] in
            let reply = await http.send(request, timeout: 3)
            let answer: TakeoverPolicy.HandoverAnswer =
                switch reply?.status {
                case 200: .accepted
                case 409: .refused
                default: .failed
                }
            self?.logger.notice("Trả lời bàn giao: mã \(reply?.status ?? 0, privacy: .public)")
            self?.handle(.handoverAnswered(answer))
        }
    }

    // MARK: - Lấy lại quyền điều khiển (mục 5.4 điều 3, 5.5)

    /// Bản sao đủ thì gửi yêu cầu, rồi hỏi thăm. Máy kia giao quyền thì `.handover` tới như mọi lần chuyển quyền; đang có
    /// bảng báo mất máy chính thì thôi hỏi, người trực nhận điều khiển ở bảng đó.
    private func askForControl(_ uptime: TimeInterval) {
        switch phase {
        case .following, .suspect: break
        default: return
        }
        guard var next = reclaim, let http, let node, node.phase == .online, let client = node.client,
            let request = next.tick(ready: readiness, uptime: uptime),
            let message = client.standbyHandoverRequest(request)
        else { return }
        reclaim = next
        Task { [weak self] in
            let reply = await http.send(message, timeout: 3)
            self?.controlAnswered(
                StandbyReclaim.Answer(status: reply?.status, body: reply?.body ?? ""), id: request.id)
        }
    }

    private func controlAnswered(_ answer: StandbyReclaim.Answer, id: UUID) {
        guard var next = reclaim else { return }
        next.answered(answer, id: id, uptime: NodeSession.now.uptime)
        guard next != reclaim else { return }
        if next.phase != reclaim?.phase {
            logger.notice("Xin lấy lại quyền điều khiển: \(String(describing: next.phase), privacy: .public)")
        }
        reclaim = next
    }

    /// "Gửi lại".
    func retryReclaim() {
        reclaim?.retry(id: UUID())
    }

    /// "Thôi, ở lại làm máy dự phòng": rút yêu cầu đang chờ ở máy kia rồi bỏ ý định.
    func stopReclaim() {
        guard let current = reclaim, !isTakingOver else { return }
        logger.notice("Người trực thôi lấy lại quyền điều khiển")
        if current.isAsking, let http,
            let message = node?.client?.standbyHandoverRequest(
                StandbyHandoverRequest(id: current.id, isCancelled: true))
        {
            Task { _ = await http.send(message, timeout: 3) }
        }
        dropReclaim()
    }

    private func dropReclaim() {
        guard reclaim != nil else { return }
        reclaim = nil
        Task { await StandbyFiles.clearReturn() }
    }

    // MARK: - Khoá, Cầu nối Zoom, bàn trộn ở máy này

    func recheckMachine() {
        machineCheckAt = 0
    }

    private func checkMachine(_ uptime: TimeInterval) {
        guard !machineBusy else { return }
        machineBusy = true
        machineCheckAt = uptime + Self.machineCheckInterval
        Task { [weak self] in
            // Chỉ hỏi tên khoá, không đọc giá trị.
            let names = Set(await KeychainSecrets.storedNames())
            let presence = await ZoomBridgeKitInstaller.readPresence()
            let kit = ZoomBridgeKitStatus.evaluate(presence, expected: ZoomBridgeKitVersion.expected)
            let mixer = await StandbyBackground.run(timeout: 4, fallback: false) { Self.hasMixerDevice() }
            guard let self else { return }
            self.machineBusy = false
            let keys = names.isSuperset(of: ["gemini", "anthropic"])
            if keys != self.hasKeys { self.ackDirty = true }
            self.hasKeys = keys
            self.zoomInstalled = !kit.blocksBridge
            self.zoomSignedIn = names.contains(ZoomAccount.refreshKey)
            self.hasMixer = mixer
        }
    }

    /// Bàn trộn đang cắm USB vào máy này.
    nonisolated static func hasMixerDevice() -> Bool {
        AudioDevices.inputs().contains { $0.name.localizedCaseInsensitiveContains(StandbyText.mixerName) }
    }

    // MARK: - Dữ kiện cho giao diện

    var masterName: String { node?.masterName ?? String(localized: "Máy chính") }

    var facts: StandbyReplicaFacts {
        StandbyReplicaFacts(
            name: node?.nodeName ?? "", isConnected: node?.phase == .online,
            library: library.progress.need > 0 ? library.progress : nil, stateLag: state.lag,
            isStateUnreadable: state.isUnreadable, stateHeldAt: state.heldAt, hasSettings: hasSettings,
            hasAPIKeys: hasKeys, hasZoomBridge: hasKeys == nil ? nil : zoomInstalled && zoomSignedIn,
            version: NodeModeController.appInfo.version)
    }

    /// Thứ chưa có ngay sau khi nhận quyền.
    var missing: [StandbyText.Missing] {
        var items: [StandbyText.Missing] = []
        if !hasMixer { items.append(.audio(device: StandbyText.mixerName)) }
        items.append(.zoom(bridgeInstalled: zoomInstalled))
        items.append(.interpretation(hasKeys: hasKeys ?? false))
        if missingFiles > 0 { items.append(.files(missingFiles)) }
        return items
    }

    private var missingFiles: Int { max(library.progress.need - library.progress.have, 0) }

    var alert: StandbyText.Alert? {
        guard case .asking(let condition) = phase else { return nil }
        return StandbyText.alert(
            condition, seconds: troubleSeconds, masterName: masterName, now: Date(), timeZone: .current,
            autoSecondsLeft: autoSecondsLeft)
    }

    // MARK: - Nút của người trực

    /// "Nhận điều khiển": đang có sự cố thì làm ngay; máy chính còn sống thì hỏi xác nhận.
    func pressTakeover() {
        logger.notice("Người trực bấm Nhận điều khiển")
        handle(.takeoverPressed(confirmed: false))
    }

    func decline() {
        logger.notice("Người trực bấm Chưa cần")
        handle(.declinePressed)
        handle(.tick)
    }

    private func confirm() {
        Task { [weak self] in
            let alert = NSAlert()
            alert.messageText = StandbyText.confirmTakeover.title
            alert.informativeText = StandbyText.confirmTakeover.detail
            // "Huỷ" là nút mặc định: lỡ bấm ⏎ không làm đổi máy điều khiển.
            alert.addButton(withTitle: String(localized: "Nhận điều khiển")).keyEquivalent = ""
            alert.addButton(withTitle: String(localized: "Huỷ")).keyEquivalent = "\r"
            guard await self?.run(alert) == .alertFirstButtonReturn else { return }
            self?.handle(.takeoverPressed(confirmed: true))
        }
    }

    private func run(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        guard let window = node?.sheetWindow else { return .cancel }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
    }

    private func run(_ panel: NSOpenPanel) async -> NSApplication.ModalResponse {
        guard let window = node?.sheetWindow else { return .cancel }
        return await withCheckedContinuation { continuation in
            panel.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
    }

    // MARK: - Nhận điều khiển (mục 5.3, các bước trước khi mở lại)

    private func run(_ step: TakeoverStep, term next: Int) async {
        let started = NodeSession.now.uptime
        let ok = await perform(step, term: next)
        let milliseconds = Int(((NodeSession.now.uptime - started) * 1000).rounded())
        logger.notice(
            "Nhận điều khiển, bước \(step.rawValue, privacy: .public): \(ok ? "xong" : "lỗi", privacy: .public), \(milliseconds, privacy: .public) ms"
        )
        handle(.stepFinished(step, ok: ok))
    }

    private func perform(_ step: TakeoverStep, term next: Int) async -> Bool {
        switch step {
        case .saveTerm:
            // Từ đây không chép, không nhận trạng thái mới: bản sao sắp thành bản chính.
            stopLibrary()
            stateEvents?.finish()
            stateEvents = nil
            var record = term
            record.raise(to: next, since: Date())
            guard record.term == next, await StandbyFiles.saveTerm(record) else { return false }
            term = record
            return true
        case .saveState:
            guard let marker = policy.marker, let masterID = node?.masterID else { return false }
            // Quyền sắp về máy này: ý định đã xong.
            dropReclaim()
            let record = StandbyTakeoverRecord(
                marker: marker, at: Date(), masterID: masterID, masterName: node?.masterName, library: folder.path,
                missingFiles: missingFiles)
            let marked = await StandbyFiles.saveReplica(record.encoded(), StandbyFiles.takeoverName)
            let saved = await stateStore?.persist() ?? false
            return marked && saved
        case .switchMode:
            switchMode()
            return true
        case .relaunch:
            return node?.relaunchForTakeover() ?? false
        case .restoreState, .applySettings, .loadNodes, .advertise, .deviceCommand, .report:
            // Làm ở lần mở sau (``StandbyTakeover``).
            return false
        }
    }

    private func switchMode() {
        var value = settings.value
        rollback = Rollback(
            libraryPath: value.libraryPath, assignments: value.outputAssignments,
            mainOutputAttached: value.mainOutputAttached)
        value.libraryPath = folder.path
        for (display, role) in node?.takeoverRoles ?? [] {
            value.assign(role, toDisplay: display.uuid, name: display.name)
        }
        value.mainOutputAttached = true
        value.appMode = .full
        value.appModeChosen = true
        settings.value = value
    }

    private func takeoverFailed(_ step: TakeoverStep) {
        logger.error("Nhận điều khiển không xong ở bước \(step.rawValue, privacy: .public)")
        node?.takeoverCancelled()
        if let rollback {
            var value = settings.value
            value.libraryPath = rollback.libraryPath
            value.outputAssignments = rollback.assignments
            value.mainOutputAttached = rollback.mainOutputAttached
            value.appMode = .node
            settings.value = value
            self.rollback = nil
        }
        show(StandbyText.takeoverFailed(step))
        Task { [weak self] in
            await StandbyFiles.removeReplica(StandbyFiles.takeoverName)
            guard let self, self.isActive, !self.isTakingOver else { return }
            self.openState()
            self.openLibrary()
        }
    }
}
