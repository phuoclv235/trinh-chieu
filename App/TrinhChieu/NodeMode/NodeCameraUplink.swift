@preconcurrency import AVFoundation
import CoreModel
import CoreVideo
import CryptoKit
import Foundation
import Metal
import Network
import NodeSync
import QuartzCore
import RenderEngine
import os

/// Camera cắm ở máy con gửi hình về máy chủ (TM.12 mục 3.4, phía máy con). Mặc định tắt
/// (`NodeModeSettings.shareCameras`): tắt thì không xin quyền, không liệt kê, không mở camera nào.
///
/// Bật: xin quyền Camera (không chặn luồng chính), liệt kê camera ở nền có thời hạn (khoá `key` là 16 ký tự hex đầu
/// của SHA-256 mã thiết bị; mã thô không rời máy, không vào nhật ký), báo máy chủ qua ``onReport``. Sự kiện `uplinks`
/// đi vào ``NodeUplinkSenderState`` (lõi); việc ra là mở, đóng camera (bằng một ``CameraCaptureSupervisor`` riêng của
/// máy con, đăng ký vào `InputFrameHub` của máy con **dưới đúng mã nguồn của máy chủ**: máy con đang chiếu cảnh có
/// camera này thì vẽ thẳng khung tại chỗ), và mở, đóng kết nối `POST /node/uplink/<id>` (``NodeUplinkLink``). Nén
/// bằng ``NodeInputEncoder`` (chung với TM.9) ở hàng đợi riêng của ``NodeUplinkStreamer``. Lỗi camera, bộ nén hay
/// mạng chỉ làm hỏng camera đó.
@MainActor final class NodeCameraUplink {
    /// Một camera thấy được trên máy này, cho cửa sổ máy con.
    struct LocalCamera: Equatable, Identifiable {
        var key: String
        var name: String
        var kind: NodeModeText.CameraKind
        var formats: [CameraFormat]
        var id: String { key }
    }

    /// Công tắc, quyền, danh sách camera, camera đang mở (cho cửa sổ máy con).
    private(set) var share: NodeCameraShare = .off
    private(set) var cameras: [LocalCamera] = []
    private(set) var sending: [NodeUplinkItem] = []
    /// Gọi khi công tắc, quyền hay danh sách đổi: đưa vào `NodeClient` (`camerasChanged`).
    var onReport: ((NodeCameraShare, [NodeCameraInfo]) -> Void)?
    /// Gọi khi phần hiện trên cửa sổ đổi.
    var onChange: (() -> Void)?
    /// Đầu yêu cầu `POST /node/uplink/<id>` và máy chủ hiện tại (`NodeClient.uplinkRequestHead`); `nil` khi chưa ghép.
    var requestHead: ((InputSourceID) -> (head: Data, endpoint: NodeMasterEndpoint)?)?

    let hub: InputFrameHub
    private let supervisor: CameraCaptureSupervisor?
    private let streamer: NodeUplinkStreamer
    private var state = NodeUplinkSenderState()
    private var enabled = false
    private var uniqueIDs: [String: String] = [:]
    private var openItems: [InputSourceID: NodeUplinkItem] = [:]
    private var links: [InputSourceID: NodeUplinkLink] = [:]
    private var linkGeneration = 0
    private var deadline: Task<Void, Never>?
    private var listing: Task<Void, Never>?
    private var observers: [any NSObjectProtocol] = []
    private let logger = Logger(.node, "CameraUplink")

    init(hub: InputFrameHub) {
        self.hub = hub
        streamer = NodeUplinkStreamer(hub: hub)
        if let device = MTLCreateSystemDefaultDevice() {
            supervisor = CameraCaptureSupervisor(hub: hub, device: device)
        } else {
            supervisor = nil
        }
        streamer.onEncoderFailure = { [weak self] id in
            Task { @MainActor in self?.encoderFailed(id) }
        }
    }

    /// Mã của mọi camera máy này có thể gửi (để `NodeInputReceiver` không mở đường TM.9 cho chúng).
    nonisolated static func ownPrefix(node: NodeID) -> String {
        String(InputSourceID.nodeCamera(node: node, key: "x").rawValue.dropLast())
    }

    /// `key` bền của một camera: 16 ký tự hex đầu của SHA-256 mã thiết bị macOS.
    nonisolated static func key(uniqueID: String) -> String {
        let digest = SHA256.hash(data: Data(uniqueID.utf8))
        return String(digest.map { String(format: "%02x", $0) }.joined().prefix(16))
    }

    // MARK: - Công tắc

    /// Bật tắt "Cho máy chủ dùng camera của máy này". Tắt thì đóng mọi camera và kết nối ngay.
    func setEnabled(_ value: Bool) {
        guard value != enabled else {
            report()
            return
        }
        enabled = value
        if value {
            logger.notice("Bật cho máy chủ dùng camera của máy này")
            startWatching()
            Task { await self.checkAccessAndList() }
        } else {
            logger.notice("Tắt cho máy chủ dùng camera của máy này")
            stopWatching()
            listing?.cancel()
            listing = nil
            apply(state.stopAll())
            share = .off
            cameras = []
            uniqueIDs = [:]
            supervisor?.setDemand([])
            report()
            onChange?()
        }
    }

    /// Sự kiện `uplinks` (rỗng khi bị thu hồi, máy chủ mở lại, mất máy chủ quá lâu). Tắt công tắc thì bỏ qua.
    func setUplinks(_ uplinks: NodeUplinks) {
        let next = enabled && share == .on ? uplinks : .none
        apply(state.setUplinks(next, now: Self.now()))
    }

    /// Đóng hết (rời máy chủ, thoát).
    func shutdown() {
        apply(state.stopAll())
        stopWatching()
        listing?.cancel()
        deadline?.cancel()
        let supervisor = supervisor
        Task { await supervisor?.stopAll() }
        streamer.stopAll()
    }

    /// Gửi lại báo cáo hiện tại (phiên `NodeClient` mới).
    func report() {
        let infos = share == .on ? cameras.compactMap(Self.info) : []
        onReport?(share, infos)
    }

    private static func info(_ camera: LocalCamera) -> NodeCameraInfo? {
        var seen = Set<NodeCameraFormat>()
        let formats = camera.formats.filter { $0.frameRate >= CameraFormat.minimumAutoFrameRate }
            .sorted(by: >)
            .map { NodeCameraFormat(width: $0.width, height: $0.height) }
            .filter { seen.insert($0).inserted }
        return NodeCameraInfo(key: camera.key, name: camera.name, formats: formats)
    }

    nonisolated static func now() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    // MARK: - Quyền, liệt kê

    private func checkAccessAndList() async {
        let allowed = await CameraCaptureSupervisor.requestAccess()
        guard enabled else { return }
        share = allowed ? .on : .denied
        if !allowed {
            logger.notice("macOS chưa cho dùng camera")
            cameras = []
            apply(state.setLocalCameras([], now: Self.now()))
            report()
            onChange?()
            return
        }
        report()
        onChange?()
        relist()
    }

    private func relist() {
        guard enabled, share == .on else { return }
        listing?.cancel()
        listing = Task { [weak self] in
            let found = await NodeCameraListing.list(timeout: 5)
            guard !Task.isCancelled, let self, self.enabled, self.share == .on else { return }
            self.listed(found)
        }
    }

    private func listed(_ found: [NodeCameraListing.Entry]?) {
        // Liệt kê quá hạn: giữ danh sách cũ, thử lại ở lần cắm rút kế.
        guard let found else {
            logger.warning("Liệt kê camera quá hạn; giữ danh sách cũ")
            return
        }
        var ids: [String: String] = [:]
        var next: [LocalCamera] = []
        for entry in found {
            let key = Self.key(uniqueID: entry.candidate.uniqueID)
            guard ids[key] == nil, next.count < NodeCameraInfo.maxCameras else { continue }
            ids[key] = entry.candidate.uniqueID
            next.append(
                LocalCamera(key: key, name: entry.candidate.name, kind: entry.kind, formats: entry.formats))
        }
        uniqueIDs = ids
        let changed = next != cameras
        cameras = next
        if changed {
            logger.info("Camera của máy này: \(next.count, privacy: .public)")
            report()
            onChange?()
        }
        apply(state.setLocalCameras(Set(ids.keys), now: Self.now()))
    }

    private func startWatching() {
        guard observers.isEmpty else { return }
        supervisor?.watchDevices()
        let center = NotificationCenter.default
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.relist() }
            }
            observers.append(observer)
        }
    }

    private func stopWatching() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
    }

    // MARK: - Việc của lõi

    private func apply(_ actions: [NodeUplinkSenderState.Action]) {
        for action in actions {
            switch action {
            case .openCamera(let item):
                openCamera(item)
            case .closeCamera(let id):
                closeCamera(id)
            case .connect(let item):
                connect(item)
            case .disconnect(let id):
                disconnect(id)
            }
        }
        let open = state.openCameras
        if open != sending {
            sending = open
            onChange?()
        }
        scheduleDeadline()
    }

    private func openCamera(_ item: NodeUplinkItem) {
        openItems[item.id] = item
        streamer.open(item)
        refreshCaptures()
        logger.notice("Mở camera gửi về máy chủ: \(item.id.rawValue, privacy: .public)")
    }

    private func closeCamera(_ id: InputSourceID) {
        openItems[id] = nil
        streamer.close(id)
        refreshCaptures()
        logger.notice("Đóng camera gửi về máy chủ: \(id.rawValue, privacy: .public)")
    }

    /// Danh sách nguồn của bộ chạy camera: mỗi camera đang mở một nguồn mang mã của máy chủ, định dạng gần cỡ nén nhất.
    private func refreshCaptures() {
        guard let supervisor else { return }
        var list = InputSourceList()
        var demand: [InputSourceID] = []
        for (id, item) in openItems.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            guard let uniqueID = uniqueIDs[item.key], let camera = cameras.first(where: { $0.key == item.key })
            else { continue }
            let identity = CameraIdentity(uniqueID: uniqueID, modelID: "", name: camera.name)
            let source = InputSource(
                id: id, name: camera.name, kind: .camera(identity),
                cameraFormat: Self.captureFormat(for: item, among: camera.formats), keepWarm: false)
            if list.upsert(source) {
                demand.append(id)
            }
        }
        supervisor.sources = list
        supervisor.setDemand(demand)
    }

    /// Định dạng bắt hình: không nhỏ hơn cỡ nén, gần nhất, 30 (hay gần 30) khung; không có thì Tự chọn.
    nonisolated static func captureFormat(for item: NodeUplinkItem, among formats: [CameraFormat]) -> CameraFormat? {
        let usable = formats.filter { (24...30).contains($0.frameRate) }
        let large = usable.filter { $0.width >= item.width && $0.height >= item.height }
        let pool = large.isEmpty ? usable : large
        return pool.min { lhs, rhs in
            let left = (abs(lhs.width * lhs.height - item.width * item.height), abs(lhs.frameRate - item.fps))
            let right = (abs(rhs.width * rhs.height - item.width * item.height), abs(rhs.frameRate - item.fps))
            return left < right
        }
    }

    private func connect(_ item: NodeUplinkItem) {
        links.removeValue(forKey: item.id)?.stop()
        guard let request = requestHead?(item.id) else {
            apply(state.linkFailed(item.id, now: Self.now()))
            return
        }
        linkGeneration += 1
        let generation = linkGeneration
        let id = item.id
        let streamer = streamer
        let link = NodeUplinkLink(
            id: id, generation: generation, endpoint: request.endpoint, head: request.head,
            onKeyFrame: { streamer.requestKeyFrame(id) },
            onOpen: { [weak self] outbox in
                Task { @MainActor in self?.linkOpened(id, generation: generation, outbox: outbox) }
            },
            onEnd: { [weak self] status, retryAfter in
                Task { @MainActor in self?.linkEnded(id, generation: generation, status: status, retryAfter: retryAfter)
                }
            })
        links[id] = link
        link.start()
    }

    private func disconnect(_ id: InputSourceID) {
        streamer.detach(id)
        links.removeValue(forKey: id)?.stop()
    }

    private func linkOpened(_ id: InputSourceID, generation: Int, outbox: NodeInputOutbox) {
        guard links[id]?.generation == generation else {
            outbox.close()
            return
        }
        streamer.attach(id, outbox: outbox)
        logger.notice("Đang gửi camera \(id.rawValue, privacy: .public) về máy chủ")
        apply(state.linkOpened(id, now: Self.now()))
    }

    private func linkEnded(_ id: InputSourceID, generation: Int, status: Int?, retryAfter: TimeInterval?) {
        guard links[id]?.generation == generation else { return }
        links[id] = nil
        streamer.detach(id)
        let code = status.map { String($0) } ?? String(localized: "mạng")
        logger.notice("Kết nối gửi camera \(id.rawValue, privacy: .public) đóng (\(code, privacy: .public))")
        apply(state.linkFailed(id, status: status, retryAfter: retryAfter, now: Self.now()))
    }

    private func encoderFailed(_ id: InputSourceID) {
        links.removeValue(forKey: id)?.stop()
        logger.warning("Bộ nén camera \(id.rawValue, privacy: .public) lỗi; thử lại sau 30 giây")
        apply(state.encoderFailed(id, now: Self.now()))
    }

    private func scheduleDeadline() {
        deadline?.cancel()
        guard let next = state.nextDeadline else {
            deadline = nil
            return
        }
        let delay = max(0.05, next - Self.now())
        deadline = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(min(delay, 120) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.apply(self.state.tick(now: Self.now()))
        }
    }
}

// MARK: - Liệt kê camera

/// Liệt kê camera ở nền có thời hạn (`AVCaptureDevice` có thể treo khi thiết bị hỏng): quá hạn thì `nil`.
enum NodeCameraListing {
    struct Entry: Sendable {
        var candidate: CameraCandidate
        var kind: NodeModeText.CameraKind
        var formats: [CameraFormat]
    }

    private static let queue = DispatchQueue(label: "app.trinhchieu.node.camera.list", qos: .userInitiated)

    static func list(timeout: TimeInterval) async -> [Entry]? {
        let once = ResumeOnce()
        return await withCheckedContinuation { (continuation: CheckedContinuation<[Entry]?, Never>) in
            queue.async {
                let devices = CameraDevices()
                let entries = devices.candidates().map { candidate in
                    Entry(
                        candidate: candidate, kind: kind(uniqueID: candidate.uniqueID),
                        formats: devices.formats(uniqueID: candidate.uniqueID))
                }
                if once.claim() { continuation.resume(returning: entries) }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                if once.claim() { continuation.resume(returning: nil) }
            }
        }
    }

    private static func kind(uniqueID: String) -> NodeModeText.CameraKind {
        guard let device = AVCaptureDevice(uniqueID: uniqueID) else { return .external }
        switch device.deviceType {
        case .builtInWideAngleCamera: return .builtIn
        case .continuityCamera: return .continuity
        default: return .external
        }
    }
}

/// Cờ "đã trả" có khoá: chỉ lần `claim()` đầu được `true` (closure có thể là `@Sendable`).
final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return false }
        done = true
        return true
    }
}

// MARK: - Nén

/// Nén các camera đang mở (TM.12, máy con) ở hàng đợi riêng theo nhịp 30 khung/giây, như ``NodeInputRelay``: đọc khung
/// mới nhất của `InputFrameHub` máy con, khung trùng mốc giờ thì bỏ (đứng hình thì gửi nhịp 2 giây một lần), nén bằng
/// ``NodeInputEncoder`` chỉ khi kết nối đã nhận `101`, đẩy vào hàng chờ của kết nối (``NodeInputOutbox``: chậm thì bỏ
/// khung tới khung khoá). Không chạm luồng chính, không chạm vòng dựng hình.
final class NodeUplinkStreamer: @unchecked Sendable {
    /// Gọi trên luồng bất kỳ khi bộ nén một camera hỏng (một lần mỗi phiên nén).
    var onEncoderFailure: (@Sendable (InputSourceID) -> Void)? {
        get { lock.withLock { failureHandler } }
        set { lock.withLock { failureHandler = newValue } }
    }

    private let queue = DispatchQueue(label: "app.trinhchieu.node.uplink", qos: .userInitiated)
    private let copier = NodeInputSurfaceCopier()
    private weak var hub: InputFrameHub?
    private let lock = NSLock()
    private var failureHandler: (@Sendable (InputSourceID) -> Void)?
    private var keyFrameRequests: Set<InputSourceID> = []

    // Chỉ đọc ghi trên `queue`.
    private var streams: [InputSourceID: Stream] = [:]
    private var timer: (any DispatchSourceTimer)?
    private var lastPTS: UInt64 = 0

    private final class Stream {
        let item: NodeUplinkItem
        var encoder: NodeInputEncoder?
        var outbox: NodeInputOutbox?
        var lastTimestamp: CFTimeInterval = -1
        var lastSentAt: CFTimeInterval = 0

        init(item: NodeUplinkItem) {
            self.item = item
        }
    }

    init(hub: InputFrameHub) {
        self.hub = hub
    }

    func open(_ item: NodeUplinkItem) {
        queue.async { [self] in
            if let old = streams[item.id], old.item == item { return }
            let outbox = streams[item.id]?.outbox
            streams.removeValue(forKey: item.id)?.encoder?.invalidate()
            let stream = Stream(item: item)
            stream.outbox = outbox
            streams[item.id] = stream
            ensureTimer()
        }
    }

    func close(_ id: InputSourceID) {
        queue.async { [self] in
            if let stream = streams.removeValue(forKey: id) {
                stream.encoder?.invalidate()
                stream.outbox?.close()
            }
            if streams.isEmpty { stopTimer() }
        }
    }

    /// Kết nối vừa nhận `101`: bắt đầu nén, khung đầu là khung khoá (kèm cấu hình).
    func attach(_ id: InputSourceID, outbox: NodeInputOutbox) {
        requestKeyFrame(id)
        queue.async { [self] in
            guard let stream = streams[id] else {
                outbox.close()
                return
            }
            stream.outbox?.close()
            stream.outbox = outbox
            stream.lastTimestamp = -1
        }
    }

    /// Kết nối đóng: thôi nén (camera vẫn mở tới khi lõi bảo đóng).
    func detach(_ id: InputSourceID) {
        queue.async { [self] in
            guard let stream = streams[id] else { return }
            stream.outbox?.close()
            stream.outbox = nil
            stream.encoder?.invalidate()
            stream.encoder = nil
        }
    }

    func requestKeyFrame(_ id: InputSourceID) {
        lock.withLock { _ = keyFrameRequests.insert(id) }
    }

    func stopAll() {
        queue.async { [self] in
            for stream in streams.values {
                stream.encoder?.invalidate()
                stream.outbox?.close()
            }
            streams = [:]
            stopTimer()
        }
    }

    // MARK: - Nhịp (trên `queue`)

    private func ensureTimer() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: queue)
        let interval = 1.0 / Double(NodeUplinkBudget.frameRate)
        source.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(2))
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.resume()
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        let now = CACurrentMediaTime()
        for (id, stream) in streams {
            guard let outbox = stream.outbox, !outbox.isClosed else { continue }
            guard let frame = hub?.source(id)?.latestFrame(), frame.timestamp != stream.lastTimestamp else {
                heartbeatIfDue(stream, outbox: outbox, now: now)
                continue
            }
            guard let encoder = encoder(for: stream, outbox: outbox) else { continue }
            guard let pixelBuffer = nodeInputPixelBuffer(of: frame, copier: copier) else { continue }
            stream.lastTimestamp = frame.timestamp
            stream.lastSentAt = now
            let forceKey = lock.withLock { keyFrameRequests.remove(id) != nil }
            encoder.encode(pixelBuffer, pts: nextPTS(), forceKeyFrame: forceKey)
        }
    }

    private func heartbeatIfDue(_ stream: Stream, outbox: NodeInputOutbox, now: CFTimeInterval) {
        guard now - stream.lastSentAt >= NodeInputBudget.heartbeatInterval else { return }
        stream.lastSentAt = now
        outbox.push(.heartbeat(pts: nextPTS()))
    }

    private func encoder(for stream: Stream, outbox: NodeInputOutbox) -> NodeInputEncoder? {
        if let encoder = stream.encoder { return encoder }
        let item = stream.item
        let id = item.id
        let handler = lock.withLock { failureHandler }
        let made = NodeInputEncoder(
            width: item.width, height: item.height, bitRate: item.bitrate, frameRate: item.fps,
            onRecord: { record in _ = outbox.push(record) },
            onFailure: { _ in handler?(id) })
        guard let made else {
            handler?(id)
            return nil
        }
        stream.encoder = made
        requestKeyFrame(id)
        return made
    }

    /// Mili giây theo đồng hồ treo tường, tăng dần (bộ nén đòi `pts` tăng).
    private func nextPTS() -> UInt64 {
        let wall = UInt64(max(Date().timeIntervalSince1970 * 1000, 0))
        lastPTS = max(wall, lastPTS + 1)
        return lastPTS
    }
}

// MARK: - Kết nối

/// Một kết nối `POST /node/uplink/<id>` (TM.12, máy con): `NWConnection` TCP thường tới máy chủ, ghi đầu yêu cầu viết
/// tay, chờ đủ phần đầu trả lời (``NodeUplinkResponse``, lõi) có thời hạn 5 giây. `101`: báo ``onOpen`` kèm hàng chờ
/// gửi mới, rồi gửi bản ghi từ hàng đó tới khi đóng; đọc ngược lệnh `K` (xin khung khoá). Mã khác, lỗi mạng, đứt giữa
/// chừng: báo ``onEnd`` một lần (kèm `Retry-After` của `503`). Mọi việc ở hàng đợi riêng của kết nối.
final class NodeUplinkLink: @unchecked Sendable {
    static let connectTimeout: TimeInterval = 5

    let id: InputSourceID
    let generation: Int
    private let endpoint: NodeMasterEndpoint
    private let head: Data
    private let onKeyFrame: @Sendable () -> Void
    private let onOpen: @Sendable (NodeInputOutbox) -> Void
    private let onEnd: @Sendable (Int?, TimeInterval?) -> Void
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var connection: NWConnection?
    private var outbox: NodeInputOutbox?
    private var response = NodeUplinkResponse()
    private var opened = false
    private var ended = false
    private var sender: Task<Void, Never>?

    init(
        id: InputSourceID, generation: Int, endpoint: NodeMasterEndpoint, head: Data,
        onKeyFrame: @escaping @Sendable () -> Void,
        onOpen: @escaping @Sendable (NodeInputOutbox) -> Void,
        onEnd: @escaping @Sendable (Int?, TimeInterval?) -> Void
    ) {
        self.id = id
        self.endpoint = endpoint
        self.head = head
        self.onKeyFrame = onKeyFrame
        self.onOpen = onOpen
        self.onEnd = onEnd
        self.generation = generation
        queue = DispatchQueue(label: "app.trinhchieu.node.uplink.link", qos: .userInitiated)
    }

    func start() {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: endpoint.port)), endpoint.port > 0 else {
            finish(status: nil, retryAfter: nil)
            return
        }
        let connection = NWConnection(host: NWEndpoint.Host(endpoint.host), port: port, using: .tcp)
        lock.withLock { self.connection = connection }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.sendHead()
            case .failed, .cancelled:
                self?.finish(status: nil, retryAfter: nil)
            case .waiting:
                // Không có đường tới máy chủ: coi là lỗi mạng, lõi hẹn nối lại.
                self?.finish(status: nil, retryAfter: nil)
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.connectTimeout) { [weak self] in
            guard let self, !self.lock.withLock({ self.opened }) else { return }
            self.finish(status: nil, retryAfter: nil)
        }
    }

    func stop() {
        finish(status: nil, retryAfter: nil, report: false)
    }

    private func sendHead() {
        let connection = lock.withLock { self.connection }
        connection?.send(
            content: head,
            completion: .contentProcessed { [weak self] error in
                guard let self else { return }
                if error != nil {
                    self.finish(status: nil, retryAfter: nil)
                } else {
                    self.receive()
                }
            })
    }

    private func receive() {
        let connection = lock.withLock { self.connection }
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) {
            [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.handle(data)
            }
            if isComplete || error != nil {
                self.finish(status: nil, retryAfter: nil)
                return
            }
            if !self.lock.withLock({ self.ended }) {
                self.receive()
            }
        }
    }

    /// Byte từ máy chủ: phần đầu trả lời, rồi chỉ lệnh một byte.
    private func handle(_ data: Data) {
        let isOpen = lock.withLock { opened }
        if isOpen {
            if NodeUplinkCommands.wantsKeyFrame(data) { onKeyFrame() }
            return
        }
        let result = lock.withLock { response.feed(data) }
        switch result {
        case .needMore:
            return
        case .broken:
            finish(status: nil, retryAfter: nil)
        case .head(let status, let retryAfter, let rest):
            guard status == 101 else {
                finish(status: status, retryAfter: retryAfter)
                return
            }
            let outbox = NodeInputOutbox(
                clock: { CACurrentMediaTime() }, onKeyFrameRequest: { [onKeyFrame] in onKeyFrame() })
            let fresh: Bool = lock.withLock {
                guard !ended else { return false }
                opened = true
                self.outbox = outbox
                return true
            }
            guard fresh else {
                outbox.close()
                return
            }
            if NodeUplinkCommands.wantsKeyFrame(rest) { onKeyFrame() }
            startSending(outbox)
            onOpen(outbox)
        }
    }

    private func startSending(_ outbox: NodeInputOutbox) {
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            while let data = await outbox.next() {
                guard let self, await self.send(data) else { break }
            }
            self?.finish(status: nil, retryAfter: nil)
        }
        lock.withLock { sender = task }
    }

    private func send(_ data: Data) async -> Bool {
        guard let connection = lock.withLock({ self.connection }) else { return false }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            connection.send(
                content: data,
                completion: .contentProcessed { error in
                    continuation.resume(returning: error == nil)
                })
        }
    }

    private func finish(status: Int?, retryAfter: TimeInterval?, report: Bool = true) {
        let (first, connection, outbox, sender): (Bool, NWConnection?, NodeInputOutbox?, Task<Void, Never>?) =
            lock.withLock {
                guard !ended else { return (false, nil, nil, nil) }
                ended = true
                let current = (self.connection, self.outbox, self.sender)
                self.connection = nil
                self.outbox = nil
                self.sender = nil
                return (true, current.0, current.1, current.2)
            }
        guard first else { return }
        outbox?.close()
        sender?.cancel()
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        if report { onEnd(status, retryAfter) }
    }
}
