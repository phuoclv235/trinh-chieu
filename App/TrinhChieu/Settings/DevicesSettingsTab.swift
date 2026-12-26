import AppKit
import ControlLink
import ControlWeb
import CoreModel
import LocalWeb
import SwiftUI

/// Cài đặt › Thiết bị (N11.4; mẫu `design/settings-control-devices.html`, Phuoc duyệt 2026-12-17): bàn MIDI đang cắm
/// (đèn nháy khi có tín hiệu, bàn vắng còn nút gán), Nhận lệnh OSC (công tắc, cổng, máy được phép), Bộ điều khiển (mã cho
/// Companion, kịch bản gọi `/api/v1/do`). Phần Thiết bị ngoài (gửi lệnh ra) thêm ở N11.5. Thẻ này chỉ hiển thị và gọi
/// lệnh; việc mạng, CoreMIDI chạy ở ``ControlLinkService`` và ``RemoteBridge``.
struct DevicesSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var portText = ""
    @State private var hostsText = ""
    @State private var portInvalid = false
    @State private var newToken: RemoteDevice?
    @State private var renaming: RemoteDevice?
    @State private var renameText = ""
    @State private var removing: RemoteDevice?
    @State private var tokenFailed = false
    @State private var editingDevice: ExternalDeviceEdit?
    @State private var testing: Set<UUID> = []

    private var link: ControlLinkService { environment.controlLink }
    private var bridge: RemoteBridge { environment.remoteWeb }
    private var osc: OSCInboundSettings { environment.settings.value.oscInbound }
    private var bindings: [ControlBinding] { environment.settings.value.effectiveKeyBindings }

    var body: some View {
        SettingsPage {
            if let problem = environment.warnings.controlProblem {
                banner(problem)
            }
            SectionHeader(
                title: "Bàn MIDI đang cắm", systemImage: "pianokeys",
                detail: "Rút ra cắm lại thì tự nhận, giữ nút đã gán.")
            SettingsGroup { midiList }
            footnote(
                systemImage: "keyboard",
                String(
                    localized:
                        "Gán nút cho từng việc ở thẻ Phím tắt › Gán nút. Rút bàn ra cắm lại thì nút chạy tiếp, không phải gán "
                )
                    + String(localized: "lại."))
            SectionHeader(
                title: "Cần gạt MIDI", systemImage: "slider.vertical.3", detail: "Kéo cần trên bàn để chỉnh mức đèn.")
            SettingsGroup { MIDIFaderList() }
            footnote(systemImage: "slider.horizontal.3", MIDISurfaceText.pickupNote)
            SectionHeader(
                title: "Đèn trên nút", systemImage: "lightbulb", detail: "Nút bàn MIDI báo Cảnh đèn nào đang chạy.")
            SettingsGroup { PadFeedbackRows() }
            SectionHeader(
                title: "Nhận lệnh OSC", systemImage: "network", detail: "Cho bàn trộn, Companion gửi lệnh vào.")
            SettingsGroup { oscRows }
            footnote(
                systemImage: "lock",
                String(
                    localized:
                        "OSC không có mật khẩu: ai trong cùng Wi-Fi cũng gửi được. Vì vậy chỉ nhận các việc an toàn như remote "
                )
                    + String(
                        localized:
                            "(sang trang, xoá lớp, Cảnh, Thao tác nhanh), không nhận Khoá hay đổi đầu ra. Nên dùng Wi-Fi "
                    )
                    + String(localized: "riêng của ban kỹ thuật. Bảng địa chỉ OSC: docs/giao-thuc-osc.md."))
            SectionHeader(
                title: "Bộ điều khiển", systemImage: "square.grid.3x3", detail: "Stream Deck và bộ điều khiển khác.")
            SettingsGroup { controllerList }
            footnote(
                systemImage: "slider.horizontal.3",
                String(
                    localized:
                        "Bitfocus Companion (Stream Deck), kịch bản gọi /api/v1/do bằng mã này. Mã tính vào trần ")
                    + UIText.s("%@ thiết bị cùng điện thoại ở thẻ Từ xa.", "\(PairingRegistry.Limits().maxDevices)"))
            SectionHeader(
                title: "Thiết bị ngoài", systemImage: "videoprojector",
                detail: "Máy chiếu, bàn đèn grandMA2, thiết bị điều khiển qua mạng.")
            SettingsGroup { externalList }
            footnote(
                systemImage: "antenna.radiowaves.left.and.right",
                String(
                    localized:
                        "Hệ thống gửi lệnh tới các thiết bị này khi chạy hành động “Gửi lệnh ra thiết bị” ở trang, mục hay Thao "
                )
                    + String(
                        localized:
                            "tác nhanh. Thiết bị tắt hay mất mạng thì buổi nhóm vẫn chạy, chỉ có một dòng báo nhẹ. Tập dượt "
                    )
                    + String(
                        localized:
                            "không gửi lệnh. grandMA2 vẫn chạy đèn như cũ; Hệ thống chỉ gửi dòng lệnh qua Telnet."))
        }
        .sheet(item: $editingDevice) { edit in
            ExternalDeviceEditor(edit: edit) { editingDevice = nil }
        }
        .onAppear {
            portText = String(osc.port)
            hostsText = osc.allowedHosts.joined(separator: ", ")
            bridge.loadStoredDevicesForDisplay()
        }
        .sheet(item: $newToken) { device in
            ControllerTokenSheet(device: device, address: apiAddress) { newToken = nil }
        }
        .alert(
            Text("Đổi tên bộ điều khiển"),
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { device in
            TextField("Tên", text: $renameText)
            Button("Huỷ", role: .cancel) { renaming = nil }
            Button("Đổi tên") {
                bridge.rename(device.id, to: renameText)
                renaming = nil
            }
        }
        .alert(
            Text(verbatim: UIText.s("Gỡ “%@”?", removing?.name ?? "")),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { device in
            Button("Huỷ", role: .cancel) { removing = nil }
            Button("Gỡ bộ điều khiển", role: .destructive) {
                bridge.revoke(device.id)
                removing = nil
            }
        } message: { _ in
            Text("Mã của bộ điều khiển này hết dùng được ngay. Companion phải dán mã mới.")
        }
        .alert(Text("Chưa tạo được mã"), isPresented: $tokenFailed) {
            Button("Đã hiểu", role: .cancel) {}
        } message: {
            Text(
                verbatim:
                    UIText.s(
                        "Đã đủ %@ thiết bị. Gỡ một thiết bị ở thẻ Từ xa hay ở đây rồi thử lại.",
                        "\(PairingRegistry.Limits().maxDevices)")
            )
        }
    }

    // MARK: - MIDI

    @ViewBuilder private var midiList: some View {
        let devices = link.midiDevices(bindings: bindings)
        if devices.isEmpty {
            EmptyStateView(
                systemImage: "pianokeys", title: "Chưa cắm bàn MIDI nào",
                message: "Cắm bàn MIDI hay bàn trộn qua USB, Hệ thống tự nhận."
            )
            .frame(maxWidth: .infinity)
        } else {
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                VStack(spacing: 0) {
                    ForEach(devices) { device in
                        midiRow(device, now: context.date)
                    }
                }
            }
        }
    }

    private func midiRow(_ device: ControlLinkService.MIDIDevice, now: Date) -> some View {
        // Đèn sáng xanh khi đang cắm; nháy sáng hơn 0,3 giây sau mỗi lần nhấn; vàng khi vắng.
        let recent = link.lastPress[device.name].map { now.timeIntervalSince($0) < 0.3 } ?? false
        let lamp: Lamp.Style = device.connected ? .steady(recent ? Palette.accent : Palette.ok) : .steady(Palette.late)
        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                Lamp(style: lamp)
                Text(verbatim: device.name)
                    .font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                    .lineLimit(1).truncationMode(.tail)
                    .help(Text(verbatim: device.name))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "USB · " + ControlLinkText.midiDetail(device.name, bindings: bindings))
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .frame(width: 160, alignment: .leading)
            Text(verbatim: statusText(device))
                .font(Typography.caption)
                .foregroundStyle(device.connected ? Palette.text2 : Palette.late)
                .lineLimit(1)
                .frame(width: 200, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func statusText(_ device: ControlLinkService.MIDIDevice) -> String {
        if device.connected { return String(localized: "Đang cắm") }
        guard let gone = device.goneAt else { return String(localized: "Đang rút · nút giữ nguyên") }
        return UIText.s("Đã rút lúc %@ · nút giữ nguyên", "\(gone.formatted(date: .omitted, time: .shortened))")
    }

    // MARK: - OSC

    @ViewBuilder private var oscRows: some View {
        SettingsRow(
            title: "Cho phần mềm khác điều khiển bằng OSC",
            detail: String(
                localized: "QLab, TouchOSC, bàn đèn trong cùng mạng gửi lệnh theo bảng địa chỉ /trinhchieu/…")
        ) {
            Toggle(isOn: Binding(get: { osc.enabled }, set: { value in update { $0.enabled = value } })) {
                Text("Nhận lệnh OSC")
            }
            .labelsHidden()
            .toggleStyle(.switch)
        }
        SettingsRow(title: "Cổng", detail: portDetail) {
            HStack(spacing: 12) {
                oscStatusLabel
                TextField("", text: $portText)
                    .textFieldStyle(.roundedBorder)
                    .font(Typography.number)
                    .frame(width: 72)
                    .accessibilityLabel(Text("Cổng OSC"))
                    .onSubmit(commitPort)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5).strokeBorder(
                            portInvalid ? Palette.danger : Color.clear, lineWidth: 1))
            }
        }
        .opacity(osc.enabled ? 1 : 0.5)
        SettingsRow(
            title: "Chỉ nhận từ", detail: String(localized: "Để trống là mọi máy trong mạng nội bộ"),
            showsDivider: false
        ) {
            TextField("", text: $hostsText, prompt: Text(verbatim: "192.168.1.40, 192.168.1.41"))
                .textFieldStyle(.roundedBorder)
                .frame(width: SettingsMetrics.controlWidth)
                .accessibilityLabel(Text("Máy được phép gửi OSC"))
                .onSubmit(commitHosts)
        }
        .opacity(osc.enabled ? 1 : 0.5)
        .onDisappear {
            commitPort()
            commitHosts()
        }
    }

    private var portDetail: String {
        if portInvalid { return String(localized: "Cổng phải từ 1024 tới 65535") }
        guard osc.enabled, let host = JoinInfo.bestAddress(LocalAddresses.current()) else {
            return String(localized: "UDP · chỉ nhận máy trong mạng nội bộ")
        }
        return UIText.s("UDP · gửi tới %@:%@", "\(host)", "\(osc.port)")
    }

    @ViewBuilder private var oscStatusLabel: some View {
        let (style, text, tint): (Lamp.Style, String, Color) = {
            guard osc.enabled else { return (.idle, String(localized: "Đang tắt"), Palette.text2) }
            switch link.oscStatus {
            case .listening: return (.steady(Palette.ok), String(localized: "Đang nghe"), Palette.text2)
            case .failed: return (.steady(Palette.late), String(localized: "Cổng bận, đang thử lại"), Palette.late)
            case .stopped: return (.idle, String(localized: "Đang mở…"), Palette.text2)
            }
        }()
        HStack(spacing: 6) {
            Lamp(style: style)
            Text(verbatim: text).font(Typography.caption).foregroundStyle(tint)
        }
        .fixedSize()
    }

    private func commitPort() {
        guard let port = ControlLinkText.port(portText) else {
            portInvalid = !portText.trimmingCharacters(in: .whitespaces).isEmpty
            if !portInvalid { portText = String(osc.port) }
            return
        }
        portInvalid = false
        if port != osc.port { update { $0.port = port } }
    }

    private func commitHosts() {
        let hosts = ControlLinkText.hosts(hostsText)
        if hosts != osc.allowedHosts { update { $0.allowedHosts = hosts } }
    }

    private func update(_ change: (inout OSCInboundSettings) -> Void) {
        var value = osc
        change(&value)
        environment.settings.value.oscInbound = value
        link.apply(value)
    }

    // MARK: - Bộ điều khiển

    private var controllers: [RemoteDevice] { bridge.devices.filter { $0.kind == .controller } }

    private var apiAddress: String? {
        guard let port = bridge.port, let host = JoinInfo.bestAddress(bridge.addresses) else { return nil }
        return "http://\(host):\(port)\(ControlWebRouter.apiPrefix)do"
    }

    @ViewBuilder private var controllerList: some View {
        let list = controllers
        if list.isEmpty {
            EmptyStateView(
                systemImage: "square.grid.3x2", title: "Chưa có bộ điều khiển",
                message: "Dùng Stream Deck qua Companion? Tạo mã rồi dán vào Companion."
            )
            .frame(maxWidth: .infinity)
        } else {
            TimelineView(DiagnosticSwitches.periodic(by: 30)) { context in
                VStack(spacing: 0) {
                    ForEach(list) { device in
                        controllerRow(device, now: context.date)
                    }
                }
            }
        }
        HStack(spacing: 8) {
            Text(
                verbatim: bridge.isRunning
                    ? UIText.s("%@ bộ điều khiển", "\(list.count)")
                    : String(localized: "Bật Điều khiển từ xa ở thẻ Từ xa trước")
            )
            .font(Typography.caption).foregroundStyle(Palette.text3)
            Spacer()
            Button {
                Task {
                    if let device = await bridge.createController() {
                        newToken = device
                    } else {
                        tokenFailed = true
                    }
                }
            } label: {
                Label("Tạo mã cho bộ điều khiển", systemImage: "plus")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            .disabled(!bridge.isRunning)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func controllerRow(_ device: RemoteDevice, now: Date) -> some View {
        let online = bridge.connected.contains(device.id)
        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                Lamp(style: online ? .steady(Palette.ok) : .idle)
                Text(verbatim: device.name)
                    .font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                    .lineLimit(1).truncationMode(.tail)
                    .help(Text(verbatim: device.name))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(
                verbatim: UIText.s(
                    "Lần cuối: %@", RemoteSettingsText.lastSeen(device.lastSeen, connected: online, now: now))
            )
            .font(Typography.caption).foregroundStyle(Palette.text2)
            .lineLimit(1)
            .frame(width: 180, alignment: .leading)
            Button("Đổi tên") {
                renameText = device.name
                renaming = device
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Button("Gỡ") { removing = device }
                .buttonStyle(ControlButtonStyle(small: true))
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: - Thiết bị ngoài

    private var externals: [ExternalDevice] { environment.settings.value.externalDevices }

    @ViewBuilder private var externalList: some View {
        let list = externals
        if list.isEmpty {
            EmptyStateView(
                systemImage: "antenna.radiowaves.left.and.right", title: "Chưa có thiết bị ngoài",
                message: "Thêm máy chiếu (PJLink), bàn trộn hay bàn đèn (OSC) để bật máy, tắt tiếng…"
            )
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 0) {
                ForEach(list) { device in
                    externalRow(device)
                    if let status = environment.devices.status[device.id] {
                        statusLine(status)
                    }
                }
            }
        }
        HStack(spacing: 8) {
            Text(
                verbatim: list.isEmpty
                    ? "" : UIText.s("%@ thiết bị · mật khẩu giữ trong Keychain của máy", "\(list.count)")
            )
            .font(Typography.caption).foregroundStyle(Palette.text3)
            Spacer()
            Button {
                editingDevice = ExternalDeviceEdit(device: nil)
            } label: {
                Label("Thêm thiết bị", systemImage: "plus")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            .disabled(list.count >= ExternalDevice.maxDevices)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func externalRow(_ device: ExternalDevice) -> some View {
        let status = environment.devices.status[device.id]
        let lamp: Lamp.Style = status.map { .steady($0.ok ? Palette.ok : Palette.late) } ?? .idle
        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                Lamp(style: lamp)
                    .help(
                        Text(
                            verbatim: status == nil
                                ? "Chưa gửi lần nào" : (status?.ok == true ? "Lần gửi cuối được" : "Lần gửi cuối lỗi")))
                Text(verbatim: device.name)
                    .font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                    .lineLimit(1).truncationMode(.tail)
                    .help(Text(verbatim: device.name))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                let isMA2 = { if case .grandMA2 = device.link { true } else { false } }()
                Text(verbatim: ExternalDeviceText.kind(device.link))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(isMA2 ? Palette.accent : Palette.text2)
                    .padding(.horizontal, 5).frame(height: 18)
                    .background(RoundedRectangle(cornerRadius: 3).fill(isMA2 ? Palette.accentSoft : Palette.bgRaised))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(isMA2 ? Palette.accentLine : .clear))
                Text(verbatim: ExternalDeviceText.address(device.link))
                    .font(Typography.numberSmall).foregroundStyle(Palette.text2)
                    .lineLimit(1)
            }
            .frame(width: 200, alignment: .leading)
            Group {
                if case .osc = device.link {
                    Toggle(
                        isOn: Binding(
                            get: { device.receivesEvents },
                            set: { value in
                                var copy = device
                                copy.receivesEvents = value
                                replace(copy)
                            })
                    ) {
                        Text("Nhận sự kiện").font(Typography.caption)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help(Text("Gửi /trinhchieu/event/… khi trang, mục, lớp đổi"))
                } else {
                    Text(verbatim: "—").foregroundStyle(Palette.text3)
                }
            }
            .frame(width: 130, alignment: .leading)
            Button(testing.contains(device.id) ? "Đang gửi…" : "Gửi thử") {
                testing.insert(device.id)
                Task {
                    _ = await environment.devices.test(device)
                    testing.remove(device.id)
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(testing.contains(device.id))
            IconButton(systemImage: "pencil", label: "Sửa", small: true) {
                editingDevice = ExternalDeviceEdit(device: device)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func statusLine(_ status: DeviceCommandDispatcher.Status) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: status.ok ? "checkmark" : "exclamationmark.triangle")
                .foregroundStyle(status.ok ? Palette.ok : Palette.late)
            Text(verbatim: status.text + " (" + status.at.formatted(date: .omitted, time: .shortened) + ")")
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func replace(_ device: ExternalDevice) {
        var list = externals
        if let index = list.firstIndex(where: { $0.id == device.id }) {
            list[index] = device
            environment.setExternalDevices(list)
        }
    }

    // MARK: - Chung

    private func banner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late).accessibilityHidden(true)
            Text(verbatim: text).font(Typography.control).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.late, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func footnote(systemImage: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage).font(.system(size: 11)).foregroundStyle(Palette.text3)
            Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2)
        .padding(.top, -12)
    }
}

/// Hộp hiện mã bộ điều khiển một lần (mẫu trạng thái `token`).
private struct ControllerTokenSheet: View {
    let device: RemoteDevice
    let address: String?
    let onClose: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mã cho bộ điều khiển").font(Typography.blockTitle).foregroundStyle(Palette.text)
            Text(
                verbatim:
                    String(
                        localized: """
                            Chép mã này vào Companion (mô đun Generic HTTP, tiêu đề Authorization: Bearer …). Mã chỉ \
                            hiện một \
                            lần; mất thì gỡ và tạo mã mới.
                            """)
            )
            .font(Typography.body).foregroundStyle(Palette.text2)
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: device.token)
                    .font(Typography.number).foregroundStyle(Palette.text)
                    .textSelection(.enabled)
                    .lineLimit(2)
                if let address {
                    Text(verbatim: address).font(Typography.numberSmall).foregroundStyle(Palette.text3)
                        .textSelection(.enabled)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgWindow))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong))
            HStack(spacing: 8) {
                Spacer()
                Button("Xong", action: onClose).buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(device.token, forType: .string)
                    copied = true
                } label: {
                    Label(
                        copied ? String(localized: "Đã chép") : String(localized: "Chép mã"),
                        systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(Palette.bgOverlay)
    }
}
