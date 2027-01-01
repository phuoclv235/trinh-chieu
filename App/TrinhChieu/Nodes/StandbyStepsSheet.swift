import CoreModel
import LibraryStore
import NodeSync
import SwiftUI

/// Hộp "Lệnh thiết bị khi nhận quyền" (TM.11, mẫu `design/nodes.html` các trạng thái `standby-steps-a…`): chuỗi lệnh máy dự
/// phòng gửi khi nhận điều khiển, có thứ tự, khoảng chờ, gửi thử. Sửa trên bản nháp, chỉ ghi khi bấm "Lưu lệnh". Câu chữ ở
/// ``StandbyText``; gửi thử đi từ máy này qua `DeviceCommandDispatcher.test` (hạn 2 giây mỗi lệnh, ngoài luồng chính).
struct StandbyStepsSheet: View {
    let standbyName: String
    let saved: [StandbyDeviceStep]
    let onClose: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue

    private struct Draft: Identifiable {
        let id = UUID()
        var step: StandbyDeviceStep
        var result: StandbyText.StepResult?
        var isSending = false
    }

    private static let dragPrefix = LibraryDrag.prefix + "standby-step:"
    /// Quá số này thì danh sách cuộn, để nút ở chân hộp luôn thấy.
    private static let visibleRows = 5

    @State private var drafts: [Draft]
    @State private var used: [StandbyDeviceStep] = []
    @State private var showsMenu = false
    @State private var composesNext = false
    @State private var composes = false
    @State private var asksTestAll = false
    @State private var sequence: Task<Void, Never>?

    init(standbyName: String, saved: [StandbyDeviceStep], onClose: @escaping () -> Void) {
        self.standbyName = standbyName
        self.saved = saved
        self.onClose = onClose
        _drafts = State(initialValue: saved.map { Draft(step: $0) })
    }

    private var devices: [ExternalDevice] { environment.settings.value.externalDevices }
    private var steps: [StandbyDeviceStep] { drafts.map(\.step) }
    private var isSending: Bool { sequence != nil || drafts.contains { $0.isSending } }

    private func device(_ id: UUID) -> ExternalDevice? {
        devices.first { $0.id == id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: StandbyText.deviceCommandTitle)
                .font(Typography.blockTitle).foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            Text(spans: StandbyText.stepsIntro(standbyName: standbyName), strong: Palette.text)
                .font(Typography.body).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            if drafts.isEmpty {
                empty
            } else {
                list
                bar
            }
            notes
            actions
        }
        .padding(20)
        .frame(width: 680)
        .background(Palette.bgOverlay)
        .task { await loadUsed() }
        .onDisappear { sequence?.cancel() }
        .sheet(isPresented: $composes) {
            DeviceCommandSheet(onAdd: addComposed) { composes = false }
        }
        .alert(Text(verbatim: StandbyText.confirmTestAll(drafts.count).title), isPresented: $asksTestAll) {
            Button {
                testAll()
            } label: {
                Text(verbatim: StandbyText.stepsTestAll)
            }
            // Lỡ bấm ⏎ không gửi lệnh thật.
            Button(role: .cancel) {
                asksTestAll = false
            } label: {
                Text(verbatim: StandbyText.stepsCancel)
            }
            .keyboardShortcut(.defaultAction)
        } message: {
            Text(verbatim: StandbyText.confirmTestAll(drafts.count).detail)
        }
    }

    // MARK: - Danh sách

    private var empty: some View {
        let line = StandbyText.stepsEmpty(standbyName: standbyName)
        return VStack(spacing: 8) {
            Text(verbatim: line.title).font(Typography.bodyStrong).foregroundStyle(Palette.text)
            Text(verbatim: line.detail)
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 340)
            addButton(isPrimary: true).padding(.top, 4)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                .strokeBorder(Palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }

    @ViewBuilder private var list: some View {
        Group {
            if drafts.count > Self.visibleRows {
                ScrollView { rows }.frame(height: 300)
            } else {
                rows
            }
        }
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: StandbyText.stepsListLabel))
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(drafts.enumerated()), id: \.element.id) { index, draft in
                VStack(spacing: 0) {
                    if index > 0 { Hairline() }
                    row(draft, index: index)
                    if let result = draft.result {
                        Hairline()
                        message(result, draft: draft)
                    }
                }
                .contentShape(Rectangle())
                .dropDestination(for: String.self) { values, _ in
                    drop(values.first, at: index)
                }
            }
        }
    }

    private func row(_ draft: Draft, index: Int) -> some View {
        let target = device(draft.step.device)
        return HStack(spacing: 8) {
            grip(draft, number: index + 1)
            Text(verbatim: "\(index + 1)")
                .font(Typography.small).monospacedDigit().foregroundStyle(Palette.text2)
                .frame(minWidth: 18, minHeight: 18)
                .background(Circle().fill(Palette.bgRaised))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: StandbyText.stepTitle(draft.step.command, device: target?.name))
                    .font(Typography.body).fontWeight(.medium)
                    .foregroundStyle(target == nil ? Palette.late : Palette.text)
                    .lineLimit(1).truncationMode(.tail)
                HStack(spacing: 6) {
                    Text(verbatim: StandbyText.stepKind(draft.step.command))
                        .font(Typography.small).foregroundStyle(Palette.text2)
                        .padding(.horizontal, 5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
                        .fixedSize()
                    let detail = StandbyText.stepDetail(draft.step.command, link: target?.link)
                    Text(verbatim: detail)
                        .font(Typography.numberSmall).foregroundStyle(Palette.text3)
                        .lineLimit(1).truncationMode(.tail)
                        .help(Text(verbatim: detail))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            delayPicker(draft, number: index + 1)
            Button {
                Task { @MainActor in await test(draft.id) }
            } label: {
                Text(verbatim: draft.isSending ? StandbyText.stepsSending : StandbyText.stepsTest)
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(isSending)
            StandbyStepRemoveButton { drafts.removeAll { $0.id == draft.id } }
                .disabled(isSending)
        }
        .padding(.leading, 4).padding(.trailing, 8).padding(.vertical, 6)
        .frame(minHeight: 48)
    }

    private func grip(_ draft: Draft, number: Int) -> some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 11))
            .foregroundStyle(Palette.text3)
            .frame(width: 20, height: 28)
            .contentShape(Rectangle())
            .draggable(Self.dragPrefix + draft.id.uuidString)
            .focusable()
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                guard press.modifiers.contains(.option) else { return .ignored }
                move(draft.id, by: press.key == .upArrow ? -1 : 1)
                return .handled
            }
            .help(Text(verbatim: StandbyText.stepsDrag))
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: StandbyText.stepsDragLabel(number)))
            .accessibilityAction(named: Text(verbatim: StandbyText.stepsMoveUp)) { move(draft.id, by: -1) }
            .accessibilityAction(named: Text(verbatim: StandbyText.stepsMoveDown)) { move(draft.id, by: 1) }
    }

    private func delayPicker(_ draft: Draft, number: Int) -> some View {
        Picker(
            selection: Binding<Int>(
                get: { draft.step.delaySeconds },
                set: { seconds in update(draft.id) { $0.step.delaySeconds = seconds } })
        ) {
            ForEach(StandbyDeviceStep.delayChoices, id: \.self) { seconds in
                Text(verbatim: StandbyText.stepDelay(seconds)).tag(seconds)
            }
        } label: {
            Text(verbatim: StandbyText.stepsDelayLabel(number))
        }
        .labelsHidden()
        .frame(width: 116)
        .disabled(isSending)
    }

    private func message(_ result: StandbyText.StepResult, draft: Draft) -> some View {
        let line = StandbyText.stepMessage(
            result, command: draft.step.command, device: device(draft.step.device), timeZone: .current)
        let text = Text(
            spans: line.lead.isEmpty
                ? [StandbyText.Span(line.text)]
                : [StandbyText.Span(line.lead, isStrong: true), StandbyText.Span(" " + line.text)],
            strong: Palette.danger)
        return HStack(spacing: 8) {
            Image(systemName: line.isSent ? "checkmark" : "exclamationmark.triangle")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(line.isSent ? Palette.ok : Palette.danger)
                .accessibilityHidden(true)
            text
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !line.isSent {
                Button {
                    Task { @MainActor in await test(draft.id) }
                } label: {
                    Text(verbatim: StandbyText.stepsRetry)
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(isSending)
            }
        }
        .padding(.leading, 50).padding(.trailing, 8).padding(.vertical, 7)
    }

    private var bar: some View {
        HStack(spacing: 8) {
            addButton(isPrimary: false)
            Spacer(minLength: 8)
            Button {
                asksTestAll = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play").font(.system(size: 10)).accessibilityHidden(true)
                    Text(verbatim: sequence == nil ? StandbyText.stepsTestAll : StandbyText.stepsSending)
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(isSending)
            .help(Text(verbatim: StandbyText.stepsTestAllTip(drafts.count)))
        }
    }

    // MARK: - Thêm lệnh

    private func addButton(isPrimary: Bool) -> some View {
        Button {
            showsMenu = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 11, weight: .medium)).accessibilityHidden(true)
                Text(verbatim: StandbyText.stepsAdd)
            }
        }
        .buttonStyle(ControlButtonStyle(kind: isPrimary ? .primary : .standard, small: !isPrimary))
        .disabled(isSending)
        .popover(isPresented: $showsMenu, arrowEdge: .bottom) {
            StandbyStepMenu(
                groups: StandbyStepGroup.groups(devices: devices, used: used, steps: steps),
                canCompose: !devices.isEmpty,
                pick: { device, command in
                    showsMenu = false
                    drafts.append(Draft(step: StandbyDeviceStep(device: device, command: command)))
                },
                compose: {
                    composesNext = true
                    showsMenu = false
                },
                addDevice: {
                    showsMenu = false
                    openDevices()
                }
            )
            // Bảng nổi đóng hẳn rồi mới mở hộp soạn lệnh.
            .onDisappear {
                guard composesNext else { return }
                composesNext = false
                composes = true
            }
        }
    }

    private func addComposed(_ action: SlideAction) {
        guard case .sendDeviceCommand(let device, let command) = action else { return }
        drafts.append(Draft(step: StandbyDeviceStep(device: device, command: command)))
    }

    /// Rời hộp sang Cài đặt › Thiết bị: cất các lệnh đang có để không mất.
    private func openDevices() {
        environment.nodes.standby.setDeviceSteps(steps, environment: environment)
        settingsTab = SettingsTab.devices.rawValue
        onClose()
    }

    /// Lệnh đã dùng trong thư viện, duyệt ngoài luồng chính.
    private func loadUsed() async {
        guard let library = environment.library else { return }
        let presentations = Array(library.presentations.values)
        let plans = Array(library.plans.values)
        let templates = Array(library.planTemplates.values)
        let macros = Array(library.macros.values)
        used = await Task.detached(priority: .userInitiated) {
            StandbyStepGroup.commands(
                presentations: presentations, plans: plans, templates: templates, macros: macros)
        }.value
    }

    // MARK: - Ghi chú và nút

    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            note("display.2", StandbyText.stepsSourceNote(standbyName: standbyName))
            if !drafts.isEmpty {
                note("exclamationmark.triangle", StandbyText.stepsTestNote, tint: Palette.late)
            }
            note("checkmark", StandbyText.stepsFailureNote)
        }
    }

    private func note(_ icon: String, _ spans: [StandbyText.Span], tint: Color = Palette.text3) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(tint)
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(spans: spans, strong: Palette.text2)
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Chưa có lệnh nào và chưa đổi gì thì chỉ có "Đóng"; vừa gỡ hết thì vẫn phải lưu được.
    private var actions: some View {
        let isUntouchedEmpty = drafts.isEmpty && saved.isEmpty
        return HStack(spacing: 8) {
            Spacer()
            Button(action: onClose) {
                Text(verbatim: isUntouchedEmpty ? StandbyText.stepsClose : StandbyText.stepsCancel)
            }
            .buttonStyle(ControlButtonStyle())
            .keyboardShortcut(.cancelAction)
            if !isUntouchedEmpty {
                Button {
                    environment.nodes.standby.setDeviceSteps(steps, environment: environment)
                    onClose()
                } label: {
                    HStack(spacing: 8) {
                        Text(verbatim: StandbyText.stepsSave)
                        Text(verbatim: "⏎").font(Typography.numberSmall).opacity(0.7).accessibilityHidden(true)
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.top, 8)
    }

    // MARK: - Sửa bản nháp

    private func update(_ id: UUID, _ change: (inout Draft) -> Void) {
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { return }
        change(&drafts[index])
    }

    private func move(_ id: UUID, by offset: Int) {
        guard let from = drafts.firstIndex(where: { $0.id == id }) else { return }
        place(id, at: from + offset)
    }

    private func place(_ id: UUID, at index: Int) {
        guard !isSending, drafts.indices.contains(index), let from = drafts.firstIndex(where: { $0.id == id }),
            from != index
        else { return }
        let draft = drafts.remove(at: from)
        drafts.insert(draft, at: index)
    }

    private func drop(_ value: String?, at index: Int) -> Bool {
        guard let value, value.hasPrefix(Self.dragPrefix),
            let id = UUID(uuidString: String(value.dropFirst(Self.dragPrefix.count))),
            drafts.contains(where: { $0.id == id })
        else { return false }
        place(id, at: index)
        return true
    }

    // MARK: - Gửi thử

    @discardableResult
    private func test(_ id: UUID) async -> Bool {
        guard let step = drafts.first(where: { $0.id == id })?.step else { return false }
        guard let device = device(step.device), device.link.accepts(step.command) else {
            update(id) { $0.result = .failed(.unknownDevice) }
            return false
        }
        update(id) {
            $0.result = nil
            $0.isSending = true
        }
        let status = await environment.devices.test(device, command: step.command)
        update(id) {
            $0.isSending = false
            $0.result = status.ok ? .sent(at: status.at) : .failed(status.fault ?? .other)
        }
        return status.ok
    }

    /// Đóng hộp giữa chừng thì thôi gửi phần còn lại.
    private func testAll() {
        guard !isSending else { return }
        let ids = drafts.map(\.id)
        let steps = steps
        for id in ids { update(id) { $0.result = nil } }
        sequence = Task { @MainActor in
            _ = await StandbyStepRunner.run(steps, send: { index, _ in await test(ids[index]) })
            sequence = nil
        }
    }
}

/// Nút gỡ lệnh: biểu tượng không viền.
private struct StandbyStepRemoveButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "trash")
                .font(.system(size: 12))
                .foregroundStyle(isHovered ? Palette.text : Palette.text2)
                .frame(width: Metrics.controlHeightSmall, height: Metrics.controlHeightSmall)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .help(Text(verbatim: StandbyText.stepsRemove))
        .accessibilityLabel(Text(verbatim: StandbyText.stepsRemove))
    }
}

/// Bảng "Thêm lệnh" (mẫu `standby-steps-a-add`): lệnh gom theo thiết bị, rồi soạn lệnh mới và lối sang Cài đặt › Thiết bị.
private struct StandbyStepMenu: View {
    let groups: [StandbyStepGroup]
    let canCompose: Bool
    let pick: (UUID, DeviceCommand) -> Void
    let compose: () -> Void
    let addDevice: () -> Void

    private var rowCount: Int { groups.reduce(0) { $0 + $1.items.count + 1 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !groups.isEmpty {
                if rowCount > 14 {
                    ScrollView { list }.frame(height: 380)
                } else {
                    list
                }
                Hairline().padding(.vertical, 4)
            }
            StandbyStepMenuRow(title: StandbyText.stepsCompose, icon: "plus", action: compose)
                .disabled(!canCompose)
            StandbyStepMenuRow(title: StandbyText.stepsAddDevice, action: addDevice)
                .help(Text(verbatim: StandbyText.stepsAddDeviceTip))
        }
        .padding(6)
        .frame(width: 300)
        .background(Palette.bgOverlay)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: StandbyText.stepsMenuLabel))
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(groups) { group in
                Text(verbatim: group.title)
                    .font(Typography.small).foregroundStyle(Palette.text3)
                    .lineLimit(1)
                    .padding(.horizontal, 8).padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                ForEach(group.items, id: \.command) { item in
                    StandbyStepMenuRow(title: item.title, note: item.isAdded ? StandbyText.stepsAdded : nil) {
                        pick(group.id, item.command)
                    }
                    .disabled(item.isAdded)
                }
            }
        }
    }
}

private struct StandbyStepMenuRow: View {
    let title: String
    var icon: String?
    var note: String?
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var isLit: Bool { isHovered && isEnabled }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 11)).accessibilityHidden(true)
                }
                Text(verbatim: title).font(Typography.control).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                if let note {
                    Text(verbatim: note).font(Typography.small)
                }
            }
            .foregroundStyle(isLit ? Palette.onAccent : (isEnabled ? Palette.text : Palette.text3))
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(isLit ? Palette.accent : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
    }
}
