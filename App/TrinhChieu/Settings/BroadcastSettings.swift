import SwiftUI

/// Cài đặt > Đầu ra > Phát cho Zoom và phần mềm họp (TZ.1), theo mẫu `design/settings-outputs.html` (`#bc-title`).
struct BroadcastSettings: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsZoomHelp = false

    var body: some View {
        let config = environment.settings.value.broadcastWindow
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: "Phát cho Zoom và phần mềm họp", systemImage: "macwindow",
                detail: "Hình gửi lên Zoom khi không dùng Cầu nối."
            ) { EmptyView() }
            SettingsGroup {
                SettingsRow(
                    title: "Broadcast window",
                    detail: String(
                        localized: "Opens a window carrying the main output picture for you to share in Zoom.")
                ) {
                    HStack(spacing: 12) {
                        if config.enabled {
                            Lamp(style: lampStyle)
                                .help(Text(verbatim: environment.outputs.broadcast.tooltip))
                        }
                        Picker(selection: heightBinding) {
                            Text(verbatim: "1920 × 1080").tag(1080)
                            Text(verbatim: "1280 × 720").tag(720)
                        } label: {
                            Text("Broadcast window picture size")
                        }
                        .labelsHidden()
                        .frame(width: 128)
                        Toggle(isOn: enabledBinding) {
                            Text("Turn on broadcast window")
                        }
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
                SettingsRow(
                    title: "How to share",
                    detail: String(
                        localized:
                            "Zoom, Share, Window tab, choose \"System: Broadcast window\". Sound goes through the mixer; no need to share audio."
                    )
                ) {
                    Button("See how to share in Zoom") { showsZoomHelp = true }
                        .buttonStyle(ControlButtonStyle(small: true))
                }
                VirtualCameraRow()
            }
        }
        .sheet(isPresented: $showsZoomHelp) {
            ZoomShareHelpSheet()
        }
    }

    private var lampStyle: Lamp.Style {
        let status = environment.outputs.broadcast
        if status.hasProblem { return .steady(Palette.late) }
        return status == .live ? .breathing(Palette.ok) : .idle
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { environment.settings.value.broadcastWindow.enabled },
            set: { environment.setBroadcastEnabled($0) }
        )
    }

    private var heightBinding: Binding<Int> {
        Binding(
            get: { environment.settings.value.broadcastWindow.pixelSize.height == 720 ? 720 : 1080 },
            set: { environment.setBroadcastHeight($0) }
        )
    }
}

/// Sáu bước chia sẻ Cửa sổ phát trong Zoom (bài trợ giúp `App/Resources/Help/phat-len-zoom.md`).
struct ZoomShareHelpSheet: View {
    @Environment(\.dismiss) private var dismiss

    static let steps: [LocalizedStringKey] = [
        "Turn on **Broadcast window** in Settings, Outputs.",
        "In the Zoom meeting, click **Share**.",
        "Choose the **Window** tab.",
        "Choose **System: Broadcast window**.",
        "No need to tick **Share sound**: sound goes through the mixer.",
        "When showing video, tick **Optimize for video**.",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Share the broadcast window in Zoom")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: "\(index + 1)")
                            .font(Typography.numberSmall)
                            .foregroundStyle(Palette.text3)
                            .frame(width: 14, alignment: .trailing)
                        Text(step)
                            .font(Typography.body)
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text("Do not hide the app with ⌘H while sharing: Zoom may lose the picture.")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(Palette.bgOverlay)
    }
}

/// Đèn "Phát" trên thanh công cụ (TZ.1): ẩn khi cửa sổ phát tắt; thở xanh khi đang mở; vàng kèm chú giải khi có
/// vấn đề.
struct BroadcastMeter: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let status = environment.outputs.broadcast
        let cameraInUse = environment.virtualCamera.state.isInUse
        if status.isVisible || cameraInUse {
            let tooltip = Self.tooltip(status: status, cameraInUse: cameraInUse)
            HStack(spacing: 8) {
                Lamp(style: status.hasProblem ? .steady(Palette.late) : .breathing(Palette.ok))
                Text("Broadcast")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
            }
            .padding(.horizontal, 10)
            .frame(height: Metrics.controlHeight)
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
            .help(Text(verbatim: tooltip))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Broadcast window"))
            .accessibilityValue(Text(verbatim: tooltip))
        }
    }

    /// Chú giải: tình trạng cửa sổ phát (nếu bật), thêm một dòng khi camera ảo đang được dùng (TZ.2).
    static func tooltip(status: BroadcastStatus, cameraInUse: Bool) -> String {
        var lines: [String] = []
        if status.isVisible {
            lines.append(status.tooltip)
        }
        if cameraInUse {
            lines.append(String(localized: "Virtual camera: a meeting app is using it"))
        }
        return lines.joined(separator: "\n")
    }
}
