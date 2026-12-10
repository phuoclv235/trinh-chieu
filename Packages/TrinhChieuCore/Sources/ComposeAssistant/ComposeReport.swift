import CoreModel
import Foundation
import Importers

/// Bản nháp viết thành chữ ổn định, cho công cụ `compose-draft` và tệp mong đợi của test (TA.2 mục 4.6).
public enum ComposeReport {
    /// Văn bản dựng lại bằng `LyricsText.render`, dòng `---`, mỗi cảnh báo một dòng JSON (khoá sắp xếp), thứ tự hát gợi
    /// ý nếu có, các trang AI đã sửa (bản nháp của lớp AI), rồi dòng độ tin.
    public static func lyrics(_ draft: LyricsDraft) -> String {
        let presentation = draft.lyrics.makePresentation(fallbackTitle: "Bài hát", now: Date(timeIntervalSince1970: 0))
        var lines = [LyricsText.render(presentation) + "---"]
        lines += draft.issues.map(json)
        if let order = draft.suggestedOrder {
            let names = order.compactMap { index in
                draft.lyrics.sections.indices.contains(index)
                    ? LyricsText.labelName(draft.lyrics.sections[index].label) : nil
            }
            lines.append("Thứ tự gợi ý: " + names.joined(separator: ", "))
        }
        if draft.origin == .ai {
            let changed = draft.aiChangedPages.compactMap { page -> String? in
                guard draft.lyrics.sections.indices.contains(page.section) else { return nil }
                return "\(LyricsText.labelName(draft.lyrics.sections[page.section].label)) trang \(page.page + 1)"
            }
            lines.append("AI đã sửa: " + (changed.isEmpty ? "không trang nào" : changed.joined(separator: ", ")))
        }
        lines.append("Song ngữ: \(draft.isBilingual ? "có" : "không"); độ tin: \(draft.confidence.rawValue)")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Dòng đầu là tiêu đề, ngày, giờ bắt đầu; mỗi dòng nháp một dòng JSON; rồi các cảnh báo.
    public static func plan(_ draft: PlanDraft) -> String {
        var lines = [json(PlanSummary(title: draft.title, date: draft.date, plannedStart: draft.plannedStart))]
        lines += draft.rows.map { json(RowSummary($0)) }
        lines += draft.issues.map(json)
        let stats = draft.stats
        let review = draft.needsReview ? "có" : "không"
        lines.append(
            "Đã khớp \(stats.matched), chưa chắc \(stats.uncertain), chưa khớp \(stats.unmatched) trên \(stats.rows) dòng; cần xem lại: \(review)"
        )
        return lines.joined(separator: "\n") + "\n"
    }

    struct PlanSummary: Encodable {
        var title: String?
        var date: String?
        var plannedStart: String?
    }

    struct RowSummary: Encodable {
        var line: Int
        var kind: String
        var status: String
        var time: String?
        var duration: Int?
        var person: String?
        var text: String?
        var number: String?
        var song: String?
        var reference: String?
        var candidates: Int?

        init(_ row: PlanDraft.Row) {
            line = row.sourceLine
            status = row.status.rawValue
            time = row.time
            duration = row.plannedDuration.map { Int($0) }
            person = row.person
            switch row.content {
            case .header(let title):
                kind = "header"
                text = title
            case .note(let note):
                kind = "note"
                text = note
            case .song(let query, let number, let match, let list):
                kind = "song"
                text = query
                self.number = number
                song = match?.title
                candidates = list.count
            case .scripture(let source, let checked):
                kind = "scripture"
                text = source
                reference = checked?.canonical
            }
        }
    }

    static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
