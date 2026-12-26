import AppKit
import CoreModel
import SwiftUI

/// Cài đặt › Ghi hình (TG.1 PR 3, mẫu `design/recording.html` trạng thái "settings"): ghi gì, lưu vào đâu, chất
/// lượng, tiếng. Đổi cài đặt khi đang ghi chỉ có hiệu lực ở lần ghi sau (riêng thư mục: ở phần kế tiếp).
struct RecordingSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var inputs: [AudioInputDevice] = []
    /// Đọc từ bộ ghi mỗi lần vẽ (không đụng ổ, Z3): chỗ trống tự cập nhật khi lần đọc nền xong.
    private var prospect: RecordingProspect? { environment.recording.prospect() }

    var body: some View {
        SettingsPage {
            SectionHeader(title: "Ghi gì", systemImage: "record.circle", detail: "Chọn hình nào được ghi.") {
                EmptyView()
            }
            SettingsGroup {
                SettingsRow(
                    title: "Hình",
                    detail:
                        String(
                            localized:
                                "Hình gửi Zoom: camera kèm lời ở dải dưới, đúng như người dự Zoom thấy. Màn LED: đúng hình chiếu trong hội trường."
                        )
                ) {
                    Picker(selection: binding(\.target)) {
                        Text("Hình gửi Zoom").tag(OutputTarget.broadcast)
                        Text("Màn LED").tag(OutputTarget.program)
                    } label: {
                        Text("Hình")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 240)
                }
                SettingsRow(
                    title: "Cỡ hình", detail: String(localized: "Luôn 1920 × 1080, kể cả khi màn LED là 4K."),
                    showsDivider: false
                ) {
                    Text(verbatim: "1920 × 1080").font(Typography.number).foregroundStyle(Palette.text2)
                }
            }
            SectionHeader(
                title: "Lưu vào", systemImage: "folder",
                detail: "Tên tệp theo ngày, giờ và tên chương trình, không bao giờ ghi đè."
            ) { EmptyView() }
            SettingsGroup {
                SettingsRow(title: "Thư mục", detail: prospect.map { RecordingFormat.path($0.folder) }) {
                    HStack(spacing: 8) {
                        Button {
                            environment.recording.revealInFinder([])
                        } label: {
                            Label {
                                Text("Mở thư mục ghi")
                            } icon: {
                                Image(systemName: "folder")
                            }
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                        Button("Đổi thư mục…") { chooseFolder() }
                            .buttonStyle(ControlButtonStyle(small: true))
                        if settings.folderPath != nil {
                            Button("Mặc định") { update { $0.folderPath = nil } }
                                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                        }
                    }
                }
                SettingsRow(title: "Còn trống", detail: prospect?.volume) {
                    Text(verbatim: spaceText)
                        .font(Typography.number)
                        .foregroundStyle(Palette.text)
                }
                SettingsRow(
                    title: "Tên tệp",
                    detail: String(localized: "Theo ngày, giờ và tên chương trình. Không bao giờ ghi đè."),
                    showsDivider: false
                ) {
                    Text(verbatim: prospect?.fileName ?? "")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 300, alignment: .trailing)
                }
            }
            if isNetworkFolder {
                note(
                    String(
                        localized:
                            "Ghi thẳng lên ổ mạng dễ rớt khung khi mạng chậm. Nên ghi vào ổ trong rồi chép sang NAS sau buổi nhóm."
                    ),
                    warn: true)
            }
            note(
                String(
                    localized:
                        "Ổ ghi bị rút hoặc lỗi: Hệ thống ghi tiếp phần 2 vào ~/Movies/TrinhChieu trong vòng 2 giây. Còn dưới 15 phút thì báo vàng; dưới 2 GB thì dừng ghi sạch."
                ),
                warn: false)
            SectionHeader(
                title: "Chất lượng", systemImage: "gauge.with.dots.needle.67percent",
                detail: "Mã hoá và tần số khung hình."
            ) { EmptyView() }
            SettingsGroup {
                SettingsRow(
                    title: "Mã hoá",
                    detail:
                        String(
                            localized:
                                "H.264 mở và dựng được ở mọi máy, khoảng 5,5 GB mỗi giờ. HEVC khoảng 3,7 GB mỗi giờ, máy cũ có thể không mở được."
                        )
                ) {
                    Picker(selection: binding(\.codec)) {
                        Text(verbatim: "H.264").tag(RecordingSettings.Codec.h264)
                        Text(verbatim: "HEVC").tag(RecordingSettings.Codec.hevc)
                    } label: {
                        Text("Mã hoá")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 160)
                }
                SettingsRow(
                    title: "Tần số",
                    detail: String(localized: "Chọn 25 khi camera để hệ 25 hoặc 50 khung, để hình không giật."),
                    showsDivider: false
                ) {
                    Picker(selection: binding(\.frameRate)) {
                        Text(verbatim: "30 k/g").tag(30)
                        Text(verbatim: "25 k/g").tag(25)
                    } label: {
                        Text("Tần số")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 160)
                }
            }
            SectionHeader(title: "Tiếng", systemImage: "mic", detail: "Nguồn tiếng cho bản ghi.") { EmptyView() }
            SettingsGroup {
                SettingsRow(
                    title: "Nguồn tiếng",
                    detail: ownAudio
                        ? String(localized: "Lấy riêng một cặp kênh khác tiếng gửi Zoom.")
                        : String(
                            localized:
                                "Lấy chung bộ thu \u{201C}Tiếng gửi lên Zoom\u{201D}: không phải cấu hình hai lần.")
                ) {
                    Picker(selection: audioKind) {
                        Text(verbatim: sameAsZoomTitle).tag(AudioKind.sameAsZoom)
                        Text("Thiết bị và cặp kênh riêng").tag(AudioKind.own)
                        Text("Không ghi tiếng").tag(AudioKind.none)
                    } label: {
                        Text("Nguồn tiếng")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                if case .device(let uid, let first) = settings.audio {
                    SettingsRow(title: "Thiết bị") {
                        Picker(selection: ownDevice) {
                            if !inputs.contains(where: { $0.uniqueID == uid }) {
                                Text(verbatim: UIText.s("%@ (đang không cắm)", "\(uid)")).tag(uid)
                            }
                            ForEach(inputs) { device in
                                Text(verbatim: device.name).tag(device.uniqueID)
                            }
                        } label: {
                            Text("Thiết bị")
                        }
                        .labelsHidden()
                        .frame(width: SettingsMetrics.controlWidth)
                    }
                    SettingsRow(
                        title: "Kênh",
                        detail: String(localized: "Bus riêng cho bản ghi, ví dụ có thêm micrô hội chúng.")
                    ) {
                        Picker(selection: ownChannel) {
                            // Cài đặt ghi đếm kênh từ 1; `ChannelPair` đếm từ 0.
                            ForEach(ChannelPair.all(channelCount: channelCount(of: uid)).map(\.first), id: \.self) {
                                Text(verbatim: UIText.s("Kênh %@", "\(ChannelPair(first: $0).title)")).tag($0 + 1)
                            }
                            if !ChannelPair.all(channelCount: channelCount(of: uid)).map(\.first).contains(first - 1) {
                                Text(verbatim: UIText.s("Kênh %@", "\(ChannelPair(first: max(0, first - 1)).title)"))
                                    .tag(first)
                            }
                        } label: {
                            Text("Kênh")
                        }
                        .labelsHidden()
                        .frame(width: SettingsMetrics.controlWidth)
                    }
                }
                SettingsRow(
                    title: "Bù trễ tiếng",
                    detail: String(
                        localized:
                            "Tiếng nghe sớm hơn môi người nói thì tăng. Camera qua card thu thường cần 40 đến 120 ms."),
                    showsDivider: false
                ) {
                    HStack(spacing: 6) {
                        TextField(value: binding(\.audioOffsetMilliseconds), format: .number) {
                            Text("Bù trễ tiếng")
                        }
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 64)
                        Text(verbatim: "ms").font(Typography.caption).foregroundStyle(Palette.text3)
                    }
                }
            }
            if environment.recording.isActive {
                note(String(localized: "Đang ghi: thay đổi ở đây có hiệu lực từ lần ghi sau."), warn: false)
            }
        }
        .onAppear(perform: refresh)
        .onChange(of: settings) { _, _ in refresh() }
    }

    // MARK: - Dữ liệu

    private var settings: RecordingSettings { environment.settings.value.recording }

    private func update(_ change: (inout RecordingSettings) -> Void) {
        var value = environment.settings.value.recording
        change(&value)
        // Kẹp lại qua init để giữ các bất biến (tần số, bù trễ, đường dẫn rỗng).
        environment.settings.value.recording = RecordingSettings(
            target: value.target, frameRate: value.frameRate, codec: value.codec, folderPath: value.folderPath,
            audio: value.audio, audioOffsetMilliseconds: value.audioOffsetMilliseconds)
    }

    private func binding<Value>(_ path: WritableKeyPath<RecordingSettings, Value>) -> Binding<Value> {
        Binding(get: { settings[keyPath: path] }, set: { value in update { $0[keyPath: path] = value } })
    }

    private func refresh() {
        inputs = AudioDevices.inputs()
    }

    private var spaceText: String {
        guard let prospect, let free = prospect.freeBytes else { return String(localized: "Không đọc được") }
        let hours =
            prospect.minutesLeft.map { UIText.s(" · khoảng %@", "\(RecordingFormat.hoursLeft(minutes: $0))") } ?? ""
        return RecordingFormat.bytes(free) + hours
    }

    /// Đọc từ bản chụp ổ của bộ ghi (đọc ở nền): hỏi ổ ngay khi vẽ làm cả app đứng khi ổ mạng treo (dò lỗi 25/12, E10).
    private var isNetworkFolder: Bool {
        prospect?.isNetworkFolder ?? false
    }

    // MARK: - Tiếng

    private enum AudioKind: Hashable {
        case sameAsZoom, own, none
    }

    private var ownAudio: Bool {
        if case .device = settings.audio { return true }
        return false
    }

    private var sameAsZoomTitle: String {
        let route = environment.zoomSend.audioCapture.route
        guard let uid = route.deviceUID else { return String(localized: "Giống tiếng gửi Zoom · chưa chọn") }
        let name = inputs.first { $0.uniqueID == uid }?.name ?? "đang không cắm"
        return UIText.s("Giống tiếng gửi Zoom · %@ %@", "\(name)", "\(ChannelPair(first: route.firstChannel).title)")
    }

    private var audioKind: Binding<AudioKind> {
        Binding(
            get: {
                switch settings.audio {
                case .sameAsZoomSend: .sameAsZoom
                case .device: .own
                case .none: .none
                }
            },
            set: { kind in
                update {
                    switch kind {
                    case .sameAsZoom: $0.audio = .sameAsZoomSend
                    case .none: $0.audio = .none
                    case .own:
                        // Bắt đầu từ đúng đường tiếng gửi Zoom để chỉ phải đổi kênh.
                        let route = environment.zoomSend.audioCapture.route
                        let uid = route.deviceUID ?? inputs.first?.uniqueID ?? ""
                        $0.audio = .device(uid: uid, firstChannel: route.firstChannel + 1)
                    }
                }
            })
    }

    private var ownDevice: Binding<String> {
        Binding(
            get: {
                if case .device(let uid, _) = settings.audio { return uid }
                return ""
            },
            set: { uid in
                update {
                    if case .device(_, let first) = $0.audio { $0.audio = .device(uid: uid, firstChannel: first) }
                }
            })
    }

    private var ownChannel: Binding<Int> {
        Binding(
            get: {
                if case .device(_, let first) = settings.audio { return first }
                return 1
            },
            set: { first in
                update {
                    if case .device(let uid, _) = $0.audio { $0.audio = .device(uid: uid, firstChannel: first) }
                }
            })
    }

    private func channelCount(of uid: String) -> Int {
        inputs.first { $0.uniqueID == uid }?.channelCount ?? 2
    }

    // MARK: - Thư mục

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Chọn")
        panel.message = String(localized: "Chọn thư mục lưu bản ghi hình")
        panel.directoryURL = prospect?.folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        update { $0.folderPath = url.path }
    }

    private func note(_ text: String, warn: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: warn ? "exclamationmark.triangle.fill" : "externaldrive")
                .font(.system(size: 11))
                .foregroundStyle(warn ? Palette.late : Palette.text3)
            Text(verbatim: text)
                .font(Typography.caption)
                .foregroundStyle(warn ? Palette.late : Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
