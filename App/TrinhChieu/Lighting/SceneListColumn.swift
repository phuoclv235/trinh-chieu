import CoreModel
import Lighting
import SwiftUI

/// Cột "Cảnh" của cửa sổ Cảnh đèn (mẫu `.sc-list`): hai phần "Cảnh đèn nền: bấm là thay cảnh trước" và "Cảnh đèn
/// chồng: bật lên trên, nhả là về", mỗi dòng tên, "N giây" và dải màu. Kéo để đổi thứ tự trong từng phần (gửi
/// `reorderScenes`). Cảnh mới chưa lưu hiện ở đầu phần của nó.
struct SceneListColumn: View {
    let summaries: [SceneSummary]
    let scenes: [UUID: LightScene]
    let selectedID: UUID?
    /// Cảnh mới chưa lưu (dòng tạm).
    let unsaved: LightScene?
    let onSelect: (UUID) -> Void
    let onReorder: ([UUID]) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Cảnh").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer()
                Text(verbatim: "\(summaries.count)").font(Typography.number).foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 14).frame(height: 38)
            Hairline()
            List {
                section(.base, title: String(localized: "Cảnh đèn nền: bấm là thay cảnh trước"))
                section(.overlay, title: String(localized: "Cảnh đèn chồng: bật lên trên, nhả là về"))
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .background(Palette.bgPanel)
    }

    private func section(_ stacking: LightScene.Stacking, title: String) -> some View {
        let rows = summaries.filter { $0.stacking == stacking }
        return Section {
            if let unsaved, unsaved.stacking == stacking {
                row(
                    name: unsaved.name + String(localized: " (chưa lưu)"), fade: unsaved.fadeIn, swatches: [],
                    isSelected: true)
            }
            ForEach(rows) { summary in
                row(
                    name: summary.name, fade: scenes[summary.id]?.fadeIn ?? 0, swatches: summary.swatches,
                    isSelected: unsaved == nil && summary.id == selectedID
                )
                .contentShape(Rectangle())
                .onTapGesture { onSelect(summary.id) }
            }
            .onMove { source, destination in
                onReorder(LightSceneEditing.reordered(summaries, stacking: stacking, from: source, to: destination))
            }
            if rows.isEmpty, unsaved?.stacking != stacking {
                Text("Chưa có cảnh nào.").font(Typography.caption).foregroundStyle(Palette.text3)
            }
        } header: {
            Text(verbatim: title).font(Typography.small).foregroundStyle(Palette.text3)
        }
    }

    private func row(name: String, fade: Double, swatches: [GroupSwatch], isSelected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: name).font(Typography.control.weight(.semibold)).foregroundStyle(Palette.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
                Text(verbatim: UIText.s("%@ giây", "\(LightingLiveText.seconds(fade))")).font(Typography.small)
                    .foregroundStyle(Palette.text3).fixedSize()
            }
            SceneSwatchBar(swatches: swatches)
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius).fill(isSelected ? Palette.accentSoft : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(isSelected ? Palette.accentLine : Color.clear, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
