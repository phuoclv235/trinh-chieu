import CoreModel
import Foundation
import LocalWeb

/// Phát cảnh tới các máy con và giữ bảng tình trạng phía máy chủ (giai đoạn 2b, mục 3, 4.1, 4.2). Không đụng mạng.
///
/// Mỗi máy con một `SSEFanout` riêng (tối đa `maxNodes`), tạo lúc nó nối lần đầu và giữ tới khi gỡ, để nối lại bằng
/// `Last-Event-ID` nhận tiếp không lặp không sót. Không bao giờ chờ máy con: phát là ghi vào hàng đợi có trần của
/// `SSEFanout`; máy con chậm bị bỏ hàng và nhận một `resync`, máy con khác không bị ảnh hưởng. Không ném lỗi.
public actor NodeHub {
    /// Số máy con có luồng tối đa (bằng số máy con đã ghép tối đa).
    public static let maxNodes = 8
    /// Số kết nối cùng lúc của một máy con: kết nối cũ chưa kịp đóng khi máy con nối lại. Thừa thì đóng cái cũ nhất.
    public static let maxConnectionsPerNode = 2
    /// Số kênh riêng (vai gốc + Cảnh đầu ra riêng, TM.8) tối đa trên cả hệ thống, ngoài ba kênh chung: máy chủ không
    /// phải dựng cảnh quá nhiều lần.
    public static let maxPrivateChannels = 4
    /// Số bộ đếm `revision` của kênh riêng giữ lại (kể cả kênh đã thôi dùng, để gán lại không lùi số).
    static let maxRevisionCounters = 32

    /// Một luồng `/node/events` đang mở.
    public struct Subscription: Sendable, Hashable {
        public var nodeID: NodeID
        public var listener: Int
    }

    public let masterID: UUID
    public let masterName: String
    public let epoch: UUID
    private let limits: SSEFanout.Limits
    private let clock: @Sendable () -> Date
    private var fanouts: [NodeID: SSEFanout] = [:]
    /// Người nghe của từng máy con, cũ trước.
    private var listeners: [NodeID: [Int]] = [:]
    private var assignments: [NodeID: NodeAssignment] = [:]
    /// Cảnh đã phát lần trước theo Đầu ra đích (kênh chung), và giờ phát.
    private var published: [OutputTarget: (scene: RenderScene, sentAt: Date)] = [:]
    /// Máy con báo hiểu kênh riêng (tiêu đề ``NodeChannel/header`` lúc mở luồng, TM.8). Máy khác chỉ nhận kênh chung.
    private var channelAware: Set<NodeID> = []
    /// Cảnh đã phát lần trước theo kênh riêng (TM.8), `revision` là số của kênh.
    private var lookPublished: [NodeChannel: (scene: RenderScene, sentAt: Date)] = [:]
    /// `revision` đã cấp theo kênh riêng; kênh mới bắt đầu sau số lớn nhất từng cấp nên không bao giờ lùi.
    private var lookRevisions: [NodeChannel: UInt64] = [:]
    private var lookRevisionFloor: UInt64 = 0
    /// Vùng phụ đề của Cảnh riêng theo mã Cảnh (kênh riêng của Đầu ra chính); thiếu là không có vùng phụ đề.
    private var lookCaptionPlacements: [UUID: NodeCaptions.Placement] = [:]
    /// Gói phụ đề đã phát lần trước theo kênh riêng (bỏ gói trùng).
    private var lookCaptionsSent: [NodeChannel: String] = [:]
    /// Tên các Cảnh đầu ra riêng (TM.8 PR 2), gắn vào `assign` gửi máy con hiểu kênh riêng.
    private var lookNames: [UUID: String] = [:]
    private var reports: [NodeID: NodeReport] = [:]
    private var lastHeard: [NodeID: Date] = [:]
    /// Danh sách cần có hiện tại (TM.3), bản JSON dựng sẵn và bảng tra theo mã.
    private var manifest: MediaManifest?
    private var manifestLine: String?
    private var manifestItems: [MediaID: MediaManifestItem] = [:]
    /// Tuỳ chọn mặc định chung (TM.7); `nil` khi máy chủ chưa đặt (không gửi `config`).
    private var options: NodeOptions?
    /// Màn đang hiện Ảnh thử theo máy con (TM.7).
    private var testPatterns: [NodeID: NodeTestPattern] = [:]
    /// Phụ đề lớp hiệu ứng của Đầu ra chính, gói mới nhất (TM.10); `nil` khi máy chủ chưa từng đặt (không gửi
    /// `captions`, lời chào giữ như cũ).
    private var captions: NodeCaptions?
    private var captionsLine: String?
    /// Nguồn vào máy chủ đang chuyển tiếp (TM.9), bản mới nhất; `nil` khi máy chủ chưa từng đặt (không gửi `inputs`,
    /// lời chào giữ như cũ).
    private var inputs: NodeInputs?
    /// Camera máy con máy chủ đang cần, theo máy con (TM.12), bản mới nhất; máy con chưa từng được đặt thì không có
    /// (không gửi `uplinks`, lời chào giữ như cũ).
    private var uplinks: [NodeID: NodeUplinks] = [:]
    private var uplinksLines: [NodeID: String] = [:]
    /// Lớp Âm thanh của máy chủ (TM.13), bản mới nhất; `nil` khi máy chủ chưa từng đặt (không gửi `audio`, lời chào giữ
    /// như cũ).
    private var audio: NodeAudio?
    private var audioLine: String?
    /// Tuỳ chọn riêng theo máy con (TM.15); máy không có thì theo `options` chung.
    private var nodeOptions: [NodeID: NodeOptions] = [:]
    /// Tiếng chương trình (TM.15), bản mới nhất; `nil` khi máy chủ chưa từng đặt (không gửi, lời chào giữ như cũ).
    private var programAudio: NodeProgramAudio?
    private var programAudioLine: String?
    /// Từ lúc nào máy con đáng lẽ có tiếng chương trình mà báo cáo nói không phát (TM.15).
    private var programAudioMissing: [NodeID: Date] = [:]
    /// Đường nối của các máy con từng ở đường xa (TM.14; máy chưa từng thì không có mục, tin gửi nó giữ như cũ) và hạng
    /// đường của chúng.
    private var links: [NodeID: NodeLink] = [:]
    private var linkGrades: [NodeID: NodeLinkGradeTracker] = [:]

    /// Độ trễ phát tầng ứng dụng đặt cho từng máy con (TM.16) và bản đã gửi; máy con chưa từng phải trễ thì không có bản đã
    /// gửi (không gửi `playout`, tin gửi nó giữ như cũ).
    private var playouts: [NodeID: NodePlayout] = [:]
    private var sentPlayouts: [NodeID: NodePlayout] = [:]
    /// Các `revision` phát gần đây theo Đầu ra đích, cũ trước (TM.16): máy con có độ trễ phát chưa vẽ cảnh vừa phát thì
    /// chưa phải là chậm.
    private var recentRevisions: [OutputTarget: [(revision: UInt64, sentAt: Date)]] = [:]

    /// Nhiệm kỳ của máy chủ này (TM.11), không đổi trong một lần chạy; 0 khi chưa từng có cặp dự phòng.
    public nonisolated let term: Int
    /// Từ lúc nào máy này cầm nhiệm kỳ đó (`GET /node/term`).
    public nonisolated let termSince: Date?
    /// Máy dự phòng (TM.11), tối đa một; `nil` thì mọi thứ dưới đây chỉ được giữ, không gửi ai.
    public private(set) var standbyNode: NodeID?
    private var standbyState: StandbyStateEnvelope?
    private var standbyNotice: StandbyNotice?
    private var standbyLibrary: StandbyLibraryBundle?
    private var standbySettings: Data?
    private var standbyRegistry: Data?
    private var standbyAck: StandbyAck?
    /// Lúc máy dự phòng báo giữ ảnh chụp `seq` lần đầu, để tính độ trễ trạng thái.
    private var standbyAckMark: StandbyAckMark?
    private var handover: StandbyHandover?
    private var handoverAccepted = false
    /// Yêu cầu giao quyền máy dự phòng gửi lên, chờ người trực.
    private var requestDesk = StandbyRequestDesk()
    private var highestNodeTerm = 0

    /// `clock` chỉ dùng cho nhịp giữ kết nối của `SSEFanout`; giờ trong tin lấy từ tham số `now` của từng lời gọi.
    public init(
        masterID: UUID,
        masterName: String,
        epoch: UUID,
        limits: SSEFanout.Limits = SSEFanout.Limits(maxSubscribers: NodeHub.maxConnectionsPerNode),
        term: Int = 0,
        termSince: Date? = nil,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.term = StandbyTerm.isValid(term) ? term : 0
        self.termSince = termSince
        self.masterID = masterID
        self.masterName = masterName
        self.epoch = epoch
        // Bộ đệm nối lại phải đủ chứa lời chào trọn: hello, assign, config, playout, audio, programAudio, testPattern, ba
        // cảnh, captions, inputs, uplinks, manifest; thêm standby, standbyState, handover của máy dự phòng (TM.11).
        self.limits = SSEFanout.Limits(
            maxSubscribers: limits.maxSubscribers, maxQueue: limits.maxQueue, replay: max(limits.replay, 17),
            keepAlive: limits.keepAlive
        )
        self.clock = clock
    }

    // MARK: - Máy con

    /// Báo cho hub một máy con đã ghép (lúc mở ứng dụng) để nó có dòng trong `statuses` dù chưa nối. Không phát gì.
    public func register(nodeID: NodeID, assignment: NodeAssignment) {
        guard assignments[nodeID] != nil || assignments.count < Self.maxNodes else {
            return
        }
        assignments[nodeID] = admitted(assignment, for: nodeID)
    }

    /// Nối luồng của một máy con. Nối mới (hoặc `Last-Event-ID` không dùng được) thì luồng bắt đầu bằng `hello`,
    /// `assign` rồi cảnh hiện tại của các Đầu ra đích được gán. Nối lại cùng `epoch` (`resumeEpoch`) với số còn trong
    /// bộ đệm thì nhận tiếp từ sau số đó. `nil` khi đã đủ `maxNodes` máy con (HTTP 503).
    public func subscribe(
        nodeID: NodeID,
        assignment: NodeAssignment,
        lastEventID: Int?,
        resumeEpoch: UUID?,
        acceptsLooks: Bool = false,
        now: Date
    ) async -> Subscription? {
        guard let fanout = fanout(for: nodeID) else {
            return nil
        }
        let assignment = admitted(assignment, for: nodeID)
        assignments[nodeID] = assignment
        if acceptsLooks {
            channelAware.insert(nodeID)
        } else {
            channelAware.remove(nodeID)
        }
        lastHeard[nodeID] = now
        // Kết nối cũ chưa đóng: đóng cái cũ nhất để chỗ cho kết nối mới.
        var current = listeners[nodeID] ?? []
        while current.count >= limits.maxSubscribers, let oldest = current.first {
            current.removeFirst()
            await fanout.unsubscribe(oldest)
        }
        listeners[nodeID] = current
        let latest = await fanout.latestSequence
        let oldest = max(latest - limits.replay + 1, 1)
        let canResume: Bool
        if let lastEventID, resumeEpoch == epoch, latest > 0 {
            canResume = lastEventID >= oldest - 1 && lastEventID <= latest
        } else {
            canResume = false
        }
        let start: Int
        if canResume, let lastEventID {
            start = lastEventID
        } else {
            start = latest
            await publishGreeting(to: fanout, nodeID: nodeID, assignment: assignment, now: now)
        }
        guard case .subscribed(let id) = await fanout.subscribe(lastEventID: start) else {
            return nil
        }
        listeners[nodeID, default: []].append(id)
        return Subscription(nodeID: nodeID, listener: id)
    }

    /// Kết nối đóng. Gọi nhiều lần không sao.
    public func unsubscribe(_ subscription: Subscription) async {
        listeners[subscription.nodeID]?.removeAll { $0 == subscription.listener }
        await fanouts[subscription.nodeID]?.unsubscribe(subscription.listener)
    }

    /// Luồng sự kiện cho tầng mạng; dừng đọc thì huỷ đăng ký.
    public func messages(_ subscription: Subscription) -> AsyncStream<SSEMessage> {
        guard let fanout = fanouts[subscription.nodeID] else {
            return AsyncStream { $0.finish() }
        }
        return fanout.messages(subscription.listener)
    }

    /// Lấy hết sự kiện đang chờ của một luồng mà không đợi (cho `node-replay` ở TM.4 và test).
    public func takePending(_ subscription: Subscription) async -> [SSEMessage] {
        await fanouts[subscription.nodeID]?.takePending(subscription.listener) ?? []
    }

    /// Gửi dòng giữ kết nối; tầng mạng gọi định kỳ.
    public func sendKeepAlives() async {
        for fanout in fanouts.values {
            await fanout.sendKeepAlives()
        }
    }

    // MARK: - Cảnh

    /// Cảnh mới từ `AppSceneSink`. Với mỗi Đầu ra đích có cảnh khác lần phát trước, gửi `scene` cho các máy con được
    /// gán đích đó. Không chờ máy con nào. `applyAt` ("Đổi đồng khung", TM.7b): mốc máy con áp cảnh, gửi kèm `scene`;
    /// không lưu lại (`GET /node/scene`, lời chào lúc nối mới không mang mốc).
    public func publish(_ publication: ScenePublication, now: Date, applyAt: Date? = nil) async {
        for target in OutputTarget.allCases {
            let scene = Self.scene(of: publication, target)
            if let previous = published[target], previous.scene == scene {
                continue
            }
            published[target] = (scene, now)
            noteRevision(scene.revision, of: target, now: now)
            let envelope = NodeSceneEnvelope(
                epoch: epoch, target: target, scene: scene, sentAt: now, applyAt: applyAt)
            guard let data = NodeCoding.encodeLine(envelope) else {
                continue
            }
            let channel = NodeChannel.shared(target)
            for (nodeID, fanout) in fanouts where channels(of: nodeID).contains(channel) {
                await fanout.publish(event: NodeEventName.scene, data: data)
            }
        }
    }

    /// Cảnh của các kênh riêng (TM.8), dựng ở máy chủ bằng ``NodeLookScenes``. Chỉ nhận kênh riêng đang được gán
    /// (``privateChannels``); kênh có cảnh khác lần phát trước (không tính `revision`) thì tăng `revision` của riêng
    /// kênh đó và gửi `scene` (có khoá `look`) cho các máy con hiểu kênh riêng được gán kênh đó. Kênh không có trong
    /// `scenes` giữ cảnh cũ. Không chờ máy con nào. `applyAt` như ``publish(_:now:applyAt:)``.
    public func publish(lookScenes scenes: [NodeChannel: RenderScene], now: Date, applyAt: Date? = nil) async {
        let inUse = privateChannels
        for channel in scenes.keys.sorted() where channel.isPrivate && inUse.contains(channel) {
            guard var scene = scenes[channel] else {
                continue
            }
            if let previous = lookPublished[channel], Self.sameContent(previous.scene, scene) {
                continue
            }
            scene.revision = nextLookRevision(channel)
            lookPublished[channel] = (scene, now)
            var envelope = NodeSceneEnvelope(epoch: epoch, channel: channel, scene: scene, sentAt: now)
            envelope.applyAt = applyAt
            guard let data = NodeCoding.encodeLine(envelope) else {
                continue
            }
            for (nodeID, fanout) in fanouts where channels(of: nodeID).contains(channel) {
                await fanout.publish(event: NodeEventName.scene, data: data)
            }
        }
    }

    /// Kênh riêng đang được gán ở ít nhất một máy con (đã ghép, kể cả chưa nối): tầng ứng dụng dựng cảnh cho các kênh
    /// này (``NodeLookScenes``). Tối đa ``maxPrivateChannels``.
    public var privateChannels: Set<NodeChannel> {
        var result = Set<NodeChannel>()
        for assignment in assignments.values {
            result.formUnion(assignment.privateChannels)
        }
        return result
    }

    /// Cảnh đã phát gần nhất của một kênh (chung hay riêng).
    public func publishedScene(for channel: NodeChannel) -> RenderScene? {
        channel.isPrivate ? lookPublished[channel]?.scene : published[channel.target]?.scene
    }

    /// Cảnh hiện tại của các kênh máy con nhận (thân của `GET /node/scene`): kênh chung theo thứ tự Đầu ra đích, rồi
    /// kênh riêng. `acceptsLooks` (tiêu đề ``NodeChannel/header`` của yêu cầu) `nil` thì theo lần mở luồng gần nhất.
    public func currentScenes(for nodeID: NodeID, acceptsLooks: Bool? = nil) -> [NodeSceneEnvelope] {
        let wanted = channels(of: nodeID, acceptsLooks: acceptsLooks)
        return wanted.sorted().compactMap { channel in
            guard let entry = entry(for: channel) else {
                return nil
            }
            return NodeSceneEnvelope(epoch: epoch, channel: channel, scene: entry.scene, sentAt: entry.sentAt)
        }
    }

    /// Bản vai `assignment` có vượt trần kênh riêng (``maxPrivateChannels``) trên cả hệ thống không, khi thay vai hiện
    /// tại của máy con `nodeID`. Giao diện hỏi trước để báo "Tối đa 4 Cảnh riêng".
    public func admits(_ assignment: NodeAssignment, for nodeID: NodeID) -> Bool {
        var used = Set<NodeChannel>()
        for (other, value) in assignments where other != nodeID {
            used.formUnion(value.privateChannels)
        }
        used.formUnion(assignment.privateChannels)
        return used.count <= Self.maxPrivateChannels
    }

    /// Vai của máy con đổi (Cài đặt › Máy con): gửi `assign` và cảnh hiện tại của các kênh mới được gán. Vượt trần kênh
    /// riêng thì không đổi gì và trả ``NodeAssignmentChange/tooManyPrivateChannels(limit:)``.
    @discardableResult
    public func assignmentChanged(nodeID: NodeID, assignment: NodeAssignment, now: Date) async -> NodeAssignmentChange {
        let before = channels(of: nodeID)
        guard assignments[nodeID] != nil || assignments.count < Self.maxNodes else {
            return .unknownNode
        }
        guard admits(assignment, for: nodeID) else {
            return .tooManyPrivateChannels(limit: Self.maxPrivateChannels)
        }
        assignments[nodeID] = assignment
        forgetUnusedLooks()
        guard let fanout = fanouts[nodeID] else {
            return .applied
        }
        await refreshCompanions(nodeID)
        if let data = assignLine(assignment, for: nodeID) {
            await fanout.publish(event: NodeEventName.assign, data: data)
        }
        let after = channels(of: nodeID)
        for channel in after.sorted() where !before.contains(channel) {
            await publishCurrentScene(channel, to: fanout)
        }
        // Vừa được gán (kênh của) Đầu ra chính: nhận phụ đề hiện tại sau cảnh. Mất vai thì máy con tự bỏ lớp phủ.
        for channel in after.sorted() where channel.target == .program && !before.contains(channel) {
            await publishCurrentCaptions(channel, to: fanout)
        }
        return .applied
    }

    /// Tên các Cảnh đầu ra (mã Cảnh → tên) để cửa sổ máy con hiện "Cảnh: …" (TM.8 PR 2). Tầng ứng dụng gọi khi thư viện
    /// Cảnh đổi; tên của một Cảnh riêng đang dùng đổi thì máy con hiểu kênh riêng có Cảnh đó nhận lại `assign` kèm tên.
    /// Không đổi kênh, không gửi cảnh.
    public func setLookNames(_ names: [UUID: String]) async {
        guard names != lookNames else {
            return
        }
        let before = lookNames
        lookNames = names
        for (nodeID, fanout) in fanouts.sorted(by: { $0.key < $1.key }) {
            guard channelAware.contains(nodeID), let assignment = assignments[nodeID] else {
                continue
            }
            let used = Set(assignment.looks.values)
            guard used.contains(where: { before[$0] != names[$0] }), let data = assignLine(assignment, for: nodeID)
            else {
                continue
            }
            await refreshCompanions(nodeID)
            await fanout.publish(event: NodeEventName.assign, data: data)
        }
    }

    /// Máy con bị gỡ: mọi luồng của nó nhận `revoked` rồi đóng; hub quên máy con này.
    public func revoke(_ nodeID: NodeID) async {
        _ = await revoke(nodeID, drain: false)
    }

    /// Như `revoke`, nhưng lấy luôn hàng đợi còn lại của từng luồng (kết thúc bằng `revoked`) cho `NodeSimulation`
    /// và test: sau lệnh này hub đã quên máy con nên `takePending` không còn tra được. Tầng mạng thật đọc qua
    /// `messages(_:)` nên không dùng hàm này (lấy đi là luồng thật mất sự kiện `revoked`).
    public func revokeAndDrain(_ nodeID: NodeID) async -> [Subscription: [SSEMessage]] {
        await revoke(nodeID, drain: true)
    }

    private func revoke(_ nodeID: NodeID, drain: Bool) async -> [Subscription: [SSEMessage]] {
        var drained: [Subscription: [SSEMessage]] = [:]
        if let fanout = fanouts[nodeID] {
            let data = NodeCoding.encodeLine(["reason": "revoked"]) ?? "{}"
            for listener in listeners[nodeID] ?? [] {
                if drain {
                    // Sự kiện còn chờ đi trước `revoked`, như tầng mạng thật đọc.
                    let before = await fanout.takePending(listener)
                    await fanout.sendFinal(event: NodeEventName.revoked, data: data, to: listener)
                    let final = await fanout.takePending(listener)
                    drained[Subscription(nodeID: nodeID, listener: listener)] = before + final
                } else {
                    await fanout.sendFinal(event: NodeEventName.revoked, data: data, to: listener)
                }
            }
        }
        fanouts[nodeID] = nil
        listeners[nodeID] = nil
        assignments[nodeID] = nil
        reports[nodeID] = nil
        lastHeard[nodeID] = nil
        testPatterns[nodeID] = nil
        uplinks[nodeID] = nil
        uplinksLines[nodeID] = nil
        nodeOptions[nodeID] = nil
        playouts[nodeID] = nil
        sentPlayouts[nodeID] = nil
        programAudioMissing[nodeID] = nil
        links[nodeID] = nil
        linkGrades[nodeID] = nil
        if standbyNode == nodeID {
            standbyNode = nil
            forgetStandbyProgress()
        }
        channelAware.remove(nodeID)
        forgetUnusedLooks()
        return drained
    }

    /// Máy chủ thoát có chủ ý: mọi luồng nhận `bye` rồi đóng.
    ///
    /// `keepsPicture` (TM.11, chuyển quyền hay dựng lại máy chủ giữa buổi): máy con đặt "Về đen" không nhận `bye` mà nhận
    /// `config` giữ hình làm sự kiện cuối rồi đóng luồng, nên nó coi như rớt kết nối: giữ hình cuối và nối lại.
    public func shutdown(keepsPicture: Bool = false) async {
        let bye = NodeCoding.encodeLine(["reason": "shutdown"]) ?? "{}"
        for (nodeID, fanout) in fanouts {
            var event = NodeEventName.bye
            var data = bye
            if keepsPicture, var options = currentOptions(for: nodeID), options.onMasterExit == .black {
                options.onMasterExit = .hold
                if let hold = NodeCoding.encodeLine(options) {
                    event = NodeEventName.config
                    data = hold
                }
            }
            for listener in listeners[nodeID] ?? [] {
                await fanout.sendFinal(event: event, data: data, to: listener)
            }
        }
        listeners = [:]
    }

    // MARK: - Tuỳ chọn, Ảnh thử, vị trí video (TM.7)

    /// Tuỳ chọn ("Tiếng trên máy con", "Khi máy chủ thoát"). `nodeID` `nil` là mặc định chung; có `nodeID` (TM.15) là bản
    /// riêng trọn vẹn của máy con đó (`options` `nil` thì bỏ bản riêng, về mặc định chung). Máy con nào có bản đang dùng
    /// đổi thì chỉ máy đó nhận `config`; máy nối mới nhận trong lời chào.
    public func setOptions(_ options: NodeOptions?, for nodeID: NodeID? = nil) async {
        let before = fanouts.keys.map { ($0, currentOptions(for: $0)) }
        if let nodeID {
            let known = assignments[nodeID] != nil || fanouts[nodeID] != nil || nodeOptions[nodeID] != nil
            guard known || nodeOptions.count < Self.maxNodes else {
                return
            }
            nodeOptions[nodeID] = options
        } else if let options {
            self.options = options
        }
        for (id, old) in before {
            guard let next = currentOptions(for: id), next != old, let data = NodeCoding.encodeLine(next) else {
                continue
            }
            await refreshCompanions(id)
            await fanouts[id]?.publish(event: NodeEventName.config, data: data)
        }
    }

    /// Mặc định chung.
    public var currentOptions: NodeOptions? { options }

    /// Bản đang dùng của một máy con: bản riêng, không có thì mặc định chung.
    /// Khoá `link` luôn theo đường nối thật của máy con (TM.14): máy từng ở đường xa có `config` kể cả khi máy chủ chưa
    /// đặt gì, để nó biết lúc nào về ngưỡng mạng nội bộ.
    public func currentOptions(for nodeID: NodeID) -> NodeOptions? {
        guard var value = nodeOptions[nodeID] ?? options ?? links[nodeID].map({ _ in NodeOptions() }) else {
            return nil
        }
        value.link = link(of: nodeID)
        // TM.18: Trang chờ chỉ dành cho đường xa; máy nội bộ nhận `config` như cũ.
        if value.link != .far {
            value.holding = nil
        }
        return value
    }

    /// Đường nối của một máy con (TM.14; ``NodeRouter`` gọi trước mỗi lần mở luồng). Đổi thì máy con nhận `config` có
    /// khoá `link`, và hạng đường tính lại từ đầu.
    public func setLink(_ link: NodeLink, for nodeID: NodeID) async {
        guard link != self.link(of: nodeID), links[nodeID] != nil || links.count < Self.maxNodes else {
            return
        }
        let inputsBefore = currentInputs(for: nodeID)
        links[nodeID] = link
        linkGrades[nodeID] = nil
        if let fanout = fanouts[nodeID], let options = currentOptions(for: nodeID),
            let data = NodeCoding.encodeLine(options)
        {
            await refreshCompanions(nodeID)
            await fanout.publish(event: NodeEventName.config, data: data)
        }
        await refreshInputs(nodeID, before: inputsBefore)
        await refreshPlayout(nodeID)
    }

    /// Máy con đã ghép vừa nạp từ danh sách lưu (hay vừa ghép xong): đăng ký kèm đường nối lần gần nhất, để tình trạng hiện
    /// đúng "Đường xa" trước khi máy con nối lại (TM.14).
    public func restore(_ nodes: [PairedNode]) async {
        for node in nodes {
            register(nodeID: node.id, assignment: node.assignment)
            await setLink(node.link, for: node.id)
        }
    }

    public func link(of nodeID: NodeID) -> NodeLink {
        links[nodeID] ?? .lan
    }

    /// Ảnh thử trên các màn của một máy con (trạng thái đầy đủ; rỗng là tắt hết). Máy con nối lại nhận lại trong lời
    /// chào khi còn màn nào đang bật.
    public func setTestPattern(_ pattern: NodeTestPattern, for nodeID: NodeID) async {
        guard assignments[nodeID] != nil || fanouts[nodeID] != nil else {
            return
        }
        if pattern.displays.isEmpty {
            guard testPatterns.removeValue(forKey: nodeID) != nil else {
                return
            }
        } else {
            guard testPatterns[nodeID] != pattern else {
                return
            }
            testPatterns[nodeID] = pattern
        }
        guard let fanout = fanouts[nodeID], let data = NodeCoding.encodeLine(pattern) else {
            return
        }
        await refreshCompanions(nodeID)
        await fanout.publish(event: NodeEventName.testPattern, data: data)
    }

    public func testPattern(for nodeID: NodeID) -> NodeTestPattern? {
        testPatterns[nodeID]
    }

    /// Vị trí thật các video đang lên màn (máy chủ đọc mỗi giây). Chỉ gửi cho máy con đang có luồng mở; không có mục
    /// nào thì không gửi.
    public func publishVideoClock(_ clock: NodeVideoClock) async {
        guard !clock.items.isEmpty, let data = NodeCoding.encodeLine(clock) else {
            return
        }
        for (nodeID, fanout) in fanouts where !(listeners[nodeID] ?? []).isEmpty {
            await fanout.publish(event: NodeEventName.videoClock, data: data)
        }
    }

    // MARK: - Phụ đề lớp hiệu ứng (TM.10)

    /// Phụ đề lớp hiệu ứng mới của Đầu ra chính. Trùng gói trước thì không phát; khác thì giữ làm gói mới nhất (máy nối
    /// mới nhận trong lời chào, `GET /node/scene` trả kèm) và gửi `captions` cho máy con đang được gán Đầu ra chính.
    /// Không tính vào `revision` của cảnh. Gộp: tầng ứng dụng đưa vào qua hộp thư giữ bản mới nhất, máy con chỉ áp gói
    /// cuối của mỗi khối byte (``NodeClient``), nên máy con chậm không phải vẽ từng gói cũ.
    ///
    /// TM.8: `lookPlacements` là vùng phụ đề của từng Cảnh riêng đang gán cho Đầu ra chính (theo mã Cảnh, tính bằng
    /// ``NodeLookScenes/captionPlacement(for:state:provider:)``; Cảnh không có vùng phụ đề thì không có khoá: không
    /// hiện); `nil` là giữ bảng cũ. Mỗi kênh riêng của Đầu ra chính nhận gói riêng (cùng chữ, vùng của Cảnh, khoá
    /// `look`), bỏ gói trùng theo kênh, chỉ gửi máy con hiểu kênh riêng.
    public func setCaptions(_ next: NodeCaptions, lookPlacements: [UUID: NodeCaptions.Placement]? = nil) async {
        if let lookPlacements {
            lookCaptionPlacements = lookPlacements
        }
        if next != captions, let line = NodeCoding.encodeLine(next) {
            captions = next
            captionsLine = line
            let shared = NodeChannel.shared(.program)
            for (nodeID, fanout) in fanouts where channels(of: nodeID).contains(shared) {
                await fanout.publish(event: NodeEventName.captions, data: line)
            }
        }
        for channel in privateChannels.sorted() where channel.target == .program {
            guard let line = captionsLine(for: channel), lookCaptionsSent[channel] != line else {
                continue
            }
            lookCaptionsSent[channel] = line
            for (nodeID, fanout) in fanouts where channels(of: nodeID).contains(channel) {
                await fanout.publish(event: NodeEventName.captions, data: line)
            }
        }
    }

    /// Gói phụ đề mới nhất (đã đặt ít nhất một lần).
    public var currentCaptions: NodeCaptions? { captions }

    /// Gói phụ đề cho một máy con: chỉ khi nó nhận kênh chung của Đầu ra chính (thân `GET /node/scene`).
    public func currentCaptions(for nodeID: NodeID, acceptsLooks: Bool? = nil) -> NodeCaptions? {
        guard channels(of: nodeID, acceptsLooks: acceptsLooks).contains(.shared(.program)) else {
            return nil
        }
        return captions
    }

    /// Gói phụ đề của các kênh riêng của Đầu ra chính mà máy con nhận (TM.8, khoá `lookCaptions` của
    /// `GET /node/scene`), theo thứ tự kênh; rỗng khi máy chủ chưa từng đặt phụ đề.
    public func currentLookCaptions(for nodeID: NodeID, acceptsLooks: Bool? = nil) -> [NodeCaptions] {
        channels(of: nodeID, acceptsLooks: acceptsLooks).sorted().compactMap { channel in
            guard channel.isPrivate, channel.target == .program else {
                return nil
            }
            return lookCaptions(for: channel)
        }
    }

    // MARK: - Chuyển tiếp Nguồn vào (TM.9)

    /// Các Nguồn vào máy chủ đang sẵn sàng chuyển tiếp. Trùng bản trước thì không phát; khác thì mọi máy con nhận
    /// `inputs` (thay cả danh sách); máy nối mới nhận trong lời chào, `GET /node/scene` trả kèm cho máy con nhận `resync`.
    public func setInputs(_ next: NodeInputs) async {
        let before = inputs
        guard next != before else {
            return
        }
        inputs = next
        // TM.17: khoá `far` chỉ gửi máy con đường xa dùng được; máy khác không nhận gì khi chỉ hồ sơ đường xa đổi.
        for (nodeID, fanout) in fanouts {
            let shown = visibleInputs(next, for: nodeID)
            guard shown != before.map({ visibleInputs($0, for: nodeID) }), let line = NodeCoding.encodeLine(shown)
            else {
                continue
            }
            await fanout.publish(event: NodeEventName.inputs, data: line)
        }
    }

    /// Danh sách nguồn chuyển tiếp mới nhất (đã đặt ít nhất một lần).
    public var currentInputs: NodeInputs? { inputs }

    /// Bản gửi một máy con (TM.17).
    public func currentInputs(for nodeID: NodeID) -> NodeInputs? {
        inputs.map { visibleInputs($0, for: nodeID) }
    }

    /// Báo cáo gần nhất của một máy con (TM.17: khả năng giải nén, nguồn đang nhận); `nil` khi chưa báo.
    public func report(for nodeID: NodeID) -> NodeReport? { reports[nodeID] }

    private func visibleInputs(_ value: NodeInputs, for nodeID: NodeID) -> NodeInputs {
        value.visible(link: link(of: nodeID), decode: reports[nodeID]?.decode)
    }

    /// Đường nối hay khả năng giải nén của máy con vừa đổi: gửi lại `inputs` nếu bản của nó khác `before`.
    private func refreshInputs(_ nodeID: NodeID, before: NodeInputs?) async {
        guard let shown = currentInputs(for: nodeID), shown != before, let line = NodeCoding.encodeLine(shown) else {
            return
        }
        await fanouts[nodeID]?.publish(event: NodeEventName.inputs, data: line)
    }

    // MARK: - Nhạc nền (TM.13)

    /// Lớp Âm thanh của máy chủ. Trùng bản trước thì không phát; khác thì giữ làm bản mới nhất (máy nối mới nhận trong
    /// lời chào sau `config`, `GET /node/scene` trả kèm) và mọi máy con nhận `audio`. Không lọc theo kênh hay màn: nhạc
    /// nền là của cả máy.
    public func setAudio(_ next: NodeAudio) async {
        guard next != audio, let line = NodeCoding.encodeLine(next) else {
            return
        }
        audio = next
        audioLine = line
        for fanout in fanouts.values {
            await fanout.publish(event: NodeEventName.audio, data: line)
        }
    }

    /// Gửi lại bản đang phát cho máy con đang nối (máy chủ gọi mỗi ``NodeAudioSync/resendInterval`` giây) để máy con
    /// sửa trôi. Không có bản, đang dừng hay tạm dừng thì không gửi.
    public func resendAudio() async {
        guard let state = audio?.state, !state.isPaused, let audioLine else {
            return
        }
        for (nodeID, fanout) in fanouts where !(listeners[nodeID] ?? []).isEmpty {
            await fanout.publish(event: NodeEventName.audio, data: audioLine)
        }
    }

    /// Lớp Âm thanh mới nhất (đã đặt ít nhất một lần).
    public var currentAudio: NodeAudio? { audio }

    // MARK: - Tiếng chương trình (TM.15)

    /// Máy chủ có đang gửi tiếng chương trình không. Trùng bản trước thì không phát; khác thì mọi máy con nhận
    /// `programAudio`; máy nối mới nhận trong lời chào sau `audio`, `GET /node/scene` trả kèm.
    public func setProgramAudio(_ next: NodeProgramAudio) async {
        guard next != programAudio, let line = NodeCoding.encodeLine(next) else {
            return
        }
        programAudio = next
        programAudioLine = line
        for (nodeID, fanout) in fanouts {
            await fanout.publish(event: NodeEventName.programAudio, data: programAudioLine(for: nodeID) ?? line)
        }
    }

    /// Bản mới nhất (đã đặt ít nhất một lần), chung cho mạng nội bộ.
    public var currentProgramAudio: NodeProgramAudio? { programAudio }

    /// Bản gửi một máy con: có độ trễ phát (TM.16) thì `delayMs` lấy đúng độ trễ đó, không thì bản chung.
    public func currentProgramAudio(for nodeID: NodeID) -> NodeProgramAudio? {
        guard var value = programAudio else {
            return nil
        }
        if let playout = sentPlayouts[nodeID], playout.delayMs > 0 {
            value.delayMs = playout.delayMs
        }
        return value
    }

    private func programAudioLine(for nodeID: NodeID) -> String? {
        guard sentPlayouts[nodeID] != nil else {
            return programAudioLine
        }
        return currentProgramAudio(for: nodeID).flatMap { NodeCoding.encodeLine($0) }
    }

    // MARK: - Độ trễ phát (TM.16)

    /// Độ trễ phát của một máy con. Hub tự cấp `serial` (số trong `next` chỉ dùng khi lớn hơn), bỏ bản trùng độ trễ. Chỉ
    /// có hiệu lực khi máy con ở đường xa: máy nội bộ luôn phát ngay và không nhận sự kiện nào; đổi đường nối thì hub tự
    /// gửi lại. Đổi thì máy con đó nhận `playout`, rồi `programAudio` với `delayMs` mới nếu máy chủ đã từng đặt.
    public func setPlayout(_ next: NodePlayout, for nodeID: NodeID) async {
        let known = assignments[nodeID] != nil || fanouts[nodeID] != nil || playouts[nodeID] != nil
        guard known || playouts.count < Self.maxNodes else {
            return
        }
        playouts[nodeID] = next
        await refreshPlayout(nodeID)
    }

    /// Bản đã gửi máy con (thân `GET /node/scene`); `nil` khi máy con chưa từng có độ trễ.
    public func currentPlayout(for nodeID: NodeID) -> NodePlayout? {
        sentPlayouts[nodeID]
    }

    private func refreshPlayout(_ nodeID: NodeID) async {
        let wanted = playouts[nodeID]
        let delayMs = link(of: nodeID) == .far ? wanted?.delayMs ?? 0 : 0
        let sent = sentPlayouts[nodeID]
        guard delayMs != sent?.delayMs ?? 0 else {
            return
        }
        let playout = NodePlayout(delayMs: delayMs, serial: max((sent?.serial ?? 0) &+ 1, wanted?.serial ?? 0))
        sentPlayouts[nodeID] = playout
        guard let fanout = fanouts[nodeID] else {
            return
        }
        await refreshCompanions(nodeID)
        if let data = NodeCoding.encodeLine(playout) {
            await fanout.publish(event: NodeEventName.playout, data: data)
        }
        if let line = programAudioLine(for: nodeID) {
            await fanout.publish(event: NodeEventName.programAudio, data: line)
        }
    }

    private func noteRevision(_ revision: UInt64, of target: OutputTarget, now: Date) {
        var recent = recentRevisions[target] ?? []
        recent.append((revision, now))
        recentRevisions[target] = Array(recent.suffix(NodeApplySchedule.maxHeld))
    }

    /// `revision` máy con đáng lẽ đã vẽ lúc `now`: có độ trễ phát thì chỉ tính cảnh đã tới mốc.
    private func expectedRevision(_ target: OutputTarget, nodeID: NodeID, now: Date) -> UInt64? {
        guard let playout = sentPlayouts[nodeID], playout.delayMs > 0 else {
            return published[target]?.scene.revision
        }
        let shown = now.addingTimeInterval(-playout.delay)
        return recentRevisions[target]?.last { $0.sentAt <= shown }?.revision
    }

    /// Máy con **đang có luồng mở** ở chế độ nhận tiếng chương trình: rỗng thì bộ thu và bộ nén không cần chạy.
    public var programAudioNodes: Set<NodeID> {
        Set(
            listeners.filter { !$0.value.isEmpty && currentOptions(for: $0.key)?.audioSource == .program }
                .map(\.key))
    }

    private func expectsProgramAudio(_ nodeID: NodeID) -> Bool {
        programAudio?.on == true && currentOptions(for: nodeID)?.audioSource == .program
    }

    // MARK: - Camera máy con (TM.12)

    /// Camera của một máy con mà máy chủ đang cần (theo ``NodeUplinkPlanner``). Trùng bản trước thì không phát; khác
    /// thì chỉ máy con đó nhận `uplinks`; máy nối mới nhận trong lời chào, `GET /node/scene` trả kèm. Rỗng cho máy con
    /// chưa từng được đặt thì bỏ qua. Máy con hub không biết thì chỉ nhận khi còn chỗ (trần ``maxNodes``).
    public func setUplinks(_ next: NodeUplinks, for nodeID: NodeID) async {
        let known = assignments[nodeID] != nil || fanouts[nodeID] != nil || uplinks[nodeID] != nil
        guard known || uplinks.count < Self.maxNodes else {
            return
        }
        // Máy con chưa từng phải gửi gì thì danh sách rỗng không cần gửi.
        guard next != uplinks[nodeID], !(next.items.isEmpty && uplinks[nodeID] == nil),
            let line = NodeCoding.encodeLine(next)
        else {
            return
        }
        uplinks[nodeID] = next
        uplinksLines[nodeID] = line
        await fanouts[nodeID]?.publish(event: NodeEventName.uplinks, data: line)
    }

    /// Bản `uplinks` mới nhất của một máy con; `nil` khi chưa từng đặt.
    public func currentUplinks(for nodeID: NodeID) -> NodeUplinks? {
        uplinks[nodeID]
    }

    /// Mục `uplinks` của nguồn `id` nếu máy chủ đang cần nó từ đúng máy con `nodeID` (bảng đường soát
    /// `POST /node/uplink/<id>`).
    public func uplinkItem(_ id: InputSourceID, for nodeID: NodeID) -> NodeUplinkItem? {
        uplinks[nodeID]?.item(id)
    }

    /// Đầu ra đích mà ít nhất một máy con **đang có luồng mở** được gán: chỉ nguồn trong cảnh của các đích này mới cần
    /// chuyển tiếp (``NodeInputPlanner``).
    public var connectedTargets: Set<OutputTarget> {
        var result = Set<OutputTarget>()
        for (nodeID, ids) in listeners where !ids.isEmpty {
            result.formUnion(assignments[nodeID]?.targets ?? [])
        }
        return result
    }

    /// Kênh mà ít nhất một máy con **đang có luồng mở** nhận (TM.8; máy con bản cũ chỉ nhận kênh chung).
    public var connectedChannels: Set<NodeChannel> {
        var result = Set<NodeChannel>()
        for (nodeID, ids) in listeners where !ids.isEmpty {
            result.formUnion(channels(of: nodeID))
        }
        return result
    }

    /// Cảnh đã phát gần nhất của các Đầu ra đích (cho ``NodeInputPlanner``): kênh chung của các đích, rồi (TM.8) cảnh
    /// các kênh riêng có vai gốc trong `targets` mà máy con đang nối nhận, theo thứ tự kênh.
    public func publishedScenes(for targets: Set<OutputTarget>) -> [RenderScene] {
        var scenes = OutputTarget.allCases.filter { targets.contains($0) }.compactMap { published[$0]?.scene }
        for channel in connectedChannels.sorted() where channel.isPrivate && targets.contains(channel.target) {
            if let scene = lookPublished[channel]?.scene {
                scenes.append(scene)
            }
        }
        return scenes
    }

    /// Cảnh đã phát gần nhất của các kênh, theo thứ tự kênh (cho ``NodeInputPlanner`` và Danh sách cần có).
    public func publishedScenes(for channels: Set<NodeChannel>) -> [RenderScene] {
        channels.sorted().compactMap { publishedScene(for: $0) }
    }

    /// Cảnh đã phát gần nhất của các kênh một máy con **đang có luồng mở** nhận (TM.9, dòng "Nguồn vào" của máy con);
    /// rỗng khi máy con chưa nối.
    public func publishedScenes(forNode nodeID: NodeID) -> [RenderScene] {
        guard let ids = listeners[nodeID], !ids.isEmpty else {
            return []
        }
        return publishedScenes(for: channels(of: nodeID))
    }

    // MARK: - Danh sách cần có

    /// Danh sách cần có mới (TM.3; mọi máy con dùng chung một danh sách ở đợt đầu). `version` khác lần trước thì mọi
    /// máy con nhận sự kiện `manifest` (thân `{"version":n}`) rồi tự lấy `GET /node/manifest`. Cùng `version` thì chỉ
    /// thay danh sách, không phát.
    public func setManifest(_ manifest: MediaManifest) async {
        let changed = self.manifest?.version != manifest.version
        guard let line = NodeCoding.encodeLine(manifest) else {
            return
        }
        self.manifest = manifest
        manifestLine = line
        var items: [MediaID: MediaManifestItem] = [:]
        items.reserveCapacity(manifest.items.count)
        for item in manifest.items where items[item.id] == nil {
            items[item.id] = item
        }
        manifestItems = items
        guard changed else {
            return
        }
        await refreshAllCompanions()
        for fanout in fanouts.values {
            await publishManifestNotice(to: fanout)
        }
    }

    /// Danh sách cần có hiện tại.
    public var currentManifest: MediaManifest? { manifest }

    /// Thân `GET /node/manifest`; `nil` khi chưa có.
    public func manifestJSON(for nodeID: NodeID) -> String? {
        manifestLine
    }

    /// Mục của Danh sách cần có theo mã, cho `NodeMediaResponse.plan` (tầng ứng dụng phục vụ tệp).
    public func manifestItem(_ id: MediaID) -> MediaManifestItem? {
        manifestItems[id]
    }

    // MARK: - Máy dự phòng (TM.11)

    /// Đánh dấu máy con làm máy dự phòng (`nil`: bỏ). Chỉ một máy: máy cũ nhận `assign` không còn `standby`, máy mới nhận
    /// `assign` có `standby` rồi số phiên bản và ảnh chụp hiện có. `false` khi hub không biết máy con đó. Tầng ứng dụng tự
    /// lưu lựa chọn và gọi lại lúc mở (sau ``register(nodeID:assignment:)``).
    @discardableResult
    public func setStandby(_ nodeID: NodeID?) async -> Bool {
        if let nodeID, assignments[nodeID] == nil {
            return false
        }
        let previous = standbyNode
        guard nodeID != previous else {
            return true
        }
        standbyNode = nodeID
        forgetStandbyProgress()
        for id in [previous, nodeID].compactMap({ $0 }) {
            guard let fanout = fanouts[id], let assignment = assignments[id],
                let data = assignLine(assignment, for: id)
            else {
                continue
            }
            await refreshCompanions(id)
            await fanout.publish(event: NodeEventName.assign, data: data)
        }
        if let nodeID, let fanout = fanouts[nodeID] {
            await publishStandby(to: fanout)
        }
        return true
    }

    /// Ảnh chụp trạng thái buổi nhóm mới nhất. Bản cũ hơn bản đang giữ thì bỏ. Máy dự phòng chậm chỉ nhận bản cuối.
    public func setStandbyState(_ next: StandbyStateEnvelope) async {
        guard next.supersedes(standbyState) else {
            return
        }
        standbyState = next
        await publishToStandby(NodeEventName.standbyState, next.line)
    }

    /// Số phiên bản các phần phải kéo. Đặt thân mới (``setStandbyLibrary(_:)``, …) trước rồi mới gọi hàm này.
    public func setStandbyNotice(_ next: StandbyNotice) async {
        guard next != standbyNotice, let line = NodeCoding.encodeLine(next) else {
            return
        }
        standbyNotice = next
        await publishToStandby(NodeEventName.standby, line)
    }

    /// Nhịp tim, mỗi ``StandbyBeat/interval`` giây. Không giữ cho máy nối sau.
    public func beat(_ beat: StandbyBeat) async {
        guard let standbyNode, !(listeners[standbyNode] ?? []).isEmpty, let line = NodeCoding.encodeLine(beat) else {
            return
        }
        await publishToStandby(NodeEventName.beat, line)
    }

    /// Giao quyền có chủ ý: gửi máy dự phòng rồi chờ ``StandbyAck`` tới hạn chót (``handoverStatus(now:)``). `false` khi
    /// không có máy dự phòng đang nối, nhiệm kỳ không cao hơn hay đang chờ một lần giao khác.
    public func handOver(_ next: StandbyHandover, now: Date) async -> Bool {
        guard let standbyNode, !(listeners[standbyNode] ?? []).isEmpty, next.term > term, next.deadline > now,
            let line = NodeCoding.encodeLine(next)
        else {
            return false
        }
        switch handoverStatus(now: now) {
        case .waiting, .accepted: return false
        case .none, .expired: break
        }
        handover = next
        handoverAccepted = false
        await refreshCompanions(standbyNode)
        await publishToStandby(NodeEventName.handover, line)
        return true
    }

    /// Huỷ lần giao quyền đang chờ: câu nhận tới sau bị từ chối. Đã nhận rồi thì không huỷ được.
    public func cancelHandOver() async {
        if !handoverAccepted {
            handover = nil
            // C6: lời mời đã huỷ không được gửi lại kèm `resync`.
            if let standbyNode { await refreshCompanions(standbyNode) }
        }
    }

    public func handoverStatus(now: Date) -> StandbyHandoverStatus {
        guard let handover else {
            return .none
        }
        if handoverAccepted {
            return .accepted(term: handover.term)
        }
        return now < handover.deadline ? .waiting(until: handover.deadline) : .expired
    }

    /// Máy dự phòng xin giao quyền: chỉ ghi nhận cho tầng ứng dụng hỏi người trực, không bao giờ tự giao. `nil` là đang chờ.
    func record(
        handoverRequest request: StandbyHandoverRequest, name: String, now: Date
    ) -> StandbyRequestRefusal? {
        let blocked: StandbyRequestRefusal? =
            switch handoverStatus(now: now) {
            case .waiting, .accepted: .handover
            case .none, .expired: standbyAck?.ready == true ? nil : .notReady
            }
        return requestDesk.receive(request, name: name, blocked: blocked, now: now)
    }

    /// Yêu cầu giao quyền đang chờ người trực; quá ``StandbyHandoverRequest/lifetime`` giây thì tự hết.
    public func pendingHandoverRequest(now: Date) -> StandbyPendingRequest? {
        requestDesk.current(now: now)
    }

    /// Người trực bấm "Để sau", hay lần giao không xong: máy xin nhận `409` ở lượt hỏi thăm kế.
    public func declineHandoverRequest(_ id: UUID) {
        requestDesk.close(id, .declined)
    }

    /// Danh sách tệp thư viện, thân đã mã hoá sẵn ở nền.
    public func setStandbyLibrary(_ next: StandbyLibraryBundle?) {
        standbyLibrary = next
    }

    /// Thân `GET /node/standby/settings` (gói cài đặt đã lọc, không có khoá API).
    public func setStandbySettings(_ body: Data?) {
        standbySettings = body
    }

    /// Thân `GET /node/standby/registry` (danh sách máy con đã ghép).
    public func setStandbyRegistry(_ body: Data?) {
        standbyRegistry = body
    }

    /// Tiến độ bản sao máy dự phòng báo lần cuối.
    public var currentStandbyAck: StandbyAck? { standbyAck }

    /// `seq` máy dự phòng báo đang giữ và lúc báo lần đầu (``StandbyStateLag``).
    public var currentStandbyAckMark: StandbyAckMark? { standbyAckMark }

    public var currentStandbyState: StandbyStateEnvelope? { standbyState }

    public var currentStandbyNotice: StandbyNotice? { standbyNotice }

    var standbyLibraryBody: Data? { standbyLibrary?.body }

    var standbySettingsBody: Data? { standbySettings }

    var standbyRegistryBody: Data? { standbyRegistry }

    func standbyLibraryItem(_ path: String) -> LibraryManifestItem? {
        standbyLibrary?.manifest.item(path)
    }

    /// Ghi tiến độ. Nhiệm kỳ cao hơn của máy chủ là câu nhận bàn giao: `false` (không ghi) khi không có lần giao nào như
    /// thế, đã quá hạn, hay bản sao chưa đủ.
    func record(standbyAck ack: StandbyAck, now: Date) -> Bool {
        if ack.term > term {
            guard let handover, handover.term == ack.term, ack.ready, handoverAccepted || now < handover.deadline else {
                return false
            }
            handoverAccepted = true
        }
        if standbyAckMark?.seq != ack.seq {
            standbyAckMark = StandbyAckMark(seq: ack.seq, at: now)
        }
        standbyAck = ack
        return true
    }

    /// Nhiệm kỳ cao nhất máy con từng thấy, khi cao hơn của máy chủ này: một máy khác đã nhận quyền, máy con đang từ chối
    /// máy này (tiêu đề ``NodeHello/termHeader``). Tầng ứng dụng hiện hộp hỏi như khi dò thấy máy kia; người trực chọn giữ
    /// quyền thì mở lại máy chủ với nhiệm kỳ kế tiếp số này.
    public var higherTermSeen: Int? {
        highestNodeTerm > term ? highestNodeTerm : nil
    }

    func noteNodeTerm(_ seen: Int) {
        if StandbyTerm.isValid(seen) {
            highestNodeTerm = max(highestNodeTerm, seen)
        }
    }

    var termReply: NodeTermReply {
        NodeTermReply(term: term, masterID: masterID, since: termSince)
    }

    private func forgetStandbyProgress() {
        standbyAck = nil
        standbyAckMark = nil
        handover = nil
        handoverAccepted = false
        requestDesk = StandbyRequestDesk()
    }

    private func publishToStandby(_ event: String, _ line: String) async {
        guard let standbyNode, let fanout = fanouts[standbyNode] else {
            return
        }
        await fanout.publishLatest(event: event, data: line)
    }

    /// Thứ máy dự phòng cần ngay lúc nối hay lúc vừa được đánh dấu.
    private func publishStandby(to fanout: SSEFanout) async {
        if let standbyNotice, let line = NodeCoding.encodeLine(standbyNotice) {
            await fanout.publishLatest(event: NodeEventName.standby, data: line)
        }
        if let standbyState {
            await fanout.publishLatest(event: NodeEventName.standbyState, data: standbyState.line)
        }
    }

    // MARK: - Tình trạng

    /// Báo cáo của máy con (`POST /node/report`).
    public func record(report: NodeReport, now: Date) async {
        guard reports[report.nodeID] != nil || reports.count < Self.maxNodes else {
            return
        }
        let inputsBefore = currentInputs(for: report.nodeID)
        reports[report.nodeID] = report
        if expectsProgramAudio(report.nodeID), report.programAudio?.state != .playing {
            programAudioMissing[report.nodeID] = programAudioMissing[report.nodeID] ?? now
        } else {
            programAudioMissing[report.nodeID] = nil
        }
        noteHeard(report.nodeID, now: now)
        await refreshInputs(report.nodeID, before: inputsBefore)
    }

    /// Vừa nghe được máy con (mọi yêu cầu có mã thiết bị đúng).
    public func noteHeard(_ nodeID: NodeID, now: Date) {
        guard lastHeard[nodeID] != nil || lastHeard.count < Self.maxNodes else {
            return
        }
        lastHeard[nodeID] = now
    }

    /// Tình trạng mọi máy con hub biết (đã `register`, đã nối, đã báo), xếp theo mã.
    /// Có ít nhất một máy con **trong mạng nội bộ** đang nối luồng sự kiện ("Đổi đồng khung" chỉ hoãn đầu ra máy chủ khi
    /// có, TM.7b). Máy đường xa phát theo độ trễ riêng nên máy chủ không cần chờ (TM.16).
    public var hasConnectedNodes: Bool {
        listeners.contains { !$0.value.isEmpty && link(of: $0.key) == .lan }
    }

    public func statuses(now: Date) -> [NodeStatus] {
        let known = Set(assignments.keys).union(reports.keys).union(lastHeard.keys).union(listeners.keys)
        return known.sorted().map { status(of: $0, now: now) }
    }

    public func status(of nodeID: NodeID, now: Date) -> NodeStatus {
        let heard = lastHeard[nodeID]
        let health = NodeLinkHealth.health(
            secondsSinceLastHeard: heard.map { now.timeIntervalSince($0) } ?? .infinity, link: link(of: nodeID))
        let report = reports[nodeID]
        // TM.14: chỉ xếp hạng đường xa đã có số đo.
        let linkStats = link(of: nodeID) == .far ? report?.link : nil
        let linkGrade = linkStats.map { linkGrades[nodeID, default: .init()].update($0, health: health, now: now) }
        var behind: [OutputTarget: UInt64] = [:]
        var epochMismatch = false
        if let report {
            if report.epoch == epoch {
                for channel in channels(of: nodeID) where !channel.isPrivate {
                    let target = channel.target
                    guard let sent = expectedRevision(target, nodeID: nodeID, now: now) else {
                        continue
                    }
                    let applied = report.applied[target] ?? 0
                    if sent > applied {
                        behind[target] = sent - applied
                    }
                }
            } else {
                epochMismatch = report.epoch != nil || !published.isEmpty
            }
        }
        let incompatible = report.map {
            !NodeProtocolVersion.isCompatible($0.app.proto) || $0.incompatibleScenes > 0
        }
        return NodeStatus(
            nodeID: nodeID,
            health: health,
            lastHeard: heard,
            connected: !(listeners[nodeID] ?? []).isEmpty,
            behind: behind,
            epochMismatch: epochMismatch,
            incompatible: incompatible ?? false,
            missingMediaCount: report.map { $0.media?.missingCount ?? $0.missingMedia.count } ?? 0,
            media: report?.media,
            missingFonts: report?.missingFonts ?? [],
            unsupportedInputs: report?.unsupportedInputs ?? [],
            clock: report?.clock,
            report: report,
            programAudioMissingSince: expectsProgramAudio(nodeID) ? programAudioMissing[nodeID] : nil,
            link: link(of: nodeID),
            linkStats: linkStats,
            linkGrade: linkGrade
        )
    }

    /// Thân của `resync`: máy con lấy lại cảnh bằng `GET /node/scene`.
    public var resyncJSON: String {
        NodeCoding.encodeLine(NodeResyncNotice(epoch: epoch)) ?? "{}"
    }

    // MARK: - Bên trong

    private func fanout(for nodeID: NodeID) -> SSEFanout? {
        if let fanout = fanouts[nodeID] {
            return fanout
        }
        guard fanouts.count < Self.maxNodes else {
            return nil
        }
        let fanout = SSEFanout(limits: limits, now: clock)
        fanouts[nodeID] = fanout
        return fanout
    }

    private func publishGreeting(to fanout: SSEFanout, nodeID: NodeID, assignment: NodeAssignment, now: Date) async {
        await refreshCompanions(nodeID)
        let hello = NodeHello(masterID: masterID, masterName: masterName, epoch: epoch, now: now, term: term)
        if let data = NodeCoding.encodeLine(hello) {
            await fanout.publish(event: NodeEventName.hello, data: data)
        }
        if let data = assignLine(assignment, for: nodeID) {
            await fanout.publish(event: NodeEventName.assign, data: data)
        }
        // TM.7: chỉ khi máy chủ đã đặt (bản mô phỏng không đặt, lời chào giữ như cũ).
        if let options = currentOptions(for: nodeID), let data = NodeCoding.encodeLine(options) {
            await fanout.publish(event: NodeEventName.config, data: data)
        }
        // TM.16: trước mọi thứ phải trễ, chỉ khi máy con này từng có độ trễ phát.
        if let playout = sentPlayouts[nodeID], let data = NodeCoding.encodeLine(playout) {
            await fanout.publish(event: NodeEventName.playout, data: data)
        }
        // TM.13: nhạc nền, chỉ khi máy chủ đã từng đặt.
        if let audioLine {
            await fanout.publish(event: NodeEventName.audio, data: audioLine)
        }
        // TM.15: tiếng chương trình, chỉ khi máy chủ đã từng đặt.
        if let line = programAudioLine(for: nodeID) {
            await fanout.publish(event: NodeEventName.programAudio, data: line)
        }
        if let pattern = testPatterns[nodeID], let data = NodeCoding.encodeLine(pattern) {
            await fanout.publish(event: NodeEventName.testPattern, data: data)
        }
        let wanted = channels(of: nodeID).sorted()
        for channel in wanted {
            await publishCurrentScene(channel, to: fanout)
        }
        // TM.10: phụ đề sau cảnh, chỉ khi đã từng đặt và máy con có (kênh của) Đầu ra chính.
        for channel in wanted where channel.target == .program {
            await publishCurrentCaptions(channel, to: fanout)
        }
        // TM.9: nguồn chuyển tiếp, chỉ khi máy chủ đã từng đặt.
        if let shown = currentInputs(for: nodeID), let line = NodeCoding.encodeLine(shown) {
            await fanout.publish(event: NodeEventName.inputs, data: line)
        }
        // TM.12: camera máy con này cần gửi về, chỉ khi máy chủ đã từng đặt cho nó.
        if let line = uplinksLines[nodeID] {
            await fanout.publish(event: NodeEventName.uplinks, data: line)
        }
        // TM.11: chỉ máy dự phòng.
        if nodeID == standbyNode {
            await publishStandby(to: fanout)
            if case .waiting = handoverStatus(now: now), let handover, let line = NodeCoding.encodeLine(handover) {
                await fanout.publishLatest(event: NodeEventName.handover, data: line)
            }
        }
        // Đã có Danh sách cần có thì báo luôn phiên bản, máy con khỏi đoán.
        await publishManifestNotice(to: fanout)
    }

    // MARK: - Sự kiện kèm `resync` (C6, TM.19 mục 5)

    /// Trạng thái ngoài cảnh của một máy con, gửi kèm ngay sau `resync` khi máy con chậm bị bỏ hàng. Thân lấy từ đúng
    /// các hàm dựng lời chào.
    func companions(for nodeID: NodeID) -> [SSECompanion] {
        var list: [SSECompanion] = []
        if let assignment = assignments[nodeID], let data = assignLine(assignment, for: nodeID) {
            list.append(SSECompanion(event: NodeEventName.assign, data: data))
        }
        if let options = currentOptions(for: nodeID), let data = NodeCoding.encodeLine(options) {
            list.append(SSECompanion(event: NodeEventName.config, data: data))
        }
        if let playout = sentPlayouts[nodeID], let data = NodeCoding.encodeLine(playout) {
            list.append(SSECompanion(event: NodeEventName.playout, data: data))
        }
        // Ảnh thử luôn có: đang tắt thì gửi danh sách màn rỗng để máy con tắt Ảnh thử cũ.
        let pattern = testPatterns[nodeID] ?? NodeTestPattern(displays: [], seconds: 0)
        if let data = NodeCoding.encodeLine(pattern) {
            list.append(SSECompanion(event: NodeEventName.testPattern, data: data))
        }
        if let manifest, let data = NodeCoding.encodeLine(NodeManifestNotice(version: manifest.version)) {
            list.append(SSECompanion(event: NodeEventName.manifest, data: data))
        }
        if nodeID == standbyNode, let handover, !handoverAccepted, let line = NodeCoding.encodeLine(handover) {
            list.append(SSECompanion(event: NodeEventName.handover, data: line, until: handover.deadline))
        }
        return list
    }

    private func refreshCompanions(_ nodeID: NodeID) async {
        guard let fanout = fanouts[nodeID] else {
            return
        }
        await fanout.setSnapshot(resyncJSON, companions: companions(for: nodeID))
    }

    private func refreshAllCompanions() async {
        for nodeID in fanouts.keys.sorted() {
            await refreshCompanions(nodeID)
        }
    }

    private func publishManifestNotice(to fanout: SSEFanout) async {
        guard let manifest, let data = NodeCoding.encodeLine(NodeManifestNotice(version: manifest.version)) else {
            return
        }
        await fanout.publish(event: NodeEventName.manifest, data: data)
    }

    private func publishCurrentCaptions(_ channel: NodeChannel, to fanout: SSEFanout) async {
        guard let line = captionsLine(for: channel) else {
            return
        }
        await fanout.publish(event: NodeEventName.captions, data: line)
    }

    private func publishCurrentScene(_ channel: NodeChannel, to fanout: SSEFanout) async {
        guard let entry = entry(for: channel) else {
            return
        }
        let envelope = NodeSceneEnvelope(epoch: epoch, channel: channel, scene: entry.scene, sentAt: entry.sentAt)
        if let data = NodeCoding.encodeLine(envelope) {
            await fanout.publish(event: NodeEventName.scene, data: data)
        }
    }

    // MARK: - Kênh (TM.8)

    /// Kênh máy con nhận: máy hiểu kênh riêng nhận đúng kênh của từng màn; máy bản cũ nhận kênh chung của mọi vai gốc.
    private func channels(of nodeID: NodeID, acceptsLooks: Bool? = nil) -> Set<NodeChannel> {
        guard let assignment = assignments[nodeID] else {
            return []
        }
        return assignment.channels(acceptsLooks: acceptsLooks ?? channelAware.contains(nodeID))
    }

    /// Thân `assign`: máy con hiểu kênh riêng nhận kèm tên Cảnh; máy bản cũ nhận đúng byte như trước.
    private func assignLine(_ assignment: NodeAssignment, for nodeID: NodeID) -> String? {
        var sent = channelAware.contains(nodeID) ? assignment.named(lookNames) : assignment
        sent.standby = nodeID == standbyNode
        return NodeCoding.encodeLine(sent)
    }

    private func entry(for channel: NodeChannel) -> (scene: RenderScene, sentAt: Date)? {
        channel.isPrivate ? lookPublished[channel] : published[channel.target]
    }

    /// Gói phụ đề của một kênh của Đầu ra chính (chung hay riêng); `nil` khi chưa từng đặt hay kênh không phải Đầu ra
    /// chính.
    private func lookCaptions(for channel: NodeChannel) -> NodeCaptions? {
        guard channel.target == .program, let captions else {
            return nil
        }
        guard let look = channel.look else {
            return captions
        }
        return captions.forLook(look, placement: lookCaptionPlacements[look])
    }

    private func captionsLine(for channel: NodeChannel) -> String? {
        guard channel.isPrivate else {
            return channel.target == .program ? captionsLine : nil
        }
        return lookCaptions(for: channel).flatMap { NodeCoding.encodeLine($0) }
    }

    /// Bỏ các Cảnh riêng vượt trần (màn đó theo máy chủ): vai lưu từ bản trước hay hỏng không làm máy chủ dựng quá
    /// ``maxPrivateChannels`` kênh. Giữ kênh đã có người dùng, rồi theo thứ tự mã màn.
    private func admitted(_ assignment: NodeAssignment, for nodeID: NodeID) -> NodeAssignment {
        var used = Set<NodeChannel>()
        for (other, value) in assignments where other != nodeID {
            used.formUnion(value.privateChannels)
        }
        var result = assignment
        for displayID in assignment.looks.keys.sorted() {
            guard let channel = assignment.channel(for: displayID), channel.isPrivate else {
                continue
            }
            if used.contains(channel) || used.count < Self.maxPrivateChannels {
                used.insert(channel)
            } else {
                result.looks[displayID] = nil
            }
        }
        return result
    }

    private func nextLookRevision(_ channel: NodeChannel) -> UInt64 {
        let revision = (lookRevisions[channel] ?? lookRevisionFloor) + 1
        lookRevisions[channel] = revision
        lookRevisionFloor = max(lookRevisionFloor, revision)
        return revision
    }

    /// Quên cảnh và phụ đề của kênh riêng không còn ai được gán; bộ đếm `revision` giữ tới trần.
    private func forgetUnusedLooks() {
        let inUse = privateChannels
        for channel in Array(lookPublished.keys) where !inUse.contains(channel) {
            lookPublished[channel] = nil
        }
        for channel in Array(lookCaptionsSent.keys) where !inUse.contains(channel) {
            lookCaptionsSent[channel] = nil
        }
        if lookRevisions.count > Self.maxRevisionCounters {
            for channel in Array(lookRevisions.keys) where !inUse.contains(channel) {
                lookRevisions[channel] = nil
            }
        }
    }

    /// Cùng nội dung, không tính `revision`.
    static func sameContent(_ lhs: RenderScene, _ rhs: RenderScene) -> Bool {
        var left = lhs
        left.revision = 0
        var right = rhs
        right.revision = 0
        return left == right
    }

    static func scene(of publication: ScenePublication, _ target: OutputTarget) -> RenderScene {
        switch target {
        case .program: publication.program
        case .broadcast: publication.broadcast
        case .stage: publication.stage
        }
    }
}

/// Thân sự kiện `resync` trên luồng máy con.
public struct NodeResyncNotice: Sendable, Hashable, Codable {
    public var epoch: UUID
    /// Đường để lấy lại cảnh.
    public var scene: String
    /// C6 (TM.19): 1 khi trạng thái ngoài cảnh (vai, tuỳ chọn, Ảnh thử, Danh sách cần có, …) đi kèm ngay sau `resync`;
    /// máy chủ bản cũ không có khoá này.
    public var state: Int?

    public init(epoch: UUID, scene: String = "/node/scene", state: Int? = 1) {
        self.epoch = epoch
        self.scene = scene
        self.state = state
    }
}

/// Thân sự kiện `manifest`: Danh sách cần có vừa đổi, lấy lại bằng `GET /node/manifest`.
public struct NodeManifestNotice: Sendable, Hashable, Codable {
    public var version: UInt64

    public init(version: UInt64) {
        self.version = version
    }
}

/// Kết quả đổi vai một máy con ở hub (TM.8).
public enum NodeAssignmentChange: Sendable, Hashable {
    case applied
    /// Hub đã đủ ``NodeHub/maxNodes`` máy con khác.
    case unknownNode
    /// Vượt trần kênh riêng trên cả hệ thống: không đổi gì, giao diện báo "Tối đa `limit` Cảnh riêng".
    case tooManyPrivateChannels(limit: Int)
}
