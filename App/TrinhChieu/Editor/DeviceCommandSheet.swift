import ControlLink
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
            case .int: return String(localized: "Số nguyên")
            case .float: return String(localized: "Số thực")
            case .string: return String(localized: "Chữ")
            case .bool: return String(localized: "Đúng / Sai")
            }
        }
    }

    struct ArgumentDraft: Identifiable, Equatable {
        let id = UUID()
        var kind = ArgumentKind.int
        var text = "0"
    }

    /// Loại lệnh grandMA2 (mẫu `design/grandma2-midi.html` trạng thái `ma2-cmd`).
    enum MA2Kind: String, CaseIterable, Identifiable {
        case go, goBack, off, gotoCue, fader, macro, raw
        var id: String { rawValue }
        var title: String {
            switch self {
            case .go: return String(localized: "Chạy (Go)")
            case .goBack: return String(localized: "Lùi (GoBack)")
            case .off: return String(localized: "Tắt (Off)")
            case .gotoCue: return String(localized: "Tới cue")
            case .fader: return String(localized: "Đặt fader")
            case .macro: return "Macro"
            case .raw: return String(localized: "Gõ lệnh")
            }
        }
        var needsExecutor: Bool { ![.macro, .raw].contains(self) }
    }

    static let pjlinkOptions: [(PJLinkCommand, String)] = [
        (.powerOn, String(localized: "Bật")), (.powerOff, String(localized: "Tắt")),
        (.shutter(true), String(localized: "Che hình")), (.shutter(false), String(localized: "Bỏ che")),
    ]

    @State private var deviceID: UUID?
    @State private var pjlink = PJLinkCommand.powerOn
    @State private var address = ""
    @State private var arguments: [ArgumentDraft] = []
    @State private var midiKind = MIDITrigger.Kind.note
    @State private var midiNumber = "36"
    @State private var midiValue = "127"
    @State private var midiChannel = "1"
    @State private var ma2Kind = MA2Kind.gotoCue
    @State private var ma2Executor = "1.1"
    @State private var ma2Value = "1"
    @State private var ma2Line = ""
    @State private var testResult: DeviceCommandDispatcher.Status?
    @State private var testing = false
    /// Camera PTZ: số vị trí nhớ cần gọi; `nil` là Về giữa.
    @State private var ptzPreset: Int?
    /// P20: đã chọn sẵn vị trí đầu cho camera này chưa (chỉ chọn sẵn một lần, "Về giữa" người dùng chọn thì giữ).
    @State private var ptzDefaultedFor: UUID?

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
            return Self.ma2Command(ma2Kind, executor: ma2Executor, value: ma2Value, line: ma2Line).map {
                .grandMA2($0)
            }
        case .visca:
            return .visca(ptzPreset.map { .recallPreset($0) } ?? .home)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Gửi lệnh ra thiết bị").font(Typography.blockTitle).foregroundStyle(Palette.text)
            field(String(localized: "Thiết bị")) {
                Picker(
                    selection: Binding(
                        get: { device?.id },
                        set: {
                            deviceID = $0
                            testResult = nil
                            // P20: đổi camera thì bỏ số vị trí của camera cũ, chọn lại theo camera mới.
                            ptzDefaultedFor = nil
                            ptzPreset = nil
                        })
                ) {
                    ForEach(devices) { device in
                        Text(verbatim: "\(device.name) · \(ExternalDeviceText.kind(device.link))").tag(
                            Optional(device.id))
                    }
                } label: {
                    Text("Thiết bị")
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
            case .grandMA2:
                ma2Fields
            case .visca:
                ptzFields
            case nil:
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
                Button(testing ? String(localized: "Đang gửi…") : String(localized: "Gửi thử")) {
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
                Button("Thêm hành động") {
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
            field(String(localized: "Lệnh")) {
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
                        .buttonStyle(.hoverPlain)
                    }
                }
            }
            note(String(localized: "Máy chiếu cần 20 đến 40 giây để sáng. Nên đặt lệnh Bật ở mục trước một mục."))
        }
    }

    private var oscFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            field(String(localized: "Địa chỉ OSC")) {
                TextField("", text: $address, prompt: Text(verbatim: "/ch/25/mix/on"))
                    .textFieldStyle(EditorFieldStyle())
                    .font(Typography.number)
            }
            field(String(localized: "Tham số")) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach($arguments) { $argument in
                        HStack(spacing: 6) {
                            Picker(selection: $argument.kind) {
                                ForEach(ArgumentKind.allCases) { Text(verbatim: $0.title).tag($0) }
                            } label: {
                                Text("Kiểu")
                            }
                            .labelsHidden()
                            .frame(width: 100)
                            TextField("", text: $argument.text)
                                .textFieldStyle(EditorFieldStyle())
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
            note(
                String(
                    localized:
                        "Ví dụ: tắt kênh 25 (tiếng clip) khi vào mục Giảng. Tra địa chỉ trong tài liệu OSC của thiết bị."
                ))
        }
    }

    /// Camera PTZ (TV.4 mục 4, mẫu `design/ptz.html` mục 4): gọi một vị trí nhớ hay Về giữa.
    private var ptzFields: some View {
        let presets = device?.ptzPresets ?? []
        return field(String(localized: "Lệnh camera")) {
            VStack(alignment: .leading, spacing: 4) {
                Picker(selection: $ptzPreset) {
                    ForEach(presets) { preset in
                        Text(verbatim: preset.name).tag(Int?.some(preset.number))
                    }
                    Text("Về giữa").tag(Int?.none)
                } label: {
                    Text("Vị trí nhớ")
                }
                .labelsHidden()
                .onAppear {
                    guard let id = device?.id, ptzDefaultedFor != id else { return }
                    ptzDefaultedFor = id
                    if ptzPreset == nil || !presets.contains(where: { $0.number == ptzPreset }) {
                        ptzPreset = presets.first?.number
                    }
                }
                .onChange(of: device?.id) { _, id in
                    guard let id, ptzDefaultedFor != id else { return }
                    ptzDefaultedFor = id
                    ptzPreset = presets.isEmpty ? nil : (device?.ptzPresets.first?.number)
                }
                if presets.isEmpty {
                    Text("Camera chưa có vị trí nhớ. Lưu ở bảng Điều khiển camera (ngăn Nguồn vào).")
                        .font(Typography.caption).foregroundStyle(Palette.text3)
                }
            }
        }
    }

    private var ma2Fields: some View {
        VStack(alignment: .leading, spacing: 8) {
            field(String(localized: "Lệnh")) {
                ChipFlow(spacing: 6) {
                    ForEach(MA2Kind.allCases) { kind in
                        Button {
                            ma2Kind = kind
                            if kind == .fader, Double(ma2Value) == nil || ma2Value == "1" { ma2Value = "100" }
                            if kind == .gotoCue || kind == .macro, ma2Value == "100" { ma2Value = "1" }
                        } label: {
                            Text(verbatim: kind.title)
                                .font(Typography.caption)
                                .foregroundStyle(ma2Kind == kind ? Palette.text : Palette.text2)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: Metrics.radius)
                                        .fill(ma2Kind == kind ? Palette.accentSoft : Palette.bgRaised)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: Metrics.radius)
                                        .strokeBorder(ma2Kind == kind ? Palette.accent : Palette.lineStrong))
                        }
                        .buttonStyle(.hoverPlain)
                    }
                }
            }
            if ma2Kind == .raw {
                field(String(localized: "Dòng lệnh (một dòng, như gõ trên MA2)")) {
                    TextField("", text: $ma2Line, prompt: Text(verbatim: "Go Sequence 3 Cue 2"))
                        .textFieldStyle(EditorFieldStyle())
                        .font(Typography.number)
                }
            } else {
                HStack(spacing: 10) {
                    if ma2Kind.needsExecutor {
                        field(String(localized: "Executor (trang.số)")) {
                            TextField("", text: $ma2Executor).textFieldStyle(EditorFieldStyle()).font(Typography.number)
                        }
                    }
                    switch ma2Kind {
                    case .gotoCue: field("Cue") { valueField }
                    case .fader: field("Mức (%)") { valueField }
                    case .macro: field(String(localized: "Số macro")) { valueField }
                    default: EmptyView()
                    }
                }
            }
            field(String(localized: "Hệ thống sẽ gửi")) {
                HStack(spacing: 6) {
                    Text(verbatim: "[Channel]>").foregroundStyle(Palette.text3)
                    Text(verbatim: command.flatMap(\.ma2Text) ?? String(localized: "lệnh chưa đủ"))
                        .foregroundStyle(command == nil ? Palette.late : Palette.text)
                    Spacer(minLength: 0)
                }
                .font(Typography.number)
                .padding(.horizontal, 10)
                .frame(minHeight: 32)
                .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgStage))
                .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line))
            }
            note(String(localized: "Gửi thử chạy lệnh thật trên MA2. Tập dượt không gửi lệnh."))
        }
    }

    private var valueField: some View {
        TextField("", text: $ma2Value).textFieldStyle(EditorFieldStyle()).font(Typography.number)
    }

    private var midiFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            field(String(localized: "Loại tin")) {
                Picker(selection: $midiKind) {
                    Text("Nốt").tag(MIDITrigger.Kind.note)
                    Text(verbatim: "CC").tag(MIDITrigger.Kind.controlChange)
                    Text("Đổi chương trình").tag(MIDITrigger.Kind.programChange)
                } label: {
                    Text("Loại tin")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
            HStack(spacing: 10) {
                field(String(localized: "Số (0–127)")) { numberField($midiNumber) }
                if midiKind != .programChange {
                    field(String(localized: "Giá trị (0–127)")) { numberField($midiValue) }
                }
                field(String(localized: "Kênh (1–16)")) { numberField($midiChannel) }
            }
        }
    }

    // MARK: - Phụ

    private func numberField(_ text: Binding<String>) -> some View {
        TextField("", text: text).textFieldStyle(EditorFieldStyle()).font(Typography.number).frame(width: 80)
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

    /// Lệnh grandMA2 từ ô nhập; `nil` khi executor, số hay dòng lệnh không hợp lệ.
    static func ma2Command(_ kind: MA2Kind, executor: String, value: String, line: String) -> GrandMA2Command? {
        let number = Double(value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        let command: GrandMA2Command?
        if kind == .raw {
            command = .raw(line)
        } else if kind == .macro {
            command = number.flatMap { $0 == $0.rounded() ? .macro(Int($0)) : nil }
        } else {
            guard let executor = GrandMA2Command.Executor(parsing: executor) else { return nil }
            switch kind {
            case .go: command = .go(executor)
            case .goBack: command = .goBack(executor)
            case .off: command = .off(executor)
            case .gotoCue: command = number.map { .gotoCue(cue: $0, executor) }
            case .fader: command = number.map { .fader(executor, percent: $0) }
            case .macro, .raw: command = nil
            }
        }
        return command?.validated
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

extension DeviceCommand {
    /// Dòng lệnh grandMA2 (ô "Hệ thống sẽ gửi"); `nil` với loại khác.
    fileprivate var ma2Text: String? {
        if case .grandMA2(let command) = self { return command.text }
        return nil
    }
}
