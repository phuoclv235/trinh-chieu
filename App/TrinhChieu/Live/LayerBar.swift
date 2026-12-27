import AppKit
import CoreModel
import SwiftUI

/// Ô "Lớp đang lên màn" của dải màn hình (T1.20, làm lại ở T1.25 phương án A "hàng có hình"). Dòng đầu tóm một câu
/// "4 lớp đang lên · tiếng: Clip". Âm thanh ở hàng đầu, một vạch, rồi các lớp hình đúng thứ tự chồng từ trên xuống:
/// Lớp phủ, Clip, Zoom, Trang chiếu, Nền. Thu gọn theo phương án C "hai cỡ hàng" (Phuoc chọn 2026-12-16, mẫu
/// `design/layer-compact.html`): hàng có nội dung cao 34, nhãn lớp có màu, hình nhỏ 48 × 27, một dòng "tên lớp · nội
/// dung", thời gian còn lại, nút Tạm dừng, Phát lại, ghim, nút xoá kèm phím; hàng trống chỉ cao 20, một dòng mờ kèm
/// phím, vẫn đúng chỗ. "Xoá tất cả F1" nằm ở đầu ô. Phím đi từ lớp dưới lên: F2 Nền, F3 Trang chiếu, F4 Zoom, F5 Clip,
/// F6 Lớp phủ, F7 Âm thanh. Hàng trống: bấm vào mở đúng ngăn Media; thả media lên hàng Lớp phủ, Clip, Nền để đưa lên
/// lớp đó.
///
/// Dải trên cùng phương án B (Phuoc 2026-12-20, mẫu `design/top-band-layout.html`): hàng tách rời, mỗi hàng bo góc
/// riêng; hàng trống không chữ "Trống", chỉ một vạch mảnh; nút xoá "✕ F5" to 50 × 22 cho dễ bấm; dải tua clip
/// (`showsTransport`) nằm ở đáy ô thay vì dưới khung LED, để khung LED cao hết ô.
struct LayerBar: View {
    /// Hàng thấp (cửa sổ hẹp hơn 1700).
    var compact = false
    /// Dải tua clip ở đáy ô (dải màn hình trên cùng).
    var showsTransport = false
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.media.tab") private var mediaTab = MediaRoleTab.background.rawValue
    @AppStorage("live.mediaPanel") private var showsMediaPanel = true
    @AppStorage(InputSourcesSection.tabOpenKey) private var inputsOpen = false
    /// Đã đọc thông báo "Phím lớp đã đổi" (T1.25, hiện một lần sau khi cập nhật).
    @AppStorage("live.layerKeysNotice.t125") private var keysNoticeSeen = false
    @State private var showsKeyTable = false
    /// Bề rộng thật của ô (đo lại khi dải đổi cỡ): hẹp thì hàng bỏ hình nhỏ và nút Phát lại, đầu ô bỏ câu tóm tắt.
    @State private var width: CGFloat = 330

    /// Dưới bề rộng này hàng có nội dung bỏ nút Phát lại (vẫn có ở chuột phải thẻ media), đầu ô gọn tên và nút
    /// Xoá tất cả, để tên nội dung còn chỗ (lỗi 0.9.15: giờ còn lại bị gãy dòng ở cửa sổ dưới 1700).
    static let narrowWidth: CGFloat = 300
    /// Dưới bề rộng này bỏ luôn hình nhỏ.
    static let tightWidth: CGFloat = 270

    private var isNarrow: Bool { width < Self.narrowWidth }
    private var isTight: Bool { width < Self.tightWidth }

    var body: some View {
        let summary = LayerBarSummary(environment: environment)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 6) {
                BandFoldButton()
                Text(verbatim: isNarrow ? String(localized: "Lớp") : String(localized: "Lớp đang lên màn")).font(
                    .system(size: 12, weight: .semibold)
                )
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .fixedSize()
                headline(summary)
                    .layoutPriority(-1)
                Spacer(minLength: 4)
                clearAllButton(summary)
            }
            if !keysNoticeSeen {
                keysNotice
            }
            ScrollView {
                VStack(spacing: 3) {
                    LayerRow(
                        kind: .audio, item: summary.audio, keys: "F7",
                        clearHelp: String(localized: "Tắt tiếng media đang phát"),
                        compact: compact, narrow: isNarrow, tight: isTight, onOpenEmpty: openAction(.audio),
                        onPause: summary.audioIsOwnTrack ? { _ = environment.toggleAudioPause() } : nil,
                        onRestart: summary.audioIsOwnTrack ? { _ = environment.send(.seekAudio(to: 0)) } : nil,
                        onClear: { environment.clearAudio() },
                        isTransportActive: showsTransport && environment.activeTransport?.layer == .audio)
                    Rectangle().fill(Palette.line).frame(height: 1).padding(.vertical, 1)
                    mediaRow(
                        .overlay, summary.overlay, target: .overlay, keys: "F6",
                        clearHelp: String(localized: "Xoá lớp phủ"))
                    mediaRow(
                        .clip, summary.clip, target: .clip, keys: "F5", clearHelp: String(localized: "Xoá lớp Clip/Ảnh")
                    )
                    row(.zoom, summary.zoom, keys: "F4", clearHelp: String(localized: "Gỡ Zoom khỏi màn")) {
                        clearZoom()
                    }
                    row(.slide, summary.slide, keys: "F3", clearHelp: String(localized: "Xoá lớp chữ")) {
                        environment.clearLayerFromButton(.slide)
                    }
                    mediaRow(
                        .background, summary.background, target: .background, keys: "F2",
                        clearHelp: String(localized: "Xoá lớp nền"),
                        isPinned: summary.backgroundPinned)
                }
            }
            .scrollIndicators(.never)
            if showsTransport {
                ClipTransportStrip()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
        }
    }

    /// "Xoá tất cả F1" nhỏ ở đầu ô (phương án C: bỏ hàng nút riêng ở đáy).
    private func clearAllButton(_ summary: LayerBarSummary) -> some View {
        Button {
            environment.send(.clearAll)
        } label: {
            HStack(spacing: 5) {
                if isNarrow {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .semibold))
                } else {
                    Text("Xoá tất cả")
                }
                KeyCap(keys: "F1", bare: true)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(summary.hasAnything ? Palette.text2 : Palette.textDisabled)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
            .contentShape(Rectangle())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .disabled(!summary.hasAnything)
        .help(Text("Xoá mọi lớp khỏi đầu ra chính (F1)"))
        .accessibilityLabel(Text("Xoá tất cả"))
    }

    /// Thông báo nhẹ một lần: phím lớp đổi theo thứ tự hàng, kèm nút xem bảng.
    private var keysNotice: some View {
        HStack(spacing: 6) {
            Text("Phím lớp đã đổi theo thứ tự hàng")
                .font(.system(size: 11))
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            Button {
                showsKeyTable = true
            } label: {
                Text("Xem bảng").font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.accent)
            .popover(isPresented: $showsKeyTable, arrowEdge: .bottom) {
                LayerKeyTable()
            }
            Button {
                keysNoticeSeen = true
            } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.text3)
            .help(Text("Đã hiểu, ẩn thông báo"))
            .accessibilityLabel(Text("Ẩn thông báo"))
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
    }

    /// "4 lớp đang lên · tiếng: Clip", đèn cam thở; không có gì thì "Chưa có lớp nào"; Live tắt thì "4 lớp sẵn sàng ·
    /// chưa ra LED", đèn rỗng.
    @ViewBuilder private func headline(_ summary: LayerBarSummary) -> some View {
        let count = summary.visibleCount
        let isLive = environment.isMainOutputLive
        HStack(spacing: 5) {
            Lamp(style: count > 0 && isLive ? .breathing(Palette.accent) : .idle)
            if !isLive {
                // Nút LIVE tắt (T1.25): lớp vẫn chạy, chưa ra màn LED.
                Text(verbatim: UIText.s("%@ lớp", "\(count)")).fontWeight(.medium).foregroundStyle(Palette.text2)
                    + Text(" · chưa ra LED")
            } else if count > 0 {
                let strong = { (text: String) in
                    Text(verbatim: text).fontWeight(.medium).foregroundStyle(Palette.text2)
                }
                let sound = summary.soundSource.map { Text(" · tiếng ") + strong($0) } ?? Text(verbatim: "")
                strong(UIText.s("%@ lớp", "\(count)")) + sound
            } else {
                Text("Trống")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.text3)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    private func row(
        _ kind: LayerTagKind, _ item: LayerItem?, keys: String, clearHelp: String, onClear: @escaping () -> Void
    ) -> LayerRow {
        LayerRow(
            kind: kind, item: item, keys: keys, clearHelp: clearHelp, compact: compact, narrow: isNarrow,
            tight: isTight,
            onOpenEmpty: openAction(kind), onClear: onClear)
    }

    private func mediaRow(
        _ kind: LayerTagKind, _ item: LayerItem?, target: MediaTarget, keys: String, clearHelp: String,
        isPinned: Bool = false
    ) -> LayerRow {
        let layer = kind.layer ?? .background
        return LayerRow(
            kind: kind, item: item, keys: keys, clearHelp: clearHelp, compact: compact, narrow: isNarrow,
            tight: isTight,
            dropTarget: target,
            isPinned: isPinned, onUnpin: { _ = environment.unpinBackground() }, onOpenEmpty: openAction(kind),
            onPause: environment.canPauseMedia(on: target) ? { _ = environment.toggleMediaPause(on: target) } : nil,
            onRestart: { _ = environment.restartMedia(on: target) },
            onEndAction: { environment.setLayerEndAction(layer, $0) },
            onClear: { environment.clearLayerFromButton(layer) },
            isTransportActive: showsTransport && environment.activeTransport?.layer.mediaTarget == target)
    }

    /// Hàng trống bấm vào: mở đúng ngăn Media của lớp; lớp Zoom mở ngăn Nguồn vào. Trang chiếu thì không làm gì.
    private func openAction(_ kind: LayerTagKind) -> (() -> Void)? {
        let tab: MediaRoleTab
        switch kind {
        case .audio: tab = .audio
        case .overlay: tab = .overlay
        case .clip: tab = .clip
        case .background: tab = .background
        case .zoom:
            return {
                inputsOpen = true
                showsMediaPanel = true
            }
        case .slide: return nil
        }
        return {
            mediaTab = tab.rawValue
            inputsOpen = false
            showsMediaPanel = true
        }
    }

    /// Nút xoá hàng Zoom: nguồn Zoom thì tắt như `F4` (Sân khấu có hiệu ứng tản ra); giữ `⇧` hay nguồn khác thì
    /// xoá lớp Zoom (mờ dần, `⇧` cắt ngay).
    private func clearZoom() {
        if environment.isZoomSourceLive, !NSEvent.modifierFlags.contains(.shift) {
            Task { await environment.toggleZoomSource() }
        } else {
            environment.clearLayerFromButton(.zoom)
        }
    }
}

/// Bảng phím lớp (T1.25): đi từ lớp dưới lên, đúng thứ tự hàng của ô Lớp.
struct LayerKeyTable: View {
    static let rows: [(keys: String, kind: LayerTagKind?, text: String)] = [
        ("F1", nil, String(localized: "Xoá tất cả")),
        ("F2", .background, String(localized: "Nền · ⇧F2 bỏ ghim nền")),
        ("F3", .slide, String(localized: "Trang chiếu")),
        ("F4", .zoom, String(localized: "Zoom (bật, tắt)")),
        ("F5", .clip, String(localized: "Clip/Ảnh")),
        ("F6", .overlay, String(localized: "Lớp phủ")),
        ("F7", .audio, String(localized: "Âm thanh")),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Phím lớp, từ lớp dưới lên").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text)
            ForEach(Self.rows, id: \.keys) { row in
                HStack(spacing: 8) {
                    Text(verbatim: row.keys).font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Palette.text2)
                        .frame(width: 22, alignment: .leading)
                    if let kind = row.kind {
                        LayerTag(kind: kind, size: 14)
                    } else {
                        Color.clear.frame(width: 14, height: 14)
                    }
                    Text(verbatim: row.text).font(.system(size: 12)).foregroundStyle(Palette.text)
                }
            }
            Text("Giữ ⇧: cắt ngay, không mờ dần")
                .font(.system(size: 11)).foregroundStyle(Palette.text3)
                .padding(.top, 2)
        }
        .padding(12)
        .frame(width: 240, alignment: .leading)
    }
}

/// Thứ đang lên của một lớp: một dòng ngắn, và mốc phát khi là video hay âm thanh.
struct LayerItem: Equatable {
    var text: String
    /// Hình nhỏ của hàng (T1.25).
    var thumb: Thumb = .none
    /// Lúc bắt đầu phát (đã tính phần đã phát trước khi tạm dừng) và độ dài bản; `nil` với chữ, ảnh, màu.
    var playback: Playback?
    /// Khi phát hết của video ghim ở lớp (T1.19 PR 3); `nil` với lớp Âm thanh, chữ, ảnh.
    var end: EndState?

    /// Khi phát hết của lần phát đang ở lớp.
    struct EndState: Equatable {
        /// Chế độ có hiệu lực cho lần phát này (đổi ý tại chỗ, không thì của media).
        var action: EndAction
        /// Đã đổi ý tại chỗ khác thiết lập của media.
        var isOverride: Bool
        /// Đã chạy hết, đang giữ khung cuối.
        var ended: Bool
        /// Tên media "Phát tiếp".
        var cueName: String?
        /// Đích "Phát tiếp" đã mất (hoặc lõi vừa báo không chạy được).
        var cueMissing: Bool
        /// Lần phát đang lặp: trình đơn ghi "… sau vòng này".
        var loopsNow: Bool
    }

    /// Thứ vẽ trong ô hình 57 × 32 của hàng.
    enum Thumb: Equatable {
        case none
        case media(MediaID)
        case slide(ThumbnailKey?, firstLine: String)
        case color(RGBA)
        case zoom
        /// Nguồn vào ở Nền, Lớp phủ (T1.27): hình nhỏ của nguồn bắt hình nếu có.
        case input(InputSourceID)
    }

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
    var zoom: LayerItem?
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
                return LayerItem(text: name, thumb: .media(id))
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
            var end: LayerItem.EndState?
            var loops = environment.isLooping(info)
            if let layer, info.kind == .video, case .media(_, let since)? = state.layers[layer] {
                let override = state.layerEndOverride[layer]
                let action = override ?? info.effectiveEndAction
                let playbackID = SceneResolver.pinnedPlaybackID(id, since: since, layer: layer)
                var cueName: String?
                var cueMissing = state.failedEndCue[layer] != nil
                if case .cue(let target) = action {
                    cueName = library?.media[target]?.originalName
                    cueMissing = cueMissing || cueName == nil
                }
                loops = EndActionText.sameMode(action, .loop)
                end = LayerItem.EndState(
                    action: action, isOverride: override.map { $0 != info.effectiveEndAction } ?? false,
                    ended: state.endedPlaybacks.contains(playbackID), cueName: cueName, cueMissing: cueMissing,
                    loopsNow: loops)
            }
            let playback = LayerItem.Playback(
                startedAt: startedAt, duration: duration, loops: loops, pausedAt: pausedAt)
            return LayerItem(text: name, thumb: .media(id), playback: playback, end: end)
        }
        func pinned(_ layer: LayerKind, _ id: MediaID?) -> LayerItem? {
            guard let id else { return nil }
            if case .media(let pinnedID, let startedAt)? = state.layers[layer], pinnedID == id {
                return media(id, startedAt: startedAt, layer: layer)
            }
            return media(id, startedAt: nil)
        }

        overlay = pinned(.overlay, state.overlayMedia)
        // T1.27: Nền, Lớp phủ đang là nguồn vào: tên nguồn và hình nhỏ của nguồn.
        func input(_ layer: LayerKind) -> LayerItem? {
            guard case .input(let ref)? = state.layers[layer] else { return nil }
            return LayerItem(text: environment.inputDisplayName(ref.id), thumb: .input(ref.id))
        }
        overlay = overlay ?? input(.overlay)
        clip = pinned(.clip, state.clipMedia)
        if state.layers[.slide] != nil, let live = state.live,
            let sequence = environment.sequence(for: live.source), let index = sequence.index(of: live)
        {
            let number = String(format: "%02d", index + 1)
            let firstLine = SlideCards.plainText(sequence.slides[index].slide)
                .split(separator: "\n", maxSplits: 1).first.map(String.init)
            let line = firstLine ?? sequence.title
            let key = environment.theme(for: sequence).map {
                ThumbnailKey(slide: sequence.slides[index].slide, theme: $0)
            }
            slide = LayerItem(text: "\(number) · \(line)", thumb: .slide(key, firstLine: line))
        }
        backgroundPinned = state.isBackgroundPinned
        switch state.layers[.background] {
        case .media(let id, let startedAt)?:
            background = media(id, startedAt: startedAt, layer: .background)
        case .background(let value, _)?:
            switch value.kind {
            case .none: break
            case .color:
                background = LayerItem(
                    text: String(localized: "Màu nền"), thumb: value.color.map { .color($0) } ?? .none)
            case .media:
                let name = value.mediaID.flatMap { library?.media[$0]?.originalName } ?? "Media"
                background = LayerItem(text: name, thumb: value.mediaID.map { .media($0) } ?? .none)
            }
        case .input?:
            background = input(.background)
        default:
            break
        }
        if backgroundPinned, background != nil {
            background?.text += " · ghim"
        }
        if case .input(let ref)? = state.layers[.zoom] {
            zoom = LayerItem(text: Self.inputName(ref.id, guests: environment.zoomMeeting.guests.count), thumb: .zoom)
        }
        if let playing = state.audio {
            let info = library?.media[playing.mediaID]
            let name = info?.originalName ?? String(localized: "Âm thanh")
            let queued = state.audioQueue.isEmpty ? "" : " · +\(state.audioQueue.count)"
            let paused = playing.isPaused ? String(localized: "Tạm dừng · ") : ""
            var item = LayerItem(text: paused + name + queued, thumb: .media(playing.mediaID))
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
            audio = library?.media[id].map { LayerItem(text: $0.originalName, thumb: .media(id)) }
        }
        if audioIsOwnTrack {
            soundSource = String(localized: "Âm thanh")
        } else if let clipID = state.clipMedia, clip?.playback != nil, state.mediaMuted != true,
            library?.media[clipID]?.hasAudio != false
        {
            soundSource = String(localized: "Clip/Ảnh")
        } else if audio != nil {
            soundSource = String(localized: "Nền")
        }
    }

    /// Lớp đang phát ra tiếng, cho dòng đầu ô: lớp Âm thanh, video nền có tiếng, hay clip đang phát có tiếng.
    var soundSource: String?

    /// Số lớp hình đang có nội dung.
    var visibleCount: Int {
        [overlay, clip, zoom, slide, background].count { $0 != nil }
    }

    /// Tên nguồn của hàng Zoom: "Sân khấu · 4 người", "Cửa sổ Zoom"…
    nonisolated static func inputName(_ id: InputSourceID, guests: Int) -> String {
        let people = guests > 0 ? UIText.s(" · %@ người", "\(guests)") : ""
        if id == .zoomFeed(.stage) { return "Sân khấu" + people }
        if id == .zoomFeed(.speaker) { return "Người đang nói" }
        if id == .zoomFeed(.share) { return "Màn đang chia sẻ" }
        if id == .zoomWindow { return "Cửa sổ Zoom" }
        for slot in ZoomFeed.slots where id == .zoomFeed(.slot(slot)) {
            return "Khe \(slot)"
        }
        return UIText.s("Nguồn vào %@", "\(id.rawValue)")
    }
}

/// Một hàng của ô Lớp (mẫu `design/live-glance.html`, `.lr`): nhãn lớp, hình nhỏ, tên lớp và nội dung, thời gian
/// còn lại, nút. Hàng có nội dung: nền cửa sổ, viền đậm. Hàng trống: không nền, khung hình gạch đứt có dấu cộng, chữ
/// mờ. Không có vạch trái hay kiểu nổi (Phuoc 2026-12-15).
struct LayerRow: View {
    let kind: LayerTagKind
    let item: LayerItem?
    let keys: String
    let clearHelp: String
    var compact = false
    /// Ô hẹp: bỏ nút Phát lại (``LayerBar/narrowWidth``).
    var narrow = false
    /// Ô rất hẹp: bỏ cả hình nhỏ (``LayerBar/tightWidth``).
    var tight = false
    var dropTarget: MediaTarget?
    var isPinned = false
    var onUnpin: (() -> Void)?
    /// Bấm vào hàng trống.
    var onOpenEmpty: (() -> Void)?
    var onPause: (() -> Void)?
    var onRestart: (() -> Void)?
    /// Đổi ý tại chỗ Khi phát hết (T1.19 PR 3); `nil` ở hàng không có video ghim.
    var onEndAction: ((EndAction?) -> Void)?
    let onClear: () -> Void
    /// Lớp đang được dải tua điều khiển: tô đỏ cam, viền cam (Phuoc 2026-12-20 "Tô dòng đang active để rõ hơn").
    var isTransportActive = false
    @State private var isDropTargeted = false
    @State private var picksCue = false

    /// Đỏ cam đầu dải tô, cùng tông dòng đang chạy ở Chương trình.
    static let redOrange = Color(red: 0xE8 / 255, green: 0x48 / 255, blue: 0x34 / 255)

    /// Hàng có nội dung 28 (26 khi cửa sổ hẹp); hàng trống 20 (phương án C; thấp lại 20/12 để chừa chỗ dải tua clip).
    static let filledHeight: CGFloat = 28
    static let emptyHeight: CGFloat = 20
    private var height: CGFloat { item == nil ? Self.emptyHeight : (compact ? 26 : Self.filledHeight) }
    private var thumbSize: CGSize { compact ? CGSize(width: 36, height: 20) : CGSize(width: 40, height: 22) }

    /// Lớp hình mờ dần khi xoá (TD.3); lớp Âm thanh có đường mờ riêng.
    private var clearHelpText: String {
        kind == .audio
            ? "\(clearHelp) (\(keys))" : UIText.s("%@ (%@). Mờ dần; giữ ⇧ khi bấm: cắt ngay", "\(clearHelp)", "\(keys)")
    }

    private var rowHelp: String {
        if let item { return "\(kind.title): \(item.text)" }
        switch kind {
        case .slide: return String(localized: "Lớp Trang chiếu đang trống")
        case .zoom: return String(localized: "Lớp Zoom đang trống. Bấm F4 để đưa Zoom lên")
        default:
            return UIText.s(
                "Lớp %@ đang trống. Bấm để mở ngăn %@, hoặc thả media vào đây", "\(kind.title)", "\(kind.title)")
        }
    }

    var body: some View {
        let isOn = item != nil
        Group {
            if isOn { filled } else { empty }
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        // Mỗi hàng một khối bo góc riêng, cách nhau 3 (Phuoc 2026-12-20 "Tách dòng ra, không để dính nhau").
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(isOn ? Palette.bgWindow : Palette.bgWindow.opacity(0.4))
                if isOn && isTransportActive {
                    LinearGradient(
                        stops: [
                            .init(color: Self.redOrange.opacity(0.26), location: 0),
                            .init(color: Palette.accent.opacity(0.14), location: 0.7),
                            .init(color: Palette.accent.opacity(0.06), location: 1),
                        ], startPoint: .leading, endPoint: .trailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let playback = item?.playback {
                ProgressStripe(playback: playback)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(
                    isDropTargeted
                        ? Palette.accent
                        : (isOn && isTransportActive
                            ? Palette.accent.opacity(0.6) : (isOn ? Palette.lineStrong : Palette.line)),
                    lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if !isOn { onOpenEmpty?() }
        }
        .help(Text(verbatim: rowHelp))
        .modifier(MediaDropModifier(target: dropTarget, isTargeted: $isDropTargeted))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: rowHelp))
    }

    /// Hàng trống 20 px: nhãn lớp mờ, tên lớp, một vạch mảnh thay chữ "Trống" (Phuoc 2026-12-20 "Không để chữ"),
    /// phím mờ ở mép phải.
    private var empty: some View {
        HStack(spacing: 8) {
            LayerTag(kind: kind, size: 14, dimmed: true)
                .frame(width: 20, height: 16)
            Text(verbatim: kind.title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Palette.text3)
                .layoutPriority(1)
            RoundedRectangle(cornerRadius: 1)
                .fill(Palette.lineStrong)
                .frame(width: 10, height: 2)
                .help(Text(verbatim: kind == .audio ? "Không phát" : "Trống"))
                .accessibilityLabel(Text(verbatim: kind == .audio ? "Không phát" : "Trống"))
            Spacer(minLength: 4)
            Text(verbatim: keys)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Palette.textDisabled)
                .frame(minWidth: 46)
                .accessibilityHidden(true)
        }
        .lineLimit(1)
        .padding(.leading, 8)
        .padding(.trailing, 4)
    }

    /// Hàng có nội dung 28 px: nhãn lớp, hình 40 × 22, một dòng "tên lớp · nội dung", giờ còn lại, nút.
    private var filled: some View {
        let paused = item?.playback?.pausedAt != nil
        return HStack(spacing: 8) {
            LayerTag(kind: kind, size: 16, dimmed: false)
                .frame(width: 20, height: 20)
            if !tight {
                LayerRowThumb(kind: kind, thumb: item?.thumb, isOn: true)
                    .frame(width: thumbSize.width, height: thumbSize.height)
            }
            // Thiếu chỗ thì tên nội dung cắt trước, rồi tên lớp; giờ và nút không bao giờ bị ép.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: kind.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .layoutPriority(1)
                Text(verbatim: item?.text ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.text2)
                    .truncationMode(.tail)
            }
            .lineLimit(1)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .layoutPriority(-1)
            HStack(spacing: 2) {
                if let playback = item?.playback {
                    if let end = item?.end, let onEndAction {
                        LayerEndActionMenu(end: end, onChange: onEndAction) { picksCue = true }
                            .sheet(isPresented: $picksCue) {
                                CuePickerSheet(
                                    sourceID: nil, title: String(localized: "Hết lần phát này thì phát tiếp")
                                ) { target in
                                    onEndAction(.cue(target))
                                }
                            }
                    }
                    if let end = item?.end, end.ended {
                        Text(
                            verbatim: end.cueMissing
                                ? String(localized: "Mất đích · giữ khung cuối")
                                : String(localized: "Đã hết · giữ khung cuối")
                        )
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(end.cueMissing ? Palette.late : Palette.text2)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.trailing, 2)
                    } else {
                        if let end = item?.end, !narrow {
                            EndCountdown(playback: playback, end: end)
                        }
                        RemainingClock(playback: playback)
                            .padding(.trailing, 2)
                    }
                    if let onPause {
                        iconButton(
                            systemImage: paused ? "play.fill" : "pause.fill",
                            help: paused ? String(localized: "Phát tiếp") : String(localized: "Tạm dừng"),
                            action: onPause)
                    }
                    if let onRestart, !narrow {
                        iconButton(
                            systemImage: "arrow.counterclockwise", help: String(localized: "Phát lại từ đầu"),
                            action: onRestart)
                    }
                }
                if let onUnpin, isPinned {
                    Button(action: onUnpin) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Palette.accent)
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.accentSoft))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.accentLine, lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(Text("Đang ghim: bấm để nền trở về theo trang (⇧F2)"))
                    .accessibilityLabel(Text("Cho nền trở về theo trang"))
                }
                Button(action: onClear) {
                    // Nút xoá to 46 × 22 thay chỗ phím (Phuoc 2026-12-20 "đừng nhỏ quá để thuận lợi bấm").
                    HStack(spacing: 4) {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        Text(verbatim: keys).font(.system(size: 11, weight: .medium, design: .monospaced))
                    }
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 46, minHeight: 22)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgWindow))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 2)
                .help(Text(verbatim: clearHelpText))
                .accessibilityLabel(Text(verbatim: clearHelp))
            }
            .fixedSize()
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
    }

    private func iconButton(systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .frame(width: 24, height: 24)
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

/// Mười giây cuối của lần phát không lặp: nói trước việc sắp xảy ra ("rồi giữ khung cuối", "rồi → Nền chào mừng").
private struct EndCountdown: View {
    let playback: LayerItem.Playback
    let end: LayerItem.EndState

    static let window: Double = 10

    /// Lúc vẽ lại: bây giờ, lúc còn `window` giây, lúc hết. Lặp hay tạm dừng thì chỉ bây giờ (dòng không hiện).
    static func wakeDates(_ playback: LayerItem.Playback, now: Date) -> [Date] {
        guard !playback.loops, playback.pausedAt == nil else { return [now] }
        let remaining = playback.progress(at: now).remaining
        guard remaining.isFinite, remaining > 0 else { return [now] }
        var dates = [now]
        if remaining > window { dates.append(now.addingTimeInterval(remaining - window)) }
        dates.append(now.addingTimeInterval(remaining + 0.05))
        return dates
    }

    var body: some View {
        // Chỉ thức dậy đúng lúc vào và ra khỏi mười giây cuối, không mỗi giây: nhịp 1 giây bắt cả cửa sổ chính dàn lại
        // trong suốt bản nhạc (đo CPU 26/12).
        TimelineView(.explicit(Self.wakeDates(playback, now: Date()))) { context in
            let remaining = playback.progress(at: context.date).remaining
            if !playback.loops, playback.pausedAt == nil, remaining <= Self.window, remaining > 0 {
                Text(verbatim: EndActionText.then(end.action, cueName: end.cueName))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(end.cueMissing ? Palette.late : Palette.accent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 150, alignment: .trailing)
                    .help(
                        Text(
                            verbatim: UIText.s(
                                "Còn dưới 10 giây, %@", "\(EndActionText.then(end.action, cueName: end.cueName))")))
            }
        }
    }
}

/// Thời gian còn lại cỡ 14 trên một dòng; tạm dừng thì vàng chanh (di chuột thấy "tạm dừng").
private struct RemainingClock: View {
    let playback: LayerItem.Playback

    var body: some View {
        let paused = playback.pausedAt != nil
        // Vẽ trong Canvas trên chỗ cố định: đổi chữ mỗi giây không dàn lại cửa sổ (xem `TickingText`).
        TickingText(
            interval: 1, font: TickingText.mono(14, .medium),
            color: paused ? Palette.late : Palette.text,
            widthSample: TickingText.digitSample(
                LayerRow.clock(playback.duration.isFinite ? min(max(playback.duration, 600), 359_999) : 600))
        ) { date in
            LayerRow.clock(playback.progress(at: date).remaining)
        }
        .help(Text(verbatim: paused ? String(localized: "Tạm dừng, còn lại") : String(localized: "Còn lại")))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            Text(verbatim: paused ? String(localized: "Tạm dừng, còn lại") : String(localized: "Còn lại")))
    }
}

/// Ô hình 48 × 27 của hàng có nội dung: hình media, trang chiếu thu nhỏ, ô màu nền, lưới Zoom. (Nhánh khung gạch của
/// hàng trống giữ cho chỗ khác dùng.)
private struct LayerRowThumb: View {
    let kind: LayerTagKind
    let thumb: LayerItem.Thumb?
    let isOn: Bool
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Group {
            if isOn {
                content
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
            } else {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .overlay {
                        if kind != .slide && kind != .zoom {
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Palette.textDisabled)
                        }
                    }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch thumb ?? .none {
        case .media(let id):
            if let info = environment.library?.media[id] {
                if info.kind == .audio {
                    AudioThumb()
                } else {
                    MediaThumbnailView(info: info, checkerboard: kind == .overlay)
                }
            } else {
                Color.black
            }
        case .slide(let key, let firstLine):
            SlideThumb(key: key, firstLine: firstLine)
        case .color(let rgba):
            Color(
                .sRGB, red: Double(rgba.red) / 255, green: Double(rgba.green) / 255, blue: Double(rgba.blue) / 255,
                opacity: Double(rgba.alpha) / 255)
        case .zoom:
            ZoomThumb()
        case .input(let id):
            if let image = environment.captureSources.thumbnails[id] {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
            } else if environment.captureSources.list[id] == nil {
                ZoomThumb()
            } else {
                ZStack {
                    Color.black
                    Image(systemName: "video").font(.system(size: 10)).foregroundStyle(Palette.text3)
                }
            }
        case .none:
            Color.black
        }
    }
}

/// Trang chiếu thu nhỏ: lấy ảnh đã dựng của lưới trang nếu có, chưa có thì nền tối và dòng đầu.
private struct SlideThumb: View {
    let key: ThumbnailKey?
    let firstLine: String
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let cache = environment.thumbnails
        let _ = cache.renderedCount
        if let key, let image = cache.image(for: key) {
            Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.23, green: 0.13, blue: 0.09), Color(red: 0.05, green: 0.06, blue: 0.08)],
                    startPoint: .bottomLeading, endPoint: .topTrailing)
                Text(verbatim: firstLine)
                    .font(.system(size: 6, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// Lưới bốn ô như Sân khấu Zoom.
private struct ZoomThumb: View {
    var body: some View {
        let tile = LinearGradient(
            colors: [Color(red: 0.17, green: 0.2, blue: 0.27), Color(red: 0.09, green: 0.1, blue: 0.13)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            GridRow {
                RoundedRectangle(cornerRadius: 1.5).fill(tile)
                RoundedRectangle(cornerRadius: 1.5).fill(tile)
            }
            GridRow {
                RoundedRectangle(cornerRadius: 1.5).fill(tile)
                RoundedRectangle(cornerRadius: 1.5).fill(tile)
            }
        }
        .padding(2)
        .background(Color(red: 0.04, green: 0.05, blue: 0.06))
    }
}

/// Âm thanh không có hình: vạch sóng mờ.
private struct AudioThumb: View {
    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07)
            HStack(spacing: 2) {
                ForEach([0.35, 0.7, 0.5, 0.9, 0.6, 0.8, 0.4, 0.55], id: \.self) { level in
                    Capsule().fill(Color.white.opacity(0.55)).frame(width: 2, height: 18 * level)
                }
            }
        }
    }
}

/// Vạch tiến độ 3 px suốt đáy hàng đang phát (nền mờ, phần đã chạy cam; tạm dừng thì vàng chanh); cập nhật mỗi giây.
private struct ProgressStripe: View {
    let playback: LayerItem.Playback

    var body: some View {
        // Canvas, không `frame(width:)` đổi mỗi giây: không dàn lại cửa sổ (xem `TickingText`).
        TickingProgressStripe(
            interval: 1, track: Color.white.opacity(0.07),
            fill: playback.pausedAt == nil ? Palette.accent : Palette.late
        ) { date in
            playback.progress(at: date).fraction
        }
        .frame(height: 3)
        .frame(maxHeight: .infinity, alignment: .bottom)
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
                if value.hasPrefix(CaptureSourceCard.dragPrefix) {
                    // T1.27: thẻ Nguồn vào thả lên hàng Nền, Lớp phủ là lên lớp đó; hàng Clip không nhận nguồn.
                    let id = InputSourceID(String(value.dropFirst(CaptureSourceCard.dragPrefix.count)))
                    guard target != .clip else { return false }
                    return environment.toggleCaptureSource(id, on: target.layer)
                }
                guard let id = LibraryDrag.mediaIDs(in: [value]).first else { return false }
                return environment.putMedia(id, on: target)
            } isTargeted: {
                isTargeted = $0
            }
        } else {
            content
        }
    }
}
