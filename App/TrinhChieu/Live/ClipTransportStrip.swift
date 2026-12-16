import CoreGraphics
import CoreModel
import SwiftUI

/// Dải tua dưới khung Đầu ra chính (T1.24 phương án B, Phuoc chọn 2026-12-15; mẫu `design/clip-seek.html`).
///
/// Chọn lớp, −10 / Tạm dừng / +10, thanh tua, giờ. Kéo thanh thì LED chưa đổi (kim mờ chỉ điểm sẽ tới, ô nhỏ hiện
/// hình của điểm đó), thả mới tua; `Esc` khi đang kéo thì huỷ; bấm một điểm là tua ngay. Không có gì tua được thì dải
/// giữ chỗ và ghi "Không có clip đang chạy", để giao diện không nhảy.
struct ClipTransportStrip: View {
    nonisolated static let height: CGFloat = 34
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let infos = environment.transportInfos
        let active = environment.activeTransport
        HStack(spacing: 8) {
            if let active {
                LayerPicker(infos: infos, active: active.layer)
                buttons(active)
                TimelineView(DiagnosticSwitches.periodic(by: 0.25)) { context in
                    let pending = environment.transportPending.flatMap { $0.layer == active.layer ? $0.target : nil }
                    let position = active.position(at: context.date)
                    HStack(spacing: 8) {
                        ScrubBar(info: active, position: position, pending: pending)
                        Text(verbatim: "\(Self.clock(pending ?? position)) / \(Self.clock(active.playback.duration))")
                            .font(Typography.numberSmall)
                            .foregroundStyle(Palette.text2)
                            .fixedSize()
                    }
                }
            } else {
                Label {
                    Text(verbatim: "Không có clip đang chạy · bấm thẻ ở ngăn Clip để phát")
                } icon: {
                    Image(systemName: "film")
                }
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgWindow))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "Dải tua clip"))
    }

    @ViewBuilder private func buttons(_ info: TransportInfo) -> some View {
        HStack(spacing: 2) {
            StripButton(label: "−10", key: "J", help: "Lùi 10 giây (J; ⇧J: 30 giây)") {
                environment.nudgeTransport(by: -AppEnvironment.transportStep)
            }
            StripButton(
                systemImage: info.isPaused ? "play.fill" : "pause.fill", key: "K",
                help: info.isPaused ? "Phát tiếp (K)" : "Tạm dừng (K)", tint: info.isPaused ? Palette.late : nil
            ) {
                environment.toggleTransportPause()
            }
            StripButton(label: "+10", key: "L", help: "Tới 10 giây (L; ⇧L: 30 giây)") {
                environment.nudgeTransport(by: AppEnvironment.transportStep)
            }
        }
    }

    nonisolated static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Nút chọn lớp ở đầu dải: một lớp thì chỉ là nhãn; nhiều lớp thì bấm để chọn.
private struct LayerPicker: View {
    let infos: [TransportInfo]
    let active: TransportLayer
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Menu {
            ForEach(infos.sorted { $0.layer.menuOrder < $1.layer.menuOrder }, id: \.layer) { info in
                Button {
                    environment.transportChoice = info.layer
                } label: {
                    Label {
                        Text(verbatim: "\(info.layer.title) · \(info.title) · còn \(StripClock.remaining(info))")
                    } icon: {
                        Image(systemName: info.layer.systemImage)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: active.systemImage).font(.system(size: 9))
                Text(verbatim: active.title).font(.system(size: 11, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .menuIndicator(infos.count > 1 ? .visible : .hidden)
        .buttonStyle(.plain)
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .fixedSize()
        .disabled(infos.count < 2)
        .help(Text(verbatim: infos.count > 1 ? "Đang tua lớp này; bấm để chọn lớp khác" : "Đang tua lớp này"))
    }
}

private enum StripClock {
    static func remaining(_ info: TransportInfo) -> String {
        ClipTransportStrip.clock(info.playback.progress(at: .now).remaining)
    }
}

private struct StripButton: View {
    var label: String?
    var systemImage: String?
    let key: String
    let help: String
    var tint: Color?
    let action: () -> Void

    init(
        label: String? = nil, systemImage: String? = nil, key: String, help: String, tint: Color? = nil,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.systemImage = systemImage
        self.key = key
        self.help = help
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 10, weight: .semibold))
                }
                if let label {
                    Text(verbatim: label).font(.system(size: 10.5, weight: .medium, design: .monospaced))
                }
                Text(verbatim: key).font(.system(size: 10, design: .monospaced)).foregroundStyle(Palette.text3)
            }
            .foregroundStyle(tint ?? Palette.text2)
            .padding(.horizontal, 5)
            .frame(minWidth: 26, minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: help))
        .accessibilityLabel(Text(verbatim: help))
    }
}

/// Thanh tua: rê chuột hiện hình của điểm tới; kéo thì kim mờ chạy theo, LED chưa đổi; thả mới tua; Esc huỷ.
private struct ScrubBar: View {
    let info: TransportInfo
    let position: Double
    /// Đích đang gộp từ phím J, L.
    let pending: Double?
    @Environment(AppEnvironment.self) private var environment
    @State private var hover: Double?
    @State private var drag: Double?
    @State private var cancelled = false
    @State private var thumbnails = ClipFrameThumbnailer()

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let duration = max(0.001, info.playback.duration)
            let x = { (seconds: Double) in CGFloat(min(max(0, seconds / duration), 1)) * width }
            let ghost = drag ?? pending
            let hot = hover != nil || drag != nil
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.bgPressed).frame(height: hot ? 6 : 4)
                Capsule().fill(Palette.accent).frame(width: x(position), height: hot ? 6 : 4)
                if let ghost {
                    Rectangle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: abs(x(ghost) - x(position)), height: hot ? 6 : 4)
                        .offset(x: min(x(ghost), x(position)))
                    Rectangle()
                        .fill(Palette.text.opacity(0.55))
                        .frame(width: 2, height: 18)
                        .offset(x: x(ghost) - 1)
                }
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.white)
                    .frame(width: 3, height: 14)
                    .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Palette.bgWindow, lineWidth: 2))
                    .offset(x: x(position) - 1.5)
            }
            .frame(width: width, height: geometry.size.height)
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) {
                if let point = drag ?? hover {
                    FramePeek(info: info, seconds: point, delta: point - position, thumbnails: thumbnails)
                        .offset(x: min(max(0, x(point) - 76), width - 152), y: -118)
                        .allowsHitTesting(false)
                }
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hover = Double(min(max(0, location.x / width), 1)) * duration
                case .ended:
                    hover = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if drag == nil { cancelled = false }
                        guard !cancelled else { return }
                        drag = Double(min(max(0, value.location.x / width), 1)) * duration
                    }
                    .onEnded { value in
                        defer {
                            drag = nil
                            cancelled = false
                        }
                        guard !cancelled else { return }
                        let target = Double(min(max(0, value.location.x / width), 1)) * duration
                        environment.seekTransport(info.layer, to: target)
                    }
            )
            .background {
                if drag != nil {
                    // Esc khi đang kéo: huỷ, không tua.
                    Button("") {
                        cancelled = true
                        drag = nil
                    }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }
        .frame(height: 24)
        .help(Text(verbatim: "Bấm để tua tới điểm đó; kéo rồi thả để tua (Esc: huỷ)"))
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "Vị trí \(info.layer.title)"))
        .accessibilityValue(Text(verbatim: ClipTransportStrip.clock(position)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: environment.nudgeTransport(by: AppEnvironment.transportStep)
            case .decrement: environment.nudgeTransport(by: -AppEnvironment.transportStep)
            @unknown default: break
            }
        }
    }
}

/// Ô nhỏ trên thanh: hình của điểm sẽ tới (video) và giờ, khoảng cách tới vị trí hiện tại.
private struct FramePeek: View {
    let info: TransportInfo
    let seconds: Double
    let delta: Double
    let thumbnails: ClipFrameThumbnailer
    @Environment(AppEnvironment.self) private var environment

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
                    }
                }
                .frame(width: 144, height: 81)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            HStack {
                Text(verbatim: ClipTransportStrip.clock(seconds)).foregroundStyle(Palette.text)
                Spacer(minLength: 6)
                Text(verbatim: (delta >= 0 ? "+" : "−") + ClipTransportStrip.clock(abs(delta)))
                    .foregroundStyle(Palette.text2)
            }
            .font(Typography.numberSmall)
            .padding(.horizontal, 2)
        }
        .padding(4)
        .frame(width: 152)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
    }
}
