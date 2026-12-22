import CoreModel
import NodeSync
import SwiftUI

/// Mục "Phòng phụ" của Kiểm tra trước buổi nhóm (TM.18, mẫu `preflight-remote`): mỗi máy con đường xa một bảng mười một
/// dòng Đạt, Lưu ý, Lỗi kèm nút sửa, và nút "Thử phòng phụ". Kết quả lấy từ ``NodeBridge/farRoomReport``, cập nhật mỗi giây
/// khi tấm đang mở. Không bao giờ chặn chiếu.
struct PreflightFarRoomSection: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue

    private var bridge: NodeBridge { environment.nodes }
    private var isLive: Bool { environment.settings.value.mainOutputAttached }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(bridge.farRoomReport) { room in
                        roomBlock(room)
                    }
                }
                .padding(14)
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
            Hairline()
            foot
        }
    }

    private func roomBlock(_ room: NodeFarRoomMonitor.Room) -> some View {
        let summary = NodeHostText.readinessSummary(room.findings, probedAt: bridge.farRoomProbedAt)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: NodeHostText.farRoomTitle)
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                (Text(verbatim: summary.lead).fontWeight(.semibold).foregroundColor(Palette.text)
                    + Text(verbatim: summary.text))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
            }
            VStack(spacing: 0) {
                ForEach(Array(room.findings.enumerated()), id: \.offset) { index, finding in
                    if index > 0 { Hairline() }
                    row(finding)
                }
            }
            .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgWindow))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "\(NodeHostText.farRoomTitle) \(room.name)"))
    }

    private func row(_ finding: NodeReadinessFinding) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(verbatim: NodeHostText.readinessLevel(finding.level))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Self.tint(finding.level))
                .frame(width: 74, alignment: .leading)
            Text(verbatim: NodeHostText.readinessTitle(finding.check))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Palette.text)
                .frame(width: 168, alignment: .leading)
            Text(verbatim: NodeHostText.readinessDetail(finding))
                .font(.system(size: 12.5))
                .monospacedDigit()
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let fix = finding.fix {
                Button {
                    perform(fix)
                } label: {
                    Text(verbatim: NodeHostText.readinessFix(fix))
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .fixedSize()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .accessibilityElement(children: finding.fix == nil ? .combine : .contain)
    }

    private static func tint(_ level: NodeReadinessFinding.Level) -> Color {
        switch level {
        case .ok: Palette.ok
        case .note: Palette.late
        case .error: Palette.danger
        }
    }

    private var foot: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "display.2")
                .font(.system(size: 11))
                .foregroundStyle(Palette.text3)
                .accessibilityHidden(true)
            Text(verbatim: NodeHostText.probeHint)
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                bridge.probeFarRooms(environment)
            } label: {
                Text(verbatim: bridge.isProbingFarRooms ? NodeHostText.probeRunning : NodeHostText.probeButton)
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            .fixedSize()
            .disabled(isLive || bridge.isProbingFarRooms || !bridge.isRunning)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func perform(_ fix: NodeReadinessFinding.Fix) {
        switch fix {
        case .turnOnProgramAudio:
            bridge.setProgramAudioOn(true, environment: environment)
            bridge.refreshFarRoomReport(environment, noting: false)
        case .openNodeSettings:
            environment.preflight.isPanelShown = false
            settingsTab = SettingsTab.nodes.rawValue
            openSettings()
        }
    }
}
