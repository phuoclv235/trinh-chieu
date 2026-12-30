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
    /// Đầu khung hẹp: nút "Theo nhịp" chỉ còn biểu tượng, câu trạng thái dài về biểu tượng có chú giải.
    var compact = false
    /// Đầu khung hẹp gom nút "Theo nhịp" vào menu "…" (``PageTimingMenuItem``): ở đây chỉ hiện khi đang theo hay đã dừng.
    var hidesAvailable = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let state = currentState
        Group {
            switch state {
            case .none:
                EmptyView()
            case .available where hidesAvailable:
                EmptyView()
            case .available(let trackID, let ready, let missingMedia):
                Button {
                    environment.send(.setPageTiming(trackID: trackID))
                } label: {
                    if compact {
                        Image(systemName: "metronome")
                            .accessibilityLabel(Text("Theo nhịp"))
                    } else {
                        Label {
                            Text("Theo nhịp")
                        } icon: {
                            Image(systemName: "metronome")
                        }
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(!ready)
                .help(
                    Text(
                        verbatim: missingMedia
                            ? String(localized: "Thiếu bản nhạc của nhịp trong thư viện")
                            : ready
                                ? String(localized: "Tự chuyển trang theo nhịp đã ghi. Bấm tay bất kỳ là dừng.")
                                : String(localized: "Phát bản nhạc của nhịp ở lớp Âm thanh trước")))
            case .following:
                HStack(spacing: 6) {
                    Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(Palette.accent)
                    if !compact {
                        Text("Tự chuyển theo nhịp")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text2)
                            .fixedSize()
                    }
                    if !compact {
                        UpcomingPageBar()
                    }
                    IconButton(systemImage: "pause.fill", label: "Dừng nhịp", small: true) {
                        environment.send(.setPageTiming(trackID: nil))
                    }
                }
                .help(Text("Bấm phím bất kỳ để dừng nhịp"))
                .accessibilityElement(children: .contain)
            case .paused:
                HStack(spacing: 6) {
                    Image(systemName: "pause.circle").font(.system(size: 11)).foregroundStyle(Palette.text3)
                    if !compact {
                        Text("Đã dừng nhịp vì bạn bấm tay")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                            .fixedSize()
                    }
                    Button {
                        environment.send(.resumePageTiming)
                    } label: {
                        Text("Theo lại nhịp")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .keyboardShortcut("n", modifiers: .option)
                    .help(Text("Theo lại nhịp đã ghi từ vị trí bản nhạc (⌥N)"))
                }
            case .stale:
                if compact {
                    Image(systemName: "metronome")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.text3)
                        .help(Text("Nhịp cũ: nhiều trang đã đổi, cần ghi lại"))
                        .accessibilityLabel(Text("Nhịp cũ: nhiều trang đã đổi, cần ghi lại"))
                } else {
                    Text("Nhịp cũ: nhiều trang đã đổi, cần ghi lại")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .fixedSize()
                }
            }
        }
    }

    private var currentState: PageTimingStripState {
        Self.state(presentationID: presentationID, environment: environment)
    }

    static func state(presentationID: UUID, environment: AppEnvironment) -> PageTimingStripState {
        guard let library = environment.library else { return .none }
        return PageTimingStripState.make(
            presentationID: presentationID, run: environment.show?.state.pageTiming,
            tracks: library.pageTimings(for: presentationID), audio: environment.show?.state.audio,
            hasMedia: { library.pageTimingHasMedia($0) })
    }
}

/// Mục "Theo nhịp" trong menu "…" ở đầu khung Trang chiếu hẹp; không có nhịp sẵn sàng để bắt đầu thì không có mục.
struct PageTimingMenuItem: View {
    let presentationID: UUID
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if case .available(let trackID, let ready, _) = PageTimingStrip.state(
            presentationID: presentationID, environment: environment)
        {
            Button {
                environment.send(.setPageTiming(trackID: trackID))
            } label: {
                Label {
                    Text("Theo nhịp")
                } icon: {
                    Image(systemName: "metronome")
                }
            }
            .disabled(!ready)
        }
    }
}

/// Nhịp 10 lần mỗi giây cho "Theo nhịp" (lõi chỉ xét nhịp mỗi giây), đặt ở cột giữa của Trực tiếp chứ không ở dải nhịp
/// của bài đang xem: lưới đang xem bài khác thì chữ của bài đang theo nhịp vẫn lên đúng lúc, không trễ tới gần 1 giây
/// (G19). Chỉ chạy khi có nhịp; view riêng để cột giữa không dựng lại khi nhịp đổi.
struct PageTimingTicker: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .task(id: environment.show?.state.pageTiming != nil) {
                guard environment.show?.state.pageTiming != nil else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard let show = environment.show, show.state.pageTiming != nil else { return }
                    show.tickPageTiming()
                }
            }
            .accessibilityHidden(true)
    }
}

/// Vạch tiến tới trang kế và "trang 04 sau 3,1 s" (TA.6 PR 3, mẫu `design/live-follow.html`). Vẽ lại 10 lần mỗi giây
/// từ vị trí bản nhạc; không có mốc kế (đã qua mốc cuối, nhạc dừng) thì chỉ còn vạch đầy, không chữ.
struct UpcomingPageBar: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let next = upcoming(at: context.date)
            HStack(spacing: 6) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.bgPressed)
                        Capsule().fill(Palette.accent)
                            .frame(width: proxy.size.width * (next?.progress ?? 1))
                    }
                }
                .frame(width: 48, height: 3)
                .accessibilityHidden(true)
                if let next, let label = Self.label(next, number: pageNumber(next.step)) {
                    Text(verbatim: label)
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                        .fixedSize()
                }
            }
        }
    }

    private func upcoming(at now: Date) -> PageTimingPlayer.Upcoming? {
        guard let state = environment.show?.state, let run = state.pageTiming, let audio = state.audio,
            audio.playbackID == run.playbackID, !audio.isPaused
        else { return nil }
        return run.player.upcoming(position: audio.position(at: now))
    }

    /// Số trang (đếm từ 1) của bước trong thứ tự hát đang lên màn.
    private func pageNumber(_ step: PageTimingPlayer.Step) -> Int? {
        guard let source = environment.show?.state.live?.source, let sequence = environment.sequence(for: source)
        else { return nil }
        return PageTimingPlayer.steps(in: sequence).firstIndex(of: step).map { $0 + 1 }
    }

    /// "trang 04 sau 3,1 s"; không biết số trang thì "trang kế sau 3,1 s". Quá 99 giây thì không hiện chữ.
    static func label(_ next: PageTimingPlayer.Upcoming, number: Int?) -> String? {
        guard next.secondsLeft < 100 else { return nil }
        let seconds = String(format: "%.1f", next.secondsLeft).replacingOccurrences(of: ".", with: ",")
        let page = number.map { String(format: "trang %02d", $0) } ?? String(localized: "trang kế")
        return "\(page) sau \(seconds) s"
    }
}
