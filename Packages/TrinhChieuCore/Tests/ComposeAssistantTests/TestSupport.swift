import ComposeAssistant
import CoreModel
import Foundation
import Importers
import LiveCaption
import Testing

/// Đường dẫn tệp mẫu trong `Fixtures/`.
func fixtureURL(_ path: String) throws -> URL {
    let root = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    return root.appendingPathComponent(path)
}

/// Chữ các trang của từng đoạn.
func pages(_ draft: LyricsDraft) -> [[String]] {
    draft.lyrics.sections.map(\.slides)
}

/// Tên các đoạn.
func labels(_ draft: LyricsDraft) -> [String] {
    draft.lyrics.sections.map { LyricsText.labelName($0.label) }
}

func codes(_ issues: [ComposeIssue]) -> [ComposeIssue.Code] {
    issues.map(\.code)
}

/// Mã bài cố định cho test.
func songID(_ number: Int) -> UUID {
    UUID(hashing: "test-song:\(number)")
}

/// Danh mục bài hát tự đặt tên (không chép tên bài có bản quyền).
let testEntries: [SongCatalog.Entry] = [
    .init(id: songID(1), title: "Ánh Sáng Ban Mai", number: "12", hymnal: "Thánh Ca"),
    .init(id: songID(2), title: "Sáng Nay Con Đến", number: "34", hymnal: "Thánh Ca"),
    .init(id: songID(3), title: "Bình An Trong Tay Chúa", number: "34", hymnal: "Tôn Vinh Ca"),
    .init(id: songID(4), title: "Hát Lên Ca Ngợi", number: "056", hymnal: "Thánh Ca"),
    .init(id: songID(5), title: "Dòng Sông Yêu Thương"),
    .init(id: songID(6), title: "Ngợi Khen Đấng Chăn Chiên", number: "101", hymnal: "Thánh Ca"),
    .init(id: songID(7), title: "Ngợi Khen Đấng Chăn Chiên Hiền Lành", number: "210", hymnal: "Tôn Vinh Ca"),
    .init(id: songID(8), title: "Vững Vàng Trên Đá", number: "88", hymnal: "Thánh Ca"),
    .init(id: songID(9), title: "Tạ Ơn Ngài"),
    .init(id: songID(10), title: "Tạ Ơn Ngài"),
    .init(id: songID(11), title: ""),
]

let testCatalog = SongCatalog(entries: testEntries)

/// Giới hạn dựng tay (chỉ số câu, không có chữ bản dịch): Giăng, Rô-ma, I Cô-rinh-tô, Ma-thi-ơ theo số câu thật;
/// Thi Thiên 150 chương mỗi chương 10 câu; không có II Cô-rinh-tô (bản dịch thiếu sách).
let testBounds = ScriptureBounds(verseCounts: [
    "John": [51, 25, 36, 54, 47, 71, 53, 59, 41, 42, 57, 50, 38, 31, 27, 33, 26, 40, 42, 31, 25],
    "Ps": Array(repeating: 10, count: 150),
    "Rom": [32, 29, 31, 25, 21, 23, 25, 39, 33, 21, 36, 21, 14, 23, 33, 27],
    "1Cor": [31, 16, 23, 21, 13, 20, 40, 13, 27, 33, 34, 31, 13, 40, 58, 24],
    "Matt": [
        25, 23, 17, 25, 48, 34, 29, 34, 38, 42, 30, 50, 58, 36, 39, 28, 27, 35, 30, 34, 46, 46, 39, 51, 46, 75, 66, 20,
    ],
    "Ezra": [11, 70, 13, 24, 17, 22, 28, 36, 15, 44],
])

let testOptions = PlanComposeOptions(today: "2026-12-10")

func plan(
    _ text: String, catalog: SongCatalog = testCatalog, bounds: ScriptureBounds? = testBounds,
    options: PlanComposeOptions = testOptions
) -> PlanDraft {
    PlanComposer.compose(text, catalog: catalog, bounds: bounds, options: options)
}

/// Mô tả ngắn một dòng nháp, để so trong test.
func describe(_ row: PlanDraft.Row) -> String {
    switch row.content {
    case .header(let title):
        return "header:\(title)"
    case .note(let text):
        return "note:\(text)"
    case .song(let query, _, let match, _):
        return "song:\(query)=\(match?.title ?? "-"):\(row.status.rawValue)"
    case .scripture(let text, let reference):
        return "scripture:\(text)=\(reference?.canonical ?? "-"):\(row.status.rawValue)"
    }
}

func describe(_ draft: PlanDraft) -> [String] {
    draft.rows.map(describe)
}
