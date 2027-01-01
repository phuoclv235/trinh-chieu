import CoreModel
import SwiftUI

/// Hộp Quản lý Thao tác nhanh (TD.4 PR 2b, mẫu `design/service-flow.html?state=macros`, Phuoc duyệt như mẫu
/// 2026-12-15): danh sách bên trái, tên và các bước bên phải (dời lên xuống, xoá), "Thêm bước" dùng chung trình đơn với
/// Hành động theo trang trừ lệnh sang trang và chạy Thao tác nhanh khác; chân hộp có Chạy thử, ghim vào Bảng bấm nhanh,
/// xoá vào thùng rác. Sửa là lưu ngay; `⌘Z` hoàn tác bước sửa gần nhất trong hộp (hoặc lần xoá). Đang Khoá: chỉ xem và
/// Chạy thử.
struct MacroManagerSheet: View {
    let request: MacroManagerRequest
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var selection: UUID?
    @State private var draftName = ""
    /// Bản trước mỗi lần sửa trong hộp, để `⌘Z`.
    @State private var history: [Macro] = []
    /// Bảng "Lưu đang chiếu" lồng trong hộp (TD.10); lưu xong thì chọn Thao tác nhanh mới.
    @State private var capturing: MacroCaptureRequest?

    var body: some View {
        let macros = environment.sortedMacros
        VStack(spacing: 0) {
            header
            if !environment.canEditMacros {
                lockBar
            }
            if macros.isEmpty {
                emptyState
            } else {
                HStack(spacing: 0) {
                    list(macros)
                        .frame(width: 248)
                        .background(Palette.bgPanel)
                    Rectangle().fill(Palette.line).frame(width: 1)
                    if let macro = selectedMacro(in: macros) {
                        editor(macro)
                    } else {
                        Spacer()
                    }
                }
                .frame(minHeight: 380)
                Hairline()
                if let macro = selectedMacro(in: macros) {
                    footer(macro)
                }
            }
        }
        .frame(width: macros.isEmpty ? 520 : 760)
        .background(Palette.bgOverlay)
        .onAppear {
            selection = request.selection ?? macros.first?.id
            syncName()
        }
        .onChange(of: selection) { _, _ in
            history = []
            syncName()
        }
        .sheet(item: $capturing) { request in
            MacroCaptureSheet(request: request) { id in selection = id }
        }
        .background {
            // Phím tắt trong hộp: nút vô hình (nút `.hidden()` không nhận phím).
            ZStack {
                Button {
                    undo()
                } label: {
                    EmptyView()
                }
                .keyboardShortcut("z", modifiers: .command)
                Button {
                    create()
                } label: {
                    EmptyView()
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    // MARK: - Khung

    private var header: some View {
        HStack(spacing: 12) {
            Text("Thao tác nhanh")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            Spacer(minLength: 0)
            IconButton(systemImage: "xmark", label: "Close", small: true) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var lockBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill").font(.system(size: 11))
            Text("Đang Khoá khi đang nhóm: xem và Chạy thử được, sửa bị tắt. Mở khoá bằng ⌘L.")
                .font(Typography.caption)
        }
        .foregroundStyle(Palette.text2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .background(Palette.bgStage)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "bolt").font(.system(size: 22, weight: .light)).foregroundStyle(Palette.text3)
            Text("Chưa có Thao tác nhanh nào")
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
            Text(verbatim: Self.emptyText)
                .font(Typography.body)
                .foregroundStyle(Palette.text2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                create()
            } label: {
                Label {
                    Text("Thao tác nhanh mới")
                } icon: {
                    Image(systemName: "plus")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!environment.canEditMacros)
            captureButton
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
    }

    /// "Lưu đang chiếu…" (TD.10): không ghim sẵn khi mở từ hộp; vẫn dùng được khi đang Khoá (chỉ thêm, không sửa).
    private var captureButton: some View {
        Button {
            capturing = MacroCaptureRequest(pinAt: nil, pinsByDefault: false)
        } label: {
            Label {
                Text("Lưu đang chiếu…")
            } icon: {
                Image(systemName: "camera.viewfinder")
            }
        }
        .disabled(environment.library == nil)
        .help(Text("Lưu Cảnh, trang, Nền, Clip, Lớp phủ, Âm thanh đang lên thành một Thao tác nhanh (⌃⌥⌘S)"))
    }

    // MARK: - Danh sách

    private func list(_ macros: [Macro]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(macros) { macro in
                    MacroListRow(macro: macro, isSelected: macro.id == selection)
                        .contentShape(Rectangle())
                        .onTapGesture { selection = macro.id }
                        .contextMenu { rowMenu(macro) }
                }
                Button {
                    create()
                } label: {
                    Label {
                        Text("Thao tác nhanh mới")
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                .buttonStyle(.hoverPlain)
                .font(Typography.small)
                .foregroundStyle(Palette.text2)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .disabled(!environment.canEditMacros)
                .help(Text("Thao tác nhanh mới (⌘N)"))
                captureButton
                    .buttonStyle(.hoverPlain)
                    .font(Typography.small)
                    .foregroundStyle(Palette.text2)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
            }
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder private func rowMenu(_ macro: Macro) -> some View {
        let editable = environment.canEditMacros
        Button {
            environment.runMacroNow(macro.id)
        } label: {
            Text("Chạy")
        }
        QuickPinButton(target: .macro(macro.id))
        AssignShortcutMenuItem(action: .runMacro(macro.id))
        Divider()
        Button {
            if let copy = environment.duplicateMacro(macro.id) {
                selection = copy
            }
        } label: {
            Text("Nhân bản")
        }
        .disabled(!editable)
        Divider()
        Button(role: .destructive) {
            delete(macro.id)
        } label: {
            Text("Xoá vào thùng rác")
        }
        .disabled(!editable)
    }

    // MARK: - Sửa

    private func editor(_ macro: Macro) -> some View {
        let editable = environment.canEditMacros
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tên").font(Typography.caption).foregroundStyle(Palette.text2)
                    TextField(text: $draftName) { Text("Tên Thao tác nhanh") }
                        .textFieldStyle(.roundedBorder)
                        .disabled(!editable)
                        .onSubmit { commitName(macro) }
                        .onChange(of: draftName) { _, _ in commitName(macro) }
                }
                HStack {
                    Text("Các bước").font(Typography.caption).foregroundStyle(Palette.text2)
                    Spacer()
                    Text(
                        verbatim: UIText.s(
                            "%@ / %@ · chạy lần lượt từ trên xuống", "\(macro.steps.count)", "\(Macro.maxSteps)")
                    )
                    .font(Typography.small)
                    .monospacedDigit()
                    .foregroundStyle(Palette.text3)
                }
                if macro.steps.isEmpty {
                    Text("Chưa có bước nào")
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                }
                VStack(spacing: 6) {
                    ForEach(Array(macro.steps.enumerated()), id: \.offset) { index, step in
                        stepRow(step, at: index, in: macro, editable: editable)
                    }
                }
                SlideActionAddMenu(title: String(localized: "Thêm bước"), includeMacros: false, forMacro: true) {
                    action in
                    change(macro) { $0.append(action) }
                }
                .disabled(!editable || macro.steps.count >= Macro.maxSteps)
                .help(
                    Text(
                        verbatim: macro.steps.count >= Macro.maxSteps
                            ? String(localized: "Đã đủ 32 bước") : String(localized: "Thêm bước")))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func stepRow(_ step: SlideAction, at index: Int, in macro: Macro, editable: Bool) -> some View {
        let line = SlideActionText.line(step, environment: environment)
        return HStack(alignment: .top, spacing: 6) {
            Text(verbatim: "\(index + 1)")
                .font(Typography.small)
                .monospacedDigit()
                .foregroundStyle(Palette.text3)
                .frame(width: 18, alignment: .trailing)
                .padding(.top, 1)
            Image(systemName: line.isMissing ? "exclamationmark.triangle" : line.icon)
                .font(.system(size: 11))
                .foregroundStyle(line.isMissing ? Palette.late : line.isDimmed ? Palette.textDisabled : Palette.text3)
                .frame(width: 14)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: line.text)
                    .font(Typography.small)
                    .foregroundStyle(
                        line.isMissing ? Palette.late : line.isDimmed ? Palette.textDisabled : Palette.text
                    )
                    .fixedSize(horizontal: false, vertical: true)
                if line.isMissing {
                    Text("Bước này sẽ bỏ qua, các bước khác vẫn chạy")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.late)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LightFadeAccessory(action: step) { fade in
                change(macro) { ItemActionsEditing.setLightFade(fade, at: index, in: &$0) }
            }
            .disabled(!editable)
            RecordingMinutesAccessory(action: step) { minutes in
                change(macro) { ItemActionsEditing.setRecordingMinutes(minutes, at: index, in: &$0) }
            }
            .disabled(!editable)
            IconButton(systemImage: "chevron.up", label: "Lên trên", small: true) {
                change(macro) { $0.swapAt(index, index - 1) }
            }
            .disabled(!editable || index == 0)
            IconButton(systemImage: "chevron.down", label: "Xuống dưới", small: true) {
                change(macro) { $0.swapAt(index, index + 1) }
            }
            .disabled(!editable || index >= macro.steps.count - 1)
            IconButton(systemImage: "xmark", label: "Xoá bước", small: true) {
                change(macro) { $0.remove(at: index) }
            }
            .disabled(!editable)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(line.isMissing ? Palette.late.opacity(0.45) : Palette.line, lineWidth: 1)
        )
    }

    private func footer(_ macro: Macro) -> some View {
        let slot = environment.quickSlotIndex(ofMacro: macro.id)
        let editable = environment.canEditMacros
        return HStack(spacing: 8) {
            Button {
                environment.runMacroNow(macro.id)
            } label: {
                Label {
                    Text("Chạy thử")
                } icon: {
                    Image(systemName: "play.fill")
                }
            }
            .help(Text("Chạy như bấm thật: đang Tập dượt thì chỉ lên xem trước"))
            Button {
                environment.toggleQuickPin(.macro(macro.id))
            } label: {
                Label {
                    Text(
                        verbatim: slot.map {
                            UIText.s(
                                "Đã ghim vào Bảng bấm nhanh · trang %@ ô %@", "\($0 / QuickBoard.pageSize + 1)",
                                "\($0 % QuickBoard.pageSize + 1)")
                        }
                            ?? String(localized: "Ghim vào Bảng bấm nhanh"))
                } icon: {
                    Image(systemName: slot == nil ? "pin" : "pin.fill")
                }
            }
            .buttonStyle(.borderless)
            .disabled(!environment.canEditQuickBoard)
            .help(Text(verbatim: slot == nil ? "Ghim vào ô kế sau các ô đã ghim" : "Bấm để gỡ khỏi Bảng bấm nhanh"))
            Spacer()
            Button(role: .destructive) {
                delete(macro.id)
            } label: {
                Label {
                    Text("Xoá vào thùng rác")
                } icon: {
                    Image(systemName: "trash")
                }
            }
            .buttonStyle(.borderless)
            .disabled(!editable)
        }
        .controlSize(.small)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Việc

    private func selectedMacro(in macros: [Macro]) -> Macro? {
        macros.first { $0.id == selection } ?? macros.first
    }

    private func syncName() {
        draftName = selection.flatMap { environment.library?.macros[$0]?.name } ?? ""
    }

    private func commitName(_ macro: Macro) {
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != macro.name else { return }
        remember(macro)
        environment.renameMacro(macro.id, to: trimmed)
    }

    private func change(_ macro: Macro, _ edit: (inout [SlideAction]) -> Void) {
        var steps = macro.steps
        edit(&steps)
        remember(macro)
        environment.setMacroSteps(macro.id, steps)
    }

    /// Giữ bản trước khi sửa; tên gõ liền nhau chỉ giữ một bản.
    private func remember(_ macro: Macro) {
        if let last = history.last, last.id == macro.id, last.steps == macro.steps, last.name != macro.name {
            return
        }
        history.append(macro)
        if history.count > 50 {
            history.removeFirst()
        }
    }

    private func undo() {
        // G25: sửa gần nhất của thao tác đang chọn trước, rồi mới tới thao tác đã xoá từ trước. Xoá làm đổi lựa chọn nên
        // lịch sử sửa đã trống ngay sau một lần xoá: ⌘Z liền sau đó vẫn lấy lại thao tác vừa xoá.
        if history.isEmpty {
            environment.undoMacroDelete()
            return
        }
        guard environment.canEditMacros, let previous = history.popLast() else { return }
        environment.renameMacro(previous.id, to: previous.name)
        environment.setMacroSteps(previous.id, previous.steps)
        if previous.id == selection {
            draftName = previous.name
        }
    }

    private func create() {
        guard let id = environment.createMacro() else { return }
        selection = id
    }

    private func delete(_ id: UUID) {
        let macros = environment.sortedMacros
        let index = macros.firstIndex { $0.id == id } ?? 0
        environment.deleteMacro(id)
        let remaining = environment.sortedMacros
        selection = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
    }

    static let emptyText =
        String(
            localized: "Gom vài việc hay làm cùng lúc (đổi cảnh, đổi nền, dừng nhạc, chạy đồng hồ) thành một nút bấm.")
}

/// Một dòng của danh sách Thao tác nhanh: tên, số bước, phím trên Bảng bấm nhanh, số bước mất đích, dấu ghim.
private struct MacroListRow: View {
    let macro: Macro
    let isSelected: Bool
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let slot = environment.quickSlotIndex(ofMacro: macro.id)
        let missing = macro.steps.filter { SlideActionText.line($0, environment: environment).isMissing }.count
        HStack(spacing: 8) {
            Image(systemName: "bolt").font(.system(size: 12)).foregroundStyle(Palette.text3).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: macro.name.isEmpty ? String(localized: "Chưa đặt tên") : macro.name)
                    .font(Typography.body)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Text(
                    verbatim: AppEnvironment.macroSubtitle(steps: macro.steps.count, slot: slot, missing: missing)
                )
                .font(Typography.caption)
                .foregroundStyle(missing > 0 ? Palette.late : Palette.text3)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if slot != nil {
                Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Palette.text3)
                    .help(Text("Đã ghim vào Bảng bấm nhanh"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(isSelected ? Palette.accentSoft : Color.clear)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle().fill(Palette.accent).frame(width: 2)
            }
        }
    }
}
