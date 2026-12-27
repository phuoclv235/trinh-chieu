import Foundation

/// Thay đổi được Xem thử (T1.28, `⌥` bấm thẻ): media lên một lớp, hoặc Cảnh của một đầu ra.
public enum PreviewChange: Sendable, Hashable {
    /// Thẻ media ở ngăn Nền, Clip, Lớp phủ.
    case layerMedia(LayerKind, MediaID)
    /// Thẻ Cảnh.
    case look(OutputTarget, UUID)
}

/// Bản Xem thử của một đầu ra: cảnh dựng như sau khi bấm thẻ thật, nhưng LED không đổi.
public struct PreviewScene: Sendable, Equatable {
    /// Cảnh thử, mục video đã thay bằng ảnh cùng khung (ứng dụng cấp ảnh đại diện, ``videoStills``).
    public var scene: RenderScene
    /// Video trong cảnh thật ứng với từng ảnh thay: ứng dụng lấy khung đại diện của media đó.
    public var videoStills: Set<MediaID>
    /// Cảnh thử còn nguyên mục video, cho bộ dựng ngoài màn (`RenderEngine.renderOffscreen` tự lấy một khung tĩnh của
    /// video, không mở bộ giải mã chạy liên tục).
    public var sceneWithVideos: RenderScene
    /// `false` khi thay đổi không dựng được (media không có tệp, tệp âm thanh, lớp không ghim được, Cảnh không còn):
    /// cảnh thử là cảnh hiện tại.
    public var isApplied: Bool
}

extension SceneResolver {
    /// Cảnh của `target` nếu áp `change` lên `state`. Không đổi `state`, không chạy hành động, không ghi nhật ký (dựng
    /// bằng một bộ dựng riêng có nhật ký rỗng), không đổi bộ nhớ "media đã báo mất" của bộ dựng này. Đi đúng đường
    /// ``resolve(state:provider:now:)`` nên theo cùng luật với LED (vùng xem chính, Cảnh, phụ đề).
    public func previewScene(
        _ change: PreviewChange, target: OutputTarget, state: ShowState, provider: any ShowContentProvider, now: Date
    ) -> PreviewScene {
        var trial = state
        let applied = Self.apply(change, to: &trial, provider: provider, now: now)
        let resolver = SceneResolver(log: NullLogSink(), timeZone: calendar.timeZone)
        resolver.videoRemaining = videoRemaining
        resolver.audioRemaining = audioRemaining
        let publication = resolver.resolve(state: trial, provider: provider, now: now)
        let scene: RenderScene
        switch target {
        case .program: scene = publication.program
        case .broadcast: scene = publication.broadcast
        case .stage: scene = publication.stage
        }
        let (still, videos) = Self.replacingVideos(in: scene)
        return PreviewScene(scene: still, videoStills: videos, sceneWithVideos: scene, isApplied: applied)
    }

    /// Áp thay đổi lên bản sao trạng thái như lệnh thật (``ShowCommand/setLayerMedia(_:_:)``, ``ShowCommand/setLook(_:lookID:)``)
    /// làm với lớp hình. `false` khi lệnh thật sẽ bị bỏ qua.
    static func apply(
        _ change: PreviewChange, to state: inout ShowState, provider: any ShowContentProvider, now: Date
    ) -> Bool {
        switch change {
        case .layerMedia(let layer, let media):
            guard LayerKind.pinnable.contains(layer), let url = provider.mediaURL(media),
                let kind = MediaKind(fileExtension: url.pathExtension), kind != .audio
            else {
                return false
            }
            if case .media(media, _)? = state.layers[layer] {
                return true
            }
            if layer == .background, !state.isBackgroundPinned {
                state.backgroundUnderInput = state.layers[.background]
            }
            state.layers[layer] = .media(media, startedAt: now)
            state.releasedBackgroundOverride = nil
            // Cảnh đi kèm (T1.30) đổi cùng lúc với media, như lệnh thật.
            state.releaseAttachedLook(.layer(layer), isKnown: provider.hasLook)
            if let lookID = provider.attachedLook(of: media), provider.hasLook(lookID) {
                state.applyAttachedLook(lookID, owner: .layer(layer))
            }
            return true
        case .look(let target, let lookID):
            if target == .stage && lookID == StageLayout.promptLookID {
                state.looks[.stage] = nil
                return true
            }
            guard provider.hasLook(lookID) else {
                return false
            }
            state.looks[target] = lookID
            return true
        }
    }

    /// Thay mục video bằng ảnh cùng khung, cùng vùng cắt.
    static func replacingVideos(in scene: RenderScene) -> (RenderScene, Set<MediaID>) {
        var scene = scene
        var videos: Set<MediaID> = []
        for layer in scene.layers.indices {
            for item in scene.layers[layer].items.indices {
                if case .video(let video, let frame, let fit) = scene.layers[layer].items[item] {
                    videos.insert(video.media.id)
                    scene.layers[layer].items[item] = .image(video.media, frame: frame, fit: fit)
                }
            }
        }
        return (scene, videos)
    }
}
