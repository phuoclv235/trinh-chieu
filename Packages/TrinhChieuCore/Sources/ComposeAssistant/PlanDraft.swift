import CoreModel
import Foundation
import Scripture

/// Tuỳ chọn dựng chương trình từ văn bản.
public struct PlanComposeOptions: Sendable, Hashable, Codable {
    /// Mã bản dịch ghi vào `PlanScriptureItem`.
    public var translation: String
    /// Tập thánh ca ưu tiên khi cùng số có ở nhiều tập.
    public var defaultHymnal: String?
    /// `yyyy-MM-dd`, để suy ra năm khi văn bản chỉ ghi ngày và tháng.
    public var today: String
    public var maxCandidates: Int

    public init(today: String, translation: String = "vi1925", defaultHymnal: String? = nil, maxCandidates: Int = 5) {
        self.today = today
        self.translation = translation
        self.defaultHymnal = defaultHymnal
        self.maxCandidates = maxCandidates
    }
}

/// Bản nháp chương trình: các dòng đã đọc, đã nối với thư viện và địa chỉ câu, chưa ghi vào đâu.
public struct PlanDraft: Sendable, Hashable {
    public enum Status: String, Sendable, Codable {
        case matched, uncertain, unmatched, plain
    }

    public enum Content: Sendable, Hashable {
        case header(title: String)
        case song(query: String, number: String?, match: SongCatalog.Entry?, candidates: [SongCatalog.Match])
        case scripture(text: String, reference: ScriptureReference?)
        case note(text: String)
    }

    public struct Row: Sendable, Hashable, Identifiable {
        /// Tất định: `UUID(hashing:)` của số dòng và thứ tự trong dòng.
        public var id: UUID
        public var sourceLine: Int
        /// Chữ gốc của dòng, để hiện cạnh kết quả.
        public var sourceText: String
        /// `HH:mm`.
        public var time: String?
        /// Giây.
        public var plannedDuration: Double?
        public var person: String?
        public var content: Content
        public var status: Status

        public init(
            id: UUID, sourceLine: Int, sourceText: String, time: String? = nil, plannedDuration: Double? = nil,
            person: String? = nil, content: Content, status: Status
        ) {
            self.id = id
            self.sourceLine = sourceLine
            self.sourceText = sourceText
            self.time = time
            self.plannedDuration = plannedDuration
            self.person = person
            self.content = content
            self.status = status
        }
    }

    public struct Stats: Sendable, Hashable, Codable {
        public var rows = 0
        public var matched = 0
        public var uncertain = 0
        public var unmatched = 0

        public init() {}
    }

    public var title: String?
    /// `yyyy-MM-dd`.
    public var date: String?
    /// `HH:mm`, giờ của dòng đầu có giờ.
    public var plannedStart: String?
    public var rows: [Row]
    public var issues: [ComposeIssue]
    /// Mã bản dịch ghi vào mục Kinh Thánh (`PlanComposeOptions.translation`).
    public var translation: String

    public init(
        title: String? = nil, date: String? = nil, plannedStart: String? = nil, rows: [Row] = [],
        issues: [ComposeIssue] = [], translation: String = "vi1925"
    ) {
        self.title = title
        self.date = date
        self.plannedStart = plannedStart
        self.rows = rows
        self.issues = issues
        self.translation = translation
    }

    public var stats: Stats {
        var stats = Stats()
        stats.rows = rows.count
        for row in rows {
            switch row.status {
            case .matched:
                stats.matched += 1
            case .uncertain:
                stats.uncertain += 1
            case .unmatched:
                stats.unmatched += 1
            case .plain:
                break
            }
        }
        return stats
    }

    /// Có dòng lạ (`unknownLine`) hoặc hơn một phần ba số dòng không khớp: cổng của lớp AI (PR 4).
    public var needsReview: Bool {
        if issues.contains(where: { $0.code == .unknownLine }) { return true }
        let stats = stats
        return stats.rows > 0 && stats.unmatched * 3 > stats.rows
    }

    /// Bạn chọn một ứng viên cho một dòng bài hát: dòng thành `matched`. Mã dòng hoặc mã bài lạ thì không đổi gì.
    public mutating func choose(_ songID: UUID, forRow rowID: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == rowID }),
            case .song(let query, let number, _, let candidates) = rows[index].content,
            let entry = candidates.first(where: { $0.entry.id == songID })?.entry
        else { return }
        rows[index].content = .song(query: query, number: number, match: entry, candidates: candidates)
        rows[index].status = .matched
    }

    /// K11: bản nháp vừa dựng lại (sửa chữ, sang tab khác rồi quay lại) giữ bài bạn đã chọn cho dòng "Chưa chắc":
    /// dòng cùng chữ gốc mà ở bản trước đã có bài, và bài đó vẫn là một ứng viên, thì chọn lại bài đó.
    public mutating func keepChoices(from previous: PlanDraft) {
        var chosen: [String: UUID] = [:]
        for row in previous.rows where row.status == .matched {
            if case .song(_, _, let match?, let candidates) = row.content, candidates.count > 1 {
                chosen[row.sourceText] = match.id
            }
        }
        guard !chosen.isEmpty else { return }
        for row in rows where row.status == .uncertain {
            guard let songID = chosen[row.sourceText] else { continue }
            choose(songID, forRow: row.id)
        }
    }

    /// Chương trình từ bản nháp. Không ghi gì ra đĩa.
    public func makePlan(title: String, date: String, makeID: () -> UUID = UUID.init) -> ServicePlan {
        let id = makeID()
        return ServicePlan(
            id: id, title: title, date: date, plannedStart: plannedStart, items: makeItems(makeID: makeID))
    }

    /// Chỉ các mục, để chèn vào chương trình đang mở. Mục chưa khớp thành ghi chú "Chưa khớp: …" để không mất gì.
    public func makeItems(makeID: () -> UUID = UUID.init) -> [ServicePlanItem] {
        rows.map { row in
            let duration = row.plannedDuration
            switch row.content {
            case .header(let title):
                return .header(
                    PlanHeaderItem(
                        id: makeID(), title: Self.headerTitle(title, person: row.person), plannedDuration: duration))
            case .song(let query, _, let match, _):
                if row.status == .matched, let match {
                    return .presentation(
                        PlanPresentationItem(id: makeID(), presentationID: match.id, plannedDuration: duration))
                }
                return .note(PlanNoteItem(id: makeID(), text: Self.unmatchedText(query), plannedDuration: duration))
            case .scripture(let text, let reference):
                if row.status == .matched, let reference {
                    let item = PlanScriptureItem(
                        id: makeID(), reference: reference.canonical, translation: translation,
                        plannedDuration: duration)
                    return .scripture(item)
                }
                return .note(PlanNoteItem(id: makeID(), text: Self.unmatchedText(text), plannedDuration: duration))
            case .note(let text):
                return .note(PlanNoteItem(id: makeID(), text: text, plannedDuration: duration))
            }
        }
    }

    /// "Tên mục · Người phụ trách" (đặc tả mục 13 câu 2: chưa thêm trường, không đổi định dạng tệp).
    static func headerTitle(_ title: String, person: String?) -> String {
        guard let person, !person.isEmpty else { return title }
        return title.isEmpty ? person : "\(title) · \(person)"
    }

    static func unmatchedText(_ text: String) -> String {
        UIText.s("Chưa khớp: %@", "\(text)")
    }
}
