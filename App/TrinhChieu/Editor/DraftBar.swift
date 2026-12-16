import CoreModel
import SwiftUI

/// Dải nháp cao 36 px dưới thanh công cụ của trình soạn (T1.14, mẫu `design/editor.html` Phuoc duyệt 2026-12-16).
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
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .frame(height: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.bgPanel)
            .overlay(alignment: .leading) {
                if state == .live || state == .conflict {
                    Rectangle().fill(state == .live ? Palette.accent : Palette.late).frame(width: 2)
                }
            }
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityElement(children: .contain)
            .confirmationDialog(
                Text(verbatim: "Bỏ \(environment.heldChangeCount) thay đổi chưa lên màn?"), isPresented: $confirmDiscard
            ) {
                Button(role: .destructive) {
                    environment.discardHeldChanges()
                } label: {
                    Text(verbatim: "Bỏ nháp")
                }
                Button(role: .cancel) {
                    confirmDiscard = false
                } label: {
                    Text(verbatim: "Giữ lại")
                }
            } message: {
                Text(verbatim: "Bài trở về đúng như đang chiếu trên màn.")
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
            (Text(verbatim: "Bài này vừa được sửa ở nơi khác. ").fontWeight(.semibold)
                + Text(verbatim: "Bản nháp của bạn vẫn còn, chưa lên màn."))
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                environment.takeExternalVersion()
            } label: {
                Text(verbatim: "Lấy bản mới")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Button {
                environment.keepHeldDraft()
            } label: {
                Text(verbatim: "Giữ bản nháp của tôi")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
        case .onAirClean, .live, .draft:
            onAirLabel
            Rectangle().fill(Palette.lineStrong).frame(width: 1, height: 16)
            message(state, editing: editing)
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            LiveSwitch(isOn: !editing.holdsLive) { environment.setEditorHoldsLive(!$0) }
            if state == .draft {
                Button {
                    confirmDiscard = true
                } label: {
                    Text(verbatim: "Bỏ nháp")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                Button {
                    environment.applyHeldChanges()
                } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: "Áp dụng")
                        KeyCap(keys: "⌘↩", bare: true)
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                .keyboardShortcut(.return, modifiers: .command)
                .help(Text(verbatim: "Đưa bản nháp lên màn, chữ hoà tan, giữ trang đang chiếu"))
            }
        }
    }

    private var onAirLabel: some View {
        HStack(spacing: 6) {
            Lamp(style: .breathing(Palette.accent))
            Text(verbatim: "Đang lên màn").fontWeight(.semibold).foregroundStyle(Palette.text)
        }
        .fixedSize()
    }

    private func message(_ state: DraftBarModel.State, editing: PresentationEditing) -> Text {
        switch state {
        case .live:
            return Text(verbatim: "Live bật: ").fontWeight(.semibold)
                + Text(verbatim: "mỗi thay đổi lên màn ngay, hội chúng thấy chữ đang gõ.")
        case .draft:
            let base =
                Text(verbatim: "Bản nháp: ").fontWeight(.semibold)
                + Text(verbatim: "\(environment.heldChangeCount) thay đổi chưa lên màn")
            guard let restored = editing.restoredAt else { return base }
            return base + Text(verbatim: " · khôi phục từ bản nháp lúc \(DraftBarModel.time(restored))")
        default:
            return Text(verbatim: "Thay đổi của bạn nằm ở bản nháp cho tới khi bấm Áp dụng.")
        }
    }
}

/// Công tắc Live nhỏ trong dải nháp.
private struct LiveSwitch: View {
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        Button {
            onChange(!isOn)
        } label: {
            HStack(spacing: 6) {
                Capsule()
                    .fill(isOn ? Palette.accent : Palette.lineStrong)
                    .frame(width: 22, height: 12)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(isOn ? Palette.onAccent : Palette.text2).frame(width: 8, height: 8).padding(2)
                    }
                Text(verbatim: "Live")
            }
            .padding(.leading, 6)
            .padding(.trailing, 8)
            .frame(height: 24)
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isOn ? Palette.accent : Palette.lineStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn ? Palette.text : Palette.text2)
        .accessibilityValue(Text(verbatim: isOn ? "Bật" : "Tắt"))
        .help(
            Text(
                verbatim: isOn
                    ? "Live bật: mỗi thay đổi lên màn ngay. Tắt để sửa vào bản nháp"
                    : "Live tắt (mặc định): sửa vào bản nháp. Bật để mỗi thay đổi lên màn ngay"))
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
