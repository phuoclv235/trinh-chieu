import CoreModel
import Lighting
import SwiftUI

/// Sơ đồ "Xem trước" của cửa sổ Cảnh đèn (mẫu `.sc-plot`): mỗi đèn một chấm màu ánh sáng thật của cảnh đang soạn (vẽ
/// được cả khi chưa cắm dây, cùng tinh thần "xem trước = LED"), xếp theo nhóm rồi theo số đèn, bục giảng ở dưới. Bấm
/// một chấm để sửa riêng đèn đó. Đèn giữ nguyên theo cảnh trước là chấm nâu tối.
struct StagePlotPreview: View {
    let rig: LightRig
    let scene: LightScene
    let selected: UUID?
    let onSelect: (UUID) -> Void

    /// Màu chấm của đèn giữ nguyên (mẫu `#3a2a1c`).
    static let keepColor = Color(red: 0x3A / 255, green: 0x2A / 255, blue: 0x1C / 255)

    var body: some View {
        let rows = LightSceneEditing.plotRows(rig: rig)
        VStack(spacing: 0) {
            VStack(spacing: 18) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 14) {
                        ForEach(row, id: \.self) { id in dot(id) }
                    }
                    .frame(maxWidth: .infinity)
                    .background(alignment: .center) {
                        Rectangle().fill(Palette.lineStrong).frame(height: 2)
                    }
                }
            }
            .padding(.top, 22).padding(.horizontal, 14)
            Spacer(minLength: 16)
            Text("Bục giảng")
                .font(Typography.small).foregroundStyle(Palette.text3)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
                .padding(.horizontal, 40).padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgStage))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func dot(_ id: UUID) -> some View {
        let fixture = rig.fixture(id)
        let color = LightSceneEditing.dotColor(LightSceneEditing.resolvedLook(fixture: id, scene: scene, rig: rig))
        let isSelected = selected == id
        let name = fixture?.name ?? ""
        return Button {
            onSelect(id)
        } label: {
            Circle()
                .fill(color.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? Self.keepColor)
                .frame(width: 18, height: 18)
                .overlay(
                    Circle().strokeBorder(
                        isSelected ? Palette.accent : Palette.lineStrong, lineWidth: isSelected ? 2 : 1)
                )
                .padding(3)
                .contentShape(Circle())
        }
        .buttonStyle(.hoverPlain)
        .help(Text(verbatim: name))
        .accessibilityLabel(Text(verbatim: UIText.s("Sửa riêng %@", "\(name)")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Chú thích dưới sơ đồ: mỗi nhóm một ô màu (màu của cảnh) và số đèn, kèm lời "Bấm một chấm để sửa riêng đèn đó".
struct StagePlotLegend: View {
    let swatches: [GroupSwatch]
    let rig: LightRig

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(swatches) { swatch in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(LightingLiveText.color(of: swatch)).frame(
                        width: 10, height: 10)
                    Text(
                        verbatim:
                            UIText.s(
                                "%@ · %@ đèn", "\(swatch.name)",
                                "\(rig.groups.first { $0.id == swatch.groupID }?.members.count ?? 0)"))
                }
            }
            Text("Bấm một chấm để sửa riêng đèn đó").foregroundStyle(Palette.text3)
        }
        .font(Typography.small).foregroundStyle(Palette.text2)
    }
}
