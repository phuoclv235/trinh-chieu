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
    /// Dòng đang "Gán nút" (N11.4): chờ nhấn nút MIDI hay nhập địa chỉ OSC.
    @State private var buttonTarget: ButtonTarget?
    @State private var oscText = ""
    @State private var oscInvalid = false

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
            .settingsWide()
            let groups = visibleGroups
            if groups.isEmpty {
                Text(verbatim: UIText.s("Không có việc hay phím nào khớp “%@”.", "\(query)"))
                    .font(Typography.body).foregroundStyle(Palette.text3)
                    .frame(maxWidth: .infinity).padding(16)
                    .settingsWide()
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
                            if let target = buttonTarget, target.rowID == row.id {
                                buttonHint(target)
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "keyboard").foregroundStyle(Palette.text3)
                Text(
                    verbatim:
                        String(
                            localized: """
                                Bấm vào một phím để đổi, “+” để gán thêm phím, “Gán nút” để gán nút MIDI hay địa chỉ \
                                OSC. Phím menu \
                                như ⌘L, ⌘R giữ cố định; gán thêm phím cho chúng ở nhóm Trạng thái.
                                """)
                )
                .font(Typography.caption).foregroundStyle(Palette.text3)
            }
            .settingsWide()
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
        .onChange(of: environment.settingsImportRevision) { _, _ in
            // E8: vừa nhập cấu hình: đọc lại bảng phím, bỏ lần ghi phím dở và nút hoàn tác của bảng cũ.
            recorder.stop()
            undo = nil
            editor = KeyBindingEditor(environment.settings.value.keyBindings)
        }
        .onDisappear {
            recorder.stop()
            cancelButtonCapture()
        }
    }

    // MARK: - Dữ liệu

    private var allGroups: [KeyBindingGroup] {
        let macros = environment.sortedMacros.map { (id: $0.id, name: $0.name) }
        // Nhóm "Đèn" chỉ khi bật điều khiển đèn (TL.8 mục 7.9); tên cảnh theo thứ tự ô Đèn.
        let lights =
            environment.lighting.isEnabled
            ? environment.lighting.menuScenes.map {
                $0.stacking == .overlay ? UIText.s("%@ · chồng", "\($0.name)") : $0.name
            } : nil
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
        let buttons = editor.buttons(for: row.action, context: row.context)
        let capturing = buttonTarget?.rowID == row.id ? buttonTarget : nil
        let active = recording != nil || message?.rowID == row.id || capturing != nil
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
                .help(Text(verbatim: UIText.s("Gán thêm phím cho %@", "\(row.title)")))
                .accessibilityLabel(Text(verbatim: UIText.s("Gán thêm phím cho %@", "\(row.title)")))
                if !buttons.isEmpty || capturing != nil {
                    Rectangle().fill(Palette.line).frame(width: 1, height: 16)
                }
                ForEach(buttons, id: \.self) { trigger in
                    if capturing?.replacing == trigger {
                        captureChip
                    } else {
                        buttonChip(trigger, dim: row.missing) {
                            beginButtonCapture(row, replacing: trigger)
                        } remove: {
                            editor.remove(trigger: trigger, from: row.action, context: row.context)
                            message = nil
                            save()
                        }
                    }
                }
                if capturing != nil, capturing?.replacing == nil {
                    captureChip
                }
                Button {
                    beginButtonCapture(row, replacing: nil)
                } label: {
                    Text("Gán nút")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(Palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                }
                .buttonStyle(.plain)
                .help(Text("Nhấn một nút MIDI, hoặc nhập địa chỉ OSC"))
                .accessibilityLabel(Text(verbatim: UIText.s("Gán nút cho %@", "\(row.title)")))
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
        // R13: phím bạn gán từ trước mà nay là phím menu (bảng cũ bỏ sót) vẫn chạy như trước; dải viền cam và lời
        // gợi ý cho biết lệnh menu cùng phím không chạy bằng phím đó, bấm để đổi.
        let menuTitle = custom ? ReservedChords.menu[chord] : nil
        return Button(action: action) {
            HStack(spacing: 4) {
                if menuTitle != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Palette.late)
                }
                Text(verbatim: chord.displayText)
                    .font(Typography.numberSmall)
                    .foregroundStyle(dim ? Palette.textDisabled : Palette.text)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(
                        menuTitle != nil ? Palette.late : (custom ? Palette.accentLine : Palette.lineStrong),
                        lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(
            Text(
                verbatim: menuTitle.map {
                    UIText.s(
                        "%@ cũng là phím của lệnh menu “%@”: bấm phím này chạy việc của dòng này, lệnh menu không chạy. Bấm để đổi phím.",
                        chord.displayText, $0)
                } ?? String(localized: "Bấm để đổi phím")))
    }

    private var recordingChip: some View {
        Text("Bấm tổ hợp phím…")
            .font(Typography.caption)
            .foregroundStyle(Palette.accent)
            .frame(minWidth: 140, minHeight: 24)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.accent, lineWidth: 2))
            .onTapGesture { recorder.cancel() }
    }

    private var recordingHint: some View {
        notice(icon: "keyboard", tint: Palette.text2) {
            Text("Bấm tổ hợp phím mới. Esc huỷ, ⌫ gỡ phím. Lúc đang ghi, phím Trực tiếp tạm ngưng.")
        } actions: {
            Button("Huỷ") { recorder.cancel() }.buttonStyle(ControlButtonStyle(small: true))
        }
    }

    // MARK: - Gán nút (N11.4)

    private func buttonChip(
        _ trigger: ControlTrigger, dim: Bool, change: @escaping () -> Void, remove: @escaping () -> Void
    ) -> some View {
        let away = trigger.midi.map { environment.controlLink.isAway($0) } ?? false
        let faded = dim || away
        return Button(action: change) {
            HStack(spacing: 6) {
                Text(verbatim: trigger.midi != nil ? "MIDI" : "OSC")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(faded ? Palette.textDisabled : Palette.text3)
                Text(verbatim: Self.buttonText(trigger))
                    .font(Typography.numberSmall)
                    .foregroundStyle(faded ? Palette.textDisabled : Palette.text)
                if away {
                    Circle().fill(Palette.late).frame(width: 6, height: 6)
                }
            }
            .padding(.leading, 6).padding(.trailing, 8)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(
                        faded ? Palette.line : Palette.accentLine, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
        }
        .buttonStyle(.plain)
        .help(
            Text(
                verbatim: away
                    ? String(localized: "Bàn MIDI đang rút. Nút vẫn giữ, cắm lại là chạy tiếp.")
                    : String(localized: "Bấm để đổi nút"))
        )
        .contextMenu {
            Button("Gỡ nút", action: remove)
        }
    }

    /// Chữ ô nút: "Wing: Nốt 36" (bỏ kênh cho gọn, kênh hiện ở lời báo), "/qlab/go".
    static func buttonText(_ trigger: ControlTrigger) -> String {
        if let midi = trigger.midi {
            var short = midi
            short.channel = nil
            return short.displayText
        }
        return trigger.oscAddress ?? trigger.displayText
    }

    private var captureChip: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = environment.controlLink.capture.map {
                max(0, Int($0.deadline.timeIntervalSince(context.date).rounded(.up)))
            }
            Text(
                verbatim: left.map { UIText.s("Nhấn nút trên bàn MIDI… %@ giây", "\($0)") }
                    ?? String(localized: "Nhập địa chỉ OSC…")
            )
            .font(Typography.caption)
            .foregroundStyle(Palette.accent)
            .frame(minWidth: 172, minHeight: 24)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.accent, lineWidth: 2))
        }
        .onTapGesture { cancelButtonCapture() }
    }

    private func buttonHint(_ target: ButtonTarget) -> some View {
        let devices = environment.controlLink.connectedMIDI
        let deviceText = devices.isEmpty ? "" : " (\(devices.joined(separator: ", ")))"
        let listening = environment.controlLink.capture != nil
        let text: String =
            devices.isEmpty
            ? String(
                localized: "Chưa cắm bàn MIDI nào. Cắm bàn qua USB rồi bấm Gán nút lại, hoặc nhập địa chỉ OSC bên dưới."
            )
            : listening
                ? UIText.s(
                    """
                    Nhấn một nút, phím đàn hay cần gạt trên bàn MIDI đang cắm%@. Lần nhấn này không chạy việc \
                    nào. Esc huỷ.
                    """, "\(deviceText)")
                : String(
                    localized: "Hết 10 giây chưa nhấn nút. Bấm Gán nút để chờ lại, hoặc nhập địa chỉ OSC bên dưới.")
        return VStack(alignment: .leading, spacing: 0) {
            notice(icon: "pianokeys", tint: Palette.text2) {
                Text(verbatim: text)
            } actions: {
                Button("Huỷ") { cancelButtonCapture() }.buttonStyle(ControlButtonStyle(small: true))
                    .keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 8) {
                Text("Thiết bị chỉ gửi OSC? Địa chỉ").font(Typography.caption).foregroundStyle(Palette.text3)
                TextField("", text: $oscText, prompt: Text(verbatim: "/qlab/go"))
                    .textFieldStyle(.roundedBorder)
                    .font(Typography.numberSmall)
                    .frame(width: 200)
                    .onSubmit { assignOSC(target) }
                    .onChange(of: oscText) { _, _ in oscInvalid = false }
                Button("Gán địa chỉ") { assignOSC(target) }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(oscText.trimmingCharacters(in: .whitespaces).isEmpty)
                if oscInvalid {
                    Text("Địa chỉ phải bắt đầu bằng “/”, không khoảng trắng")
                        .font(Typography.caption).foregroundStyle(Palette.danger)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
            .background(Palette.bgWindow)
        }
    }

    private func beginButtonCapture(_ row: KeyBindingRow, replacing: ControlTrigger?) {
        recorder.stop()
        message = nil
        oscText = replacing?.oscAddress ?? ""
        oscInvalid = false
        let target = ButtonTarget(rowID: row.id, action: row.action, context: row.context, replacing: replacing)
        buttonTarget = target
        environment.controlLink.beginCapture { press in
            assignButton(.midi(press), target: target, confirmed: false)
        }
    }

    private func cancelButtonCapture() {
        environment.controlLink.cancelCapture()
        buttonTarget = nil
        oscText = ""
    }

    private func assignOSC(_ target: ButtonTarget) {
        guard let address = ControlTrigger.normalizedOSCAddress(oscText) else {
            oscInvalid = true
            return
        }
        environment.controlLink.cancelCapture()
        assignButton(.osc(address), target: target, confirmed: false)
    }

    private func assignButton(_ trigger: ControlTrigger, target: ButtonTarget, confirmed: Bool) {
        buttonTarget = nil
        oscText = ""
        let result = editor.assign(
            trigger: trigger, to: target.action, context: target.context, replacing: target.replacing,
            confirmed: confirmed)
        switch result {
        case .assigned:
            save()
            message = ShortcutMessage(rowID: target.rowID, kind: .buttonAssigned(trigger))
        case .confirmMove(let other):
            message = ShortcutMessage(rowID: target.rowID, kind: .buttonMove(trigger, target, from: other))
        case .rejected(let issue):
            message = ShortcutMessage(rowID: target.rowID, kind: .buttonRejected(issue, trigger))
        case .confirmClicker:
            // Chỉ phím bấm chuyển trang mới hỏi; nút MIDI, địa chỉ OSC không thay phím nên không tới đây.
            message = nil
        }
    }

    // MARK: - Ghi phím

    private func beginRecording(_ row: KeyBindingRow, replacing: KeyChord?) {
        cancelButtonCapture()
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

    private func assign(
        _ chord: KeyChord, target: KeyRecorder.Target, confirmed: Bool, clickerConfirmed: Bool = false
    ) {
        let result = editor.assign(
            chord, to: target.action, context: target.context, replacing: target.replacing, confirmed: confirmed,
            clickerConfirmed: clickerConfirmed)
        switch result {
        case .assigned(let notes):
            save()
            message = notes.first.map { ShortcutMessage(rowID: target.rowID, kind: .note($0, chord)) }
        case .confirmMove(let other):
            message = ShortcutMessage(rowID: target.rowID, kind: .move(chord, target, from: other))
        case .rejected(let issue):
            message = ShortcutMessage(rowID: target.rowID, kind: .rejected(issue, chord))
        case .confirmClicker:
            message = ShortcutMessage(rowID: target.rowID, kind: .clickerReplace(chord, target))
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
            let tail = alone ? UIText.s(" “%@” sẽ không còn phím.", "\(title(other))") : ""
            notice(icon: "exclamationmark.triangle", tint: Palette.late) {
                Text(
                    verbatim:
                        UIText.s(
                            "%@ đang là phím của “%@”. Chuyển %@ sang ", "\(chord.displayText)", "\(title(other))",
                            "\(chord.displayText)")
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
        case .buttonAssigned(let trigger):
            notice(icon: "checkmark", tint: Palette.ok) {
                Text(verbatim: Self.assignedText(trigger))
            } actions: {
                Button("Đã hiểu") { self.message = nil }.buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
        case .buttonMove(let trigger, let target, let other):
            notice(icon: "exclamationmark.triangle", tint: Palette.late) {
                Text(
                    verbatim:
                        UIText.s(
                            "Nút %@ đang là nút của “%@”. Chuyển nút sang ", "\(Self.buttonText(trigger))",
                            "\(title(other))")
                        + "“\(title(target.action))”?")
            } actions: {
                Button("Huỷ") { self.message = nil }.buttonStyle(ControlButtonStyle(small: true))
                Button("Chuyển nút") { assignButton(trigger, target: target, confirmed: true) }
                    .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            }
        case .buttonRejected(_, let trigger):
            notice(icon: "nosign", tint: Palette.danger) {
                Text(
                    verbatim:
                        UIText.s(
                            """
                            %@ thuộc bảng địa chỉ cố định /trinhchieu/… (đã có việc riêng). Chọn địa chỉ khác.
                            """, "\(Self.buttonText(trigger))"))
            } actions: {
                EmptyView()
            }
        case .clicker(let chord, let target):
            notice(icon: "exclamationmark.triangle", tint: Palette.late) {
                Text(
                    verbatim:
                        UIText.s(
                            """
                            Gỡ %@ thì “Trang kế” không còn phím của bấm chuyển trang không dây (→, PageDown). Vẫn gỡ?
                            """, "\(chord.displayText)"))
            } actions: {
                Button("Giữ") { self.message = nil }.buttonStyle(ControlButtonStyle(small: true))
                Button("Gỡ phím") { remove(chord, target: target, confirmed: true) }
                    .buttonStyle(ControlButtonStyle(kind: .danger, small: true))
            }
        case .clickerReplace(let chord, let target):
            let old = target.replacing?.displayText ?? ""
            notice(icon: "exclamationmark.triangle", tint: Palette.late) {
                Text(
                    verbatim:
                        UIText.s(
                            """
                            Đổi %@ thành %@ thì “Trang kế” không còn phím của bấm chuyển trang không dây (→, PageDown). \
                            Vẫn đổi?
                            """, old, "\(chord.displayText)"))
            } actions: {
                Button("Giữ") { self.message = nil }.buttonStyle(ControlButtonStyle(small: true))
                Button("Đổi phím") { assign(chord, target: target, confirmed: false, clickerConfirmed: true) }
                    .buttonStyle(ControlButtonStyle(kind: .danger, small: true))
            }
        }
    }

    static func rejectText(_ issue: KeyBindingIssue, _ chord: KeyChord) -> String {
        switch issue {
        case .reservedMenu(let title):
            return UIText.s("%@ đang mở “%@” (phím menu, cố định). Chọn phím khác.", "\(chord.displayText)", "\(title)")
        default:
            return UIText.s("%@ là phím của macOS, không gán được. Chọn phím khác.", "\(chord.displayText)")
        }
    }

    private func noteText(_ issue: KeyBindingIssue, _ chord: KeyChord) -> String {
        switch issue {
        case .shadowsStageBoard(let stage):
            return UIText.s(
                "Đã gán %@. Khi Bảng Sân khấu đang mở, phím %@ chạy “%@” thay vì việc này.", "\(chord.displayText)",
                "\(chord.displayText)", "\(title(stage))")
        default:
            return UIText.s(
                "Đã gán %@. Phím chữ không chạy khi con trỏ đang ở ô chữ (ô tìm, ô địa chỉ câu).",
                "\(chord.displayText)")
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
            Text("Đã trả mặc định cả bảng phím").font(Typography.body).foregroundStyle(Palette.text)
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
        case clickerReplace(KeyChord, KeyRecorder.Target)
        case buttonAssigned(ControlTrigger)
        case buttonMove(ControlTrigger, ButtonTarget, from: ControlAction)
        case buttonRejected(KeyBindingIssue, ControlTrigger)
    }

    var rowID: String
    var kind: Kind
}

/// Dòng đang gán nút MIDI hay địa chỉ OSC ở tab Phím tắt (N11.4).
struct ButtonTarget: Equatable {
    var rowID: String
    var action: ControlAction
    var context: ControlContext
    /// Nút cũ khi bấm vào ô nút để đổi.
    var replacing: ControlTrigger?
}

extension ShortcutsSettingsTab {
    /// Lời báo gán xong: "Đã gán Wing: Nốt 41 (kênh 1)…".
    static func assignedText(_ trigger: ControlTrigger) -> String {
        if let midi = trigger.midi {
            let channel = midi.channel.map { UIText.s(" (kênh %@)", "\(Int($0) + 1)") } ?? ""
            let device = midi.device.map { UIText.s("bàn %@", "\($0)") } ?? String(localized: "bàn MIDI")
            return UIText.s(
                "Đã gán %@%@. Nút chỉ chạy khi %@ đang cắm; rút ra cắm lại vẫn giữ.", "\(buttonText(trigger))",
                "\(channel)", "\(device)")
        }
        return UIText.s(
            """
            Đã gán địa chỉ OSC %@. Chạy khi Nhận lệnh OSC đang bật ở Cài đặt › Thiết bị; việc không an \
            toàn cho remote sẽ bị bỏ.
            """, "\(buttonText(trigger))")
    }
}
