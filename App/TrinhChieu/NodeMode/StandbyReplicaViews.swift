import NodeSync
import SwiftUI

/// Phần máy dự phòng của cửa sổ máy con (TM.11 PR 4, mẫu `standby-window`): đèn, tên, máy chính, vạch nhịp tim, bốn ô
/// tình trạng. Câu chữ ở ``StandbyText``.
struct StandbyWindowHead: View {
    let controller: NodeModeController

    private var standby: StandbyReplica { controller.standby }

    var body: some View {
        let facts = standby.facts
        let level = level(facts)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Lamp(style: level == .bad ? .breathing(level.color) : .steady(level.color))
                    Text(verbatim: controller.nodeName)
                        .font(Typography.columnTitle)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Pill(
                        text: StandbyText.statusLine(StandbyReadiness(facts)), foreground: level.color,
                        background: level.color.opacity(0.14))
                }
                Text(verbatim: masterLine)
                    .font(Typography.body)
                    .foregroundStyle(standby.condition == .normal ? Palette.text2 : Palette.late)
                    .padding(.leading, 17)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
            if let notice = standby.notice {
                StandbyNoticeLine(text: notice)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
            StandbyReclaimRow(standby: standby)
            HStack(spacing: 12) {
                Text(verbatim: StandbyText.beatsTitle)
                    .foregroundStyle(Palette.text2)
                StandbyBeatRow(strip: standby.strip, height: 14)
                Spacer(minLength: 8)
                Text(verbatim: StandbyText.lastBeat(standby.strip.lastBeatAt, timeZone: .current))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text3)
            }
            .font(Typography.caption)
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
            StandbyWindowCells(facts: facts)
        }
    }

    private var masterLine: String {
        let host = controller.masterHost.map { " · \($0)" } ?? ""
        return StandbyText.masterLine(standby.condition) + " " + standby.masterName + host
    }

    private func level(_ facts: StandbyReplicaFacts) -> StandbyText.Level {
        standby.condition.isTrouble ? .bad : StandbyText.level(StandbyReadiness(facts))
    }
}

/// Một dòng báo vàng ở cửa sổ máy dự phòng.
struct StandbyNoticeLine: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(Palette.late)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Typography.caption)
        .accessibilityElement(children: .combine)
    }
}

/// Tình trạng "Lấy lại quyền điều khiển" ở máy chính cũ (mẫu `standby-reclaim-copying`, `-sent`, `-declined`): khối có
/// viền, chữ ở trên, nút gửi lại và thôi ở hàng dưới. Ẩn khi không xin, hay khi máy kia đang
/// giao (dòng báo khác nói rồi).
struct StandbyReclaimRow: View {
    let standby: StandbyReplica

    var body: some View {
        if let reclaim = standby.reclaim, !isHandingOver {
            let line = StandbyText.reclaimLine(
                reclaim.phase, isStandby: standby.isActive, masterName: standby.masterName, facts: standby.facts)
            HStack(alignment: .top, spacing: 12) {
                mark(reclaim.phase)
                    .frame(width: 14, height: 16)
                VStack(alignment: .leading, spacing: 8) {
                    Text(spans: line, strong: Palette.text)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        if reclaim.phase == .refused {
                            Button {
                                standby.retryReclaim()
                            } label: {
                                Text(verbatim: StandbyText.reclaimRetry)
                            }
                            .buttonStyle(ControlButtonStyle(small: true))
                        }
                        Button {
                            standby.stopReclaim()
                        } label: {
                            Text(verbatim: StandbyText.reclaimStop)
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }

    private var isHandingOver: Bool {
        if case .handingOver = standby.phase { return true }
        return false
    }

    @ViewBuilder private func mark(_ phase: StandbyReclaim.Phase) -> some View {
        switch phase {
        case .copying, .waiting:
            ProgressView().controlSize(.small).accessibilityHidden(true)
        case .refused, .unsupported:
            Image(systemName: "exclamationmark.triangle")
                .font(Typography.caption)
                .foregroundStyle(Palette.late)
                .accessibilityHidden(true)
        }
    }
}

/// Dãy vạch nhịp tim: xanh là nhịp tới, rỗng viền đỏ là không tới, vàng là máy chính báo đang đứng.
struct StandbyBeatRow: View {
    let strip: StandbyBeatStrip
    let height: CGFloat

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(strip.marks.enumerated()), id: \.offset) { _, mark in
                StandbyBeatBar(mark: mark, height: height)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: StandbyText.beatsLabel(missed: strip.missed)))
    }
}

private struct StandbyBeatBar: View {
    let mark: StandbyBeatMark
    let height: CGFloat

    var body: some View {
        switch mark {
        case .received:
            RoundedRectangle(cornerRadius: 1).fill(Palette.ok).frame(width: 4, height: height)
        case .stalled:
            RoundedRectangle(cornerRadius: 1).fill(Palette.late).frame(width: 4, height: height)
        case .missed:
            RoundedRectangle(cornerRadius: 1).strokeBorder(Palette.danger, lineWidth: 1)
                .frame(width: 4, height: height)
        }
    }
}

private struct StandbyWindowCells: View {
    let facts: StandbyReplicaFacts

    var body: some View {
        let cells = StandbyText.windowCells(facts, timeZone: .current)
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: cell.label).font(Typography.small).foregroundStyle(Palette.text3)
                    Text(verbatim: cell.value)
                        .font(Typography.control)
                        .monospacedDigit()
                        .foregroundStyle(cell.level == .ok ? Palette.text : cell.level.color)
                        .lineLimit(1)
                        .help(Text(verbatim: cell.note))
                    Text(verbatim: cell.note)
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .overlay(alignment: .leading) {
                    if index > 0 { Rectangle().fill(Palette.line).frame(width: 1) }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 16)
        .accessibilityLabel(Text(verbatim: StandbyText.gridLabel))
    }
}

/// "Bản sao trên máy này": thư mục thư viện, khoá API, Cầu nối Zoom.
struct StandbyCopies: View {
    let standby: StandbyReplica

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: StandbyText.copiesTitle)
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
            if standby.folderUnavailable {
                StandbyNoticeLine(text: StandbyText.folderUnavailable)
            } else if let problem = StandbyText.syncProblem(standby.library.problem) {
                StandbyNoticeLine(text: problem)
            }
            VStack(alignment: .leading, spacing: 0) {
                folderRow
                Hairline()
                keysRow
                Hairline()
                bridgeRow
            }
            .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgPanel))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line))
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    private var folderRow: some View {
        row(
            icon: "folder", title: StandbyText.folderTitle,
            detail: StandbyText.folderDetail(
                path: standby.folder.path, home: NSHomeDirectory(), bytes: standby.folderBytes,
                free: standby.folderFree)
        ) {
            Button {
                standby.chooseFolder()
            } label: {
                Text(verbatim: StandbyText.chooseFolder)
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
    }

    private var keysRow: some View {
        row(icon: "key", title: StandbyText.keysTitle, detail: StandbyText.keysDetail) {
            HStack(spacing: 10) {
                StandbyStateMark(isGood: standby.hasKeys, text: StandbyText.keysState(standby.hasKeys))
                Button {
                    standby.importKeys?()
                } label: {
                    Text(verbatim: StandbyText.importKeys)
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
    }

    private var bridgeRow: some View {
        let installed = standby.zoomInstalled
        let signedIn = standby.zoomSignedIn
        return row(
            icon: "video", title: StandbyText.bridgeTitle,
            detail: StandbyText.bridgeDetail(installed: installed, signedIn: signedIn)
        ) {
            StandbyStateMark(
                isGood: installed && signedIn, text: StandbyText.bridgeState(installed: installed, signedIn: signedIn))
        }
    }

    private func row<Trailing: View>(
        icon: String, title: String, detail: String, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(Palette.text3)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(Typography.control)
                    .foregroundStyle(Palette.text)
                Text(verbatim: detail)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(Text(verbatim: detail))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct StandbyStateMark: View {
    let isGood: Bool?
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            if let isGood {
                Image(systemName: isGood ? "checkmark" : "exclamationmark.triangle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isGood ? Palette.ok : Palette.late)
                    .accessibilityHidden(true)
            }
            Text(verbatim: text)
                .font(Typography.caption)
                .foregroundStyle(isGood == false ? Palette.late : Palette.text2)
        }
        .fixedSize()
    }
}

/// Nút "Nhận điều khiển…" ở chân cửa sổ. Máy chính còn chạy thì phải giữ 1 giây (rồi còn hỏi lại); đang có sự cố thì bấm
/// là nhận.
struct StandbyTakeoverButton: View {
    let standby: StandbyReplica
    @State private var isPressing = false

    var body: some View {
        if standby.condition.isTrouble {
            Button {
                standby.pressTakeover()
            } label: {
                Text(verbatim: StandbyText.takeoverButton)
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
        } else {
            HStack(spacing: 8) {
                Text(verbatim: StandbyText.holdHint)
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
                holdLabel
            }
        }
    }

    private var holdLabel: some View {
        Text(verbatim: StandbyText.takeoverButton)
            .font(Typography.control)
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 10)
            .frame(height: Metrics.controlHeightSmall)
            .background(alignment: .leading) {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(Palette.accentSoft)
                        .frame(width: isPressing ? proxy.size.width : 0)
                        .animation(isPressing ? .linear(duration: 1) : nil, value: isPressing)
                }
            }
            .background(Palette.bgRaised)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong))
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 1, maximumDistance: 40) {
                isPressing = false
                standby.pressTakeover()
            } onPressingChanged: { pressing in
                isPressing = pressing
            }
            .help(Text(verbatim: StandbyText.holdHint))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { standby.pressTakeover() }
    }
}

/// Bảng lớn khi mất máy chính hay máy chính đứng (mẫu `standby-alert-*`). Chỉ ở cửa sổ điều khiển; màn đầu ra không hiện
/// chữ gì. ⏎ là nhận điều khiển, chỉ khi bảng này đang hiện.
struct StandbyAlertPanel: View {
    let controller: NodeModeController
    let alert: StandbyText.Alert

    private var standby: StandbyReplica { controller.standby }
    private var isStalled: Bool { standby.condition == .stalled }
    private var tone: Color { isStalled ? Palette.late : Palette.danger }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 32) {
                count
                message
            }
            beats
            facts
            if let notice = standby.notice { StandbyNoticeLine(text: notice) }
            actions
        }
        .padding(.horizontal, 32)
        .padding(.top, 28)
        .padding(.bottom, 24)
    }

    private var count: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "\(alert.seconds)")
                    .font(.system(size: alert.seconds > 99 ? 56 : 92, weight: .semibold, design: .monospaced))
                    .foregroundStyle(tone)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(verbatim: "giây")
                    .font(Typography.blockTitle)
                    .foregroundStyle(tone)
            }
            Text(verbatim: alert.caption)
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
        }
        .frame(width: 172, alignment: .leading)
        .accessibilityHidden(true)
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Lamp(style: .breathing(tone))
                Text(verbatim: "\(controller.nodeName) · \(StandbyText.badge)")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
            }
            Text(verbatim: alert.title)
                .font(Typography.sourceTitle)
                .foregroundStyle(Palette.text)
                .accessibilityLabel(Text(verbatim: alert.spoken))
            Text(verbatim: alert.lead)
                .font(Typography.body)
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var beats: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: StandbyText.beatsTitle).foregroundStyle(Palette.text2)
                Text(verbatim: StandbyText.beatsScale).foregroundStyle(Palette.text3)
            }
            StandbyBeatRow(strip: standby.strip, height: 24)
            Spacer(minLength: 8)
            Text(
                verbatim: StandbyText.alertBeat(
                    standby.condition, seconds: standby.troubleSeconds, lastBeat: standby.strip.lastBeatAt,
                    now: Date(), timeZone: .current)
            )
            .monospacedDigit()
            .foregroundStyle(Palette.text2)
        }
        .font(Typography.caption)
    }

    private var facts: some View {
        let lines = StandbyText.alertFacts(
            standby.condition, missing: standby.missing, deviceSteps: standby.deviceSteps)
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: line.title).font(Typography.small).foregroundStyle(Palette.text3)
                    Text(verbatim: line.detail)
                        .font(Typography.control)
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, index > 0 ? 16 : 0)
                .padding(.trailing, 12)
                .overlay(alignment: .leading) {
                    if index > 0 { Rectangle().fill(Palette.line).frame(width: 1) }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Text(verbatim: alert.hint)
                .font(Typography.caption)
                .foregroundStyle(standby.autoSecondsLeft == nil ? Palette.text3 : Palette.late)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                standby.decline()
            } label: {
                Text(verbatim: alert.secondary)
            }
            .buttonStyle(ControlButtonStyle(height: 44))
            Button {
                standby.pressTakeover()
            } label: {
                HStack(spacing: 10) {
                    Text(verbatim: alert.primary)
                    Text(verbatim: "⏎").opacity(0.7).accessibilityHidden(true)
                }
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, height: 44))
            .keyboardShortcut(.defaultAction)
        }
    }
}

/// Trong lúc các bước nhận điều khiển đang chạy, trước khi ứng dụng mở lại.
struct StandbyTakingOverPanel: View {
    var body: some View {
        HStack(spacing: 14) {
            ProgressView().controlSize(.small)
            Text(verbatim: StandbyText.takingOver)
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
