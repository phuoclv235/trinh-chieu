import CoreModel
import Foundation

extension AppEnvironment {
    /// Clip có tiếng đang phát thì tiếng gửi Zoom bỏ Trễ tiếng của camera (Phuoc chọn A, 2026-12-30): tiếng clip đi
    /// chung đường Wing với micro, còn hình clip gửi Zoom không trễ. Gọi sau mỗi lệnh (``send(_:)``); clip không lặp
    /// phát hết mà không có lệnh nào thì tự hẹn xét lại đúng lúc đó.
    func refreshClipAudioForZoom(now: Date = Date()) {
        let windows = clipAudioWindows()
        captureSources.clipAudioPlaying = ClipAudioActivity.isPlaying(windows, at: now)
        clipAudioRecheck?.cancel()
        clipAudioRecheck = nil
        guard let next = ClipAudioActivity.nextChange(windows, after: now) else { return }
        let wait = max(0.05, next.timeIntervalSince(now) + 0.05)
        clipAudioRecheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.refreshClipAudioForZoom()
        }
    }

    /// Các video đang ghim ở lớp Nền, Clip, Lớp phủ, kèm có ra tiếng không.
    private func clipAudioWindows() -> [ClipAudioActivity.Window] {
        guard let state = show?.state else { return [] }
        let silenced = state.mediaMuted || state.isRehearsal
        return transportInfos.compactMap { info -> ClipAudioActivity.Window? in
            guard info.isVideo else { return nil }
            let hasAudio = library?.media[info.mediaID]?.hasAudio != false
            return ClipAudioActivity.Window(
                startedAt: info.playback.startedAt, duration: info.playback.duration, loops: info.playback.loops,
                isPaused: info.isPaused, audible: hasAudio && !silenced)
        }
    }
}
