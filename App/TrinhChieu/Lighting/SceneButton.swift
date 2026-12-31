import Lighting
import SwiftUI

/// Một nút Cảnh đèn trong ô Đèn (mẫu `design/lighting.html?view=live`, `.lt-tile`): dải màu theo nhóm, tên, nhãn
/// "Chồng"/"Nhả" cho Cảnh đèn chồng. Nhận giá trị và `Equatable` (TL.5 mục 3.7): lệnh không liên quan không vẽ lại lưới.
struct SceneButton: View, Equatable {
    let summary: SceneSummary
    /// Đang sáng (nền hiện tại hoặc chồng chưa nhả).
    let isOn: Bool
    /// Đích của lần mờ chéo đang chạy (viền cam đất đậm).
    let isGoing: Bool
    /// Đang Tắt đèn: dải màu mờ đi.
    let isOffStage: Bool
    let help: String
    let action: () -> Void

    nonisolated static func == (lhs: SceneButton, rhs: SceneButton) -> Bool {
        lhs.summary == rhs.summary && lhs.isOn == rhs.isOn && lhs.isGoing == rhs.isGoing
            && lhs.isOffStage == rhs.isOffStage && lhs.help == rhs.help
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                SceneSwatchBar(swatches: summary.swatches)
                    .opacity(isOffStage ? 0.35 : 1)
                HStack(spacing: 6) {
                    if isOn {
                        Lamp(style: .steady(Palette.accent))
                    }
                    Text(verbatim: summary.name)
                        .font(Typography.control).foregroundStyle(Palette.text)
                        .lineLimit(1).truncationMode(.tail)
                    if let tag = LightingLiveText.tileTag(stacking: summary.stacking, isOn: isOn) {
                        Spacer(minLength: 4)
                        Text(verbatim: tag).font(Typography.small).foregroundStyle(Palette.text3).fixedSize()
                    }
                }
            }
            .padding(.horizontal, 8).padding(.top, 7).padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius).fill(isOn ? Palette.accentSoft : Palette.bgRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(border, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: Metrics.radius))
        }
        .buttonStyle(.hoverPlain)
        .help(Text(verbatim: help))
        .accessibilityLabel(Text(verbatim: summary.name))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var border: Color {
        if isGoing { return Palette.accent }
        return isOn ? Palette.accentLine : Palette.lineStrong
    }
}

/// Dải màu cao 6 của một cảnh: mỗi nhóm một khúc, màu ánh sáng thật nhân độ sáng; nhóm giữ nguyên là khúc tối.
struct SceneSwatchBar: View {
    let swatches: [GroupSwatch]

    var body: some View {
        HStack(spacing: 1) {
            if swatches.isEmpty {
                Rectangle().fill(LightingLiveText.keepColor)
            }
            ForEach(swatches) { swatch in
                Rectangle().fill(LightingLiveText.color(of: swatch))
            }
        }
        .frame(height: 6)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .accessibilityHidden(true)
    }
}
