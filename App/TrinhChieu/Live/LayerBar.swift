import CoreModel
import SwiftUI

/// Ô "Lớp đang lên màn" của dải màn hình (T1.20, thay dải lớp nằm ngang và khối Luồng tín hiệu): Lớp phủ, Clip, Trang
/// chiếu, Nền xếp dọc đúng thứ tự trên dưới của hình ra, rồi một vạch, rồi Âm thanh; cuối cột là nút "Xoá tất cả".
/// Mỗi hàng ghi thứ đang lên màn, đèn thở khi có nội dung, nút xoá kèm phím. Lớp đang phát video hay âm thanh có thêm
/// nút Tạm dừng (âm thanh) và Phát lại từ đầu, thời gian còn lại, vạch tiến độ 2 px. Thả media lên hàng Lớp phủ, Clip,
/// Nền để đưa lên lớp đó.
struct LayerBar: View {
    /// Hàng thấp (cửa sổ hẹp hơn 1700).
    var compact = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let summary = LayerBarSummary(environment: environment)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                BandFoldButton()
                Text(verbatim: "Lớp đang lên màn").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.text2)
                Spacer(minLength: 8)
                Text(verbatim: "trên cùng ở trên").font(Typography.caption).foregroundStyle(Palette.text3)
            }
            ScrollView {
                VStack(spacing: 4) {
                    LayerRow(
                        title: "Lớp phủ", stackIndex: 0, item: summary.overlay, keys: "F6",
                        clearHelp: "Xoá lớp phủ", compact: compact, dropTarget: .overlay,
                        onPause: pauseAction(.overlay),
                        onRestart: { _ = environment.restartMedia(on: .overlay) }
                    ) {
                        environment.clearLayerFromButton(.overlay)
                    }
                    LayerRow(
                        title: "Clip", stackIndex: 1, item: summary.clip, keys: "F7",
                        clearHelp: "Xoá lớp Clip", compact: compact, dropTarget: .clip,
                        onPause: pauseAction(.clip),
                        onRestart: { _ = environment.restartMedia(on: .clip) }
                    ) {
                        environment.clearLayerFromButton(.clip)
                    }
                    LayerRow(
                        title: "Trang chiếu", stackIndex: 2, item: summary.slide, keys: "F2",
                        clearHelp: "Xoá lớp chữ", compact: compact
                    ) {
                        environment.clearLayerFromButton(.slide)
                    }
                    LayerRow(
                        title: "Nền", stackIndex: 3, item: summary.background, keys: "F3",
                        clearHelp: "Xoá lớp nền", compact: compact, dropTarget: .background,
                        isPinned: summary.backgroundPinned, onUnpin: { _ = environment.unpinBackground() },
                        onPause: pauseAction(.background),
                        onRestart: { _ = environment.restartMedia(on: .background) }
                    ) {
                        environment.clearLayerFromButton(.background)
                    }
                    Rectangle().fill(Palette.line).frame(height: 1).padding(.vertical, 2)
                    LayerRow(
                        title: "Âm thanh", stackIndex: nil, item: summary.audio, keys: "F4",
                        clearHelp: "Tắt tiếng media đang phát", emptyText: "Không phát", compact: compact,
                        onPause: summary.audioIsOwnTrack ? { _ = environment.toggleAudioPause() } : nil,
                        onRestart: summary.audioIsOwnTrack ? { _ = environment.send(.seekAudio(to: 0)) } : nil
                    ) {
                        environment.clearAudio()
                    }
                }
            }
            .scrollIndicators(.never)
            Button {
                environment.send(.clearAll)
            } label: {
                HStack(spacing: 8) {
                    Text(verbatim: "Xoá tất cả")
                    Spacer(minLength: 4)
                    KeyCap(keys: "F1", bare: true)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ControlButtonStyle(small: compact))
            .disabled(!summary.hasAnything)
            .help(Text(verbatim: "Xoá mọi lớp khỏi đầu ra chính (F1)"))
        }
    }

    /// Nút Tạm dừng / Phát tiếp của lớp có video ghim (T1.22); ảnh hoặc clip đã hết thì không có nút.
    private func pauseAction(_ target: MediaTarget) -> (() -> Void)? {
        guard environment.canPauseMedia(on: target) else { return nil }
        return { _ = environment.toggleMediaPause(on: target) }
    }
}

/// Thứ đang lên của một lớp: một dòng ngắn, và mốc phát khi là video hay âm thanh.
struct LayerItem: Equatable {
    var text: String
    /// Lúc bắt đầu phát (đã tính phần đã phát trước khi tạm dừng) và độ dài bản; `nil` với chữ, ảnh, màu.
    var playback: Playback?

    struct Playback: Equatable {
        var startedAt: Date
        var duration: Double
        var loops: Bool
        /// Đang tạm dừng ở vị trí này (giây).
        var pausedAt: Double?

        /// Vị trí 0...1 và số giây còn lại lúc `now`.
        func progress(at now: Date) -> (fraction: Double, remaining: Double) {
            guard duration > 0 else { return (0, 0) }
            var position = pausedAt ?? max(0, now.timeIntervalSince(startedAt))
            if loops {
                position = position.truncatingRemainder(dividingBy: duration)
            }
            position = min(position, duration)
            return (position / duration, duration - position)
        }
    }
}

/// Nội dung đang lên của từng lớp.
@MainActor struct LayerBarSummary {
    var overlay: LayerItem?
    var clip: LayerItem?
    var slide: LayerItem?
    var background: LayerItem?
    var backgroundPinned = false
    var audio: LayerItem?
    /// Âm thanh là bản riêng ở lớp Âm thanh (tạm dừng, tua được), không phải tiếng của video nền.
    var audioIsOwnTrack = false
    var hasAnything = false

    init(environment: AppEnvironment) {
        guard let state = environment.show?.state else { return }
        let library = environment.library
        hasAnything = !state.layers.isEmpty || state.live != nil || state.audio != nil || !state.audioQueue.isEmpty

        func media(_ id: MediaID, startedAt: Date?, layer: LayerKind? = nil) -> LayerItem {
            let info = library?.media[id]
            let name = info?.originalName ?? "Media"
            guard var startedAt, let info, let duration = info.duration, duration > 0, duration.isFinite else {
                return LayerItem(text: name)
            }
            // Tạm dừng (T1.22): vị trí theo mốc của lớp; đang chạy thì quy về mốc bắt đầu tương đương.
            var pausedAt: Double?
            if let layer, let transport = state.transport(of: layer) {
                if transport.isPaused {
                    pausedAt = transport.safeOffset
                } else {
                    startedAt = transport.startedAt.addingTimeInterval(-transport.safeOffset)
                }
            }
            let playback = LayerItem.Playback(
                startedAt: startedAt, duration: duration, loops: environment.isLooping(info), pausedAt: pausedAt)
            return LayerItem(text: name, playback: playback)
        }
        func pinned(_ layer: LayerKind, _ id: MediaID?) -> LayerItem? {
            guard let id else { return nil }
            if case .media(let pinnedID, let startedAt)? = state.layers[layer], pinnedID == id {
                return media(id, startedAt: startedAt, layer: layer)
            }
            return media(id, startedAt: nil)
        }

        overlay = pinned(.overlay, state.overlayMedia)
        clip = pinned(.clip, state.clipMedia)
        if state.layers[.slide] != nil, let live = state.live,
            let sequence = environment.sequence(for: live.source), let index = sequence.index(of: live)
        {
            let number = String(format: "%02d", index + 1)
            let firstLine = SlideCards.plainText(sequence.slides[index].slide)
                .split(separator: "\n", maxSplits: 1).first.map(String.init)
            slide = LayerItem(text: "\(number) · \(firstLine ?? sequence.title)")
        }
        backgroundPinned = state.isBackgroundPinned
        switch state.layers[.background] {
        case .media(let id, let startedAt)?:
            background = media(id, startedAt: startedAt, layer: .background)
        case .background(let value, _)?:
            switch value.kind {
            case .none: break
            case .color: background = LayerItem(text: "Màu nền")
            case .media:
                let name = value.mediaID.flatMap { library?.media[$0]?.originalName } ?? "Media"
                background = LayerItem(text: name)
            }
        default:
            break
        }
        if case .input? = state.layers[.zoom] {
            // Lớp Zoom riêng từ T1.25 (trên chữ); ô Lớp có hàng Zoom ở PR sau, tạm ghi chung hàng Nền.
            background = LayerItem(text: background.map { "Nguồn Zoom · " + $0.text } ?? "Nguồn Zoom")
        }
        if let playing = state.audio {
            let info = library?.media[playing.mediaID]
            let name = info?.originalName ?? "Âm thanh"
            let queued = state.audioQueue.isEmpty ? "" : " · +\(state.audioQueue.count)"
            let paused = playing.isPaused ? "Tạm dừng · " : ""
            var item = LayerItem(text: paused + name + queued)
            if let duration = info?.duration, duration > 0, duration.isFinite {
                item.playback = LayerItem.Playback(
                    startedAt: playing.startedAt.addingTimeInterval(-playing.offset), duration: duration,
                    loops: playing.loop, pausedAt: playing.isPaused ? playing.offset : nil)
            }
            audio = item
            audioIsOwnTrack = true
        } else if environment.backgroundHasSound, case .background(let value, _)? = state.layers[.background],
            let id = value.mediaID
        {
            audio = library?.media[id].map { LayerItem(text: $0.originalName) }
        }
    }
}

/// Một hàng của ô Lớp.
private struct LayerRow: View {
    let title: String
    /// Vị trí trong chồng hình (0 trên cùng); `nil` với lớp không phải hình.
    let stackIndex: Int?
    let item: LayerItem?
    let keys: String
    let clearHelp: String
    var emptyText = "Trống"
    var compact = false
    var dropTarget: MediaTarget?
    var isPinned = false
    var onUnpin: (() -> Void)?
    var onPause: (() -> Void)?
    var onRestart: (() -> Void)?
    let onClear: () -> Void
    @State private var isDropTargeted = false

    /// Lớp hình mờ dần khi xoá (TD.3); lớp Âm thanh (`F4`) có đường mờ riêng.
    private var clearHelpText: String {
        keys == "F4" ? "\(clearHelp) (F4)" : "\(clearHelp) (\(keys)). Mờ dần; giữ ⇧ khi bấm: cắt ngay"
    }

    var body: some View {
        let isOn = item != nil
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    if let stackIndex {
                        StackGlyph(index: stackIndex, isOn: isOn)
                    } else {
                        Image(systemName: "speaker.wave.2")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(isOn ? Palette.text : Palette.text3)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isOn ? Palette.text : Palette.text2)
                        .lineLimit(1)
                    Lamp(style: isOn ? .breathing(Palette.accent) : .idle)
                    if compact {
                        detail(isOn: isOn)
                    }
                }
                if !compact {
                    detail(isOn: isOn)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if item?.playback != nil {
                if let onPause {
                    rowButton(
                        systemImage: item?.playback?.pausedAt == nil ? "pause.fill" : "play.fill",
                        help: item?.playback?.pausedAt == nil ? "Tạm dừng" : "Phát tiếp", action: onPause)
                }
                if let onRestart {
                    rowButton(systemImage: "arrow.counterclockwise", help: "Phát lại từ đầu", action: onRestart)
                }
            }
            if let onUnpin, isPinned {
                Button(action: onUnpin) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Palette.accent)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.accentSoft))
                        .overlay(
                            RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(
                                Palette.accentLine, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text(verbatim: "Đang ghim: bấm để nền trở về theo trang (⇧F3)"))
                .accessibilityLabel(Text(verbatim: "Cho nền trở về theo trang"))
            }
            Button(action: onClear) {
                HStack(spacing: 3) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                    KeyCap(keys: keys, bare: true)
                }
                .foregroundStyle(isOn ? Palette.text2 : Palette.textDisabled)
                .frame(height: 22)
                .padding(.horizontal, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isOn)
            .help(Text(verbatim: clearHelpText))
            .accessibilityLabel(Text(verbatim: clearHelp))
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(maxWidth: .infinity, minHeight: compact ? 34 : 40, maxHeight: compact ? 34 : 40)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(isOn ? Palette.bgRaised : Palette.bgStage))
        .overlay(alignment: .bottomLeading) {
            if let playback = item?.playback {
                ProgressStripe(playback: playback)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(isDropTargeted ? Palette.accent : Palette.lineStrong, lineWidth: 1)
        )
        .modifier(MediaDropModifier(target: dropTarget, isTargeted: $isDropTargeted))
        .accessibilityElement(children: .contain)
    }

    /// Dòng nội dung: tên thứ đang lên, thời gian còn lại khi đang phát.
    @ViewBuilder private func detail(isOn: Bool) -> some View {
        Group {
            if let item {
                if let playback = item.playback, playback.pausedAt != nil {
                    // Tạm dừng (T1.22): nhãn vàng, số giây còn lại đứng yên.
                    HStack(spacing: 4) {
                        Text(verbatim: "Tạm dừng").foregroundStyle(Palette.late)
                        Text(verbatim: "\(item.text) · còn \(Self.clock(playback.progress(at: .now).remaining))")
                    }
                } else if let playback = item.playback {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let remaining = playback.progress(at: context.date).remaining
                        Text(verbatim: "\(item.text) · còn \(Self.clock(remaining))")
                    }
                } else {
                    Text(verbatim: item.text)
                }
            } else {
                Text(verbatim: emptyText)
            }
        }
        .font(Typography.caption)
        .foregroundStyle(isOn ? Palette.text2 : Palette.text3)
        .lineLimit(1)
        .truncationMode(.middle)
    }

    private func rowButton(systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: help))
        .accessibilityLabel(Text(verbatim: help))
    }

    /// "1:42".
    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Vạch tiến độ 2 px ở đáy hàng lớp đang phát; cập nhật mỗi giây.
private struct ProgressStripe: View {
    let playback: LayerItem.Playback

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            GeometryReader { proxy in
                Rectangle()
                    .fill(Palette.accent)
                    .frame(width: proxy.size.width * playback.progress(at: context.date).fraction, height: 2)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Nhận media kéo từ khung Media: thả lên hàng là đưa lên lớp đó.
private struct MediaDropModifier: ViewModifier {
    let target: MediaTarget?
    @Binding var isTargeted: Bool
    @Environment(AppEnvironment.self) private var environment

    func body(content: Content) -> some View {
        if let target {
            content.dropDestination(for: String.self) { values, _ in
                guard let value = values.first else { return false }
                return environment.putMedia(MediaID(value), on: target)
            } isTargeted: {
                isTargeted = $0
            }
        } else {
            content
        }
    }
}

/// Bốn vạch ngang, vạch ở vị trí của lớp sáng hơn: cho biết lớp nằm đâu trong chồng hình.
private struct StackGlyph: View {
    let index: Int
    let isOn: Bool

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<4, id: \.self) { row in
                RoundedRectangle(cornerRadius: 0.5)
                    .fill(row == index ? (isOn ? Palette.text : Palette.text2) : Palette.lineStrong)
                    .frame(width: 11, height: 2)
            }
        }
        .accessibilityHidden(true)
    }
}
