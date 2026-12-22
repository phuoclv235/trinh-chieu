import CoreModel
import CoreVideo
import Foundation
import Metal
import NodeSync
import QuartzCore
import RenderEngine
import os

/// Nhận Nguồn vào máy chủ chuyển tiếp (TM.9, máy con): ô Zoom, Sân khấu Zoom, camera, chụp cửa sổ. Mỗi nguồn vừa có
/// trong cảnh đang chiếu vừa có trong sự kiện `inputs` một luồng `GET /node/input/<id>` (``NodeInputLink``), giải nén
/// H.264 phần cứng thành texture Metal, đăng ký vào `InputFrameHub` của lõi dựng hình máy con bằng một
/// ``NodeInputFrameSource`` mang **đúng mã nguồn** của máy chủ: lõi dựng hình vẽ như nguồn tại chỗ (cắt, vùng nguồn,
/// bo góc, Sân khấu y như máy chủ). Chưa có khung thì mục bị bỏ qua (lớp dưới lộ ra, không tô đen); đứt luồng thì giữ
/// khung cuối, nối lại theo `NodeReconnectPolicy`. Mở, đóng theo ``NodeInputSubscriptions`` (lõi: đóng trễ 5 giây).
@MainActor final class NodeInputReceiver {
    let hub = InputFrameHub()
    /// Tập nguồn đang có hình đổi (cho `NodeClientEvent.inputsReceiving`).
    var onReceivingChange: ((Set<InputSourceID>) -> Void)?
    /// Một luồng nguồn vừa đứng (TM.14, `NodeClientEvent.streamStalled`).
    var onStreamStalled: (() -> Void)?
    /// Đồng hồ trình của phiên (TM.16, `NodeClient.playoutClock`); `nil` khi chưa có phiên.
    var playoutClock: (() -> NodePlayoutClock?)?

    private var subscriptions = NodeInputSubscriptions()
    private var inputs = NodeInputs.none
    private var wanted: Set<InputSourceID> = []
    private var links: [InputSourceID: NodeInputLink] = [:]
    private var sources: [InputSourceID: NodeInputFrameSource] = [:]
    private var endpoint: NodeMasterEndpoint?
    private var token: String?
    private var receiving: Set<InputSourceID> = []
    /// Mã đầu của camera chính máy này (TM.12, `camera-node-<máy này>-`): có tại chỗ nên không mở đường TM.9.
    private var ownPrefix: String?
    /// Lần cập nhật trước có độ trễ phát: lần về 0 vẫn phải báo các luồng.
    private var hadPlayoutDelay = false
    private let http = NodeHTTP()
    private let device = MTLCreateSystemDefaultDevice()
    private let logger = Logger(.node, "InputReceiver")

    /// Máy chủ và mã thiết bị hiện tại. Đổi (máy chủ khác, mất mã) thì đóng hết luồng.
    func setMaster(_ next: NodeMasterEndpoint?, token nextToken: String?) {
        guard next != endpoint || nextToken != token else { return }
        endpoint = next
        token = nextToken
        closeAll()
        refresh()
    }

    /// Sự kiện `inputs` mới (rỗng khi bị thu hồi, máy chủ mở lại).
    func setInputs(_ next: NodeInputs) {
        inputs = next
        for item in next.items {
            hub.setAdjust(item.adjust, for: item.id)
        }
        refresh()
    }

    /// Nguồn các cảnh đang chiếu dùng (`NodeSceneGate.sceneInputs`).
    func setWanted(_ next: Set<InputSourceID>) {
        guard next != wanted else {
            return
        }
        wanted = next
        refresh()
    }

    /// Máy này (TM.12): camera của chính nó vẽ thẳng khung tại chỗ, không xin máy chủ chuyển tiếp lại.
    func setOwnCameraPrefix(_ prefix: String?) {
        guard prefix != ownPrefix else { return }
        ownPrefix = prefix
        refresh()
    }

    /// Độ trễ phát (TM.16): đưa đồng hồ và độ trễ đang trượt cho các luồng. Mạng nội bộ thì không làm gì.
    func refreshPlayout() {
        guard let clock = playoutClock?(), clock.delay > 0 || hadPlayoutDelay else { return }
        hadPlayoutDelay = clock.delay > 0
        for (id, link) in links {
            link.playout.update(clock: clock, offsetMs: offsetMs(id))
        }
    }

    /// `NodeClientEffect.playoutFlushed`: bỏ khung đang chờ, giữ khung đang hiện.
    func flushPlayout() {
        for link in links.values {
            link.playout.flush()
        }
    }

    private func offsetMs(_ id: InputSourceID) -> Int {
        inputs.items.first { $0.id == id }?.offsetMs ?? 0
    }

    /// Nhịp 1 giây: đóng trễ, cập nhật tập nguồn đang có hình.
    func tick() {
        refresh()
    }

    /// Chiều cao của nguồn thấp nhất đang có hình (TM.18, cho báo cáo của phòng phụ); `nil` khi không có nguồn nào.
    var lowestReceivingHeight: Int? {
        inputs.items.filter { receiving.contains($0.id) }.map(\.height).min()
    }

    /// Đóng mọi luồng (rời máy chủ, thoát). Khung cuối bị gỡ khỏi lõi dựng hình.
    func closeAll() {
        for id in subscriptions.closeAll() {
            close(id)
        }
        noteReceiving()
    }

    func shutdown() {
        closeAll()
        http.invalidate()
    }

    private func refresh() {
        var available = endpoint != nil && token != nil ? inputs.ids : []
        if let ownPrefix {
            available = available.filter { !$0.rawValue.hasPrefix(ownPrefix) }
        }
        // Có độ trễ phát thì nguồn máy chủ vừa thôi chuyển tiếp còn mở thêm chừng đó để trình nốt khung đã nhận.
        let changes = subscriptions.update(
            wanted: wanted, available: available, now: NodeSession.now.uptime, delay: playoutClock?()?.delay ?? 0)
        for id in changes.close {
            close(id)
        }
        for id in changes.open {
            open(id)
        }
        for id in changes.retry {
            links[id]?.retryNow()
        }
        noteReceiving()
    }

    private func open(_ id: InputSourceID) {
        guard let endpoint, let token, let device, links[id] == nil else { return }
        let source = sources[id] ?? NodeInputFrameSource(id: id)
        sources[id] = source
        guard let decoder = NodeInputDecoder(device: device, source: source) else {
            logger.warning("Không tạo được bộ giải nén cho nguồn \(id.rawValue, privacy: .public)")
            return
        }
        hub.register(source)
        let playout = NodeInputPlayout(
            id: id, decoder: decoder,
            clock: playoutClock?() ?? NodePlayoutClock(playout: .immediate, clock: ClockEstimator()),
            offsetMs: offsetMs(id))
        let link = NodeInputLink(
            id: id, endpoint: endpoint, token: token, http: http, playout: playout, logger: logger,
            onStall: { [weak self] in
                Task { @MainActor in self?.onStreamStalled?() }
            })
        links[id] = link
        link.start()
        logger.info("Mở luồng nguồn \(id.rawValue, privacy: .public)")
    }

    private func close(_ id: InputSourceID) {
        links.removeValue(forKey: id)?.stop()
        // Cảnh không còn dùng nguồn (hay máy chủ thôi chuyển tiếp): gỡ khung cuối để lần sau không lộ hình cũ.
        // Chỉ gỡ nguồn của chính bộ nhận (camera tại chỗ cùng mã, TM.12, không bị gỡ nhầm).
        if let source = sources.removeValue(forKey: id), hub.source(id) === source {
            hub.remove(id)
        }
        logger.info("Đóng luồng nguồn \(id.rawValue, privacy: .public)")
    }

    private func noteReceiving() {
        let now = NodeSession.now.uptime
        var current = Set(sources.filter { $0.value.hasRecentFrame(now: now) }.keys)
        // Camera của chính máy này đang có khung tại chỗ (TM.12) cũng là "đang có hình".
        if let ownPrefix {
            for id in wanted where id.rawValue.hasPrefix(ownPrefix) && hub.source(id)?.latestFrame() != nil {
                current.insert(id)
            }
        }
        guard current != receiving else { return }
        receiving = current
        onReceivingChange?(current)
    }
}

/// Một luồng `GET /node/input/<id>` (TM.9): tác vụ nền đọc khúc byte, tách bản ghi (``NodeInputRecordParser``, lõi),
/// đưa cho ``NodeInputPlayout`` giải nén (ngay, hay sát mốc khi có độ trễ phát, TM.16). Im quá 10 giây (thời hạn của
/// yêu cầu), luồng hỏng (bản ghi sai, giải nén lỗi 3 khung liền), đứt mạng: đóng rồi nối lại theo
/// `NodeReconnectPolicy`. `404` (máy chủ thôi chuyển tiếp): chờ sự kiện `inputs` mới, thử lại chậm. `503`: chờ
/// `Retry-After`. Không chạm luồng chính.
final class NodeInputLink: @unchecked Sendable {
    /// Trần byte đã nhận chưa xử lý (một khung khoá 720p dưới 1 MB).
    static let maxPending = 8 * 1024 * 1024
    /// `404` thì thử lại sau chừng này giây (sự kiện `inputs` thường đóng luồng trước).
    static let notRelayedRetry: TimeInterval = 5
    /// Mở lại đường để xin khung khoá (TM.16) thì nối lại sau chừng này giây.
    static let keyFrameRetry: TimeInterval = 0.2

    let id: InputSourceID
    private let endpoint: NodeMasterEndpoint
    private let token: String
    private let http: NodeHTTP
    let playout: NodeInputPlayout
    private let logger: Logger
    private let onStall: @Sendable () -> Void
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    /// Đang chờ trước lượt nối sau.
    private var nap: Task<Void, Never>?

    init(
        id: InputSourceID, endpoint: NodeMasterEndpoint, token: String, http: NodeHTTP, playout: NodeInputPlayout,
        logger: Logger, onStall: @escaping @Sendable () -> Void = {}
    ) {
        self.id = id
        self.endpoint = endpoint
        self.token = token
        self.http = http
        self.playout = playout
        self.logger = logger
        self.onStall = onStall
    }

    func start() {
        let running = Task.detached(priority: .userInitiated) { [self] in await run() }
        lock.withLock { task = running }
    }

    func stop() {
        let running = lock.withLock { task }
        running?.cancel()
        playout.stop()
    }

    /// Nguồn vừa có lại: thôi chờ, nối ngay (đang có luồng thì không làm gì).
    func retryNow() {
        let waiting = lock.withLock { nap }
        waiting?.cancel()
    }

    private func run() async {
        var policy = NodeReconnectPolicy()
        while !Task.isCancelled {
            let wait = await session(&policy)
            guard !Task.isCancelled else { return }
            playout.streamClosed()
            await pause(max(min(wait, 120), 0.1))
        }
    }

    private func pause(_ seconds: TimeInterval) async {
        let waiting = Task<Void, Never> {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
        lock.withLock { nap = waiting }
        await withTaskCancellationHandler {
            await waiting.value
        } onCancel: {
            waiting.cancel()
        }
        lock.withLock { nap = nil }
    }

    /// Một lượt nối. Trả số giây chờ trước lượt sau.
    private func session(_ policy: inout NodeReconnectPolicy) async -> TimeInterval {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard let encoded = id.rawValue.addingPercentEncoding(withAllowedCharacters: allowed),
            let request = NodeHTTP.urlRequest(
                endpoint: endpoint, method: "GET", path: "/node/input/" + encoded,
                headers: ["Authorization": "Bearer " + token], body: "",
                timeout: NodeInputStreamHealth.silenceLimit)
        else {
            return NodeReconnectPolicy.steadyDelay
        }
        let exchange = http.open(request, maxPending: Self.maxPending)
        guard let response = await exchange.head() else {
            exchange.cancel()
            return policy.nextDelay()
        }
        switch response.statusCode {
        case 200:
            break
        case 404:
            exchange.cancel()
            return Self.notRelayedRetry
        case 503:
            exchange.cancel()
            let header = NodeHTTP.headers(of: response)["retry-after"].flatMap { TimeInterval($0) }
            return header ?? TimeInterval(NodeInputFanout.busyRetryAfter)
        default:
            exchange.cancel()
            return policy.nextDelay()
        }
        policy.reset()
        var parser = NodeInputRecordParser()
        var wantsKeyFrame = false
        var stalls = NodeStreamStallDetector()
        do {
            for try await chunk in exchange.body {
                exchange.consumed(chunk.count)
                let receivedAt = NodeSession.now.uptime
                let records = parser.feed(chunk)
                if parser.isBroken {
                    logger.warning("Luồng nguồn \(self.id.rawValue, privacy: .public) hỏng (bản ghi sai); nối lại")
                    break
                }
                var broken = false
                for record in records {
                    let stalled = stalls.received(pts: record.pts, now: receivedAt)
                    let outcome = playout.receive(record)
                    // Cùng một lần đứng có thể thấy ở cả hai chỗ: chỉ báo một lần.
                    if stalled || outcome.stalled { onStall() }
                    if outcome.isBroken {
                        broken = true
                        break
                    }
                    if outcome.needsKeyFrame {
                        wantsKeyFrame = true
                        break
                    }
                }
                if broken {
                    logger.warning("Giải nén nguồn \(self.id.rawValue, privacy: .public) lỗi 3 khung liền; nối lại")
                    break
                }
                if wantsKeyFrame {
                    logger.info("Nguồn \(self.id.rawValue, privacy: .public) bỏ khung chờ; mở lại để xin khung khoá")
                    break
                }
            }
        } catch {
            // Đứt mạng, hết thời hạn im lặng, quá trần byte: nối lại.
        }
        exchange.cancel()
        return wantsKeyFrame ? Self.keyFrameRetry : policy.nextDelay()
    }
}
