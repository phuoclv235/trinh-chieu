import CoreModel
import SwiftUI

/// Một dòng của ô chọn nội dung cho Bảng bấm nhanh: media, bài hát, bộ trình chiếu, Thao tác nhanh, Nguồn vào.
struct QuickContentChoice: Identifiable, Hashable {
    enum Category: Hashable, CaseIterable {
        case all
        case media
        case document
        case macro
        case input
    }

    let id: String
    let target: QuickTarget
    let title: String
    let systemImage: String
    let group: Category
}

extension AppEnvironment {
    /// Đích ô của một media: âm thanh lên lớp Âm thanh, media ngăn Lớp phủ lên Lớp phủ, còn lại lên Nền.
    func quickMediaTarget(_ info: MediaAssetInfo) -> QuickTarget {
        let layer: QuickMediaLayer = info.kind == .audio ? .audio : (info.role == .overlay ? .overlay : .background)
        return .media(info.id, layer: layer)
    }

    /// Mọi nội dung ghim được từ ô "+", mỗi nhóm xếp theo tên.
    var quickContentChoices: [QuickContentChoice] {
        guard let library else { return [] }
        func byName(_ lhs: QuickContentChoice, _ rhs: QuickContentChoice) -> Bool {
            lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        let media = library.media.values.map { info in
            QuickContentChoice(
                id: "m:" + info.id.rawValue, target: quickMediaTarget(info), title: info.originalName,
                systemImage: info.kind == .audio ? "music.note" : (info.kind == .video ? "film" : "photo"),
                group: .media)
        }
        let documents = library.presentations.values.map { presentation in
            QuickContentChoice(
                id: "d:" + presentation.id.uuidString, target: .document(presentation.id), title: presentation.title,
                systemImage: presentation.kind == .song ? "music.quarternote.3" : "rectangle.stack", group: .document)
        }
        let macros = quickMacroChoices.map { macro in
            QuickContentChoice(
                id: "q:" + macro.id.uuidString, target: .macro(macro.id), title: macro.name,
                systemImage: "bolt", group: .macro)
        }
        var inputs = captureSources.list.sources.map { source in
            QuickContentChoice(
                id: "i:" + source.id.rawValue, target: .input(source.id, layer: .zoom), title: source.name,
                systemImage: "video", group: .input)
        }
        inputs.append(
            QuickContentChoice(
                id: "z:ribbon", target: .zoomRibbon, title: String(localized: "Dải Zoom dưới LED"),
                systemImage: "rectangle.bottomthird.inset.filled", group: .input))
        return media.sorted(by: byName) + documents.sorted(by: byName) + macros + inputs
    }
}

/// Ô chọn nội dung: tìm không dấu, lọc theo nhóm, nội dung đã có ô thì mờ kèm số phím của ô đó.
struct QuickContentPicker: View {
    /// Đích đang là nội dung của ô (đổi nội dung); `nil` khi thêm ô.
    let current: QuickTarget?
    let onPick: (QuickTarget) -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var query = ""
    @State private var group: QuickContentChoice.Category = .all
    @FocusState private var searchFocused: Bool

    var body: some View {
        let results = filtered
        VStack(alignment: .leading, spacing: 8) {
            TextField(text: $query, prompt: Text("Tìm media, bài, Thao tác nhanh")) {
                Text("Tìm nội dung")
            }
            .textFieldStyle(.roundedBorder)
            .focused($searchFocused)
            .onSubmit {
                if let first = results.first(where: { pinnedKey($0) == nil }) { onPick(first.target) }
            }
            SegmentedChoice(
                options: [
                    // Chỉ biểu tượng, tên nhóm ở chú giải: năm nhóm chia đều 292 điểm thì chữ tiếng Việt bị cắt
                    // ("Thao t…", "Nguồ…", Mac Studio 01/01).
                    .init(value: .all, title: UIText.s("Tất cả"), systemImage: "square.grid.2x2"),
                    .init(value: .media, title: UIText.s("Media"), systemImage: "photo.on.rectangle"),
                    .init(value: .document, title: UIText.s("Bài"), systemImage: "music.quarternote.3"),
                    .init(value: .macro, title: UIText.s("Thao tác"), systemImage: "bolt"),
                    .init(value: .input, title: UIText.s("Nguồn vào"), systemImage: "video"),
                ],
                selection: $group,
                accessibilityTitle: Text("Nhóm nội dung"),
                small: true,
                fills: true
            )
            .frame(maxWidth: .infinity)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if results.isEmpty {
                        Text("Không có nội dung khớp.")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                            .padding(.vertical, 6)
                    }
                    ForEach(results) { choice in
                        row(choice)
                    }
                }
            }
            .frame(height: 200)
            .thinScrollers()
        }
        .onAppear { searchFocused = true }
    }

    private func row(_ choice: QuickContentChoice) -> some View {
        let pinned = pinnedKey(choice)
        let isCurrent = current.map { QuickBoardEdit.sameTarget($0, choice.target) } ?? false
        return Button {
            onPick(choice.target)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: choice.systemImage)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.text3)
                    .frame(width: 16)
                Text(verbatim: choice.title)
                    .font(Typography.control)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                } else if let pinned {
                    Text(verbatim: pinned)
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .disabled(pinned != nil || isCurrent)
        .opacity(pinned != nil && !isCurrent ? 0.45 : 1)
        .help(pinned.map { Text(verbatim: UIText.s("Đã có ô %@", $0)) } ?? Text(verbatim: choice.title))
    }

    private var filtered: [QuickContentChoice] {
        let needle = CuePickerSheet.fold(query.trimmingCharacters(in: .whitespaces))
        return environment.quickContentChoices.filter { choice in
            (group == .all || choice.group == group)
                && (needle.isEmpty || CuePickerSheet.fold(choice.title).contains(needle))
        }
    }

    /// Phím của ô đang giữ nội dung này ("Trang 2 · ⌃3" hay "⌃3"), hoặc `nil` nếu chưa có ô.
    private func pinnedKey(_ choice: QuickContentChoice) -> String? {
        guard let board = environment.library?.quickBoard,
            let item = board.pinned.first(where: { QuickBoardEdit.sameTarget($0.target, choice.target) }),
            let position = item.position
        else { return nil }
        let key = "⌃\(position % QuickBoard.pageSize + 1)"
        let page = position / QuickBoard.pageSize
        return page == 0 ? key : UIText.s("Trang %@ · %@", "\(page + 1)", key)
    }
}

/// Bảng nổi của ô "+": bấm vào đâu trên ô cũng mở (Phuoc 01/01: "chưa cho click vào ô có dấu +"). Chọn nội dung là
/// thêm ô vào đúng vị trí; cuối bảng là các lối tắt cũ của menu "+".
struct QuickAddPanel: View {
    let position: Int
    let onDone: () -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let editable = environment.canEditQuickBoard
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: UIText.s("Thêm ô ⌃%@", "\(position % QuickBoard.pageSize + 1)"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text)
            if !editable {
                Text("Đang khoá: mở khoá để thêm ô.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.lock)
            }
            QuickContentPicker(current: nil) { target in
                if environment.pinQuickTarget(target, at: position) { onDone() }
            }
            .disabled(!editable)
            Divider()
            HStack(spacing: 6) {
                Button {
                    onDone()
                    environment.openMacroCapture(pinAt: position)
                } label: {
                    Text("Lưu đang chiếu thành ô…")
                }
                .buttonStyle(.hoverPlain)
                .disabled(environment.library == nil)
                .help(Text("⌃⌥⌘S"))
                Spacer(minLength: 4)
                if environment.quickHiddenCount > 0 {
                    Button {
                        environment.showHiddenQuickMedia()
                    } label: {
                        Text(verbatim: UIText.s("Hiện lại ô đã ẩn (%@)", "\(environment.quickHiddenCount)"))
                    }
                    .buttonStyle(.hoverPlain)
                    .disabled(!editable)
                }
            }
            .font(Typography.control)
            .foregroundStyle(Palette.text2)
        }
        .frame(width: Self.contentWidth, alignment: .leading)
        .padding(12)
    }

    /// Bề ngang nội dung bảng nổi (mẫu `design/quick-cell-editor.html`, kiểu A rộng 316 kể cả lề).
    static let contentWidth: CGFloat = 292
}
