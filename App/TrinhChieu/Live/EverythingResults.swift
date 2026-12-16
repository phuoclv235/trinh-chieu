import CoreModel
import LibraryStore
import SwiftUI

/// Kết quả Tìm mọi thứ (`⌘F`, T1.25 mục 5 điểm 8, mẫu `design/live-glance.html` trạng thái `search`): thay lưới thẻ của
/// khung Media khi ô tìm có chữ. Hai cột: trái là media theo lớp (dòng có hình nhỏ và nhãn lớp), phải là bài hát,
/// Kinh Thánh, mẫu. Mỗi nhóm một dòng tiêu đề có nhãn và số kết quả; chữ khớp tô cam đất.
struct EverythingResults: View {
    let result: EverythingResult
    /// Dòng đang chọn bằng phím mũi tên (``EverythingRow/id``).
    let selectedID: String?
    /// Bấm một dòng: `true` là bấm đúp (lên màn ngay với bài hát, câu Kinh Thánh).
    let onPick: (EverythingRow, Bool) -> Void

    var body: some View {
        if result.isEmpty && !result.scriptureSearchedButEmpty {
            EmptyStateView(
                systemImage: "magnifyingglass", title: "No results",
                message: "Try fewer words, or search by hymn number."
            )
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 20) {
                        column(.media)
                        column(.content)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.visible)
                .onChange(of: selectedID) { _, id in
                    guard let id else { return }
                    proxy.scrollTo(id)
                }
            }
        }
    }

    @ViewBuilder private func column(_ column: EverythingColumn) -> some View {
        let sections = result.sections(in: column)
        VStack(alignment: .leading, spacing: 0) {
            if column == .media && sections.isEmpty {
                EverythingHeader(group: nil, title: "Media", count: 0)
                hint("Không có media nào khớp.")
            }
            ForEach(sections) { section in
                if column == .content && section.group == .themes && result.scriptureSearchedButEmpty {
                    emptyScripture
                }
                EverythingHeader(group: section.group, title: section.group.title, count: section.totalCount)
                ForEach(section.rows) { row in
                    rowView(row)
                        .id(row.id)
                }
                Spacer().frame(height: 6)
            }
            if column == .content && result.scriptureSearchedButEmpty
                && !sections.contains(where: { $0.group == .themes })
            {
                emptyScripture
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var emptyScripture: some View {
        EverythingHeader(group: .scripture, title: EverythingGroup.scripture.title, count: 0)
        hint(
            "Không có câu nào chứa “\(result.query.trimmingCharacters(in: .whitespaces))”. Thử gõ địa chỉ, ví dụ “Lu-ca 2”."
        )
        Spacer().frame(height: 6)
    }

    private func hint(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .lineLimit(2)
            .padding(.horizontal, 6)
            .frame(minHeight: 30, alignment: .leading)
    }

    @ViewBuilder private func rowView(_ row: EverythingRow) -> some View {
        let selected = row.id == selectedID
        if row.group.column == .media {
            EverythingMediaRow(row: row, terms: result.terms, isSelected: selected)
                .onTapGesture { onPick(row, false) }
        } else {
            EverythingContentRow(row: row, terms: result.terms, isSelected: selected)
                .onTapGesture(count: 2) { onPick(row, true) }
                .simultaneousGesture(TapGesture().onEnded { onPick(row, false) })
        }
    }
}

extension EverythingGroup {
    /// Nhãn nhóm trên giao diện.
    var title: String {
        switch self {
        case .overlay: "Lớp phủ"
        case .clip: "Clip"
        case .background: "Nền"
        case .audio: "Âm thanh"
        case .songs: "Bài hát"
        case .presentations: "Bộ trình chiếu"
        case .scripture: "Kinh Thánh"
        case .themes: "Mẫu trình bày"
        }
    }

    /// Nhãn lớp (``LayerTag``) của nhóm media; `nil` với nhóm nội dung.
    var layerTag: LayerTagKind? {
        switch self {
        case .overlay: .overlay
        case .clip: .clip
        case .background: .background
        case .audio: .audio
        case .songs, .presentations, .scripture, .themes: nil
        }
    }

    /// Biểu tượng của nhóm nội dung (cùng biểu tượng tab Thư viện).
    var symbol: String {
        switch self {
        case .songs: "music.note.list"
        case .presentations: "rectangle.on.rectangle"
        case .scripture: "book"
        case .themes: "paintpalette"
        case .overlay, .clip, .background, .audio: "photo"
        }
    }
}

/// Dòng tiêu đề nhóm (`.res__h`): nhãn, tên, số kết quả, đường kẻ mảnh tới mép phải.
private struct EverythingHeader: View {
    let group: EverythingGroup?
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 7) {
            if let tag = group?.layerTag {
                LayerTag(kind: tag, size: 14)
            } else {
                Image(systemName: group?.symbol ?? "photo")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.text3)
                    .frame(width: 14)
                    .accessibilityHidden(true)
            }
            Text(verbatim: title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .fixedSize()
            Text(verbatim: "\(count)")
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(Palette.text3)
            Rectangle().fill(Palette.line).frame(height: 1)
                .padding(.leading, 4)
        }
        .frame(height: 30)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Chữ có tô chỗ khớp (`mark` của mẫu: cam đất, đậm vừa).
enum EverythingHighlight {
    static func text(_ value: String, terms: [String]) -> AttributedString {
        var attributed = AttributedString(value)
        for range in EverythingSearch.highlightRanges(in: value, terms: terms) {
            guard let converted = Range<AttributedString.Index>(range, in: attributed) else { continue }
            attributed[converted].foregroundColor = Palette.accent
            attributed[converted].font = .system(size: 12.5, weight: .semibold)
        }
        return attributed
    }
}

/// Nền chung của dòng kết quả: hover xám, dòng chọn cam nhạt viền 1 px (không vạch trái, không bóng).
private struct EverythingRowBackground: ViewModifier {
    let isSelected: Bool
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(isSelected ? Palette.accentSoft : (isHovered ? Palette.bgHover : Color.clear))
            )
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.accentLine, lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Dòng media (`.rrow`, 34 px): hình nhỏ 50 × 28, nhãn lớp, tên, thời lượng.
private struct EverythingMediaRow: View {
    let row: EverythingRow
    let terms: [String]
    let isSelected: Bool
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        HStack(spacing: 8) {
            thumbnail
            if let tag = row.group.layerTag {
                LayerTag(kind: tag, size: 14)
            }
            Text(EverythingHighlight.text(row.title, terms: terms))
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            Spacer(minLength: 4)
            Text(verbatim: detail)
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(height: 34)
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .modifier(EverythingRowBackground(isSelected: isSelected))
        .help(Text(verbatim: "\(row.title) · \(row.group.title)"))
        .draggableMedia(row.media?.id.rawValue)
    }

    @ViewBuilder private var thumbnail: some View {
        if let info = row.media, info.kind != .audio {
            MediaThumbnailView(info: info, isMissing: environment.content?.mediaURL(info.id) == nil)
                .frame(width: 50, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        } else {
            Image(systemName: "waveform")
                .font(.system(size: 13))
                .foregroundStyle(Palette.text3)
                .frame(width: 50, height: 28)
                .background(RoundedRectangle(cornerRadius: 3).fill(Palette.bgStage))
                .accessibilityHidden(true)
        }
    }

    private var detail: String {
        guard let info = row.media else { return "" }
        if info.kind == .image { return "ảnh" }
        return info.duration.map(LibraryRows.duration) ?? ""
    }
}

/// Dòng bài hát, câu Kinh Thánh, mẫu (`.lrow`, 30 px): số thánh ca, tên, đoạn chữ khớp ở mép phải.
private struct EverythingContentRow: View {
    let row: EverythingRow
    let terms: [String]
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: row.number ?? "·")
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
                .frame(width: 34, alignment: .trailing)
                .padding(.trailing, 6)
            Text(EverythingHighlight.text(row.title, terms: terms))
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            Spacer(minLength: 6)
            meta
        }
        .frame(height: 30)
        .padding(.leading, 0)
        .padding(.trailing, 8)
        .modifier(EverythingRowBackground(isSelected: isSelected))
        .help(Text(verbatim: help))
    }

    @ViewBuilder private var meta: some View {
        if let snippet = row.snippet {
            Text(EverythingHighlight.text(snippet, terms: terms))
                .font(.system(size: 11))
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
                .truncationMode(.tail)
        } else if let label = metaLabel {
            Text(verbatim: label)
                .font(.system(size: 11))
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var metaLabel: String? {
        switch row.target {
        case .bookCompletion: "Gõ tiếp chương"
        case .theme: "Mẫu"
        case .presentation: row.subtitle
        case .media, .scripture: nil
        }
    }

    private var help: String {
        switch row.target {
        case .bookCompletion: "Enter: điền tên sách để gõ tiếp chương, câu"
        case .theme: "Mẫu trình bày: chọn ở trình soạn hoặc Cài đặt"
        case .presentation, .scripture: "Bấm: xem lưới trang · Bấm đúp hoặc ⌘Enter: lên màn trang đầu"
        case .media: row.title
        }
    }
}
