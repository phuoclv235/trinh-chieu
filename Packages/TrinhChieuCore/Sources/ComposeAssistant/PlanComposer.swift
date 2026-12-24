import CoreModel
import Foundation
import Importers
import LiveCaption
import Scripture
import VietText

/// Dựng chương trình buổi nhóm từ văn bản dán vào (TA.2 mục 4.5). Thuần, tất định, không ném lỗi, không đọc đĩa,
/// không gọi mạng. Mục không khớp được đánh dấu, không bỏ, không đoán bừa.
public enum PlanComposer {
    /// `bounds` nil (chưa nhập bản dịch): địa chỉ vẫn được nhận nhưng ở mức `uncertain`.
    public static func compose(
        _ text: String, catalog: SongCatalog, bounds: ScriptureBounds?, options: PlanComposeOptions,
        parser: ReferenceParser = .init()
    ) -> PlanDraft {
        var builder = PlanDraftBuilder(catalog: catalog, bounds: bounds, options: options, parser: parser)
        return builder.run(text)
    }

    /// Tên mục quen (đã gộp dấu): dòng có tên này thành tiêu đề phần. Giá trị khởi đầu, chỉnh theo văn bản thật.
    static let knownItems: [[Character]] = [
        "chao mung", "chao tham", "cau nguyen khai le", "cau nguyen", "ca ngoi", "tho phuong", "ton vinh",
        "doc kinh thanh", "kinh thanh doi dap", "bai tin dieu", "dang hien", "hat dac biet", "dac ca", "lam chung",
        "giang luan", "giang day", "su diep", "chia se loi chua", "dap ung", "tiec thanh", "thong bao", "chuc phuoc",
        "ta on", "ket thuc",
    ].map { Array($0) }
}

/// Các bước của `PlanComposer.compose`.
struct PlanDraftBuilder {
    let catalog: SongCatalog
    let bounds: ScriptureBounds?
    let options: PlanComposeOptions
    let reader: PlanLineReader
    var issues: [ComposeIssue] = []

    /// Tên mục dài hơn mức này mà không quen, không có giờ: ghi chú thay vì tiêu đề.
    static let maxHeaderCharacters = 60
    /// Thời lượng suy từ giờ quá mức này (phút) thì bỏ.
    static let maxInferredMinutes = 360

    init(catalog: SongCatalog, bounds: ScriptureBounds?, options: PlanComposeOptions, parser: ReferenceParser) {
        self.catalog = catalog
        self.bounds = bounds
        self.options = options
        self.reader = PlanLineReader(parser: parser)
    }

    struct ReadLine {
        var source: CleanedText.Line
        var reading: PlanLineReader.Reading
    }

    mutating func run(_ text: String) -> PlanDraft {
        let cleaned = PastedText.clean(text)
        issues = cleaned.issues
        var draft = PlanDraft(translation: options.translation)
        var header = PlanLineReader.Header()
        var seenItem = false
        var lines: [ReadLine] = []
        for line in cleaned.lines where !line.text.isEmpty {
            let body = PlanLineReader.strippingBullet(line.text)
            guard !body.isEmpty else { continue }
            if !seenItem, case .none = PlanLineReader.readTime(FoldedLine(body), at: 0),
                let found = PlanLineReader.readHeader(body)
            {
                if let invalid = found.invalidDate {
                    let message = UIText.s("Ngày “%@” không có thật; Hệ thống bỏ qua ngày này.", "\(invalid)")
                    issues.append(.warning(.timeUnreadable, line: line.sourceLine, message))
                }
                if header.title == nil { header.title = found.title }
                if header.day == nil, let day = found.day {
                    header.day = day
                    header.month = found.month
                    header.year = found.year
                }
                continue
            }
            let reading = reader.read(body)
            if let invalid = reading.invalidTime {
                let message = UIText.s("Giờ “%@” không có thật; Hệ thống coi như chữ thường.", "\(invalid)")
                issues.append(.info(.timeUnreadable, line: line.sourceLine, message))
            }
            lines.append(ReadLine(source: line, reading: reading))
            seenItem = true
        }
        draft.title = header.title
        draft.date = resolveDate(header, line: nil)
        var rows: [PlanDraft.Row] = []
        for (index, line) in lines.enumerated() {
            let duration = plannedDuration(lines, at: index)
            rows += makeRows(line, duration: duration)
        }
        draft.rows = rows
        draft.plannedStart = lines.lazy.compactMap { $0.reading.time }.first.map(Self.clock)
        draft.issues = ComposeIssue.sorted(issues)
        return draft
    }

    // MARK: - Ngày, giờ

    /// Thiếu năm thì lấy năm của `options.today`; ngày đã qua hơn 30 ngày thì lấy năm sau.
    func resolveDate(_ header: PlanLineReader.Header, line: Int?) -> String? {
        guard let day = header.day, let month = header.month else { return nil }
        var year = header.year
        if year == nil, let today = Self.parseDay(options.today) {
            var candidate = today.year
            if Self.dayNumber(year: candidate, month: month, day: day) < Self.dayNumber(
                year: today.year, month: today.month, day: today.day) - 30
            {
                candidate += 1
            }
            year = candidate
        }
        guard let year, PlanLineReader.isValidDate(day: day, month: month, year: year) else { return nil }
        return Self.pad(year, 4) + "-" + Self.pad(month, 2) + "-" + Self.pad(day, 2)
    }

    static func parseDay(_ text: String) -> (year: Int, month: Int, day: Int)? {
        let parts = text.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
            PlanLineReader.isValidDate(day: day, month: month, year: year)
        else { return nil }
        return (year, month, day)
    }

    /// Số ngày kể từ một mốc cố định (lịch Gregory), để so hai ngày.
    static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        let shifted = month <= 2 ? year - 1 : year
        let era = (shifted >= 0 ? shifted : shifted - 399) / 400
        let yearOfEra = shifted - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra
    }

    static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }

    static func clock(_ minutes: Int) -> String {
        pad(minutes / 60, 2) + ":" + pad(minutes % 60, 2)
    }

    /// Thời lượng ghi rõ, rồi dải giờ, rồi giờ của dòng có giờ kế tiếp trừ giờ dòng này. Âm, bằng 0 hoặc quá 6 giờ
    /// thì để `nil`.
    func plannedDuration(_ lines: [ReadLine], at index: Int) -> Double? {
        let reading = lines[index].reading
        if let minutes = reading.explicitMinutes { return Double(minutes * 60) }
        guard let start = reading.time else { return nil }
        let end = reading.endTime ?? lines[(index + 1)...].lazy.compactMap { $0.reading.time }.first
        guard let end, end > start, end - start <= Self.maxInferredMinutes else { return nil }
        return Double((end - start) * 60)
    }

    // MARK: - Dòng nháp

    mutating func makeRows(_ line: ReadLine, duration: Double?) -> [PlanDraft.Row] {
        let reading = line.reading
        let sourceLine = line.source.sourceLine
        var contents: [(PlanDraft.Content, PlanDraft.Status)] = []
        let name = reading.name
        let hasOther = !reading.songs.isEmpty || !reading.scriptures.isEmpty || reading.topic != nil
        if !name.isEmpty {
            let folded = FoldedLine(name)
            let known = PlanComposer.knownItems.contains { folded.matches($0, at: 0) }
            if known || reading.time != nil || name.count <= Self.maxHeaderCharacters {
                contents.append((.header(title: name), .plain))
            } else {
                contents.append((.note(text: name), .plain))
                if !hasOther {
                    let message = UIText.t("Hệ thống chưa hiểu dòng này; dòng được giữ thành ghi chú để bạn xem lại.")
                    issues.append(.info(.unknownLine, line: sourceLine, message))
                }
            }
        }
        if reading.person != nil,
            contents.first.map({ if case .header = $0.0 { return false } else { return true } }) ?? true
        {
            contents.insert((.header(title: ""), .plain), at: 0)
        }
        if let topic = reading.topic {
            contents.append((.note(text: UIText.s("Đề tài: %@", "\(topic)")), .plain))
        }
        for song in reading.songs {
            contents.append(resolve(song, line: sourceLine))
        }
        for scripture in reading.scriptures {
            contents.append(resolve(scripture, line: sourceLine))
        }
        if reading.scriptureKeywordOnly {
            let message =
                UIText.t(
                    "Hệ thống chưa đọc được địa chỉ câu Kinh Thánh trong dòng này; bạn thêm địa chỉ như “Giăng 3:16”.")
            issues.append(.warning(.scriptureUnmatched, line: sourceLine, message))
        }
        return contents.enumerated().map { offset, item in
            PlanDraft.Row(
                id: UUID(hashing: "ta2-plan:\(sourceLine):\(offset)"), sourceLine: sourceLine,
                sourceText: line.source.text, time: offset == 0 ? reading.time.map(Self.clock) : nil,
                plannedDuration: offset == 0 ? duration : nil, person: offset == 0 ? reading.person : nil,
                content: item.0, status: item.1)
        }
    }

    // MARK: - Nối bài hát

    mutating func resolve(_ song: PlanLineReader.SongRef, line: Int) -> (PlanDraft.Content, PlanDraft.Status) {
        let limit = max(1, options.maxCandidates)
        func content(_ match: SongCatalog.Entry?, _ candidates: [SongCatalog.Match]) -> PlanDraft.Content {
            .song(query: song.query, number: song.number, match: match, candidates: Array(candidates.prefix(limit)))
        }
        if let number = song.number {
            let numbered = catalog.matches(number: number, hymnal: options.defaultHymnal)
            if numbered.isEmpty {
                let byTitle = song.title.map { catalog.matches(title: $0, limit: limit) } ?? []
                if byTitle.isEmpty {
                    report(
                        .songUnmatched, line: line,
                        UIText.s("Hệ thống không tìm thấy bài “%@” trong thư viện.", "\(song.query)"))
                    return (content(nil, []), .unmatched)
                }
                report(
                    .songUncertain, line: line,
                    UIText.s("Thư viện không có bài số %@; bạn chọn bài đúng theo tên.", "\(number)"))
                return (content(nil, byTitle), .uncertain)
            }
            if let title = song.title {
                let scored = numbered.map { ($0, catalog.titleScore(title, entry: $0.entry)) }
                let strong = scored.filter { $0.1 >= SongCatalog.prefixScore }
                if strong.count == 1, let pick = strong.first {
                    let match = SongCatalog.Match(entry: pick.0.entry, score: pick.1, reason: .numberAndTitle)
                    return (content(match.entry, [match]), .matched)
                }
                if !scored.contains(where: { $0.1 >= SongCatalog.minimumWordScore }) {
                    let message = UIText.s(
                        "Số và tên của “%@” không khớp cùng một bài; bạn chọn bài đúng.", "\(song.query)")
                    report(.songUncertain, line: line, message)
                    let candidates = numbered + catalog.matches(title: title, limit: limit)
                    return (content(nil, Self.unique(candidates)), .uncertain)
                }
            }
            if numbered.count == 1, let only = numbered.first {
                return (content(only.entry, numbered), .matched)
            }
            if let hymnal = options.defaultHymnal.map(VietText.fold), !hymnal.isEmpty {
                let inHymnal = numbered.filter { $0.entry.hymnal.map(VietText.fold) == hymnal }
                if inHymnal.count == 1, let pick = inHymnal.first {
                    return (content(pick.entry, numbered), .matched)
                }
            }
            let message = UIText.s(
                "Có %@ bài số %@ (ở nhiều tập thánh ca); bạn chọn bài đúng.", "\(numbered.count)", "\(number)")
            report(.songUncertain, line: line, message)
            return (content(nil, numbered), .uncertain)
        }
        let title = song.title ?? song.query
        let matches = catalog.matches(title: title, limit: limit)
        let exact = matches.filter { $0.score >= 1 }
        if exact.count == 1, let pick = exact.first {
            return (content(pick.entry, matches), .matched)
        }
        if matches.isEmpty {
            report(.songUnmatched, line: line, UIText.s("Hệ thống không tìm thấy bài “%@” trong thư viện.", "\(title)"))
            return (content(nil, []), .unmatched)
        }
        report(
            .songUncertain, line: line,
            UIText.s("Bài “%@” chưa chắc; bạn chọn bài đúng trong %@ bài gần giống.", "\(title)", "\(matches.count)"))
        return (content(nil, matches), .uncertain)
    }

    static func unique(_ matches: [SongCatalog.Match]) -> [SongCatalog.Match] {
        var seen = Set<UUID>()
        return matches.filter { seen.insert($0.entry.id).inserted }
    }

    // MARK: - Kiểm địa chỉ câu

    mutating func resolve(_ scripture: PlanLineReader.ScriptureRef, line: Int) -> (PlanDraft.Content, PlanDraft.Status)
    {
        switch scripture.result {
        case .reference(let reference):
            guard let bounds, !reference.ranges.contains(where: { bounds.chapterCount($0.book) == 0 }) else {
                return (.scripture(text: scripture.text, reference: reference), .uncertain)
            }
            if let checked = bounds.validated(reference) {
                return (.scripture(text: scripture.text, reference: checked), .matched)
            }
            report(
                .scriptureUnmatched, line: line,
                UIText.s("Địa chỉ “%@” không có trong bản dịch; bạn xem lại.", "\(scripture.text)"))
            return (.scripture(text: scripture.text, reference: nil), .unmatched)
        case .ambiguous(let books):
            let names = books.prefix(5).map(\.nameVi).joined(separator: ", ")
            report(
                .scriptureAmbiguous, line: line,
                UIText.s("“%@” có thể là nhiều sách: %@. Bạn chọn sách.", "\(scripture.text)", "\(names)"))
            return (.scripture(text: scripture.text, reference: nil), .uncertain)
        case .unreadable:
            report(
                .scriptureUnmatched, line: line,
                UIText.s("Hệ thống chưa đọc được địa chỉ “%@”; bạn xem lại.", "\(scripture.text)"))
            return (.scripture(text: scripture.text, reference: nil), .unmatched)
        }
    }

    mutating func report(_ code: ComposeIssue.Code, line: Int, _ message: String) {
        issues.append(.warning(code, line: line, message))
    }
}
