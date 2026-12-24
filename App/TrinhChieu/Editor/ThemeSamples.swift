import CoreModel
import Foundation

/// Trang thử của cửa sổ Sửa mẫu (mẫu `design/theme-edit.html`, cột trái): vài trang lời và Kinh Thánh để xem mẫu
/// đang sửa trông ra sao. Trang thử chỉ nằm trong bộ nhớ, không bài nào bị sửa.
///
/// Mỗi trang có ba ô chữ gắn ba ô mẫu (Lời, Tiêu đề, Địa chỉ câu) với mã cố định, để khung vẽ chọn được ô dù đổi
/// trang thử. Ảnh dựng dùng ô gắn mẫu (giống hệt bài thật); khung vẽ dùng bản tách khỏi mẫu cùng mã để kéo được.
enum ThemeSample: String, CaseIterable, Identifiable, Sendable {
    case lyricsShort
    case lyricsLong
    case bilingual
    case scriptureShort
    case scriptureLong
    case title

    var id: String { rawValue }

    /// Mã cố định của ô chữ theo ô mẫu.
    static let elementIDs: [ThemeSlotKind: UUID] = [
        .body: UUID(uuidString: "7E3A0000-0000-4000-8000-000000000001") ?? UUID(),
        .title: UUID(uuidString: "7E3A0000-0000-4000-8000-000000000002") ?? UUID(),
        .reference: UUID(uuidString: "7E3A0000-0000-4000-8000-000000000003") ?? UUID(),
    ]
    static let slideID = UUID(uuidString: "7E3A0000-0000-4000-8000-0000000000FF") ?? UUID()
    static let presentationID = UUID(uuidString: "7E3A0000-0000-4000-8000-0000000000FE") ?? UUID()

    static func slot(ofElement id: UUID) -> ThemeSlotKind? {
        elementIDs.first { $0.value == id }?.key
    }

    var title: String {
        switch self {
        case .lyricsShort: return String(localized: "Lời 2 dòng")
        case .lyricsLong: return String(localized: "Lời 4 dòng")
        case .bilingual: return String(localized: "Lời song ngữ")
        case .scriptureShort: return String(localized: "Kinh Thánh ngắn")
        case .scriptureLong: return String(localized: "Kinh Thánh dài")
        case .title: return String(localized: "Tiêu đề")
        }
    }

    var subtitle: String {
        switch self {
        case .lyricsShort: return String(localized: "Thi Thiên 23")
        case .lyricsLong: return String(localized: "Điệp khúc dài")
        case .bilingual: return String(localized: "Việt // Anh")
        case .scriptureShort: return String(localized: "Thi Thiên 23:1")
        case .scriptureLong: return String(localized: "Rô-ma 8:38-39")
        case .title: return String(localized: "Tên bài, thông báo")
        }
    }

    var isScripture: Bool { self == .scriptureShort || self == .scriptureLong }

    /// Chữ mặc định của từng ô (bản Kinh Thánh 1925 và King James, cả hai là tài sản công cộng).
    func text(_ slot: ThemeSlotKind) -> String {
        switch (self, slot) {
        case (.lyricsShort, .body):
            return String(localized: "Dầu khi tôi đi trong trũng bóng chết,\nTôi sẽ chẳng sợ tai họa nào")
        case (.lyricsLong, .body):
            return String(localized: "Đức Giê-hô-va là Đấng chăn giữ tôi;\nTôi sẽ chẳng thiếu thốn gì.\n")
                + String(localized: "Ngài khiến tôi an nghỉ nơi đồng cỏ xanh tươi,\nDẫn tôi đến mé nước bình tịnh.")
        case (.bilingual, .body):
            return String(localized: "Đức Giê-hô-va là Đấng chăn giữ tôi\nThe Lord is my shepherd; I shall not want.")
        case (.scriptureShort, .body):
            return String(localized: "Đức Giê-hô-va là Đấng chăn giữ tôi; tôi sẽ chẳng thiếu thốn gì.")
        case (.scriptureLong, .body):
            return String(
                localized:
                    "Vì tôi chắc rằng bất kỳ sự chết, sự sống, các thiên sứ, các kẻ cầm quyền, việc bây giờ, việc hầu ")
                + String(
                    localized:
                        "đến, quyền phép, bề cao, hay là bề sâu, hoặc một vật nào, chẳng có thể phân rẽ chúng ta khỏi sự yêu "
                )
                + String(
                    localized:
                        "thương mà Đức Chúa Trời đã chứng cho chúng ta trong Đức Chúa Jêsus Christ, là Chúa chúng ta.")
        case (.scriptureShort, .reference):
            return String(localized: "Thi Thiên 23:1")
        case (.scriptureLong, .reference):
            return String(localized: "Rô-ma 8:38-39")
        case (.title, .title):
            return String(localized: "Thông báo")
        case (.title, .body):
            return String(localized: "Mời Hội Thánh cùng đứng lên thờ phượng")
        default:
            return ""
        }
    }

    /// Trang để dựng ảnh: ô chữ gắn ô mẫu, chỉ ô có chữ. Địa chỉ câu ẩn khi mẫu tắt "Hiện địa chỉ câu".
    func renderSlide(theme: Theme, texts: [ThemeSlotKind: String]) -> Slide {
        var elements: [Element] = []
        for slot in ThemeSlotKind.allCases {
            let value = texts[slot] ?? text(slot)
            guard !value.isEmpty, let id = Self.elementIDs[slot] else { continue }
            if slot == .reference, isScripture, !theme.scripture.showReference { continue }
            elements.append(.text(TextElement(id: id, slot: slot, text: value)))
        }
        return Slide(id: Self.slideID, elements: elements)
    }

    /// Trang cho khung vẽ: cả ba ô, tách khỏi mẫu (khung riêng) để kéo, đổi cỡ được. Kiểu chữ không dùng ở đây
    /// (khung vẽ chỉ vẽ khung chọn và ô gõ); để ô gõ đúng cỡ, ô Tiêu đề và Địa chỉ câu mang kiểu của ô mẫu mình.
    func canvasSlide(theme: Theme, texts: [ThemeSlotKind: String]) -> Slide {
        var elements: [Element] = []
        for slot in ThemeSlotKind.allCases {
            guard let id = Self.elementIDs[slot] else { continue }
            let style =
                slot == .body
                ? nil : TextStyleOverride(matching: theme.slots[slot].style, base: theme.slots.body.style)
            elements.append(
                .text(
                    TextElement(
                        id: id, frame: theme.slots[slot].frame, text: texts[slot] ?? text(slot),
                        style: style?.isEmpty == true ? nil : style)))
        }
        return Slide(id: Self.slideID, elements: elements)
    }

    /// Bộ trình chiếu một trang để dựng ảnh qua `EditorContentProvider`.
    func presentation(theme: Theme, texts: [ThemeSlotKind: String]) -> Presentation {
        let now = Date(timeIntervalSince1970: 0)
        let group = SlideGroup(
            label: GroupLabel(kind: isScripture ? .custom : .verse, number: 1, custom: isScripture ? title : nil),
            slides: [renderSlide(theme: theme, texts: texts)])
        return Presentation(
            id: Self.presentationID, kind: isScripture ? .generic : .song, title: title, createdAt: now,
            modifiedAt: now, themeID: theme.id, groups: [group])
    }
}
