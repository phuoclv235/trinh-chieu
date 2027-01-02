import AppKit
import CoreModel
import NodeSync
import RenderEngine
import SwiftUI

/// Ô "Lớp" (trước 31/12 gọi "Lớp đang lên màn") của dải màn hình (T1.20, T1.25). Làm gọn 2026-12-29 (Phuoc duyệt mẫu
/// `design/layer-bar-tidy.html` phương án A): ô rộng 260; sáu dòng Âm thanh, Lớp phủ, Clip, Zoom, Trang chiếu, Nền chia
/// đều chiều cao ô (26–48 điểm, thấp hơn thì cuộn), cách nhau 4, không vạch kẻ. Mỗi dòng: nhãn lớp có màu, tên lớp,
/// hình nhỏ, giờ còn lại (lớp đang phát), ghim nền, nút xoá to 48 × 28 kèm phím, rê chuột thì đỏ. Không ghi tên tệp
/// (có khi rê chuột). Lớp không chiếu thì cả dòng mờ; dòng đang chạy có sóng nhẹ như Chương trình (`LiveRowSweep`),
/// tạm dừng thì dải đứng. Thanh tua nằm trên đáy khung LED (``LEDTransportOverlay``); bấm dòng đang chạy để chọn lớp
/// tua, lớp đang tua có viền cam. Phím đi từ lớp dưới lên: F2 Nền, F3 Trang chiếu, F4 Zoom, F5 Clip, F6 Lớp phủ,
/// F7 Âm thanh; "Xoá tất cả F1" ở đầu ô. Dòng trống: bấm vào mở đúng ngăn Media; thả media lên dòng Lớp phủ, Clip,
/// Nền để đưa lên lớp đó.
struct LayerBar: View {
    /// Cửa sổ hẹp hơn 1700 (giữ cho chỗ gọi; dòng nay giãn theo chiều cao ô nên không cần cỡ riêng).
    var compact = false
    /// Tô dòng của lớp mà thanh tua trên khung LED đang điều khiển, bấm dòng đang chạy để chọn lớp tua.
    var tracksTransport = false
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.media.tab") private var mediaTab = MediaRoleTab.background.rawValue
    @AppStorage("live.mediaPanel") private var showsMediaPanel = true
    @AppStorage(InputSourcesSection.tabOpenKey) private var inputsOpen = false
    /// Đã đọc thông báo "Phím lớp đã đổi" (T1.25, hiện một lần sau khi cập nhật).
    @AppStorage("live.layerKeysNotice.t125") private var keysNoticeSeen = false
    @State private var showsKeyTable = false
    /// Bề rộng thật của ô (đo lại khi dải đổi cỡ): hẹp thì đầu ô gọn chữ, rất hẹp thì dòng bỏ hình nhỏ.
    @State private var width: CGFloat = Self.cellWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Bề rộng ô Lớp ở dải màn hình (Phuoc 2026-12-29, mẫu `design/layer-bar-tidy.html`): 260 thay 330, thanh tua
    /// chuyển lên đáy khung LED.
    static let cellWidth: CGFloat = 260
    /// Dưới bề rộng này đầu ô chỉ ghi "Lớp", nút Xoá tất cả chỉ còn ✕ F1.
    static let narrowWidth: CGFloat = 250
    /// Dưới bề rộng này dòng bỏ hình nhỏ.
    static let tightWidth: CGFloat = 220
    /// Sáu dòng chia đều chiều cao ô (Phuoc 2026-12-29 "giãn chiều cao tương ứng theo chiều cao khung"), trong
    /// khoảng này. Ô thấp (cửa sổ 1280) thì khe hẹp lại và dòng co tiếp tới ``rowFloorHeight`` để sáu dòng luôn thấy
    /// trọn khi live (2026-12-30: dòng Nền bị mép khay che nửa); thấp hơn nữa mới cuộn.
    static let rowMinHeight: CGFloat = 26
    static let rowFloorHeight: CGFloat = 20
    static let rowMaxHeight: CGFloat = 48
    static let rowGap: CGFloat = 4
    static let compactRowGap: CGFloat = 2
    static let rowCount: CGFloat = 6

    private var isNarrow: Bool { width < Self.narrowWidth }
    private var isTight: Bool { width < Self.tightWidth }

    /// Chiều cao mỗi dòng và khe giữa các dòng khi chia đều `available` cho sáu dòng: đủ chỗ thì khe 4, dòng 26 tới
    /// 48; thiếu thì khe 2 và dòng co tới 20.
    static func rowFit(available: CGFloat) -> (height: CGFloat, gap: CGFloat) {
        let even = ((available - rowGap * (rowCount - 1)) / rowCount).rounded(.down)
        if even >= rowMinHeight {
            return (min(rowMaxHeight, even), rowGap)
        }
        let compact = ((available - compactRowGap * (rowCount - 1)) / rowCount).rounded(.down)
        return (max(rowFloorHeight, min(rowMinHeight, compact)), compactRowGap)
    }

    var body: some View {
        let summary = LayerBarSummary(environment: environment)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 6) {
                BandFoldButton()
                // Tên khung ngắn như CẢNH, MEDIA (Phuoc 2026-12-31 "Đổi chữ LỚP ĐANG LÊN MÀN thành gì đó cho ngắn gọn").
                Text("Lớp")
                    .blockTitleStyle()
                    .lineLimit(1)
                    .fixedSize()
                headline(summary)
                    .layoutPriority(-1)
                Spacer(minLength: 4)
            }
            // Xoá tất cả to, hết bề ngang ô, kiểu nút pad (Phuoc 2026-12-30 "Cho Nút F1 to hơn").
            clearAllButton(summary)
            if !keysNoticeSeen {
                keysNotice
            }
            GeometryReader { proxy in
                let fit = Self.rowFit(available: proxy.size.height)
                let needed = fit.height * Self.rowCount + fit.gap * (Self.rowCount - 1)
                let rows = VStack(spacing: fit.gap) { rowStack(summary, height: fit.height) }
                if needed > proxy.size.height + 0.5 {
                    ScrollView { rows }.scrollIndicators(.never)
                } else {
                    rows
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
        }
    }

    /// Sáu dòng, từ trên xuống: Âm thanh, Lớp phủ, Clip, Zoom, Trang chiếu, Nền (cách đều, không vạch kẻ).
    @ViewBuilder private func rowStack(_ summary: LayerBarSummary, height: CGFloat) -> some View {
        LayerRow(
            kind: .audio, item: summary.audio, keys: "F7",
            clearHelp: String(localized: "Tắt tiếng media đang phát"),
            height: height, tight: isTight, onOpenEmpty: openAction(.audio),
            onSelect: summary.audioIsOwnTrack ? selectAction(.audio) : nil,
            onClear: { environment.clearAudio() },
            isTransportActive: isActive(.audio), order: 0,
            onSeek: summary.audioIsOwnTrack ? seekAction(.audio) : nil, transportLayer: .audio)
        mediaRow(
            .overlay, summary.overlay, target: .overlay, keys: "F6",
            clearHelp: String(localized: "Xoá lớp phủ"), height: height, order: 1)
        mediaRow(
            .clip, summary.clip, target: .clip, keys: "F5", clearHelp: String(localized: "Xoá lớp Clip"),
            height: height, order: 2)
        row(.zoom, summary.zoom, keys: "F4", clearHelp: String(localized: "Gỡ Zoom khỏi màn"), height: height, order: 3)
        {
            clearZoom()
        }
        row(.slide, summary.slide, keys: "F3", clearHelp: String(localized: "Xoá lớp chữ"), height: height, order: 4) {
            environment.clearLayerFromButton(.slide)
        }
        mediaRow(
            .background, summary.background, target: .background, keys: "F2",
            clearHelp: String(localized: "Xoá lớp nền"), height: height,
            isPinned: summary.backgroundPinned, order: 5)
    }

    private func isActive(_ layer: TransportLayer) -> Bool {
        tracksTransport && environment.activeTransport?.layer == layer
    }

    /// Bấm dòng đang chạy: thanh tua trên khung LED chuyển sang lớp này (chỉ khi lớp đó tua được).
    private func selectAction(_ layer: TransportLayer) -> (() -> Void)? {
        guard tracksTransport else { return nil }
        let environment = environment
        return {
            if environment.transportInfos.contains(where: { $0.layer == layer }) {
                environment.transportChoice = layer
            }
        }
    }

    /// "Xoá tất cả F1" ở đầu ô; rê chuột thì đỏ như nút xoá từng dòng (Phuoc 2026-12-29).
    private func clearAllButton(_ summary: LayerBarSummary) -> some View {
        Button {
            environment.send(.clearAll)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                Text("Xoá tất cả")
                Text(verbatim: "F1")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.25)))
            }
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34)
        }
        .buttonStyle(ClearButtonStyle(enabled: summary.hasAnything, fill: LayerRow.padOn))
        .disabled(!summary.hasAnything)
        // Bấm xong thì nút mờ đi êm, cùng lúc các dòng rút (Phuoc 2026-12-30).
        .opacity(summary.hasAnything ? 1 : 0.55)
        .animation(reduceMotion ? nil : .easeOut(duration: RowDeparture.controlsDuration), value: summary.hasAnything)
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
            .buttonStyle(.hoverPlain)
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
            .buttonStyle(.hoverPlain)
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
            Lamp(style: count > 0 && isLive ? .breathing(Palette.ok) : .idle)
            if !isLive {
                // Nút LIVE tắt (T1.25): lớp vẫn chạy, chưa ra màn LED.
                Text(verbatim: UIText.s("%@ lớp", "\(count)")).fontWeight(.medium).foregroundStyle(Palette.text2)
                    + Text(" · chưa ra LED")
            } else if count > 0 {
                let strong = { (text: String) in
                    Text(verbatim: text).fontWeight(.medium).foregroundStyle(Palette.text2)
                }
                let sound =
                    isNarrow
                    ? Text(verbatim: "")
                    : (summary.soundSource.map { Text(" · tiếng ") + strong($0) } ?? Text(verbatim: ""))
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
        _ kind: LayerTagKind, _ item: LayerItem?, keys: String, clearHelp: String, height: CGFloat, order: Int,
        onClear: @escaping () -> Void
    ) -> LayerRow {
        LayerRow(
            kind: kind, item: item, keys: keys, clearHelp: clearHelp, height: height, tight: isTight,
            onOpenEmpty: openAction(kind), onClear: onClear, order: order)
    }

    private func mediaRow(
        _ kind: LayerTagKind, _ item: LayerItem?, target: MediaTarget, keys: String, clearHelp: String,
        height: CGFloat, isPinned: Bool = false, order: Int
    ) -> LayerRow {
        let layer = kind.layer ?? .background
        let transport: TransportLayer =
            switch target {
            case .clip: .clip
            case .overlay: .overlay
            case .background: .background
            }
        return LayerRow(
            kind: kind, item: item, keys: keys, clearHelp: clearHelp, height: height, tight: isTight,
            dropTarget: target,
            isPinned: isPinned, onUnpin: { _ = environment.unpinBackground() }, onOpenEmpty: openAction(kind),
            onSelect: selectAction(transport),
            onClear: { environment.clearLayerFromButton(layer) },
            isTransportActive: isActive(transport), order: order, onSeek: seekAction(transport),
            transportLayer: transport)
    }

    /// Kéo ngang trên dòng đang phát rồi thả: tua lớp đó tới chỗ thả (Phuoc 2026-12-30, thay vạch tua ở đáy dòng);
    /// lệch từ 2 giây thì có nút "Quay lại" 5 giây.
    private func seekAction(_ layer: TransportLayer) -> ((Double) -> Void)? {
        guard tracksTransport else { return nil }
        let environment = environment
        return { seconds in
            environment.seekTransportFromDrag(layer, to: seconds, source: .layerRow)
        }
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
        ("F5", .clip, String(localized: "Clip")),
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
    /// Lần phát video ghim ở lớp: hình nhỏ chạy theo khung của bản xem trước (``LiveVideoThumb``). `nil` với ảnh, chữ,
    /// âm thanh, nền theo mẫu.
    var playbackID: UUID?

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
            var videoPlayback: UUID?
            if let layer, info.kind == .video, case .media(_, let since)? = state.layers[layer] {
                let override = state.layerEndOverride[layer]
                let action = override ?? info.effectiveEndAction
                let playbackID = SceneResolver.pinnedPlaybackID(id, since: since, layer: layer)
                videoPlayback = playbackID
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
            return LayerItem(text: name, thumb: .media(id), playback: playback, end: end, playbackID: videoPlayback)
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
        // Đang mờ dần sau F7 hay nút xoá: dòng rút ngay như các lớp khác, không đợi hết lúc mờ (Phuoc 2026-12-31
        // "Bấm clear âm thanh thì animation dải không chạy liền").
        if let playing = state.audio, playing.fadeOutUntil == nil {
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
            soundSource = String(localized: "Clip")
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

/// Một hàng của ô Lớp (mẫu `design/layer-bar-tidy.html`, Phuoc duyệt 2026-12-29): nhãn lớp, tên lớp, hình nhỏ, giờ
/// còn lại, nút xoá. Không ghi tên tệp (có khi rê chuột). Lớp không chiếu thì cả dòng mờ; dòng đang chạy có sóng nhẹ
/// như Chương trình. Nút tạm dừng, phát lại, "khi phát hết" nằm ở thanh tua trên khung LED. Không có vạch trái hay
/// kiểu nổi (Phuoc 2026-12-15).
struct LayerRow: View {
    let kind: LayerTagKind
    let item: LayerItem?
    let keys: String
    let clearHelp: String
    /// Mọi dòng cao bằng nhau, chia đều chiều cao ô (``LayerBar/rowFit(available:)``), dòng trống cũng vậy.
    var height: CGFloat = LayerBar.rowMinHeight
    /// Ô rất hẹp: bỏ hình nhỏ (``LayerBar/tightWidth``).
    var tight = false
    var dropTarget: MediaTarget?
    var isPinned = false
    var onUnpin: (() -> Void)?
    /// Bấm vào hàng trống.
    var onOpenEmpty: (() -> Void)?
    /// Bấm vào dòng đang chạy: chọn lớp cho thanh tua trên khung LED.
    var onSelect: (() -> Void)?
    let onClear: () -> Void
    /// Lớp đang được thanh tua điều khiển: viền cam (Phuoc 2026-12-20 "Tô dòng đang active để rõ hơn").
    var isTransportActive = false
    /// Vị trí dòng từ trên xuống (0 là Âm thanh), cho nhịp quét lần lượt khi F1.
    var order = 0
    /// Kéo ngang trên dòng đang phát để tua (giây); `nil` thì dòng không tua được.
    var onSeek: ((Double) -> Void)?
    /// Lớp của dải tua ứng với dòng: hình thu nhỏ khi kéo, nút "Quay lại" sau khi thả.
    var transportLayer: TransportLayer?
    /// Vị trí đang kéo (0...1), hiện ô hình và giờ theo tay; thả tay mới tua.
    @State private var dragFraction: Double?
    /// Chuột đã ra khỏi dòng (lên, xuống quá ``cancelMargin``): thả tay lúc này không tua; kéo vào lại là tua tiếp.
    @State private var dragOutside = false
    /// Đã nhấn Esc trong lần kéo này: thả tay không tua (Phuoc chọn A 2026-12-30).
    @State private var dragCancelled = false
    /// Chuột còn giữ sau khi bắt đầu kéo (kể cả sau Esc), để lần kéo của cùng cú giữ không mở lại.
    @State private var dragActive = false
    /// "Đã huỷ tua" hiện chừng một giây sau khi thả tay ở lần kéo đã huỷ.
    @State private var cancelNotice = false
    @State private var thumbnails = ClipFrameThumbnailer()
    @State private var rowWidth: CGFloat = 1
    /// Phần màu đã quét vào (0...1) khi lớp vừa lên.
    @State private var entry: CGFloat = 1
    @State private var isDropTargeted = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Bóng của dòng vừa xoá (Phuoc 2026-12-30): nút xoá mờ đi, rồi phần tô sáng của cả dòng rút từ phải về trái và
    /// chìm xuống. Chỉ là hình trên màn điều khiển: lệnh xoá đã gửi lõi ngay lúc bấm, LED không chờ hiệu ứng này.
    @State private var departing: LayerItem?
    /// Dòng vừa gỡ đang ghim: giữ chấm ghim tới khi mép quét đẩy nó ra cùng hình nhỏ.
    @State private var departedPinned = false
    /// Ghim của lần lớp còn lên gần nhất: gỡ nền thì `isPinned` về false cùng lúc `item` về nil, nên phải nhớ trước.
    @State private var pinSeen = false
    @State private var departure = RowDeparture()
    /// Mỗi lần bắt đầu hay huỷ một lượt rút tăng số này, để phần kết của lượt cũ không gỡ bóng của lượt mới.
    @State private var departureID = 0
    /// Nội dung của hình nhỏ đầu dòng. Giữ lại sau khi xoá lớp để hình còn rút ra mép trái (``leadShown``).
    @State private var leadItem: LayerItem?
    /// Hình nhỏ đang phủ ô đầu dòng; `false` thì nằm ngoài mép trái, biểu tượng lớp hiện lại.
    @State private var leadShown = false
    /// Tăng mỗi lần đổi sang nội dung khác khi lớp đang lên: hình mới trượt vào đè, hình cũ lùi phải và mờ đi.
    @State private var leadGeneration = 0

    /// Ô đầu dòng rộng cố định cho mọi dòng (hình nhỏ cao bằng dòng, 16:9, tối đa 68 điểm, cắt giữa): tên lớp mọi
    /// dòng luôn thẳng một hàng, hình nhỏ không đẩy chữ (Phuoc 2026-12-30, mẫu `design/layer-seek-cancel.html`).
    static let leadMaxWidth: CGFloat = 68
    /// Hình nhỏ trượt vào, rút ra: 240 ms, ra nhanh vào êm (như phiến chọn trượt).
    static let leadSlide = Animation.timingCurve(0.22, 0.9, 0.24, 1, duration: 0.24)
    /// Nút xoá nằm trong dải màu của dòng, ngăn với nút lớp bằng dải 1 điểm màu nền ô (Phuoc 2026-12-30 21:20,
    /// 21:34 "có dải 1 điểm ngăn nút clear"), cao bằng dòng.
    static let clearGap: CGFloat = 1
    /// Khe giữa ô đầu dòng và chữ; bóng gỡ lớp phủ cả khe này (``ghost(_:)``).
    static let leadSpacing: CGFloat = 6
    static let clearWidth: CGFloat = 52

    /// Hình cả dòng (nút lớp + nút xoá): bo 4 bốn góc.
    static let rowShape = RoundedRectangle(cornerRadius: padRadius, style: .continuous)

    /// Dòng không chiếu: dải trắng rất nhạt cho thấy còn nút khi mọi lớp cùng trống (Phuoc 2026-12-30 21:29).
    static let idleBand = Color.white.opacity(0.045)

    private var leadWidth: CGFloat { Self.leadWidth(height: height, tight: tight) }

    /// Bề rộng ô đầu dòng: 16:9 theo chiều cao dòng, tối đa ``leadMaxWidth``; ô rất hẹp thì chỉ chỗ biểu tượng.
    static func leadWidth(height: CGFloat, tight: Bool) -> CGFloat {
        tight ? 30 : min(leadMaxWidth, (height * 16 / 9).rounded())
    }

    /// Hình nút lớp: bo 4 bên trái, 1 ở mép giáp nút xoá.
    static let padShape = UnevenRoundedRectangle(
        topLeadingRadius: padRadius, bottomLeadingRadius: padRadius, bottomTrailingRadius: 1, topTrailingRadius: 1)

    /// Cột tên lớp cố định (72: vừa "Background"), để hình nhỏ không trồi sụt theo độ dài tên
    /// (Phuoc 2026-12-30). Tên dài hơn thì cắt "…", tên đầy đủ ở tooltip của dòng.
    static let titleWidth: CGFloat = 72

    /// Nút pad: đang lên #2C2C30, không chiếu #222225, bo 4 (mẫu `design/layer-pads.html`).
    static let padOn = Color(.sRGB, red: 0x2C / 255, green: 0x2C / 255, blue: 0x30 / 255)
    static let padOff = Color(.sRGB, red: 0x22 / 255, green: 0x22 / 255, blue: 0x25 / 255)
    static let padRadius: CGFloat = 4

    /// Màu quét vào từ trái sang khi lớp vừa lên; giảm chuyển động thì hiện ngay.
    private func beginEntry() {
        guard !reduceMotion else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { entry = 0 }
        withAnimation(.easeOut(duration: 0.5)) { entry = 1 }
    }

    /// Ra khỏi dòng quá chừng này (điểm, lên hay xuống) là huỷ khi thả tay.
    static let cancelMargin: CGFloat = 14

    /// Lần kéo đang có hiệu lực (chưa Esc, chuột còn trong dòng): vị trí đích để vẽ phần tô và vạch.
    private var liveDragFraction: Double? {
        dragCancelled || dragOutside ? nil : dragFraction
    }

    /// Kéo ngang tối thiểu 4 điểm mới là tua; bấm không kéo vẫn là chọn lớp. Esc hoặc kéo ra khỏi dòng là huỷ.
    private func seekGesture(_ playback: LayerItem.Playback?) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if !dragActive {
                    dragActive = true
                    dragCancelled = false
                    // Esc đi qua bộ nghe phím Trực tiếp trước (Esc của khung Media, của lớp): giao cho lần kéo.
                    SeekDragCancel.handler = { dragCancelled = true }
                }
                guard !dragCancelled, trackWidth > 0 else { return }
                dragFraction = Self.trackFraction(x: value.location.x, leadWidth: leadWidth, rowWidth: rowWidth)
                dragOutside =
                    value.location.y < -Self.cancelMargin || value.location.y > height + Self.cancelMargin
            }
            .onEnded { _ in
                let cancelled = dragCancelled || dragOutside
                let fraction = dragFraction
                dragFraction = nil
                dragOutside = false
                dragCancelled = false
                dragActive = false
                SeekDragCancel.handler = nil
                if cancelled {
                    showCancelNotice()
                } else if let fraction, let playback, playback.duration.isFinite {
                    onSeek?(fraction * playback.duration)
                }
            }
    }

    private func showCancelNotice() {
        cancelNotice = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.1))
            cancelNotice = false
        }
    }

    /// Ô hình khi kéo: khung của điểm sẽ tới (video), giờ và khoảng lệch; huỷ thì mờ và ghi lý do.
    @ViewBuilder private func seekPeek(_ fraction: Double, playback: LayerItem.Playback) -> some View {
        if let layer = transportLayer, let info = environment.transportInfos.first(where: { $0.layer == layer }) {
            let seconds = fraction * playback.duration
            let lift = opensPeekUp ? -(height + Self.peekGap) : height + Self.peekGap
            FramePeek(
                info: info, seconds: seconds, delta: seconds - info.position(at: .now), thumbnails: thumbnails,
                notice: dragCancelled
                    ? String(localized: "Đã huỷ tua") : dragOutside ? String(localized: "Thả tay: không tua") : nil
            )
            .fixedSize()
            .offset(
                x: min(
                    max(0, leadWidth + trackWidth * fraction - FramePeek.width / 2), max(0, rowWidth - FramePeek.width)),
                y: lift
            )
            .allowsHitTesting(false)
        }
    }

    /// Đường tua: từ mép phải hình nhỏ tới hết nút lớp (Phuoc 2026-12-31 "gạch seeker chạy từ mép phải thumbnail").
    private var trackWidth: CGFloat { max(1, rowWidth - leadWidth) }

    /// Vị trí kéo trên đường tua (0...1): mép phải hình nhỏ là 0, mép phải nút lớp là 1.
    static func trackFraction(x: CGFloat, leadWidth: CGFloat, rowWidth: CGFloat) -> Double {
        let track = max(1, rowWidth - leadWidth)
        return min(max(Double((x - leadWidth) / track), 0), 1)
    }

    /// Khe giữa dòng và hình xem trước khi tua.
    static let peekGap: CGFloat = 6

    /// Hình xem trước mở lên trên khi bên dưới không đủ chỗ trong ô Lớp (hàng cuối luôn mở lên; dòng thấp ở cửa sổ
    /// 1180 thì Clip cũng mở lên), để giờ dưới hình không bị mép ô cắt (Mac Studio chấm PR 678).
    private var opensPeekUp: Bool {
        let isVideo = environment.transportInfos.first(where: { $0.layer == transportLayer })?.isVideo ?? true
        return Self.peekOpensUp(order: order, rowHeight: height, peekHeight: isVideo ? Self.videoPeekHeight : 30)
    }

    /// Cao của hình xem trước có hình (hình 81 + giờ + lề).
    static let videoPeekHeight: CGFloat = 112
    /// Bên dưới dòng thứ `order` (0 là trên cùng) không đủ chỗ cho hình cao `peekHeight` thì mở lên trên.
    static func peekOpensUp(order: Int, rowHeight: CGFloat, peekHeight: CGFloat) -> Bool {
        let below = max(0, LayerBar.rowCount - 1 - CGFloat(order)) * (rowHeight + LayerBar.rowGap)
        return below < peekHeight + peekGap
    }

    /// Nhãn "Quay lại", "Đã huỷ tua" nằm ngay trên dòng (dòng Âm thanh trên cùng thì ngay dưới, để không đè nút Xoá
    /// tất cả), không che dải.
    private func noteLift(_ noteHeight: CGFloat) -> CGFloat {
        order == 0 ? height + 4 : -(noteHeight + 4)
    }

    private var isUndoShown: Bool {
        guard let transportLayer, let offer = environment.seekUndo else { return false }
        return offer.source == .layerRow && offer.layer == transportLayer
    }

    /// Lớp không chiếu: chữ và biểu tượng nhạt (Phuoc 2026-12-30 21:26 "Lúc inactive thì màu xám thật nhạt, text
    /// nhạt").
    static let emptyOpacity: Double = 0.32

    /// Lớp hình mờ dần khi xoá (TD.3); lớp Âm thanh có đường mờ riêng.
    private var clearHelpText: String {
        kind == .audio
            ? "\(clearHelp) (\(keys))" : UIText.s("%@ (%@). Mờ dần; giữ ⇧ khi bấm: cắt ngay", "\(clearHelp)", "\(keys)")
    }

    /// Tên tệp không ghi trên dòng (Phuoc 2026-12-29 "bỏ tên file"): rê chuột thì hiện ở đây.
    private var rowHelp: String {
        if let item {
            var text = "\(kind.title): \(item.text)"
            if let end = item.end, end.ended {
                text +=
                    " · "
                    + (end.cueMissing
                        ? String(localized: "Mất đích · giữ khung cuối") : String(localized: "Đã hết · giữ khung cuối"))
            }
            if onSelect != nil, item.playback != nil {
                text += " · " + String(localized: "Bấm để tua lớp này")
            }
            if onSeek != nil, item.playback != nil {
                text += " · " + String(localized: "Kéo ngang trên dòng để tua; Esc hoặc kéo ra ngoài để huỷ")
            }
            return text
        }
        switch kind {
        case .slide: return String(localized: "Lớp Trang chiếu đang trống")
        case .zoom: return String(localized: "Lớp Zoom đang trống. Bấm F4 để đưa Zoom lên")
        default:
            return UIText.s(
                "Lớp %@ đang trống. Bấm để mở ngăn %@, hoặc thả media vào đây", "\(kind.title)", "\(kind.title)")
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            pad
            Rectangle()
                .fill(Palette.bgPanel)
                .frame(width: Self.clearGap)
                .accessibilityHidden(true)
            clearSegment
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        // Dải màu chạy suốt cả dòng, qua cả nút xoá (Phuoc 2026-12-30 21:20).
        .background { band }
        .overlay {
            if let departing {
                let id = departureID
                ghost(departing)
                    .id(id)
                    .onAppear { runDeparture(id) }
            }
        }
        .overlay(alignment: .topTrailing) {
            // Lỡ thả tay: "Quay lại 1:23" 5 giây ngay ngoài dòng (Phuoc chọn A 2026-12-30; 2026-12-31 không gì che
            // dải): kéo tua tiếp trên dòng vẫn ăn ngay. Dời hẳn ra ngoài bằng `offset` (``noteLift``).
            // Đang kéo lần mới: ẩn nhãn của lần trước, không đè ô giờ (Mac Studio chấm PR 678).
            // Gắn ở dòng, không ở nút lớp: `contentShape` của nút lớp chỉ nhận chuột trong khung dòng nên nút nằm ngoài
            // khung bấm không ăn (Phuoc 2027-01-02 "Nút quay lại khi tua click không thấy tác dụng").
            if let transportLayer, dragFraction == nil {
                SeekUndoButton(source: .layerRow, layer: transportLayer)
                    .offset(y: noteLift(SeekUndoButton.height))
                    .padding(.trailing, Self.clearWidth + Self.clearGap)
            }
        }
        .overlay(alignment: .topTrailing) {
            if cancelNotice {
                SeekCancelNotice()
                    .offset(y: noteLift(SeekCancelNotice.height))
                    .padding(.trailing, Self.clearWidth + Self.clearGap)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            leadItem = item
            leadShown = item != nil
        }
        // Ô hình, nút Quay lại nổi lên trên các dòng khác của ô.
        .zIndex(dragFraction != nil || cancelNotice || isUndoShown ? 1 : 0)
    }

    /// Nút lớp: ô đầu dòng, tên, giờ; nền tiến độ, kéo tua, thả media.
    private var pad: some View {
        let isOn = item != nil
        let playback = item?.playback
        let ended = item?.end?.ended == true
        // Lớp không chiếu: chữ và biểu tượng nhạt, dải gần trong suốt (``band``). Đang gỡ thì ô đầu dòng giữ rõ tới khi
        // mép quét đẩy hình ra, không tối trước (Mac Studio 01/01); biểu tượng hiện lại tự nhạt dần (``SweepEdge``).
        let dim = isOn || isDropTargeted ? 1 : Self.emptyOpacity
        return HStack(spacing: Self.leadSpacing) {
            lead.opacity(sweeping ? 1 : dim)
            Group {
                if let item { filled(item) } else { empty }
            }
            .opacity(dim)
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .overlay {
            if isDropTargeted {
                Self.padShape.strokeBorder(Palette.accent, lineWidth: 1)
            }
        }
        .overlay(alignment: .topLeading) {
            if isOn || sweeping, isPinned || departedPinned, let onUnpin {
                let side = PinBadge.fitting(leadWidth: leadWidth)
                let inset: CGFloat = side < PinBadge.side ? 2 : 3
                pinBadge(onUnpin, side: side)
                    .offset(x: leadWidth - side - inset, y: inset)
                    // Chấm ghim đi theo hình nhỏ khi mép quét đẩy hình ra.
                    .modifier(
                        SweepEdge(
                            reveal: sweepReveal, span: sweepSpan, part: .picture(lead: leadWidth), active: sweeping)
                    )
                    .allowsHitTesting(isOn)
            }
        }
        // Hình xem trước khi tua: mở xuống dưới dòng; hai hàng dưới cùng mở lên trên (Phuoc chọn 2026-12-31). Canh theo
        // mép dưới hay mép trên của dòng rồi dời hẳn ra ngoài dòng, nên không bao giờ che dải đang tua.
        .overlay(alignment: opensPeekUp ? .bottomLeading : .topLeading) {
            if let dragFraction, let playback {
                seekPeek(dragFraction, playback: playback)
            }
        }
        .background {
            if dragFraction != nil {
                // Esc khi đang kéo: huỷ, không tua (dự phòng khi bộ nghe phím Trực tiếp không chạy).
                Button("") { dragCancelled = true }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            rowWidth = $0
        }
        .onChange(of: isPinned, initial: true) { _, pinned in
            if item != nil || pinned { pinSeen = pinned }
        }
        .onChange(of: item) { old, new in
            if new != nil {
                pinSeen = isPinned
                // Bật lại lớp giữa chừng: hiệu ứng nhường ngay cho nội dung mới.
                cancelDeparture()
                if old == nil { beginEntry() }
            } else if let old {
                beginDeparture(old)
            }
            updateLead(old: old, new: new)
        }
        .contentShape(Rectangle())
        .gesture(seekGesture(playback), including: onSeek != nil && playback != nil && !ended ? .all : .subviews)
        .onTapGesture {
            if !isOn {
                onOpenEmpty?()
            } else if playback != nil {
                onSelect?()
            }
        }
        .help(Text(verbatim: rowHelp))
        .modifier(MediaDropModifier(target: dropTarget, isTargeted: $isDropTargeted))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: rowHelp))
    }

    /// Dải màu của cả dòng (Phuoc 2026-12-30 21:20–21:34): không chiếu thì trắng rất nhạt; đang lên thì cam rực, sóng
    /// chạy (tạm dừng thì đứng); phần đã phát cam sáng hơn phần còn lại một chút; đã hết thì vàng chanh. Màu quét vào
    /// từ trái khi lớp vừa lên.
    private var band: some View {
        let isOn = item != nil
        let playback = item?.playback
        let ended = item?.end?.ended == true
        let isPaused = playback?.pausedAt != nil
        return ZStack {
            // Nền luôn phủ kín dòng: ZStack rỗng (dòng trống) có cỡ 0 nên nền đặt bằng `.background` không hiện.
            Rectangle().fill(isOn ? AnyShapeStyle(Self.padOn) : AnyShapeStyle(Self.idleBand))
            ZStack {
                if isOn {
                    if ended {
                        // Đã hết, giữ khung cuối: phủ vàng chanh, không sóng.
                        LinearGradient(
                            colors: [Palette.late.opacity(0.26), Palette.late.opacity(0.05)], startPoint: .leading,
                            endPoint: .trailing)
                    } else {
                        LiveRowSweep(fades: false, moves: !isPaused, vivid: true)
                        if isTransportActive {
                            Palette.accent.opacity(0.10)
                        }
                    }
                    if let playback, !ended {
                        // Mốc tính trên nút lớp (chỗ kéo tua), phần còn lại phủ tới hết nút xoá.
                        ProgressShade(
                            playback: playback, override: liveDragFraction, start: leadWidth, span: rowWidth)
                    }
                }
            }
            .mask(alignment: .leading) {
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        Rectangle().frame(width: proxy.size.width * entry)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .clipShape(Self.rowShape)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Ghim nền thành chấm cam ở góc hình nhỏ, không chiếm bề ngang để giờ còn lại luôn có chỗ (Phuoc 2026-12-30:
    /// dòng Nền ở cửa sổ 1920 mất giờ vì nút ghim 22 điểm). Bấm chấm để nền trở về theo trang.
    private func pinBadge(_ onUnpin: @escaping () -> Void, side: CGFloat) -> some View {
        Button(action: onUnpin) {
            PinBadge(side: side)
        }
        .buttonStyle(.hoverPlain)
        .help(Text("Đang ghim: bấm để nền trở về theo trang (⇧F2)"))
        .accessibilityLabel(Text("Cho nền trở về theo trang"))
    }

    /// Ô đầu dòng: biểu tượng lớp ở giữa; lớp lên màn thì hình nhỏ cao hết dòng trượt từ mép trái vào phủ biểu tượng,
    /// xoá lớp thì hình rút ra trái và biểu tượng hiện lại (Phuoc 2026-12-30 "Hình trượt ok").
    private var lead: some View {
        let width = leadWidth
        let showsPicture = !tight
        return ZStack(alignment: .leading) {
            LayerTag(kind: kind, size: 16, dimmed: false)
                .frame(width: 18, height: 18)
                .frame(maxWidth: .infinity)
                .modifier(
                    SweepEdge(
                        reveal: sweepReveal, span: sweepSpan, part: .icon(lead: width, dim: Self.emptyOpacity),
                        active: sweeping,
                        idle: showsPicture && leadShown ? 0 : 1))
            if showsPicture, let leadItem {
                leadPicture(leadItem)
                    .frame(width: width, height: height)
                    .clipped()
                    .id(leadGeneration)
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .leading),
                            removal: .offset(x: width * 0.4).combined(with: .opacity))
                    )
                    .offset(x: leadShown ? 0 : -width)
                    // Gỡ lớp: mép quét tới ô đầu dòng thì đẩy hình ra trái (``SweepEdge``).
                    .modifier(
                        SweepEdge(
                            reveal: sweepReveal, span: sweepSpan, part: .picture(lead: width), active: sweeping))
            }
        }
        .frame(width: width, height: height)
        // Khít dải: bo hai góc trái theo góc dòng, mép phải thẳng (Phuoc 2026-12-31).
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Self.padRadius, bottomLeadingRadius: Self.padRadius))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func leadPicture(_ item: LayerItem) -> some View {
        if kind == .audio {
            // Âm thanh không có hình: khối sóng nhảy theo nhịp khi đang phát, tạm dừng thì nằm yên.
            AudioWaveBox(
                playing: item.playback.map { $0.pausedAt == nil } ?? false, meter: environment.audioPlayer.meter)
        } else if let playbackID = item.playbackID, !reduceMotion {
            // Video ghim ở lớp: chạy theo clip 5 khung/giây bằng khung có sẵn của bản xem trước; ảnh đại diện ở dưới
            // hiện lại khi bản xem trước không vẽ video này.
            LayerRowThumb(kind: kind, thumb: item.thumb, isOn: true, bare: true)
                .overlay {
                    LiveVideoThumb(
                        playbackID: playbackID,
                        playing: (item.playback.map { $0.pausedAt == nil } ?? true) && !(item.end?.ended ?? false),
                        engine: environment.engine)
                }
        } else {
            LayerRowThumb(kind: kind, thumb: item.thumb, isOn: true, bare: true)
        }
    }

    /// Lớp lên: hình trượt vào. Đổi nội dung khi đang lên: hình mới trượt vào đè. Xoá: hình rút ra trái, giữ nội dung
    /// cũ tới khi rút xong. Giảm chuyển động thì đổi tức thì.
    private func updateLead(old: LayerItem?, new: LayerItem?) {
        let slide = reduceMotion ? nil : Self.leadSlide
        if let new {
            if old == nil {
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) {
                    leadItem = new
                    leadGeneration += 1
                }
                withAnimation(slide) { leadShown = true }
            } else if old?.thumb != new.thumb {
                withAnimation(slide) {
                    leadItem = new
                    leadGeneration += 1
                }
            } else {
                leadItem = new
            }
        } else if departing == nil || reduceMotion {
            withAnimation(slide) { leadShown = false }
        }
        // Đang gỡ (``runDeparture(_:)``): hình đứng yên tới khi mép quét đẩy nó ra, rồi `leadShown` mới về false.
    }

    /// Đang chạy hiệu ứng gỡ một mép quét (không tính Giảm chuyển động).
    private var sweeping: Bool { departing != nil && !reduceMotion }
    private var sweepReveal: CGFloat { departing != nil ? departure.reveal : 1 }
    /// Bề rộng cả dòng, gồm khe và nút xoá: mép quét đi hết quãng này.
    private var sweepSpan: CGFloat { rowWidth + Self.clearGap + Self.clearWidth }

    /// Nút xoá nối liền nút lớp (Phuoc chọn C 2026-12-30): phẳng, X đen mảnh khắc chìm cao hết nút, chữ phím xám
    /// trên dải cùng màu nút cắt ngang dấu X; rê chuột thì đỏ cả nút. Lớp trống: X và chữ phím mờ.
    private var clearSegment: some View {
        Button(action: onClear) {
            ClearSegmentLabel(keys: keys)
        }
        .buttonStyle(ClearSegmentStyle(enabled: item != nil && dragFraction == nil))
        .disabled(item == nil || dragFraction != nil)
        // Đang kéo tua: nút xoá mờ đi, không bấm nhầm.
        .opacity(dragFraction != nil ? 0.35 : 1)
        .frame(width: Self.clearWidth, height: height)
        .help(Text(verbatim: item == nil ? "\(kind.title) (\(keys))" : clearHelpText))
        .accessibilityLabel(Text(verbatim: clearHelp))
    }

    /// Hàng trống: nhãn lớp, tên lớp, phím ở mép phải; cả dòng mờ (``emptyOpacity``).
    private var empty: some View {
        HStack(spacing: 6) {
            Text(verbatim: kind.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .truncationMode(.tail)
                .frame(width: LayerRow.titleWidth, alignment: .leading)
            Spacer(minLength: 4)
        }
        .lineLimit(1)
        .padding(.trailing, 6)
    }

    /// Bóng của dòng vừa xoá phủ lên dòng trống. Một mép mềm quét từ phải sang trái và xoá mọi thứ nó đi qua: phần
    /// nút xoá trước, rồi giờ, tên, dải, cuối cùng đẩy hình nhỏ ra khỏi ô đầu dòng (``SweepEdge``; Phuoc chọn A
    /// 2026-12-31). Hàng không dịch chỗ. Không nhận chuột, trình đọc màn hình bỏ qua.
    private func ghost(_ item: LayerItem) -> some View {
        filled(item)
            // Bóng phủ cả khe 6 điểm giữa hình nhỏ và chữ: dải thật đã nhạt ngay lúc bấm, thiếu phần này thì lộ một vạch
            // hở giữa hình và dải suốt lượt quét (Phuoc 2027-01-01).
            .padding(.leading, Self.leadSpacing)
            .padding(.trailing, Self.clearWidth + Self.clearGap)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background {
                // Bóng giữ màu của dòng đang lên (không sóng chạy), cả phần nút xoá, để rút đi rồi lộ dải nhạt bên dưới.
                ZStack {
                    Rectangle().fill(Self.padOn)
                    LiveRowSweep(fades: false, moves: false, vivid: true)
                }
            }
            // Nút xoá như lúc lớp còn lên, để mép quét gỡ nó trước tiên thay vì tắt ngay lúc bấm.
            .overlay(alignment: .trailing) {
                ClearSegmentLabel(keys: keys).frame(width: Self.clearWidth, height: height)
            }
            .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: Self.padRadius, topTrailingRadius: Self.padRadius))
            .modifier(
                SweepEdge(
                    reveal: departure.reveal, span: sweepSpan, part: .ghost(start: leadWidth), active: !reduceMotion
                )
            )
            .opacity(departure.opacity)
            // Chừa ô đầu dòng: ở đó hình nhỏ tự rút ra trái (``lead``); mép trái bóng chạm mép phải hình.
            .padding(.leading, leadWidth)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Dựng bóng ở trạng thái đầu, không hiệu ứng; bóng hiện lên rồi mới chạy (``runDeparture(_:)``), để SwiftUI có
    /// khung đầu mà nội suy.
    private func beginDeparture(_ item: LayerItem) {
        departureID += 1
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            departing = item
            departedPinned = pinSeen
            departure = RowDeparture()
        }
    }

    private func runDeparture(_ id: Int) {
        guard departureID == id else { return }
        let delay = departureDelay
        let finish = {
            guard departureID == id else { return }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                departing = nil
                departedPinned = false
                if item == nil { leadShown = false }
            }
        }
        if reduceMotion {
            // Giảm chuyển động (macOS): chỉ mờ đi, không rút, không chìm.
            withAnimation(.easeOut(duration: RowDeparture.reducedDuration), completionCriteria: .logicallyComplete) {
                departure.opacity = 0
            } completion: {
                finish()
            }
            return
        }
        withAnimation(RowDeparture.sweep.delay(delay), completionCriteria: .logicallyComplete) {
            departure.reveal = 0
        } completion: {
            finish()
        }
    }

    /// Trễ của dòng này khi F1 vừa xoá tất cả (``LayerClear/isAll`` trong nửa giây qua), không thì 0.
    private var departureDelay: Double {
        guard let clear = environment.show?.state.lastClear, clear.isAll,
            abs(clear.at.timeIntervalSinceNow) < 0.5
        else { return 0 }
        return min(RowDeparture.maxStagger, Double(order) * RowDeparture.stagger)
    }

    private func cancelDeparture() {
        guard departing != nil else { return }
        departureID += 1
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            departing = nil
            departedPinned = false
            departure = RowDeparture()
            leadShown = false
        }
    }

    /// Hàng có nội dung: nhãn lớp, tên lớp, hình nhỏ, giờ còn lại (lớp đang phát), ghim nền, nút xoá to.
    /// Dòng có nội dung. Ô hẹp hay dòng nhiều nút (Nền đang ghim có giờ, ghim, hình nhỏ) thì bớt dần cho vừa bề
    /// rộng ô thay vì tràn ra hai bên (Phuoc 2026-12-30 "Bị bể layout"): đủ cả → bỏ hình nhỏ → bỏ cả giờ còn lại
    /// (giờ vẫn ở thanh tua trên khung LED và tooltip).
    private func filled(_ item: LayerItem) -> some View {
        ViewThatFits(in: .horizontal) {
            filledRow(item, clock: true)
            filledRow(item, clock: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func filledRow(_ item: LayerItem, clock: Bool) -> some View {
        HStack(spacing: 5) {
            // Cột tên cố định: giờ và ghim thẳng hàng ở mọi lớp, mọi thứ tiếng (Phuoc 2026-12-30). Biến thể chật nhất
            // cho tên co lại "…" để không bao giờ tràn ô.
            Text(verbatim: kind.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(
                    minWidth: clock ? LayerRow.titleWidth : 24, maxWidth: LayerRow.titleWidth, alignment: .leading)
            Spacer(minLength: 2)
            controls(item, clock: clock)
        }
        .padding(.trailing, 6)
    }

    /// Giờ còn lại ở mép phải của dòng có nội dung (ghim là ``pinBadge`` trên hình nhỏ, nút xoá là ``clearSegment``).
    @ViewBuilder private func controls(_ item: LayerItem, clock: Bool = true) -> some View {
        HStack(spacing: 5) {
            if clock, let playback = item.playback {
                if let end = item.end, end.ended {
                    Text("Hết")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(end.cueMissing ? Palette.late : Palette.text2)
                        .fixedSize()
                } else {
                    RemainingClock(playback: playback)
                }
            }
        }
    }

    /// "1:42".
    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Nhịp của hiệu ứng khi xoá một dòng ô Lớp (Phuoc 2026-12-30 "nút mờ đi, sau đó phần highlight của nguyên dải rút
/// từ bên phải về bên trái, chìm xuống thật mượt"; 05:13 "chìm cái màu nó sẽ opacity xuống, chứ không phải dịch chuyển
/// vị trí"). Hàng đứng yên, chỉ lớp màu quét và nhạt dần; tổng 0,66 giây, gần thời lượng mờ 0,8 giây của LED.
/// Mẫu đã duyệt: `design/layer-clear-departure.html`.
struct RowDeparture: Equatable {
    /// Vị trí mép quét trên cả dòng: 1 là còn nguyên, 0 là mép đã ra khỏi ô đầu dòng (``SweepEdge``).
    var reveal: CGFloat = 1
    /// Chỉ dùng khi Giảm chuyển động: cả bóng mờ đi.
    var opacity: Double = 1

    /// Nút Xoá tất cả hiện, ẩn theo nhịp này.
    static let controlsDuration: Double = 0.16
    /// F1: dòng thứ n (từ trên xuống) bắt đầu sau n × 0,04 giây, tối đa 0,2 (Phuoc chọn C 2026-12-30). Chỉ là phần
    /// nhìn: lõi đã xoá mọi lớp cùng lúc.
    static let stagger: Double = 0.04
    static let maxStagger: Double = 0.2
    /// Một mép quét hết dòng trong 0,6 giây, ease in-out, gần nhịp mờ 0,8 giây của LED (Phuoc chọn A 2026-12-31, mẫu
    /// `design/layer-clear-sweep.html`).
    static let sweepDuration: Double = 0.6
    static let sweep = Animation.timingCurve(0.65, 0, 0.35, 1, duration: sweepDuration)
    /// Giảm chuyển động: chỉ mờ đi.
    static let reducedDuration: Double = 0.2
    /// Mép mềm ở đầu phải của phần tô sáng đang rút.
    static let feather: CGFloat = 24

    /// Mép đặc của lượt quét, tính từ mép trái dòng rộng `span`: mép mềm đi trước nên `reveal` 1 là cả dòng đặc,
    /// `reveal` 0 là mép mềm đã qua khỏi mép trái.
    static func solidEdge(reveal: CGFloat, span: CGFloat) -> CGFloat {
        (span + feather) * min(max(reveal, 0), 1) - feather
    }

    /// Hình nhỏ bị mép đẩy: mép phải của hình trùng mép đặc, không vượt chỗ cũ.
    static func pictureOffset(solid: CGFloat, lead: CGFloat) -> CGFloat { min(0, solid - lead) }

    /// Biểu tượng lớp hiện lại theo phần ô đầu dòng hình đã rời.
    static func iconOpacity(solid: CGFloat, lead: CGFloat) -> Double {
        Double(min(max(1 - solid / max(1, lead), 0), 1))
    }

    /// Mặt nạ đặc rộng `solid`, thêm mép mềm phía phải, neo mép trái; `solid` ≤ −feather thì không còn gì.
    static func mask(solid: CGFloat) -> some View {
        let total = max(0, solid + feather)
        let edge = total > 0 ? min(1, feather / total) : 1
        return LinearGradient(
            stops: [
                .init(color: .black, location: 0), .init(color: .black, location: 1 - edge),
                .init(color: .clear, location: 1),
            ],
            startPoint: .leading, endPoint: .trailing
        )
        .frame(width: total)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Một mép quét khi gỡ lớp (Phuoc chọn A 2026-12-31: "Hiệu ứng gỡ lớp cũng chưa đồng bộ nhịp nhàng giữa gỡ nút
/// clear, gỡ dải và gỡ thumb"). Ba phần đọc chung một giá trị `reveal` nên luôn cùng nhịp, cùng đường cong: bóng của
/// dòng bị cắt từ phải, hình nhỏ bị đẩy ra trái khi mép tới ô đầu dòng, biểu tượng hiện lại theo chỗ hình rời. Phải là
/// `Animatable` vì các hàm này gãy khúc theo `reveal`: nội suy hai đầu sẽ làm hình chạy suốt lượt thay vì đợi mép tới.
struct SweepEdge: ViewModifier, Animatable {
    enum Part {
        case ghost(start: CGFloat)
        case picture(lead: CGFloat)
        /// `dim`: độ rõ của biểu tượng khi mép đã qua hẳn, bằng độ nhạt của dòng trống.
        case icon(lead: CGFloat, dim: Double)
    }

    var reveal: CGFloat
    let span: CGFloat
    let part: Part
    /// Ngoài lúc gỡ: hình đứng yên, biểu tượng theo `idle`.
    var active = true
    var idle: Double = 1

    /// `nonisolated`: `Animatable` không thuộc main actor, còn `ViewModifier` kéo cả struct vào main actor (CI-83).
    nonisolated var animatableData: AnimatablePair<CGFloat, Double> {
        get { AnimatablePair(reveal, idle) }
        set {
            reveal = newValue.first
            idle = newValue.second
        }
    }

    @ViewBuilder func body(content: Content) -> some View {
        let solid = RowDeparture.solidEdge(reveal: reveal, span: span)
        switch part {
        case .ghost(let start):
            content.mask(alignment: .leading) { RowDeparture.mask(solid: active ? solid - start : span) }
        case .picture(let lead):
            content.offset(x: active ? RowDeparture.pictureOffset(solid: solid, lead: lead) : 0)
        case .icon(let lead, let dim):
            let shown = active ? RowDeparture.iconOpacity(solid: solid, lead: lead) : idle
            content.opacity(active ? shown * dim : shown).scaleEffect(0.6 + 0.4 * shown)
        }
    }
}

/// Nút xoá lớp (dòng) và Xoá tất cả: nền tối viền thường; rê chuột thì nền đỏ chữ trắng (Phuoc 2026-12-29).
struct ClearButtonStyle: ButtonStyle {
    let enabled: Bool
    /// Kiểu nút pad phẳng không viền của ô Lớp (Phuoc 2026-12-30): nền `fill` riêng, rê chuột vẫn đỏ.
    var fill: Color?
    static let minWidth: CGFloat = 48

    func makeBody(configuration: Configuration) -> some View {
        ClearButtonBody(configuration: configuration, enabled: enabled, fill: fill)
    }

    private struct ClearButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let enabled: Bool
        let fill: Color?
        @State private var isHovered = false

        var body: some View {
            let hot = enabled && (isHovered || configuration.isPressed)
            let radius: CGFloat = fill == nil ? 5 : 4
            configuration.label
                .foregroundStyle(enabled ? (hot ? Palette.onDanger : Palette.text) : Palette.textDisabled)
                .background(
                    RoundedRectangle(cornerRadius: radius).fill(
                        hot ? Palette.dangerFill.opacity(configuration.isPressed ? 0.8 : 1) : (fill ?? Palette.bgWindow)
                    )
                )
                .overlay {
                    if fill == nil {
                        RoundedRectangle(cornerRadius: radius).strokeBorder(
                            hot ? Palette.danger : Palette.lineStrong, lineWidth: 1)
                    }
                }
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}

/// Mười giây cuối của lần phát không lặp: nói trước việc sắp xảy ra ("rồi giữ khung cuối", "rồi → Nền chào mừng").
struct EndCountdown: View {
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

/// Thời gian còn lại cỡ 12 trên một dòng, chữ nhạt; tạm dừng thì vàng chanh nhạt (di chuột thấy "tạm dừng").
private struct RemainingClock: View {
    let playback: LayerItem.Playback

    var body: some View {
        let paused = playback.pausedAt != nil
        // Vẽ trong Canvas trên chỗ cố định: đổi chữ mỗi giây không dàn lại cửa sổ (xem `TickingText`).
        TickingText(
            interval: 1, font: TickingText.mono(12, .medium),
            // Nhạt để không giành mắt với tên lớp (Phuoc 2026-12-30 21:34 "Số đếm ngược nhạt thôi").
            color: paused ? Palette.late.opacity(0.6) : Palette.text.opacity(0.5),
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
    /// Hình phủ ô đầu dòng: không bo, không viền (nút lớp đã bo mép trái).
    var bare = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Group {
            if isOn, bare {
                content
            } else if isOn {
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
                    MediaThumbnailView(info: info, checkerboard: kind == .overlay, bare: bare)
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
/// Vạch sóng không khung cho dòng Âm thanh (thay ô hình nhỏ).
/// Khối sóng của lớp Âm thanh ở ô đầu dòng: tám vạch nhảy theo mức tiếng thật của bản đang phát (``AudioLevelTap``
/// ghi vào `meter`), đọc 12 lần mỗi giây và vẽ trong `TickingCanvas` (không dàn lại cửa sổ). Tạm dừng hay bật Giảm
/// chuyển động thì vạch đứng yên.
/// Hình nhỏ video chạy theo clip (Phuoc đồng ý 30/12: "hình nhỏ 5 khung/s lấy từ 15 khung có sẵn"): mỗi nhịp đọc lại
/// khung gần nhất của nguồn khung chung các bản xem trước (``RenderEngine/previewThumbnail(for:)``), không gắn bộ lấy
/// khung mới vào clip đang phát, không giải mã thêm. Đọc và thu nhỏ ảnh ở nền, luồng chính chỉ vẽ ảnh nhỏ đã dựng
/// (trễ một nhịp, 0,2 s). Vẽ trong ``TickingCanvas`` nên nhịp không đụng SwiftUI.
///
/// - Đang phát: 5 nhịp mỗi giây. Khung đứng yên quá ``staleAfter`` giây (bản xem trước không chạy) thì không vẽ, ảnh đại
///   diện bên dưới hiện ra.
/// - Tạm dừng, phát hết: đứng ở khung đang có, nhịp 1 giây để theo lần tua khi đang dừng.
/// - Giảm chuyển động: bên gọi không dùng ô này (ảnh đại diện tĩnh).
struct LiveVideoThumb: View {
    let playbackID: UUID
    let playing: Bool
    let engine: RenderEngine?
    @State private var tracker = LiveVideoThumbTracker()

    // `nonisolated`: `LiveVideoThumbTracker.shows` (nonisolated) đọc `staleAfter`; trình biên dịch cũ của máy phát
    // hành báo lỗi khi hằng main actor được dùng ở đó (CI-79).
    nonisolated static let interval: TimeInterval = 1.0 / 5
    nonisolated static let pausedInterval: TimeInterval = 1
    nonisolated static let staleAfter: TimeInterval = 1

    var body: some View {
        TickingCanvas(interval: playing ? Self.interval : Self.pausedInterval) {
            [tracker, engine, playbackID, playing] context, size, date in
            // Vẽ ảnh đã dựng sẵn ở nền (đã thu nhỏ), rồi hẹn dựng ảnh cho nhịp sau: luồng chính chỉ vẽ một ảnh nhỏ.
            let image = tracker.note(
                tracker.latest(for: playbackID), playbackID: playbackID, playing: playing, at: date)
            let pixelWidth = Int(saturating: (size.width * 2).rounded(.up))
            tracker.refresh(engine: engine, playbackID: playbackID, pixelWidth: pixelWidth)
            guard let image else { return }
            Self.drawFill(image, in: context, size: size)
        }
    }

    /// Kết quả một lần đọc ở nền.
    enum Loaded: @unchecked Sendable {
        /// Không bản xem trước nào đang vẽ video này.
        case missing
        /// Khung chưa đổi từ lần trước: khỏi dựng lại ảnh.
        case unchanged
        /// Khung mới, đã thu nhỏ còn `pixelWidth` điểm ảnh (`CGImage` không đổi sau khi dựng).
        case frame(CGImage, Int)
    }

    /// Đọc khung bản xem trước và thu nhỏ, chạy ngoài luồng chính. `known` là số khung đã có: trùng thì không dựng.
    nonisolated static func load(
        _ engine: RenderEngine, playbackID: UUID, known: Int?, pixelWidth: Int
    ) -> Loaded {
        guard let count = engine.previewFrameNumber(for: playbackID) else { return .missing }
        if count == known { return .unchanged }
        guard let thumbnail = engine.previewThumbnail(for: playbackID) else { return .missing }
        return .frame(downscaled(thumbnail.image, width: pixelWidth) ?? thumbnail.image, thumbnail.frame)
    }

    /// Thu nhỏ còn bề ngang `width` điểm ảnh, giữ tỉ lệ. Lỗi thì `nil` (dùng ảnh gốc).
    nonisolated static func downscaled(_ image: CGImage, width: Int) -> CGImage? {
        guard image.width > 0, image.height > 0, width > 0, width < image.width else { return nil }
        let height = max(1, Int(saturating: (Double(width) * Double(image.height) / Double(image.width)).rounded()))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Vẽ phủ kín (cắt phần thừa) vào khung lật trục (gốc góc trên trái).
    static func drawFill(_ image: CGImage, in context: CGContext, size: CGSize) {
        let source = CGSize(width: image.width, height: image.height)
        guard source.width > 0, source.height > 0, size.width > 0, size.height > 0 else { return }
        let scale = max(size.width / source.width, size.height / source.height)
        let drawn = CGSize(width: source.width * scale, height: source.height * scale)
        let rect = CGRect(
            x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2, width: drawn.width,
            height: drawn.height)
        context.saveGState()
        context.clip(to: CGRect(origin: .zero, size: size))
        context.interpolationQuality = .medium
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        let flipped = CGRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height)
        context.draw(image, in: flipped)
        context.restoreGState()
    }
}

/// Nhớ khung gần nhất của ``LiveVideoThumb`` để biết bản xem trước còn chạy không. Chỉ dùng trên luồng chính.
@MainActor final class LiveVideoThumbTracker {
    private var playbackID: UUID?
    private var frame: Int?
    private var image: CGImage?
    private var changedAt = Date.distantPast
    private var wasPlaying = false
    /// Ảnh dựng ở nền gần nhất, theo lần phát.
    private var fetched: (playbackID: UUID, image: CGImage, frame: Int)?
    private var fetching = false

    /// Ảnh dựng ở nền gần nhất của `playbackID`.
    func latest(for playbackID: UUID) -> (image: CGImage, frame: Int)? {
        guard let fetched, fetched.playbackID == playbackID else { return nil }
        return (fetched.image, fetched.frame)
    }

    /// Hẹn một lần đọc ở nền (đang có lần chưa xong thì thôi), kết quả dùng ở nhịp sau.
    func refresh(engine: RenderEngine?, playbackID: UUID, pixelWidth: Int) {
        guard let engine, !fetching else { return }
        fetching = true
        let known = latest(for: playbackID)?.frame
        Task { [weak self] in
            let loaded = await Task.detached(priority: .utility) {
                LiveVideoThumb.load(engine, playbackID: playbackID, known: known, pixelWidth: pixelWidth)
            }.value
            guard let self else { return }
            self.fetching = false
            switch loaded {
            case .missing: if self.fetched?.playbackID == playbackID { self.fetched = nil }
            case .unchanged: break
            case .frame(let image, let frame): self.fetched = (playbackID, image, frame)
            }
        }
    }

    /// Ghi lần đọc lúc `date`; trả ảnh nên vẽ, `nil` thì để ảnh đại diện hiện.
    func note(_ latest: (image: CGImage, frame: Int)?, playbackID: UUID, playing: Bool, at date: Date) -> CGImage? {
        if playbackID != self.playbackID {
            self.playbackID = playbackID
            frame = nil
            image = nil
            changedAt = .distantPast
        }
        if playing, !wasPlaying {
            // Vừa chạy tiếp: cho bản xem trước một nhịp để có khung mới, không loé ảnh đại diện.
            changedAt = date
        }
        wasPlaying = playing
        guard let latest else {
            image = nil
            frame = nil
            return nil
        }
        if latest.frame != frame {
            frame = latest.frame
            image = latest.image
            changedAt = date
        }
        return Self.shows(playing: playing, changedAt: changedAt, now: date) ? image : nil
    }

    /// Đang phát mà khung đứng yên quá ``LiveVideoThumb/staleAfter`` giây thì bản xem trước không chạy: về ảnh đại diện.
    /// Tạm dừng thì luôn giữ khung đang có.
    nonisolated static func shows(playing: Bool, changedAt: Date, now: Date) -> Bool {
        !playing || now.timeIntervalSince(changedAt) <= LiveVideoThumb.staleAfter
    }
}

struct AudioWaveBox: View {
    let playing: Bool
    let meter: NodeAudioLevelMeter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let background = Color(.sRGB, red: 0x1B / 255, green: 0x2A / 255, blue: 0x33 / 255)
    static let still: [Double] = [0.35, 0.7, 0.5, 0.9, 0.6, 0.8, 0.4, 0.55]

    var body: some View {
        ZStack {
            Self.background
            if playing, !reduceMotion {
                TickingCanvas(interval: 1.0 / 12) { [meter] context, size, date in
                    let levels = meter.read()
                    let peak = max(levels.left, levels.right)
                    let time = date.timeIntervalSinceReferenceDate
                    Self.draw(
                        context, size: size, levels: (0..<8).map { AudioLevelTap.barLevel($0, peak: peak, time: time) })
                }
            } else {
                TickingCanvas(interval: 3600) { context, size, _ in
                    Self.draw(context, size: size, levels: Self.still)
                }
            }
        }
    }

    static func draw(_ context: CGContext, size: CGSize, levels: [Double]) {
        let barWidth: CGFloat = 2
        let gap: CGFloat = 2
        let total = CGFloat(levels.count) * barWidth + CGFloat(levels.count - 1) * gap
        var x = (size.width - total) / 2
        let maxHeight = size.height * 0.62
        context.setFillColor(CGColor(gray: 1, alpha: 0.75))
        for level in levels {
            let h = max(3, maxHeight * level)
            let rect = CGRect(x: x, y: (size.height - h) / 2, width: barWidth, height: h)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: 1, cornerHeight: 1, transform: nil))
            x += barWidth + gap
        }
        context.fillPath()
    }
}

/// Nhãn nút xoá: X đen mảnh, vuông, cao hết nút, khắc chìm (nét đen, vệt sáng 1 điểm bên dưới); chữ phím nằm đè lên,
/// dấu X bị cắt quanh chữ để chữ đọc rõ trên dải màu của dòng (Phuoc 2026-12-30 21:20: nút xoá nằm trong dải).
private struct ClearSegmentLabel: View {
    let keys: String
    @Environment(\.clearSegmentHot) private var hot
    @Environment(\.isEnabled) private var isEnabled

    static let keyColor = Color(.sRGB, red: 0xA9 / 255, green: 0xA8 / 255, blue: 0xAE / 255)

    private var keyText: some View {
        Text(verbatim: keys)
            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
    }

    var body: some View {
        ZStack {
            Canvas { context, size in
                let side = min(size.width, size.height)
                let inset = side * 2.5 / 20
                let origin = CGPoint(x: (size.width - side) / 2 + inset, y: (size.height - side) / 2 + inset)
                let span = side - inset * 2
                var cross = Path()
                cross.move(to: origin)
                cross.addLine(to: CGPoint(x: origin.x + span, y: origin.y + span))
                cross.move(to: CGPoint(x: origin.x + span, y: origin.y))
                cross.addLine(to: CGPoint(x: origin.x, y: origin.y + span))
                let style = StrokeStyle(lineWidth: 1.2, lineCap: .round)
                context.stroke(
                    cross.offsetBy(dx: 0, dy: 1), with: .color(.white.opacity(hot ? 0.12 : 0.07)),
                    style: StrokeStyle(lineWidth: 1, lineCap: .round))
                context.stroke(cross, with: .color(.black.opacity(hot ? 0.5 : 0.55)), style: style)
            }
            .mask {
                // Cắt dấu X quanh chữ phím.
                ZStack {
                    Rectangle()
                    keyText.background(Rectangle()).blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .opacity(isEnabled ? 1 : 0.45)
            keyText
                .foregroundStyle(
                    hot ? Color.white : (isEnabled ? Self.keyColor : Color.white.opacity(0.3))
                )
                .shadow(color: isEnabled && !hot ? .black.opacity(0.5) : .clear, radius: 0, x: 0, y: -1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

/// Nền nút xoá: trong suốt trên dải màu của dòng; rê chuột hay bấm thì đỏ cả nút.
private struct ClearSegmentStyle: ButtonStyle {
    let enabled: Bool

    static let shape = UnevenRoundedRectangle(
        topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: LayerRow.padRadius,
        topTrailingRadius: LayerRow.padRadius)

    func makeBody(configuration: Configuration) -> some View {
        SegmentBody(configuration: configuration, enabled: enabled)
    }

    private struct SegmentBody: View {
        let configuration: ButtonStyleConfiguration
        let enabled: Bool
        @State private var isHovered = false

        var body: some View {
            let hot = enabled && (isHovered || configuration.isPressed)
            configuration.label
                .environment(\.clearSegmentHot, hot)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if hot {
                        ClearSegmentStyle.shape.fill(Palette.dangerFill.opacity(configuration.isPressed ? 0.8 : 1))
                    }
                }
                .contentShape(ClearSegmentStyle.shape)
                .onHover { isHovered = $0 }
        }
    }
}

extension EnvironmentValues {
    @Entry var clearSegmentHot = false
}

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

/// Tiến độ phát của dòng lớp (Phuoc 2026-12-30 21:34 "thanh tiến độ màu cam sáng, phần đã play rực hơn chút xíu
/// thôi"): phần đã phát phủ thêm cam sáng nhẹ, phần còn lại phủ nền ô rất mỏng, vạch dọc 2 điểm cam sáng ở mốc. Mốc tính trên `span`
/// (bề rộng nút lớp, chỗ kéo tua), phần còn lại phủ tới hết dòng kể cả nút xoá. Vẽ trong Canvas mỗi giây, không đổi
/// khung: không dàn lại cửa sổ (xem `TickingText`). Đang kéo tua thì vẽ theo tay (`override`).
private struct ProgressShade: View {
    let playback: LayerItem.Playback
    var override: Double?
    /// Mép phải hình nhỏ: tiến độ bắt đầu từ đây.
    var start: CGFloat = 0
    let span: CGFloat

    static let played = NSColor(srgbRed: 1, green: 0.62, blue: 0.39, alpha: 0.15).cgColor
    static let mark = NSColor(srgbRed: 1, green: 0x9F / 255, blue: 0x5A / 255, alpha: 1).cgColor
    static let remaining = NSColor(srgbRed: 0x17 / 255, green: 0x18 / 255, blue: 0x1D / 255, alpha: 0.08).cgColor

    var body: some View {
        let playback = playback
        let override = override
        let span = span
        let start = start
        TickingCanvas(interval: 1) { context, size, date in
            let value = override ?? playback.progress(at: date).fraction
            let fraction = value.isFinite ? min(max(0, value), 1) : 0
            let end = min(span, size.width)
            let origin = min(start, end)
            let x = (origin + (end - origin) * fraction).rounded()
            context.setFillColor(Self.played)
            context.fill(CGRect(x: 0, y: 0, width: x, height: size.height))
            context.setFillColor(Self.remaining)
            context.fill(CGRect(x: x, y: 0, width: size.width - x, height: size.height))
            // Vạch dọc cam sáng ở mốc đang phát (Phuoc 2026-12-30 21:39 "Đường dọc seeker rõ cam sáng").
            context.setFillColor(Self.mark)
            context.fill(CGRect(x: max(origin, x - 1), y: 0, width: 2, height: size.height))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Chấm ghim 14 điểm: nền cam, ghim tối, viền tối mảnh để nổi trên mọi hình nhỏ. Hình nhỏ hẹp (cửa sổ 1180, ô chật)
/// thì chấm còn 10 điểm để không che quá nhiều hình (Mac Studio chấm PR 661, 665: ở 1180 hình rộng 44 điểm).
struct PinBadge: View {
    var side: CGFloat = Self.side

    static let side: CGFloat = 14
    static let compactSide: CGFloat = 10
    /// Hình nhỏ hẹp hơn chừng này thì dùng chấm nhỏ.
    static let compactBelow: CGFloat = 48

    static func fitting(leadWidth: CGFloat) -> CGFloat {
        leadWidth < compactBelow ? compactSide : side
    }

    var body: some View {
        Image(systemName: "pin.fill")
            .font(.system(size: side * 7.5 / 14, weight: .bold))
            .foregroundStyle(Color.black.opacity(0.85))
            .frame(width: side, height: side)
            .background(Circle().fill(Palette.accent))
            .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: side < Self.side ? 1 : 1.5))
            .padding(4)
            .contentShape(Rectangle())
            .padding(-4)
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
