import AgentLink
import ComposeAssistant
import CoreModel
import Foundation
import Importers
import LibraryIndex
import LibraryStore
import Scripture

/// Phần công cụ của Kết nối Claude chạy trên thư viện (TY.1 PR 2): đọc, soạn chương trình, tạo bài hát, đọc Kinh Thánh.
///
/// Không đụng trình chiếu: xem trước, lên màn, sang trang và tình trạng do ứng dụng làm (``handles(_:)`` trả `false`).
/// Chỉ thêm, dời, gỡ mục và tạo mới; không xoá hay sửa bài đã có. Mỗi thay đổi đi qua `LibraryStore.save`, nên ghi
/// nguyên tử, có chỉ mục, và ứng dụng thấy ngay. Mọi lỗi trả kết quả `ignored`/`failed`, không ném.
@MainActor
public final class AgentLibraryTools {
    /// Bài mới hay chương trình mới vừa tạo, để ứng dụng ghi hoàn tác (PR 3).
    public enum Change: Sendable, Hashable {
        case planCreated(UUID)
        case planChanged(before: ServicePlan)
        case songCreated(UUID)
    }

    private let library: LibraryStore
    private let bible: BibleStore?
    private let defaultTranslation: @MainActor () -> String
    private let now: @Sendable () -> Date
    /// Ứng dụng nghe để ghi hoàn tác.
    public var onChange: (Change) -> Void = { _ in }
    /// Lưu chương trình đã có. Mặc định `LibraryStore.save`; ứng dụng đưa chương trình đang mở qua trình sửa của nó
    /// để có `⌘Z` và cột Chương trình thấy ngay.
    public lazy var savePlan: (ServicePlan) -> Void = { [library] in library.save($0) }

    public init(
        library: LibraryStore, bible: BibleStore?, defaultTranslation: @escaping @MainActor () -> String,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.library = library
        self.bible = bible
        self.defaultTranslation = defaultTranslation
        self.now = now
    }

    /// Lời gọi do lớp này làm.
    public nonisolated static func handles(_ call: AgentCall) -> Bool {
        switch call {
        case .getStatus, .preview, .goLive, .nextSlide, .previousSlide: false
        default: true
        }
    }

    public func run(_ call: AgentCall) async -> AgentToolOutcome {
        switch call {
        case .searchLibrary(let query, let kinds, let limit):
            return await search(query, kinds: kinds, limit: limit)
        case .getSong(let id):
            return song(id)
        case .getScripture(let reference, let translation):
            return await scripture(reference, translation: translation)
        case .listPlans(let from, let to):
            return listPlans(from: from, to: to)
        case .getPlan(let id):
            return plan(id)
        case .createPlan(let title, let date, let start):
            return createPlan(title: title, date: date, start: start)
        case .addPlanItems(let planID, let items, let position):
            return await addItems(planID: planID, items: items, position: position)
        case .movePlanItem(let planID, let itemID, let position):
            return moveItem(planID: planID, itemID: itemID, position: position)
        case .removePlanItem(let planID, let itemID):
            return removeItem(planID: planID, itemID: itemID)
        case .createSong(let title, let lyrics, let author):
            return createSong(title: title, lyrics: lyrics, author: author)
        case .getStatus, .preview, .goLive, .nextSlide, .previousSlide:
            return .ignored("unavailable", "Việc này do màn trình chiếu làm, không phải thư viện.")
        }
    }

    // MARK: - Đọc

    static func indexKinds(_ kinds: [String]) -> Set<IndexKind> {
        var result: Set<IndexKind> = []
        for kind in kinds {
            switch kind {
            case "song": result.insert(.presentation)
            case "media": result.insert(.media)
            case "theme": result.insert(.theme)
            case "plan": result.insert(.plan)
            default: break
            }
        }
        return result
    }

    private func search(_ query: String, kinds: [String], limit: Int) async -> AgentToolOutcome {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .ignored("bad-arguments", "Câu tìm đang trống.") }
        let hits = await library.search(trimmed, kinds: Self.indexKinds(kinds))
        let rows: [AgentJSON] = hits.prefix(max(1, min(limit, 50))).map { hit in
            var row: [String: AgentJSON] = [
                "id": .string(hit.id), "kind": .string(Self.kindName(hit.kind)), "title": .string(hit.title),
            ]
            if let subtitle = hit.subtitle, !subtitle.isEmpty { row["subtitle"] = .string(subtitle) }
            return .object(row)
        }
        let text =
            rows.isEmpty
            ? "Không tìm thấy gì cho \"\(trimmed)\"."
            : "Tìm thấy \(rows.count) kết quả cho \"\(trimmed)\"."
        return .done(text, ["results": .array(rows)])
    }

    static func kindName(_ kind: IndexKind) -> String {
        switch kind {
        case .presentation: "song"
        case .media: "media"
        case .theme: "theme"
        case .plan: "plan"
        case .verse: "scripture"
        }
    }

    private func song(_ id: UUID) -> AgentToolOutcome {
        guard let presentation = library.presentations[id] else {
            return .ignored("not-found", "Không có bài này trong thư viện.")
        }
        let sections: [AgentJSON] = presentation.groups.map { group in
            let text = group.slides.map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n\n")
            return ["label": .string(LyricsText.labelName(group.label)), "text": .string(text)]
        }
        var object: [String: AgentJSON] = [
            "id": .string(id.uuidString), "title": .string(presentation.title),
            "kind": .string(presentation.kind.rawValue), "sections": .array(sections),
        ]
        if let number = presentation.song?.number, !number.isEmpty { object["number"] = .string(number) }
        if let authors = presentation.song?.authors, !authors.isEmpty {
            object["authors"] = .array(authors.map { .string($0) })
        }
        return .done("Bài \"\(presentation.title)\" có \(sections.count) đoạn.", .object(object))
    }

    private func scripture(_ reference: String, translation: String?) async -> AgentToolOutcome {
        guard let bible else { return .ignored("unavailable", "Chưa có Kinh Thánh trong thư viện.") }
        guard case .reference(let parsed) = ReferenceParser().parse(reference) else {
            return .ignored("bad-arguments", "Không hiểu địa chỉ \"\(reference)\". Ví dụ: \"Giăng 3:16-18\".")
        }
        let code = translation ?? defaultTranslation()
        let verses: [Verse]
        let name: String
        do {
            let opened = try await bible.open(code)
            verses = try opened.verses(parsed)
            name = opened.info.abbreviation ?? opened.info.name
        } catch {
            return .ignored("not-found", "Không đọc được \(parsed.canonical) ở bản \(code).")
        }
        let capped = verses.prefix(AgentLibraryLimits.maxVerses)
        let rows: [AgentJSON] = capped.map {
            ["chapter": .integer(Int64($0.chapter)), "verse": .integer(Int64($0.verse)), "text": .string($0.text)]
        }
        var text = "\(parsed.canonical) (\(name)), \(capped.count) câu."
        if verses.count > capped.count { text += " Chỉ gửi \(capped.count) câu đầu." }
        return .done(
            text,
            [
                "reference": .string(parsed.canonical), "translation": .string(code), "verses": .array(rows),
            ])
    }

    private func listPlans(from: String?, to: String?) -> AgentToolOutcome {
        let plans = library.plans.values
            .filter { plan in (from.map { plan.date >= $0 } ?? true) && (to.map { plan.date <= $0 } ?? true) }
            .sorted { ($0.date, $0.title) > ($1.date, $1.title) }
            .prefix(AgentLibraryLimits.maxPlans)
        let rows: [AgentJSON] = plans.map {
            [
                "id": .string($0.id.uuidString), "title": .string($0.title), "date": .string($0.date),
                "items": .integer(Int64($0.items.count)),
            ]
        }
        return .done("Có \(rows.count) chương trình.", ["plans": .array(rows)])
    }

    private func plan(_ id: UUID) -> AgentToolOutcome {
        guard let plan = library.plans[id] else { return .ignored("not-found", "Không có chương trình này.") }
        return .done("Chương trình \"\(plan.title)\" có \(plan.items.count) mục.", describe(plan))
    }

    func describe(_ plan: ServicePlan) -> AgentJSON {
        var object: [String: AgentJSON] = [
            "id": .string(plan.id.uuidString), "title": .string(plan.title), "date": .string(plan.date),
            "items": .array(plan.items.enumerated().map { describe($1, position: $0) }),
        ]
        if let start = plan.plannedStart { object["start"] = .string(start) }
        return .object(object)
    }

    private func describe(_ item: ServicePlanItem, position: Int) -> AgentJSON {
        var row: [String: AgentJSON] = ["id": .string(item.id.uuidString), "position": .integer(Int64(position))]
        switch item {
        case .header(let header):
            row["kind"] = "header"
            row["title"] = .string(header.title)
        case .presentation(let entry):
            row["kind"] = "song"
            row["songID"] = .string(entry.presentationID.uuidString)
            row["title"] = .string(library.presentations[entry.presentationID]?.title ?? "Bài không còn trong thư viện")
        case .scripture(let entry):
            row["kind"] = "scripture"
            row["title"] = .string(entry.reference)
            row["translation"] = .string(entry.translation)
        case .media(let entry):
            row["kind"] = "media"
            row["mediaID"] = .string(entry.mediaID.rawValue)
            row["title"] = .string(
                entry.displayTitle(fallback: library.media[entry.mediaID]?.originalName ?? entry.mediaID.rawValue))
        case .note(let note):
            row["kind"] = "note"
            row["title"] = .string(note.text)
        }
        if let seconds = item.plannedDuration { row["minutes"] = .integer(Int64((seconds / 60).rounded())) }
        return .object(row)
    }

    // MARK: - Soạn

    private func createPlan(title: String, date: String, start: String?) -> AgentToolOutcome {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .ignored("bad-arguments", "Tên chương trình đang trống.") }
        let plan = ServicePlan(title: String(name.prefix(120)), date: date, plannedStart: start)
        library.save(plan)
        onChange(.planCreated(plan.id))
        return .done("Đã tạo chương trình \"\(plan.title)\" ngày \(date).", describe(plan))
    }

    private func addItems(planID: UUID, items: [AgentPlanItemRequest], position: Int?) async -> AgentToolOutcome {
        guard var plan = library.plans[planID] else { return .ignored("not-found", "Không có chương trình này.") }
        guard plan.items.count + items.count <= AgentLibraryLimits.maxPlanItems else {
            return .ignored("bad-arguments", "Chương trình sẽ quá \(AgentLibraryLimits.maxPlanItems) mục.")
        }
        var made: [ServicePlanItem] = []
        for (index, request) in items.enumerated() {
            switch await makeItem(request) {
            case .success(let item): made.append(item)
            case .failure(let problem):
                return .ignored("not-found", "Mục \(index + 1): \(problem.text) Chưa thêm mục nào.")
            }
        }
        let before = plan
        let at = min(max(0, position ?? plan.items.count), plan.items.count)
        plan.items.insert(contentsOf: made, at: at)
        savePlan(plan)
        onChange(.planChanged(before: before))
        let added = made.map { AgentPlanItemRef(planID: planID, itemID: $0.id) }
        return .done("Đã thêm \(made.count) mục vào \"\(plan.title)\".", describe(plan), added: added)
    }

    struct Problem: Error {
        var text: String
    }

    private func makeItem(_ request: AgentPlanItemRequest) async -> Result<ServicePlanItem, Problem> {
        func seconds(_ minutes: Int?) -> Double? { minutes.map { Double(max(0, min($0, 600))) * 60 } }
        switch request {
        case .song(let id, let minutes):
            guard library.presentations[id] != nil else { return .failure(Problem(text: "không có bài này.")) }
            return .success(.presentation(PlanPresentationItem(presentationID: id, plannedDuration: seconds(minutes))))
        case .scripture(let reference, let translation, let minutes):
            guard case .reference(let parsed) = ReferenceParser().parse(reference) else {
                return .failure(Problem(text: "không hiểu địa chỉ \"\(reference)\"."))
            }
            let code = translation ?? defaultTranslation()
            if let bible, (try? await bible.open(code)) == nil {
                return .failure(Problem(text: "không có bản dịch \(code)."))
            }
            return .success(
                .scripture(
                    PlanScriptureItem(
                        reference: parsed.canonical, translation: code, plannedDuration: seconds(minutes))))
        case .media(let id, let minutes):
            let mediaID = MediaID(id)
            guard library.media[mediaID] != nil else { return .failure(Problem(text: "không có media này.")) }
            return .success(.media(PlanMediaItem(mediaID: mediaID, plannedDuration: seconds(minutes))))
        case .header(let title, let minutes):
            return .success(.header(PlanHeaderItem(title: title, plannedDuration: seconds(minutes))))
        case .note(let text):
            return .success(.note(PlanNoteItem(text: String(text.prefix(2_000)))))
        }
    }

    private func moveItem(planID: UUID, itemID: UUID, position: Int) -> AgentToolOutcome {
        guard var plan = library.plans[planID], let from = plan.items.firstIndex(where: { $0.id == itemID }) else {
            return .ignored("not-found", "Không có mục này trong chương trình.")
        }
        let before = plan
        let item = plan.items.remove(at: from)
        plan.items.insert(item, at: min(max(0, position), plan.items.count))
        guard plan != before else { return .done("Mục đã ở vị trí đó.", describe(plan)) }
        savePlan(plan)
        onChange(.planChanged(before: before))
        return .done("Đã dời mục trong \"\(plan.title)\".", describe(plan))
    }

    /// Phiên đã kiểm mục do chính phiên thêm (`AgentSession`); ở đây chỉ gỡ.
    private func removeItem(planID: UUID, itemID: UUID) -> AgentToolOutcome {
        guard var plan = library.plans[planID], let index = plan.items.firstIndex(where: { $0.id == itemID }) else {
            return .ignored("not-found", "Không có mục này trong chương trình.")
        }
        let before = plan
        plan.items.remove(at: index)
        savePlan(plan)
        onChange(.planChanged(before: before))
        return .done("Đã gỡ mục khỏi \"\(plan.title)\".", describe(plan))
    }

    private func createSong(title: String, lyrics: String, author: String?) -> AgentToolOutcome {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .ignored("bad-arguments", "Bài mới cần tên và lời.")
        }
        let draft = LyricsComposer.compose(lyrics)
        var presentation = ComposeApply.makePresentation(
            draft, title: String(name.prefix(120)), useSuggestedOrder: false, fallbackTitle: name, now: now())
        presentation.kind = .song
        if let author = author?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
            var info = presentation.song ?? SongInfo()
            if info.authors.isEmpty { info.authors = [String(author.prefix(120))] }
            presentation.song = info
        }
        library.save(presentation)
        onChange(.songCreated(presentation.id))
        let pages = presentation.groups.reduce(0) { $0 + $1.slides.count }
        return .done(
            "Đã tạo bài \"\(presentation.title)\", \(pages) trang. Bạn soát lời trước khi chiếu.",
            [
                "id": .string(presentation.id.uuidString), "title": .string(presentation.title),
                "pages": .integer(Int64(pages)),
            ])
    }
}

/// Trần của phần thư viện (TY.1 mục 4): kết quả vừa sức đọc của Claude, chương trình không phình vô hạn.
public enum AgentLibraryLimits {
    public static let maxVerses = 200
    public static let maxPlans = 100
    public static let maxPlanItems = 200
}
