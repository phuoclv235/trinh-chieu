import CoreModel
import LiveCaption
import SwiftUI

/// Dải "Gợi ý câu" ở đầu tab Kinh Thánh (TA.1, phương án A Phuoc duyệt 2026-12-10; mẫu `design/live.html`, trạng thái
/// "Gợi ý câu: dải trong tab Kinh Thánh"). Chỉ ở màn điều khiển, không bao giờ tự lên màn.
///
/// Bấm thẻ: xem trước trong tab Kinh Thánh, LED chưa đổi. `Enter` hoặc bấm đúp: lên màn. Nút ✕: bỏ, không gợi ý lại câu
/// đó trong 10 phút. Mới nhất ở trên, tối đa 4 thẻ.
struct ScriptureSuggestionStrip: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(InterpretationController.self) private var controller
    @FocusState private var focused: UUID?

    private var coordinator: ScriptureSuggestionCoordinator { controller.suggestions }

    var body: some View {
        if coordinator.isListening {
            VStack(alignment: .leading, spacing: 4) {
                header
                if coordinator.cards.isEmpty {
                    Text("Chưa nghe được câu nào. Gợi ý không tự lên màn.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .padding(.top, 2)
                } else {
                    list
                    if coordinator.picked != nil { hint }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Gợi ý câu"))
        }
    }

    private var header: some View {
        let source =
            coordinator.listensOnly
            ? String(localized: "Chỉ nghe, không dịch") : String(localized: "Nghe từ Phiên dịch")
        return HStack(spacing: 6) {
            Text("Gợi ý câu").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text)
            Text(verbatim: source)
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            KeyCap(keys: "⌥G")
                .help(Text("Mở gợi ý mới nhất, bấm lần nữa để lên màn"))
        }
        .frame(height: 22)
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 4) {
                TimelineView(DiagnosticSwitches.periodic(by: 1)) { context in
                    VStack(spacing: 4) {
                        ForEach(coordinator.cards) { card in
                            SuggestionCardView(
                                card: card, isPicked: coordinator.picked == card.id,
                                age: SuggestionCard.age(
                                    context.date.timeIntervalSince(coordinator.origin) - card.suggestion.spokenAt),
                                onPreview: {
                                    focused = card.id
                                    coordinator.preview(card, environment: environment)
                                },
                                onLive: { coordinator.goLive(card, environment: environment) },
                                onDismiss: { coordinator.dismiss(card) }
                            )
                            .focusable()
                            .focused($focused, equals: card.id)
                            .onKeyPress(.return) {
                                coordinator.goLive(card, environment: environment)
                                return .handled
                            }
                        }
                    }
                }
            }
        }
        .scrollIndicators(.automatic)
        .frame(maxHeight: 196)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(Text("Các câu vừa nghe được"))
    }

    private var hint: some View {
        HStack(spacing: 6) {
            Text("Xem trước, LED chưa đổi")
            Spacer(minLength: 6)
            KeyCap(keys: "↩")
            Text("Lên màn")
        }
        .font(Typography.caption)
        .foregroundStyle(Palette.text2)
        .padding(.top, 2)
        .help(Text("Bấm thẻ chỉ xem trước, màn LED chưa đổi. ↩ hoặc bấm đúp để lên màn"))
    }
}

/// Một thẻ gợi ý (`.sg-card`): địa chỉ, loại, tuổi, nút bỏ; dòng dưới là chữ câu. Gợi ý "chưa chắc" có viền trái đứt
/// nét và chữ mờ hơn.
struct SuggestionCardView: View {
    let card: SuggestionCard
    let isPicked: Bool
    let age: String
    let onPreview: () -> Void
    let onLive: () -> Void
    let onDismiss: () -> Void
    @State private var isHovered = false

    private var isLikely: Bool { card.suggestion.level == .likely }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text(verbatim: card.suggestion.reference.canonical)
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isLikely ? Palette.text2 : Palette.text)
                        .lineLimit(1)
                    Text(verbatim: card.kindTitle)
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: age)
                    .font(Typography.numberSmall)
                    .foregroundStyle(Palette.text3)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Palette.text2)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text("Bỏ, không gợi ý lại câu này trong 10 phút"))
                .accessibilityLabel(Text(verbatim: UIText.s("Bỏ gợi ý %@", "\(card.suggestion.reference.canonical)")))
            }
            if !card.text.isEmpty {
                Text(verbatim: card.text)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                .fill(isPicked ? Palette.accentSoft : Palette.bgRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                .strokeBorder(
                    isPicked ? Palette.accent : (isHovered ? Palette.lineStrong : Palette.line), lineWidth: 1)
        )
        .overlay(alignment: .leading) { leftEdge }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        // Một lần: xem trước ngay. Lần thứ hai của bấm đúp: lên màn.
        .onTapGesture(perform: onPreview)
        .simultaneousGesture(TapGesture(count: 2).onEnded(onLive))
        .help(Text(verbatim: UIText.s("%@. Bấm để xem trước, bấm đúp để lên màn", "\(card.reason)")))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPicked ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction(named: Text("Lên màn"), onLive)
        .accessibilityAction(named: Text("Bỏ gợi ý"), onDismiss)
    }

    /// Viền trái 2 điểm: đứt nét khi chưa chắc.
    private var leftEdge: some View {
        let color = isPicked ? Palette.accent : Palette.lineStrong
        return VerticalLine()
            .stroke(color, style: StrokeStyle(lineWidth: 2, dash: isLikely ? [3, 2] : []))
            .frame(width: 2)
    }
}

/// Một đường dọc giữa khung.
private struct VerticalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}
