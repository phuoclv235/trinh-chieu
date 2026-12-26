import CoreModel
import LibraryStore
import SwiftUI
import os

private let conflictLog = Logger(.lib, "ConflictPane")

/// Mục "Xử lý xung đột" của cửa sổ Thư viện (TS.2 PR 2, mẫu `design/library-care.html`): danh sách tệp `.conflict-`,
/// bộ trình chiếu so hai cột theo đoạn ("Bản của bạn" | "Bản từ máy khác"), chọn từng đoạn, từng trường rồi Áp dụng;
/// loại tài liệu khác chọn cả bản. Bài đang lên màn chỉ giữ được bản của bạn cho tới khi rời màn.
struct ConflictPane: View {
    let library: LibraryStore

    @Environment(AppEnvironment.self) private var environment
    @State private var files: [ConflictFile] = []
    @State private var hasScanned = false
    @State private var selectedID: String?
    @State private var mine: Presentation?
    @State private var theirs: Presentation?
    @State private var comparison: PresentationComparison?
    @State private var choices = ConflictChoices()
    @State private var isLoading = false
    @State private var isApplying = false
    @State private var note: String?

    var body: some View {
        HStack(spacing: 0) {
            list
                .frame(width: 300)
                .background(Palette.bgPanel)
            Hairline(vertical: true)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .bottom) {
            if let note {
                HStack(spacing: 10) {
                    Text(verbatim: note).font(Typography.control).foregroundStyle(Palette.text).lineLimit(2)
                    IconButton(systemImage: "xmark", label: "Đóng", small: true) { self.note = nil }
                }
                .modifier(BannerStyle())
            }
        }
        // Đọc lại khi tệp xung đột tới hay mất trong lúc ô đang mở, không cần đổi mục rồi quay lại.
        .task(id: library.conflictRevision) { await refresh() }
    }

    private var selected: ConflictFile? { files.first { $0.id == selectedID } }

    private func isOnAir(_ file: ConflictFile) -> Bool {
        guard file.isPresentation, let show = environment.show, let content = environment.content else {
            return false
        }
        return show.state.presentationsOnAir(provider: content).contains(file.documentID)
    }

    // MARK: - Danh sách

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Xung đột").font(Typography.columnTitle).foregroundStyle(Palette.text)
                Spacer()
                Text(verbatim: UIText.s("%@ tệp", "\(files.count)")).font(Typography.caption).foregroundStyle(
                    Palette.text3)
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(files) { file in
                        let isSelected = file.id == selectedID
                        Button {
                            Task { await select(file) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: file.title.isEmpty ? String(localized: "Không có tên") : file.title)
                                    .font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                                    .foregroundStyle(Palette.text)
                                Text(verbatim: subtitle(file))
                                    .font(Typography.caption).lineLimit(1)
                                    .foregroundStyle(file.readable ? Palette.text3 : Palette.late)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: Metrics.radius)
                                    .fill(isSelected ? Palette.bgPressed : .clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private func subtitle(_ file: ConflictFile) -> String {
        if let problem = file.problem { return problem }
        let kind: String
        if let shared = file.shared {
            kind = shared.title
        } else {
            kind = Self.kindTitle(file.kind)
        }
        guard let date = file.detectedAt else { return kind }
        return UIText.s(
            "%@ · phát hiện %@ %@", "\(kind)", "\(ServiceLogFormat.dayTitle(date))", "\(ServiceLogFormat.clock(date))")
    }

    private static func kindTitle(_ kind: LibraryDocumentKind) -> String {
        switch kind {
        case .presentation: return String(localized: "Bộ trình chiếu")
        case .plan: return String(localized: "Chương trình")
        case .theme: return String(localized: "Mẫu")
        case .look: return String(localized: "Cảnh")
        case .planTemplate: return String(localized: "Mẫu chương trình")
        case .macro: return String(localized: "Thao tác nhanh")
        default: return String(localized: "Tài liệu")
        }
    }

    // MARK: - Chi tiết

    @ViewBuilder private var detail: some View {
        if !hasScanned {
            ProgressView().controlSize(.small)
        } else if files.isEmpty {
            EmptyStateView(
                systemImage: "checkmark.circle", title: "Không có xung đột",
                message:
                    "Khi hai máy cùng sửa một tài liệu trên thư viện dùng chung, Hệ thống giữ cả hai bản và báo ở đây."
            )
        } else if let file = selected {
            VStack(alignment: .leading, spacing: 0) {
                detailHead(file)
                if isLoading {
                    ProgressView().controlSize(.small).padding(20)
                    Spacer()
                } else if !file.readable {
                    unreadable(file)
                } else if file.isPresentation, let comparison {
                    ScrollView { presentationCompare(comparison, onAir: isOnAir(file)).padding(20) }
                } else {
                    wholeDocument(file)
                }
            }
        } else {
            EmptyStateView(systemImage: "arrow.left", title: "Chọn một tệp", message: "Chọn tệp xung đột bên trái.")
        }
    }

    private func detailHead(_ file: ConflictFile) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: file.title.isEmpty ? String(localized: "Không có tên") : file.title)
                    .font(Typography.sourceTitle).foregroundStyle(Palette.text).lineLimit(1)
                Text(verbatim: subtitle(file)).font(.system(size: 12.5)).foregroundStyle(Palette.text2)
                if isOnAir(file) {
                    Text(
                        verbatim:
                            "Bài đang lên màn: lúc này chỉ giữ được bản của bạn. Lấy phần của máy khác sau khi bài rời màn."
                    )
                    .font(Typography.caption).foregroundStyle(Palette.late)
                }
            }
            Spacer(minLength: 12)
            if file.isPresentation, comparison != nil {
                Button {
                    if let comparison { choices = ConflictChoices.all(.mine, for: comparison) }
                } label: {
                    Text("Giữ hết của bạn")
                }
                .buttonStyle(ControlButtonStyle())
                Button {
                    if let comparison { choices = ConflictChoices.all(.theirs, for: comparison) }
                } label: {
                    Text("Lấy hết của máy khác")
                }
                .buttonStyle(ControlButtonStyle())
                .disabled(isOnAir(file))
                Button {
                    Task { await applyMerge(file) }
                } label: {
                    Text("Áp dụng")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .disabled(isApplying)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func unreadable(_ file: ConflictFile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: file.problem ?? String(localized: "Hệ thống không đọc được tệp xung đột này."))
                .font(Typography.control).foregroundStyle(Palette.text2)
            Button {
                Task { await resolve(file, .keepMine) }
            } label: {
                Text("Bỏ tệp này, giữ bản của bạn")
            }
            .buttonStyle(ControlButtonStyle())
            .disabled(isApplying)
            Spacer()
        }
        .padding(20)
    }

    private func wholeDocument(_ file: ConflictFile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Loại tài liệu này chọn cả bản: giữ bản trên máy này, hoặc lấy bản từ máy khác.")
                .font(Typography.control).foregroundStyle(Palette.text2)
            HStack(spacing: 10) {
                Button {
                    Task { await resolve(file, .keepMine) }
                } label: {
                    Text("Giữ bản của bạn")
                }
                .buttonStyle(ControlButtonStyle())
                Button {
                    Task { await resolve(file, .keepTheirs) }
                } label: {
                    Text("Lấy bản từ máy khác")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .disabled(isOnAir(file))
            }
            .disabled(isApplying)
            Spacer()
        }
        .padding(20)
    }

    private func presentationCompare(_ comparison: PresentationComparison, onAir: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            let changedFields = comparison.fields.filter { $0.mine != $0.theirs }
            if !changedFields.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(changedFields) { field in
                        compareRow(
                            title: field.name, mine: field.mine, theirs: field.theirs,
                            side: choices.fields[field.id] ?? .mine, onAir: onAir
                        ) { choices.fields[field.id] = $0 }
                    }
                }
            }
            Toggle(isOn: $choices.keepBothForChanged) {
                Text("Đoạn khác nhau: giữ cả hai (bản của máy khác thành nhóm mới ngay sau)")
            }
            .toggleStyle(.checkbox)
            .font(Typography.control)
            .disabled(onAir)
            ForEach(comparison.sections) { section in
                if section.state != .same {
                    compareRow(
                        title: section.label.displayName,
                        mine: section.state == .onlyTheirs
                            ? String(localized: "(không có)") : section.mineLines.joined(separator: "\n"),
                        theirs: section.state == .onlyMine
                            ? String(localized: "(không có)") : section.theirsLines.joined(separator: "\n"),
                        side: choices.sections[section.id] ?? .mine, onAir: onAir
                    ) { choices.sections[section.id] = $0 }
                }
            }
            let same = comparison.sections.filter { $0.state == .same }.count
            if same > 0 {
                Text(verbatim: UIText.s("%@ đoạn giống nhau ở hai bản, không cần chọn.", "\(same)"))
                    .font(Typography.caption).foregroundStyle(Palette.text3)
            }
        }
    }

    private func compareRow(
        title: String, mine: String, theirs: String, side: PresentationComparison.Side, onAir: Bool,
        choose: @escaping (PresentationComparison.Side) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title).font(Typography.bodyStrong).foregroundStyle(Palette.text)
            HStack(alignment: .top, spacing: 12) {
                pickCard(String(localized: "Bản của bạn"), text: mine, isOn: side == .mine) { choose(.mine) }
                pickCard(String(localized: "Bản từ máy khác"), text: theirs, isOn: side == .theirs) { choose(.theirs) }
                    .disabled(onAir)
            }
        }
        .padding(.vertical, 8)
    }

    private func pickCard(_ label: String, text: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isOn ? Palette.accent : Palette.text3)
                        .accessibilityHidden(true)
                    Text(verbatim: label).font(Typography.caption).foregroundStyle(Palette.text3)
                }
                Text(verbatim: text.isEmpty ? String(localized: "(trống)") : text)
                    .font(Typography.control).foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(isOn ? Palette.accentSoft : Palette.bgPanel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                    .strokeBorder(isOn ? Palette.accentLine : Palette.line, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Việc

    private func refresh() async {
        files = await library.conflictFiles()
        hasScanned = true
        if let first = files.first(where: { $0.id == selectedID }) ?? files.first {
            await select(first)
        } else {
            selectedID = nil
        }
    }

    private func select(_ file: ConflictFile) async {
        selectedID = file.id
        comparison = nil
        mine = nil
        theirs = nil
        choices = ConflictChoices()
        isLoading = false
        guard file.isPresentation, file.readable else { return }
        isLoading = true
        // Chọn nhanh sang tệp khác: lượt cũ không tắt chỉ báo đang nạp của lượt mới.
        defer { if selectedID == file.id { isLoading = false } }
        let loaded = await library.loadPresentationConflict(file)
        guard selectedID == file.id, let left = loaded.mine, let right = loaded.theirs else { return }
        let result = await Task.detached(priority: .userInitiated) {
            PresentationDiff.compare(mine: left, theirs: right)
        }.value
        // So ở nền xong mà người dùng đã chọn tệp khác: bỏ kết quả, không gán phép so của tệp này vào tệp kia (dò lỗi
        // 25/12, T40). Gán cả ba cùng lúc để hai bản và phép so luôn của cùng một tệp.
        guard selectedID == file.id else { return }
        mine = left
        theirs = right
        comparison = result
    }

    private func applyMerge(_ file: ConflictFile) async {
        guard let mine, let theirs else { return }
        let onAir = isOnAir(file)
        if onAir {
            await resolve(file, .keepMine)
            return
        }
        let merged = PresentationDiff.merge(mine: mine, theirs: theirs, choices: choices, now: Date())
        await resolve(file, .merged(merged))
    }

    private func resolve(_ file: ConflictFile, _ outcome: ConflictOutcome) async {
        isApplying = true
        defer { isApplying = false }
        do {
            try await library.resolveConflict(file, outcome: outcome, onAir: isOnAir(file))
            note = UIText.s("Đã xử lý xung đột của “%@”. Bản cũ nằm trong Thùng rác của thư viện.", "\(file.title)")
        } catch let error as LibraryStoreError {
            note = error.message
            conflictLog.error(
                "Không xử lý được xung đột: \(String(describing: error), privacy: .public)")
        } catch {
            note = String(localized: "Hệ thống chưa xử lý được xung đột này.")
            conflictLog.error(
                "Không xử lý được xung đột: \(String(describing: error), privacy: .public)")
        }
        await refresh()
    }
}
