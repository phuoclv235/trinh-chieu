import Foundation

/// Cảnh của một đầu ra đang đứng yên hay đang đổi (T1.16 mục 3): **định nghĩa duy nhất**, mọi biện pháp tiết kiệm
/// (nhịp giữ ấm chỉ đưa lại khung cũ, ô xem trước vẽ theo thay đổi, nhịp của Cửa sổ phát ở TR.7) hỏi cùng hàm này.
///
/// Cảnh đứng yên khi không có lý do nào trong ``Reason``. Hàm thuần: chỉ đọc cảnh và ``Context`` do bên gọi đưa vào,
/// không đọc đồng hồ hay trạng thái chung, nên test được hết các tổ hợp.
public enum SceneActivity {
    /// Lý do cảnh không đứng yên.
    public enum Reason: String, Sendable, Hashable, CaseIterable {
        /// Có video trên cảnh (đang phát hoặc giữ khung cuối đều tính: bên vẽ cần lấy khung mới).
        case video
        /// Có nguồn vào trực tiếp (cửa sổ Zoom, camera).
        case input
        /// Chuyển cảnh (hoà tan) chưa xong.
        case transition
        /// Có chữ động theo thời gian (đồng hồ, đếm ngược, thời gian còn lại).
        case timeText
        /// Phụ đề đang chạy trên đầu ra này.
        case captions
    }

    /// Những gì cảnh không tự nói ra, bên gọi tính từ trạng thái buổi nhóm.
    public struct Context: Sendable, Hashable {
        /// Số giây từ lúc cảnh này được đưa lên (để biết chuyển cảnh xong chưa). Âm coi như 0.
        public var sinceSceneChange: TimeInterval
        /// Nhịp nhanh nhất của chữ động trên cảnh (``SceneActivity/timeTextRefresh(in:)``), `nil` khi không có.
        public var timeTextRefresh: DynamicText.RefreshInterval?
        /// Phụ đề đang chạy và hiện trên đầu ra này.
        public var captionsLive: Bool
        /// Media là Nền chuyển động đứng yên (tốc độ 0, N7): ô video của chúng không làm cảnh động. Bên gọi tính từ
        /// ``GeneratedBackground/isStill`` (với Cửa sổ phát: cộng các nền có ``GeneratedBackground/stillOnBroadcast``),
        /// qua ``GeneratedBackground/stillMedia(in:target:provider:)``.
        public var stillGeneratedMedia: Set<MediaID>

        public init(
            sinceSceneChange: TimeInterval, timeTextRefresh: DynamicText.RefreshInterval? = nil,
            captionsLive: Bool = false, stillGeneratedMedia: Set<MediaID> = []
        ) {
            self.sinceSceneChange = sinceSceneChange
            self.timeTextRefresh = timeTextRefresh
            self.captionsLive = captionsLive
            self.stillGeneratedMedia = stillGeneratedMedia
        }
    }

    /// Mọi lý do làm cảnh không đứng yên.
    ///
    /// Chữ động tính cả nhịp phút (`{{clock}}` dạng `HH:mm`): chữ đổi đúng lúc sang phút, mà bên vẽ không biết trước
    /// lúc đó, nên coi là đứng yên thì có lúc đầu ra giữ giờ cũ. Cảnh có chữ động vẫn được vẽ theo nhịp giữ ấm như
    /// trước T1.16, chỉ không được hưởng các biện pháp "đứng yên".
    public static func reasons(scene: RenderScene, context: Context) -> Set<Reason> {
        var reasons: Set<Reason> = []
        for layer in scene.layers {
            for item in layer.items {
                switch item {
                case .video(let video, _, _):
                    if context.stillGeneratedMedia.contains(video.media.id) {
                        break
                    }
                    reasons.insert(.video)
                case .input:
                    reasons.insert(.input)
                case .color, .image, .text:
                    break
                }
            }
        }
        if transitionRunning(scene.transition, since: context.sinceSceneChange)
            || layerMotionRunning(scene, since: context.sinceSceneChange)
        {
            reasons.insert(.transition)
        }
        if context.timeTextRefresh != nil {
            reasons.insert(.timeText)
        }
        if context.captionsLive {
            reasons.insert(.captions)
        }
        return reasons
    }

    /// Cảnh đứng yên: không có lý do nào trong ``Reason``.
    public static func isStatic(scene: RenderScene, context: Context) -> Bool {
        reasons(scene: scene, context: context).isEmpty
    }

    /// Có chuyển động thật (video, nguồn vào, chuyển cảnh), khác với chữ đổi theo nhịp giây hay phụ đề.
    public static func hasMotion(_ reasons: Set<Reason>) -> Bool {
        !reasons.isDisjoint(with: [.video, .input, .transition])
    }

    /// Nhịp nhanh nhất của chữ động trong các chuỗi nguồn (chữ **trước** khi thay thẻ; `RenderScene` chỉ còn chữ
    /// đã thay nên không suy được từ cảnh).
    public static func timeTextRefresh(in texts: some Sequence<String>) -> DynamicText.RefreshInterval? {
        var fastest: DynamicText.RefreshInterval?
        for text in texts {
            guard let refresh = DynamicText.refreshInterval(text) else { continue }
            fastest = min(fastest ?? refresh, refresh)
            if fastest == .second { break }
        }
        return fastest
    }

    /// Chuyển cảnh còn chạy: không phải cắt, thời lượng dương, chưa hết thời lượng. Thời lượng không hữu hạn (dữ liệu
    /// hỏng) coi như cắt để cảnh không bao giờ kẹt ở trạng thái "đang đổi".
    /// Số dòng tối đa dùng để ước lượng thời gian hiệu ứng chữ (cảnh không giữ số dòng thật của trang).
    static let textMotionLineBound = 12

    /// L21: chuyển động riêng của lớp (TB.5) và hiệu ứng chữ (TE.1) chạy sau mỗi lần đổi cảnh, kể cả khi cả cảnh là
    /// `cut`: chưa hết thì cảnh chưa đứng yên.
    static func layerMotionRunning(_ scene: RenderScene, since: TimeInterval) -> Bool {
        let elapsed = since.isFinite ? max(0, since) : .infinity
        var window = 0.0
        for layer in scene.layers {
            if let motion = layer.motion { window = max(window, motion.duration) }
            if let text = layer.textMotion {
                window = max(
                    window,
                    TextMotionRun(motion: text, hasOutgoing: true).duration(
                        oldLines: textMotionLineBound, newLines: textMotionLineBound))
            }
        }
        return elapsed < window
    }

    static func transitionRunning(_ transition: TransitionSpec, since: TimeInterval) -> Bool {
        guard transition.kind != .cut, transition.duration.isFinite, transition.duration > 0 else { return false }
        let elapsed = since.isFinite ? max(0, since) : .infinity
        return elapsed < transition.duration
    }
}

extension GeneratedBackground {
    /// Nền chuyển động trên `scene` mà ``SceneActivity`` coi là đứng yên (N7): tốc độ 0, hoặc đứng yên trên Cửa sổ
    /// phát khi `target` là ``OutputTarget/broadcast``. Chỉ đọc bộ nhớ đệm của `provider`.
    @MainActor public static func stillMedia(
        in scene: RenderScene, target: OutputTarget, provider: any ShowContentProvider
    ) -> Set<MediaID> {
        var result: Set<MediaID> = []
        for layer in scene.layers {
            for item in layer.items {
                guard case .video(let video, _, _) = item, let spec = provider.generatedBackground(video.media.id)
                else {
                    continue
                }
                if spec.isStill || (target == .broadcast && spec.stillOnBroadcast) {
                    result.insert(video.media.id)
                }
            }
        }
        return result
    }
}
