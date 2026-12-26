import CoreModel
import SwiftUI

/// Mục "Hành động" của trang trong trình soạn (TD.4 PR 2, mẫu `design/service-flow.html`, "Soạn thảo: mục Hành động
/// của trang"): danh sách hành động đọc bằng lời, nút xếp lên xuống và xoá, dòng "Tự sang trang sau N giây", nút
/// "Thêm hành động". Hành động trỏ tới thứ không còn hiện màu trễ kèm "sẽ bỏ qua". Lệch mẫu có chủ ý: xếp thứ tự bằng
/// hai nút lên, xuống thay cho kéo tay nắm (danh sách tối đa 16 dòng, bấm chắc tay hơn kéo trong cột hẹp).
struct SlideActionsSection: View {
    let actions: [SlideAction]
    @Environment(AppEnvironment.self) private var environment

    /// Các hành động trừ tự sang trang (tự sang trang có dòng riêng).
    private var listed: [(offset: Int, element: SlideAction)] {
        Array(actions.enumerated()).filter { !$0.element.advancesSlide }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Hành động")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                Spacer()
                Text(verbatim: "\(actions.count) / \(SlideAction.maxPerSlide)")
                    .font(Typography.small)
                    .monospacedDigit()
                    .foregroundStyle(Palette.text3)
            }
            if listed.isEmpty {
                Text("Chưa có hành động. Khi trang lên màn, chỉ đổi chữ.")
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
            }
            ForEach(listed, id: \.offset) { entry in
                row(entry.element, at: entry.offset)
            }
            autoAdvanceRow
            addMenu
        }
        .padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
    }

    // MARK: - Một dòng

    private func row(_ action: SlideAction, at index: Int) -> some View {
        let line = SlideActionText.line(action, environment: environment)
        let tint = line.isMissing ? Palette.late : line.isDimmed ? Palette.textDisabled : Palette.text2
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: line.isMissing ? "exclamationmark.triangle" : line.icon)
                .font(.system(size: 11))
                .foregroundStyle(line.isMissing ? Palette.late : line.isDimmed ? Palette.textDisabled : Palette.text3)
                .frame(width: 14)
                .padding(.top, 2)
            Text(verbatim: line.text)
                .font(Typography.small)
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            LightFadeAccessory(action: action) { fade in
                change(String(localized: "Đổi thời gian mờ đèn")) {
                    ItemActionsEditing.setLightFade(fade, at: index, in: &$0)
                }
            }
            RecordingMinutesAccessory(action: action) { minutes in
                change(String(localized: "Đổi trần ghi hình"), coalescing: "actions.recording") {
                    ItemActionsEditing.setRecordingMinutes(minutes, at: index, in: &$0)
                }
            }
            IconButton(systemImage: "chevron.up", label: "Lên trên", small: true) {
                move(from: index, by: -1)
            }
            .disabled(!canMove(index, by: -1))
            IconButton(systemImage: "chevron.down", label: "Xuống dưới", small: true) {
                move(from: index, by: 1)
            }
            .disabled(!canMove(index, by: 1))
            IconButton(systemImage: "xmark", label: "Xoá hành động", small: true) {
                change(String(localized: "Xoá hành động")) { $0.remove(at: index) }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
    }

    // MARK: - Tự sang trang

    @ViewBuilder private var autoAdvanceRow: some View {
        let current = actions.first(where: \.advancesSlide)
        let parts = Self.autoParts(current)
        Toggle(
            isOn: Binding(
                get: { current != nil },
                set: { on in
                    change(on ? String(localized: "Bật tự sang trang") : String(localized: "Tắt tự sang trang")) {
                        list in
                        list.removeAll(where: \.advancesSlide)
                        if on { list.append(.autoAdvance(after: 8, then: .next)) }
                    }
                })
        ) {
            Text("Tự sang trang")
                .font(Typography.body)
                .foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.top, 4)
        if let parts {
            HStack(spacing: 6) {
                Text(verbatim: parts.onMediaEnd ? String(localized: "Chậm nhất sau") : "Sau")
                    .font(Typography.small)
                    .foregroundStyle(Palette.text2)
                TextField(
                    "", value: Binding(get: { Int(parts.after.rounded()) }, set: { setAuto(after: Double($0)) }),
                    format: .number
                )
                .textFieldStyle(.roundedBorder)
                .frame(width: 56)
                .multilineTextAlignment(.trailing)
                Stepper(
                    "", value: Binding(get: { Int(parts.after.rounded()) }, set: { setAuto(after: Double($0)) }),
                    in: 1...3_600
                )
                .labelsHidden()
                Text("giây").font(Typography.small).foregroundStyle(Palette.text2)
            }
            Picker(
                selection: Binding(get: { parts.then }, set: { setAuto(then: $0) })
            ) {
                Text("Rồi sang trang kế").tag(AdvanceTarget.next)
                Text("Rồi về trang đầu của mục (vòng lặp)").tag(AdvanceTarget.firstSlideOfItem)
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .controlSize(.small)
            Toggle(
                isOn: Binding(get: { parts.onMediaEnd }, set: { setAuto(onMediaEnd: $0) })
            ) {
                Text("Chờ video của trang phát hết")
                    .font(Typography.small)
                    .foregroundStyle(Palette.text2)
            }
            .toggleStyle(.checkbox)
        }
    }

    private static func autoParts(_ action: SlideAction?) -> (after: Double, then: AdvanceTarget, onMediaEnd: Bool)? {
        guard case .autoAdvance(let after, let then, let onMediaEnd) = action else { return nil }
        return (after, then, onMediaEnd)
    }

    private func setAuto(after: Double? = nil, then: AdvanceTarget? = nil, onMediaEnd: Bool? = nil) {
        change(String(localized: "Đổi tự sang trang"), coalescing: "actions.auto") { list in
            guard let index = list.firstIndex(where: \.advancesSlide),
                let parts = Self.autoParts(list[index])
            else { return }
            let range = SlideAction.autoAdvanceRange
            let seconds = min(max(after ?? parts.after, range.lowerBound), range.upperBound)
            list[index] = .autoAdvance(
                after: seconds, then: then ?? parts.then, onMediaEnd: onMediaEnd ?? parts.onMediaEnd)
        }
    }

    // MARK: - Thêm hành động

    private var addMenu: some View {
        SlideActionAddMenu(title: String(localized: "Thêm hành động"), includeMacros: true, onAdd: add)
            .disabled(actions.count >= SlideAction.maxPerSlide)
    }

    // MARK: - Sửa

    /// Hành động mới chèn trước dòng tự sang trang, để tự sang trang luôn ở cuối danh sách.
    private func add(_ action: SlideAction) {
        change(String(localized: "Thêm hành động")) { list in
            let index = list.firstIndex(where: \.advancesSlide) ?? list.endIndex
            list.insert(action, at: index)
        }
    }

    private func canMove(_ index: Int, by step: Int) -> Bool {
        let target = index + step
        return actions.indices.contains(target) && !actions[target].advancesSlide
    }

    private func move(from index: Int, by step: Int) {
        guard canMove(index, by: step) else { return }
        change(String(localized: "Đổi thứ tự hành động")) { $0.swapAt(index, index + step) }
    }

    private func change(_ name: String, coalescing: String? = nil, _ edit: @escaping (inout [SlideAction]) -> Void) {
        environment.editSlide(name, coalescingKey: coalescing) { slide in
            var list = slide.actions
            edit(&list)
            slide.setActions(list)
        }
    }
}

/// Ô "… phút tối đa" của hành động Bắt đầu ghi hình (TG.2, mẫu "actions"); hành động khác không hiện gì.
struct RecordingMinutesAccessory: View {
    let action: SlideAction
    let onChange: (Int) -> Void

    var body: some View {
        if case .startRecording(let minutes) = action {
            HStack(spacing: 4) {
                TextField("", value: Binding(get: { minutes }, set: onChange), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 52)
                    .accessibilityLabel(Text("Tối đa bao nhiêu phút"))
                    .help(
                        Text(
                            verbatim:
                                UIText.s(
                                    "Tới trần thì Hệ thống tự dừng sạch. %@ đến %@ phút",
                                    "\(SlideAction.recordingMinutesRange.lowerBound)",
                                    "\(SlideAction.recordingMinutesRange.upperBound)")
                        ))
                Text("phút tối đa").font(Typography.small).foregroundStyle(Palette.text3)
            }
            .fixedSize()
        }
    }
}

/// Trình đơn "Thêm hành động" (TD.4): dùng ở mục Hành động của trang và ở hộp Thao tác nhanh (TD.4 PR 2b; ở đó không
/// có "Thao tác nhanh" vì không lồng nhau). Tự sang trang có dòng riêng, không nằm trong trình đơn này.
struct SlideActionAddMenu: View {
    let title: String
    let includeMacros: Bool
    /// Menu trong bảng "Hành động của mục" (TD.9): thêm "Đếm ngược theo mục".
    var forItem = false
    let onAdd: (SlideAction) -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var askingStageMessage = false
    @State private var stageMessageDraft = ""
    @State private var askingDeviceCommand = false

    var body: some View {
        Menu {
            submenu(String(localized: "Đổi Cảnh đầu ra")) {
                ForEach(AppEnvironment.lookTargets, id: \.self) { target in
                    Section(SlideActionText.outputName(target)) {
                        ForEach(environment.availableLooks(for: target)) { look in
                            Button(look.name) { onAdd(.setLook(target, lookID: look.id)) }
                        }
                    }
                }
            }
            mediaMenu(String(localized: "Đổi nền"), layer: .background, kinds: [.image, .video])
            mediaMenu(String(localized: "Đổi lớp Clip/Ảnh"), layer: .clip, kinds: [.video, .image])
            mediaMenu(String(localized: "Đổi lớp phủ"), layer: .overlay, kinds: [.image, .video])
            submenu(String(localized: "Xoá một lớp")) {
                ForEach([LayerKind.background, .slide, .clip, .overlay], id: \.self) { layer in
                    item(UIText.s("Xoá %@", "\(SlideActionText.layerName(layer))")) { onAdd(.clearLayer(layer)) }
                }
            }
            submenu(String(localized: "Âm thanh")) {
                let audio = environment.libraryMedia(.audio)
                if audio.isEmpty {
                    Text("Thư viện chưa có tệp âm thanh")
                }
                ForEach(audio, id: \.id) { info in
                    Menu(info.originalName) {
                        item(String(localized: "Phát một lần")) { onAdd(.playAudio(info.id, loop: false)) }
                        item(String(localized: "Phát lặp lại")) { onAdd(.playAudio(info.id, loop: true)) }
                    }
                }
                Divider()
                item(String(localized: "Dừng nhạc ngay")) { onAdd(.stopAudio(fade: 0)) }
                item(String(localized: "Dừng nhạc, mờ dần 3 giây")) { onAdd(.stopAudio(fade: 3)) }
            }
            submenu(String(localized: "Đồng hồ")) {
                ForEach(Array(TimerState.slots), id: \.self) { slot in
                    Menu(TimerNames.title(slot)) {
                        item(String(localized: "Chạy")) { onAdd(.startTimer(slot)) }
                        item(String(localized: "Dừng")) { onAdd(.pauseTimer(slot)) }
                        item(String(localized: "Đặt lại")) { onAdd(.resetTimer(slot)) }
                        Divider()
                        ForEach(TimersPanel.quickMinutes, id: \.self) { minutes in
                            item(UIText.s("Đếm ngược %@ phút", "\(minutes)")) {
                                onAdd(.setTimer(slot, .countdown(duration: Double(minutes * 60))))
                            }
                        }
                        item(String(localized: "Đếm lên")) { onAdd(.setTimer(slot, .countUp)) }
                        Divider()
                        // TB.5 PR 3: khối đếm ngược trên LED theo kiểu máy đang chọn cho khe, hoặc một kiểu cụ thể.
                        item(String(localized: "Đếm ngược lên LED")) { onAdd(.setLedCountdown(slot: slot, style: nil)) }
                        Menu("Đếm ngược lên LED với kiểu") {
                            ForEach(environment.settings.value.countdown.styles, id: \.id) { style in
                                item(style.name) { onAdd(.setLedCountdown(slot: slot, style: style.id)) }
                            }
                        }
                    }
                }
                Divider()
                item(String(localized: "Gỡ đếm ngược khỏi LED")) { onAdd(.setLedCountdown(slot: nil, style: nil)) }
            }
            submenu("Zoom") {
                item(String(localized: "Bật Zoom lên đầu ra")) { onAdd(.setInputLive(.zoomWindow, true)) }
                item(String(localized: "Tắt Zoom khỏi đầu ra")) { onAdd(.setInputLive(.zoomWindow, false)) }
            }
            submenu(String(localized: "Phụ đề dịch")) {
                ForEach(OutputTarget.allCases, id: \.self) { target in
                    Section(SlideActionText.outputName(target)) {
                        item(String(localized: "Hiện phụ đề")) { onAdd(.setCaptionsVisible(target, true)) }
                        item(String(localized: "Ẩn phụ đề")) { onAdd(.setCaptionsVisible(target, false)) }
                    }
                }
            }
            submenu(String(localized: "Thông báo màn hình nhắc")) {
                item(String(localized: "Hiện thông báo…")) {
                    stageMessageDraft = ""
                    askingStageMessage = true
                }
                item(String(localized: "Xoá thông báo")) { onAdd(.setStageMessage(nil)) }
            }
            submenu(String(localized: "Tiếng media")) {
                item(String(localized: "Tắt tiếng media")) { onAdd(.setMediaMuted(true)) }
                item(String(localized: "Bật tiếng media")) { onAdd(.setMediaMuted(false)) }
            }
            LightAddMenu(onAdd: onAdd)
            // TG.2 (mẫu "actions"): hai dòng Ghi hình; Dừng chỉ dừng bản Tự ghi.
            Section {
                item(UIText.s("Bắt đầu ghi hình, trần %@ phút", "\(SlideAction.defaultRecordingMinutes)")) {
                    onAdd(.startRecording(maxMinutes: SlideAction.defaultRecordingMinutes))
                }
                item(String(localized: "Dừng ghi hình (chỉ bản Tự ghi)")) { onAdd(.stopRecording) }
            } header: {
                Text("Ghi hình")
            }
            // N11.5: chỉ hiện khi máy đã khai ít nhất một thiết bị ngoài (Cài đặt › Thiết bị).
            if !environment.settings.value.externalDevices.isEmpty {
                item(String(localized: "Gửi lệnh ra thiết bị…")) { askingDeviceCommand = true }
            }
            if forItem {
                submenu(String(localized: "Đếm ngược theo mục")) {
                    ForEach(Array(TimerState.slots), id: \.self) { slot in
                        item(TimerNames.title(slot)) { onAdd(.startItemCountdown(slot)) }
                    }
                }
            }
            let macros = includeMacros ? ((environment.library?.macros.values).map(Array.init) ?? []) : []
            if !macros.isEmpty {
                submenu(String(localized: "Thao tác nhanh")) {
                    ForEach(macros.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { macro in
                        Button(macro.name) { onAdd(.runMacro(macro.id)) }
                    }
                }
            }
        } label: {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: "plus")
            }
        }
        .menuStyle(.button)
        .controlSize(.small)
        .fixedSize()
        .sheet(isPresented: $askingDeviceCommand) {
            DeviceCommandSheet(onAdd: onAdd) { askingDeviceCommand = false }
        }
        .alert("Thông báo lên màn hình nhắc", isPresented: $askingStageMessage) {
            TextField("Nội dung", text: $stageMessageDraft)
            Button("Thêm") {
                let text = stageMessageDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { onAdd(.setStageMessage(text)) }
            }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text("Tối đa 200 ký tự. Người đứng trên bục thấy dòng này khi hành động chạy.")
        }
    }

    private func mediaMenu(_ title: String, layer: LayerKind, kinds: [MediaKind]) -> some View {
        let items = kinds.flatMap { environment.libraryMedia($0) }
        return Menu(title) {
            if items.isEmpty {
                Text("Thư viện Media trống")
            }
            ForEach(items, id: \.id) { info in
                Button(info.originalName) { onAdd(.setLayerMedia(layer, info.id)) }
            }
            Divider()
            item(String(localized: "Bỏ ghim")) { onAdd(.setLayerMedia(layer, nil)) }
        }
    }

    private func item(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(verbatim: title) }
    }

    private func submenu<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        Menu(content: content) { Text(verbatim: title) }
    }
}
