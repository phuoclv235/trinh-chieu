import AppKit
import SwiftUI

/// Vạch co giãn dọc giữa hai khung (T1.17 mục 3b): vùng bấm 9 điểm, con trỏ mũi tên ngang, đang kéo thì vạch cam và
/// có số đo nhỏ. Bấm đúp: về mặc định.
struct PaneDivider: View {
    /// Gọi liên tục khi kéo, với độ dời từ lúc bắt đầu kéo.
    let onDrag: (CGFloat) -> Void
    /// Gọi một lần khi bắt đầu kéo (để nhớ giá trị gốc).
    let onBegin: () -> Void
    let onEnd: () -> Void
    let onReset: () -> Void
    /// Số đo hiện cạnh vạch khi kéo.
    let measure: String
    let accessibilityLabel: LocalizedStringKey
    @State private var isDragging = false
    @State private var isHovered = false

    var body: some View {
        Rectangle()
            .fill(isDragging ? Palette.accent : (isHovered ? Palette.lineStrong : Palette.line))
            .frame(width: isDragging ? 2 : 1)
            .frame(maxHeight: .infinity)
            .frame(width: 9)
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovered = hovering
                if hovering {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            onBegin()
                        }
                        onDrag(value.translation.width)
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEnd()
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { onReset() })
            .overlay(alignment: .top) {
                if isDragging {
                    Text(verbatim: measure)
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgOverlay))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, -4)
            .zIndex(2)
            .accessibilityElement()
            .accessibilityLabel(Text(accessibilityLabel))
            .accessibilityHint(Text("Drag to resize. Double-click to reset."))
    }
}
