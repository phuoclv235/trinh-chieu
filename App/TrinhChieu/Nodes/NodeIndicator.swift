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
            let readiness = environment.nodes.standby.readiness
            let summary = summaryText(indicator.summary, readiness)
            Button {
                showsPopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "display.2").font(.system(size: 12)).foregroundStyle(Palette.text2)
                    Lamp(style: .steady(color(indicator.level)))
                    Text(verbatim: "\(indicator.connected)").font(Typography.numberSmall)
                        .foregroundStyle(Palette.text2)
                    if let readiness { standbyMark(readiness) }
                }
                .padding(.horizontal, 8)
                .frame(height: Metrics.controlHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(
                        border(indicator.level, readiness), lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text(verbatim: summary))
            .accessibilityLabel(Text(verbatim: summary))
            .popover(isPresented: $showsPopover, arrowEdge: .bottom) {
                NodePopover { showsPopover = false }
                    .environment(environment)
            }
        }
    }

    /// Dấu dự phòng (TM.11, mẫu `standby-toolbar`): vạch ngăn, đèn, chữ ngắn.
    private func standbyMark(_ readiness: StandbyReadiness) -> some View {
        let level = StandbyText.level(readiness)
        return HStack(spacing: 6) {
            Rectangle().fill(Palette.lineStrong).frame(width: 1).padding(.leading, 3).padding(.trailing, 4)
            Lamp(style: .steady(level.color))
            Text(verbatim: StandbyText.toolbarTitle(readiness))
                .font(level == .bad ? Typography.controlStrong : Typography.control)
                .foregroundStyle(level == .ok ? Palette.text2 : level.color)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func summaryText(_ nodes: String, _ readiness: StandbyReadiness?) -> String {
        guard let readiness else { return nodes }
        return nodes + ". " + StandbyText.toolbarTip(readiness)
    }

    private func border(_ level: NodeHostText.IndicatorLevel, _ readiness: StandbyReadiness?) -> Color {
        let standby = readiness.map(StandbyText.level) ?? .ok
        if level == .lost || standby == .bad { return Palette.danger }
        if level == .late || standby == .warning { return Palette.late }
        return Palette.line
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
        let facts = environment.nodes.standby.facts
        let standbyNode = facts == nil ? nil : environment.settings.value.nodeHost.standby.node
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: "Máy con").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer()
                Text(verbatim: metaText(rows, facts))
                    .font(Typography.caption).foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Hairline()
            ForEach(rows) { row in
                let standby = row.id == standbyNode ? facts : nil
                let status = statusText(row, standby)
                HStack(alignment: .center, spacing: 10) {
                    Lamp(style: .steady(standby == nil ? lampColor(row.lamp) : status.color))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(verbatim: row.name).font(Typography.body.weight(.medium))
                                .foregroundStyle(Palette.text)
                                .lineLimit(1).truncationMode(.tail)
                            if standby != nil { StandbyBadge() }
                        }
                        Text(verbatim: row.rolesText).font(Typography.caption).foregroundStyle(Palette.text3)
                            .lineLimit(1).truncationMode(.tail)
                            .help(Text(verbatim: row.rolesText))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: status.text).font(Typography.caption).foregroundStyle(status.color)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
            Hairline()
            HStack(spacing: 8) {
                Spacer()
                if facts != nil { StandbyHandoverButton(before: close) }
                Button("Mở Cài đặt › Máy con") {
                    close()
                    settingsTab = SettingsTab.nodes.rawValue
                    openSettings()
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(width: facts == nil ? 340 : 400)
        .background(Palette.bgOverlay)
    }

    private func metaText(_ rows: [NodeRow], _ facts: StandbyReplicaFacts?) -> String {
        let text = NodeHostText.popoverMeta(rows: rows)
        guard let facts else { return text }
        return text + " · " + StandbyText.popoverMeta(StandbyReadiness(facts))
    }

    private func statusText(_ row: NodeRow, _ standby: StandbyReplicaFacts?) -> (text: String, color: Color) {
        guard let standby else {
            let status = NodeHostText.popoverStatus(row)
            return (status.text, toneColor(status.tone))
        }
        return (StandbyText.popoverStatus(standby), StandbyText.level(StandbyReadiness(standby)).color)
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
