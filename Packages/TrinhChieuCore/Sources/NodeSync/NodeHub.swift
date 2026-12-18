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
    /// Cảnh đã phát lần trước theo Đầu ra đích, và giờ phát.
    private var published: [OutputTarget: (scene: RenderScene, sentAt: Date)] = [:]
    private var reports: [NodeID: NodeReport] = [:]
    private var lastHeard: [NodeID: Date] = [:]
    /// Danh sách cần có hiện tại (TM.3), bản JSON dựng sẵn và bảng tra theo mã.
    private var manifest: MediaManifest?
    private var manifestLine: String?
    private var manifestItems: [MediaID: MediaManifestItem] = [:]
    /// Tuỳ chọn chung cho mọi máy con (TM.7); `nil` khi máy chủ chưa đặt (không gửi `config`).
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
    private var inputsLine: String?

    /// `clock` chỉ dùng cho nhịp giữ kết nối của `SSEFanout`; giờ trong tin lấy từ tham số `now` của từng lời gọi.
    public init(
        masterID: UUID,
        masterName: String,
        epoch: UUID,
        limits: SSEFanout.Limits = SSEFanout.Limits(maxSubscribers: NodeHub.maxConnectionsPerNode),
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.masterID = masterID
        self.masterName = masterName
        self.epoch = epoch
        // Bộ đệm nối lại phải đủ chứa lời chào trọn: hello, assign, config, testPattern, ba cảnh, captions, inputs,
        // manifest.
        self.limits = SSEFanout.Limits(
            maxSubscribers: limits.maxSubscribers, maxQueue: limits.maxQueue, replay: max(limits.replay, 10),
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
        assignments[nodeID] = assignment
    }

    /// Nối luồng của một máy con. Nối mới (hoặc `Last-Event-ID` không dùng được) thì luồng bắt đầu bằng `hello`,
    /// `assign` rồi cảnh hiện tại của các Đầu ra đích được gán. Nối lại cùng `epoch` (`resumeEpoch`) với số còn trong
    /// bộ đệm thì nhận tiếp từ sau số đó. `nil` khi đã đủ `maxNodes` máy con (HTTP 503).
    public func subscribe(
        nodeID: NodeID,
        assignment: NodeAssignment,
        lastEventID: Int?,
        resumeEpoch: UUID?,
        now: Date
    ) async -> Subscription? {
        guard let fanout = fanout(for: nodeID) else {
            return nil
        }
        assignments[nodeID] = assignment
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
    /// gán đích đó. Không chờ máy con nào.
    public func publish(_ publication: ScenePublication, now: Date) async {
        for target in OutputTarget.allCases {
            let scene = Self.scene(of: publication, target)
            if let previous = published[target], previous.scene == scene {
                continue
            }
            published[target] = (scene, now)
            let envelope = NodeSceneEnvelope(epoch: epoch, target: target, scene: scene, sentAt: now)
            guard let data = NodeCoding.encodeLine(envelope) else {
                continue
            }
            for (nodeID, fanout) in fanouts where assignments[nodeID]?.targets.contains(target) == true {
                await fanout.publish(event: NodeEventName.scene, data: data)
            }
        }
    }

    /// Cảnh hiện tại của các Đầu ra đích máy con được gán (thân của `GET /node/scene`), theo thứ tự Đầu ra đích.
    public func currentScenes(for nodeID: NodeID) -> [NodeSceneEnvelope] {
        let targets = assignments[nodeID]?.targets ?? []
        return OutputTarget.allCases.compactMap { target in
            guard targets.contains(target), let entry = published[target] else {
                return nil
            }
            return NodeSceneEnvelope(epoch: epoch, target: target, scene: entry.scene, sentAt: entry.sentAt)
        }
    }

    /// Vai của máy con đổi (Cài đặt › Máy con): gửi `assign` và cảnh hiện tại của các Đầu ra đích mới được gán.
    public func assignmentChanged(nodeID: NodeID, assignment: NodeAssignment, now: Date) async {
        let before = assignments[nodeID]?.targets ?? []
        guard assignments[nodeID] != nil || assignments.count < Self.maxNodes else {
            return
        }
        assignments[nodeID] = assignment
        guard let fanout = fanouts[nodeID] else {
            return
        }
        if let data = NodeCoding.encodeLine(assignment) {
            await fanout.publish(event: NodeEventName.assign, data: data)
        }
        for target in OutputTarget.allCases where assignment.targets.contains(target) && !before.contains(target) {
            await publishCurrentScene(target, to: fanout)
        }
        // Vừa được gán Đầu ra chính: nhận phụ đề hiện tại sau cảnh. Mất vai thì máy con tự bỏ lớp phủ.
        if assignment.targets.contains(.program), !before.contains(.program) {
            await publishCurrentCaptions(to: fanout)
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
        return drained
    }

    /// Máy chủ thoát có chủ ý: mọi luồng nhận `bye` rồi đóng.
    public func shutdown() async {
        let data = NodeCoding.encodeLine(["reason": "shutdown"]) ?? "{}"
        for (nodeID, fanout) in fanouts {
            for listener in listeners[nodeID] ?? [] {
                await fanout.sendFinal(event: NodeEventName.bye, data: data, to: listener)
            }
        }
        listeners = [:]
    }

    // MARK: - Tuỳ chọn, Ảnh thử, vị trí video (TM.7)

    /// Tuỳ chọn chung ("Tiếng trên máy con", "Khi máy chủ thoát"). Khác lần trước thì mọi máy con đang nối nhận
    /// `config`; máy nối mới nhận trong lời chào.
    public func setOptions(_ options: NodeOptions) async {
        guard options != self.options else {
            return
        }
        self.options = options
        guard let data = NodeCoding.encodeLine(options) else {
            return
        }
        for fanout in fanouts.values {
            await fanout.publish(event: NodeEventName.config, data: data)
        }
    }

    public var currentOptions: NodeOptions? { options }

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
    public func setCaptions(_ next: NodeCaptions) async {
        guard next != captions, let line = NodeCoding.encodeLine(next) else {
            return
        }
        captions = next
        captionsLine = line
        for (nodeID, fanout) in fanouts where assignments[nodeID]?.targets.contains(.program) == true {
            await fanout.publish(event: NodeEventName.captions, data: line)
        }
    }

    /// Gói phụ đề mới nhất (đã đặt ít nhất một lần).
    public var currentCaptions: NodeCaptions? { captions }

    /// Gói phụ đề cho một máy con: chỉ khi nó được gán Đầu ra chính (thân `GET /node/scene`).
    public func currentCaptions(for nodeID: NodeID) -> NodeCaptions? {
        guard assignments[nodeID]?.targets.contains(.program) == true else {
            return nil
        }
        return captions
    }

    // MARK: - Chuyển tiếp Nguồn vào (TM.9)

    /// Các Nguồn vào máy chủ đang sẵn sàng chuyển tiếp. Trùng bản trước thì không phát; khác thì mọi máy con nhận
    /// `inputs` (thay cả danh sách); máy nối mới nhận trong lời chào, `GET /node/scene` trả kèm cho máy con nhận `resync`.
    public func setInputs(_ next: NodeInputs) async {
        guard next != inputs, let line = NodeCoding.encodeLine(next) else {
            return
        }
        inputs = next
        inputsLine = line
        for fanout in fanouts.values {
            await fanout.publish(event: NodeEventName.inputs, data: line)
        }
    }

    /// Danh sách nguồn chuyển tiếp mới nhất (đã đặt ít nhất một lần).
    public var currentInputs: NodeInputs? { inputs }

    /// Đầu ra đích mà ít nhất một máy con **đang có luồng mở** được gán: chỉ nguồn trong cảnh của các đích này mới cần
    /// chuyển tiếp (``NodeInputPlanner``).
    public var connectedTargets: Set<OutputTarget> {
        var result = Set<OutputTarget>()
        for (nodeID, ids) in listeners where !ids.isEmpty {
            result.formUnion(assignments[nodeID]?.targets ?? [])
        }
        return result
    }

    /// Cảnh đã phát gần nhất của các Đầu ra đích (cho ``NodeInputPlanner``).
    public func publishedScenes(for targets: Set<OutputTarget>) -> [RenderScene] {
        OutputTarget.allCases.filter { targets.contains($0) }.compactMap { published[$0]?.scene }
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

    // MARK: - Tình trạng

    /// Báo cáo của máy con (`POST /node/report`).
    public func record(report: NodeReport, now: Date) {
        guard reports[report.nodeID] != nil || reports.count < Self.maxNodes else {
            return
        }
        reports[report.nodeID] = report
        noteHeard(report.nodeID, now: now)
    }

    /// Vừa nghe được máy con (mọi yêu cầu có mã thiết bị đúng).
    public func noteHeard(_ nodeID: NodeID, now: Date) {
        guard lastHeard[nodeID] != nil || lastHeard.count < Self.maxNodes else {
            return
        }
        lastHeard[nodeID] = now
    }

    /// Tình trạng mọi máy con hub biết (đã `register`, đã nối, đã báo), xếp theo mã.
    public func statuses(now: Date) -> [NodeStatus] {
        let known = Set(assignments.keys).union(reports.keys).union(lastHeard.keys).union(listeners.keys)
        return known.sorted().map { status(of: $0, now: now) }
    }

    public func status(of nodeID: NodeID, now: Date) -> NodeStatus {
        let heard = lastHeard[nodeID]
        let health = NodeLinkHealth.health(
            secondsSinceLastHeard: heard.map { now.timeIntervalSince($0) } ?? .infinity)
        let report = reports[nodeID]
        var behind: [OutputTarget: UInt64] = [:]
        var epochMismatch = false
        if let report {
            if report.epoch == epoch {
                for target in assignments[nodeID]?.targets ?? [] {
                    guard let sent = published[target]?.scene.revision else {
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
            report: report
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
        await fanout.setSnapshot(resyncJSON)
        let hello = NodeHello(masterID: masterID, masterName: masterName, epoch: epoch, now: now)
        if let data = NodeCoding.encodeLine(hello) {
            await fanout.publish(event: NodeEventName.hello, data: data)
        }
        if let data = NodeCoding.encodeLine(assignment) {
            await fanout.publish(event: NodeEventName.assign, data: data)
        }
        // TM.7: chỉ khi máy chủ đã đặt (bản mô phỏng không đặt, lời chào giữ như cũ).
        if let options, let data = NodeCoding.encodeLine(options) {
            await fanout.publish(event: NodeEventName.config, data: data)
        }
        if let pattern = testPatterns[nodeID], let data = NodeCoding.encodeLine(pattern) {
            await fanout.publish(event: NodeEventName.testPattern, data: data)
        }
        for target in OutputTarget.allCases where assignment.targets.contains(target) {
            await publishCurrentScene(target, to: fanout)
        }
        // TM.10: phụ đề sau cảnh, chỉ khi đã từng đặt và máy con có Đầu ra chính.
        if assignment.targets.contains(.program) {
            await publishCurrentCaptions(to: fanout)
        }
        // TM.9: nguồn chuyển tiếp, chỉ khi máy chủ đã từng đặt.
        if let inputsLine {
            await fanout.publish(event: NodeEventName.inputs, data: inputsLine)
        }
        // Đã có Danh sách cần có thì báo luôn phiên bản, máy con khỏi đoán.
        await publishManifestNotice(to: fanout)
    }

    private func publishManifestNotice(to fanout: SSEFanout) async {
        guard let manifest, let data = NodeCoding.encodeLine(NodeManifestNotice(version: manifest.version)) else {
            return
        }
        await fanout.publish(event: NodeEventName.manifest, data: data)
    }

    private func publishCurrentCaptions(to fanout: SSEFanout) async {
        guard let captionsLine else {
            return
        }
        await fanout.publish(event: NodeEventName.captions, data: captionsLine)
    }

    private func publishCurrentScene(_ target: OutputTarget, to fanout: SSEFanout) async {
        guard let entry = published[target] else {
            return
        }
        let envelope = NodeSceneEnvelope(epoch: epoch, target: target, scene: entry.scene, sentAt: entry.sentAt)
        if let data = NodeCoding.encodeLine(envelope) {
            await fanout.publish(event: NodeEventName.scene, data: data)
        }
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

    public init(epoch: UUID, scene: String = "/node/scene") {
        self.epoch = epoch
        self.scene = scene
    }
}

/// Thân sự kiện `manifest`: Danh sách cần có vừa đổi, lấy lại bằng `GET /node/manifest`.
public struct NodeManifestNotice: Sendable, Hashable, Codable {
    public var version: UInt64

    public init(version: UInt64) {
        self.version = version
    }
}
