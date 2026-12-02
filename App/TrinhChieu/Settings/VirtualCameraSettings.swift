import SwiftUI

/// Dòng "Camera ảo" trong Cài đặt > Đầu ra > Phát cho Zoom (TZ.2), theo mẫu `design/settings-outputs.html`.
struct VirtualCameraRow: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var confirmsUninstall = false

    var body: some View {
        let camera = environment.virtualCamera
        let state = camera.state
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(
                title: "Virtual camera", detail: detail(state, inApplications: camera.isInApplicationsFolder),
                showsDivider: false
            ) {
                HStack(spacing: 8) {
                    status(state)
                    actions(state, camera: camera)
                }
            }
            if state == .needsApproval {
                VirtualCameraApprovalSteps { camera.openExtensionSettings() }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
            }
        }
        .confirmationDialog(
            Text("Uninstall \"\(VirtualCameraIdentity.deviceName)\"?"), isPresented: $confirmsUninstall
        ) {
            Button("Uninstall virtual camera", role: .destructive) { camera.uninstall() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Zoom and other meeting apps will no longer see this camera after they reopen. This is a macOS action and cannot be undone; you can install it again later."
            )
        }
    }

    private func detail(_ state: VirtualCameraState, inApplications: Bool) -> String {
        switch state {
        case .notInstalled where !inApplications:
            return String(localized: "Move the app to the Applications folder, then open it again.")
        case .notInstalled:
            return String(localized: "Zoom sees the app as a webcam, no screen sharing needed.")
        case .needsApproval:
            return String(localized: "macOS needs your approval before the camera appears.")
        case .needsRelaunch:
            return String(localized: "Installed. Quit and reopen the app to connect the camera.")
        case .installed:
            return String(
                format: String(localized: "Choose \"%@\" as the camera in Zoom. 1920 × 1080, 30 frames per second."),
                VirtualCameraIdentity.deviceName)
        case .inUse:
            return String(localized: "A meeting app is using the camera. 1920 × 1080, 30 frames per second.")
        case .failed(let message):
            return message
        }
    }

    @ViewBuilder private func status(_ state: VirtualCameraState) -> some View {
        switch state {
        case .notInstalled:
            Pill(text: String(localized: "Not installed"), foreground: Palette.text3, background: Palette.bgHover)
        case .needsApproval:
            Pill(text: String(localized: "Waiting for approval"), foreground: Palette.lateInk, background: Palette.late)
        case .needsRelaunch:
            Pill(text: String(localized: "Reopen needed"), foreground: Palette.lateInk, background: Palette.late)
        case .installed:
            HStack(spacing: 6) {
                Lamp(style: .idle)
                Text("Installed").font(Typography.caption).foregroundStyle(Palette.text2)
            }
        case .inUse:
            HStack(spacing: 6) {
                Lamp(style: .breathing(Palette.ok))
                Text("In use").font(Typography.caption).foregroundStyle(Palette.text2)
            }
        case .failed:
            Pill(text: String(localized: "Error"), foreground: Palette.lateInk, background: Palette.late)
        }
    }

    @ViewBuilder private func actions(_ state: VirtualCameraState, camera: VirtualCameraController) -> some View {
        switch state {
        case .notInstalled where !camera.isInApplicationsFolder:
            Button("Open Applications folder") { camera.openApplicationsFolder() }
                .buttonStyle(ControlButtonStyle(small: true))
        case .notInstalled, .failed:
            Button(state == .notInstalled ? "Install virtual camera…" : "Try again") { camera.install() }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(camera.isBusy || !camera.isInApplicationsFolder)
        case .needsApproval:
            EmptyView()
        case .needsRelaunch:
            Button("Reopen app") { camera.relaunch() }
                .buttonStyle(ControlButtonStyle(small: true))
        case .installed, .inUse:
            Button("Uninstall virtual camera…") { confirmsUninstall = true }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(camera.isBusy)
        }
    }
}

/// Ba bước duyệt camera trong Cài đặt hệ thống, kèm nút mở thẳng trang đó.
struct VirtualCameraApprovalSteps: View {
    let openSettings: () -> Void

    static let steps: [LocalizedStringKey] = [
        "Open **System Settings**.",
        "Go to **General**, **Login Items & Extensions**.",
        "Turn on the app under **Camera Extensions**.",
    ]

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: "\(index + 1)")
                            .font(Typography.numberSmall)
                            .foregroundStyle(Palette.text3)
                            .frame(width: 14, alignment: .trailing)
                        Text(step)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text)
                    }
                }
            }
            Spacer()
            Button("Open System Settings", action: openSettings)
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
    }
}
