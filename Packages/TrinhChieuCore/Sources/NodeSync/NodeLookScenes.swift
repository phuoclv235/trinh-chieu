import CoreModel
import Foundation

/// Dựng cảnh của các kênh riêng (TM.8, `plans/giai-doan-2b/TM.8-bo-cuc-rieng.md` mục 3.2) ở máy chủ: với mỗi kênh, chép
/// `ShowState`, đặt `looks[target] = look` rồi gọi `SceneResolver.resolve` và lấy cảnh của vai gốc. Nội dung (trang,
/// phụ đề bật tắt, video, nguồn vào) luôn là của vai gốc, nên màn có Cảnh riêng không thể lệch trang với màn LED.
///
/// Không sửa `ShowState`, `ShowCommand`, định dạng tệp hay `RenderScene`: chỉ dùng API công khai sẵn có.
///
/// `@MainActor` vì `SceneResolver` là `@MainActor`. Mỗi kênh một `SceneResolver` riêng giữ suốt đời kênh (bộ dựng nhớ
/// lần phát video nền để giữ `playbackID` qua các trang, như bộ dựng của `ShowController`). Kênh thôi dùng thì bộ dựng
/// của nó bị bỏ. Tối đa ``NodeHub/maxPrivateChannels`` kênh mỗi lần.
///
/// Độ bền: Cảnh đầu ra không còn trong thư viện (đã xoá) thì trả cảnh của vai gốc kèm cờ ``Output/missingLook`` để
/// tầng ứng dụng báo cảnh báo nhẹ; không màn nào đen. Đóng băng hay tập dượt (`isFrozen`, `isRehearsal`) giữ cảnh đã
/// dựng lần trước của Đầu ra chính và Cửa sổ phát, như `ShowController` giữ cảnh đã phát của hai vai đó.
@MainActor public final class NodeLookScenes {
    /// Cảnh của một kênh riêng.
    public struct Output: Sendable, Equatable {
        public var channel: NodeChannel
        /// Cảnh của vai gốc theo Cảnh riêng; `revision` để 0 (``NodeHub/publish(lookScenes:now:)`` đếm riêng theo kênh).
        public var scene: RenderScene
        /// Cảnh đầu ra của kênh không còn: `scene` là cảnh của vai gốc. Tầng ứng dụng báo "Cảnh đầu ra của màn …
        /// không còn".
        public var missingLook: Bool

        public init(channel: NodeChannel, scene: RenderScene, missingLook: Bool) {
            self.channel = channel
            self.scene = scene
            self.missingLook = missingLook
        }
    }

    private var resolvers: [NodeChannel: SceneResolver] = [:]
    private var held: [NodeChannel: Output] = [:]
    private let log: any LogSink
    private let timeZone: TimeZone

    /// `log`, `timeZone` truyền cho từng `SceneResolver` (như bộ dựng chính).
    public init(log: any LogSink = NullLogSink(), timeZone: TimeZone = .current) {
        self.log = log
        self.timeZone = timeZone
    }

    /// Dựng cảnh cho các kênh riêng `channels` (kênh chung bị bỏ qua; quá ``NodeHub/maxPrivateChannels`` kênh thì lấy
    /// các kênh đầu theo thứ tự kênh). `videoRemaining`, `audioRemaining`: giây còn lại bộ dựng chính đang biết (thẻ
    /// `{{video}}`, `{{audio}}` của chữ động).
    public func render(
        channels: Set<NodeChannel>, state: ShowState, provider: any ShowContentProvider, now: Date,
        videoRemaining: Double? = nil, audioRemaining: Double? = nil
    ) -> [NodeChannel: Output] {
        let wanted = Array(channels.filter(\.isPrivate).sorted().prefix(NodeHub.maxPrivateChannels))
        let keep = Set(wanted)
        for channel in Array(resolvers.keys) where !keep.contains(channel) {
            resolvers[channel] = nil
            held[channel] = nil
        }
        let holds = state.isFrozen || state.isRehearsal
        var result: [NodeChannel: Output] = [:]
        for channel in wanted {
            if holds, channel.target != .stage, let previous = held[channel] {
                result[channel] = previous
                continue
            }
            let resolver = resolver(for: channel)
            resolver.videoRemaining = videoRemaining
            resolver.audioRemaining = audioRemaining
            let missing = !Self.lookExists(channel, provider: provider)
            var copy = state
            if !missing {
                copy.looks[channel.target] = channel.look
            }
            let publication = resolver.resolve(state: copy, provider: provider, now: now)
            var scene = NodeHub.scene(of: publication, channel.target)
            scene.revision = 0
            let output = Output(channel: channel, scene: scene, missingLook: missing)
            held[channel] = output
            result[channel] = output
        }
        return result
    }

    /// Vùng phụ đề kính mờ của kênh (TM.10 trên kênh riêng): vùng `captions` của Cảnh riêng trên khung vẽ của nó, qua
    /// `SceneResolver.captionPlacement`. `nil` khi Cảnh riêng không có vùng phụ đề hay vùng đó đang ẩn (không hiện).
    /// Kênh chung, hay Cảnh không còn (rơi về vai gốc): vùng của vai gốc.
    public func captionPlacement(
        for channel: NodeChannel, state: ShowState, provider: any ShowContentProvider
    ) -> NodeCaptions.Placement? {
        var copy = state
        if let look = channel.look, Self.lookExists(channel, provider: provider) {
            guard let region = Self.look(look, provider: provider)?.region(for: .captions), region.visible else {
                return nil
            }
            copy.looks[channel.target] = look
        }
        guard
            let placement = resolver(for: channel).captionPlacement(
                for: channel.target, state: copy, provider: provider)
        else {
            return nil
        }
        let result = NodeCaptions.Placement(frame: placement.frame, canvas: placement.canvas)
        return result.isUsable ? result : nil
    }

    /// Vùng phụ đề của mọi kênh riêng của Đầu ra chính trong `channels`, theo mã Cảnh (đầu vào
    /// ``NodeHub/setCaptions(_:lookPlacements:)``); Cảnh không có vùng phụ đề thì không có khoá.
    public func captionPlacements(
        channels: Set<NodeChannel>, state: ShowState, provider: any ShowContentProvider
    ) -> [UUID: NodeCaptions.Placement] {
        var result: [UUID: NodeCaptions.Placement] = [:]
        for channel in channels.sorted() where channel.target == .program {
            guard let look = channel.look else {
                continue
            }
            if let placement = captionPlacement(for: channel, state: state, provider: provider) {
                result[look] = placement
            }
        }
        return result
    }

    /// Cảnh đầu ra của kênh còn trong thư viện (hay là bố cục dựng sẵn). Kênh chung luôn "còn".
    public static func lookExists(_ channel: NodeChannel, provider: any ShowContentProvider) -> Bool {
        guard let id = channel.look else {
            return true
        }
        return look(id, provider: provider) != nil
    }

    private static func look(_ id: UUID, provider: any ShowContentProvider) -> OutputLook? {
        OutputLook.builtIn(id: id, canvas: .fullHD) ?? provider.look(id)
    }

    private func resolver(for channel: NodeChannel) -> SceneResolver {
        if let resolver = resolvers[channel] {
            return resolver
        }
        let resolver = SceneResolver(log: log, timeZone: timeZone)
        resolvers[channel] = resolver
        return resolver
    }
}
