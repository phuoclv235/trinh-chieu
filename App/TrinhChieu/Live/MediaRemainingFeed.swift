import CoreModel
import Foundation

/// Thẻ chữ động `{{video}}`, `{{audio}}` (TD.5 PR 2): mỗi giây báo cho bộ dựng số giây còn lại của video đang lên
/// (Clip, rồi Nền, rồi Lớp phủ) và của bản nhạc ở lớp Âm thanh, tính từ mốc phát đã có trong trạng thái (không hỏi bộ
/// phát, không chặn gì). Không có gì phát thì báo `nil`: thẻ hiện rỗng. Bộ dựng chỉ dựng lại khi chuỗi thật sự đổi.
extension AppEnvironment {
    func startMediaRemainingFeed(resolver: SceneResolver) {
        mediaRemainingTask?.cancel()
        mediaRemainingTask = Task { @MainActor [weak self, weak resolver] in
            while !Task.isCancelled {
                guard let self, let resolver else { return }
                let remaining = self.mediaRemaining(now: Date())
                if resolver.videoRemaining != remaining.video {
                    resolver.videoRemaining = remaining.video
                }
                if resolver.audioRemaining != remaining.audio {
                    resolver.audioRemaining = remaining.audio
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Giây còn lại (làm tròn lên, để không đổi giữa hai nhịp) của video và nhạc đang phát.
    func mediaRemaining(now: Date) -> (video: Double?, audio: Double?) {
        guard let state = show?.state, !state.layers.isEmpty || state.audio != nil else { return (nil, nil) }
        let summary = LayerBarSummary(environment: self)
        let video = [summary.clip, summary.background, summary.overlay].compactMap { $0?.playback }.first
        func seconds(_ playback: LayerItem.Playback?) -> Double? {
            guard let playback, playback.duration > 0 else { return nil }
            return playback.progress(at: now).remaining.rounded(.up)
        }
        return (seconds(video), seconds(summary.audio?.playback))
    }
}
