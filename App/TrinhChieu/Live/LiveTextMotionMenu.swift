import CoreModel
import SwiftUI

/// Ô "Hiệu ứng chữ" cạnh "Mẫu chữ khi chiếu" trên đầu khung xem trước Đầu ra chính (TE.1, mẫu
/// `design/text-motion.html`, Phuoc duyệt 2026-12-22): "Theo mẫu" (mỗi bài theo Mẫu trình bày của nó), "Tắt" (cả buổi
/// về Mờ chéo) hay một kiểu cho mọi trang. Chỉ đổi cách hiện khi chiếu; xem trước luôn giống LED.
struct LiveTextMotionMenu: View {
    /// Cỡ nhãn theo chỗ trống ở đầu khung LED.
    var fit: LiveHeaderMenuFit = .full
    @Environment(AppEnvironment.self) private var environment

    private var choice: TextMotionChoice { environment.settings.value.liveTextMotion }

    var body: some View {
        Menu {
            item(String(localized: "Theo mẫu"), .theme)
            item(String(localized: "Tắt (Mờ chéo)"), .off)
            Divider()
            ForEach(TextMotion.Kind.allCases, id: \.self) { kind in
                item(kind.title, .fixed(TextMotion(kind: kind, pace: pace)))
            }
            if case .fixed(let motion) = choice {
                Divider()
                Text("Nhịp")
                ForEach(TextMotion.Pace.allCases, id: \.self) { pace in
                    item(pace.title, .fixed(TextMotion(kind: motion.kind, pace: pace)))
                }
            }
        } label: {
            switch fit {
            case .icon:
                // Khung LED rất hẹp: chỉ biểu tượng, tên hiệu ứng ở chú giải.
                Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
            case .compact:
                // Khung LED hẹp (Phuoc 2026-12-28 "Giao diện bị cắt"): biểu tượng + tên hiệu ứng, bỏ "Hiệu ứng:".
                HStack(spacing: 4) {
                    Image(systemName: "sparkles").font(.system(size: 10, weight: .semibold))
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
        .foregroundStyle(choice == .theme ? Palette.text3 : Palette.text)
        .help(Text("Hiệu ứng chữ khi đổi trang cho cả buổi; “Theo mẫu” là theo Mẫu trình bày của từng bài"))
        .accessibilityLabel(Text("Hiệu ứng chữ"))
        .accessibilityValue(Text(verbatim: label))
    }

    /// Nhịp đang chọn, giữ khi đổi kiểu.
    private var pace: TextMotion.Pace {
        if case .fixed(let motion) = choice { return motion.pace }
        return .normal
    }

    private func item(_ title: String, _ value: TextMotionChoice) -> some View {
        Button {
            environment.setLiveTextMotion(value)
        } label: {
            Text(verbatim: (value == choice ? "✓ " : "") + title)
        }
    }

    /// Chữ ngắn khi khung hẹp: chỉ tên hiệu ứng (câu đầy đủ ở ``help``).
    private var compactLabel: String {
        switch choice {
        case .theme: return String(localized: "Theo mẫu")
        case .off: return String(localized: "Tắt")
        case .fixed(let motion): return motion.kind.title
        }
    }

    private var label: String {
        switch choice {
        case .theme: return String(localized: "Hiệu ứng: theo mẫu")
        case .off: return String(localized: "Hiệu ứng: tắt")
        case .fixed(let motion): return UIText.s("Hiệu ứng: %@", "\(motion.kind.title)")
        }
    }
}

extension TextMotion.Kind {
    /// Tên trên giao diện (mẫu `design/text-motion.html`).
    var title: String {
        switch self {
        case .rise: return String(localized: "Nổi từng dòng")
        case .focus: return String(localized: "Nhoè rõ")
        case .sweep: return String(localized: "Quét sáng")
        }
    }
}

extension TextMotion.Pace {
    var title: String {
        switch self {
        case .quick: return "Nhanh"
        case .normal: return String(localized: "Vừa")
        case .slow: return String(localized: "Chậm")
        }
    }
}
