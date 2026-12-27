import AppKit
import SwiftUI

/// Vạch co giãn giữa hai khung (T1.17 mục 3b): vùng bấm 9 điểm, con trỏ mũi tên, đang kéo thì vạch cam và có số đo
/// nhỏ. Bấm đúp: về mặc định. `horizontal`: vạch nằm ngang, kéo lên xuống (mép dưới dải màn hình, T1.20).
struct PaneDivider: View {
    var horizontal = false
    /// Gọi liên tục khi kéo, với độ dời từ lúc bắt đầu kéo (ngang: theo trục x; nằm ngang: theo trục y).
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
            .frame(width: horizontal ? nil : (isDragging ? 2 : 1), height: horizontal ? (isDragging ? 2 : 1) : nil)
            .frame(maxWidth: horizontal ? .infinity : nil, maxHeight: horizontal ? nil : .infinity)
            .frame(width: horizontal ? nil : 9, height: horizontal ? 9 : nil)
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovered = hovering
                if hovering {
                    (horizontal ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).push()
                } else {
                    NSCursor.pop()
                }
            }
            // G48: thanh chia biến mất khi con trỏ đang ở trên (gập khung) thì trả con trỏ, không kẹt mũi tên đổi cỡ.
            .onDisappear {
                if isHovered {
                    isHovered = false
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
                        onDrag(horizontal ? value.translation.height : value.translation.width)
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEnd()
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { onReset() })
            .overlay(alignment: horizontal ? .center : .top) {
                if isDragging {
                    Text(verbatim: measure)
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgOverlay))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
                        .padding(.top, horizontal ? 0 : 8)
                        .allowsHitTesting(false)
                }
            }
            .padding(horizontal ? .vertical : .horizontal, -4)
            .zIndex(2)
            .accessibilityElement()
            .accessibilityLabel(Text(accessibilityLabel))
            .accessibilityHint(Text("Drag to resize. Double-click to reset."))
    }
}
