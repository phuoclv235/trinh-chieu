import ControlLink
import CoreModel
import SwiftUI

/// Chữ của phần Cần gạt MIDI và Đèn trên nút (TL.13), tách ra để test.
enum MIDISurfaceText {
    /// Cột trái của dòng cần: "CC 48 · APC" (tên bàn rút gọn 3 chữ đầu).
    static func control(_ trigger: MIDITrigger) -> String {
        let device = trigger.device.map { " · " + String($0.split(separator: " ").first?.prefix(3) ?? "") } ?? ""
        return "CC \(trigger.number)\(device)"
    }

    /// Tên đích và dòng phụ.
    static func target(_ target: MIDIFaderBinding.Target, devices: [ExternalDevice]) -> (String, String) {
        switch target {
        case .lightingGrandMaster:
            return (String(localized: "Cần tổng đèn"), String(localized: "Mảng Đèn của Hệ thống"))
        case .grandMA2Fader(let id, let executor):
            let name = devices.first { $0.id == id }?.name ?? "thiết bị đã gỡ"
            return ("grandMA2 · Executor \(executor.text)", name)
        }
    }

    /// Nhãn dưới thước: mức, và vị trí cần khi chưa bắt kịp.
    static func gauge(level: Double?, hand: Double?, caught: Bool) -> (String, String) {
        let levelText = level.map { UIText.s("Mức %@%%", "\(percent($0))") } ?? String(localized: "Mức —")
        guard let hand, !caught, let level else { return (levelText, String(localized: "Cần đang giữ")) }
        return (levelText, UIText.s("Cần %@%% · kéo qua %@%%", "\(percent(hand))", "\(percent(level))"))
    }

    static func percent(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 100).rounded()) }

    static let pickupNote =
        String(
            localized:
                "Cần chỉ điều khiển khi đã kéo qua mức đang có, để vừa chạm cần thì đèn không nháy. Một CC chỉ làm một việc: CC "
        )
        + String(localized: "đã gán cho cần thì không gán làm nút được nữa.")
}

/// Cài đặt › Thiết bị, danh sách Cần gạt MIDI (TL.13 PR 3, mẫu `design/grandma2-midi.html` trạng thái `faders`,
/// `fader-listen`, `fader-catch`, Phuoc duyệt 2026-12-23). Đặt trong `SettingsGroup` của ``DevicesSettingsTab``.
struct MIDIFaderList: View {
    @Environment(AppEnvironment.self) private var environment

    private var surface: MIDISurfaceService { environment.controlLink.surface }
    private var faders: [MIDIFaderBinding] { environment.settings.value.midiFaders }
    private var ma2Devices: [ExternalDevice] {
        environment.settings.value.externalDevices.filter {
            if case .grandMA2 = $0.link { true } else { false }
        }
    }

    var body: some View {
        VStack(spacing: 0) { faderList }
    }

    // MARK: - Cần gạt

    @ViewBuilder private var faderList: some View {
        if faders.isEmpty, surface.capture == nil {
            EmptyStateView(
                systemImage: "slider.vertical.3", title: "Chưa gán cần nào",
                message: "Bấm Gán cần rồi kéo một cần trên bàn MIDI."
            )
            .frame(maxWidth: .infinity)
        }
        // Mức cần tổng đổi từ ô Đèn hay phím không báo qua Observation: vẽ lại 4 lần mỗi giây như dòng bàn MIDI.
        if !faders.isEmpty {
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                VStack(spacing: 0) {
                    ForEach(faders) { binding in
                        faderRow(binding)
                    }
                }
            }
        }
        if let capture = surface.capture {
            listeningRow(capture)
        }
        if let note = surface.captureNote {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late)
                Text(verbatim: note).font(Typography.caption).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Hairline() }
        }
        HStack(spacing: 8) {
            Text(verbatim: footerText).font(Typography.caption).foregroundStyle(Palette.text3)
            Spacer()
            Button {
                surface.beginCapture(.lightingGrandMaster)
            } label: {
                Label("Gán cần", systemImage: "plus")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            .disabled(faders.count >= MIDIFaderBinding.maxFaders || surface.capture != nil)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var footerText: String {
        let devices = environment.controlLink.connectedMIDI
        let board = devices.first.map { UIText.s("Bàn: %@ · ", "\($0)") } ?? ""
        return UIText.s("%@tối đa %@ cần", "\(board)", "\(MIDIFaderBinding.maxFaders)")
    }

    private func faderRow(_ binding: MIDIFaderBinding) -> some View {
        let (title, detail) = MIDISurfaceText.target(
            binding.target, devices: environment.settings.value.externalDevices)
        let level: Double? =
            switch binding.target {
            case .lightingGrandMaster: environment.lighting.grandMasterLevel
            case .grandMA2Fader: surface.ma2Levels[binding.id]
            }
        let hand = surface.hands[binding.id]
        let caught = surface.caught.contains(binding.id) || hand == nil
        return HStack(spacing: 12) {
            Text(verbatim: MIDISurfaceText.control(binding.trigger))
                .font(Typography.numberSmall).foregroundStyle(Palette.text2)
                .frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                    .lineLimit(1)
                Text(verbatim: detail).font(Typography.caption).foregroundStyle(Palette.text2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            FaderGauge(level: level, hand: hand, caught: caught)
                .frame(width: 200)
            IconButton(systemImage: "trash", label: "Gỡ cần", small: true) {
                surface.remove(binding.id)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func listeningRow(_ capture: MIDISurfaceService.Capture) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: "—").font(Typography.numberSmall).foregroundStyle(Palette.text3)
                .frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text("Cần mới").font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                HStack(spacing: 4) {
                    Text("Đích:").font(Typography.caption).foregroundStyle(Palette.text2)
                    Picker(
                        selection: Binding(
                            get: { capture.target },
                            set: { surface.setCaptureTarget($0) })
                    ) {
                        Text("Cần tổng đèn").tag(MIDIFaderBinding.Target.lightingGrandMaster)
                        ForEach(ma2Devices) { device in
                            ForEach(1...10, id: \.self) { number in
                                let executor = GrandMA2Command.Executor(page: 1, number: number)
                                Text(verbatim: "grandMA2 · Executor \(executor.text) (\(device.name))")
                                    .tag(MIDIFaderBinding.Target.grandMA2Fader(device: device.id, executor: executor))
                            }
                        }
                    } label: {
                        Text("Đích")
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Lamp(style: .steady(Palette.accent))
                Text("Kéo một cần trên bàn (10 giây)").font(Typography.caption)
                    .foregroundStyle(Palette.accent)
            }
            Button("Thôi") { surface.cancelCapture() }
                .buttonStyle(ControlButtonStyle(small: true))
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(minHeight: 52)
        .background(Palette.accentSoft)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Thước một cần (điểm nhấn của mẫu): phần tô là mức đang có, vạch trắng là vị trí cần trên bàn.
private struct FaderGauge: View {
    let level: Double?
    let hand: Double?
    let caught: Bool

    var body: some View {
        let (left, right) = MIDISurfaceText.gauge(level: level, hand: hand, caught: caught)
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.bgRaised)
                    Capsule().fill(Palette.accent)
                        .frame(width: proxy.size.width * CGFloat(min(max(level ?? 0, 0), 1)))
                    if let hand {
                        Rectangle().fill(Palette.text)
                            .frame(width: 2, height: 12)
                            .offset(x: max(proxy.size.width * CGFloat(min(max(hand, 0), 1)) - 1, 0))
                    }
                }
            }
            .frame(height: 6)
            HStack(spacing: 8) {
                Text(verbatim: left)
                Spacer(minLength: 0)
                Text(verbatim: right).foregroundStyle(caught ? Palette.text3 : Palette.late)
            }
            .font(Typography.numberSmall)
            .foregroundStyle(Palette.text3)
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(left), \(right)"))
    }
}

/// Phần Đèn trên nút (mẫu trạng thái `faders`): công tắc, loại bàn, xem thử lưới nút 8x8. Đặt trong `SettingsGroup`.
struct PadFeedbackRows: View {
    @Environment(AppEnvironment.self) private var environment

    private var settings: MIDIPadFeedbackSettings { environment.settings.value.midiPadFeedback }

    var body: some View {
        VStack(spacing: 0) { rows }
    }

    @ViewBuilder private var rows: some View {
        SettingsRow(
            title: "Cho nút sáng theo Cảnh đèn",
            detail: String(
                localized: "Nút gán cho “Cảnh đèn N” sáng xanh khi cảnh đang chạy, trắng khi có mà chưa chạy")
        ) {
            Toggle(isOn: Binding(get: { settings.isEnabled }, set: { value in update { $0.isEnabled = value } })) {
                Text("Cho nút sáng theo Cảnh đèn")
            }
            .labelsHidden()
            .toggleStyle(.switch)
        }
        SettingsRow(title: "Bàn", detail: String(localized: "Bảng màu theo loại bàn"), showsDivider: settings.isEnabled)
        {
            Picker(selection: Binding(get: { settings.profile }, set: { value in update { $0.profile = value } })) {
                Text(verbatim: "Akai APC mini mk2").tag(MIDIPadProfile.apcMiniMK2)
                Text("Bàn khác (nốt bật tắt)").tag(MIDIPadProfile.generic)
            } label: {
                Text("Loại bàn")
            }
            .labelsHidden()
            .frame(width: SettingsMetrics.controlWidth)
        }
        .opacity(settings.isEnabled ? 1 : 0.5)
        if settings.isEnabled {
            preview
        }
    }

    private var preview: some View {
        let snapshot = environment.lighting.padSnapshot
        let pads = MIDIPadFeedbackPlanner.pads(of: environment.settings.value.effectiveKeyBindings, device: nil)
        var states: [Int: MIDIPadState] = [:]
        var runningNames: [String] = []
        for (pad, action) in pads where pad.note < 64 {
            guard case .lightScene(let index) = action else { continue }
            let state = MIDIPadState.lightScene(
                index: index, sceneIDs: snapshot?.order ?? [], lit: snapshot?.lit ?? [], enabled: snapshot != nil)
            states[Int(pad.note)] = state
            let scenes = environment.lighting.menuScenes
            if state == .active, scenes.indices.contains(index) {
                let name = scenes[index].name
                runningNames.append(UIText.s("Cảnh đèn %@ · %@", "\(index + 1)", "\(name)"))
            }
        }
        return HStack(alignment: .top, spacing: 16) {
            // APC mini mk2: nốt 0 ở góc dưới trái, mỗi hàng 8 nút.
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                ForEach((0..<8).reversed(), id: \.self) { row in
                    GridRow {
                        ForEach(0..<8, id: \.self) { column in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(color(states[row * 8 + column]))
                                .frame(width: 18, height: 18)
                        }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgStage))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                legend(
                    color(.active),
                    runningNames.isEmpty
                        ? String(localized: "Chưa có cảnh nào đang chạy")
                        : runningNames.joined(separator: ", ")
                            + String(localized: " đang chạy"))
                legend(color(.available), String(localized: "Cảnh đèn có, chưa chạy"))
                legend(color(.off), String(localized: "Nút chưa gán, hay mảng Đèn đang tắt"))
                Text("Xem thử ở đây giống hệt đèn trên bàn. Rút bàn ra cắm lại thì Hệ thống gửi lại đủ màu.")
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 18, height: 18)
            Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text2)
        }
    }

    private func color(_ state: MIDIPadState?) -> Color {
        switch state {
        case .active: Palette.ok
        case .available: Palette.text3
        case .off, nil: Palette.bgRaised
        }
    }

    private func update(_ change: (inout MIDIPadFeedbackSettings) -> Void) {
        var value = settings
        change(&value)
        environment.settings.value.midiPadFeedback = value
    }
}
