import ControlLink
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
        case pjlink, osc, midi, grandMA2, ptz
        var id: String { rawValue }

        var title: String {
            switch self {
            case .pjlink: return String(localized: "Máy chiếu (PJLink)")
            case .osc: return "OSC"
            case .midi: return "MIDI"
            case .grandMA2: return "grandMA2"
            case .ptz: return String(localized: "Camera PTZ")
            }
        }
    }

    /// Ô Hãng của camera PTZ (TV.4 mục 4): ba cấu hình chọn sẵn hay Tự nhập (`nil`).
    static func profileTitle(_ profile: VISCAProfile?) -> String {
        switch profile {
        case .sony: return String(localized: "Sony, OBSBOT")
        case .ptzOpticsTCP: return String(localized: "PTZOptics TCP")
        case .ptzOpticsUDP: return String(localized: "PTZOptics UDP")
        case nil: return String(localized: "Tự nhập")
        }
    }

    static func kind(_ link: ExternalDevice.Link) -> String {
        switch link {
        case .osc: return "OSC"
        case .pjlink: return "PJLink"
        case .midi: return "MIDI"
        case .grandMA2: return "grandMA2"
        case .visca: return "VISCA"
        }
    }

    static func address(_ link: ExternalDevice.Link) -> String {
        switch link {
        case .osc(let host, let port), .pjlink(let host, let port), .grandMA2(let host, let port, _),
            .visca(let host, let port, _, _):
            return "\(host):\(port)"
        case .midi(let device): return device
        }
    }

    /// Dựng đường nối từ ô nhập; `nil` khi thiếu địa chỉ, cổng sai.
    static func link(
        kind: Kind, host: String, port: String, midiDevice: String,
        user: String = ExternalDevice.defaultGrandMA2User, transport: VISCATransport = .udp,
        framing: VISCAFraming = .sonyHeader
    ) -> ExternalDevice.Link? {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .midi:
            let name = midiDevice.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : .midi(device: name)
        case .ptz:
            // Không mật khẩu, không mã hoá: chỉ địa chỉ mạng nội bộ (TV.4 mục 6).
            guard VISCAExchange.allows(host: host), !host.contains(where: \.isWhitespace),
                let value = Int(port.trimmingCharacters(in: .whitespaces)), (1...65535).contains(value)
            else { return nil }
            return .visca(host: host, port: UInt16(value), transport: transport, framing: framing)
        case .osc, .pjlink, .grandMA2:
            guard !host.isEmpty, !host.contains(where: \.isWhitespace), host.count <= 253,
                let value = Int(port.trimmingCharacters(in: .whitespaces)), (1...65535).contains(value)
            else { return nil }
            switch kind {
            case .osc: return .osc(host: host, port: UInt16(value))
            case .pjlink: return .pjlink(host: host, port: UInt16(value))
            default:
                // Tên người dùng MA2 không được rỗng, có dấu nháy hay ký tự điều khiển (không gửi được trong Login).
                let user = user.trimmingCharacters(in: .whitespaces)
                guard GrandMA2Codec.loginLine(user: user, password: "") != nil else { return nil }
                return .grandMA2(host: host, port: UInt16(value), user: user)
            }
        }
    }

    /// Câu một dòng của hành động "Gửi lệnh ra thiết bị" (mẫu `service-flow.html` trạng thái `device-cmd`).
    static func actionLine(_ command: DeviceCommand, deviceName: String?) -> String {
        let what: String
        switch command {
        case .pjlink(.powerOn): what = String(localized: "Bật")
        case .pjlink(.powerOff): what = String(localized: "Tắt")
        case .pjlink(.shutter(let closed)): what = closed ? String(localized: "Che hình") : String(localized: "Bỏ che")
        case .pjlink(.input(let input)): what = UIText.s("Đầu vào %@", "\(input)")
        case .osc(let message):
            what = command.summary.hasPrefix("OSC ") ? String(command.summary.dropFirst(4)) : message.address
        case .midi, .grandMA2, .visca: what = command.summary
        }
        guard let deviceName else {
            return UIText.s(
                "Gửi %@ tới thiết bị không có trên máy này (bỏ qua khi chạy; khai lại ở Cài đặt › Thiết bị)", "\(what)")
        }
        return UIText.s("Gửi %@ tới %@", "\(what)", "\(deviceName)")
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
    @State private var user = ExternalDevice.defaultGrandMA2User
    @State private var password = ""
    @State private var passwordChanged = false
    @State private var testResult: DeviceCommandDispatcher.Status?
    @State private var testing = false
    @State private var loaded = false
    @State private var ptzProfile: VISCAProfile? = .sony
    @State private var ptzTransport = VISCATransport.udp
    @State private var ptzFraming = VISCAFraming.sonyHeader
    @State private var inputSourceID: InputSourceID?
    @State private var testMilliseconds: Int?

    private var link: ExternalDevice.Link? {
        ExternalDeviceText.link(
            kind: kind, host: host, port: port, midiDevice: midiDevice, user: user, transport: ptzTransport,
            framing: ptzFraming)
    }

    /// Ô địa chỉ của camera PTZ đã gõ mà không phải mạng nội bộ (mẫu `design/ptz.html` mục 3, trạng thái lỗi).
    private var ptzHostOutside: Bool {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        return kind == .ptz && !trimmed.isEmpty && !VISCAExchange.allows(host: trimmed)
    }

    private var draft: ExternalDevice? {
        guard let link else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return ExternalDevice(
            id: edit.device?.id ?? UUID(), name: trimmed.isEmpty ? ExternalDeviceText.address(link) : trimmed,
            link: link, receivesEvents: edit.device?.receivesEvents ?? false,
            inputSourceID: kind == .ptz ? inputSourceID : nil, ptzPresets: edit.device?.ptzPresets ?? [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: edit.device == nil ? "Thêm thiết bị ngoài" : "Sửa thiết bị ngoài")
                .font(Typography.blockTitle).foregroundStyle(Palette.text)
            field(String(localized: "Tên")) {
                TextField("", text: $name, prompt: Text("Máy chiếu sảnh"))
                    .textFieldStyle(.roundedBorder)
            }
            field(String(localized: "Loại")) {
                Picker(selection: $kind) {
                    ForEach(ExternalDeviceText.Kind.allCases) { kind in
                        Text(verbatim: kind.title).tag(kind)
                    }
                } label: {
                    Text("Loại thiết bị")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .onChange(of: kind) { _, new in
                    // P21: cổng VISCA mặc định (mọi hồ sơ camera) cũng là cổng tự điền, đổi loại thì thay.
                    let defaults =
                        [
                            String(ExternalDevice.defaultPJLinkPort), String(ExternalDevice.defaultGrandMA2Port),
                            String(ExternalDevice.defaultVISCAPort),
                        ] + VISCAProfile.allCases.map { String($0.port) }
                    if port.isEmpty || defaults.contains(port) {
                        switch new {
                        case .pjlink: port = String(ExternalDevice.defaultPJLinkPort)
                        case .grandMA2: port = String(ExternalDevice.defaultGrandMA2Port)
                        case .ptz: port = String(ptzProfile?.port ?? ExternalDevice.defaultVISCAPort)
                        case .osc, .midi: port = ""
                        }
                    }
                    testResult = nil
                }
            }
            if kind == .ptz { ptzFields }
            if kind == .midi {
                field(String(localized: "Thiết bị MIDI (tên như trong Cài đặt Âm thanh MIDI của macOS)")) {
                    TextField("", text: $midiDevice, prompt: Text(verbatim: "Behringer Wing"))
                        .textFieldStyle(.roundedBorder)
                }
            } else {
                HStack(spacing: 10) {
                    field(kind == .grandMA2 ? "Địa chỉ của PC chạy MA2" : "Địa chỉ") {
                        TextField(
                            "", text: $host, prompt: Text(verbatim: kind == .ptz ? "192.168.1.60" : "192.168.1.31")
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(Typography.number)
                    }
                    field(String(localized: "Cổng")) {
                        TextField("", text: $port).textFieldStyle(.roundedBorder).font(Typography.number)
                            .frame(width: 90)
                    }
                    .fixedSize()
                }
                if ptzHostOutside {
                    Text("Chỉ nhận địa chỉ trong mạng nội bộ, ví dụ 192.168.1.60.")
                        .font(Typography.caption).foregroundStyle(Palette.late)
                }
            }
            if kind == .ptz { ptzSourceField }
            if kind == .pjlink {
                field(String(localized: "Mật khẩu PJLink (nếu máy chiếu đặt)")) {
                    SecureField("", text: $password)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: password) { _, _ in passwordChanged = true }
                }
            }
            if kind == .grandMA2 {
                HStack(spacing: 10) {
                    field(String(localized: "Người dùng")) {
                        TextField("", text: $user).textFieldStyle(.roundedBorder)
                    }
                    field(String(localized: "Mật khẩu")) {
                        SecureField("", text: $password)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: password) { _, _ in passwordChanged = true }
                    }
                }
                GrandMA2SetupSteps()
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
                Button(testing ? String(localized: "Đang gửi…") : String(localized: "Gửi thử")) {
                    guard let draft else { return }
                    testing = true
                    let started = ContinuousClock.now
                    Task {
                        testResult = await environment.devices.test(
                            draft, password: draft.link.usesPassword ? password : nil)
                        let elapsed = ContinuousClock.now - started
                        testMilliseconds =
                            Int(elapsed.components.seconds * 1000)
                            + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
                        testing = false
                    }
                }
                .buttonStyle(ControlButtonStyle())
                .disabled(draft == nil || testing)
                Button(edit.device == nil ? (kind == .ptz ? "Thêm camera" : "Thêm") : "Lưu") { save() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft == nil)
            }
        }
        .padding(20)
        .frame(width: 540)
        .background(Palette.bgOverlay)
        .onAppear(perform: load)
    }

    /// Hãng (tự điền cổng, kiểu nối, kiểu khung) và, khi Tự nhập, hai ô kiểu nối và kiểu khung.
    @ViewBuilder private var ptzFields: some View {
        field(String(localized: "Hãng")) {
            Picker(selection: $ptzProfile) {
                ForEach(VISCAProfile.allCases) { profile in
                    Text(verbatim: ExternalDeviceText.profileTitle(profile)).tag(VISCAProfile?.some(profile))
                }
                Text(verbatim: ExternalDeviceText.profileTitle(nil)).tag(VISCAProfile?.none)
            } label: {
                Text("Hãng camera")
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .onChange(of: ptzProfile) { _, new in
                guard let new else { return }
                port = String(new.port)
                ptzTransport = new.transport
                ptzFraming = new.framing
                testResult = nil
            }
        }
        if ptzProfile == nil {
            HStack(spacing: 10) {
                field(String(localized: "Kiểu nối")) {
                    Picker(selection: $ptzTransport) {
                        Text(verbatim: "UDP").tag(VISCATransport.udp)
                        Text(verbatim: "TCP").tag(VISCATransport.tcp)
                    } label: {
                        Text("Kiểu nối")
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                }
                field(String(localized: "Kiểu khung tin")) {
                    Picker(selection: $ptzFraming) {
                        Text("Có đầu 8 byte (Sony)").tag(VISCAFraming.sonyHeader)
                        Text("VISCA thô").tag(VISCAFraming.raw)
                    } label: {
                        Text("Kiểu khung tin")
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                }
            }
        }
    }

    /// Nguồn vào ứng với camera này: để biết hình của camera và chụp hình thu nhỏ cho vị trí nhớ.
    private var ptzSourceField: some View {
        let cameras = environment.captureSources.list.cameras
        return field(String(localized: "Nguồn vào")) {
            VStack(alignment: .leading, spacing: 4) {
                Picker(selection: $inputSourceID) {
                    Text("Chưa gắn").tag(InputSourceID?.none)
                    ForEach(cameras) { source in
                        Text(verbatim: source.name).tag(InputSourceID?.some(source.id))
                    }
                } label: {
                    Text("Nguồn vào của camera")
                }
                .labelsHidden()
                Text("Để Hệ thống biết hình của camera này và chụp hình thu nhỏ cho vị trí nhớ.")
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(Typography.caption).foregroundStyle(Palette.text2)
            content()
        }
    }

    private func testText(_ status: DeviceCommandDispatcher.Status) -> String {
        guard status.ok else {
            if kind == .ptz {
                return status.text + " "
                    + String(
                        localized:
                            "Kiểm camera đã bật, cắm mạng, và đã bật điều khiển qua mạng (VISCA over IP) trong trang cài đặt của camera."
                    )
            }
            return status.text
                + String(
                    localized: """
                         Kiểm thiết bị đã bật (máy chiếu: “Network standby”), đúng địa chỉ, cùng mạng với máy \
                        này.
                        """)
        }
        if kind == .pjlink { return status.text + " (lệnh thử: hỏi trạng thái nguồn, không bật tắt gì)." }
        if kind == .osc { return status.text + " (gửi /trinhchieu/ping; UDP không báo bên kia có nhận hay không)." }
        if kind == .grandMA2 { return status.text + " (chỉ đăng nhập, không gửi lệnh nào tới MA2)." }
        if kind == .ptz {
            let lead = testMilliseconds.map { UIText.s("Camera trả lời sau %@ ms.", "\($0)") } ?? status.text
            return lead + " " + String(localized: "Camera nhích nhẹ rồi về chỗ cũ, để bạn thấy đúng camera.")
        }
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
        case .grandMA2(let address, let value, let name):
            kind = .grandMA2
            host = address
            port = String(value)
            user = name
            Task {
                password = await PJLinkPasswordStore.load(device.id) ?? ""
                passwordChanged = false
            }
        case .visca(let address, let value, let transport, let framing):
            kind = .ptz
            host = address
            port = String(value)
            ptzTransport = transport
            ptzFraming = framing
            ptzProfile = VISCAProfile.matching(port: value, transport: transport, framing: framing)
            inputSourceID = device.inputSourceID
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
        if draft.link.usesPassword, passwordChanged || edit.device == nil {
            let secret = password.isEmpty ? nil : password
            environment.devices.setPassword(secret, for: draft.id)
            Task { await PJLinkPasswordStore.save(secret, for: draft.id) }
        }
        onClose()
    }
}

/// Ba bước bật Telnet trên MA2 (mẫu `design/grandma2-midi.html` trạng thái `ma2-add`).
private struct GrandMA2SetupSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            step(1, "Trên MA2: **Setup › Console › Global Settings › Telnet**, chọn **Login Enabled**.")
            step(2, "Nên tạo người dùng riêng cho Hệ thống (MA khuyên vậy); tên, mật khẩu phân biệt hoa thường.")
            step(3, "PC và máy này cùng mạng nội bộ.")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Palette.line))
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: "\(number).").font(Typography.caption).foregroundStyle(Palette.text2)
            Text(text).font(Typography.caption).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
