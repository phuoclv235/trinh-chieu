import CoreModel
import SwiftUI

/// Ô "Mẫu chữ khi chiếu" trên đầu khung xem trước Đầu ra chính (mẫu `design/theme-edit.html` trạng thái `live*`,
/// Phuoc duyệt 2026-12-20): chọn một Mẫu chữ áp cho ô lời chính của mọi trang đang chiếu, để các bài trông đồng nhất,
/// hoặc "Theo từng bài". Chỉ đổi cách hiện khi chiếu, không sửa bài; xem trước luôn giống LED.
struct LiveTextStyleMenu: View {
    @Environment(AppEnvironment.self) private var environment

    private var templates: [TextTemplate] { environment.settings.value.textTemplates }
    private var choice: LiveTextChoice? { environment.settings.value.liveTextChoice }
    private var chosen: TextTemplate? {
        choice.flatMap { choice in templates.first { $0.id == choice.templateID } }
    }

    var body: some View {
        Menu {
            Button {
                environment.setLiveTextChoice(nil)
            } label: {
                Text(verbatim: (choice == nil ? "✓ " : "") + "Theo từng bài")
            }
            Divider()
            if templates.isEmpty {
                Text(verbatim: "Chưa có Mẫu chữ: lưu ở trình soạn, thẻ Chữ › Lưu thành mẫu")
            }
            ForEach(templates) { template in
                Button {
                    var next = choice ?? LiveTextChoice(templateID: template.id)
                    next.templateID = template.id
                    environment.setLiveTextChoice(next)
                } label: {
                    Text(verbatim: (chosen?.id == template.id ? "✓ " : "") + template.name)
                }
            }
            if let choice {
                Divider()
                Text(verbatim: "Áp cho")
                Toggle(isOn: binding(\.lyrics, choice)) { Text(verbatim: "Lời bài hát") }
                Toggle(isOn: binding(\.scripture, choice)) { Text(verbatim: "Kinh Thánh") }
            }
        } label: {
            Text(verbatim: label)
                .font(Typography.caption)
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .foregroundStyle(chosen == nil ? Palette.text3 : Palette.text)
        .help(Text(verbatim: "Mẫu chữ khi chiếu: một kiểu chữ chung cho mọi bài đang chiếu, không sửa bài"))
        .accessibilityLabel(Text(verbatim: "Mẫu chữ khi chiếu"))
        .accessibilityValue(Text(verbatim: label))
    }

    private var label: String {
        if let chosen { return "Mẫu chữ: \(chosen.name)" }
        if choice != nil { return "Mẫu chữ đã xoá · theo từng bài" }
        return "Mẫu chữ: theo từng bài"
    }

    private func binding(_ keyPath: WritableKeyPath<LiveTextChoice, Bool>, _ choice: LiveTextChoice) -> Binding<Bool> {
        Binding(
            get: { choice[keyPath: keyPath] },
            set: { value in
                var next = choice
                next[keyPath: keyPath] = value
                environment.setLiveTextChoice(next)
            })
    }
}
