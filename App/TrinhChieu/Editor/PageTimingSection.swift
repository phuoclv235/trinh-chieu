import AVFoundation
import CoreModel
import SwiftUI
import os

private let timingLog = Logger(.editor, "PageTiming")

/// Mục "Nhịp trang" ở thẻ Bộ trình chiếu của trình soạn (TA.6 PR 3, mẫu `design/live-follow.html` trạng thái `editor`,
/// `recording`). Chọn bản nhạc đã có trong Media, bấm "Ghi nhịp" rồi sang trang (`→`, `Space` hoặc nút "Trang kế") đúng
/// lúc như khi chiếu thật. Mốc kéo được trên dải thời gian; "Nghe lại" phát nhạc và hiện trang đang tới ở đây, không
/// lên màn.
///
/// Nhạc phát bằng một bộ phát riêng của trình soạn (thiết bị ra mặc định của máy), không qua lớp Âm thanh: đầu ra và
/// buổi nhóm không bị đụng tới. Mở tệp nhạc chạy ở nền; tệp hỏng chỉ hiện một dòng báo ở đây.
struct PageTimingSection: View {
    let presentation: Presentation
    @Environment(AppEnvironment.self) private var environment
    @State private var mediaID: MediaID?
    @State private var session: Session?
    @State private var problem: String?
    /// Mốc đang kéo (chỉ số) và vị trí tạm, lưu khi thả.
    @State private var dragging: (index: Int, at: Double)?

    /// Một lần ghi hay nghe lại.
    private struct Session {
        enum Mode { case recording, listening }
        var mode: Mode
        var player: PlayerBox
        var recorder: PageTimingRecorder?
        var stepIndex = 0
        var position = 0.0
    }

    /// Dò theo lời hát (TA.7 PR 2, mẫu `design/live-follow.html` trạng thái `editor`): nhớ theo máy, không đổi tệp.
    private var lyricFollowRow: some View {
        let follow = environment.lyricFollow
        let _ = follow.modeRevision
        let id = presentation.id
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Dò theo lời hát").font(Typography.caption).foregroundStyle(Palette.text2)
                Spacer(minLength: 0)
                SegmentedChoice(
                    options: [
                        SegmentedChoice<LyricFollowCoordinator.Mode>.Option(
                            value: .off, title: String(localized: "Tắt")),
                        SegmentedChoice<LyricFollowCoordinator.Mode>.Option(
                            value: .hint, title: String(localized: "Gợi ý")),
                    ],
                    selection: Binding(
                        get: { LyricFollowCoordinator.mode(for: id) },
                        set: { follow.choose($0, for: id) }),
                    accessibilityTitle: Text("Dò theo lời hát"))
            }
            Text(verbatim: lyricFollowNote)
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var lyricFollowNote: String {
        switch LyricFollowCoordinator.storedDefault {
        case .disabled: String(localized: "Đang tắt cho mọi bài ở Cài đặt › Trực tiếp.")
        case .all: String(localized: "Đang gợi ý cho mọi bài ở Cài đặt › Trực tiếp.")
        case .perSong: String(localized: "Nhớ theo máy, không đổi tệp bài hát. Cần Phiên dịch hoặc Chỉ nghe đang chạy.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Nhịp trang").font(Typography.caption).foregroundStyle(Palette.text2)
                Spacer(minLength: 0)
                if let track {
                    Text(verbatim: UIText.s("%@ mốc", "\(track.cues.count)"))
                        .font(Typography.caption).foregroundStyle(Palette.text3)
                }
            }
            Picker(selection: mediaBinding) {
                Text("Chọn bản nhạc…").tag(MediaID?.none)
                ForEach(audioChoices, id: \.id) { info in
                    Text(verbatim: label(info)).tag(MediaID?.some(info.id))
                }
            } label: {
                Text("Bản nhạc")
            }
            .labelsHidden()
            .disabled(session != nil)
            timeline
            controls
            if let problem {
                Text(verbatim: problem).font(Typography.caption).foregroundStyle(Palette.warn)
            } else {
                Text(verbatim: hint).font(Typography.caption).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            lyricFollowRow
        }
        .onAppear { mediaID = mediaID ?? track?.mediaID }
        .onDisappear { stop(save: false) }
        .onChange(of: presentation.id) {
            // Đổi bài: bỏ phiên ghi và bản nhạc của bài trước, không để nhịp bài A lưu đè lên bài B (dò lỗi 25/12, E4).
            stop(save: false)
            dragging = nil
            problem = nil
            mediaID = track?.mediaID
        }
        .task(id: session != nil) {
            // Vị trí nhạc cho dải thời gian và trang đang tới, 10 lần mỗi giây.
            while session != nil, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard var current = session else { return }
                current.position = current.player.player.currentTime
                if !current.player.player.isPlaying, current.mode == .listening {
                    session = nil
                    return
                }
                session = current
            }
        }
    }

    // MARK: - Dữ liệu

    private var track: PageTimingTrack? {
        environment.library?.pageTimings(for: presentation.id).first
    }

    private var steps: [PageTimingPlayer.Step] {
        let source = LiveSource.presentation(id: presentation.id, arrangementID: presentation.activeArrangementID)
        guard let sequence = environment.sequence(for: source) else { return [] }
        return PageTimingPlayer.steps(in: sequence)
    }

    private var audioChoices: [MediaAssetInfo] {
        (environment.library?.media.values.filter { $0.kind == .audio } ?? []).sorted {
            $0.originalName.localizedStandardCompare($1.originalName) == .orderedAscending
        }
    }

    private var duration: Double {
        if let session { return max(1, session.player.player.duration) }
        if let mediaID, let seconds = environment.library?.media[mediaID]?.duration { return max(1, seconds) }
        return max(1, (track?.mediaDuration ?? track?.cues.last?.at ?? 60) + 5)
    }

    /// Mốc đang hiện: khi ghi là mốc vừa bấm, không thì của nhịp đã lưu (cùng bản nhạc đang chọn).
    private var cues: [PageTimingTrack.Cue] {
        if let recorder = session?.recorder { return recorder.cues }
        guard let track, track.mediaID == mediaID else { return [] }
        return track.cues
    }

    private var mediaBinding: Binding<MediaID?> {
        Binding(get: { mediaID }, set: { mediaID = $0 })
    }

    private func label(_ info: MediaAssetInfo) -> String {
        guard let seconds = info.duration else { return info.originalName }
        let value = Int(seconds.rounded())
        return "\(info.originalName) · \(value / 60):\(String(format: "%02d", value % 60))"
    }

    private var hint: String {
        switch session?.mode {
        case .recording:
            let total = steps.count
            return
                UIText.s(
                    "Đang ghi: bấm → hoặc Space để sang trang như khi chiếu thật · Trang %@ / %@",
                    "\(min(total, (session?.stepIndex ?? 0) + 1))", "\(total)")
        case .listening:
            return UIText.s("Đang nghe lại: %@", "\(pageAt(session?.position ?? 0))")
        case nil:
            if let track, !(environment.library?.pageTimingHasMedia(track) ?? true) {
                return String(localized: "Thiếu bản nhạc của nhịp trong thư viện: chọn bản khác rồi ghi lại.")
            }
            return cues.isEmpty
                ? String(
                    localized:
                        "Ghi một lần, các buổi sau Hệ thống tự chuyển trang theo bản nhạc khi bạn bấm \"Theo nhịp\".")
                : String(localized: "Kéo mốc để chỉnh. Nhịp dùng thứ tự hát đang chọn.")
        }
    }

    private func pageAt(_ position: Double) -> String {
        guard let index = cues.lastIndex(where: { $0.at <= position }) else {
            return String(localized: "chưa tới trang nào")
        }
        let cue = cues[index]
        let page = steps.firstIndex(of: PageTimingPlayer.Step(slideID: cue.slideID, occurrence: cue.occurrence))
        return page.map { "trang \(String(format: "%02d", $0 + 1)) / \(steps.count)" }
            ?? String(localized: "trang đã xoá")
    }

    // MARK: - Dải thời gian

    private var timeline: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.line, lineWidth: 1))
                ForEach(Array(cues.enumerated()), id: \.offset) { index, cue in
                    let at = dragging?.index == index ? dragging?.at ?? cue.at : cue.at
                    tick(number: index + 1, isDragging: dragging?.index == index)
                        .offset(x: CGFloat(at / duration) * width - 1)
                        .gesture(dragGesture(index: index, width: width))
                }
                if let session {
                    Rectangle()
                        .fill(session.mode == .recording ? Palette.rec : Palette.text)
                        .frame(width: 2)
                        .offset(x: CGFloat(session.position / duration) * width)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: UIText.s("Dải nhịp trang, %@ mốc", "\(cues.count)")))
    }

    private func tick(number: Int, isDragging: Bool) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: String(format: "%02d", number))
                .font(.system(size: 9).monospacedDigit())
                .foregroundStyle(isDragging ? Palette.accent : Palette.text3)
                .fixedSize()
            Rectangle().fill(isDragging ? Palette.accent : Palette.text2).frame(width: 2)
        }
        .frame(width: 16)
        .offset(x: -7)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .help(Text(verbatim: UIText.s("Kéo để chỉnh mốc trang %@", "\(number)")))
    }

    private func dragGesture(index: Int, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard session == nil, cues.indices.contains(index) else { return }
                let low = index > 0 ? cues[index - 1].at + 0.1 : 0
                let high = index + 1 < cues.count ? cues[index + 1].at - 0.1 : duration
                let at = cues[index].at + Double(value.translation.width / width) * duration
                dragging = (index, min(max(at, low), max(low, high)))
            }
            .onEnded { _ in
                defer { dragging = nil }
                guard let dragging, var track, track.cues.indices.contains(dragging.index) else { return }
                track.cues[dragging.index].at = dragging.at
                environment.library?.save(track)
            }
    }

    // MARK: - Nút

    @ViewBuilder private var controls: some View {
        HStack(spacing: 6) {
            switch session?.mode {
            case .recording:
                Button {
                    nextPage()
                } label: {
                    Text("Trang kế")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .keyboardShortcut(.rightArrow, modifiers: [])
                Button {
                    nextPage()
                } label: {
                    EmptyView()
                }
                .keyboardShortcut(.space, modifiers: [])
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
                Spacer(minLength: 0)
                Button {
                    stop(save: false)
                } label: {
                    Text("Huỷ")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Button {
                    stop(save: true)
                } label: {
                    Text("Dừng và lưu")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            case .listening:
                Button {
                    stop(save: false)
                } label: {
                    Text("Dừng nghe")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Spacer(minLength: 0)
            case nil:
                Button {
                    start(.listening)
                } label: {
                    Text("Nghe lại")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(cues.isEmpty)
                Spacer(minLength: 0)
                if let track {
                    Button {
                        _ = try? environment.library?.moveToTrash([track.id])
                    } label: {
                        Text("Xoá nhịp")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
                Button {
                    start(.recording)
                } label: {
                    Text(verbatim: track == nil ? String(localized: "Ghi nhịp") : String(localized: "Ghi lại"))
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(mediaID == nil || steps.isEmpty)
            }
        }
    }

    // MARK: - Việc

    private func start(_ mode: Session.Mode) {
        guard let mediaID, let url = environment.content?.mediaURL(mediaID) else {
            problem = String(localized: "Không tìm thấy tệp của bản nhạc.")
            return
        }
        problem = nil
        let steps = self.steps
        let presentationID = presentation.id
        let arrangementID = presentation.activeArrangementID
        Task {
            guard let box = await PlayerBox.open(url) else {
                problem = String(localized: "Không mở được bản nhạc này. Thử bản khác.")
                timingLog.error("Không mở được bản nhạc của nhịp trang")
                return
            }
            var session = Session(mode: mode, player: box)
            if mode == .recording, let first = steps.first {
                var recorder = PageTimingRecorder(
                    presentationID: presentationID, arrangementID: arrangementID, mediaID: mediaID)
                recorder.slideWentLive(first.slideID, occurrence: first.occurrence, position: 0)
                session.recorder = recorder
            }
            box.player.currentTime = 0
            box.player.play()
            self.session = session
        }
    }

    private func nextPage() {
        guard var current = session, current.mode == .recording, var recorder = current.recorder else { return }
        // Nhạc đã hết thì đầu phát về 0: ghi mốc ở 0 sẽ xoá mọi mốc đã bấm (dò lỗi 25/12, E2). Bỏ qua lần bấm.
        guard current.player.player.isPlaying else { return }
        let steps = self.steps
        guard current.stepIndex + 1 < steps.count else { return }
        current.stepIndex += 1
        let step = steps[current.stepIndex]
        recorder.slideWentLive(step.slideID, occurrence: step.occurrence, position: current.player.player.currentTime)
        current.recorder = recorder
        session = current
    }

    private func stop(save: Bool) {
        guard let current = session else { return }
        current.player.player.stop()
        session = nil
        guard save, let recorder = current.recorder,
            var recorded = recorder.finish(
                mediaDuration: current.player.player.duration, now: Date(), name: presentation.title)
        else { return }
        // Ghi lại thì thay nhịp cũ (giữ mã để thùng rác, gói mang đi coi là cùng một nhịp). Chỉ khi đúng bài đã ghi.
        if let old = track, old.presentationID == recorded.presentationID { recorded.id = old.id }
        environment.library?.save(recorded)
    }
}

/// Bộ phát nhạc của trình soạn, mở ở nền có hạn 5 giây (tệp trên NAS chậm, tệp hỏng không giữ luồng chính).
final class PlayerBox: @unchecked Sendable {
    let player: AVAudioPlayer

    private init(_ player: AVAudioPlayer) {
        self.player = player
    }

    static func open(_ url: URL) async -> PlayerBox? {
        await Preflight.withDeadline(.seconds(5), priority: .userInitiated) { () -> PlayerBox? in
            guard let player = try? AVAudioPlayer(contentsOf: url), player.prepareToPlay() else { return nil }
            return PlayerBox(player)
        }
    }
}
