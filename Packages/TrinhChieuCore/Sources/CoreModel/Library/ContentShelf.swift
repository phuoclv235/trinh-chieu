import Foundation
import VietText

/// Phần một bộ trình chiếu mà kệ Nội dung cần (T1.26): nhẹ, để thư viện hàng nghìn bộ không phải giữ cả trang.
public struct ContentShelfItem: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var kind: PresentationKind
    public var title: String
    public var tags: [String]
    public var category: PresentationCategory?
    public var pinned: Bool
    public var modifiedAt: Date

    public init(
        id: UUID, kind: PresentationKind, title: String, tags: [String] = [], category: PresentationCategory? = nil,
        pinned: Bool = false, modifiedAt: Date
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.tags = tags
        self.category = category
        self.pinned = pinned
        self.modifiedAt = modifiedAt
    }

    public init(_ presentation: Presentation) {
        self.init(
            id: presentation.id, kind: presentation.kind, title: presentation.title, tags: presentation.tags,
            category: presentation.category, pinned: presentation.pinned, modifiedAt: presentation.modifiedAt)
    }
}

/// Ngày nhóm của một chương trình và các bộ trình chiếu trong đó.
public struct ContentShelfPlan: Sendable, Hashable {
    /// Ngày nhóm dạng `yyyy-MM-dd` (như `ServicePlan.date`).
    public var date: String
    public var presentationIDs: Set<UUID>

    public init(date: String, presentationIDs: Set<UUID>) {
        self.date = date
        self.presentationIDs = presentationIDs
    }

    public init(_ plan: ServicePlan) {
        var ids = Set<UUID>()
        for case .presentation(let item) in plan.items {
            ids.insert(item.presentationID)
        }
        self.init(date: plan.date, presentationIDs: ids)
    }
}

/// Nhóm của kệ Nội dung, theo thứ tự hiện.
public enum ContentShelfGroupKind: String, Sendable, Hashable, CaseIterable {
    /// Từ thứ Hai của tuần chứa Chúa Nhật sắp tới trở đi.
    case thisWeek
    /// Giữ lâu dài, bất kể ngày.
    case pinned
    /// Bảy ngày trước "Tuần này".
    case lastWeek
    /// Từ bốn tuần trước tới trước "Tuần trước".
    case thisMonth
    /// Cũ hơn 4 tuần: được "Dọn…".
    case older

    /// Nhóm có "Dọn…".
    public var canClean: Bool { self == .older }
}

/// Một dòng của kệ Nội dung.
public struct ContentShelfEntry: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var title: String
    public var classification: ContentClassification
    /// Mốc xếp tuần: ngày chương trình sắp tới gần nhất có bộ này, không có thì lịch đã qua gần nhất, không có nữa thì ngày sửa.
    public var anchor: Date
    /// `true` khi mốc là ngày của một chương trình.
    public var inPlan: Bool

    public init(id: UUID, title: String, classification: ContentClassification, anchor: Date, inPlan: Bool) {
        self.id = id
        self.title = title
        self.classification = classification
        self.anchor = anchor
        self.inPlan = inPlan
    }
}

/// Một nhóm khác rỗng của kệ Nội dung.
public struct ContentShelfGroup: Sendable, Hashable, Identifiable {
    public var kind: ContentShelfGroupKind
    public var entries: [ContentShelfEntry]
    public var id: ContentShelfGroupKind { kind }

    public init(kind: ContentShelfGroupKind, entries: [ContentShelfEntry]) {
        self.kind = kind
        self.entries = entries
    }
}

/// Xếp kệ Nội dung theo tuần (T1.26 mục 3.2). Hàm thuần, chạy được ngoài luồng chính.
public enum ContentShelf {
    /// Ngày Chúa Nhật sắp tới (đầu ngày, theo `calendar`); hôm nay là Chúa Nhật thì là hôm nay.
    public static func upcomingSunday(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: today)  // 1 là Chúa Nhật
        let days = (8 - weekday) % 7
        return calendar.date(byAdding: .day, value: days, to: today) ?? today
    }

    /// Đầu "Tuần này": thứ Hai trước Chúa Nhật sắp tới.
    public static func weekStart(now: Date, calendar: Calendar) -> Date {
        let sunday = upcomingSunday(now: now, calendar: calendar)
        return calendar.date(byAdding: .day, value: -6, to: sunday) ?? sunday
    }

    /// Nhóm cho mốc `anchor`, không tính Giữ lâu dài.
    public static func groupKind(for anchor: Date, now: Date, calendar: Calendar) -> ContentShelfGroupKind {
        Bounds(now: now, calendar: calendar).kind(for: anchor)
    }

    /// Ranh giới các nhóm, tính một lần cho cả kệ (phép lịch đắt hơn so sánh ngày).
    private struct Bounds {
        var thisWeek: Date
        var lastWeek: Date
        var month: Date

        init(now: Date, calendar: Calendar) {
            let start = ContentShelf.weekStart(now: now, calendar: calendar)
            thisWeek = start
            lastWeek = calendar.date(byAdding: .day, value: -7, to: start) ?? start
            month = calendar.date(byAdding: .day, value: -28, to: start) ?? start
        }

        func kind(for anchor: Date) -> ContentShelfGroupKind {
            if anchor >= thisWeek { return .thisWeek }
            if anchor >= lastWeek { return .lastWeek }
            return anchor >= month ? .thisMonth : .older
        }
    }

    /// Đọc `yyyy-MM-dd` thành đầu ngày theo `calendar`. Sai dạng thì `nil`.
    public static func planDate(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
            (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components),
            calendar.component(.day, from: date) == day
        else { return nil }
        return date
    }

    /// Xếp các bộ của kệ Nội dung (bài hát bị bỏ qua) thành nhóm theo thứ tự ``ContentShelfGroupKind``, bỏ nhóm
    /// rỗng. `category` khác `nil` thì chỉ giữ bộ có loại thực dùng đó. Trong nhóm xếp Thông báo, Bài giảng,
    /// Trình bày, Khác rồi theo tên (không dấu).
    public static func groups(
        items: [ContentShelfItem], plans: [ContentShelfPlan], now: Date, calendar: Calendar,
        category: PresentationCategory? = nil
    ) -> [ContentShelfGroup] {
        var planDates: [UUID: Date] = [:]
        let today = calendar.startOfDay(for: now)
        for plan in plans {
            guard let date = planDate(plan.date, calendar: calendar) else { continue }
            for id in plan.presentationIDs {
                if let current = planDates[id], !isPreferred(date, over: current, today: today) { continue }
                planDates[id] = date
            }
        }
        let bounds = Bounds(now: now, calendar: calendar)
        var buckets: [ContentShelfGroupKind: [(key: SortKey, entry: ContentShelfEntry)]] = [:]
        for item in items where item.kind == .generic {
            let folded = VietText.foldLoose(item.title)
            let classification = ContentClassifier.classify(item, folded: folded)
            if let category, classification.category != category { continue }
            let planned = planDates[item.id]
            let entry = ContentShelfEntry(
                id: item.id, title: item.title, classification: classification, anchor: planned ?? item.modifiedAt,
                inPlan: planned != nil)
            let kind: ContentShelfGroupKind =
                classification.pinned ? .pinned : bounds.kind(for: entry.anchor)
            let key = SortKey(rank: rank(classification.category), title: folded)
            buckets[kind, default: []].append((key, entry))
        }
        return ContentShelfGroupKind.allCases.compactMap { kind in
            guard let bucket = buckets[kind], !bucket.isEmpty else { return nil }
            let sorted = bucket.sorted { lhs, rhs in
                if lhs.key != rhs.key { return lhs.key < rhs.key }
                return lhs.entry.id.uuidString < rhs.entry.id.uuidString
            }
            return ContentShelfGroup(kind: kind, entries: sorted.map(\.entry))
        }
    }

    /// Như trên, nhận thẳng bộ trình chiếu và chương trình.
    public static func groups(
        presentations: [Presentation], plans: [ServicePlan], now: Date, calendar: Calendar,
        category: PresentationCategory? = nil
    ) -> [ContentShelfGroup] {
        groups(
            items: presentations.map(ContentShelfItem.init), plans: plans.map(ContentShelfPlan.init), now: now,
            calendar: calendar, category: category)
    }

    /// Mã các bộ được "Dọn…": nhóm Cũ hơn 4 tuần. Không tự xoá; giao diện cho chọn rồi đưa vào thùng rác.
    public static func cleanupCandidates(_ groups: [ContentShelfGroup]) -> [UUID] {
        groups.filter(\.kind.canClean).flatMap { $0.entries.map(\.id) }
    }

    private struct SortKey: Comparable {
        var rank: Int
        var title: String

        static func < (lhs: SortKey, rhs: SortKey) -> Bool {
            lhs.rank != rhs.rank ? lhs.rank < rhs.rank : lhs.title < rhs.title
        }
    }

    private static func rank(_ category: PresentationCategory?) -> Int {
        switch category {
        case .announcement: 0
        case .sermon: 1
        case .talk: 2
        case nil: 3
        }
    }

    /// Mốc của bộ nằm trong nhiều chương trình. Lịch sắp tới (từ hôm nay) luôn thắng lịch đã qua, dù lịch đã qua gần
    /// hơn: bộ còn lịch nhóm thì nằm ở "Tuần này", không bao giờ rơi vào nhóm Cũ hơn 4 tuần và bị gợi ý "Dọn…" (dò lỗi
    /// 25/12, R16; Phuoc chọn A 27/12, đổi lại kệ "Tuần này" dài hơn). Giữa các lịch sắp tới lấy ngày gần nhất; chỉ có
    /// lịch đã qua thì lấy ngày gần nhất (sau cùng).
    private static func isPreferred(_ date: Date, over other: Date, today: Date) -> Bool {
        let upcoming = date >= today
        let otherUpcoming = other >= today
        if upcoming != otherUpcoming { return upcoming }
        return upcoming ? date < other : date > other
    }
}
