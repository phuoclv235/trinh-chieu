import AppKit
import CoreModel
import NodeSync
import SwiftUI

/// Gốc cửa sổ chính khi máy ở Chế độ máy con: khởi động ``NodeModeController`` một lần rồi hiện ``NodeModeWindow``.
struct NodeModeRoot: View {
    let controller: NodeModeController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NodeModeWindow(controller: controller)
            .task { await controller.start() }
            .onAppear {
                // Bấm Dock hay mục menu "Về chế độ đầy đủ…" sau khi bạn đã đóng cửa sổ máy con: mở lại cửa sổ.
                let openWindow = openWindow
                controller.reopenControlWindow = { openWindow(id: "main") }
            }
    }
}

/// Cửa sổ tình trạng của máy con (mẫu `design/nodes.html` trạng thái `node-window`, `node-window-lost`,
/// `node-window-pair`, `node-window-version`, `node-window-leave`): tên máy, đường nối, bốn ô thông tin, màn của máy
/// này, công tắc tự mở và hai nút đổi.
struct NodeModeWindow: View {
    let controller: NodeModeController
    @State private var confirmLeave = false
    /// Ô "Nhập địa chỉ máy chủ…" (mẫu `node-pairing-manual`): mở ra khi bấm, hay sẵn mở khi đã lưu địa chỉ.
    @State private var manualOpen: Bool?
    @State private var manualText: String?

    var body: some View {
        let text = controller.windowText
        VStack(alignment: .leading, spacing: 0) {
            titleBar
            content(text)
        }
        .frame(width: width)
        .frame(minHeight: 420)
        .background(Palette.bgWindow)
        .preferredColorScheme(.dark)
        .background(
            WindowConfigurator { window in
                window.title = title
                controller.setControlWindow(window)
            }
        )
        .alert(Text(verbatim: NodeModeText.leaveTitle(master: controller.masterName)), isPresented: $confirmLeave) {
            Button(role: .cancel) {
            } label: {
                Text("Huỷ")
            }
            Button(role: .destructive) {
                controller.leaveMaster()
            } label: {
                Text("Rời máy chủ")
            }
        } message: {
            Text(verbatim: NodeModeText.leaveBody(displayCount: max(controller.outputs.displays.count, 1)))
        }
    }

    private var standby: StandbyReplica { controller.standby }

    private var title: String { standby.isActive ? StandbyText.windowTitle : NodeModeText.windowTitle }

    /// Máy dự phòng rộng hơn; bảng báo lớn rộng nhất (mẫu `standby-window`, `standby-alert-*`).
    private var width: CGFloat {
        guard standby.isActive else { return 560 }
        return standby.isAsking || standby.isTakingOver ? 760 : 600
    }

    @ViewBuilder private func content(_ text: NodeWindowText) -> some View {
        if case .takingOver = standby.phase {
            StandbyTakingOverPanel()
        } else if let alert = standby.alert {
            StandbyAlertPanel(controller: controller, alert: alert)
        } else {
            normal(text)
            Spacer(minLength: 0)
            Hairline()
            footer(text)
        }
    }

    @ViewBuilder private func normal(_ text: NodeWindowText) -> some View {
        if case .failed(let reason) = controller.stage {
            failure(reason)
        } else {
            if standby.isActive {
                StandbyWindowHead(controller: controller)
            } else {
                head(text)
                if let block = controller.statusBlock {
                    statusBlock(block)
                }
                facts(text)
                StandbyReclaimRow(standby: standby)
            }
            Hairline()
            if controller.phase == .searching {
                manualSection
                Hairline()
            }
            screens(text)
            if standby.isActive { StandbyCopies(standby: standby) }
        }
    }

    private var titleBar: some View {
        Text(verbatim: title)
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(WindowDragArea())
    }

    private func head(_ text: NodeWindowText) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Lamp(style: Self.lamp(text.tone))
                Text(verbatim: controller.nodeName)
                    .font(Typography.columnTitle)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Pill(text: text.pill, foreground: Self.ink(text.tone), background: Self.fill(text.tone))
            }
            subtitle(text.subtitle)
                .font(Typography.body)
                .foregroundStyle(Palette.text2)
                .padding(.leading, 17)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    /// Khối tình trạng lớn của máy đường xa (TM.18, mẫu `node-window-audio-status`, `-weak`, `-lost`): người trông phòng phụ
    /// đọc được từ xa, và biết là không cần bấm gì.
    private func statusBlock(_ block: NodeStatusBlock) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Circle()
                .fill(Self.statusInk(block.tone))
                .frame(width: 14, height: 14)
                .padding(.top, 7)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: block.title)
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: block.detail)
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(Palette.bgPanel)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                .strokeBorder(block.tone == .ok ? Palette.lineStrong : Self.statusInk(block.tone))
        )
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .accessibilityElement(children: .combine)
    }

    private static func statusInk(_ tone: NodeStatusBlock.Tone) -> Color {
        switch tone {
        case .ok: Palette.ok
        case .weak: Palette.late
        case .lost: Palette.danger
        }
    }

    private func subtitle(_ parts: [String]) -> Text {
        var result = Text(verbatim: "")
        for (index, part) in parts.enumerated() {
            let piece = Text(verbatim: part)
            result = result + (index == 1 ? piece.fontWeight(.semibold).foregroundColor(Palette.text) : piece)
        }
        return result
    }

    private func facts(_ text: NodeWindowText) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(text.facts.enumerated()), id: \.offset) { index, fact in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: fact.label)
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                    if let progress = fact.progress {
                        ProgressView(value: min(max(progress, 0), 1))
                            .progressViewStyle(.linear)
                            .tint(Palette.accent)
                            .frame(maxWidth: 80)
                    }
                    Text(verbatim: fact.value)
                        .font(Typography.control)
                        .monospacedDigit()
                        .foregroundStyle(fact.tone.map(Self.ink) ?? Palette.text)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .overlay(alignment: .leading) {
                    if index > 0 { Rectangle().fill(Palette.line).frame(width: 1) }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 16)
    }

    private func screens(_ text: NodeWindowText) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Màn của máy này")
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
            if let notice = text.notice {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(text.tone == .lost ? Palette.danger : Palette.late)
                    Text(verbatim: notice)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let code = controller.pairingCode, let halves = NodeModeText.codeHalves(code) {
                pairingBox(halves)
            }
            let rows = controller.screenRows
            if rows.isEmpty {
                Text("Chưa cắm màn nào. Cắm màn rồi máy chủ sẽ thấy màn đó.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                screenRow(index: index, display: row.display, content: row.content, holds: text.holdsLastFrame)
            }
            // TM.14: đường xa qua VPN (mẫu `node-window-audio`).
            if let far = controller.farLine {
                checkLine(far)
            }
            // TM.9: Zoom, camera máy chủ chuyển tiếp đang có hình trên máy này (mẫu `node-window-look`).
            if let inputs = NodeModeText.inputsLine(count: controller.receivingInputs) {
                checkLine(inputs)
            }
            // TM.15: tiếng chương trình của máy này (mẫu `node-window-audio`, `node-window-audio-wait`).
            if controller.receivesProgramAudio {
                NodeAudioBox(controller: controller)
            }
            // TM.12: camera cắm ở máy này (mẫu `node-window-camera-*`); chỉ khi đã ghép máy chủ.
            if controller.hasCredentials {
                Text(verbatim: NodeModeText.cameraTitle)
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                    .padding(.top, 6)
                cameraBox
            }
        }
        .padding(20)
    }

    private func checkLine(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.ok).accessibilityHidden(true)
            Text(verbatim: text).font(Typography.caption).monospacedDigit().foregroundStyle(Palette.text2)
        }
    }

    // MARK: - Camera của máy này (TM.12)

    private var cameraBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: NodeModeText.cameraShareField)
                        .font(Typography.control.weight(.medium))
                        .foregroundStyle(Palette.text)
                    Text(verbatim: NodeModeText.cameraShareHint)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle(
                    isOn: Binding(get: { controller.shareCameras }, set: { controller.setShareCameras($0) })
                ) {
                    Text(verbatim: NodeModeText.cameraShareField)
                }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Palette.accent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            if controller.shareCameras {
                cameraDetails
            }
        }
        .background(Palette.bgPanel)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.lineStrong))
    }

    @ViewBuilder private var cameraDetails: some View {
        if controller.cameraShare == .denied {
            Hairline()
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late).accessibilityHidden(true)
                (Text(verbatim: NodeModeText.cameraDeniedLine).fontWeight(.semibold).foregroundColor(Palette.text)
                    + Text(verbatim: " " + NodeModeText.cameraDeniedDetail))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    InputSourcesSection.openCameraSettings()
                } label: {
                    Text(verbatim: NodeModeText.cameraDeniedButton)
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
        } else if controller.cameraShare == .on {
            let sending = controller.sendingCameras
            let names = Dictionary(controller.localCameras.map { ($0.key, $0.name) }, uniquingKeysWith: { a, _ in a })
            let line = NodeModeText.uplinkLine(
                sending.map {
                    NodeModeText.SendingCamera(name: names[$0.key] ?? $0.key, height: $0.height, fps: $0.fps)
                })
            if let line {
                Hairline()
                HStack(spacing: 8) {
                    Circle().fill(Palette.rec).frame(width: 7, height: 7).accessibilityHidden(true)
                    (Text(verbatim: line.lead).fontWeight(.semibold).foregroundColor(Palette.text)
                        + Text(verbatim: " · " + line.detail))
                        .font(Typography.control)
                        .foregroundStyle(Palette.text2)
                        .lineLimit(2)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.recSoft)
                .accessibilityElement(children: .combine)
            }
            if controller.localCameras.isEmpty {
                Hairline()
                Text(verbatim: NodeModeText.cameraNone)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            let sendingKeys = Set(sending.map(\.key))
            ForEach(controller.localCameras) { camera in
                Hairline()
                cameraRow(camera, sending: sendingKeys.contains(camera.key))
            }
        }
    }

    private func cameraRow(_ camera: NodeCameraUplink.LocalCamera, sending: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "video").font(.system(size: 12)).foregroundStyle(Palette.text3).frame(width: 15)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: camera.name)
                    .font(Typography.control)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Text(verbatim: NodeModeText.cameraKindText(camera.kind))
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: NodeModeText.cameraState(sending: sending))
                .font(sending ? Typography.caption.weight(.medium) : Typography.caption)
                .foregroundStyle(sending ? Palette.text : Palette.text3)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    // MARK: - Địa chỉ máy chủ nhập tay

    private var manualSection: some View {
        let open = manualOpen ?? !controller.manualAddress.isEmpty
        let text = Binding(
            get: { manualText ?? controller.manualAddress },
            set: { manualText = $0 })
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: NodeManualAddress.title)
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
            Button {
                manualOpen = !open
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .accessibilityHidden(true)
                    Text(verbatim: NodeManualAddress.toggle)
                }
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(verbatim: open ? String(localized: "Đang mở") : String(localized: "Đang đóng")))
            if open {
                Text(verbatim: NodeManualAddress.hint)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    TextField("", text: text, prompt: Text(verbatim: NodeManualAddress.placeholder))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                        .autocorrectionDisabled()
                        .accessibilityLabel(Text(verbatim: NodeManualAddress.fieldLabel))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5).strokeBorder(
                                controller.manualProblem == nil ? Color.clear : Palette.danger, lineWidth: 1)
                        )
                        .onSubmit { controller.connectManually(text.wrappedValue) }
                    Button {
                        controller.connectManually(text.wrappedValue)
                    } label: {
                        Text(
                            verbatim: controller.manualChecking ? NodeManualAddress.checking : NodeManualAddress.connect
                        )
                    }
                    .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                    .disabled(controller.manualChecking)
                }
                if let problem = controller.manualProblem {
                    let message = NodeManualAddress.message(problem)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.danger)
                            .accessibilityHidden(true)
                        (Text(verbatim: message.lead + " ").foregroundStyle(Palette.danger)
                            + Text(verbatim: message.help).foregroundStyle(Palette.text2))
                            .font(Typography.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                } else if !controller.manualAddress.isEmpty, !controller.manualChecking {
                    Text(verbatim: NodeManualAddress.saved)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pairingBox(_ halves: [String]) -> some View {
        HStack(spacing: 14) {
            Text(verbatim: halves.joined(separator: " "))
                .font(.system(size: 26, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.text)
                .accessibilityLabel(
                    Text(verbatim: "Mã ghép " + halves.joined().map { String($0) }.joined(separator: " ")))
            Text(verbatim: pairingHint)
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgRaised))
    }

    private var pairingHint: String {
        let count = controller.outputs.displays.count
        let screens = count > 1 ? UIText.s("trên cả %@ màn", "\(count)") : String(localized: "trên màn")
        let left =
            controller.pairingCountdown.map { UIText.s(" Còn %@.", NodeHostText.countdown($0)) } ?? ""
        return UIText.s("Mã cũng đang hiện to %@. Gõ mã ở máy chủ: Cài đặt › Máy con.%@", "\(screens)", "\(left)")
    }

    private func screenRow(index: Int, display: DisplayDescriptor, content: NodeScreenContent, holds: Bool)
        -> some View
    {
        HStack(spacing: 12) {
            thumbnail(display: display.uuid, content: content, holds: holds)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: display.name)
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Text(verbatim: screenDetail(index: index, display: display, content: content))
                    .font(Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.text3)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 6) {
                    if case .output = content {
                        Lamp(style: holds ? .off : .steady(Palette.ok))
                    }
                    Text(verbatim: NodeModeText.screenRole(content))
                        .font(Typography.control)
                        .foregroundStyle(isOutput(content) ? Palette.text : Palette.text3)
                }
                // TM.8: màn có Cảnh đầu ra riêng hiện tên Cảnh dưới tên vai (mẫu `node-window-look`).
                if isOutput(content), let look = controller.lookLine(forDisplay: display.uuid) {
                    Text(verbatim: look)
                        .font(Typography.small)
                        .foregroundStyle(Palette.text2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(Text(verbatim: look))
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line))
    }

    private func screenDetail(index: Int, display: DisplayDescriptor, content: NodeScreenContent) -> String {
        if controller.isHolding, isOutput(content) { return NodeModeText.holdingDetail(index: index) }
        return NodeModeText.displayDetail(
            index: index,
            display: NodeDisplay(
                id: display.uuid, name: display.name,
                pixelSize: PixelSize(width: Double(display.pixelWidth), height: Double(display.pixelHeight))))
    }

    private func isOutput(_ content: NodeScreenContent) -> Bool {
        if case .output = content { return true }
        return false
    }

    @ViewBuilder private func thumbnail(display: String, content: NodeScreenContent, holds: Bool) -> some View {
        if case .output = content, let layer = controller.previewLayer(forDisplay: display) {
            OutputPreview(layer: layer)
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(alignment: .bottomLeading) {
                    if holds {
                        Text(
                            verbatim: controller.isHolding
                                ? NodeModeText.holdingTag : String(localized: "Giữ hình cuối")
                        )
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Palette.text)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.7)))
                        .padding(4)
                    }
                }
        } else {
            Image(systemName: "display")
                .font(.system(size: 18))
                .foregroundStyle(Palette.text3)
                .frame(width: 96, height: 54)
                .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
        }
    }

    private func failure(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Hệ thống không mở được phần vẽ hình trên máy này")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            Text(
                verbatim: "Máy con cần GPU dùng được để chiếu. Bạn thử mở lại Hệ thống; nếu vẫn lỗi, về chế độ đầy đủ."
            )
            .font(Typography.body)
            .foregroundStyle(Palette.text2)
            Text(verbatim: reason)
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .textSelection(.enabled)
        }
        .padding(20)
    }

    private func footer(_ text: NodeWindowText) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle(
                    isOn: Binding(
                        get: { controller.launchAtLogin }, set: { controller.setLaunchAtLogin($0) })
                ) {
                    Text("Tự mở khi đăng nhập máy")
                        .font(Typography.control)
                        .foregroundStyle(Palette.text2)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Palette.accent)
                Spacer(minLength: 8)
                if standby.isActive {
                    // Về chế độ đầy đủ vẫn có ở menu (⇧⌘M); rời máy chủ chỉ hiện khi đang mất nối.
                    if text.canLeave, controller.phase != .online { leaveButton }
                    StandbyTakeoverButton(standby: standby)
                } else {
                    fullModeButton
                    if text.canLeave { leaveButton }
                }
            }
            if let problem = controller.launchAtLoginProblem {
                Text(verbatim: problem)
                    .font(Typography.small)
                    .foregroundStyle(Palette.late)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var fullModeButton: some View {
        Button {
            // Cùng đường hỏi với mục menu (⇧⌘M): hộp hỏi nổi cùng mức với cửa sổ, không bị màn ghép che.
            controller.requestFullMode()
        } label: {
            Text("Về chế độ đầy đủ…")
        }
        .buttonStyle(ControlButtonStyle(small: true))
    }

    private var leaveButton: some View {
        Button {
            confirmLeave = true
        } label: {
            Text("Rời máy chủ này…")
        }
        .buttonStyle(ControlButtonStyle(small: true))
    }

    // MARK: - Màu theo tình trạng

    static func lamp(_ tone: NodeWindowText.Tone) -> Lamp.Style {
        switch tone {
        case .ok: .steady(Palette.ok)
        case .idle: .idle
        case .late: .steady(Palette.late)
        case .lost: .breathing(Palette.danger)
        }
    }

    static func ink(_ tone: NodeWindowText.Tone) -> Color {
        switch tone {
        case .ok: Palette.ok
        case .idle: Palette.text2
        case .late: Palette.late
        case .lost: Palette.danger
        }
    }

    static func fill(_ tone: NodeWindowText.Tone) -> Color {
        switch tone {
        case .ok: Palette.ok.opacity(0.14)
        case .idle: Palette.bgRaised
        case .late: Palette.late.opacity(0.14)
        case .lost: Palette.danger.opacity(0.14)
        }
    }
}

/// Màn chọn chế độ lần đầu mở (mẫu `node-welcome`): "Dùng đầy đủ" hay "Làm máy con". Chọn một lần, Hệ thống nhớ.
struct AppModeChooser: View {
    let onChoose: (AppMode) -> Void
    @State private var selection: AppMode = .full

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 38).background(WindowDragArea())
            VStack(alignment: .leading, spacing: 10) {
                Text("Máy này dùng để làm gì?")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Palette.text)
                Text("Chọn một lần, Hệ thống nhớ cho các lần mở sau. Đổi lại được trong Cài đặt.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.text2)
                HStack(spacing: 12) {
                    choice(
                        .full, icon: "play.rectangle", title: String(localized: "Dùng đầy đủ"),
                        detail: String(localized: "Soạn bài, điều khiển buổi nhóm và chiếu ra các màn cắm vào máy này.")
                    )
                    choice(
                        .node, icon: "display.2", title: String(localized: "Làm máy con"),
                        detail:
                            String(
                                localized: """
                                    Chỉ chiếu lại hình từ máy chủ ra màn cắm vào máy này, như tivi ở sảnh. Không có \
                                    thư viện, \
                                    không soạn.
                                    """))
                }
                .padding(.top, 10)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text("Chế độ của máy này"))
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
            Hairline()
            HStack {
                Text("Làm máy con cần cùng bản Hệ thống với máy chủ và cùng mạng nội bộ")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                Spacer(minLength: 12)
                Button {
                    onChoose(selection)
                } label: {
                    Text("Tiếp tục")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 14)
        }
        .frame(width: 640)
        .background(Palette.bgWindow)
        .preferredColorScheme(.dark)
    }

    private func choice(_ mode: AppMode, icon: String, title: String, detail: String) -> some View {
        let selected = selection == mode
        return Button {
            selection = mode
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 22))
                    .foregroundStyle(selected ? Palette.accent : Palette.text2)
                Text(verbatim: title)
                    .font(Typography.blockTitle)
                    .foregroundStyle(Palette.text)
                Text(verbatim: detail)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                    .fill(selected ? Palette.accentSoft : Palette.bgRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                    .strokeBorder(selected ? Palette.accentLine : Palette.line)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// Cài đặt khi máy ở Chế độ máy con: một trang nhỏ (cửa sổ máy con giữ mọi điều khiển).
struct NodeModeSettingsView: View {
    var body: some View {
        SettingsPage {
            SettingsGroup {
                SettingsRow(
                    title: "Chế độ của máy này",
                    detail: String(
                        localized:
                            "Đang là máy con: chỉ chiếu lại hình từ máy chủ. Đổi chế độ, rời máy chủ ở cửa sổ máy con."),
                    showsDivider: false
                ) {
                    EmptyView()
                }
            }
        }
        .frame(width: 560, height: 200)
        .preferredColorScheme(.dark)
    }
}
