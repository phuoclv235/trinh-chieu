import CoreModel
import SwiftUI

/// Yêu cầu mở hộp thêm hay sửa thiết bị ngoài (`device` là `nil` khi thêm).
struct ExternalDeviceEdit: Identifiable {
    let id = UUID()
    let device: ExternalDevice?
}

/// Chữ của thiết bị ngoài (N11.5), tách ra để test.
enum ExternalDeviceText {
    enum Kind: String, CaseIterable, Identifiable {
        case pjlink, osc, midi
        var id: String { rawValue }

        var title: String {
            switch self {
            case .pjlink: return "Máy chiếu (PJLink)"
            case .osc: return "OSC"
            case .midi: return "MIDI"
            }
        }
    }

    static func kind(_ link: ExternalDevice.Link) -> String {
        switch link {
        case .osc: return "OSC"
        case .pjlink: return "PJLink"
        case .midi: return "MIDI"
        case .grandMA2: return "grandMA2"
        }
    }

    static func address(_ link: ExternalDevice.Link) -> String {
        switch link {
        case .osc(let host, let port), .pjlink(let host, let port), .grandMA2(let host, let port, _):
            return "\(host):\(port)"
        case .midi(let device): return device
        }
    }

    /// Dựng đường nối từ ô nhập; `nil` khi thiếu địa chỉ, cổng sai.
    static func link(kind: Kind, host: String, port: String, midiDevice: String) -> ExternalDevice.Link? {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .midi:
            let name = midiDevice.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : .midi(device: name)
        case .osc, .pjlink:
            guard !host.isEmpty, !host.contains(where: \.isWhitespace), host.count <= 253,
                let value = Int(port.trimmingCharacters(in: .whitespaces)), (1...65535).contains(value)
            else { return nil }
            return kind == .osc ? .osc(host: host, port: UInt16(value)) : .pjlink(host: host, port: UInt16(value))
        }
    }

    /// Câu một dòng của hành động "Gửi lệnh ra thiết bị" (mẫu `service-flow.html` trạng thái `device-cmd`).
    static func actionLine(_ command: DeviceCommand, deviceName: String?) -> String {
        let what: String
        switch command {
        case .pjlink(.powerOn): what = "Bật"
        case .pjlink(.powerOff): what = "Tắt"
        case .pjlink(.shutter(let closed)): what = closed ? "Che hình" : "Bỏ che"
        case .pjlink(.input(let input)): what = "Đầu vào \(input)"
        case .osc(let message):
            what = command.summary.hasPrefix("OSC ") ? String(command.summary.dropFirst(4)) : message.address
        case .midi, .grandMA2: what = command.summary
        }
        guard let deviceName else {
            return "Gửi \(what) tới thiết bị không có trên máy này (bỏ qua khi chạy; khai lại ở Cài đặt › Thiết bị)"
        }
        return "Gửi \(what) tới \(deviceName)"
    }
}

/// Hộp thêm, sửa thiết bị ngoài (mẫu `design/settings-control-devices.html` trạng thái `add`): tên, loại, địa chỉ,
/// cổng, mật khẩu PJLink (lưu Keychain), Gửi thử, Gỡ.
struct ExternalDeviceEditor: View {
    let edit: ExternalDeviceEdit
    let onClose: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var name = ""
    @State private var kind = ExternalDeviceText.Kind.pjlink
    @State private var host = ""
    @State private var port = String(ExternalDevice.defaultPJLinkPort)
    @State private var midiDevice = ""
    @State private var password = ""
    @State private var passwordChanged = false
    @State private var testResult: DeviceCommandDispatcher.Status?
    @State private var testing = false
    @State private var loaded = false

    private var link: ExternalDevice.Link? {
        ExternalDeviceText.link(kind: kind, host: host, port: port, midiDevice: midiDevice)
    }

    private var draft: ExternalDevice? {
        guard let link else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return ExternalDevice(
            id: edit.device?.id ?? UUID(), name: trimmed.isEmpty ? ExternalDeviceText.address(link) : trimmed,
            link: link, receivesEvents: edit.device?.receivesEvents ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: edit.device == nil ? "Thêm thiết bị ngoài" : "Sửa thiết bị ngoài")
                .font(Typography.blockTitle).foregroundStyle(Palette.text)
            field("Tên") {
                TextField("", text: $name, prompt: Text(verbatim: "Máy chiếu sảnh"))
                    .textFieldStyle(.roundedBorder)
            }
            field("Loại") {
                Picker(selection: $kind) {
                    ForEach(ExternalDeviceText.Kind.allCases) { kind in
                        Text(verbatim: kind.title).tag(kind)
                    }
                } label: {
                    Text(verbatim: "Loại thiết bị")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .onChange(of: kind) { old, new in
                    if new == .pjlink, port == "" || old == .osc { port = String(ExternalDevice.defaultPJLinkPort) }
                    if new == .osc, port == String(ExternalDevice.defaultPJLinkPort) { port = "" }
                }
            }
            if kind == .midi {
                field("Thiết bị MIDI (tên như trong Cài đặt Âm thanh MIDI của macOS)") {
                    TextField("", text: $midiDevice, prompt: Text(verbatim: "Behringer Wing"))
                        .textFieldStyle(.roundedBorder)
                }
            } else {
                HStack(spacing: 10) {
                    field("Địa chỉ") {
                        TextField("", text: $host, prompt: Text(verbatim: "192.168.1.31"))
                            .textFieldStyle(.roundedBorder)
                            .font(Typography.number)
                    }
                    field("Cổng") {
                        TextField("", text: $port).textFieldStyle(.roundedBorder).font(Typography.number)
                            .frame(width: 90)
                    }
                    .fixedSize()
                }
            }
            if kind == .pjlink {
                field("Mật khẩu PJLink (nếu máy chiếu đặt)") {
                    SecureField("", text: $password)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: password) { _, _ in passwordChanged = true }
                }
            }
            if let testResult {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: testResult.ok ? "checkmark" : "exclamationmark.triangle")
                        .foregroundStyle(testResult.ok ? Palette.ok : Palette.late)
                    Text(verbatim: testText(testResult)).font(Typography.caption).foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                if let device = edit.device {
                    Button("Gỡ thiết bị", role: .destructive) {
                        environment.setExternalDevices(
                            environment.settings.value.externalDevices.filter {
                                $0.id != device.id
                            })
                        Task { await PJLinkPasswordStore.save(nil, for: device.id) }
                        onClose()
                    }
                    .buttonStyle(ControlButtonStyle(kind: .danger, small: true))
                }
                Spacer()
                Button("Huỷ", action: onClose).buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(testing ? "Đang gửi…" : "Gửi thử") {
                    guard let draft else { return }
                    testing = true
                    Task {
                        testResult = await environment.devices.test(draft, password: kind == .pjlink ? password : nil)
                        testing = false
                    }
                }
                .buttonStyle(ControlButtonStyle())
                .disabled(draft == nil || testing)
                Button(edit.device == nil ? "Thêm" : "Lưu") { save() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft == nil)
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(Palette.bgOverlay)
        .onAppear(perform: load)
    }

    private func field<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(Typography.caption).foregroundStyle(Palette.text2)
            content()
        }
    }

    private func testText(_ status: DeviceCommandDispatcher.Status) -> String {
        guard status.ok else {
            return status.text
                + " Kiểm thiết bị đã bật (máy chiếu: “Network standby”), đúng địa chỉ, cùng mạng với máy "
                + "này."
        }
        if kind == .pjlink { return status.text + " (lệnh thử: hỏi trạng thái nguồn, không bật tắt gì)." }
        if kind == .osc { return status.text + " (gửi /trinhchieu/ping; UDP không báo bên kia có nhận hay không)." }
        return status.text
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let device = edit.device else { return }
        name = device.name
        switch device.link {
        case .osc(let address, let value):
            kind = .osc
            host = address
            port = String(value)
        case .pjlink(let address, let value):
            kind = .pjlink
            host = address
            port = String(value)
            Task {
                password = await PJLinkPasswordStore.load(device.id) ?? ""
                passwordChanged = false
            }
        case .midi(let value):
            kind = .midi
            midiDevice = value
        case .grandMA2:
            // TL.13 PR 1: chưa có ô sửa grandMA2 (chờ mẫu duyệt); hộp này chỉ mở được với loại khác.
            break
        }
    }

    private func save() {
        guard let draft else { return }
        var list = environment.settings.value.externalDevices
        if let index = list.firstIndex(where: { $0.id == draft.id }) {
            list[index] = draft
        } else {
            list.append(draft)
        }
        environment.setExternalDevices(list)
        if kind == .pjlink, passwordChanged || edit.device == nil {
            let secret = password.isEmpty ? nil : password
            environment.devices.setPassword(secret, for: draft.id)
            Task { await PJLinkPasswordStore.save(secret, for: draft.id) }
        }
        onClose()
    }
}
