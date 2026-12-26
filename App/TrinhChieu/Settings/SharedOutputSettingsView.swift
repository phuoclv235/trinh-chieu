import CoreModel
import SwiftUI

/// Cài đặt › Đầu ra › Chia sẻ hình sang app khác (TX.1 PR 3), theo mẫu `design/settings-sharing.html` phương án A
/// (Phuoc chọn 2026-12-23): công tắc chung, dải báo lỗi và giảm nhịp, mỗi Hình chia sẻ một thẻ có ô xem trước nền ô cờ.
struct SharedOutputSettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    /// Hình vừa gỡ, giữ để Hoàn tác.
    @State private var removed: (index: Int, output: SharedOutputSettings.Output)?

    var body: some View {
        let config = environment.settings.value.sharedOutputs
        let controller = environment.sharedOutputs
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Chia sẻ hình sang app khác", systemImage: "rectangle.on.rectangle",
                detail: "Syphon, cùng máy này."
            ) { EmptyView() }
            SettingsGroup {
                SettingsRow(
                    title: LocalizedStringKey(SharedOutputText.toggleTitle), detail: SharedOutputText.toggleHint,
                    showsDivider: false
                ) {
                    Toggle(isOn: enabledBinding) {
                        Text(verbatim: SharedOutputText.toggleTitle)
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }
            if config.enabled {
                if controller.hasFailure {
                    SharedOutputBanner(
                        systemImage: "exclamationmark.triangle", text: SharedOutputText.startFailed + ".",
                        action: nil)
                }
                if let notice = controller.governorNotice {
                    SharedOutputBanner(
                        systemImage: "gauge.with.dots.needle.33percent", text: notice + ".",
                        action: (String(localized: "Chạy lại đủ nhịp"), { controller.resume() }))
                }
                ForEach(Array(config.outputs.prefix(SharedOutputSettings.maxOutputs).enumerated()), id: \.offset) {
                    index, output in
                    SharedOutputCard(
                        index: index, output: output, canRemove: config.outputs.count > 1,
                        status: controller.statuses["share-\(index + 1)"],
                        preview: controller.previews["share-\(index + 1)"],
                        update: { update(index, $0) }, remove: { remove(index) })
                }
                if let removed {
                    SharedOutputBanner(
                        systemImage: "arrow.uturn.backward",
                        text: UIText.s(
                            "Đã gỡ “%@”.", "\(SharedOutputPlanner.cleanName(removed.output.name, index: removed.index))"
                        ),
                        action: (String(localized: "Hoàn tác"), { undoRemove() }))
                }
                HStack(spacing: 12) {
                    Button {
                        add()
                    } label: {
                        Label {
                            Text("Thêm hình chia sẻ")
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(config.outputs.count >= SharedOutputSettings.maxOutputs)
                    Text("Tối đa 2 hình. Mỗi hình thêm một lượt vẽ cho máy.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                }
                Text(
                    verbatim:
                        "Trong OBS: thêm nguồn \"Syphon Client\", chọn \"TrinhChieu – \(SharedOutputPlanner.cleanName(config.outputs.first?.name ?? "", index: 0))\", "
                        + String(
                            localized:
                                "bật \"Allow Transparency\", đặt nguồn này trên camera. Phụ đề hai chiều chưa có trên hình chia sẻ (như camera ảo)."
                        )
                )
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { controller.watchPreviews() }
        .onDisappear { controller.unwatchPreviews() }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { environment.settings.value.sharedOutputs.enabled },
            set: { enabled in
                environment.settings.value.sharedOutputs.enabled = enabled
                if environment.settings.value.sharedOutputs.outputs.isEmpty {
                    environment.settings.value.sharedOutputs.outputs = [SharedOutputSettings.suggestedOutput(index: 0)]
                }
                removed = nil
                environment.sharedOutputs.apply()
            })
    }

    private func update(_ index: Int, _ output: SharedOutputSettings.Output) {
        guard environment.settings.value.sharedOutputs.outputs.indices.contains(index) else { return }
        environment.settings.value.sharedOutputs.outputs[index] = output
        environment.sharedOutputs.apply()
    }

    private func add() {
        var outputs = environment.settings.value.sharedOutputs.outputs
        guard outputs.count < SharedOutputSettings.maxOutputs else { return }
        outputs.append(SharedOutputSettings.suggestedOutput(index: outputs.count))
        environment.settings.value.sharedOutputs.outputs = outputs
        removed = nil
        environment.sharedOutputs.apply()
    }

    private func remove(_ index: Int) {
        var outputs = environment.settings.value.sharedOutputs.outputs
        guard outputs.count > 1, outputs.indices.contains(index) else { return }
        removed = (index, outputs.remove(at: index))
        environment.settings.value.sharedOutputs.outputs = outputs
        environment.sharedOutputs.apply()
    }

    private func undoRemove() {
        guard let removed else { return }
        var outputs = environment.settings.value.sharedOutputs.outputs
        guard outputs.count < SharedOutputSettings.maxOutputs else { return }
        outputs.insert(removed.output, at: min(removed.index, outputs.count))
        environment.settings.value.sharedOutputs.outputs = outputs
        self.removed = nil
        environment.sharedOutputs.apply()
    }
}

/// Một Hình chia sẻ: ô xem trước 400 pt nền ô cờ và đèn trạng thái bên trái; tên, Kiểu nền, nguồn, cỡ, nhịp bên phải.
private struct SharedOutputCard: View {
    let index: Int
    let output: SharedOutputSettings.Output
    let canRemove: Bool
    let status: SharedOutputController.Status?
    let preview: CGImage?
    let update: (SharedOutputSettings.Output) -> Void
    let remove: () -> Void

    @State private var name = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                SharedOutputPreview(image: preview, receiving: status?.receiving ?? false)
                    .frame(width: 400, height: 225)
                statusLine
            }
            VStack(alignment: .leading, spacing: 12) {
                field(String(localized: "Tên ở app nhận")) {
                    HStack(spacing: 8) {
                        TextField(text: $name) { Text("Tên ở app nhận") }
                            .textFieldStyle(.roundedBorder)
                            .focused($nameFocused)
                            .onSubmit(commitName)
                            .onChange(of: nameFocused) { _, focused in if !focused { commitName() } }
                        Text(verbatim: "TrinhChieu – \(SharedOutputPlanner.cleanName(name, index: index))")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                            .lineLimit(1)
                    }
                }
                field(String(localized: "Kiểu nền")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Picker(selection: binding(\.fill)) {
                            ForEach(SharedOutputFill.allCases, id: \.self) { fill in
                                Text(verbatim: SharedOutputText.fillName(fill)).tag(fill)
                            }
                        } label: {
                            Text("Kiểu nền")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        Text(verbatim: SharedOutputText.fillHint(output.fill))
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    field(String(localized: "Lấy hình từ")) {
                        Picker(selection: binding(\.target)) {
                            ForEach(OutputTarget.allCases, id: \.self) { target in
                                Text(verbatim: SharedOutputText.targetName(target)).tag(target)
                            }
                        } label: {
                            Text("Lấy hình từ")
                        }
                        .labelsHidden()
                    }
                    field(String(localized: "Cỡ")) {
                        Picker(selection: binding(\.size)) {
                            ForEach(SharedOutputSettings.Size.allCases, id: \.self) { size in
                                Text(verbatim: SharedOutputText.sizeName(size)).tag(size)
                            }
                        } label: {
                            Text("Cỡ")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                    field(String(localized: "Nhịp")) {
                        Picker(selection: binding(\.frameRate)) {
                            Text(verbatim: "30").tag(30)
                            Text(verbatim: "60").tag(60)
                        } label: {
                            Text("Nhịp")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                }
                HStack(spacing: 8) {
                    Text(verbatim: costHint)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                    Spacer(minLength: 8)
                    if canRemove {
                        Button(role: .destructive, action: remove) {
                            Label {
                                Text("Gỡ hình này")
                            } icon: {
                                Image(systemName: "trash")
                            }
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
        .onAppear { name = output.name }
        .onChange(of: output.name) { _, value in if !nameFocused { name = value } }
    }

    private var statusLine: some View {
        HStack(spacing: 8) {
            if status?.failed == true {
                Lamp(style: .steady(Palette.late))
                Text("Chưa mở được")
            } else if status?.receiving == true {
                Lamp(style: .breathing(Palette.ok))
                Text("Có app đang nhận")
            } else {
                Lamp(style: .idle)
                Text(verbatim: SharedOutputText.clientsStatus(0))
                Spacer(minLength: 8)
                Text("Hệ thống chưa vẽ").foregroundStyle(Palette.text3)
            }
        }
        .font(Typography.caption)
        .foregroundStyle(Palette.text2)
        .frame(width: 400, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var costHint: String {
        output.size == .uhd2160 || output.frameRate == 60
            ? String(localized: "Tốn GPU hơn. Mac mini M4: nên giữ 1080p 30 khi LED 4K có video.")
            : String(localized: "1080p 30 khung: nhẹ máy, đủ cho OBS.")
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label).font(Typography.caption).foregroundStyle(Palette.text2)
            content()
        }
    }

    private func binding<Value>(_ key: WritableKeyPath<SharedOutputSettings.Output, Value>) -> Binding<Value> {
        Binding(
            get: { output[keyPath: key] },
            set: { value in
                var next = output
                next[keyPath: key] = value
                update(next)
            })
    }

    private func commitName() {
        let clean = SharedOutputPlanner.cleanName(name, index: index)
        name = clean
        guard clean != output.name else { return }
        var next = output
        next.name = clean
        update(next)
    }
}

/// Ô xem trước: khung gần nhất của Hình chia sẻ trên nền ô cờ (ô cờ là chỗ trong suốt). Chưa app nào nhận thì Hệ thống
/// không vẽ, ô chỉ có nền ô cờ và một dòng giải thích.
private struct SharedOutputPreview: View {
    let image: CGImage?
    let receiving: Bool

    var body: some View {
        ZStack {
            Checkerboard()
            if let image, receiving {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fit)
            } else {
                Text("Hiện hình khi có app nhận")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .accessibilityElement()
        .accessibilityLabel(Text("Xem trước hình chia sẻ"))
    }
}

/// Nền ô cờ 8 pt hai sắc tối (mẫu `.checker`).
private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 8
            context.fill(
                Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.106, green: 0.110, blue: 0.125)))
            let light = Color(red: 0.149, green: 0.157, blue: 0.176)
            var row = 0
            var y: CGFloat = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : cell
                while x < size.width {
                    context.fill(Path(CGRect(x: x, y: y, width: cell, height: cell)), with: .color(light))
                    x += cell * 2
                }
                y += cell
                row += 1
            }
        }
        .accessibilityHidden(true)
    }
}

/// Dải báo trong mục Chia sẻ hình: biểu tượng, câu chữ, một nút (nếu có).
private struct SharedOutputBanner: View {
    let systemImage: String
    let text: String
    let action: (String, () -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(Typography.caption)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let action {
                Button(action: action.1) {
                    Text(verbatim: action.0)
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgPressed))
        .accessibilityElement(children: .combine)
    }
}
