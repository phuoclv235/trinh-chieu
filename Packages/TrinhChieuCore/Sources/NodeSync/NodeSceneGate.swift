import CoreModel
import Foundation

/// Cảnh máy con đem vẽ cho một kênh (vai gốc, Cảnh đầu ra riêng tuỳ chọn, TM.8).
public struct NodePresentedScene: Sendable, Equatable {
    public var target: OutputTarget
    /// Cảnh đầu ra riêng của kênh (TM.8); `nil` là kênh chung của `target`.
    public var look: UUID?
    public var epoch: UUID
    /// `revision` của cảnh thật mới nhất (máy chủ gửi).
    public var revision: UInt64
    /// Cảnh đem vẽ: cảnh thật, trừ các lớp trỏ tới media chưa có đã được thay bằng lớp cùng khe của cảnh đang vẽ.
    public var scene: RenderScene
    /// Media còn thiếu của cảnh thật, không trùng, theo thứ tự gặp.
    public var pendingMedia: [MediaID]
    /// Nguồn vào (Zoom, camera, cửa sổ) cảnh dùng mà máy con không có; cảnh không bị sửa vì chúng.
    public var unsupportedInputs: [InputSourceID]
    /// Cảnh đem vẽ là cảnh thật (không thiếu media nào).
    public var isComplete: Bool

    public init(
        target: OutputTarget,
        epoch: UUID,
        revision: UInt64,
        scene: RenderScene,
        pendingMedia: [MediaID],
        unsupportedInputs: [InputSourceID],
        isComplete: Bool,
        look: UUID? = nil
    ) {
        self.target = target
        self.look = look
        self.epoch = epoch
        self.revision = revision
        self.scene = scene
        self.pendingMedia = pendingMedia
        self.unsupportedInputs = unsupportedInputs
        self.isComplete = isComplete
    }

    /// Kênh của cảnh: màn nào được gán kênh này thì vẽ cảnh này.
    public var channel: NodeChannel { NodeChannel(target: target, look: look) }
}

/// Quyết định của `NodeSceneGate` cho một sự kiện `scene`.
public enum NodeSceneDecision: Sendable, Equatable {
    /// Vẽ cảnh này.
    case apply(NodePresentedScene)
    /// Trùng hoặc tới trễ: giữ cảnh đang vẽ.
    case dropStale
    /// Không giải mã được (khác phiên bản, tin hỏng): giữ cảnh đang vẽ, báo "khác phiên bản". Đầu ra đích có khi đọc
    /// được phần đầu.
    case incompatible(OutputTarget?)
    /// Máy con không được gán Đầu ra đích này.
    case unassigned
}

/// Khe của một lớp trong bộ trộn: `key` nếu có, không thì `kind` (giống cách bộ trộn ghép lớp cũ với lớp mới).
public enum NodeLayerSlot: Sendable, Hashable {
    case key(UUID)
    case kind(LayerKind)

    public init(_ layer: RenderLayer) {
        if let key = layer.key {
            self = .key(key)
        } else {
            self = .kind(layer.kind)
        }
    }
}

/// Cổng nhận cảnh phía máy con (giai đoạn 2b, mục 4.2). Thuần, giữ trạng thái cho mọi kênh được gán (TM.8: kênh chung
/// của từng Đầu ra đích, và kênh riêng có Cảnh đầu ra; mỗi kênh `revision` riêng).
///
/// Luật: `epoch` khác thì nhận và đếm `revision` lại cho mọi Đầu ra đích (máy chủ vừa mở lại; cảnh đang vẽ vẫn giữ
/// để thay lớp); cùng `epoch` mà `revision` không lớn hơn cảnh đã nhận thì bỏ; tin hỏng thì giữ cảnh, đếm; lớp trỏ
/// tới media chưa có thì lấy lớp cùng khe của cảnh đang vẽ (chưa có thì bỏ lớp), chữ không bao giờ chờ tệp. Không
/// ném lỗi.
public struct NodeSceneGate: Sendable {
    private struct TargetState: Sendable {
        /// `revision` lớn nhất đã nhận trong `epoch` hiện tại; `nil` sau khi đổi `epoch`.
        var lastRevision: UInt64?
        /// Cảnh thật mới nhất (để dựng lại khi media tới).
        var latest: RenderScene?
        var latestEpoch: UUID?
        /// Cảnh đang vẽ (có thể đã thay lớp).
        var presented: RenderScene?
        var pendingMedia: [MediaID] = []
        var unsupportedInputs: [InputSourceID] = []
    }

    private var states: [NodeChannel: TargetState] = [:]
    private var assigned: Set<NodeChannel> = []
    public private(set) var epoch: UUID?
    /// Số cảnh không giải mã được.
    public private(set) var incompatibleCount = 0
    /// Đầu ra đích mà cảnh mới nhất nhận được không giải mã nổi. Xoá khi đầu ra đó nhận được cảnh đọc được, hoặc khi
    /// `epoch` đổi: một tin hỏng lẻ không làm máy chủ báo "khác phiên bản" mãi.
    private var unreadableTargets: Set<NodeChannel> = []
    /// Có tin hỏng tới mức không đọc được cả Đầu ra đích; xoá khi nhận được bất kỳ cảnh đọc được nào.
    private var unreadableUnknown = false
    /// Nguồn vào đang có hình từ máy chủ (TM.9): mục `input` của chúng được vẽ như nguồn tại chỗ, không tính là thiếu.
    public private(set) var receivingInputs: Set<InputSourceID> = []
    /// Nguồn máy chủ đang tạm dừng vì đường yếu (TM.17): lớp giữ khung cuối, coi như đang có hình.
    public private(set) var pausedInputs: Set<InputSourceID> = []
    /// `applyAt` của cảnh đọc được gần nhất qua ``receive(_:hasMedia:)`` ("Đổi đồng khung", TM.7b); `nil` khi cảnh
    /// không có mốc hay không đọc được. `NodeClient` đưa vào ``NodeApplySchedule`` khi cổng trả `.apply`.
    public private(set) var lastApplyAt: Date?
    /// `sentAt` của cùng cảnh đó: mốc của máy con có độ trễ phát (TM.16).
    public private(set) var lastSentAt: Date?

    /// Số Đầu ra đích hiện đang kẹt ở cảnh không đọc được (trạng thái hiện tại, gửi trong báo cáo).
    public var unreadableSceneCount: Int { unreadableTargets.count + (unreadableUnknown ? 1 : 0) }

    public init(assignedTargets: Set<OutputTarget> = []) {
        assigned = Set(assignedTargets.map(NodeChannel.shared))
    }

    public init(assignedChannels: Set<NodeChannel>) {
        assigned = assignedChannels
    }

    /// Vai gốc của các kênh chung được gán.
    public var assignedTargets: Set<OutputTarget> { Set(assigned.filter { !$0.isPrivate }.map(\.target)) }

    /// Các kênh được gán (TM.8).
    public var assignedChannels: Set<NodeChannel> { assigned }

    /// Đổi các Đầu ra đích được gán (kênh chung). Xem ``setAssignedChannels(_:)``.
    public mutating func setAssignedTargets(_ targets: Set<OutputTarget>) {
        setAssignedChannels(Set(targets.map(NodeChannel.shared)))
    }

    /// Đổi các kênh được gán. Kênh bị gỡ thì bỏ cảnh và media đang chờ của nó, nhưng giữ `revision` đã nhận để gán lại
    /// không nhận cảnh cũ hơn; cảnh cùng `revision` gửi lại khi gán lại thì vẫn được nhận.
    public mutating func setAssignedChannels(_ channels: Set<NodeChannel>) {
        assigned = channels
        for target in Array(states.keys) where !channels.contains(target) {
            states[target]?.latest = nil
            states[target]?.latestEpoch = nil
            states[target]?.presented = nil
            states[target]?.pendingMedia = []
            states[target]?.unsupportedInputs = []
        }
    }

    /// Xét một sự kiện `scene` (phần `data` của SSE). `hasMedia` trả `true` khi tệp đã có trong bộ đệm của máy con.
    public mutating func receive(_ json: String, hasMedia: (MediaID) -> Bool) -> NodeSceneDecision {
        lastApplyAt = nil
        lastSentAt = nil
        guard let envelope = NodeCoding.decode(NodeSceneEnvelope.self, from: json) else {
            incompatibleCount += 1
            let header = NodeCoding.decode(NodeSceneHeader.self, from: json)
            if let header, header.epoch == epoch || epoch == nil {
                unreadableTargets.insert(header.channel)
            } else if header == nil {
                unreadableUnknown = true
            }
            return .incompatible(header?.target)
        }
        unreadableUnknown = false
        lastApplyAt = envelope.applyAt
        lastSentAt = envelope.sentAt
        if envelope.epoch != epoch {
            epoch = envelope.epoch
            unreadableTargets = []
            for target in Array(states.keys) {
                states[target]?.lastRevision = nil
            }
        }
        let target = envelope.channel
        unreadableTargets.remove(target)
        guard assigned.contains(target) else {
            return .unassigned
        }
        var state = states[target] ?? TargetState()
        let revision = envelope.scene.revision
        // Kênh vừa gán lại (chưa có cảnh đang vẽ) nhận lại đúng cảnh đã nhận: máy chủ gửi lại cảnh hiện tại khi gán
        // (`NodeHub.assignmentChanged`), cùng `revision` nếu cảnh chưa đổi. Vẫn bỏ cảnh cũ hơn (C3, dò lỗi 25/12).
        if let last = state.lastRevision, revision < last || (revision == last && state.presented != nil) {
            return .dropStale
        }
        state.lastRevision = revision
        state.latest = envelope.scene
        state.latestEpoch = envelope.epoch
        let presented = Self.present(envelope.scene, over: state.presented, hasMedia: hasMedia)
        state.presented = presented.scene
        state.pendingMedia = presented.pending
        state.unsupportedInputs = presented.inputs
        states[target] = state
        return .apply(Self.output(channel: target, epoch: envelope.epoch, state: state))
    }

    /// Một tệp media vừa tới. Với mỗi kênh đang chờ nó, dựng lại từ cảnh thật mới nhất (không lùi về cảnh cũ) và trả
    /// cảnh mới khi nó khác cảnh đang vẽ.
    public mutating func mediaArrived(_ id: MediaID, hasMedia: (MediaID) -> Bool) -> [NodePresentedScene] {
        var result: [NodePresentedScene] = []
        for target in assigned.sorted() {
            guard var state = states[target], state.pendingMedia.contains(id), let latest = state.latest,
                let latestEpoch = state.latestEpoch
            else {
                continue
            }
            let presented = Self.present(latest, over: state.presented, hasMedia: hasMedia)
            let changed = presented.scene != state.presented
            state.presented = presented.scene
            state.pendingMedia = presented.pending
            state.unsupportedInputs = presented.inputs
            states[target] = state
            if changed {
                result.append(Self.output(channel: target, epoch: latestEpoch, state: state))
            }
        }
        return result
    }

    /// `revision` của cảnh đang vẽ theo từng Đầu ra đích được gán, chỉ kênh chung (báo cáo `applied`: máy chủ so với
    /// `revision` của vai gốc; kênh riêng đếm `revision` riêng nên không vào đây).
    public var appliedRevisions: [OutputTarget: UInt64] {
        var result: [OutputTarget: UInt64] = [:]
        for (channel, state) in states where assigned.contains(channel) && !channel.isPrivate {
            if let presented = state.presented {
                result[channel.target] = presented.revision
            }
        }
        return result
    }

    /// `revision` của cảnh đang vẽ theo từng kênh được gán, kể cả kênh riêng (TM.8).
    public var appliedChannelRevisions: [NodeChannel: UInt64] {
        var result: [NodeChannel: UInt64] = [:]
        for (channel, state) in states where assigned.contains(channel) {
            if let presented = state.presented {
                result[channel] = presented.revision
            }
        }
        return result
    }

    /// Media còn thiếu của mọi Đầu ra đích, không trùng, xếp theo mã.
    public var missingMedia: [MediaID] {
        Self.merged(states.filter { assigned.contains($0.key) }.values.map(\.pendingMedia))
    }

    /// Nguồn vào máy con không có (không đang nhận hình từ máy chủ), của mọi Đầu ra đích, không trùng, xếp theo mã.
    public var unsupportedInputs: [InputSourceID] {
        sceneInputs.filter { !receivingInputs.contains($0) && !pausedInputs.contains($0) }
    }

    /// Mọi nguồn vào cảnh đang vẽ của các Đầu ra đích được gán dùng, không trùng, xếp theo mã (TM.9: máy con mở luồng
    /// chuyển tiếp cho các nguồn này).
    public var sceneInputs: [InputSourceID] {
        Self.merged(states.filter { assigned.contains($0.key) }.values.map(\.unsupportedInputs))
    }

    /// Đặt các nguồn đang nhận hình (TM.9). Mục `input` của chúng vẫn nằm nguyên trong cảnh (lõi dựng hình vẽ khi có
    /// khung, chưa có khung thì bỏ qua: lớp dưới lộ ra, không tô đen). `true` khi đổi.
    @discardableResult
    public mutating func setReceivingInputs(_ ids: Set<InputSourceID>) -> Bool {
        guard ids != receivingInputs else {
            return false
        }
        receivingInputs = ids
        return true
    }

    /// Đặt các nguồn máy chủ đang tạm dừng (TM.17).
    public mutating func setPausedInputs(_ ids: Set<InputSourceID>) {
        pausedInputs = ids
    }

    /// Dựng báo cáo gửi máy chủ từ cổng, đồng hồ và thông tin máy.
    public func makeReport(
        nodeID: NodeID,
        app: NodeAppInfo,
        displays: [NodeDisplay],
        missingFonts: [String] = [],
        clock: ClockEstimator? = nil,
        health: NodeHealthReport? = nil,
        media: NodeMediaReport? = nil
    ) -> NodeReport {
        NodeReport(
            nodeID: nodeID,
            app: app,
            epoch: epoch,
            applied: appliedRevisions,
            missingMedia: missingMedia,
            missingFonts: missingFonts,
            unsupportedInputs: unsupportedInputs,
            incompatibleScenes: unreadableSceneCount,
            displays: displays,
            clock: clock?.report,
            health: health,
            media: media
        )
    }

    // MARK: - Thay lớp thiếu media

    /// Media một lớp dùng (ảnh, video), theo thứ tự mục.
    static func mediaIDs(in layer: RenderLayer) -> [MediaID] {
        var ids: [MediaID] = []
        for item in layer.items {
            switch item {
            case .image(let media, _, _):
                ids.append(media.id)
            case .video(let video, _, _):
                ids.append(video.media.id)
            case .color, .text, .input:
                break
            }
        }
        return ids
    }

    static func inputIDs(in layer: RenderLayer) -> [InputSourceID] {
        var ids: [InputSourceID] = []
        for item in layer.items {
            if case .input(let input, _, _) = item {
                ids.append(input.id)
            }
        }
        return ids
    }

    /// Cảnh đem vẽ từ cảnh thật `scene`: lớp thiếu media lấy lớp cùng khe (cùng thứ tự trong khe) của `current`,
    /// không có thì bỏ. Thứ tự lớp, `transition`, `canvasSize`, `revision` theo cảnh thật.
    static func present(
        _ scene: RenderScene,
        over current: RenderScene?,
        hasMedia: (MediaID) -> Bool
    ) -> (scene: RenderScene, pending: [MediaID], inputs: [InputSourceID]) {
        var fallback: [NodeLayerSlot: [RenderLayer]] = [:]
        for layer in current?.layers ?? [] {
            fallback[NodeLayerSlot(layer), default: []].append(layer)
        }
        var seen: [NodeLayerSlot: Int] = [:]
        var layers: [RenderLayer] = []
        var pending: [MediaID] = []
        var inputs: [InputSourceID] = []
        for layer in scene.layers {
            let slot = NodeLayerSlot(layer)
            let index = seen[slot, default: 0]
            seen[slot] = index + 1
            for id in inputIDs(in: layer) where !inputs.contains(id) {
                inputs.append(id)
            }
            let missing = mediaIDs(in: layer).filter { !hasMedia($0) }
            guard !missing.isEmpty else {
                layers.append(layer)
                continue
            }
            for id in missing where !pending.contains(id) {
                pending.append(id)
            }
            if let candidates = fallback[slot], index < candidates.count {
                layers.append(candidates[index])
            }
        }
        var result = scene
        result.layers = layers
        return (result, pending, inputs)
    }

    private static func output(channel: NodeChannel, epoch: UUID, state: TargetState) -> NodePresentedScene {
        let scene = state.presented ?? RenderScene.empty(canvas: .fullHD)
        return NodePresentedScene(
            target: channel.target,
            epoch: epoch,
            revision: state.latest?.revision ?? scene.revision,
            scene: scene,
            pendingMedia: state.pendingMedia,
            unsupportedInputs: state.unsupportedInputs,
            isComplete: state.pendingMedia.isEmpty,
            look: channel.look
        )
    }

    private static func merged<T: Comparable & Hashable>(_ lists: [[T]]) -> [T] {
        var set = Set<T>()
        for list in lists {
            set.formUnion(list)
        }
        return set.sorted()
    }
}
