import CoreModel
import SwiftUI

/// Khi phát hết (T1.19 PR 3, mẫu `design/end-action.html` Phuoc duyệt 2026-12-17): biểu tượng, câu chữ, trình đơn
/// bốn chế độ cho thẻ video và đổi ý tại chỗ ở hàng lớp, ô chọn media "Phát tiếp…".
enum EndActionText {
    /// Biểu tượng của chế độ: vòng mũi tên (Lặp), vạch chặn (Dừng ở khung cuối), mũi tên xuống đáy (Trả lớp), mũi tên
    /// nối sang ô (Phát tiếp).
    static func icon(_ action: EndAction) -> String {
        switch action {
        case .loop: return "repeat"
        case .hold: return "arrow.right.to.line"
        case .clear: return "arrow.down.to.line"
        case .cue: return "arrow.turn.down.right"
        }
    }

    static func title(_ action: EndAction) -> String {
        switch action {
        case .loop: return String(localized: "Lặp")
        case .hold: return String(localized: "Dừng ở khung cuối")
        case .clear: return String(localized: "Trả lớp")
        case .cue: return String(localized: "Phát tiếp…")
        }
    }

    /// Chú thích một dòng dưới tên chế độ trong trình đơn.
    static func detail(_ action: EndAction) -> String {
        switch action {
        case .loop: return String(localized: "Nền chuyển động. Tự chọn cho video không tiếng, tới 90 giây.")
        case .hold: return String(localized: "Clip nội dung. Tự chọn cho video có tiếng hoặc dài hơn 90 giây.")
        case .clear: return String(localized: "Hết thì lớp mờ dần: nền về theo trang, lớp phủ trống.")
        case .cue: return String(localized: "Hết thì media bạn chỉ định lên cùng lớp.")
        }
    }

    /// Dòng báo trước ở mười giây cuối: "rồi giữ khung cuối", "rồi → Nền chào mừng".
    static func then(_ action: EndAction, cueName: String?) -> String {
        switch action {
        case .loop: return String(localized: "rồi lặp lại")
        case .hold: return String(localized: "rồi giữ khung cuối")
        case .clear: return String(localized: "rồi trả lớp")
        case .cue: return "rồi → \(cueName ?? "media đã mất")"
        }
    }

    /// Bốn chế độ theo thứ tự trình đơn; dòng Phát tiếp giữ đích đang đặt (nếu có) để dấu chọn đúng.
    static func choices(current: EndAction) -> [EndAction] {
        let cue: EndAction
        if case .cue = current { cue = current } else { cue = .cue(MediaID("")) }
        return [.loop, .hold, .clear, cue]
    }

    static func sameMode(_ lhs: EndAction, _ rhs: EndAction) -> Bool {
        switch (lhs, rhs) {
        case (.loop, .loop), (.hold, .hold), (.clear, .clear), (.cue, .cue): return true
        default: return false
        }
    }
}

/// Các dòng của trình đơn Khi phát hết cho một media (thẻ, chuột phải, Bảng bấm nhanh). Dòng "Phát tiếp…" mở ô chọn
/// đích qua `onPickCue`.
struct EndActionMenuItems: View {
    let info: MediaAssetInfo
    let onPickCue: () -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let current = info.effectiveEndAction
        let isAuto = info.endAction == nil
        ForEach(Array(EndActionText.choices(current: current).enumerated()), id: \.offset) { _, choice in
            Toggle(
                isOn: Binding(
                    get: { EndActionText.sameMode(choice, current) },
                    set: { _ in
                        if case .cue = choice {
                            onPickCue()
                        } else {
                            environment.setEndAction(info, choice)
                        }
                    })
            ) {
                Label {
                    Text(verbatim: label(choice, current: current, isAuto: isAuto))
                } icon: {
                    Image(systemName: EndActionText.icon(choice))
                }
            }
            .help(Text(verbatim: EndActionText.detail(choice)))
        }
        if !isAuto {
            Divider()
            Button {
                environment.setEndAction(info, nil)
            } label: {
                let suggested = EndAction.suggested(kind: info.kind, duration: info.duration, hasAudio: info.hasAudio)
                Text(verbatim: UIText.s("Về tự chọn (%@)", "\(EndActionText.title(suggested))"))
            }
        }
    }

    private func label(_ choice: EndAction, current: EndAction, isAuto: Bool) -> String {
        var text = EndActionText.title(choice)
        if case .cue(let id) = choice, EndActionText.sameMode(choice, current), let name = mediaName(id) {
            text = UIText.s("Phát tiếp %@…", "\(name)")
        }
        if isAuto, EndActionText.sameMode(choice, current) {
            text += String(localized: " · tự chọn")
        }
        return text
    }

    private func mediaName(_ id: MediaID) -> String? {
        environment.library?.media[id]?.originalName
    }
}

/// Biểu tượng Khi phát hết ở góc thẻ video: luôn hiện, bấm mở trình đơn bốn dòng (không xoay vòng, tránh lỡ tay khi
/// đang chiếu). Đích "Phát tiếp" đã mất thì hiện dấu cảnh báo.
struct EndActionBadge: View {
    let info: MediaAssetInfo
    let onPickCue: () -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let action = info.effectiveEndAction
        let cueMissing = environment.isCueMissing(action)
        let locked = environment.show?.state.isLocked == true
        Menu {
            EndActionMenuItems(info: info, onPickCue: onPickCue)
        } label: {
            Image(systemName: cueMissing ? "exclamationmark.triangle.fill" : EndActionText.icon(action))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(cueMissing ? Palette.late : Palette.text)
                .frame(width: 24, height: 20)
                .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgStage.opacity(0.85)))
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.hoverPlain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(locked)
        .help(Text(verbatim: helpText(action, cueMissing: cueMissing, locked: locked)))
        .accessibilityLabel(Text(verbatim: UIText.s("Khi phát hết: %@", "\(EndActionText.title(action))")))
    }

    private func helpText(_ action: EndAction, cueMissing: Bool, locked: Bool) -> String {
        if locked { return String(localized: "Đang khoá khi đang nhóm: bấm ⌘L để mở khoá rồi đổi") }
        if cueMissing {
            return String(localized: "Media phát tiếp không còn trong thư viện: hết clip sẽ giữ khung cuối")
        }
        var text = UIText.s("Khi phát hết: %@", "\(EndActionText.title(action))")
        if case .cue(let id) = action, let name = environment.library?.media[id]?.originalName {
            text = UIText.s("Khi phát hết: phát tiếp %@", "\(name)")
        }
        if info.endAction == nil { text = UIText.s("%@ (tự chọn)", text) }
        return UIText.s("%@. ⌥L bật tắt Lặp", text)
    }
}

/// Ô chọn media "Phát tiếp…": tìm không dấu, danh sách có hình nhỏ, `↩` chọn dòng đầu. Chỉ video và ảnh (lớp Âm thanh
/// có hàng chờ riêng), bỏ chính media nguồn.
struct CuePickerSheet: View {
    let sourceID: MediaID?
    let title: String
    let onPick: (MediaID) -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let results = candidates
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.text)
            TextField(text: $query, prompt: Text("Tìm media")) {
                Text("Tìm media")
            }
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                if let first = results.first { choose(first.id) }
            }
            List(results, id: \.id) { info in
                Button {
                    choose(info.id)
                } label: {
                    HStack(spacing: 8) {
                        MediaThumbnailView(info: info, isMissing: environment.content?.mediaURL(info.id) == nil)
                            .frame(width: 48, height: 27)
                        Text(verbatim: info.originalName)
                            .font(Typography.control)
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        if let duration = info.duration, info.kind == .video {
                            Text(verbatim: LibraryRows.duration(duration))
                                .font(Typography.numberSmall)
                                .foregroundStyle(Palette.text3)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
            }
            .frame(minHeight: 260)
            HStack {
                Text("↩ chọn dòng đầu")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.text3)
                Spacer()
                Button("Huỷ") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 420)
    }

    private var candidates: [MediaAssetInfo] {
        let all = (environment.library?.media.values).map(Array.init) ?? []
        let needle = Self.fold(query.trimmingCharacters(in: .whitespaces))
        return all.filter { info in
            info.kind != .audio && info.id != sourceID
                && (needle.isEmpty || Self.fold(info.originalName).contains(needle))
        }
        .sorted { $0.originalName.localizedStandardCompare($1.originalName) == .orderedAscending }
    }

    private func choose(_ id: MediaID) {
        onPick(id)
        dismiss()
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
    }
}

/// Đổi ý tại chỗ cho lần phát đang ở một lớp (dải lớp): không sửa thư viện, mất khi lớp đổi nội dung.
struct LayerEndActionMenu: View {
    let end: LayerItem.EndState
    let onChange: (EndAction?) -> Void
    let onPickCue: () -> Void

    var body: some View {
        Menu {
            Section {
                Toggle(
                    isOn: Binding(get: { EndActionText.sameMode(end.action, .loop) }, set: { _ in onChange(.loop) })
                ) {
                    Label("Lặp", systemImage: EndActionText.icon(.loop))
                }
                Toggle(
                    isOn: Binding(get: { EndActionText.sameMode(end.action, .hold) }, set: { _ in onChange(.hold) })
                ) {
                    Label(
                        end.loopsNow ? String(localized: "Dừng sau vòng này") : String(localized: "Dừng ở khung cuối"),
                        systemImage: EndActionText.icon(.hold)
                    )
                }
                Toggle(
                    isOn: Binding(get: { EndActionText.sameMode(end.action, .clear) }, set: { _ in onChange(.clear) })
                ) {
                    Label(
                        end.loopsNow ? String(localized: "Trả lớp sau vòng này") : String(localized: "Trả lớp"),
                        systemImage: EndActionText.icon(.clear))
                }
                Toggle(
                    isOn: Binding(
                        get: { EndActionText.sameMode(end.action, .cue(MediaID(""))) }, set: { _ in onPickCue() })
                ) {
                    Label(
                        end.loopsNow ? String(localized: "Phát tiếp sau vòng này…") : String(localized: "Phát tiếp…"),
                        systemImage: EndActionText.icon(.cue(MediaID(""))))
                }
            } header: {
                Text("Lần phát này")
            }
            if end.isOverride {
                Divider()
                Button {
                    onChange(nil)
                } label: {
                    Text("Theo thiết lập của media")
                }
            }
        } label: {
            Image(systemName: end.cueMissing ? "exclamationmark.triangle.fill" : EndActionText.icon(end.action))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(end.cueMissing ? Palette.late : (end.isOverride ? Palette.accent : Palette.text2))
                .frame(width: 22, height: 24)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.hoverPlain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Text(verbatim: UIText.s("Khi phát hết (lần phát này): %@", "\(EndActionText.title(end.action))")))
        .accessibilityLabel(Text(verbatim: UIText.s("Khi phát hết: %@", "\(EndActionText.title(end.action))")))
    }
}
