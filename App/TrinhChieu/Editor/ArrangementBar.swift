import CoreModel
import SwiftUI

/// Dòng Thứ tự hát của chế độ Lời, cao 40 trên lưới trang (mẫu `design/editor-lean.html`): chọn thứ tự đang dùng, chip
/// đoạn luôn một hàng như màn Trực tiếp (``SongOrderRow``), chip không vừa gom vào nút "+N" mở khung nổi, nút "+" thêm một
/// đoạn (nhiều lần cũng được).
struct ArrangementBar: View {
    let presentation: Presentation
    @Environment(AppEnvironment.self) private var environment
    @State private var naming: ArrangementNaming?

    var body: some View {
        let occurrences = presentation.orderedGroupOccurrences
        HStack(spacing: 6) {
            arrangementMenu
            SongOrderRow(
                occurrences: occurrences.map {
                    SongOrderRow.Item(position: $0.position, label: $0.group.label.displayName)
                },
                liveChip: nil, editable: true,
                chip: { position in
                    ArrangementChip(
                        group: occurrences[position].group, position: position, count: occurrences.count)
                },
                addMenu: {
                    addMenu { Image(systemName: "plus") }
                        .buttonStyle(EditorPlateStyle(small: true))
                        .menuIndicator(.hidden)
                },
                overflow: { allChips(occurrences) }
            )
            .frame(minWidth: 72, maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, InspectorMetrics.margin)
        .frame(height: InspectorMetrics.columnHeader)
        .sheet(item: $naming) { naming in
            ArrangementNameSheet(naming: naming) { name in
                switch naming.mode {
                case .create:
                    environment.editPresentation(String(localized: "New arrangement")) { $0.addArrangement(name: name) }
                case .rename(let id):
                    environment.editPresentation(String(localized: "Rename arrangement")) {
                        $0.renameArrangement(id, to: name)
                    }
                }
            }
        }
    }

    /// Khung nổi của nút "+N" / "≡": đủ chuỗi đoạn, kéo dòng để đổi chỗ, ✕ để gỡ, chuột phải như chip.
    private func allChips(_ occurrences: [GroupOccurrence]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            List {
                ForEach(occurrences) { occurrence in
                    ArrangementListRow(
                        group: occurrence.group, position: occurrence.position, count: occurrences.count
                    )
                    .listRowInsets(EdgeInsets(top: 1, leading: 4, bottom: 1, trailing: 4))
                }
                .onMove { from, to in
                    guard let first = from.first else { return }
                    environment.editPresentation(String(localized: "Reorder arrangement")) {
                        $0.moveInActiveArrangement(from: first, to: to)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(height: min(CGFloat(occurrences.count) * 30 + 8, 360))
            addMenu { Label("Thêm đoạn", systemImage: "plus") }
                .buttonStyle(ControlButtonStyle(small: true))
        }
        .padding(12)
        .frame(width: 260, alignment: .leading)
    }

    private func addMenu<Title: View>(@ViewBuilder label: () -> Title) -> some View {
        Menu {
            ForEach(presentation.groups) { group in
                Button(group.label.displayName) {
                    environment.editPresentation(String(localized: "Add to arrangement")) {
                        $0.appendToActiveArrangement(group.id)
                    }
                }
            }
        } label: {
            label()
        }
        .menuStyle(.button)
        .fixedSize()
        .menuHover()
        .help(Text("Add a section to the arrangement"))
        .accessibilityLabel(Text("Add a section to the arrangement"))
    }

    private var activeArrangement: Arrangement? {
        presentation.arrangements.first { $0.id == presentation.activeArrangementID }
    }

    private var arrangementMenu: some View {
        Menu {
            ForEach(presentation.arrangements) { arrangement in
                Button {
                    environment.editPresentation(String(localized: "Choose arrangement")) {
                        $0.setActiveArrangement(arrangement.id)
                    }
                } label: {
                    if arrangement.id == presentation.activeArrangementID {
                        Label(arrangement.displayName, systemImage: "checkmark")
                    } else {
                        Text(verbatim: arrangement.displayName)
                    }
                }
            }
            Divider()
            Button("New arrangement…") {
                naming = ArrangementNaming(mode: .create, name: "")
            }
            if let active = activeArrangement {
                Button("Rename arrangement…") {
                    naming = ArrangementNaming(mode: .rename(active.id), name: active.name)
                }
                Button("Delete this arrangement", role: .destructive) {
                    environment.editPresentation(String(localized: "Delete arrangement")) {
                        $0.deleteArrangement(active.id)
                    }
                }
                .disabled(presentation.arrangements.count < 2)
            }
        } label: {
            Text(verbatim: activeArrangement?.displayName ?? String(localized: "Original order"))
        }
        .menuStyle(.button)
        .buttonStyle(ControlButtonStyle(small: true))
        .fixedSize()
        .menuHover()
        .help(Text("Choose arrangement"))
        .accessibilityLabel(Text("Choose arrangement"))
    }
}

/// Một lần xuất hiện của đoạn trên hàng chip: chữ màu đoạn trên nền cùng màu nhạt, kéo để đổi chỗ, ✕ khi rê để gỡ. Bề
/// rộng phải khớp phép đo của ``SongOrderRow``: chữ 12 đậm vừa, lề 9 và 4, ✕ rộng 14 cách chữ 4.
private struct ArrangementChip: View {
    let group: SlideGroup
    let position: Int
    let count: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var isTargeted = false
    @State private var isHovered = false

    var body: some View {
        let color = GroupColors.color(group)
        Text(verbatim: group.label.displayName)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(color.opacity(isHovered || isTargeted ? 0.3 : 0.16))
            )
            // Nút gỡ nổi lên mép phải khi rê, không chừa chỗ sẵn nên chữ luôn cân giữa chip.
            .overlay(alignment: .trailing) { removeButton }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .draggable("arrangement:\(position)")
            .dropDestination(for: String.self) { items, location in
                guard let item = items.first, item.hasPrefix("arrangement:"),
                    let from = Int(item.dropFirst("arrangement:".count))
                else { return false }
                let target = location.x > 30 ? position + 1 : position
                environment.editPresentation(String(localized: "Reorder arrangement")) {
                    $0.moveInActiveArrangement(from: from, to: target)
                }
                return true
            } isTargeted: {
                isTargeted = $0
            }
            .contextMenu { ArrangementItemMenu(position: position, count: count, isList: false) }
            .help(Text("Drag to reorder"))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(verbatim: group.label.displayName))
    }

    @ViewBuilder private var removeButton: some View {
        if isHovered, count > 1 {
            Button {
                environment.removeFromArrangement(at: position)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Palette.text)
                    .frame(width: 16, height: 16)
                    .background(RoundedRectangle(cornerRadius: Metrics.radiusControl).fill(Palette.bgPressed))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverPlain)
            .padding(.trailing, 4)
            .help(Text("Remove from arrangement"))
            .accessibilityLabel(Text("Remove from arrangement"))
        }
    }
}

/// Một dòng của khung nổi thứ tự hát.
private struct ArrangementListRow: View {
    let group: SlideGroup
    let position: Int
    let count: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.text3)
                .accessibilityHidden(true)
            Text(verbatim: group.label.displayName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GroupColors.color(group))
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                environment.removeFromArrangement(at: position)
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(EditorPlateStyle(small: true, isQuiet: true))
            .disabled(count < 2)
            .help(Text("Remove from arrangement"))
            .accessibilityLabel(Text("Remove from arrangement"))
        }
        .padding(.leading, 8)
        .padding(.trailing, 2)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius).fill(isHovered ? Palette.bgHover : Palette.bgRaised)
        )
        .onHover { isHovered = $0 }
        .contextMenu { ArrangementItemMenu(position: position, count: count, isList: true) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: group.label.displayName))
    }
}

/// Menu chuột phải của một đoạn trong thứ tự hát. Cùng tên và cùng thứ tự với chip ở lưới Trực tiếp (`SongOrderChip`).
private struct ArrangementItemMenu: View {
    let position: Int
    let count: Int
    /// Trong khung nổi (danh sách dọc) thì dời là Đưa lên, Đưa xuống.
    let isList: Bool
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Button("Nhân đôi đoạn") {
            environment.editPresentation(String(localized: "Nhân đôi đoạn")) {
                $0.duplicateInArrangement(at: position)
            }
        }
        Button("Remove from arrangement") { environment.removeFromArrangement(at: position) }
            .disabled(count < 2)
        Divider()
        Button(isList ? LocalizedStringKey("Đưa lên") : LocalizedStringKey("Move left")) { move(to: position - 1) }
            .disabled(position == 0)
        Button(isList ? LocalizedStringKey("Đưa xuống") : LocalizedStringKey("Move right")) { move(to: position + 2) }
            .disabled(position == count - 1)
    }

    private func move(to target: Int) {
        environment.editPresentation(String(localized: "Reorder arrangement")) {
            $0.moveInActiveArrangement(from: position, to: target)
        }
    }
}

extension AppEnvironment {
    fileprivate func removeFromArrangement(at position: Int) {
        editPresentation(String(localized: "Remove from arrangement")) { $0.removeFromActiveArrangement(at: position) }
    }
}

/// Đang tạo hoặc đổi tên thứ tự hát.
struct ArrangementNaming: Identifiable {
    enum Mode {
        case create
        case rename(UUID)
    }

    let id = UUID()
    let mode: Mode
    let name: String
}

struct ArrangementNameSheet: View {
    let naming: ArrangementNaming
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(naming: ArrangementNaming, onSave: @escaping (String) -> Void) {
        self.naming = naming
        self.onSave = onSave
        _name = State(initialValue: naming.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if case .create = naming.mode {
                Text("New arrangement").font(Typography.blockTitle).foregroundStyle(Palette.text)
            } else {
                Text("Rename arrangement").font(Typography.blockTitle).foregroundStyle(Palette.text)
            }
            TextField("Arrangement name", text: $name)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(name)
                    dismiss()
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .font(Typography.body)
        .padding(20)
        .frame(width: 340)
        .background(Palette.bgOverlay)
    }
}

/// Một lần xuất hiện của đoạn trong thứ tự hát đang dùng.
struct GroupOccurrence: Identifiable {
    let position: Int
    let group: SlideGroup

    var id: Int { position }
}

extension Presentation {
    /// Các lần xuất hiện của đoạn theo thứ tự hát đang dùng, kèm vị trí trong thứ tự.
    var orderedGroupOccurrences: [GroupOccurrence] {
        orderedGroups().enumerated().map { GroupOccurrence(position: $0.offset, group: $0.element) }
    }
}
