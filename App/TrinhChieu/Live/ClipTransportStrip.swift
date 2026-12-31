import AppKit
import CoreGraphics
import CoreModel
import SwiftUI

/// Thanh tua (T1.24; mẫu `design/layer-bar-tidy.html`, Phuoc chọn A 2026-12-29): nổi trên đáy khung Đầu ra chính
/// của dải màn hình, trong phần khuất 1/6 dưới của LED; bình thường rất mờ, rê chuột vào khung LED thì rõ
/// (``LEDTransportOverlay``). Chỉ vẽ trên màn điều khiển, không ra LED. Trước đó (20/12 → 29/12) nằm ở đáy ô Lớp.
///
/// Một hàng: nút biểu tượng chọn lớp tua (mỗi lớp đang chạy một nút, Âm thanh và Clip cùng phát thì tua riêng
/// từng lớp; bấm dòng ở ô Lớp cũng chọn), cụm nút ⏮ Phát lại từ đầu, −10, Tạm dừng, +10, thanh tua, giờ
/// đang chạy / độ dài, chip Lệch tiếng (clip có lệch, 2026-12-30), "Khi phát hết" của video ghim, nút "+" thêm mốc.
/// Kéo thanh thì LED chưa đổi (kim mờ chỉ điểm sẽ tới, ô nhỏ hiện hình của điểm đó), thả mới tua; `Esc` khi đang
/// kéo thì huỷ; bấm một điểm là tua ngay. Không có gì tua được thì không vẽ.
struct ClipTransportStrip: View {
    nonisolated static let height: CGFloat = 34
    @Environment(AppEnvironment.self) private var environment
    @State private var picksCue = false

    var body: some View {
        let infos = environment.transportInfos
        if let active = environment.activeTransport {
            HStack(spacing: 8) {
                layerChips(infos.sorted { $0.layer.menuOrder < $1.layer.menuOrder }, active: active)
                buttons(active)
                // Phần chạy theo đồng hồ chỉ vẽ trong Canvas trên chỗ cố định (`ScrubBar`, `TickingText`): nhịp 0,25 giây
                // không dàn lại cửa sổ (phát nhạc tốn 43–46% CPU trên Mac Studio trước 26/12). Lời nhắc khi rê chuột
                // không đổi theo nhịp.
                let pending = environment.transportPending.flatMap { $0.layer == active.layer ? $0.target : nil }
                ScrubBar(
                    info: active, pending: pending,
                    cues: active.isVideo ? environment.mediaCues(active.mediaID) : []
                )
                .frame(minWidth: 60)
                .layoutPriority(1)
                HStack(spacing: 0) {
                    TickingText(
                        interval: 0.25, font: TickingText.mono(11), color: Palette.text,
                        widthSample: TickingText.digitSample(
                            Self.clock(min(max(active.playback.duration, 600), 359_999)))
                    ) { date in
                        Self.clock(pending ?? active.position(at: date))
                    }
                    Text(verbatim: " / " + Self.clock(active.playback.duration))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Palette.text2)
                        .fixedSize()
                }
                if active.isVideo {
                    AudioOffsetChip(media: active.mediaID)
                }
                endControls(active)
                if active.isVideo {
                    AddCueButton()
                }
            }
            .padding(.leading, 5)
            .padding(.trailing, 6)
            .frame(height: Self.height)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Color.black.opacity(0.8)))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Dải tua clip"))
        }
    }

    /// Mỗi lớp đang chạy một nút biểu tượng; lớp đang tua sáng cam (Phuoc 2026-12-29 "seek khác nhau cho từng lớp").
    private func layerChips(_ infos: [TransportInfo], active: TransportInfo) -> some View {
        HStack(spacing: 2) {
            ForEach(infos, id: \.layer) { info in
                let isOn = info.layer == active.layer
                Button {
                    environment.transportChoice = info.layer
                } label: {
                    LayerTag(kind: info.layer.tagKind, size: 13)
                        .frame(width: 26, height: 20)
                        .background(RoundedRectangle(cornerRadius: 3).fill(isOn ? Palette.accentSoft : Color.clear))
                        .overlay(
                            RoundedRectangle(cornerRadius: 3).strokeBorder(
                                isOn ? Palette.accentLine : Color.clear, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .help(
                    Text(
                        verbatim: UIText.s(
                            "Tua lớp %@ · %@ · còn %@", "\(info.layer.title)", "\(info.title)",
                            "\(StripClock.remaining(info))"))
                )
                .accessibilityLabel(Text(verbatim: UIText.s("Tua lớp %@", "\(info.layer.title)")))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(1)
        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .fixedSize()
    }

    /// "Khi phát hết" của video ghim ở lớp đang tua (T1.19 PR 3, trước nằm trên dòng ô Lớp) và lời báo mười giây cuối.
    @ViewBuilder private func endControls(_ active: TransportInfo) -> some View {
        if let kind = active.layer.layer, let end = endState(for: active.layer) {
            if !end.ended {
                EndCountdown(playback: active.playback, end: end)
            }
            LayerEndActionMenu(end: end, onChange: { environment.setLayerEndAction(kind, $0) }) {
                picksCue = true
            }
            .sheet(isPresented: $picksCue) {
                CuePickerSheet(sourceID: nil, title: String(localized: "Hết lần phát này thì phát tiếp")) { target in
                    environment.setLayerEndAction(kind, .cue(target))
                }
            }
        }
    }

    private func endState(for layer: TransportLayer) -> LayerItem.EndState? {
        let summary = LayerBarSummary(environment: environment)
        switch layer {
        case .clip: return summary.clip?.end
        case .background: return summary.background?.end
        case .overlay: return summary.overlay?.end
        case .audio: return nil
        }
    }

    /// Cụm nút liền (Phuoc 2026-12-20 "Các nút nằm gọn lại", "Thêm nút replay").
    @ViewBuilder private func buttons(_ info: TransportInfo) -> some View {
        HStack(spacing: 0) {
            StripButton(systemImage: "backward.end.fill", help: String(localized: "Phát lại từ đầu")) {
                if let target = info.layer.mediaTarget {
                    environment.restartMedia(on: target)
                } else {
                    environment.seekTransport(info.layer, to: 0)
                }
            }
            divider
            StripButton(systemImage: "gobackward.10", help: String(localized: "Lùi 10 giây")) {
                environment.nudgeTransport(by: -AppEnvironment.transportStep)
            }
            divider
            StripButton(
                systemImage: info.isPaused ? "play.fill" : "pause.fill",
                help: info.isPaused ? String(localized: "Phát tiếp từ chỗ dừng") : String(localized: "Tạm dừng"),
                tint: info.isPaused ? Palette.late : nil
            ) {
                environment.toggleTransportPause()
            }
            divider
            StripButton(systemImage: "goforward.10", help: String(localized: "Tới 10 giây")) {
                environment.nudgeTransport(by: AppEnvironment.transportStep)
            }
        }
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .fixedSize()
    }

    private var divider: some View {
        Rectangle().fill(Palette.line).frame(width: 1, height: 22)
    }

    nonisolated static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Thanh tua nổi trên đáy khung Đầu ra chính: ẩn hẳn khi không rê chuột, rê chuột lên khung LED mới hiện (Phuoc
/// 2026-12-30, thay mức "rất mờ" 0,28 của 2026-12-29); đang gộp lệnh tua bước (nút ±10 giây, phím gán) thì hiện để thấy đích tua. Lúc ẩn không
/// nhận chuột, để bấm trúng khung không vô tình bấm nút tua.
struct LEDTransportOverlay: View {
    /// Chuột đang ở trên khung LED.
    let isHovered: Bool
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let restingOpacity: Double = 0

    /// Thanh có đang hiện không (khung LED dùng để đẩy huy hiệu lên khi thanh hiện).
    static func isShown(hovered: Bool, environment: AppEnvironment) -> Bool {
        hovered || environment.transportPending != nil || environment.seekUndo?.source == .strip
    }

    var body: some View {
        let visible = Self.isShown(hovered: isHovered, environment: environment)
        ClipTransportStrip()
            .padding(6)
            .opacity(visible ? 1 : Self.restingOpacity)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: visible)
    }
}

/// Nút "+ Mốc" cuối dải (N3b.2): mở bảng Mốc của clip với một mốc mới ở vị trí đang chạy.
private struct AddCueButton: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Button {
            environment.addMediaCueAtTransport()
        } label: {
            Image(systemName: "plus").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .fixedSize()
        .disabled(!environment.canEditMediaCues)
        .help(Text("Thêm mốc ở vị trí đang chạy, rồi đặt tên và việc làm (⌘K: “Thêm mốc”)"))
        .accessibilityLabel(Text("Thêm mốc ở vị trí đang chạy"))
    }
}

private enum StripClock {
    static func remaining(_ info: TransportInfo) -> String {
        ClipTransportStrip.clock(info.playback.progress(at: .now).remaining)
    }
}

private struct StripButton: View {
    let systemImage: String
    let help: String
    var tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint ?? Palette.text2)
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(Text(verbatim: help))
        .accessibilityLabel(Text(verbatim: help))
    }
}

/// Thanh tua: rê chuột hiện hình của điểm tới; kéo thì kim mờ chạy theo, LED chưa đổi; thả mới tua; Esc huỷ.
private struct ScrubBar: View {
    let info: TransportInfo
    /// Đích đang gộp từ lệnh tua bước (nút ±10 giây, phím gán).
    let pending: Double?
    /// Mốc của clip (N3b.2): vạch trắng chưa tới, mờ đã qua, vàng khi hỏng; rê chuột hiện nhãn; bấm vạch là tua tới
    /// trước mốc 2 giây để thử.
    let cues: [MediaCue]
    @Environment(AppEnvironment.self) private var environment
    @State private var hover: Double?
    @State private var drag: Double?
    @State private var cancelled = false
    /// Chuột còn đang giữ trên thanh tua (kể cả sau khi Esc huỷ): lần kéo tiếp theo của cùng cú giữ chuột không mở
    /// lại lần kéo (G13).
    @State private var dragActive = false
    /// Chuột đã ra xa thanh (lên, xuống quá ``cancelMargin``): thả tay lúc này không tua (Phuoc chọn A 2026-12-30).
    @State private var outside = false
    @State private var thumbnails = ClipFrameThumbnailer()
    @State private var hoveredMark: MediaCue.ID?
    /// Ra xa thanh quá chừng này (điểm) là huỷ khi thả tay.
    static let cancelMargin: CGFloat = 28

    /// Chữ trên ô hình khi lần kéo sẽ không tua: đã Esc, hay chuột đang ở xa thanh.
    private var peekNotice: String? {
        guard drag != nil else { return nil }
        if cancelled { return String(localized: "Đã huỷ tua") }
        return outside ? String(localized: "Thả tay: không tua") : nil
    }

    /// Mốc đang bật, có thời điểm trong clip.
    private func marks(duration: Double) -> [CueMark] {
        cues.compactMap { cue in
            guard cue.enabled, let time = cue.time(duration: duration) else { return nil }
            return CueMark(cue: cue, time: time, broken: environment.isMediaCueBroken(cue))
        }
    }

    /// Vạch gần `x` nhất trong 5 điểm.
    private func nearestMark(at x: CGFloat, width: CGFloat, duration: Double) -> CueMark? {
        marks(duration: duration)
            .map { ($0, abs(CGFloat($0.time / duration) * width - x)) }
            .filter { $0.1 <= 5 }
            .min { $0.1 < $1.1 }?.0
    }

    private func macroName(_ effect: MediaCue.Effect) -> String? {
        guard case .runMacro(let id) = effect else { return nil }
        return environment.library?.macros[id]?.name
    }

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let duration = max(0.001, info.playback.duration)
            let x = { (seconds: Double) in CGFloat(min(max(0, seconds / duration), 1)) * width }
            let hot = hover != nil || drag != nil
            let live = cancelled || outside ? nil : drag
            ScrubTrack(
                info: info, ghost: live ?? pending, hot: hot, marks: marks(duration: duration), hoveredMark: hoveredMark
            )
            .frame(width: width, height: geometry.size.height)
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) {
                if drag == nil, let id = hoveredMark, let mark = marks(duration: duration).first(where: { $0.id == id })
                {
                    CueTip(mark: mark, macroName: macroName(mark.cue.effect))
                        .fixedSize()
                        .offset(x: min(max(0, x(mark.time) - 90), max(0, width - 180)), y: -46)
                        .allowsHitTesting(false)
                } else if let point = drag ?? hover {
                    // Rê chuột vẽ lại ô này; vị trí đọc lúc đó, không cần theo nhịp đồng hồ.
                    FramePeek(
                        info: info, seconds: point, delta: point - info.position(at: .now), thumbnails: thumbnails,
                        notice: peekNotice
                    )
                    .offset(x: min(max(0, x(point) - 76), width - 152), y: -118)
                    .allowsHitTesting(false)
                }
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hover = Double(min(max(0, location.x / width), 1)) * duration
                    hoveredMark = nearestMark(at: location.x, width: width, duration: duration)?.id
                case .ended:
                    hover = nil
                    hoveredMark = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !dragActive {
                            dragActive = true
                            cancelled = false
                            // Esc đi qua bộ nghe phím Trực tiếp trước (Esc của khung Media, của lớp): giao cho lần kéo.
                            SeekDragCancel.handler = { cancelled = true }
                        }
                        guard !cancelled else { return }
                        drag = Double(min(max(0, value.location.x / width), 1)) * duration
                        outside =
                            value.location.y < -Self.cancelMargin
                            || value.location.y > geometry.size.height + Self.cancelMargin
                    }
                    .onEnded { value in
                        let wasCancelled = cancelled || outside
                        defer {
                            drag = nil
                            cancelled = false
                            outside = false
                            dragActive = false
                            SeekDragCancel.handler = nil
                        }
                        guard !wasCancelled else { return }
                        // Bấm (không kéo) trúng vạch mốc: tua tới trước mốc 2 giây để thử.
                        if abs(value.translation.width) < 2,
                            let mark = nearestMark(at: value.location.x, width: width, duration: duration)
                        {
                            environment.seekTransportFromDrag(info.layer, to: max(0, mark.time - 2), source: .strip)
                            return
                        }
                        let target = Double(min(max(0, value.location.x / width), 1)) * duration
                        environment.seekTransportFromDrag(info.layer, to: target, source: .strip)
                    }
            )
            .background {
                if drag != nil {
                    // Esc khi đang kéo: huỷ, không tua (dự phòng khi bộ nghe phím Trực tiếp không chạy).
                    Button("") { cancelled = true }
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            // Lỡ thả tay: "Quay lại 1:23" 5 giây ngay trên thanh (Phuoc chọn A 2026-12-30).
            SeekUndoButton(source: .strip, layer: info.layer)
                .alignmentGuide(.top) { $0[.bottom] + 6 }
        }
        .frame(height: 24)
        .help(Text("Bấm để tua tới điểm đó; kéo rồi thả để tua (Esc hoặc kéo ra xa thanh: huỷ)"))
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: UIText.s("Vị trí %@", "\(info.layer.title)")))
        .accessibilityValue(Text(verbatim: ClipTransportStrip.clock(pending ?? info.position(at: .now))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: environment.nudgeTransport(by: AppEnvironment.transportStep)
            case .decrement: environment.nudgeTransport(by: -AppEnvironment.transportStep)
            @unknown default: break
            }
        }
    }
}

/// Thanh tua chạy theo đồng hồ (nền, phần đã chạy, đích đang chờ, vạch mốc, kim), vẽ trong ``TickingCanvas``: nhịp
/// 0,25 giây chỉ vẽ lại thanh này bằng Core Graphics, không đụng đồ thị SwiftUI của cửa sổ (đo 26/12: `TimelineView` +
/// `Canvas` vẫn bắt cửa sổ chính dàn lại mỗi nhịp, phát nhạc tốn 35% CPU).
private struct ScrubTrack: View {
    let info: TransportInfo
    let ghost: Double?
    let hot: Bool
    let marks: [CueMark]
    let hoveredMark: MediaCue.ID?

    var body: some View {
        let info = info
        let ghost = ghost
        let barHeight: CGFloat = hot ? 6 : 4
        let marks = marks
        let hoveredMark = hoveredMark
        let colors = ScrubColors()
        TickingCanvas(interval: 0.25) { context, size, date in
            let position = info.position(at: date)
            let duration = max(0.001, info.playback.duration)
            let width = size.width
            let middle = size.height / 2
            let x = { (seconds: Double) in CGFloat(min(max(0, seconds / duration), 1)) * width }
            let barTop = middle - barHeight / 2
            func capsule(_ rect: CGRect) -> CGPath {
                let radius = min(rect.height, rect.width) / 2
                return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            }
            func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
                let corner = min(radius, rect.width / 2, rect.height / 2)
                return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            }
            func fill(_ path: CGPath, _ color: CGColor) {
                context.addPath(path)
                context.setFillColor(color)
                context.fillPath()
            }
            func stroke(_ path: CGPath, _ color: CGColor, _ lineWidth: CGFloat) {
                context.addPath(path)
                context.setStrokeColor(color)
                context.setLineWidth(lineWidth)
                context.strokePath()
            }
            fill(capsule(CGRect(x: 0, y: barTop, width: width, height: barHeight)), colors.track)
            fill(capsule(CGRect(x: 0, y: barTop, width: x(position), height: barHeight)), colors.played)
            if let ghost {
                context.setFillColor(colors.ghostSpan)
                context.fill(
                    CGRect(
                        x: min(x(ghost), x(position)), y: barTop, width: abs(x(ghost) - x(position)),
                        height: barHeight))
                context.setFillColor(colors.ghostLine)
                context.fill(CGRect(x: x(ghost) - 1, y: middle - 9, width: 2, height: 18))
            }
            for mark in marks {
                let isHot = hoveredMark == mark.id
                let markWidth: CGFloat = isHot ? 4 : 2
                let markHeight: CGFloat = isHot ? 16 : 12
                let path = rounded(
                    CGRect(
                        x: x(mark.time) - markWidth / 2, y: middle - markHeight / 2, width: markWidth,
                        height: markHeight), 1)
                let color = mark.broken ? colors.broken : (mark.time < position ? colors.passedMark : colors.mark)
                fill(path, color)
                stroke(path, colors.outline, 1)
            }
            let head = rounded(CGRect(x: x(position) - 1.5, y: middle - 7, width: 3, height: 14), 1.5)
            fill(head, colors.mark)
            stroke(head, colors.outline, 2)
        }
        .allowsHitTesting(false)
    }
}

/// Màu của thanh tua, đổi sẵn sang `CGColor` một lần mỗi lần dựng (không đổi mỗi nhịp).
private struct ScrubColors {
    let track = NSColor(Palette.bgPressed).cgColor
    let played = NSColor(Palette.accent).cgColor
    let ghostSpan = NSColor(Color.white.opacity(0.16)).cgColor
    let ghostLine = NSColor(Palette.text.opacity(0.55)).cgColor
    let broken = NSColor(Palette.late).cgColor
    let passedMark = NSColor(Color.white.opacity(0.35)).cgColor
    let mark = NSColor.white.cgColor
    let outline = NSColor(Palette.bgWindow).cgColor
}

/// Một vạch mốc trên thanh tua.
private struct CueMark: Identifiable {
    let cue: MediaCue
    let time: Double
    let broken: Bool
    var id: MediaCue.ID { cue.id }
}

/// Nhãn nổi khi rê chuột lên vạch mốc: nhãn, thời điểm và việc làm.
private struct CueTip: View {
    let mark: CueMark
    let macroName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: MediaCueText.label(mark.cue)).font(Typography.small).foregroundStyle(Palette.text)
            Text(
                verbatim: ClipTransportStrip.clock(mark.time) + " · "
                    + MediaCueText.effect(mark.cue.effect, macroName: macroName).lowercasedFirst
            )
            .font(.system(size: 11))
            .foregroundStyle(mark.broken ? Palette.late : Palette.text3)
        }
        .lineLimit(1)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
    }
}

extension String {
    /// Chữ đầu viết thường, để ghép giữa câu ("2:30 · lời nhắn lên màn hình nhắc").
    fileprivate var lowercasedFirst: String {
        guard let first else { return self }
        return first.lowercased() + dropFirst()
    }
}

/// Ô nhỏ trên thanh tua và trên dòng ô Lớp khi kéo: hình của điểm sẽ tới (video) và giờ, khoảng cách tới vị trí hiện
/// tại. `notice` (huỷ: Esc, kéo ra ngoài) làm hình mờ xám và thay dòng giờ bằng lý do.
struct FramePeek: View {
    let info: TransportInfo
    let seconds: Double
    let delta: Double
    let thumbnails: ClipFrameThumbnailer
    var notice: String?
    @Environment(AppEnvironment.self) private var environment

    static let width: CGFloat = 152

    var body: some View {
        let _ = thumbnails.revision
        let url = info.isVideo ? environment.transportURL(info.mediaID) : nil
        let image = url.flatMap { thumbnails.image(for: $0, at: seconds) }
        VStack(spacing: 4) {
            if info.isVideo {
                ZStack {
                    Rectangle().fill(Color.black)
                    if let image {
                        Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                            .saturation(notice == nil ? 1 : 0)
                            .opacity(notice == nil ? 1 : 0.25)
                    }
                }
                .frame(width: 144, height: 81)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            if let notice {
                Text(verbatim: notice)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            } else {
                HStack {
                    Text(verbatim: ClipTransportStrip.clock(seconds)).foregroundStyle(Palette.text)
                    Spacer(minLength: 6)
                    Text(verbatim: (delta >= 0 ? "+" : "−") + ClipTransportStrip.clock(abs(delta)))
                        .foregroundStyle(Palette.text2)
                }
                .font(Typography.numberSmall)
                .padding(.horizontal, 2)
            }
        }
        .padding(4)
        .frame(width: Self.width)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
    }
}

/// Nút "Quay lại 1:23" sau khi kéo chuột tua (Phuoc chọn A 2026-12-30): hiện 5 giây ở đúng chỗ vừa kéo (dòng ô Lớp
/// hay thanh tua khung LED), giờ trên nút chạy theo, vạch cam ở đáy rút dần. Nhịp 4 lần/giây chỉ trong 5 giây đó.
struct SeekUndoButton: View {
    static let height: CGFloat = 28
    let source: SeekUndoOffer.Source
    let layer: TransportLayer
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let offer = environment.seekUndo, offer.source == source, offer.layer == layer {
            TimelineView(.periodic(from: offer.at, by: 0.25)) { context in
                let left = max(0, SeekUndoOffer.duration - context.date.timeIntervalSince(offer.at))
                let time = ClipTransportStrip.clock(offer.returnTarget(at: context.date))
                Button {
                    environment.undoSeek()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Palette.accent)
                        Text(verbatim: UIText.s("Quay lại %@", time))
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Palette.text)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: Self.height)
                    .overlay(alignment: .bottomLeading) {
                        GeometryReader { proxy in
                            Rectangle().fill(Palette.accent)
                                .frame(width: proxy.size.width * left / SeekUndoOffer.duration, height: 2)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                    }
                }
                .buttonStyle(SeekUndoButtonStyle())
                .help(Text(verbatim: UIText.s("Bấm để quay lại %@, chỗ lẽ ra đang phát nếu không tua", time)))
            }
            .fixedSize()
            .transition(.opacity)
        }
    }
}

private struct SeekUndoButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: 4).fill(
                        configuration.isPressed ? Palette.bgHover : isHovered ? Palette.lineStrong : Palette.bgPressed)
                )
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .shadow(color: .black.opacity(0.55), radius: 9, y: 4)
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}

/// "Đã huỷ tua" chừng một giây sau khi thả tay ở lần kéo đã huỷ trên dòng ô Lớp.
struct SeekCancelNotice: View {
    static let height: CGFloat = 26

    var body: some View {
        Text("Đã huỷ tua")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.text2)
            .padding(.horizontal, 10)
            .frame(height: Self.height)
            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgOverlay))
            .shadow(color: .black.opacity(0.5), radius: 9, y: 4)
            .fixedSize()
    }
}

/// Esc khi đang kéo thanh tua (G13): bộ nghe phím Trực tiếp gọi trước mọi phím khác, để Esc huỷ lần kéo thay vì rời
/// khung Media hay rơi xuống lần kéo vẫn tiếp tục và tua khi thả chuột.
@MainActor enum SeekDragCancel {
    static var handler: (() -> Void)?
}
