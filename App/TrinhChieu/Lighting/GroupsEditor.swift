import CoreModel
import Lighting
import LightingIO
import SwiftUI

/// Nhóm đèn ở Cài đặt › Đèn (TL.5 PR 3; mẫu `design/lighting.html?view=settings&state=grouped`): "Gom nhóm tự động",
/// thẻ "<tên> · N đèn" (bấm để đổi tên, chuột phải để xoá), "Nhóm mới", lời báo "Đã gom …" kèm Hoàn tác. Đưa đèn vào
/// nhóm ở cột "Nhóm" của bảng Giàn đèn.
struct GroupsEditor: View {
    let module: LightingModule
    let session: LightingSession
    @State private var renaming: UUID?
    @State private var draftName = ""

    var body: some View {
        let rig = session.controller.rig
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Nhóm đèn").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                Button("Gom nhóm tự động") { module.autoGroup() }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(rig.fixtures.isEmpty)
            }
            SettingsGroup {
                Text(verbatim: GroupsText.explanation)
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .overlay(alignment: .bottom) { Hairline() }
                ChipFlow(spacing: 6) {
                    ForEach(rig.groups) { group in
                        chip(group)
                    }
                    Button {
                        let added = RigEditing.addGroup(rig, name: "")
                        module.editRig { _ in added.rig }
                        startRename(added.added, name: added.rig.groups.last?.name ?? "")
                    } label: {
                        Label("Nhóm mới", systemImage: "plus").font(Typography.control)
                    }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            if let message = session.bootstrapMessage {
                toast(message)
            }
        }
    }

    private func chip(_ group: FixtureGroup) -> some View {
        Button {
            startRename(group.id, name: group.name)
        } label: {
            Text(verbatim: GroupsText.chip(group))
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .help("Bấm để đổi tên nhóm")
        .contextMenu {
            Button("Đổi tên…") { startRename(group.id, name: group.name) }
            Button("Xoá nhóm") { module.editRig { RigEditing.removeGroup($0, group: group.id) } }
        }
        .popover(isPresented: renameBinding(group.id), arrowEdge: .bottom) {
            HStack(spacing: 8) {
                TextField("Tên nhóm", text: $draftName)
                    .textFieldStyle(.roundedBorder).frame(width: 180)
                    .onSubmit { commitRename(group.id) }
                Button("Đổi tên") { commitRename(group.id) }
                    .buttonStyle(ControlButtonStyle(small: true))
            }
            .padding(12)
        }
    }

    private func toast(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark").foregroundStyle(Palette.ok).accessibilityHidden(true)
            Text(verbatim: message).font(Typography.control).foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            if session.undoRig != nil {
                Button("Hoàn tác") { module.undoRigEdit() }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
            IconButton(systemImage: "xmark", label: "Ẩn lời báo", small: true) { module.dismissRigMessage() }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    private func renameBinding(_ id: UUID) -> Binding<Bool> {
        Binding(get: { renaming == id }, set: { if !$0, renaming == id { renaming = nil } })
    }

    private func startRename(_ id: UUID, name: String) {
        draftName = name
        renaming = id
    }

    private func commitRename(_ id: UUID) {
        let name = draftName
        renaming = nil
        module.editRig { RigEditing.renameGroup($0, group: id, to: name) }
    }
}

/// Chữ của Nhóm đèn, hàm thuần để test.
enum GroupsText {
    static let explanation =
        String(
            localized: "Cảnh đèn đặt màu theo nhóm. Gom tự động xếp đèn đổi màu vào RGB, đèn trắng ấm lạnh vào Hai màu."
        )

    /// "RGB · 6 đèn".
    static func chip(_ group: FixtureGroup) -> String {
        UIText.s("%@ · %@ đèn", "\(group.name)", "\(group.members.count)")
    }
}

/// Xếp thẻ thành hàng, hết chỗ thì xuống dòng.
struct ChipFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.items.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.items.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.items.append(index)
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}
