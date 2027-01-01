import ControlWeb
import CoreModel
import NodeSync
import SwiftUI

/// Thanh mức hai kênh (mẫu `settings-audio`, `node-window-audio`): xanh khi có tiếng, vàng chanh khi sát trần, rỗng khi
/// không thu. Chỉ đọc số nguyên tử của ``NodeAudioLevelMeter`` 12 lần mỗi giây khi đang hiện.
struct NodeAudioLevelBars: View {
    /// `nil` là không có gì đang chạy.
    let meter: NodeAudioLevelMeter?
    var width: CGFloat = 96

    var body: some View {
        Group {
            if let meter {
                TimelineView(DiagnosticSwitches.periodic(by: 1.0 / 12)) { _ in
                    bars(meter.read())
                }
            } else {
                bars(.silent)
            }
        }
        .frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: NodeHostText.programAudioMeterLabel))
    }

    private func bars(_ levels: NodeAudioLevelMeter.Levels) -> some View {
        VStack(spacing: 2) {
            bar(levels.left)
            bar(levels.right)
        }
    }

    private func bar(_ level: Float) -> some View {
        let look = NodeAudioLevelMeter.bar(level)
        return ZStack(alignment: .leading) {
            Capsule().fill(Palette.bgPressed)
            Capsule().fill(look.isHot ? Palette.late : Palette.ok).frame(width: width * CGFloat(look.fraction))
        }
        .frame(width: width, height: 3)
    }
}

/// Một mục của ô "Lấy tiếng từ".
private enum NodeProgramAudioChoice: Hashable {
    /// Dùng chung thiết bị và cặp kênh với "Tiếng gửi lên Zoom".
    case likeZoom
    case source(uid: String, pair: ChannelPair)
}

/// Nhóm "Tiếng chương trình" ở Cài đặt › Máy con (TM.15 PR 3; mẫu `settings-audio`, `settings-audio-off`,
/// `settings-audio-nodevice`): công tắc gửi, thiết bị và cặp kênh lấy tiếng, thanh mức, lời nhắc tiếng vọng.
struct NodeProgramAudioSection: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var inputs: [AudioInputDevice]?
    /// Tên các thiết bị đã thấy từ lúc mở trang, để gọi đúng tên khi vừa rút.
    @State private var seenNames: [String: String] = [:]

    private var bridge: NodeBridge { environment.nodes }
    private var settings: NodeHostSettings { environment.settings.value.nodeHost }

    var body: some View {
        SectionHeader(title: "Tiếng chương trình", systemImage: "speaker.wave.2") {
            Text(verbatim: NodeHostText.programAudioMeta)
        }
        SettingsGroup {
            switchRow
            sourceRow
            echoNote
        }
        .disabled(!settings.enabled)
        .opacity(settings.enabled ? 1 : 0.5)
        .task { await watchInputs() }
    }

    // MARK: - Công tắc

    private var switchRow: some View {
        SettingsRow(title: "Gửi tiếng chương trình", detail: NodeHostText.programAudioHint) {
            statusLabel
            if let keys = environment.keyLabel(.toggleProgramAudio) {
                KeyCap(keys: keys)
            }
            Toggle(
                isOn: Binding(
                    get: { settings.programAudioOn },
                    set: { bridge.setProgramAudioOn($0, environment: environment) })
            ) {
                Text(verbatim: NodeHostText.programAudioField)
            }
            .labelsHidden()
            .toggleStyle(.switch)
        }
    }

    private var statusLabel: some View {
        let status = settings.programAudioOn && bridge.isRunning ? bridge.programAudioShown : .off
        let look = Self.look(status)
        return HStack(spacing: 6) {
            Lamp(style: look.lamp)
            Text(verbatim: NodeHostText.programAudioSwitchText(status))
                .font(Typography.caption)
                .foregroundStyle(look.tint)
        }
        .fixedSize()
    }

    static func look(_ status: NodeProgramAudioHostStatus) -> (lamp: Lamp.Style, tint: Color) {
        switch status {
        case .off: (.off, Palette.text2)
        case .waiting, .starting: (.idle, Palette.text2)
        case .noDevice: (.steady(Palette.danger), Palette.danger)
        case .noSignal: (.steady(Palette.late), Palette.late)
        case .sending: (.steady(Palette.ok), Palette.text2)
        }
    }

    // MARK: - Lấy tiếng từ

    private var zoomRoute: (deviceUID: String?, firstChannel: Int) { environment.zoomSend.audioCapture.route }

    private var usedDevice: String? { settings.programAudioDeviceUID ?? zoomRoute.deviceUID }

    private func isPlugged(_ uid: String) -> Bool {
        inputs?.contains { $0.uniqueID == uid } ?? true
    }

    private var sourceNote: (text: String, tint: Color) {
        guard let uid = usedDevice else {
            return (NodeHostText.programAudioUnset, Palette.text3)
        }
        guard isPlugged(uid) else {
            return (NodeHostText.programAudioMissing(device: seenNames[uid]), Palette.danger)
        }
        return (NodeHostText.programAudioSourceHint, Palette.text3)
    }

    private var sourceRow: some View {
        let note = sourceNote
        return SettingsRow(title: "Lấy tiếng từ", detail: note.text, detailColor: note.tint) {
            NodeAudioLevelBars(meter: settings.programAudioOn ? bridge.programAudioMeter : nil)
            sourcePicker
        }
    }

    private var choice: Binding<NodeProgramAudioChoice> {
        Binding(
            get: { currentChoice },
            set: { next in
                switch next {
                case .likeZoom:
                    bridge.setProgramAudioSource(uid: nil, pair: nil, environment: environment)
                case .source(let uid, let pair):
                    bridge.setProgramAudioSource(uid: uid, pair: pair, environment: environment)
                }
            })
    }

    private var currentChoice: NodeProgramAudioChoice {
        let saved = settings
        guard saved.programAudioDeviceUID != nil || saved.programAudioPair != nil else { return .likeZoom }
        guard let uid = usedDevice else { return .likeZoom }
        return .source(uid: uid, pair: saved.programAudioPair ?? ChannelPair(first: zoomRoute.firstChannel))
    }

    private var sourcePicker: some View {
        let devices = inputs ?? []
        let current = currentChoice
        return Picker(selection: choice) {
            Text(verbatim: zoomTitle).tag(NodeProgramAudioChoice.likeZoom)
            if case .source(let uid, let pair) = current, !Self.offers(devices, uid: uid, pair: pair) {
                Text(verbatim: missingTitle(uid: uid, pair: pair)).tag(current)
            }
            ForEach(devices) { device in
                Section {
                    ForEach(Self.pairs(of: device), id: \.first) { pair in
                        Text(
                            verbatim: NodeHostText.programAudioSourceOption(
                                device: device.name, pair: pair, likeZoom: false)
                        )
                        .tag(NodeProgramAudioChoice.source(uid: device.uniqueID, pair: pair))
                    }
                }
            }
        } label: {
            Text(verbatim: NodeHostText.programAudioSourceLabel)
        }
        .labelsHidden()
        .frame(width: 232)
        .accessibilityLabel(Text(verbatim: NodeHostText.programAudioSourceLabel))
    }

    private static func pairs(of device: AudioInputDevice) -> [ChannelPair] {
        let all = ChannelPair.all(channelCount: device.channelCount)
        return all.isEmpty ? [.firstTwo] : all
    }

    private static func offers(_ devices: [AudioInputDevice], uid: String, pair: ChannelPair) -> Bool {
        devices.contains { $0.uniqueID == uid && pairs(of: $0).contains(pair) }
    }

    private var zoomTitle: String {
        let route = zoomRoute
        guard let uid = route.deviceUID else { return String(localized: "Như “Tiếng gửi lên Zoom”") }
        let title = NodeHostText.programAudioSourceOption(
            device: name(of: uid), pair: ChannelPair(first: route.firstChannel), likeZoom: true)
        return title
    }

    private func missingTitle(uid: String, pair: ChannelPair) -> String {
        let title = NodeHostText.programAudioSourceOption(device: name(of: uid), pair: pair, likeZoom: false)
        return isPlugged(uid) ? title : title + String(localized: " (đang không cắm)")
    }

    private func name(of uid: String) -> String {
        inputs?.first { $0.uniqueID == uid }?.name ?? seenNames[uid] ?? String(localized: "Bàn trộn")
    }

    /// Danh sách thiết bị đọc ngoài luồng chính, mỗi 3 giây khi trang đang mở (cắm, rút là thấy).
    private func watchInputs() async {
        while !Task.isCancelled {
            let list = await Task.detached(priority: .utility) { AudioDevices.inputs() }.value
            if list != inputs {
                inputs = list
                for device in list { seenNames[device.uniqueID] = device.name }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    // MARK: - Tiếng vọng

    private var echoNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 11)).foregroundStyle(Palette.late)
                .accessibilityHidden(true)
            echoText
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var echoText: Text {
        var text = Text(verbatim: "")
        for (index, part) in NodeHostText.programAudioEchoParts.enumerated() {
            let piece = Text(verbatim: part)
            text = text + (index % 2 == 1 ? piece.bold() : piece)
        }
        return text
    }
}

/// Dòng "Cho nối từ xa qua VPN" (TM.14 PR 3, mẫu `settings-remote`): ô dải địa chỉ, để trống là tắt. Dải sai thì giữ giá
/// trị đang dùng và nói vì sao; bỏ dải khi còn máy con đường xa đang nối thì hỏi trước.
struct NodeRemoteAccessRow: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var text: String?
    @State private var problem: String?
    @State private var pending: RemoteAccess?
    @FocusState private var focused: Bool

    private var saved: RemoteAccess { environment.settings.value.nodeHost.remoteAccess }

    var body: some View {
        SettingsRow(title: "Cho nối từ xa qua VPN", detail: NodeHostText.remoteAccessHint, showsDivider: false) {
            VStack(alignment: .trailing, spacing: 4) {
                field
                if let problem {
                    Text(verbatim: problem)
                        .font(Typography.small)
                        .foregroundStyle(Palette.danger)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 148, alignment: .trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .alert(
            Text(verbatim: NodeHostText.remoteCutTitle(count: farOnline)),
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            presenting: pending
        ) { next in
            Button(role: .cancel) {
                pending = nil
                text = nil
            } label: {
                Text("Huỷ")
            }
            Button(role: .destructive) {
                pending = nil
                apply(next)
            } label: {
                Text(verbatim: NodeHostText.remoteCutButton)
            }
        } message: { _ in
            Text(verbatim: NodeHostText.remoteCutBody)
        }
    }

    private var field: some View {
        TextField(
            "", text: Binding(get: { text ?? saved.fieldText }, set: { edit($0) }),
            prompt: Text(verbatim: "10.8.0.0/24")
        )
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .font(.system(size: 12, design: .monospaced))
        .frame(width: 148)
        .autocorrectionDisabled()
        .focused($focused)
        .onSubmit(commit)
        .onChange(of: focused) { _, isFocused in
            if !isFocused { commit() }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(problem == nil ? Color.clear : Palette.danger, lineWidth: 1)
        )
        .help(Text("Nhiều dải thì cách nhau dấu phẩy"))
        .accessibilityLabel(Text(verbatim: NodeHostText.remoteAccessLabel))
    }

    /// Máy con đường xa đang nối.
    private var farOnline: Int {
        environment.nodes.rows.filter { $0.isFar && $0.lamp != .lost }.count
    }

    private func edit(_ value: String) {
        guard value != text ?? saved.fieldText else { return }
        text = value
        problem = nil
    }

    private func commit() {
        guard let typed = text, pending == nil else { return }
        switch RemoteAccess.parse(typed) {
        case .failure(let error):
            problem = error.message
        case .success(let ranges):
            problem = nil
            let next = RemoteAccess(field: ranges)
            if saved.losesRange(changingTo: next), farOnline > 0 {
                pending = next
            } else {
                apply(next)
            }
        }
    }

    private func apply(_ next: RemoteAccess) {
        text = nil
        guard next.enabled != saved.enabled || next.ranges != saved.ranges else { return }
        environment.nodes.setRemoteAccess(next, environment: environment)
    }
}

/// Dòng "Độ trễ phát" của một máy con đường xa (TM.16 PR 3): thanh kéo 0,5 đến 3 giây, "Tự chỉnh", ghi chú.
struct NodePlayoutControl: View {
    let name: String
    let playout: NodeRow.Playout
    let onChange: (NodePlayoutSetting) -> Void
    /// Mức đang kéo (mili giây), chỉ áp khi thả tay: mỗi lần đổi là máy con trượt hay nhảy mốc phát.
    @State private var dragging: Double?

    private static let range =
        Double(NodePlayoutAdvisor.range.lowerBound)...Double(NodePlayoutAdvisor.range.upperBound)

    private var shown: Int {
        let step = Double(NodePlayoutAdvisor.step)
        return Int(((dragging ?? Double(playout.delayMs)) / step).rounded() * step)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Slider(
                value: Binding(get: { dragging ?? Double(playout.delayMs) }, set: { dragging = $0 }),
                in: Self.range,
                onEditingChanged: { isEditing in
                    if !isEditing { commit() }
                }
            )
            .tint(Palette.accent)
            .controlSize(.small)
            .frame(width: 148)
            .accessibilityLabel(Text(verbatim: UIText.s("Độ trễ phát của %@, giây", "\(name)")))
            .accessibilityValue(Text(verbatim: NodeHostText.seconds(shown)))
            Text(verbatim: NodeHostText.seconds(shown))
                .font(Typography.numberSmall.weight(.semibold))
                .foregroundStyle(Palette.text)
                .fixedSize()
            autoButton
            Text(verbatim: playout.note)
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var autoButton: some View {
        Button {
            onChange(NodePlayoutSetting(mode: playout.isAuto ? .manual : .auto, delayMs: playout.delayMs))
        } label: {
            Text(verbatim: NodeHostText.playoutAuto)
                .font(Typography.control)
                .foregroundStyle(playout.isAuto ? Palette.text : Palette.text2)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: Metrics.controlHeightSmall)
                .background(playout.isAuto ? Palette.bgPressed : Palette.bgRaised)
                .overlay(alignment: .bottom) {
                    if playout.isAuto {
                        Rectangle().fill(Palette.accent).frame(height: 2)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .fixedSize()
        .help(Text(verbatim: NodeHostText.playoutAutoHelp))
        .accessibilityAddTraits(playout.isAuto ? .isSelected : [])
    }

    private func commit() {
        guard dragging != nil else { return }
        let next = shown
        dragging = nil
        guard next != playout.delayMs || playout.isAuto else { return }
        onChange(NodePlayoutSetting(mode: .manual, delayMs: next))
    }
}

/// Nhãn "Đường xa" cạnh tên máy con (mẫu `settings-remote`).
struct NodeFarLabel: View {
    var body: some View {
        Text(verbatim: NodeHostText.farLabel)
            .font(Typography.small)
            .foregroundStyle(Palette.text2)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
            .help(Text(verbatim: NodeHostText.farHelp))
    }
}

/// Dòng "Hình gửi đi" của một máy con đường xa (TM.17, mẫu `settings-remote-watch`): Tự động hay một trần tốc độ, kèm bậc
/// đang chạy của từng nguồn.
struct NodePictureRateControl: View {
    let name: String
    let picture: NodeRow.Picture
    let onChange: (NodeFarRateSetting) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Picker(selection: Binding(get: { picture.setting }, set: { onChange($0) })) {
                ForEach(NodeFarRateSetting.allCases, id: \.self) { setting in
                    Text(verbatim: NodeHostText.pictureOption(setting)).tag(setting)
                }
            } label: {
                Text(verbatim: NodeHostText.pictureLabel(name))
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 176)
            .accessibilityLabel(Text(verbatim: NodeHostText.pictureLabel(name)))
            Text(verbatim: picture.note)
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
