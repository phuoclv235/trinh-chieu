import AppKit
import CoreModel
import LibraryStore
import SwiftUI

/// Cài đặt > Âm thanh: thiết bị ra cho âm thanh media.
struct AudioSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var devices: [AudioOutputDevice] = []

    var body: some View {
        SettingsPage {
            SectionHeader(
                title: "Tiếng media", systemImage: "speaker.wave.2", detail: "Tiếng video, Clip và tệp âm thanh.")
            SettingsGroup {
                SettingsRow(
                    title: "Output device",
                    detail: String(localized: "Sound of videos and audio files goes to this device."),
                    showsDivider: true
                ) {
                    Picker(selection: selection) {
                        Text("Follow system").tag(String?.none)
                        if let missing = missingDevice {
                            Text(String(format: String(localized: "%@ (not connected)"), missing))
                                .tag(String?.some(missing))
                        }
                        ForEach(devices) { device in
                            Text(verbatim: device.name).tag(String?.some(device.uniqueID))
                        }
                    } label: {
                        Text("Output device")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                SettingsRow(title: "Kênh", detail: clipChannelDetail, showsDivider: false) {
                    Picker(selection: clipChannel) {
                        ForEach(ChannelPair.all(channelCount: clipChannelCount).map(\.first), id: \.self) { first in
                            Text(verbatim: UIText.s("Kênh %@", "\(ChannelPair(first: first).title)")).tag(first)
                        }
                    } label: {
                        Text("Kênh")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
            }
            SectionHeader(
                title: "Tiếng Zoom về", systemImage: "headphones", detail: "Tiếng người dự Zoom ra hội trường.")
            SettingsGroup {
                SettingsRow(
                    title: "Thiết bị",
                    detail:
                        String(
                            localized:
                                "Tiếng người dự trong phòng Zoom (bật, tắt ở ô Zoom). Chọn bàn trộn để khỏi cần dây 3.5."
                        )
                ) {
                    Picker(selection: zoomDevice) {
                        Text("Theo thiết bị media").tag(String?.none)
                        if let missing = missingZoomDevice {
                            Text(verbatim: UIText.s("%@ (đang không cắm)", "\(missing)")).tag(String?.some(missing))
                        }
                        ForEach(devices) { device in
                            Text(verbatim: device.name).tag(String?.some(device.uniqueID))
                        }
                    } label: {
                        Text("Thiết bị")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                SettingsRow(
                    title: "Kênh",
                    detail: String(localized: "Cặp kênh về bàn trộn (ví dụ Wing USB 27–28); gửi và về được cùng số."),
                    showsDivider: false
                ) {
                    Picker(selection: zoomChannel) {
                        ForEach(ChannelPair.all(channelCount: zoomChannelCount).map(\.first), id: \.self) { first in
                            Text(verbatim: UIText.s("Kênh %@", "\(ChannelPair(first: first).title)")).tag(first)
                        }
                    } label: {
                        Text("Kênh")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
            }
            SectionHeader(
                title: "Tiếng gửi lên Zoom", systemImage: "mic", detail: "Tiếng hội trường gửi cho người dự Zoom.")
            SettingsGroup {
                SettingsRow(
                    title: "Thiết bị",
                    detail:
                        String(
                            localized:
                                "Gửi cùng hình khi bật \"Gửi lên phòng\". Dùng bus không có tiếng Zoom về để khỏi vọng."
                        )
                ) {
                    Picker(selection: sendDevice) {
                        Text("Không gửi tiếng").tag(String?.none)
                        if let missing = missingSendDevice {
                            Text(verbatim: UIText.s("%@ (đang không cắm)", "\(missing)")).tag(String?.some(missing))
                        }
                        ForEach(inputs) { device in
                            Text(verbatim: device.name).tag(String?.some(device.uniqueID))
                        }
                    } label: {
                        Text("Thiết bị")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                SettingsRow(
                    title: "Kênh",
                    detail: String(
                        localized: "Cặp kênh mang tiếng hội trường (ví dụ Wing USB 25–26), gửi stereo khi Zoom nhận.")
                ) {
                    Picker(selection: sendChannel) {
                        ForEach(ChannelPair.all(channelCount: sendChannelCount).map(\.first), id: \.self) { first in
                            Text(verbatim: UIText.s("Kênh %@", "\(ChannelPair(first: first).title)")).tag(first)
                        }
                    } label: {
                        Text("Kênh")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                    .disabled(sendRoute.deviceUID == nil)
                }
                // Phuoc 2026-12-19: "Tiếng trên zoom hi end hi quality luôn" → chọn công tắc, mặc định tắt.
                SettingsRow(
                    title: "Khử vọng",
                    detail:
                        String(
                            localized:
                                "Tắt cho tiếng nhạc trung thực nhất. Chỉ bật khi người trong phòng Zoom nghe vọng tiếng của họ."
                        ),
                    showsDivider: false
                ) {
                    Toggle(isOn: echoCancellation) {
                        Text("Khử vọng")
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(sendRoute.deviceUID == nil)
                }
            }
        }
        .onAppear {
            devices = AudioDevices.outputs()
            inputs = AudioDevices.inputs()
            zoomRoute = environment.zoomAudio.route
            sendRoute = environment.zoomSend.audioCapture.route
        }
    }

    @State private var inputs: [AudioInputDevice] = []
    @State private var sendRoute: (deviceUID: String?, firstChannel: Int) = (nil, 0)

    private var sendDevice: Binding<String?> {
        Binding(
            get: { sendRoute.deviceUID },
            set: { uid in
                inputs = AudioDevices.inputs()
                // Giữ cặp kênh đã chọn khi đổi thiết bị (Phuoc 2026-12-11, đang live): thiết bị mới ít kênh hơn
                // thì bộ thu tự lùi về kênh 1–2, không phải chọn lại kênh mỗi lần cắm lại hay đổi thiết bị.
                sendRoute = (uid, sendRoute.firstChannel)
                environment.zoomSend.audioCapture.setRoute(deviceUID: uid, firstChannel: sendRoute.firstChannel)
                environment.zoomSend.update()
            }
        )
    }

    private var echoCancellation: Binding<Bool> {
        Binding(
            get: { environment.zoomSend.echoCancellation },
            set: { environment.zoomSend.setEchoCancellation($0) }
        )
    }

    private var sendChannel: Binding<Int> {
        Binding(
            get: { sendRoute.firstChannel },
            set: { first in
                sendRoute.firstChannel = first
                environment.zoomSend.audioCapture.setRoute(deviceUID: sendRoute.deviceUID, firstChannel: first)
            }
        )
    }

    private var sendChannelCount: Int {
        let count = inputs.first { $0.uniqueID == sendRoute.deviceUID }?.channelCount ?? 2
        return max(count, sendRoute.firstChannel + 2, 2)
    }

    private var missingSendDevice: String? {
        guard let uid = sendRoute.deviceUID else { return nil }
        return inputs.contains { $0.uniqueID == uid } ? nil : uid
    }

    @State private var zoomRoute: (deviceUID: String?, firstChannel: Int) = (nil, 0)

    private var zoomDevice: Binding<String?> {
        Binding(
            get: { zoomRoute.deviceUID },
            set: { uid in
                devices = AudioDevices.outputs()
                // Giữ cặp kênh đã chọn khi đổi thiết bị; thiết bị ít kênh hơn thì bộ phát tự lùi về kênh 1–2.
                zoomRoute = (uid, zoomRoute.firstChannel)
                environment.zoomAudio.setRoute(deviceUID: uid, firstChannel: zoomRoute.firstChannel)
            }
        )
    }

    private var zoomChannel: Binding<Int> {
        Binding(
            get: { zoomRoute.firstChannel },
            set: { first in
                zoomRoute.firstChannel = first
                environment.zoomAudio.setRoute(deviceUID: zoomRoute.deviceUID, firstChannel: first)
            }
        )
    }

    /// Số kênh ra của thiết bị tiếng Zoom (riêng, hoặc của media, hoặc mặc định), tối thiểu 2.
    private var zoomChannelCount: Int {
        let uid = zoomRoute.deviceUID ?? environment.settings.value.audioOutputDeviceID
        let count: Int
        if let uid {
            count = devices.first { $0.uniqueID == uid }?.channelCount ?? 0
        } else {
            count = AudioDevices.defaultOutputID().map(AudioDevices.outputChannelCount) ?? 2
        }
        return max(count, zoomRoute.firstChannel + 2, 2)
    }

    private var missingZoomDevice: String? {
        guard let uid = zoomRoute.deviceUID else { return nil }
        return devices.contains { $0.uniqueID == uid } ? nil : uid
    }

    // MARK: - Cặp kênh tiếng clip (TK.1, mẫu `design/recording.html` trạng thái `audio`, `audio-2ch`)

    private var clipChannel: Binding<Int> {
        Binding(
            get: { environment.settings.value.clipAudioPair?.first ?? 0 },
            set: { environment.setClipAudioPair(ChannelPair(first: $0)) }
        )
    }

    /// Số kênh ra của thiết bị tiếng media đang chọn; đủ chỗ cho cặp đã lưu để không mất lựa chọn khi thiết bị vắng.
    private var clipChannelCount: Int {
        max(clipDeviceChannels ?? 2, (environment.settings.value.clipAudioPair?.first ?? 0) + 2, 2)
    }

    /// Số kênh của thiết bị đã chọn khi đang cắm; `nil` khi theo hệ thống hoặc đang vắng.
    private var clipDeviceChannels: Int? {
        let count: Int?
        if let uid = environment.settings.value.audioOutputDeviceID {
            count = devices.first { $0.uniqueID == uid }?.channelCount
        } else {
            count = AudioDevices.defaultOutputID().map(AudioDevices.outputChannelCount)
        }
        // 0 là không đọc được: coi như chưa biết, không báo "chỉ có 0 kênh".
        return count.flatMap { $0 > 0 ? $0 : nil }
    }

    private var clipChannelDetail: String {
        let saved = environment.settings.value.clipAudioPair ?? ChannelPair(first: 0)
        if saved.first > 0, let count = clipDeviceChannels, !saved.isAvailable(channelCount: count) {
            return UIText.s(
                """
                Đã lưu Kênh %@, loa này chỉ có %@ kênh: đang phát ra 1–2. Cắm lại bàn trộn là tự về %@.
                """, "\(saved.title)", "\(count)", "\(saved.title)")
        }
        return String(
            localized:
                "Cặp kênh vào bàn trộn, ví dụ Wing USB 3–4 về kênh \u{201C}RETURN\u{201D}. Âm báo của macOS vẫn ra 1–2."
        )
    }

    private var selection: Binding<String?> {
        Binding(
            get: { environment.settings.value.audioOutputDeviceID },
            set: { environment.setAudioOutputDevice($0) }
        )
    }

    /// Thiết bị đã chọn nhưng đang không cắm: vẫn giữ trong danh sách để không mất lựa chọn.
    private var missingDevice: String? {
        guard let id = environment.settings.value.audioOutputDeviceID else { return nil }
        return devices.contains { $0.uniqueID == id } ? nil : id
    }
}

/// Cài đặt > Thư viện: thư mục, chỉ mục tìm kiếm, mẫu mặc định, bản dịch mặc định.
struct LibrarySettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var errorText: String?

    var body: some View {
        SettingsPage {
            SectionHeader(
                title: "Thư mục thư viện", systemImage: "folder", detail: "Nơi lưu bài hát, trang chiếu, media.")
            SettingsGroup {
                SettingsRow(title: "Location", detail: environment.library?.root.path, showsDivider: true) {
                    HStack(spacing: 8) {
                        Button {
                            if let root = environment.library?.root {
                                FilePicker.revealInFinder(root)
                            }
                        } label: {
                            Text("Open in Finder")
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                        Button(action: changeFolder) {
                            Text("Change folder…")
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                    }
                }
                SettingsRow(
                    title: "Search index",
                    detail: environment.library?.isIndexing == true
                        ? String(localized: "Rebuilding… search keeps working meanwhile.")
                        : String(localized: "Rebuild if search results look wrong."),
                    showsDivider: false
                ) {
                    Button {
                        environment.library?.rebuildIndex()
                    } label: {
                        Text("Rebuild search index")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(environment.library == nil || environment.library?.isIndexing == true)
                }
            }
            ThemeListSection()
            SectionHeader(
                title: "Mặc định", systemImage: "book",
                detail: "Dùng khi thêm bài hoặc câu Kinh Thánh mới vào chương trình.")
            SettingsGroup {
                SettingsRow(title: "Theme for songs") {
                    themePicker(\.defaultThemeID)
                }
                SettingsRow(title: "Theme for Bible passages") {
                    themePicker(\.defaultScriptureThemeID)
                }
                SettingsRow(title: "Default Bible translation", showsDivider: false) {
                    Picker(selection: translation) {
                        if environment.translations.isEmpty {
                            Text("No translation yet").tag(String?.none)
                        }
                        ForEach(environment.translations, id: \.code) { info in
                            Text(verbatim: info.name).tag(String?.some(info.code))
                        }
                    } label: {
                        Text("Default Bible translation")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                    .disabled(environment.translations.isEmpty)
                    Button {
                        environment.chooseAndImportBible()
                    } label: {
                        Text("Thêm bản dịch…")
                    }
                    .disabled(environment.library == nil)
                }
            }
            if let errorText {
                Text(verbatim: errorText).font(Typography.caption).foregroundStyle(Palette.danger)
            }
        }
    }

    private var themes: [Theme] {
        (environment.library?.themes.values.map { $0 } ?? [])
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func themePicker(_ keyPath: WritableKeyPath<LibraryInfo, UUID?>) -> some View {
        Picker(selection: themeBinding(keyPath)) {
            ForEach(themes, id: \.id) { theme in
                Text(verbatim: theme.name).tag(UUID?.some(theme.id))
            }
        } label: {
            Text("Theme")
        }
        .labelsHidden()
        .frame(width: SettingsMetrics.controlWidth)
        .disabled(environment.library == nil)
    }

    private func themeBinding(_ keyPath: WritableKeyPath<LibraryInfo, UUID?>) -> Binding<UUID?> {
        Binding(
            get: { environment.library?.info[keyPath: keyPath] },
            set: { newValue in
                guard let library = environment.library else { return }
                var info = library.info
                info[keyPath: keyPath] = newValue
                Task {
                    do {
                        try await library.setDefaultThemes(
                            presentation: info.defaultThemeID, scripture: info.defaultScriptureThemeID)
                        errorText = nil
                    } catch {
                        errorText = String(describing: error)
                    }
                }
            }
        )
    }

    private var translation: Binding<String?> {
        Binding(
            get: { environment.settings.value.defaultTranslation },
            set: { environment.settings.value.defaultTranslation = $0 }
        )
    }

    private func changeFolder() {
        guard
            let folder = FilePicker.folder(
                message: String(localized: "Choose the library folder, or an empty folder for a new library"),
                prompt: String(localized: "Use this folder"), startingAt: environment.library?.root)
        else { return }
        if environment.isShowingOnProgram {
            let alert = NSAlert()
            alert.messageText = String(localized: "Showing on the main output. Change the library now?")
            alert.informativeText = String(localized: "The main output keeps its last picture until you go live again.")
            alert.addButton(withTitle: String(localized: "Change library"))
            alert.addButton(withTitle: String(localized: "Stay"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        Task { await environment.openLibrary(at: folder) }
    }
}

/// Cài đặt > Trực tiếp: cách chuyển trang, mờ dần khi xoá lớp; phím tắt dẫn sang trang Phím tắt.
struct LiveSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        SettingsPage {
            SectionHeader(
                title: "Chuyển trang", systemImage: "play.rectangle",
                detail: "Cách Hệ thống đi tiếp khi bạn bấm trang kế.")
            SettingsGroup {
                SettingsRow(
                    title: "Move to the next item after the last slide",
                    detail: String(localized: "Next slide on the last slide goes to the next service plan item.")
                ) {
                    Toggle(isOn: advance) {
                        Text("Move to the next item after the last slide")
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                // TA.6 PR 3 (mẫu `design/live-follow.html` trạng thái `settings`): mặc định tắt.
                SettingsRow(
                    title: "Tự chuyển trang theo nhịp đã ghi",
                    detail:
                        String(
                            localized:
                                "Khi bài có nhịp và bản nhạc của nhịp đang phát. Tắt: chỉ chạy khi bạn bấm \"Theo nhịp\" cho từng bài. Bấm tay bất kỳ là dừng nhịp."
                        )
                ) {
                    Toggle(
                        isOn: Binding(
                            get: { environment.show?.state.settings.followPageTiming ?? false },
                            set: { environment.setFollowPageTiming($0) })
                    ) {
                        Text("Tự chuyển trang theo nhịp đã ghi")
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                // TA.7 PR 2 (mẫu `design/live-follow.html` trạng thái `settings`): mặc định theo từng bài.
                SettingsRow(
                    title: "Dò theo lời hát",
                    detail: String(
                        localized: "Gợi ý trang kế khi nghe được lời đang hát. Cần Phiên dịch hoặc Chỉ nghe đang chạy.")
                ) {
                    Picker(
                        selection: Binding(
                            get: {
                                _ = environment.lyricFollow.modeRevision
                                return LyricFollowCoordinator.storedDefault
                            },
                            set: { environment.lyricFollow.chooseDefault($0) })
                    ) {
                        Text("Theo từng bài").tag(LyricFollowCoordinator.Default.perSong)
                        Text("Gợi ý cho mọi bài").tag(LyricFollowCoordinator.Default.all)
                        Text("Tắt hết").tag(LyricFollowCoordinator.Default.disabled)
                    } label: {
                        Text("Dò theo lời hát mặc định")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                // TD.3: mờ dần khi xoá từng lớp (F2, F3, F5, F6, nút xoá ở ô Lớp) và F1 xoá tất cả (Phuoc 2026-12-28).
                SettingsRow(
                    title: "Mờ dần khi xoá lớp",
                    detail: String(
                        localized: "Áp cả cho F1. 0 là cắt ngay. Giữ ⇧ hoặc bấm lại khi đang mờ là cắt ngay.")
                ) {
                    HStack(spacing: 8) {
                        Slider(value: clearFade, in: ShowSettings.clearFadeRange, step: 0.1)
                            .tint(Palette.accent)
                            .frame(width: 140)
                        Text(verbatim: String(format: "%.1f giây", clearFade.wrappedValue))
                            .font(Typography.body)
                            .monospacedDigit()
                            .foregroundStyle(Palette.text2)
                            .frame(width: 56, alignment: .trailing)
                    }
                }
                // Morph lớp trên LED (Phuoc chọn A 2026-12-28): lớp đổi chỗ, đổi cỡ thì trượt mượt sang chỗ mới.
                SettingsRow(
                    title: "Lớp đổi chỗ trên LED",
                    detail: String(
                        localized:
                            "Khi đổi Cảnh hay chỉnh vị trí, lớp trượt và co giãn sang chỗ mới. Kéo chuột thì lớp bám tay."
                    ),
                    showsDivider: false
                ) {
                    Picker(
                        selection: Binding(
                            get: { layerMorphValue },
                            set: { value in
                                layerMorphValue = value
                                environment.setLayerMorph(value)
                            })
                    ) {
                        Text("Nhanh (0,35 giây)").tag(LayerMorphPace.fast)
                        Text("Vừa (0,6 giây)").tag(LayerMorphPace.medium)
                        Text("Chậm (1 giây)").tag(LayerMorphPace.slow)
                        Text("Tắt (nhảy ngay)").tag(LayerMorphPace.off)
                    } label: {
                        Text("Lớp đổi chỗ trên LED")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
            }
            // TE.1 (mẫu `design/text-motion.html` khối "Cài đặt › Trực tiếp", Phuoc duyệt 2026-12-22).
            SectionHeader(
                title: "Hiệu ứng chữ", systemImage: "text.line.first.and.arrowtriangle.forward",
                detail: "Kiểu hiệu ứng chọn ở Mẫu trình bày, ghi đè cả buổi ở ô Hiệu ứng trên khung LED.")
            SettingsGroup {
                SettingsRow(
                    title: "Bấm nhanh thì bỏ hiệu ứng",
                    detail:
                        String(
                            localized:
                                "Hai lần đổi trang gần hơn mức này thì chữ hiện ngay, người trực không phải chờ hiệu ứng."
                        )
                ) {
                    Picker(
                        selection: Binding(
                            get: { environment.settings.value.textMotionBurst },
                            set: { environment.setTextMotionBurst($0) })
                    ) {
                        ForEach(TextMotionBurst.choices, id: \.self) { seconds in
                            Text(verbatim: Self.burstTitle(seconds)).tag(seconds)
                        }
                    } label: {
                        Text("Bấm nhanh thì bỏ hiệu ứng")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                SettingsRow(
                    title: "Hiệu ứng trên hình gửi Zoom",
                    detail:
                        String(
                            localized:
                                "Chọn \"Chỉ Mờ chéo\" nếu hình gửi bị nén nhoè lúc chuyển trang (Zoom nén mạnh khi hình đổi nhiều)."
                        ),
                    showsDivider: false
                ) {
                    Picker(
                        selection: Binding(
                            get: { environment.settings.value.broadcastTextMotion },
                            set: { environment.setBroadcastTextMotion($0) })
                    ) {
                        Text("Giống LED").tag(true)
                        Text("Chỉ Mờ chéo").tag(false)
                    } label: {
                        Text("Hiệu ứng trên hình gửi Zoom")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
            }
            // Bảng phím đầy đủ ở trang Phím tắt; ở đây chỉ dẫn sang, không chép lại (mẫu `settings-pages.html`).
            SectionHeader(
                title: "Phím tắt", systemImage: "keyboard",
                detail: "Bảng phím đầy đủ, ghi phím mới và báo trùng ở trang Phím tắt.")
            SettingsGroup {
                SettingsRow(
                    title: "Phím hay dùng",
                    detail: String(localized: "→ ← sang trang, F1 xoá hết, F4 bật tắt Zoom, ⌘K bảng lệnh"),
                    showsDivider: false
                ) {
                    Button {
                        settingsTab = SettingsTab.shortcuts.rawValue
                    } label: {
                        Text("Mở Phím tắt")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
            }
        }
    }

    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue
    @State private var clearFadeValue = AppEnvironment.storedClearFade
    @State private var layerMorphValue = AppEnvironment.storedLayerMorph

    private var clearFade: Binding<Double> {
        Binding(
            get: { clearFadeValue },
            set: { value in
                clearFadeValue = value
                environment.setClearFade(value)
            }
        )
    }

    /// "Dưới 0,25 s", hay "Không bỏ" khi 0.
    static func burstTitle(_ seconds: Double) -> String {
        guard seconds > 0 else { return String(localized: "Không bỏ") }
        return "Dưới \(seconds.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "vi_VN")))) s"
    }

    private var advance: Binding<Bool> {
        Binding(
            get: { environment.settings.value.advanceToNextItem },
            set: { environment.setAdvanceToNextItem($0) }
        )
    }
}
