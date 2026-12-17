import Foundation

/// Bộ chạy Mốc trên video (N3b, ĐC10) của `ShowController`: theo dõi từng lần phát video ghim ở lớp Nền, Clip, Lớp
/// phủ, mỗi nhịp tính mốc tới hạn và trả việc cần làm. Thuần (không đồng hồ, không đọc thư viện), test bằng trạng thái
/// và thời điểm giả.
///
/// Luật (đặc tả N3 mục B2):
/// - Chỉ phát tự nhiên đi qua mốc mới chạy mốc. Tua nhảy qua mốc không chạy; tua lùi về trước mốc thì mốc sẵn sàng lại.
/// - Đang tạm dừng: không mốc nào chạy. Lần phát đã hết hoặc hỏng (`ShowState.endedPlaybacks`): không chạy.
/// - Không vào `ShowState`, không vào Sổ trạng thái: khôi phục sau crash thì bộ theo dõi bắt đầu từ vị trí hiện tại, các
///   mốc trước đó coi như đã qua (không gửi lại lời nhắn cũ).
struct MediaCueRunner {
    /// Thông tin mốc của một media: mốc, thời lượng, có lặp không.
    struct MediaCues {
        var cues: [MediaCue]
        var duration: Double?
        var loops: Bool
    }

    /// Một việc tới hạn.
    struct Firing: Equatable {
        var layer: LayerKind
        var mediaID: MediaID
        var cue: MediaCue
    }

    private struct Tracker {
        var playbackID: UUID
        var last: Double
        var seekID: UUID?
    }

    /// Lần phát mới mà vị trí đầu tiên thấy được còn trong chừng này giây thì coi là vừa bắt đầu: mốc từ 0 vẫn chạy.
    static let freshStartWindow: Double = 1.5

    private var trackers: [LayerKind: Tracker] = [:]
    /// Lời nhắn do mốc gửi và lúc tự xoá.
    private(set) var message: (text: String, clearAt: Date)?

    /// Bước một nhịp: trả các mốc tới hạn theo thứ tự thời điểm, lớp theo thứ tự Nền, Clip, Lớp phủ.
    mutating func step(state: ShowState, now: Date, cues lookup: (MediaID) -> MediaCues?) -> [Firing] {
        var firings: [Firing] = []
        var seen: Set<LayerKind> = []
        for layer in LayerKind.pinnable {
            guard case .media(let mediaID, let since)? = state.layers[layer],
                let position = state.pinnedPosition(layer, at: now), position.isFinite
            else {
                continue
            }
            seen.insert(layer)
            let playbackID = SceneResolver.pinnedPlaybackID(mediaID, since: since, layer: layer)
            let transport = state.transport(of: layer)
            guard var tracker = trackers[layer], tracker.playbackID == playbackID else {
                // Lần phát mới, hoặc vừa khôi phục giữa clip.
                let last = position <= Self.freshStartWindow ? -0.001 : position
                trackers[layer] = Tracker(playbackID: playbackID, last: last, seekID: transport?.seekID)
                if last < 0, let info = lookup(mediaID) {
                    firings += due(info, layer: layer, mediaID: mediaID, from: last, to: position, state: state)
                    trackers[layer]?.last = position
                }
                continue
            }
            defer { trackers[layer] = tracker }
            if transport?.seekID != tracker.seekID {
                // Tua: không chạy mốc nhảy qua; vị trí mới là mốc xuất phát.
                tracker.seekID = transport?.seekID
                tracker.last = position
                continue
            }
            if transport?.isPaused == true || position <= tracker.last {
                tracker.last = position
                continue
            }
            if let info = lookup(mediaID) {
                firings += due(
                    info, layer: layer, mediaID: mediaID, from: tracker.last, to: position, state: state)
            }
            tracker.last = position
        }
        for layer in trackers.keys where !seen.contains(layer) {
            trackers[layer] = nil
        }
        return firings
    }

    private func due(
        _ info: MediaCues, layer: LayerKind, mediaID: MediaID, from: Double, to: Double, state: ShowState
    ) -> [Firing] {
        guard let tracker = trackers[layer], !state.endedPlaybacks.contains(tracker.playbackID) else { return [] }
        let resolved = MediaCueSchedule.resolved(info.cues, duration: info.duration)
        let loop = info.loops ? info.duration : nil
        return MediaCueSchedule.due(resolved, from: from, to: to, loopLength: loop).map {
            Firing(layer: layer, mediaID: mediaID, cue: $0.cue)
        }
    }

    /// Ghi lời nhắn vừa gửi để tự xoá sau `hold` giây.
    mutating func noteMessage(_ text: String, hold: Double, now: Date) {
        message = (text, now.addingTimeInterval(hold))
    }

    /// Lời nhắn của mốc đã hết hạn: trả `true` khi lời nhắn trên màn hình nhắc **vẫn là** lời nhắn đó (cần xoá).
    /// Người trực đã gõ lời nhắn khác thì bỏ, không xoá.
    mutating func messageExpired(state: ShowState, now: Date) -> Bool {
        guard let message, message.clearAt <= now else { return false }
        self.message = nil
        return state.stageMessage == message.text
    }
}
