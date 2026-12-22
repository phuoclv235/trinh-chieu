import CoreModel
import SwiftUI

/// Hộp "Gửi lệnh ra thiết bị" (N11.5, mẫu `design/service-flow.html` trạng thái `device-cmd`): chọn thiết bị, rồi lệnh.
/// Máy chiếu có bốn lệnh cố định; OSC nhập địa chỉ và tối đa 8 tham số; MIDI chọn loại, số, giá trị, kênh. "Gửi thử"
/// gửi ngay (kể cả khi đang Tập dượt, vì đây là thao tác cài đặt), "Thêm" trả hành động cho danh sách.
struct DeviceCommandSheet: View {
    let onAdd: (SlideAction) -> Void
    let onClose: () -> Void
    @Environment(AppEnvironment.self) private var environment

    enum ArgumentKind: String, CaseIterable, Identifiable {
        case int, float, string, bool
        var id: String { rawValue }
        var title: String {
            switch self {
            case .int: return "Số"
            case .float: return "Số thực"
            case .string: return "Chữ"
            case .bool: return "Đúng / Sai"
            }
        }
    }

    struct ArgumentDraft: Identifiable, Equatable {
        let id = UUID()
        var kind = ArgumentKind.int
        var text = "0"
    }

    static let pjlinkOptions: [(PJLinkCommand, String)] = [
        (.powerOn, "Bật"), (.powerOff, "Tắt"), (.shutter(true), "Che hình"), (.shutter(false), "Bỏ che"),
    ]

    @State private var deviceID: UUID?
    @State private var pjlink = PJLinkCommand.powerOn
    @State private var address = ""
    @State private var arguments: [ArgumentDraft] = []
    @State private var midiKind = MIDITrigger.Kind.note
    @State private var midiNumber = "36"
    @State private var midiValue = "127"
    @State private var midiChannel = "1"
    @State private var testResult: DeviceCommandDispatcher.Status?
    @State private var testing = false

    private var devices: [ExternalDevice] { environment.settings.value.externalDevices }
    private var device: ExternalDevice? { devices.first { $0.id == deviceID } ?? devices.first }

    private var command: DeviceCommand? {
        guard let device else { return nil }
        switch device.link {
        case .pjlink:
            return .pjlink(pjlink)
        case .osc:
            guard let values = Self.oscArguments(arguments) else { return nil }
            return DeviceCommand.osc(OSCMessage(address, values)).validated
        case .midi:
            guard let number = UInt8(midiNumber), number <= 127, let value = UInt8(midiValue), value <= 127,
                let channel = UInt8(midiChannel), (1...16).contains(channel)
            else { return nil }
            return .midi(MIDIOutMessage(midiKind, channel: channel - 1, number: number, value: value))
        case .grandMA2:
            // TL.13: ô soạn lệnh grandMA2 làm sau khi mẫu được duyệt.
            return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "Gửi lệnh ra thiết bị").font(Typography.blockTitle).foregroundStyle(Palette.text)
            field("Thiết bị") {
                Picker(
                    selection: Binding(
                        get: { device?.id },
                        set: {
                            deviceID = $0
                            testResult = nil
                        })
                ) {
                    ForEach(devices) { device in
                        Text(verbatim: "\(device.name) · \(ExternalDeviceText.kind(device.link))").tag(
                            Optional(device.id))
                    }
                } label: {
                    Text(verbatim: "Thiết bị")
                }
                .labelsHidden()
            }
            switch device?.link {
            case .pjlink:
                pjlinkFields
            case .osc:
                oscFields
            case .midi:
                midiFields
            case .grandMA2, nil:
                EmptyView()
            }
            if let testResult {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: testResult.ok ? "checkmark" : "exclamationmark.triangle")
                        .foregroundStyle(testResult.ok ? Palette.ok : Palette.late)
                    Text(verbatim: testResult.text).font(Typography.caption).foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(testing ? "Đang gửi…" : "Gửi thử") {
                    guard let device, let command else { return }
                    testing = true
                    Task {
                        testResult = await environment.devices.test(device, command: command)
                        testing = false
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(command == nil || testing)
                Button("Huỷ", action: onClose).buttonStyle(ControlButtonStyle(small: true))
                    .keyboardShortcut(.cancelAction)
                Button("Thêm") {
                    guard let device, let command else { return }
                    onAdd(.sendDeviceCommand(device: device.id, command))
                    onClose()
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                .keyboardShortcut(.defaultAction)
                .disabled(command == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Palette.bgOverlay)
    }

    // MARK: - Từng loại

    private var pjlinkFields: some View {
        VStack(alignment: .leading, spacing: 6) {
            field("Lệnh") {
                HStack(spacing: 6) {
                    ForEach(Self.pjlinkOptions, id: \.1) { option in
                        Button {
                            pjlink = option.0
                        } label: {
                            Text(verbatim: option.1)
                                .font(Typography.caption)
                                .foregroundStyle(pjlink == option.0 ? Palette.text : Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: Metrics.radius)
                                        .fill(pjlink == option.0 ? Palette.accentSoft : Palette.bgRaised)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: Metrics.radius)
                                        .strokeBorder(pjlink == option.0 ? Palette.accent : Palette.lineStrong))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            note("Máy chiếu cần 20 đến 40 giây để sáng. Nên đặt lệnh Bật ở mục trước một mục.")
        }
    }

    private var oscFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            field("Địa chỉ OSC") {
                TextField("", text: $address, prompt: Text(verbatim: "/ch/25/mix/on"))
                    .textFieldStyle(.roundedBorder)
                    .font(Typography.number)
            }
            field("Tham số") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach($arguments) { $argument in
                        HStack(spacing: 6) {
                            Picker(selection: $argument.kind) {
                                ForEach(ArgumentKind.allCases) { Text(verbatim: $0.title).tag($0) }
                            } label: {
                                Text(verbatim: "Kiểu")
                            }
                            .labelsHidden()
                            .frame(width: 100)
                            TextField("", text: $argument.text)
                                .textFieldStyle(.roundedBorder)
                                .font(Typography.number)
                            IconButton(systemImage: "xmark", label: "Bỏ tham số", small: true) {
                                arguments.removeAll { $0.id == argument.id }
                            }
                        }
                    }
                    if arguments.count < DeviceCommand.maxOSCArguments {
                        Button {
                            arguments.append(ArgumentDraft())
                        } label: {
                            Label("Thêm tham số", systemImage: "plus")
                        }
                        .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                    }
                }
            }
            note("Ví dụ: tắt kênh 25 (tiếng clip) khi vào mục Giảng. Tra địa chỉ trong tài liệu OSC của thiết bị.")
        }
    }

    private var midiFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            field("Loại tin") {
                Picker(selection: $midiKind) {
                    Text(verbatim: "Nốt").tag(MIDITrigger.Kind.note)
                    Text(verbatim: "CC").tag(MIDITrigger.Kind.controlChange)
                    Text(verbatim: "Đổi chương trình").tag(MIDITrigger.Kind.programChange)
                } label: {
                    Text(verbatim: "Loại tin")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
            HStack(spacing: 10) {
                field("Số (0–127)") { numberField($midiNumber) }
                if midiKind != .programChange {
                    field("Giá trị (0–127)") { numberField($midiValue) }
                }
                field("Kênh (1–16)") { numberField($midiChannel) }
            }
        }
    }

    // MARK: - Phụ

    private func numberField(_ text: Binding<String>) -> some View {
        TextField("", text: text).textFieldStyle(.roundedBorder).font(Typography.number).frame(width: 80)
    }

    private func field<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(Typography.caption).foregroundStyle(Palette.text2)
            content()
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 11)).foregroundStyle(Palette.text3)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Tham số OSC từ ô nhập; `nil` khi một ô sai kiểu.
    static func oscArguments(_ drafts: [ArgumentDraft]) -> [OSCArgument]? {
        var values: [OSCArgument] = []
        for draft in drafts {
            let text = draft.text.trimmingCharacters(in: .whitespaces)
            switch draft.kind {
            case .int:
                guard let value = Int32(text) else { return nil }
                values.append(.int(value))
            case .float:
                guard let value = Float(text.replacingOccurrences(of: ",", with: ".")), value.isFinite else {
                    return nil
                }
                values.append(.float(value))
            case .string:
                values.append(.string(draft.text))
            case .bool:
                switch text.lowercased() {
                case "1", "đúng", "true", "t", "bật": values.append(.bool(true))
                case "0", "sai", "false", "f", "tắt": values.append(.bool(false))
                default: return nil
                }
            }
        }
        return values
    }
}
