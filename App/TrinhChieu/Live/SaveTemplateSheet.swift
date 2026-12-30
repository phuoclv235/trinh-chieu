import CoreModel
import SwiftUI

/// "Lưu thành mẫu…" (TD.1 PR 2, mẫu `design/service-flow.html`, `.tpl-dialog`): tên mẫu, công tắc "Giữ cả bài hát
/// và Kinh Thánh" (mặc định tắt) và bản tóm tắt các phần sẽ lưu, chỗ trống in nghiêng mờ.
struct SaveTemplateSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var keepContent = false
    @FocusState private var nameFocused: Bool
    /// G35: ↩ ở ô tên (`onSubmit`) và nút mặc định có thể cùng chạy một lần bấm: chỉ lưu một mẫu.
    @State private var saved = false

    /// Số dòng tóm tắt hiện ra; phần còn lại gộp một dòng "… N phần nữa".
    private static let previewRows = 5
    private static let keepHint =
        String(localized: "Tắt: bài hát, Kinh Thánh, media thành chỗ trống cùng thời lượng để mỗi tuần điền mới.")

    var body: some View {
        let plan = environment.activePlan
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: "Lưu “\(plan?.title ?? "")” thành mẫu")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
                .lineLimit(2)
            VStack(alignment: .leading, spacing: 6) {
                Text("Tên mẫu")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                TextField(text: $name) { Text("Tên mẫu") }
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
                    .onSubmit(save)
            }
            Toggle(isOn: $keepContent) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Giữ cả bài hát và Kinh Thánh")
                        .font(Typography.controlStrong)
                        .foregroundStyle(Palette.text)
                    Text(verbatim: Self.keepHint)
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            if let plan {
                summary(PlanTemplate(from: plan, name: name, keepContent: keepContent))
            }
            HStack(spacing: 8) {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Huỷ")
                }
                .buttonStyle(ControlButtonStyle())
                .keyboardShortcut(.cancelAction)
                Button(action: save) {
                    Text("Lưu mẫu")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedName.isEmpty || plan == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Palette.bgOverlay)
        .onAppear {
            name = plan?.title ?? ""
            nameFocused = true
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        guard !saved, !trimmedName.isEmpty,
            environment.saveActivePlanAsTemplate(name: name, keepContent: keepContent) != nil
        else { return }
        saved = true
        dismiss()
    }

    private func summary(_ template: PlanTemplate) -> some View {
        let rows = Array(template.items.prefix(Self.previewRows))
        let rest = template.items.dropFirst(Self.previewRows)
        return VStack(spacing: 0) {
            ForEach(rows, id: \.id) { item in
                row(title: title(item), duration: item.plannedDuration, isHold: isHold(item))
            }
            if !rest.isEmpty {
                let seconds = rest.compactMap(\.plannedDuration).filter { $0.isFinite && $0 > 0 }.reduce(0, +)
                row(
                    title: UIText.s("… %@ phần nữa", "\(rest.count)"), duration: seconds > 0 ? seconds : nil,
                    isHold: false)
            }
        }
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func row(title: String, duration: TimeInterval?, isHold: Bool) -> some View {
        HStack {
            Text(verbatim: title)
                .font(Typography.caption)
                .italic(isHold)
                .foregroundStyle(isHold ? Palette.text3 : Palette.text2)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(verbatim: duration.map(Self.clock) ?? "")
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text3)
        }
        .padding(.horizontal, 10)
        .frame(height: 22)
    }

    /// Ghi chú giữ chỗ do "Lưu thành mẫu" tạo ra: mục gốc cùng mã là bài hát, Kinh Thánh hay media.
    private func isHold(_ item: ServicePlanItem) -> Bool {
        guard !keepContent, case .note = item,
            let original = environment.activePlan?.items.first(where: { $0.id == item.id })
        else { return false }
        return !isText(original)
    }

    private func isText(_ item: ServicePlanItem) -> Bool {
        switch item {
        case .header, .note: return true
        case .presentation, .scripture, .media: return false
        }
    }

    private func title(_ item: ServicePlanItem) -> String {
        switch item {
        case .header(let header): return header.title
        case .note(let note): return isHold(item) ? UIText.s("%@ · chỗ trống", "\(note.text)") : note.text
        case .presentation(let value):
            return environment.library?.presentations[value.presentationID]?.title ?? String(localized: "Bài hát")
        case .scripture(let value): return value.reference
        case .media(let value): return environment.library?.media[value.mediaID]?.originalName ?? "Media"
        }
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%ld:%02ld", total / 60, total % 60)
    }
}
