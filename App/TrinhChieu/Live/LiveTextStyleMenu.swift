import CoreModel
import SwiftUI

/// Ô "Mẫu chữ khi chiếu" trên đầu khung xem trước Đầu ra chính (mẫu `design/theme-edit.html` trạng thái `live*`,
/// Phuoc duyệt 2026-12-20): chọn một Mẫu chữ áp cho ô lời chính của mọi trang đang chiếu, để các bài trông đồng nhất,
/// hoặc "Theo từng bài". Chỉ đổi cách hiện khi chiếu, không sửa bài; xem trước luôn giống LED.
/// Cỡ nhãn của hai ô Mẫu chữ và Hiệu ứng ở đầu khung LED: đủ chữ, gọn (biểu tượng + tên), chỉ biểu tượng.
enum LiveHeaderMenuFit { case full, compact, icon }

struct LiveTextStyleMenu: View {
    /// Cỡ nhãn theo chỗ trống ở đầu khung LED.
    var fit: LiveHeaderMenuFit = .full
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
                Text("Chưa có Mẫu chữ: lưu ở trình soạn, thẻ Phần tử › Mẫu chữ › Lưu thành mẫu")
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
                Text("Áp cho")
                Toggle(isOn: binding(\.lyrics, choice)) { Text("Lời bài hát") }
                Toggle(isOn: binding(\.scripture, choice)) { Text("Kinh Thánh") }
            }
        } label: {
            switch fit {
            case .icon:
                // Khung LED rất hẹp: chỉ biểu tượng, tên mẫu ở chú giải.
                Image(systemName: "textformat").font(.system(size: 11, weight: .semibold))
            case .compact:
                // Khung LED hẹp (cửa sổ dưới 1700, Phuoc 2026-12-28 "Giao diện bị cắt"): biểu tượng chữ + tên mẫu.
                HStack(spacing: 4) {
                    Image(systemName: "textformat").font(.system(size: 10, weight: .semibold))
                    Text(verbatim: compactLabel).font(Typography.caption).lineLimit(1)
                }
            case .full:
                Text(verbatim: label)
                    .font(Typography.caption)
                    .lineLimit(1)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .menuHover()
        .foregroundStyle(chosen == nil ? Palette.text3 : Palette.text)
        .help(Text("Mẫu chữ khi chiếu: một kiểu chữ chung cho mọi bài đang chiếu, không sửa bài"))
        .accessibilityLabel(Text("Mẫu chữ khi chiếu"))
        .accessibilityValue(Text(verbatim: label))
    }

    /// Chữ ngắn khi khung hẹp: chỉ tên mẫu, bỏ "Mẫu chữ:" (câu đầy đủ ở ``help``).
    private var compactLabel: String {
        chosen?.name ?? String(localized: "Theo từng bài")
    }

    private var label: String {
        if let chosen { return UIText.s("Mẫu chữ: %@", "\(chosen.name)") }
        if choice != nil { return "Mẫu chữ đã xoá · theo từng bài" }
        return String(localized: "Mẫu chữ: theo từng bài")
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
