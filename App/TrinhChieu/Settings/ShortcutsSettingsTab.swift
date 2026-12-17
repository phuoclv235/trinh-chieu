import CoreModel
import Lighting
import SwiftUI

/// Cài đặt > Phím tắt (giai đoạn 5, K3; mẫu `design/settings-shortcuts.html`, Phuoc duyệt 2026-12-16): bảng việc theo
/// nhóm, tìm, bấm vào phím để đổi, "+" để gán thêm, báo trùng, trả mặc định từng dòng và cả bảng (hoàn tác một lần).
/// Chỉ lưu phần khác mặc định vào `AppSettings.keyBindings`.
struct ShortcutsSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var editor = KeyBindingEditor(nil)
    @State private var loaded = false
    @State private var recorder = KeyRecorder()
    @State private var query = ""
    @State private var message: ShortcutMessage?
    @State private var undo: KeyBindingSet?
    @FocusState private var searchFocused: Bool

    /// Bản cũ trước khi trả cả bảng về mặc định (hoàn tác một lần, kế hoạch mục 3.4).
    static let backupKey = "app.settings.keyBindings.bak"

    var body: some View {
        SettingsPage {
            HStack(spacing: 8) {
                SearchField(
                    text: $query, prompt: "Tìm việc hoặc phím, ví dụ “F3”", isFocused: $searchFocused,
                    shortcut: false)
                Button {
                    resetAll()
                } label: {
                    Label("Trả mặc định cả bảng", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(editor.stored == nil)
            }
            let groups = visibleGroups
            if groups.isEmpty {
                Text(verbatim: "Không có việc hay phím nào khớp “\(query)”.")
                    .font(Typography.body).foregroundStyle(Palette.text3)
                    .frame(maxWidth: .infinity).padding(16)
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: LocalizedStringKey(group.title))
                    SettingsGroup {
                        ForEach(Array(group.rows.enumerated()), id: \.element.id) { index, row in
                            rowView(row, divider: index > 0)
                            if let message, message.rowID == row.id {
                                messageView(message)
                            }
                            if recorder.target?.rowID == row.id {
                                recordingHint
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "keyboard").foregroundStyle(Palette.text3)
                Text(
                    verbatim:
                        "Bấm vào một phím để đổi, “+” để gán thêm. Phím menu như ⌘L, ⌘B giữ cố định; gán thêm phím cho "
                        + "chúng ở nhóm Trạng thái."
                )
                .font(Typography.caption).foregroundStyle(Palette.text3)
            }
        }
        .overlay(alignment: .bottom) {
            if let undo {
                undoToast(undo)
            }
        }
        .onAppear {
            load()
            takeRequest()
        }
        .onChange(of: environment.shortcutRequest) { _, _ in takeRequest() }
        .onDisappear { recorder.stop() }
    }

    // MARK: - Dữ liệu

    private var allGroups: [KeyBindingGroup] {
        let macros = environment.sortedMacros.map { (id: $0.id, name: $0.name) }
        // Nhóm "Đèn" chỉ khi bật điều khiển đèn (TL.8 mục 7.9); tên cảnh theo thứ tự ô Đèn.
        let lights =
            environment.lighting.isEnabled
            ? environment.lighting.menuScenes.map { $0.stacking == .overlay ? "\($0.name) · chồng" : $0.name } : nil
        return KeyBindingCatalog.groups(macros: macros, bindings: editor.effective, lightScenes: lights)
    }

    private var visibleGroups: [KeyBindingGroup] {
        KeyBindingCatalog.filter(allGroups, query: query, bindings: editor.effective)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        editor = KeyBindingEditor(environment.settings.value.keyBindings)
    }

    /// Nhận việc "Gán phím tắt…" từ menu chuột phải (K3b): lọc tới đúng dòng và bật ô ghi phím (gán thêm phím).
    private func takeRequest() {
        guard let action = environment.shortcutRequest else { return }
        environment.shortcutRequest = nil
        let rows = allGroups.flatMap(\.rows)
        guard let row = rows.first(where: { $0.action == action && $0.context == .live }) else { return }
        query = row.title
        beginRecording(row, replacing: nil)
    }

    private func save() {
        environment.settings.value.keyBindings = editor.stored
    }

    private func title(_ action: ControlAction) -> String {
        KeyBindingCatalog.title(of: action, in: allGroups)
    }

    // MARK: - Dòng

    private func rowView(_ row: KeyBindingRow, divider: Bool) -> some View {
        let chords = editor.chords(for: row.action, context: row.context)
        let recording = recorder.target?.rowID == row.id ? recorder.target : nil
        let active = recording != nil || message?.rowID == row.id
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: row.title)
                    .font(Typography.body)
                    .foregroundStyle(row.missing ? Palette.textDisabled : Palette.text)
                    .lineLimit(1).truncationMode(.tail)
                    .help(Text(verbatim: row.title))
                if !row.note.isEmpty {
                    Text(verbatim: row.note).font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                ForEach(chords, id: \.chord) { item in
                    if recording?.replacing == item.chord {
                        recordingChip
                    } else {
                        chordChip(item.chord, custom: item.isCustom, dim: row.missing) {
                            beginRecording(row, replacing: item.chord)
                        }
                    }
                }
                if recording != nil, recording?.replacing == nil {
                    recordingChip
                }
                Button {
                    beginRecording(row, replacing: nil)
                } label: {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .foregroundStyle(Palette.text3)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(Palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                }
                .buttonStyle(.plain)
                .help(Text(verbatim: "Gán thêm phím cho \(row.title)"))
                .accessibilityLabel(Text(verbatim: "Gán thêm phím cho \(row.title)"))
            }
            IconButton(systemImage: "arrow.uturn.backward", label: "Trả mặc định", small: true) {
                editor.reset(row.action)
                message = nil
                save()
            }
            .opacity(editor.isCustomized(row.action, context: row.context) ? 1 : 0)
            .disabled(!editor.isCustomized(row.action, context: row.context))
            .frame(width: 28)
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 4)
        .frame(minHeight: 40)
        .background(active ? Palette.accentSoft : Color.clear)
        .overlay(alignment: .top) {
            if divider { Hairline() }
        }
    }

    private func chordChip(_ chord: KeyChord, custom: Bool, dim: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: chord.displayText)
                .font(Typography.numberSmall)
                .foregroundStyle(dim ? Palette.textDisabled : Palette.text)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(custom ? Palette.accentLine : Palette.lineStrong, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: "Bấm để đổi phím"))
    }

    private var recordingChip: some View {
        Text(verbatim: "Bấm tổ hợp phím…")
            .font(Typography.caption)
            .foregroundStyle(Palette.accent)
            .frame(minWidth: 140, minHeight: 24)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.accent, lineWidth: 2))
            .onTapGesture { recorder.cancel() }
    }

    private var recordingHint: some View {
        notice(icon: "keyboard", tint: Palette.text2) {
            Text(verbatim: "Bấm tổ hợp phím mới. Esc huỷ, ⌫ gỡ phím. Lúc đang ghi, phím Trực tiếp tạm ngưng.")
        } actions: {
            Button("Huỷ") { recorder.cancel() }.buttonStyle(ControlButtonStyle(small: true))
        }
    }

    // MARK: - Ghi phím

    private func beginRecording(_ row: KeyBindingRow, replacing: KeyChord?) {
        message = nil
        let target = KeyRecorder.Target(
            rowID: row.id, action: row.action, context: row.context, replacing: replacing)
        recorder.start(target) { target, outcome in
            finish(target, outcome)
        }
    }

    private func finish(_ target: KeyRecorder.Target, _ outcome: KeyRecorder.Outcome) {
        switch outcome {
        case .cancel:
            return
        case .remove:
            guard let old = target.replacing else { return }
            remove(old, target: target, confirmed: false)
        case .chord(let chord):
            assign(chord, target: target, confirmed: false)
        }
    }

    private func assign(_ chord: KeyChord, target: KeyRecorder.Target, confirmed: Bool) {
        let result = editor.assign(
            chord, to: target.action, context: target.context, replacing: target.replacing, confirmed: confirmed)
        switch result {
        case .assigned(let notes):
            save()
            message = notes.first.map { ShortcutMessage(rowID: target.rowID, kind: .note($0, chord)) }
        case .confirmMove(let other):
            message = ShortcutMessage(rowID: target.rowID, kind: .move(chord, target, from: other))
        case .rejected(let issue):
            message = ShortcutMessage(rowID: target.rowID, kind: .rejected(issue, chord))
        }
    }

    private func remove(_ chord: KeyChord, target: KeyRecorder.Target, confirmed: Bool) {
        switch editor.remove(chord, from: target.action, context: target.context, confirmed: confirmed) {
        case .removed:
            save()
            message = nil
        case .confirmClicker:
            message = ShortcutMessage(rowID: target.rowID, kind: .clicker(chord, target))
        }
    }

    // MARK: - Lời báo

    @ViewBuilder private func messageView(_ message: ShortcutMessage) -> some View {
        switch message.kind {
        case .move(let chord, let target, let other):
            let alone = editor.chords(for: other, context: target.context).count <= 1
            let tail = alone ? " “\(title(other))” sẽ không còn phím." : ""
            notice(icon: "exclamationmark.triangle", tint: Palette.late) {
                Text(
                    verbatim:
                        "\(chord.displayText) đang là phím của “\(title(other))”. Chuyển \(chord.displayText) sang "
                        + "“\(title(target.action))”?\(tail)")
            } actions: {
                Button("Huỷ") { self.message = nil }.buttonStyle(ControlButtonStyle(small: true))
                Button("Chuyển phím") { assign(chord, target: target, confirmed: true) }
                    .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            }
        case .rejected(let issue, let chord):
            notice(icon: "nosign", tint: Palette.danger) {
                Text(verbatim: Self.rejectText(issue, chord))
            } actions: {
                EmptyView()
            }
        case .note(let issue, let chord):
            notice(
                icon: issue == .typesText ? "keyboard" : "exclamationmark.triangle",
                tint: issue == .typesText ? Palette.text2 : Palette.late
            ) {
                Text(verbatim: noteText(issue, chord))
            } actions: {
                Button("Đã hiểu") { self.message = nil }.buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
        case .clicker(let chord, let target):
            notice(icon: "exclamationmark.triangle", tint: Palette.late) {
                Text(
                    verbatim:
                        "Gỡ \(chord.displayText) thì “Trang kế” không còn phím của bấm chuyển trang không dây (→, "
                        + "PageDown). Vẫn gỡ?")
            } actions: {
                Button("Giữ") { self.message = nil }.buttonStyle(ControlButtonStyle(small: true))
                Button("Gỡ phím") { remove(chord, target: target, confirmed: true) }
                    .buttonStyle(ControlButtonStyle(kind: .danger, small: true))
            }
        }
    }

    static func rejectText(_ issue: KeyBindingIssue, _ chord: KeyChord) -> String {
        switch issue {
        case .reservedMenu(let title):
            return "\(chord.displayText) đang mở “\(title)” (phím menu, cố định). Chọn phím khác."
        default:
            return "\(chord.displayText) là phím của macOS, không gán được. Chọn phím khác."
        }
    }

    private func noteText(_ issue: KeyBindingIssue, _ chord: KeyChord) -> String {
        switch issue {
        case .shadowsStageBoard(let stage):
            return "Đã gán \(chord.displayText). Khi Bảng Sân khấu đang mở, phím \(chord.displayText) chạy "
                + "“\(title(stage))” thay vì việc này."
        default:
            return "Đã gán \(chord.displayText). Phím chữ không chạy khi con trỏ đang ở ô chữ (ô tìm, ô địa chỉ câu)."
        }
    }

    private func notice<Body: View, Actions: View>(
        icon: String, tint: Color, @ViewBuilder text: () -> Body, @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(tint)
            text().font(Typography.caption).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
            actions()
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Palette.bgWindow)
        .overlay(alignment: .top) { Hairline() }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Cả bảng

    private func resetAll() {
        recorder.stop()
        message = nil
        let previous = editor.resetAll()
        if let data = try? JSONEncoder().encode(previous) {
            UserDefaults.standard.set(data, forKey: Self.backupKey)
        }
        save()
        undo = previous
    }

    private func undoToast(_ previous: KeyBindingSet) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: "Đã trả mặc định cả bảng phím").font(Typography.body).foregroundStyle(Palette.text)
            Button("Hoàn tác") {
                editor.restore(previous)
                save()
                undo = nil
                UserDefaults.standard.removeObject(forKey: Self.backupKey)
            }
            .buttonStyle(ControlButtonStyle(small: true))
            IconButton(systemImage: "xmark", label: "Đóng", small: true) { undo = nil }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .padding(.bottom, 16)
    }
}

/// Lời báo dưới một dòng của tab Phím tắt.
struct ShortcutMessage: Equatable {
    enum Kind: Equatable {
        case move(KeyChord, KeyRecorder.Target, from: ControlAction)
        case rejected(KeyBindingIssue, KeyChord)
        case note(KeyBindingIssue, KeyChord)
        case clicker(KeyChord, KeyRecorder.Target)
    }

    var rowID: String
    var kind: Kind
}
