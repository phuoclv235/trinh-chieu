import Foundation

/// Tiếng của video mờ dần khi video rời đầu ra chính (Phuoc báo 2026-12-11: xoá clip khỏi màn thì tiếng bị cắt ngang).
///
/// Lõi dựng hình so cảnh mới của vai chính với các video đang phát: video nào không còn trong cảnh thì tiếng của nó
/// mờ dần trong ``duration(for:)`` giây rồi mới tắt, kể cả khi hình đã cắt ngay. Hàm thuần, test được trên Linux.
public enum VideoAudioFade {
    /// Thời lượng mờ tối thiểu, bằng mặc định của ``ShowSettings/audioFadeDuration`` (lớp Âm thanh mờ ra 1,5 giây).
    public static let minimumDuration: Double = 1.5
    /// Thời lượng mờ tối đa: chuyển cảnh dài hơn thì tiếng vẫn tắt sau chừng này.
    public static let maximumDuration: Double = 4

    /// Giây mờ tiếng khi cảnh mới chuyển bằng `transition`: theo chuyển cảnh nếu dài hơn mức tối thiểu, để tiếng tắt
    /// cùng lúc hình mờ hết; cắt (hoặc thời lượng hỏng) thì mức tối thiểu.
    public static func duration(for transition: TransitionSpec) -> Double {
        let visual = transition.kind == .cut || !transition.duration.isFinite ? 0 : transition.duration
        return min(max(visual, minimumDuration), maximumDuration)
    }

    /// Hệ số âm lượng (0...1) sau `elapsed` giây của lần mờ dài `duration` giây. Đường cong bình phương: đầu mờ nhanh
    /// vừa phải, cuối êm về 0, không nghe "tụt bậc". Hết thời lượng (hoặc thời lượng hỏng) thì 0.
    public static func gain(elapsed: Double, duration: Double) -> Float {
        guard duration.isFinite, duration > 0, elapsed.isFinite else { return 0 }
        let progress = min(max(elapsed / duration, 0), 1)
        let remaining = 1 - progress
        return Float(remaining * remaining)
    }

    /// Mã lần phát (`playbackID`) của mọi video trong cảnh.
    public static func playbackIDs(in scene: RenderScene) -> Set<UUID> {
        var ids: Set<UUID> = []
        for layer in scene.layers {
            for item in layer.items {
                if case .video(let video, _, _) = item {
                    ids.insert(video.playbackID)
                }
            }
        }
        return ids
    }
}
