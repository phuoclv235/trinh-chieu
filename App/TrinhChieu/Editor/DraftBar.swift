import CoreModel
import SwiftUI

/// Dải nháp cao 36 px dưới thanh công cụ của trình soạn (T1.14; kiểu khay cam nhạt theo `design/editor-lean.html`).
/// Chỉ hiện khi bài đang soạn đang lên màn hoặc còn bản giữ. Công tắc Live nằm ở đây: tắt (mặc định) là bản nháp,
/// bật là mỗi thay đổi lên màn ngay.
struct DraftBar: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var confirmDiscard = false

    var body: some View {
        let editing = environment.presentationEditing
        let state = DraftBarModel.state(
            onAir: environment.editingIsOnAir, holdsLive: editing.holdsLive, hasHeld: editing.heldChanges != nil,
            externalChange: editing.externalChange)
        if state != .hidden {
            HStack(spacing: 12) {
                content(state, editing: editing)
            }
            .font(Typography.caption)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: LiveTray.radius, style: .continuous)
                    .fill(state == .conflict ? Palette.late.opacity(0.14) : Palette.accentSoft)
            )
            .padding(.horizontal, LiveTray.gap)
            .padding(.bottom, LiveTray.gap)
            .accessibilityElement(children: .contain)
            .confirmationDialog(
                Text(verbatim: UIText.s("Bỏ %@ thay đổi chưa lên màn?", "\(environment.heldChangeCount)")),
                isPresented: $confirmDiscard
            ) {
                Button(role: .destructive) {
                    environment.discardHeldChanges()
                } label: {
                    Text("Bỏ nháp")
                }
                Button(role: .cancel) {
                    confirmDiscard = false
                } label: {
                    Text("Giữ lại")
                }
            } message: {
                Text("Bài trở về đúng như đang chiếu trên màn.")
            }
        }
    }

    @ViewBuilder
    private func content(_ state: DraftBarModel.State, editing: PresentationEditing) -> some View {
        switch state {
        case .hidden:
            EmptyView()
        case .conflict:
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late)
            Text("Bài này vừa được sửa ở nơi khác")
                .fontWeight(.semibold)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .help(Text("Bản nháp của bạn vẫn còn, chưa lên màn."))
            Spacer(minLength: 8)
            Button {
                environment.takeExternalVersion()
            } label: {
                Text("Lấy bản mới")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Button {
                environment.keepHeldDraft()
            } label: {
                Text("Giữ bản nháp của tôi")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
        case .onAirClean, .live, .draft:
            onAirLabel
            if state == .draft {
                Text(verbatim: UIText.s("%@ thay đổi chưa lên màn", "\(environment.heldChangeCount)"))
                    .foregroundStyle(Palette.text2)
                    .lineLimit(1)
                    .help(restoredHint(editing))
            }
            Spacer(minLength: 8)
            LiveSwitch(isOn: !editing.holdsLive) { environment.setEditorHoldsLive(!$0) }
            if state == .draft {
                Button {
                    confirmDiscard = true
                } label: {
                    Text("Bỏ nháp")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                Button {
                    environment.applyHeldChanges()
                } label: {
                    HStack(spacing: 6) {
                        Text("Áp dụng")
                        KeyCap(keys: "⌘↩", bare: true)
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                .keyboardShortcut(.return, modifiers: .command)
                .help(Text("Đưa bản nháp lên màn, chữ hoà tan, giữ trang đang chiếu"))
            }
        }
    }

    private var onAirLabel: some View {
        HStack(spacing: 6) {
            Lamp(style: .breathing(Palette.accent))
            Text("Đang lên màn").fontWeight(.semibold).foregroundStyle(Palette.text)
        }
        .fixedSize()
    }

    private func restoredHint(_ editing: PresentationEditing) -> String {
        editing.restoredAt.map { UIText.s("Khôi phục từ bản nháp lúc %@", "\(DraftBarModel.time($0))") } ?? ""
    }
}

/// Công tắc Live trong dải nháp: nhãn đứng trước, cùng hình công tắc với bảng thuộc tính.
private struct LiveSwitch: View {
    let isOn: Bool
    let onChange: (Bool) -> Void
    @State private var isHovered = false

    var body: some View {
        Button {
            onChange(!isOn)
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: "Live")
                SwitchKnob(isOn: isOn)
            }
            .padding(.horizontal, 6)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius).fill(isHovered ? Palette.hoverLift : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .foregroundStyle(isOn || isHovered ? Palette.text : Palette.text2)
        .accessibilityValue(Text(verbatim: isOn ? String(localized: "Bật") : String(localized: "Tắt")))
        .help(
            isOn
                ? Text("Live bật: gõ tới đâu lên màn tới đó")
                : Text("Live tắt: sửa vào bản nháp"))
    }
}

/// Trạng thái của dải nháp, tách ra để test.
enum DraftBarModel {
    enum State: Equatable {
        case hidden
        /// Đang lên màn, Live tắt, chưa sửa.
        case onAirClean
        /// Đang lên màn, Live bật.
        case live
        /// Có bản giữ chưa lên màn.
        case draft
        /// Có bản giữ và thư viện vừa đổi từ ngoài.
        case conflict
    }

    static func state(onAir: Bool, holdsLive: Bool, hasHeld: Bool, externalChange: Bool) -> State {
        if hasHeld {
            return externalChange ? .conflict : .draft
        }
        guard onAir else { return .hidden }
        return holdsLive ? .onAirClean : .live
    }

    static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "vi_VN")))
    }
}
