import CoreModel
import SwiftUI

/// Bảng "Hành động của mục" (TD.9 PR 2, mẫu `design/service-flow.html?state=item-actions`, Phuoc duyệt như mẫu
/// 2026-12-15): phần "Khi vào mục" có sẵn dòng Cảnh ba đầu ra, Nền, Nhạc (Tự phát, Lặp) rồi các hành động khác (dời lên
/// xuống, xoá, "Thêm hành động" dùng chung trình đơn với Hành động theo trang); phần "Khi rời mục" có công tắc "Trả lại
/// như trước". Sửa là lưu ngay, `⌘Z` hoàn tác. Đang Khoá: chỉ xem (Chạy thử vẫn được). Lệch mẫu có chủ ý: dời thứ tự
/// bằng hai nút lên, xuống như mục Hành động của trang.
struct ItemActionsSheet: View {
    let request: ItemActionsRequest
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            if let item = environment.planItem(id: request.itemID) {
                header(item)
                if !environment.canEditItemActions {
                    lockBar
                }
                ScrollView {
                    VStack(spacing: 0) {
                        entrySection(item)
                        Hairline()
                        leaveSection(item)
                    }
                }
                .frame(maxHeight: 560)
                .disabled(!environment.canEditItemActions)
                Hairline()
                footer(item)
            } else {
                missing
            }
        }
        .frame(width: 500)
        .background(Palette.bgOverlay)
        .background {
            // ⌘Z trong bảng: nút vô hình (nút `.hidden()` không nhận phím).
            Button {
                _ = environment.undoPlan()
            } label: {
                EmptyView()
            }
            .keyboardShortcut("z", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    // MARK: - Khung

    private func header(_ item: ServicePlanItem) -> some View {
        let info = PlanItemInfo(item: item, environment: environment)
        let duration = item.plannedDuration.map { PlanSchedule.durationText($0) }
        let subtitle = ([info.title, info.subtitle] + (duration.map { [$0] } ?? [])).filter { !$0.isEmpty }
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Hành động của mục")
                    .font(Typography.blockTitle)
                    .foregroundStyle(Palette.text)
                Text(verbatim: subtitle.joined(separator: " · "))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            IconButton(systemImage: "xmark", label: "Đóng", small: true) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var lockBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill").font(.system(size: 11))
            Text(verbatim: "Đang khoá khi đang nhóm: không gắn hành động mới được. Bấm ⌘L để mở khoá.")
                .font(Typography.caption)
        }
        .foregroundStyle(Palette.text2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Palette.bgStage)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var missing: some View {
        VStack(spacing: 10) {
            Text(verbatim: "Mục này không còn trong chương trình.")
                .font(Typography.body)
                .foregroundStyle(Palette.text2)
            Button {
                dismiss()
            } label: {
                Text(verbatim: "Đóng")
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }

    private func footer(_ item: ServicePlanItem) -> some View {
        HStack {
            Text(verbatim: "\(item.entryActions.count) / \(SlideAction.maxPerItem) hành động")
                .font(Typography.small)
                .monospacedDigit()
                .foregroundStyle(Palette.text3)
            Spacer()
            Button {
                environment.testRunItem(item.id)
            } label: {
                Label {
                    Text(verbatim: "Chạy thử trên xem trước")
                } icon: {
                    Image(systemName: "play.fill")
                }
            }
            .controlSize(.small)
            .help(
                Text(
                    verbatim:
                        "Bật Tập dượt rồi chiếu mục: chỉ khung xem trước đổi, Màn LED giữ nguyên, nhạc không phát. "
                        + "Tắt Tập dượt để quay lại."))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Khi vào mục

    private func entrySection(_ item: ServicePlanItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(verbatim: "Khi vào mục")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                Text(verbatim: "chạy cùng một khung hình")
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
            }
            programLookRow(item)
            ForEach(ItemActionsEditing.quickLookTargets, id: \.self) { target in
                lookRow(item, target: target)
            }
            backgroundRow(item)
            audioRows(item)
            if environment.lighting.sceneDirectory.isAvailable {
                quickRow("Cảnh đèn", icon: "lightbulb") { LightBasePicker(item: item) }
                Text(
                    verbatim:
                        "Chọn “Không đổi” để đèn giữ nguyên khi vào mục. Cảnh đèn chồng thêm bằng “Thêm hành động”."
                )
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 128)
            }
            let listed = ItemActionsEditing.listedIndices(item.entryActions, lights: lights)
            ForEach(listed, id: \.self) { index in
                actionRow(item.entryActions[index], at: index, item: item)
            }
            SlideActionAddMenu(title: "Thêm hành động", includeMacros: true, forItem: true) { action in
                environment.addItemAction(action, to: item.id)
            }
            .disabled(item.entryActions.count >= SlideAction.maxPerItem)
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quickRow<Value: View>(_ title: String, icon: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.text3)
                    .frame(width: 14)
                Text(verbatim: title)
                    .font(Typography.body)
                    .foregroundStyle(Palette.text2)
            }
            .frame(width: 120, alignment: .leading)
            value()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 28)
    }

    /// Màn LED: `lookID` của mục (giữ đúng chỗ "Cảnh khi vào mục" đã lưu trong tệp cũ).
    private func programLookRow(_ item: ServicePlanItem) -> some View {
        quickRow("Màn LED", icon: "rectangle.3.group") {
            lookPicker(
                selection: item.lookID, looks: environment.availableLooks(for: .program),
                extra: []
            ) { lookID in
                environment.editPlanItem("Đổi cảnh của mục", id: item.id) { $0.lookID = lookID }
            }
        }
    }

    private func lookRow(_ item: ServicePlanItem, target: OutputTarget) -> some View {
        let title = target == .stage ? "Màn hình nhắc" : "Gửi Zoom"
        let extra: [(UUID, String)] = target == .stage ? [(StageLayout.promptLookID, "Màn nhắc mặc định")] : []
        return quickRow(title, icon: "rectangle.3.group") {
            lookPicker(
                selection: ItemActionsEditing.look(target, in: item.entryActions),
                looks: environment.availableLooks(for: target), extra: extra
            ) { lookID in
                environment.editItemActions("Đổi cảnh của mục", id: item.id) {
                    ItemActionsEditing.setLook(target, lookID, in: &$0)
                }
            }
        }
    }

    private func lookPicker(
        selection: UUID?, looks: [OutputLook], extra: [(UUID, String)], onChange: @escaping (UUID?) -> Void
    ) -> some View {
        let known = Set(looks.map(\.id) + extra.map(\.0))
        return Picker(selection: Binding(get: { selection }, set: { onChange($0) })) {
            Text(verbatim: "Giữ nguyên").tag(UUID?.none)
            Divider()
            ForEach(extra, id: \.0) { entry in
                Text(verbatim: entry.1).tag(UUID?.some(entry.0))
            }
            ForEach(looks, id: \.id) { look in
                Text(verbatim: look.name).tag(UUID?.some(look.id))
            }
            if let selection, !known.contains(selection) {
                Text(verbatim: "Cảnh đã xoá (sẽ bỏ qua)").tag(UUID?.some(selection))
            }
        } label: {
            EmptyView()
        }
        .labelsHidden()
        .controlSize(.small)
    }

    private func backgroundRow(_ item: ServicePlanItem) -> some View {
        let current = ItemActionsEditing.background(in: item.entryActions)
        return quickRow("Nền", icon: "photo") {
            mediaChooser(
                current: current, kinds: [.image, .video], removeLabel: "Bỏ nền"
            ) { media in
                environment.editItemActions("Đổi nền của mục", id: item.id) {
                    ItemActionsEditing.setBackground(media, in: &$0)
                }
            }
        }
    }

    @ViewBuilder private func audioRows(_ item: ServicePlanItem) -> some View {
        let audio = item.audio
        quickRow("Nhạc", icon: "speaker.wave.2") {
            mediaChooser(current: audio?.mediaID, kinds: [.audio], removeLabel: "Bỏ nhạc") { media in
                environment.editPlanItem("Đổi nhạc của mục", id: item.id) { entry in
                    guard let media else {
                        entry.audio = nil
                        return
                    }
                    // Chọn nhạc ở bảng này là để nhạc chạy khi vào mục: mặc định Tự phát, giữ Lặp đã chọn.
                    entry.audio = PlanItemAudio(
                        mediaID: media, autoPlay: entry.audio?.autoPlay ?? true, loop: entry.audio?.loop ?? false)
                }
            }
        }
        if let audio {
            HStack(spacing: 20) {
                Toggle(isOn: audioBinding(item, audio, \.autoPlay)) {
                    Text(verbatim: "Tự phát").font(Typography.small).foregroundStyle(Palette.text2)
                }
                Toggle(isOn: audioBinding(item, audio, \.loop)) {
                    Text(verbatim: "Lặp").font(Typography.small).foregroundStyle(Palette.text2)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .padding(.leading, 128)
        }
    }

    private func audioBinding(
        _ item: ServicePlanItem, _ audio: PlanItemAudio, _ key: WritableKeyPath<PlanItemAudio, Bool>
    ) -> Binding<Bool> {
        Binding(
            get: { audio[keyPath: key] },
            set: { value in
                environment.editPlanItem("Đổi nhạc của mục", id: item.id) { entry in
                    entry.audio?[keyPath: key] = value
                }
            })
    }

    /// Tên media đang chọn (hoặc "Không có"), trình đơn chọn từ thư viện, nút bỏ.
    private func mediaChooser(
        current: MediaID?, kinds: [MediaKind], removeLabel: String, onChange: @escaping (MediaID?) -> Void
    ) -> some View {
        let items = kinds.flatMap { environment.libraryMedia($0) }
        let name = current.flatMap { environment.library?.media[$0]?.originalName }
        return HStack(spacing: 6) {
            Menu {
                if items.isEmpty {
                    Text(verbatim: "Thư viện Media chưa có tệp phù hợp")
                }
                ForEach(items, id: \.id) { info in
                    Button(info.originalName) { onChange(info.id) }
                }
            } label: {
                if let current {
                    Text(verbatim: name ?? "Media đã xoá (sẽ bỏ qua)")
                        .foregroundStyle(name == nil ? Palette.late : Palette.text)
                        .help(Text(verbatim: current.rawValue))
                } else {
                    Text(verbatim: "Giữ nguyên").foregroundStyle(Palette.text3)
                }
            }
            .menuStyle(.button)
            .controlSize(.small)
            .fixedSize()
            if current != nil {
                IconButton(systemImage: "xmark", label: LocalizedStringKey(removeLabel), small: true) { onChange(nil) }
            }
        }
    }

    private func actionRow(_ action: SlideAction, at index: Int, item: ServicePlanItem) -> some View {
        let line = SlideActionText.line(action, environment: environment)
        let listed = ItemActionsEditing.listedIndices(item.entryActions, lights: lights)
        let tint = line.isMissing ? Palette.late : line.isDimmed ? Palette.textDisabled : Palette.text2
        let position = listed.firstIndex(of: index) ?? 0
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: line.isMissing ? "exclamationmark.triangle" : line.icon)
                .font(.system(size: 11))
                .foregroundStyle(line.isMissing ? Palette.late : line.isDimmed ? Palette.textDisabled : Palette.text3)
                .frame(width: 14)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: line.text)
                    .font(Typography.small)
                    .foregroundStyle(tint)
                    .fixedSize(horizontal: false, vertical: true)
                if line.isMissing {
                    Text(verbatim: "Đích đã bị xoá: sẽ bỏ qua, các hành động khác vẫn chạy")
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LightFadeAccessory(action: action) { fade in
                environment.editItemActions("Đổi thời gian mờ đèn", id: item.id) {
                    ItemActionsEditing.setLightFade(fade, at: index, in: &$0)
                }
            }
            RecordingMinutesAccessory(action: action) { minutes in
                environment.editItemActions("Đổi trần ghi hình", id: item.id) {
                    ItemActionsEditing.setRecordingMinutes(minutes, at: index, in: &$0)
                }
            }
            IconButton(systemImage: "chevron.up", label: "Lên trên", small: true) {
                environment.editItemActions("Đổi thứ tự hành động", id: item.id) {
                    ItemActionsEditing.move(index, by: -1, in: &$0, lights: lights)
                }
            }
            .disabled(position == 0)
            IconButton(systemImage: "chevron.down", label: "Xuống dưới", small: true) {
                environment.editItemActions("Đổi thứ tự hành động", id: item.id) {
                    ItemActionsEditing.move(index, by: 1, in: &$0, lights: lights)
                }
            }
            .disabled(position >= listed.count - 1)
            IconButton(systemImage: "xmark", label: "Xoá hành động", small: true) {
                environment.editItemActions("Xoá hành động của mục", id: item.id) { list in
                    if list.indices.contains(index) { list.remove(at: index) }
                }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
    }

    /// Danh mục Cảnh đèn (TL.8): công tắc tắt thì không có dòng "Cảnh đèn", mọi hành động đèn ở danh sách.
    private var lights: LightSceneDirectory { environment.lighting.sceneDirectory }

    // MARK: - Khi rời mục

    private func leaveSection(_ item: ServicePlanItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "Khi rời mục")
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
            Toggle(
                isOn: Binding(
                    get: { item.restoresOnLeave },
                    set: { value in
                        environment.editPlanItem("Đổi trả lại khi rời mục", id: item.id) { $0.restoreOnLeave = value }
                    })
            ) {
                Text(verbatim: "Trả lại như trước khi vào mục")
                    .font(Typography.body)
                    .foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            Text(verbatim: Self.leaveHint)
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static let leaveHint =
        "Chỉ trả những thứ mục này đã đổi, và không trả thứ bạn đã tự tay đổi trong lúc mục đang chiếu hay thứ mục kế "
        + "tiếp tự đặt. Nhạc luôn mờ dần. Đồng hồ không trả. Đèn: trả cảnh nền cũ (nếu mục kế tiếp không đặt cảnh nền), "
        + "nhả cảnh chồng mà mục đã bật."
}
