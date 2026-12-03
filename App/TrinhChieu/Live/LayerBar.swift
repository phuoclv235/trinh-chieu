import CoreModel
import SwiftUI

/// Dải lớp ngay trên hai khung (mẫu `design/live.html`, `.layerbar`, T1.17): Lớp phủ, Trang chiếu, Nền xếp đúng thứ
/// tự trên dưới của hình ra, rồi một vạch, rồi Âm thanh. Mỗi ô ghi thứ đang lên màn, đèn thở khi có nội dung, nút xoá
/// kèm phím. Ô Nền có nút ghim: sáng là đang ghim, bấm (hoặc `⇧F3`) để nền trở về theo trang.
struct LayerBar: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let summary = LayerBarSummary(environment: environment)
        HStack(spacing: 8) {
            LayerCell(
                title: "Overlay", stackIndex: 0, detail: summary.overlay, keys: "F6",
                clearHelp: "Clear the overlay layer"
            ) {
                environment.clearOverlay()
            }
            LayerCell(
                title: "Clip", stackIndex: 1, detail: summary.clip, keys: "F7",
                clearHelp: "Xoá lớp Clip"
            ) {
                environment.clearClip()
            }
            LayerCell(
                title: "Slides", stackIndex: 2, detail: summary.slide, keys: "F2",
                clearHelp: "Clear the text layer"
            ) {
                environment.send(.clearLayer(.slide))
            }
            LayerCell(
                title: "Background", stackIndex: 3, detail: summary.background, keys: "F3",
                clearHelp: "Clear the background layer", isPinned: summary.backgroundPinned,
                onUnpin: { environment.unpinBackground() }
            ) {
                environment.send(.clearLayer(.background))
            }
            Rectangle().fill(Palette.line).frame(width: 1, height: 36)
            LayerCell(
                title: "Audio", stackIndex: nil, detail: summary.audio, keys: "F4",
                clearHelp: "Mute the media that is playing", emptyText: "Not playing"
            ) {
                environment.clearAudio()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Palette.bgPanel)
    }
}

/// Nội dung đang lên của từng lớp, một dòng ngắn.
@MainActor struct LayerBarSummary {
    var overlay: String?
    var clip: String?
    var slide: String?
    var background: String?
    var backgroundPinned = false
    var audio: String?

    init(environment: AppEnvironment) {
        guard let state = environment.show?.state else { return }
        let library = environment.library
        if let id = state.overlayMedia {
            overlay = library?.media[id]?.originalName ?? String(localized: "Media")
        }
        if let id = state.clipMedia {
            clip = library?.media[id]?.originalName ?? String(localized: "Media")
        }
        if state.layers[.slide] != nil, let live = state.live,
            let sequence = environment.sequence(for: live.source), let index = sequence.index(of: live)
        {
            let number = String(format: "%02d", index + 1)
            let firstLine = SlideCards.plainText(sequence.slides[index].slide)
                .split(separator: "\n", maxSplits: 1).first.map(String.init)
            slide = "\(number) · \(firstLine ?? sequence.title)"
        }
        backgroundPinned = state.isBackgroundPinned
        switch state.layers[.background] {
        case .media(let id, _)?:
            background = library?.media[id]?.originalName ?? String(localized: "Media")
        case .input?:
            background = String(localized: "Zoom source")
        case .background(let value, _)?:
            switch value.kind {
            case .none: break
            case .color: background = String(localized: "Solid color")
            case .media:
                background = value.mediaID.flatMap { library?.media[$0]?.originalName } ?? String(localized: "Media")
            }
        default:
            break
        }
        if let playing = state.audio {
            let name = library?.media[playing.mediaID]?.originalName ?? String(localized: "Audio")
            let queued = state.audioQueue.isEmpty ? "" : " · +\(state.audioQueue.count)"
            let paused = playing.isPaused ? String(localized: "Paused") + " · " : ""
            audio = paused + name + queued
        } else if environment.backgroundHasSound, case .background(let value, _)? = state.layers[.background],
            let id = value.mediaID
        {
            audio = library?.media[id]?.originalName
        }
    }
}

/// Một ô của dải lớp (`.lcell`).
private struct LayerCell: View {
    let title: LocalizedStringKey
    /// Vị trí trong chồng hình (0 trên cùng); `nil` với lớp không phải hình.
    let stackIndex: Int?
    let detail: String?
    let keys: String
    let clearHelp: LocalizedStringKey
    var emptyText: LocalizedStringKey = "Empty"
    var isPinned = false
    var onUnpin: (() -> Void)?
    let onClear: () -> Void

    var body: some View {
        let isOn = detail != nil
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let stackIndex {
                        StackGlyph(index: stackIndex, isOn: isOn)
                    } else {
                        Image(systemName: "speaker.wave.2")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(isOn ? Palette.text : Palette.text3)
                            .accessibilityHidden(true)
                    }
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isOn ? Palette.text : Palette.text2)
                        .lineLimit(1)
                    Lamp(style: isOn ? .breathing(Palette.accent) : .idle)
                }
                Group {
                    if let detail {
                        Text(verbatim: detail)
                    } else {
                        Text(emptyText)
                    }
                }
                .font(Typography.caption)
                .foregroundStyle(isOn ? Palette.text2 : Palette.text3)
                .lineLimit(1)
                .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            if let onUnpin, isPinned {
                Button(action: onUnpin) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.accent)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.accentSoft))
                        .overlay(
                            RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(
                                Palette.accentLine, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text("Pinned: return the background to follow the slides") + Text(verbatim: " (⇧F3)"))
                .accessibilityLabel(Text("Return the background to follow the slides"))
            }
            Button(action: onClear) {
                HStack(spacing: 4) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                    KeyCap(keys: keys, bare: true)
                }
                .foregroundStyle(isOn ? Palette.text2 : Palette.textDisabled)
                .frame(height: 24)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isOn)
            .help(Text(clearHelp) + Text(verbatim: " (\(keys))"))
            .accessibilityLabel(Text(clearHelp))
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(isOn ? Palette.bgRaised : Palette.bgStage))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .accessibilityElement(children: .contain)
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
