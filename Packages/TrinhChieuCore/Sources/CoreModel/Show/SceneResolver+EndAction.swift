import Foundation

/// Một lần phát video đang trên màn (T1.19): bộ phát báo hết theo `playbackID`, bộ điều khiển tra ở đây để biết video
/// đó nằm đâu và phải làm gì.
public struct LivePlayback: Sendable, Hashable {
    /// Nơi video chạy.
    public enum Place: Sendable, Hashable {
        /// Ghim vào Nền hoặc Lớp phủ từ khung Media, Bảng bấm nhanh hay hành động theo trang.
        case pinned(LayerKind)
        /// Nền theo trang; `origin` là mã trang (hoặc mẫu) đã đặt nền này.
        case pageBackground(origin: UUID)
        /// Phần tử video trong trang đang chiếu.
        case slideElement(UUID)
    }

    public var playbackID: UUID
    public var mediaID: MediaID
    public var place: Place
    /// Khi phát hết đang có hiệu lực. Nền và phần tử của trang chỉ có Lặp hoặc Dừng ở khung cuối (theo `loop`).
    public var endAction: EndAction
    /// Lúc lần phát bắt đầu.
    public var startedAt: Date

    public init(playbackID: UUID, mediaID: MediaID, place: Place, endAction: EndAction, startedAt: Date) {
        self.playbackID = playbackID
        self.mediaID = mediaID
        self.place = place
        self.endAction = endAction
        self.startedAt = startedAt
    }
}

extension LayerKind {
    /// Lớp nhận media ghim từ khung Media: Nền, Clip, Lớp phủ.
    public static let pinnable: [LayerKind] = [.background, .clip, .overlay]
}

extension SceneResolver {
    /// `playbackID` của video nền: băm từ nguồn, media và lúc bắt đầu (cùng khoá với bộ nhớ lần phát nền).
    nonisolated static func backgroundPlaybackID(origin: UUID, mediaID: MediaID, startedAt: Date) -> UUID {
        UUID(hashing: "background:\(origin.uuidString):\(mediaID.rawValue):\(stamp(startedAt))")
    }

    /// `playbackID` của video ghim vào `layer` lúc `since`, đúng như cảnh dựng ra.
    public nonisolated static func pinnedPlaybackID(_ id: MediaID, since: Date, layer: LayerKind) -> UUID {
        let origin = pinnedOrigin(id, since: since, layer: layer)
        guard layer == .background else {
            return origin
        }
        return backgroundPlaybackID(origin: origin, mediaID: id, startedAt: since)
    }

    /// `playbackID` của phần tử video `elementID` trong trang lên màn lúc `wentLiveAt`.
    nonisolated static func slideVideoPlaybackID(elementID: UUID, wentLiveAt: Date) -> UUID {
        UUID(hashing: "video:\(elementID.uuidString):\(stamp(wentLiveAt))")
    }

    /// Khi phát hết của media ghim ở `layer`: đổi ý tại chỗ của lớp, rồi thiết lập của media, rồi mặc định gợi ý.
    /// Thư viện không có thông tin media: mặc định của video chưa biết gì (Lặp, như trước T1.19).
    public static func pinnedEndAction(
        _ layer: LayerKind, media: MediaID, state: ShowState, provider: any ShowContentProvider
    ) -> EndAction {
        if let override = state.layerEndOverride[layer] {
            return override.normalized(for: media)
        }
        if let info = provider.mediaInfo(media) {
            return info.effectiveEndAction
        }
        return EndAction.suggested(kind: .video, duration: nil, hasAudio: nil)
    }

    /// Mọi video đang trên màn theo trạng thái: ghim ở Nền, Lớp phủ; nền theo trang; phần tử video của trang đang
    /// chiếu. `playbackID` của video ghim và của phần tử tính thẳng từ trạng thái; của nền theo trang lấy từ `scenes`
    /// (cảnh vừa dựng), vì bộ dựng giữ lần phát nền khi đổi trang cùng nền. Video không còn trên đĩa không có mặt.
    public static func livePlaybacks(
        state: ShowState, provider: any ShowContentProvider, scenes: [RenderScene]
    ) -> [LivePlayback] {
        var result: [LivePlayback] = []
        var pinnedIDs: Set<UUID> = []
        for layer in LayerKind.pinnable {
            guard case .media(let id, let since)? = state.layers[layer], let url = provider.mediaURL(id), isVideo(url)
            else {
                continue
            }
            let playbackID = pinnedPlaybackID(id, since: since, layer: layer)
            pinnedIDs.insert(playbackID)
            let action = pinnedEndAction(layer, media: id, state: state, provider: provider)
            result.append(
                LivePlayback(
                    playbackID: playbackID, mediaID: id, place: .pinned(layer), endAction: action, startedAt: since))
        }
        let page = state.isBackgroundPinned ? state.backgroundUnderInput : state.layers[.background]
        if case .background(let value, let origin)? = page, value.kind == .media, let id = value.mediaID,
            let url = provider.mediaURL(id), isVideo(url)
        {
            let action: EndAction = (value.loop ?? true) ? .loop : .hold
            var seen: Set<UUID> = []
            for scene in scenes {
                for layer in scene.layers where layer.kind == .background {
                    for case .video(let video, _, _) in layer.items
                    where video.media.id == id && !pinnedIDs.contains(video.playbackID) {
                        guard seen.insert(video.playbackID).inserted else {
                            continue
                        }
                        result.append(
                            LivePlayback(
                                playbackID: video.playbackID, mediaID: id, place: .pageBackground(origin: origin),
                                endAction: action, startedAt: video.startedAt))
                    }
                }
            }
        }
        guard case .slide(let slideID)? = state.layers[.slide], let live = state.live,
            let sequence = provider.sequence(for: live.source), let index = sequence.index(of: live),
            sequence.slides[index].slide.id == slideID
        else {
            return result
        }
        for case .video(let video) in sequence.slides[index].slide.elements {
            guard let url = provider.mediaURL(video.mediaID), isVideo(url) else {
                continue
            }
            let playbackID = slideVideoPlaybackID(elementID: video.id, wentLiveAt: live.wentLiveAt)
            result.append(
                LivePlayback(
                    playbackID: playbackID, mediaID: video.mediaID, place: .slideElement(video.id),
                    endAction: video.loop ? .loop : .hold, startedAt: live.wentLiveAt))
        }
        return result
    }

    /// "Video của trang" (tự sang trang khi video hết): video nền của chính trang đang chiếu nếu không lặp; không có
    /// thì phần tử video không lặp đầu tiên theo thứ tự lớp. `nil`: trang không có video như vậy.
    public static func pageVideo(in playbacks: [LivePlayback], slideID: UUID) -> LivePlayback? {
        let background = playbacks.first { playback in
            guard case .pageBackground(let origin) = playback.place else {
                return false
            }
            return origin == slideID && playback.endAction != .loop
        }
        if let background {
            return background
        }
        return playbacks.first { playback in
            guard case .slideElement = playback.place else {
                return false
            }
            return playback.endAction != .loop
        }
    }
}
