import CoreModel
import NodeSync
import SwiftUI

extension StandbyText.Level {
    var color: Color {
        switch self {
        case .ok: Palette.ok
        case .warning: Palette.late
        case .bad: Palette.danger
        }
    }
}

extension Text {
    /// Câu có phần in đậm lấy từ ``StandbyText``.
    init(spans: [StandbyText.Span], strong: Color) {
        var text = Text(verbatim: "")
        for span in spans {
            let part = Text(verbatim: span.text)
            text = text + (span.isStrong ? part.fontWeight(.medium).foregroundStyle(strong) : part)
        }
        self = text
    }
}

/// Khối "Dùng làm máy dự phòng" trong thẻ máy con (TM.11, mẫu `standby-settings`): công tắc, vạch nhịp tim, các ô tình
/// trạng, "Tự nhận sau", "Lệnh thiết bị khi nhận quyền", nút chuyển quyền. Câu chữ lấy ở ``StandbyText``.
struct StandbySection: View {
    let node: NodeID
    let name: String
    let interactive: Bool
    @Environment(AppEnvironment.self) private var environment
    @State private var editsCommands = false

    private var standby: StandbyHostController { environment.nodes.standby }
    private var isOn: Bool { environment.settings.value.nodeHost.standby.node == node }

    var body: some View {
        let facts = isOn ? standby.facts : nil
        VStack(alignment: .leading, spacing: 10) {
            if let facts, let alert = StandbyText.cardAlert(facts) {
                alertBand(lead: alert.lead, text: alert.text, facts: facts)
            }
            VStack(alignment: .leading, spacing: 0) {
                top(facts)
                if isOn {
                    if let facts {
                        Hairline()
                        StandbyGrid(facts: facts)
                    }
                    Hairline()
                    autoTakeoverRow
                    Hairline()
                    deviceRow
                    Hairline()
                    foot(facts)
                }
            }
            .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgWindow))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
        }
    }

    private func alertBand(lead: String, text: String, facts: StandbyReplicaFacts) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.danger).accessibilityHidden(true)
            (Text(verbatim: lead + " ").bold() + Text(verbatim: text))
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if facts.isConnected, facts.isVersionMismatched {
                Button {
                    standby.showUpdateHelp()
                } label: {
                    Text(verbatim: StandbyText.updateHelpButton)
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.danger, lineWidth: 1))
    }

    private func label(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(Typography.body).foregroundStyle(Palette.text)
            Text(verbatim: detail).font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func top(_ facts: StandbyReplicaFacts?) -> some View {
        SettingsRowLayout {
            label(StandbyText.toggleTitle, StandbyText.toggleDetail)
            HStack(spacing: 12) {
                if let facts {
                    let readiness = StandbyReadiness(facts)
                    let level = StandbyText.level(readiness)
                    StandbyBeats(beats: standby.beats)
                    HStack(spacing: 6) {
                        Lamp(style: .steady(level.color))
                        Text(verbatim: StandbyText.statusLine(readiness))
                            .font(level == .ok ? Typography.control : Typography.controlStrong)
                            .foregroundStyle(level == .ok ? Palette.text2 : level.color)
                            .lineLimit(1)
                    }
                }
                Toggle(isOn: standbyBinding) {
                    Text(verbatim: UIText.s("Dùng %@ làm máy dự phòng", "\(name)"))
                }
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!interactive || standby.isHandingOver)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var standbyBinding: Binding<Bool> {
        Binding(
            get: { isOn },
            set: { standby.setStandby($0, node: node, name: name, environment: environment) })
    }

    private var autoTakeoverRow: some View {
        let choices: [Int?] = [nil] + StandbyNotice.autoTakeoverChoices.map { Optional($0) }
        return SettingsRowLayout {
            label(StandbyText.autoTakeoverTitle, StandbyText.autoTakeoverDetail)
            HStack(spacing: 8) {
                SegmentedChoice<Int?>(
                    options: choices.map { .init(value: $0, title: StandbyText.autoTakeoverOption($0)) },
                    selection: Binding(
                        get: { environment.settings.value.nodeHost.standby.autoTakeover },
                        set: { standby.setAutoTakeover($0, environment: environment) }),
                    accessibilityTitle: Text(verbatim: StandbyText.autoTakeoverTitle), small: true)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var deviceRow: some View {
        SettingsRowLayout {
            label(StandbyText.deviceCommandTitle, StandbyText.deviceCommandDetail)
            HStack(spacing: 8) {
                Text(verbatim: standby.deviceSummary(environment)).font(Typography.control)
                    .foregroundStyle(Palette.text2).lineLimit(1)
                Button {
                    editsCommands = true
                } label: {
                    Text(verbatim: StandbyText.editCommands)
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .sheet(isPresented: $editsCommands) {
                    StandbyStepsSheet(
                        standbyName: name, saved: environment.settings.value.nodeHost.standby.deviceSteps
                    ) {
                        editsCommands = false
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func foot(_ facts: StandbyReplicaFacts?) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: footText(facts)).font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            StandbyHandoverButton()
        }
        .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 8)
    }

    private func footText(_ facts: StandbyReplicaFacts?) -> String {
        if let notice = standby.handoverNotice { return notice + "." }
        guard let facts else { return "" }
        return StandbyText.handoverFootnote(facts, timeZone: .current)
    }
}

/// Nút "Chuyển sang máy dự phòng…" ở thẻ máy con và bảng nhỏ: mờ khi máy dự phòng chưa gánh được. Đang khoá khi đang
/// nhóm thì vẫn bấm được với ⌥; bấm thường chỉ hiện lý do.
struct StandbyHandoverButton: View {
    /// Chạy trước khi hỏi (đóng bảng nhỏ).
    var before: () -> Void = {}
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let standby = environment.nodes.standby
        let blocked: String? = standby.readiness.map(StandbyText.handoverBlocked) ?? StandbyText.handoverNoStandby.title
        let locked: String? = environment.isShowLocked ? StandbyText.handoverLocked : nil
        Button {
            before()
            standby.requestHandover(environment)
        } label: {
            Text(verbatim: StandbyText.handoverButton)
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .fixedSize()
        .disabled(blocked != nil || standby.isHandingOver)
        .help(Text(verbatim: blocked ?? locked ?? StandbyText.handoverTip))
    }
}

/// Vạch nhịp tim: mỗi vạch một nhịp 1 giây, mới nhất bên phải; vạch rỗng viền đỏ là nhịp không tới.
struct StandbyBeats: View {
    let beats: [Bool]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(beats.enumerated()), id: \.offset) { _, received in
                if received {
                    RoundedRectangle(cornerRadius: 1).fill(Palette.ok).frame(width: 3, height: 12)
                } else {
                    RoundedRectangle(cornerRadius: 1).strokeBorder(Palette.danger, lineWidth: 1)
                        .frame(width: 3, height: 12)
                }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(verbatim: StandbyText.beatsLabel(missed: beats.reversed().prefix { !$0 }.count)))
    }
}

/// Các ô tình trạng, ba ô một hàng.
private struct StandbyGrid: View {
    let facts: StandbyReplicaFacts

    var body: some View {
        let cells = StandbyText.cells(facts, timeZone: .current)
        let starts = Array(stride(from: 0, to: cells.count, by: 3))
        VStack(spacing: 0) {
            ForEach(starts, id: \.self) { start in
                if start > 0 { Hairline() }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(start..<(start + 3), id: \.self) { index in
                        if index > start {
                            Rectangle().fill(Palette.line).frame(width: 1)
                        }
                        if index < cells.count {
                            cell(cells[index], progress: index == 0 ? progress : nil)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: StandbyText.gridLabel))
    }

    /// Phần thư viện đã có khi đang chép.
    private var progress: Double? {
        guard let library = facts.library, library.need > 0, library.have < library.need else { return nil }
        return min(max(Double(library.have) / Double(library.need), 0), 1)
    }

    private func cell(_ cell: StandbyText.Cell, progress: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: cell.label).font(Typography.small).foregroundStyle(Palette.text3)
            HStack(spacing: 6) {
                if let progress {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.lineStrong).frame(width: 56, height: 3)
                        Capsule().fill(Palette.late).frame(width: 56 * progress, height: 3)
                    }
                    .accessibilityHidden(true)
                } else {
                    Image(systemName: cell.level == .ok ? "checkmark" : "exclamationmark.triangle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(cell.level.color)
                        .accessibilityHidden(true)
                }
                Text(verbatim: cell.value)
                    .font(cell.level == .ok ? Typography.control : Typography.controlStrong)
                    .foregroundStyle(cell.level == .ok ? Palette.text : cell.level.color)
                    .lineLimit(1).truncationMode(.tail)
            }
            Text(verbatim: cell.note).font(Typography.small).foregroundStyle(Palette.text3)
                .lineLimit(1).truncationMode(.tail)
                .help(Text(verbatim: cell.note))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Nhãn "Máy dự phòng" cạnh tên máy con.
struct StandbyBadge: View {
    var body: some View {
        Text(verbatim: StandbyText.badge)
            .font(Typography.small)
            .foregroundStyle(Palette.text2)
            .padding(.horizontal, 6)
            .frame(height: 17)
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
            .fixedSize()
    }
}

/// Hộp hỏi khi máy khác đang cầm quyền (mẫu `standby-return`), phủ cửa sổ chính. Không đổi gì trên màn tới khi bạn chọn.
struct StandbyReturnOverlay: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let request = environment.nodes.standby.returnRequest {
            ZStack {
                Palette.scrim.contentShape(Rectangle())
                card(request)
            }
        }
    }

    private func card(_ request: StandbyHostController.ReturnRequest) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: request.text.title).font(Typography.blockTitle).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: request.text.body).font(Typography.body).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                Button {
                    environment.nodes.standby.choose(.follow)
                } label: {
                    option(request.text.follow, isDefault: true)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                Button {
                    environment.nodes.standby.choose(.reclaim)
                } label: {
                    option(request.text.reclaim, isDefault: false)
                }
                .buttonStyle(.plain)
                if let seize = request.text.seize {
                    Button {
                        environment.nodes.standby.choose(.seize)
                    } label: {
                        option(seize, isDefault: false, isRisky: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 12) {
                Text(verbatim: request.text.footnote).font(Typography.caption).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if request.isPresenting {
                    Button {
                        environment.nodes.standby.choose(.later)
                    } label: {
                        Text(verbatim: StandbyText.postpone)
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusPop).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusPop).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private func option(_ line: StandbyText.Line, isDefault: Bool, isRisky: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: line.title).font(Typography.bodyStrong)
                    .foregroundStyle(isRisky ? Palette.late : Palette.text)
                Text(verbatim: line.detail).font(Typography.caption).foregroundStyle(Palette.text2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isDefault {
                Text(verbatim: "⏎").font(Typography.numberSmall).foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                .fill(isDefault ? Palette.accentSoft : Palette.bgRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                .strokeBorder(isDefault ? Palette.accent : Palette.lineStrong, lineWidth: 1)
        )
        .contentShape(Rectangle())
    }
}

/// Hộp "… muốn lấy lại quyền điều khiển" ở máy đang điều khiển (mẫu `standby-reclaim-request`, `-locked`), nằm ở góc dưới
/// phải cửa sổ. Không phủ mờ cửa sổ, hai nút ngang hàng, không nhận phím nào: người trực vẫn bấm trang bằng bàn phím và chuột quanh hộp, lỡ ⏎ hay esc không giao nhầm.
struct StandbyControlRequestOverlay: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let standby = environment.nodes.standby
        if let request = standby.controlRequest, !standby.isHandingOver, !standby.isRelaunching,
            standby.returnRequest == nil
        {
            card(request, standby: standby)
                .padding(16)
        }
    }

    private func card(
        _ request: StandbyHostController.ControlRequest, standby: StandbyHostController
    ) -> some View {
        let text = StandbyText.handoverRequest(from: request.name, isRecording: environment.recording.isActive)
        let isLocked = environment.isShowLocked
        return VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: text.title).font(Typography.blockTitle).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: text.detail).font(Typography.body).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Text(
                    verbatim: StandbyText.handoverRequestFootnote(
                        secondsLeft: request.secondsLeft, isLocked: isLocked)
                )
                .font(Typography.caption).monospacedDigit().foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    standby.postponeControl()
                } label: {
                    Text(verbatim: StandbyText.postpone)
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Button {
                    standby.giveControl(environment)
                } label: {
                    HStack(spacing: 6) {
                        if isLocked { KeyCap(keys: StandbyText.giveControlLockedKey, bare: true) }
                        Text(verbatim: StandbyText.giveControl)
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusPop).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusPop).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}
