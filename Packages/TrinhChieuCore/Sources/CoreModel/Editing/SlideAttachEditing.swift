import Foundation

/// Thứ gắn lên một trang từ màn Trực tiếp (T1.29): nền riêng của trang, hoặc một hành động khi trang lên màn.
public enum SlideAttachment: Hashable, Sendable {
    /// Nền riêng của trang (`Slide.background`): chỉ trang đó, trang sau về nền mẫu.
    case ownBackground(MediaID, kind: MediaKind)
    /// Hành động khi trang lên màn (`Slide.actions`).
    case action(SlideAction)

    /// Nền riêng: đổi hình của trang (hành động chỉ chạy khi trang lên màn).
    public var isOwnBackground: Bool {
        if case .ownBackground = self { return true }
        return false
    }

    /// Thẻ thả lên thẻ trang (bảng mục 4.1 của đặc tả): thẻ Nền là nền riêng, giữ `⌥` là hành động ghim nền; thẻ Lớp
    /// phủ, Âm thanh, Cảnh, Cảnh đèn là hành động. `mediaKind` là loại của media thẻ Nền (ảnh hay video).
    public static func from(
        _ attachment: ItemActionsEditing.Attachment, mediaKind: MediaKind = .image, holdsOption: Bool = false
    ) -> SlideAttachment {
        switch attachment {
        case .layerMedia(.background, let media):
            return holdsOption ? .action(.setLayerMedia(.background, media)) : .ownBackground(media, kind: mediaKind)
        case .layerMedia(let layer, let media):
            return .action(.setLayerMedia(layer, media))
        case .audio(let media):
            return .action(.playAudio(media, loop: false))
        case .look(let lookID):
            return .action(.setLook(.program, lookID: lookID))
        case .lightScene(let scene):
            return .action(.runLightScene(scene.id, fade: nil))
        }
    }
}

/// Gắn, gỡ nền riêng và hành động của một trang (T1.29). Hàm thuần trên `Slide`; đường lưu (thư viện hay bản nháp) do
/// ``DraftPolicy`` và ``LiveEditImpact`` chọn.
public enum SlideAttachEditing {
    /// Gắn `attachment` vào trang. Cùng loại, cùng lớp thì thay (thả lại là đổi, không chồng): một nền ghim, một lớp
    /// phủ, một bản nhạc, một Cảnh mỗi đầu ra, một Cảnh đèn nền. Cảnh đèn chồng đã có thì giữ. `false` khi đã đủ
    /// ``SlideAction/maxPerSlide`` hành động, khi hành động không dùng được, hoặc (có `provider`) khi media hay Cảnh
    /// không còn.
    @MainActor @discardableResult
    public static func attach(
        _ attachment: SlideAttachment, to slide: inout Slide, lights: LightSceneDirectory = .unavailable,
        provider: (any ShowContentProvider)? = nil
    ) -> Bool {
        if let provider, !isAvailable(attachment, provider: provider, lights: lights) {
            return false
        }
        return attach(attachment, to: &slide, lights: lights)
    }

    /// Như trên, không kiểm thư viện.
    @discardableResult
    public static func attach(
        _ attachment: SlideAttachment, to slide: inout Slide, lights: LightSceneDirectory = .unavailable
    ) -> Bool {
        switch attachment {
        case .ownBackground(let media, let kind):
            switch kind {
            case .video:
                slide.background = .media(media, loop: true, muted: true)
            case .image:
                slide.background = SlideBackground(kind: .media, mediaID: media)
            case .audio:
                return false
            }
            return true
        case .action(let action):
            guard action.validated == action else {
                return false
            }
            var actions = slide.actions
            if case .runLightScene(let id, _) = action, lights.scene(id)?.isOverlay == true {
                if actions.contains(action) || actions.contains(where: { isSameLightScene($0, id) }) {
                    return true
                }
            } else {
                actions.removeAll { replaces(action, $0, lights: lights) }
            }
            actions.append(action)
            guard actions.count <= SlideAction.maxPerSlide else {
                return false
            }
            slide.setActions(actions)
            return true
        }
    }

    /// Gỡ nền riêng: trang về nền mẫu. `false` khi trang không có nền riêng.
    @discardableResult
    public static func detachBackground(from slide: inout Slide) -> Bool {
        guard slide.background.kind != .none else {
            return false
        }
        slide.background = .none
        return true
    }

    /// Gỡ hành động ở `index`. `false` khi chỉ số ngoài khoảng.
    @discardableResult
    public static func detach(actionAt index: Int, from slide: inout Slide) -> Bool {
        var actions = slide.actions
        guard actions.indices.contains(index) else {
            return false
        }
        actions.remove(at: index)
        slide.setActions(actions)
        return true
    }

    /// Sửa trang `slideID` trong bài. `false` khi bài không có trang đó hoặc `body` trả `false`.
    @discardableResult
    public static func edit(
        slide slideID: UUID, in presentation: inout Presentation, _ body: (inout Slide) -> Bool
    ) -> Bool {
        for group in presentation.groups.indices {
            if let index = presentation.groups[group].slides.firstIndex(where: { $0.id == slideID }) {
                return body(&presentation.groups[group].slides[index])
            }
        }
        return false
    }

    /// Media, Cảnh, Cảnh đèn của `attachment` còn dùng được.
    @MainActor public static func isAvailable(
        _ attachment: SlideAttachment, provider: any ShowContentProvider, lights: LightSceneDirectory
    ) -> Bool {
        switch attachment {
        case .ownBackground(let media, _):
            return provider.mediaURL(media) != nil
        case .action(.setLayerMedia(_, let media?)), .action(.playAudio(let media, _)):
            return provider.mediaURL(media) != nil
        case .action(.setLook(_, let lookID)):
            // Kể cả Cảnh dựng sẵn: `look(_:)` chỉ có Cảnh tự tạo, nên trước đây thả Cảnh dựng sẵn lên trang bị bỏ qua.
            return provider.hasLook(lookID)
        case .action(.runLightScene(let id, _)):
            return lights.scene(id) != nil
        case .action:
            return true
        }
    }

    /// `new` thay `old` khi cùng loại, cùng lớp.
    static func replaces(_ new: SlideAction, _ old: SlideAction, lights: LightSceneDirectory) -> Bool {
        switch (new, old) {
        case (.setLayerMedia(let a, _), .setLayerMedia(let b, _)):
            return a == b
        case (.playAudio, .playAudio):
            return true
        case (.setLook(let a, _), .setLook(let b, _)):
            return a == b
        case (.runLightScene, .runLightScene(let id, _)):
            // Cảnh đèn nền thay cảnh nền cũ; cảnh chồng cũ giữ. Cảnh không có trong danh mục coi như cảnh nền.
            return lights.scene(id)?.isOverlay != true
        default:
            return false
        }
    }

    private static func isSameLightScene(_ action: SlideAction, _ id: UUID) -> Bool {
        if case .runLightScene(id, _) = action { return true }
        return false
    }
}

/// Thay đổi một bài có làm đổi hình đang chiếu không (T1.29, ``DraftPolicy/route(mode:isOnAir:hasDraft:changesLiveOutput:)``).
public enum LiveEditImpact {
    /// `true` khi nền hay phần tử của một trang đang được ``ShowState/live`` hoặc ``ShowState/layers`` trỏ tới bị đổi,
    /// hay trang đó bị xoá. Chỉ đổi `actions` thì luôn `false`: hành động không chạy lại khi nội dung đổi.
    public static func changesLiveOutput(old: [Slide], new: [Slide], state: ShowState) -> Bool {
        let shown = shownSlideIDs(state)
        guard !shown.isEmpty else {
            return false
        }
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in shown {
            guard let was = before[id] else {
                continue
            }
            guard let now = after[id] else {
                return true
            }
            if was.background != now.background || was.elements != now.elements {
                return true
            }
        }
        return false
    }

    /// Như trên, cho cả bài.
    public static func changesLiveOutput(old: Presentation, new: Presentation, state: ShowState) -> Bool {
        changesLiveOutput(
            old: old.groups.flatMap(\.slides), new: new.groups.flatMap(\.slides), state: state)
    }

    /// Mã các trang đang hiện: trang đang chiếu, lớp chữ, nền theo trang (kể cả nền nằm dưới nguồn, media ghim).
    static func shownSlideIDs(_ state: ShowState) -> Set<UUID> {
        var ids: Set<UUID> = []
        if let live = state.live {
            ids.insert(live.slideID)
        }
        for layer in state.layers.values {
            switch layer {
            case .slide(let id): ids.insert(id)
            case .background(_, let origin): ids.insert(origin)
            default: break
            }
        }
        if case .background(_, let origin)? = state.backgroundUnderInput {
            ids.insert(origin)
        }
        return ids
    }
}
