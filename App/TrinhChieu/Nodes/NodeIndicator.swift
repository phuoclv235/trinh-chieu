import NodeSync
import SwiftUI

/// Cụm máy con trên thanh công cụ (TM.5, mẫu `design/nodes.html` trạng thái `toolbar`): biểu tượng, đèn (xanh: mọi
/// máy đang nối; vàng: có máy chậm, thiếu media, phông, khác bản; đỏ: có máy mất liên lạc) và số máy đang nối. Chỉ hiện
/// khi Máy chủ bật và đã ghép ít nhất một máy. Bấm mở bảng nhỏ từng máy kèm nút mở Cài đặt › Máy con.
struct NodeIndicator: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsPopover = false

    var body: some View {
        if let indicator = environment.nodes.indicator {
            Button {
                showsPopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "display.2").font(.system(size: 12)).foregroundStyle(Palette.text2)
                    Lamp(style: .steady(color(indicator.level)))
                    Text(verbatim: "\(indicator.connected)").font(Typography.numberSmall)
                        .foregroundStyle(Palette.text2)
                }
                .padding(.horizontal, 8)
                .frame(height: Metrics.controlHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(
                        indicator.level == .ok ? Palette.line : color(indicator.level), lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text(verbatim: indicator.summary))
            .accessibilityLabel(Text(verbatim: indicator.summary))
            .popover(isPresented: $showsPopover, arrowEdge: .bottom) {
                NodePopover { showsPopover = false }
                    .environment(environment)
            }
        }
    }

    private func color(_ level: NodeHostText.IndicatorLevel) -> Color {
        switch level {
        case .ok: Palette.ok
        case .late: Palette.late
        case .lost: Palette.danger
        }
    }
}

/// Bảng nhỏ của cụm máy con: mỗi máy một dòng (đèn, tên, vai, tình trạng), nút mở Cài đặt › Máy con.
private struct NodePopover: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue
    let close: () -> Void

    var body: some View {
        let rows = environment.nodes.rows
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: "Máy con").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer()
                Text(verbatim: NodeHostText.popoverMeta(rows: rows))
                    .font(Typography.caption).foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Hairline()
            ForEach(rows) { row in
                let status = NodeHostText.popoverStatus(row)
                HStack(alignment: .center, spacing: 10) {
                    Lamp(style: .steady(lampColor(row.lamp)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: row.name).font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                            .lineLimit(1).truncationMode(.tail)
                        Text(verbatim: row.rolesText).font(Typography.caption).foregroundStyle(Palette.text3)
                            .lineLimit(1).truncationMode(.tail)
                            .help(Text(verbatim: row.rolesText))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: status.text).font(Typography.caption).foregroundStyle(toneColor(status.tone))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
            Hairline()
            HStack {
                Spacer()
                Button("Mở Cài đặt › Máy con") {
                    close()
                    settingsTab = SettingsTab.nodes.rawValue
                    openSettings()
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(width: 340)
        .background(Palette.bgOverlay)
    }

    private func lampColor(_ lamp: NodeRow.Lamp) -> Color {
        switch lamp {
        case .ok: Palette.ok
        case .late: Palette.late
        case .lost: Palette.danger
        }
    }

    private func toneColor(_ tone: NodeRow.Tone) -> Color {
        switch tone {
        case .normal: Palette.text2
        case .late: Palette.late
        case .danger: Palette.danger
        }
    }
}
