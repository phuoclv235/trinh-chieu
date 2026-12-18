import CoreModel
import Foundation
import SwiftUI

// Nhịp trang ở màn Trực tiếp (TA.6 PR 3, mẫu `design/live-follow.html` trạng thái mặc định và "paused"). Nhịp không bao
// giờ tự bật trừ khi bạn bật "Tự chuyển trang theo nhịp đã ghi" ở Cài đặt › Trực tiếp: người trực bấm "Theo nhịp".
// Bấm tay bất kỳ là dừng (lõi gọi `noteManual`); "Theo lại nhịp" (`⌥N`) nhảy về đúng trang theo vị trí bản nhạc.

extension AppEnvironment {
    /// Khoá nhớ công tắc "Tự chuyển trang theo nhịp đã ghi" (mặc định tắt).
    static let followPageTimingKey = "live.followPageTiming"

    static var storedFollowPageTiming: Bool {
        UserDefaults.standard.bool(forKey: followPageTimingKey)
    }

    func setFollowPageTiming(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.followPageTimingKey)
        show?.updateSettings(showSettings)
    }
}

/// Trạng thái nhịp của một bộ trình chiếu ở thanh trên lưới, tách riêng để test.
enum PageTimingStripState: Equatable {
    /// Bài không có nhịp: không hiện gì.
    case none
    /// Có nhịp, chưa theo. `ready`: bản nhạc của nhịp đang phát nên bấm được "Theo nhịp".
    case available(trackID: UUID, ready: Bool, missingMedia: Bool)
    case following
    case paused
    /// Hơn nửa số mốc trỏ tới trang đã xoá.
    case stale

    static func make(
        presentationID: UUID, run: PageTimingRun?, tracks: [PageTimingTrack], audio: AudioLayerState?,
        hasMedia: (PageTimingTrack) -> Bool
    ) -> PageTimingStripState {
        if let run, run.presentationID == presentationID {
            switch run.player.status {
            case .following, .finished: return .following
            case .pausedByUser: return .paused
            case .stale: return .stale
            }
        }
        guard !tracks.isEmpty else { return .none }
        // Bản nhạc đang phát khớp nhịp nào thì chọn nhịp đó; không thì nhịp mới ghi nhất.
        let playing = audio.flatMap { audio in audio.fadeOutUntil == nil ? audio.mediaID : nil }
        let track = tracks.first { $0.mediaID == playing } ?? tracks[0]
        return .available(trackID: track.id, ready: track.mediaID == playing, missingMedia: !hasMedia(track))
    }
}

/// Dải nhỏ cuối thanh trên lưới: "Theo nhịp" / "Tự chuyển theo nhịp" / "Đã dừng nhịp… Theo lại nhịp".
struct PageTimingStrip: View {
    let presentationID: UUID
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let state = currentState
        Group {
            switch state {
            case .none:
                EmptyView()
            case .available(let trackID, let ready, let missingMedia):
                Button {
                    environment.send(.setPageTiming(trackID: trackID))
                } label: {
                    Label {
                        Text(verbatim: "Theo nhịp")
                    } icon: {
                        Image(systemName: "metronome")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(!ready)
                .help(
                    Text(
                        verbatim: missingMedia
                            ? "Thiếu bản nhạc của nhịp trong thư viện"
                            : ready
                                ? "Tự chuyển trang theo nhịp đã ghi. Bấm tay bất kỳ là dừng."
                                : "Phát bản nhạc của nhịp ở lớp Âm thanh trước"))
            case .following:
                HStack(spacing: 6) {
                    Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(Palette.accent)
                    Text(verbatim: "Tự chuyển theo nhịp")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text2)
                        .fixedSize()
                    IconButton(systemImage: "pause.fill", label: "Dừng nhịp", small: true) {
                        environment.send(.setPageTiming(trackID: nil))
                    }
                }
                .help(Text(verbatim: "Bấm phím bất kỳ để dừng nhịp"))
                .accessibilityElement(children: .contain)
            case .paused:
                HStack(spacing: 6) {
                    Image(systemName: "pause.circle").font(.system(size: 11)).foregroundStyle(Palette.text3)
                    Text(verbatim: "Đã dừng nhịp vì bạn bấm tay")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .fixedSize()
                    Button {
                        environment.send(.resumePageTiming)
                    } label: {
                        Text(verbatim: "Theo lại nhịp")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .keyboardShortcut("n", modifiers: .option)
                    .help(Text(verbatim: "Theo lại nhịp đã ghi từ vị trí bản nhạc (⌥N)"))
                }
            case .stale:
                Text(verbatim: "Nhịp cũ: nhiều trang đã đổi, cần ghi lại")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .fixedSize()
            }
        }
        // Lõi chỉ xét nhịp mỗi giây; khi đang theo thì gọi 10 lần mỗi giây để chữ lên sát tiếng hát.
        .task(id: isRunning) {
            guard isRunning else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let show = environment.show, show.state.pageTiming != nil else { return }
                show.tickPageTiming()
            }
        }
    }

    private var isRunning: Bool {
        environment.show?.state.pageTiming?.presentationID == presentationID
    }

    private var currentState: PageTimingStripState {
        guard let library = environment.library else { return .none }
        return PageTimingStripState.make(
            presentationID: presentationID, run: environment.show?.state.pageTiming,
            tracks: library.pageTimings(for: presentationID), audio: environment.show?.state.audio,
            hasMedia: { library.pageTimingHasMedia($0) })
    }
}
