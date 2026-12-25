import Foundation
import Scripture
import VietText

/// Đọc một dòng của chương trình dán vào (TA.2 mục 4.5, các bước 1 đến 9). Chỉ tách chữ; nối với thư viện và kiểm
/// địa chỉ câu ở `PlanComposer`. Danh sách từ khoá là bảng dữ liệu, thêm không phải sửa thuật toán.
struct PlanLineReader {
    let parser: ReferenceParser

    /// Bài hát nhắc tới trong dòng.
    struct SongRef: Equatable {
        var query: String
        var number: String?
        var title: String?
    }

    enum ScriptureResult: Equatable {
        case reference(ScriptureReference)
        case ambiguous([Book])
        case unreadable
    }

    struct ScriptureRef: Equatable {
        var text: String
        var result: ScriptureResult
    }

    /// Kết quả đọc một dòng.
    struct Reading {
        /// Phút trong ngày.
        var time: Int?
        var endTime: Int?
        var explicitMinutes: Int?
        var invalidTime: String?
        var person: String?
        var topic: String?
        var songs: [SongRef] = []
        var scriptures: [ScriptureRef] = []
        /// Có từ khoá Kinh Thánh mà không có địa chỉ nào.
        var scriptureKeywordOnly = false
        var name = ""
    }

    /// Dòng đầu bài: tiêu đề, ngày.
    struct Header {
        var title: String?
        var day: Int?
        var month: Int?
        var year: Int?
        var invalidDate: String?
    }

    // MARK: - Bảng từ khoá (đã gộp dấu)

    private static let songKeywordList: [(String, Bool)] = [
        ("ton vinh ca", true), ("tctlvn", true), ("thanh ca", true), ("bai hat", true), ("tc", false),
        ("bai", false), ("hat", false),
    ]
    /// Từ khoá bài hát, dài trước. Từ khoá mạnh được theo sau trực tiếp bởi tên viết hoa.
    static let songKeywords: [(word: [Character], strong: Bool)] = songKeywordList.map { (Array($0.0), $0.1) }

    /// Tên mục có hát: chữ trong ngoặc kép của dòng này là tên bài hát.
    static let musicWords: [[Character]] = [
        "ca ngoi", "ton vinh", "tho phuong", "hat", "dac ca", "bai hat", "thanh ca", "tc", "tctlvn", "ca doan",
    ].map { Array($0) }

    static let sermonWords: [[Character]] = ["giang luan", "giang day", "su diep", "bai giang", "chia se loi chua"].map
    {
        Array($0)
    }

    static let scriptureWords: [[Character]] = ["kinh thanh", "kt", "cau goc"].map { Array($0) }

    static let topicWords: [[Character]] = ["de tai", "chu de"].map { Array($0) }

    enum TitleMatch {
        /// So trên chữ gộp dấu.
        case folded
        /// So trên chữ viết thường giữ dấu ("Cô" khác "Có").
        case exact
        /// So trên chữ gộp dấu, chữ gốc phải viết hoa ("MS", "TĐ").
        case uppercase
    }

    /// Từ chỉ người hay ban đứng đầu phần người phụ trách.
    private static let personTitleList: [(String, TitleMatch)] = [
        ("muc su", .folded), ("truyen dao", .folded), ("chap su", .folded), ("ca doan", .folded),
        ("thầy", .exact), ("cô", .exact), ("ông", .exact), ("bà", .exact), ("anh", .exact), ("chị", .exact),
        ("ban", .exact), ("nhóm", .exact), ("msnc", .uppercase), ("msqn", .uppercase), ("ms", .uppercase),
        ("td", .uppercase), ("cs", .uppercase),
    ]
    static let personTitles: [(word: [Character], match: TitleMatch)] = personTitleList.map { (Array($0.0), $0.1) }

    /// Từ dẫn tên người: "phụ trách: Chấp sự An".
    static let personLeads: [[Character]] = ["phu trach", "huong dan", "nguoi doc", "dien gia", "nguoi giang"].map {
        Array($0)
    }

    static let dayWords: [[Character]] = [
        "chua nhat", "thu hai", "thu ba", "thu tu", "thu nam", "thu sau", "thu bay", "thu 2", "thu 3", "thu 4",
        "thu 5", "thu 6", "thu 7", "ngay",
    ].map { Array($0) }

    static let programWord = Array("chuong trinh")

    static let quoteClosers: [Character: Set<Character>] = [
        "\"": ["\"", "\u{201D}"], "\u{201C}": ["\u{201D}", "\""], "\u{201E}": ["\u{201C}", "\u{201D}"],
        "\u{2018}": ["\u{2019}"], "\u{00AB}": ["\u{00BB}"], "\u{201D}": ["\u{201D}"],
    ]

    static let rangeDashes: Set<Character> = ["-", "\u{2013}", "\u{2014}", "~"]
    static let tailPunctuation: Set<Character> = [":", ".", ",", ";", "-", "\u{2013}", "\u{2014}"]

    // MARK: - Bước 1: gạch đầu dòng

    static let bullets: Set<Character> = [
        "-", "*", "\u{2022}", "+", "\u{2013}", "\u{2014}", "\u{00B7}", "\u{25BA}", "\u{25AA}", "\u{25E6}", ">",
        "\u{2023}", "\u{25CB}", "\u{25CF}",
    ]

    /// Bỏ gạch đầu dòng (`-`, `*`, `•`, `+`) và số thứ tự (`1.`, `1)`, `a.`).
    static func strippingBullet(_ text: String) -> String {
        var rest = Substring(text)
        while let first = rest.first, bullets.contains(first) {
            rest = rest.dropFirst().drop { $0 == " " }
        }
        let characters = Array(rest)
        var digits = 0
        while digits < characters.count, digits < 3, characters[digits].isASCII, characters[digits].isNumber {
            digits += 1
        }
        var marker = digits
        if digits == 0, let first = characters.first, first.isASCII, first.isLetter { marker = 1 }
        if (1...2).contains(marker), marker + 1 < characters.count,
            characters[marker] == "." || characters[marker] == ")",
            characters[marker + 1] == " "
        {
            return String(characters[(marker + 2)...]).trimmingSpaces()
        }
        return String(rest).trimmingSpaces()
    }

    // MARK: - Bước 2: dòng đầu bài

    /// Dòng có "chương trình" (thành tiêu đề, bỏ phần ngày) hoặc có ngày (phần chữ còn lại, nếu có, thành tiêu đề).
    /// `nil` khi không phải dòng đầu bài.
    static func readHeader(_ text: String) -> Header? {
        let line = FoldedLine(text)
        let hasProgram = line.contains(programWord)
        var header = Header()
        var removed: [Range<Int>] = []
        if let date = findDate(line) {
            removed.append(date.range)
            if isValidDate(day: date.day, month: date.month, year: date.year ?? 2000) {
                header.day = date.day
                header.month = date.month
                header.year = date.year
            } else {
                header.invalidDate = line.text(date.range)
            }
        }
        guard hasProgram || !removed.isEmpty else { return nil }
        var rest = line.removing(removed)
        // Dòng chỉ có ngày ("Chúa Nhật, 14/12/2026"): bỏ thứ trong tuần để xem còn chữ nào làm tiêu đề không.
        if !hasProgram {
            for word in dayWords {
                while let index = rest.find(word) {
                    rest = rest.removing([index..<(index + word.count)])
                }
            }
        }
        let remaining = cleanName(rest.text)
        if !remaining.isEmpty { header.title = remaining }
        return header
    }

    struct DateMatch {
        var day: Int
        var month: Int
        var year: Int?
        var range: Range<Int>
    }

    /// "14/12/2026", "14-12-2026", "14.12.2026", "14/12", "ngày 14 tháng 12 năm 2026".
    static func findDate(_ line: FoldedLine) -> DateMatch? {
        if let start = line.find(Array("ngay")) {
            var index = line.skipSpaces(start + 4)
            if let day = readNumber(line, at: index, maxDigits: 2) {
                index = line.skipSpaces(day.end)
                if line.matches(Array("thang"), at: index),
                    let month = readNumber(line, at: line.skipSpaces(index + 5), maxDigits: 2)
                {
                    var end = month.end
                    var year: Int?
                    let next = line.skipSpaces(end)
                    if line.matches(Array("nam"), at: next),
                        let found = readNumber(line, at: line.skipSpaces(next + 3), maxDigits: 4)
                    {
                        year = found.value
                        end = found.end
                    }
                    return DateMatch(day: day.value, month: month.value, year: year, range: start..<end)
                }
            }
        }
        for start in 0..<line.count where line.isDigit(start) && !line.isWord(start - 1) {
            // K2: "100:1-5" là câu Kinh Thánh, không phải ngày.
            if let before = line.foldedCharacter(start - 1), before == ":" || before == "," { continue }
            guard let day = readNumber(line, at: start, maxDigits: 2),
                let separator = line.foldedCharacter(day.end), separator == "/" || separator == "-" || separator == ".",
                let month = readNumber(line, at: day.end + 1, maxDigits: 2)
            else { continue }
            if line.foldedCharacter(month.end) == separator,
                let year = readNumber(line, at: month.end + 1, maxDigits: 4),
                year.end - month.end - 1 == 2 || year.end - month.end - 1 == 4, !line.isWord(year.end)
            {
                let value = year.value < 100 ? 2000 + year.value : year.value
                return DateMatch(day: day.value, month: month.value, year: value, range: start..<year.end)
            }
            // K2: ngày không năm kiểu "25-12" chỉ nhận ngay sau chữ "ngày" hay ở cuối dòng ("Tôn vinh 2-3 bài" không phải
            // ngày); "25/12" nhận như cũ.
            let dashDate =
                Self.followsDayWord(line, at: start)
                || (month.end..<line.count).allSatisfy { !line.isWord($0) }
            if separator == "/" || (separator == "-" && dashDate), !line.isWord(month.end),
                line.foldedCharacter(month.end) != separator
            {
                return DateMatch(day: day.value, month: month.value, year: nil, range: start..<month.end)
            }
        }
        return nil
    }

    /// Ngay trước `index` (bỏ khoảng trắng) là chữ "ngày".
    static func followsDayWord(_ line: FoldedLine, at index: Int) -> Bool {
        var cursor = index - 1
        while let character = line.foldedCharacter(cursor), character == " " { cursor -= 1 }
        let word = Array("ngay")
        let begin = cursor - word.count + 1
        return begin >= 0 && line.matches(word, at: begin)
    }

    /// Số nguyên từ 1 tới `maxDigits` chữ số, không dính chữ số khác.
    static func readNumber(_ line: FoldedLine, at index: Int, maxDigits: Int) -> (value: Int, end: Int)? {
        var end = index
        while line.isDigit(end) { end += 1 }
        let length = end - index
        guard length >= 1, length <= maxDigits, let value = Int(line.text(index..<end)) else { return nil }
        return (value, end)
    }

    static func isValidDate(day: Int, month: Int, year: Int) -> Bool {
        guard (1...12).contains(month), day >= 1, year >= 1, year <= 9999 else { return false }
        return day <= daysIn(month: month, year: year)
    }

    static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return leap ? 29 : 28
        case 4, 6, 9, 11:
            return 30
        default:
            return 31
        }
    }

    // MARK: - Đọc một dòng

    func read(_ text: String) -> Reading {
        var reading = Reading()
        var line = FoldedLine(text)

        // Bước 3: giờ ở đầu dòng.
        switch Self.readTime(line, at: 0) {
        case .valid(let minutes, var end):
            reading.time = minutes
            var next = line.skipSpaces(end)
            var hasRangeSeparator = false
            if let character = line.foldedCharacter(next), Self.rangeDashes.contains(character) {
                next = line.skipSpaces(next + 1)
                hasRangeSeparator = true
            } else if line.matches(Array("den"), at: next) {
                next = line.skipSpaces(next + 3)
                hasRangeSeparator = true
            }
            if hasRangeSeparator, case .valid(let endMinutes, let endIndex) = Self.readTime(line, at: next) {
                reading.endTime = endMinutes
                end = endIndex
            }
            while let character = line.character(end), " -\u{2013}\u{2014}:.,|)/".contains(character) {
                end += 1
            }
            line = line.removing([0..<end])
        case .invalid(let raw):
            reading.invalidTime = raw
        case .none:
            break
        }

        // Bước 4: thời lượng ghi rõ.
        if let duration = Self.findDuration(line) {
            reading.explicitMinutes = duration.minutes
            line = line.removing([duration.range])
        }

        // Đề tài bài giảng ("Đề tài:", "Chủ đề:"): lấy tới cuối dòng, không đọc bài hát hay địa chỉ câu trong đó.
        if let topic = Self.findTopic(line) {
            reading.topic = topic.text
            line = line.removing([topic.range])
        }

        // Bước 5: người phụ trách.
        if let person = Self.findPerson(line) {
            reading.person = person.text
            line = line.removing([person.range])
        }

        // Bước 6: bài hát.
        let songContext = Self.isSongContext(line)
        var songs: [SongRef] = []
        line = Self.extractSongs(line, songContext: songContext, into: &songs)
        reading.songs = songs

        // Đề tài trong ngoặc kép sau "Giảng luận".
        if reading.topic == nil, !songContext, Self.sermonWords.contains(where: { line.contains($0) }),
            let quoted = Self.firstQuote(line)
        {
            reading.topic = quoted.text
            line = line.removing([quoted.range])
        }

        // Bước 7: Kinh Thánh.
        let hasScriptureWord = Self.scriptureWords.contains { line.contains($0) }
        var scriptures: [ScriptureRef] = []
        line = extractScriptures(line, into: &scriptures)
        reading.scriptures = scriptures
        reading.scriptureKeywordOnly = hasScriptureWord && scriptures.isEmpty

        // Bước 8: tên mục.
        reading.name = Self.cleanName(line.text)
        return reading
    }

    // MARK: - Giờ, thời lượng

    enum TimeRead {
        case valid(minutes: Int, end: Int)
        case invalid(String)
        case none
    }

    /// `8:00`, `08h00`, `8h`, `8g`, `8g30`, `8 giờ 30`, `8.30`. Giờ 0 đến 23, phút 0 đến 59.
    static func readTime(_ line: FoldedLine, at start: Int) -> TimeRead {
        guard let hour = readNumber(line, at: start, maxDigits: 2) else { return .none }
        var index = hour.end
        var minute = 0
        let marker = line.foldedCharacter(index)
        let gio = Array("gio")
        if marker == ":" || marker == "." {
            guard let found = readNumber(line, at: index + 1, maxDigits: 2), found.end - index - 1 == 2,
                !line.isWord(found.end)
            else { return .none }
            minute = found.value
            index = found.end
        } else if line.matchesTail(gio, at: index) || (marker == " " && line.matches(gio, at: index + 1)) {
            index = (marker == " " ? index + 1 : index) + gio.count
            let next = line.skipSpaces(index)
            if let found = readNumber(line, at: next, maxDigits: 2), !line.isWord(found.end) {
                minute = found.value
                index = found.end
                let unit = line.skipSpaces(index)
                if line.matches(Array("phut"), at: unit) {
                    index = unit + 4
                } else if line.matches(Array("p"), at: unit) {
                    index = unit + 1
                }
            }
        } else if marker == "h" || marker == "g" {
            index += 1
            if let found = readNumber(line, at: index, maxDigits: 2) {
                minute = found.value
                index = found.end
            }
            guard !line.isWord(index) else { return .none }
            if line.character(index) == "'" || line.character(index) == "\u{2019}" { index += 1 }
        } else {
            return .none
        }
        guard hour.value <= 23, minute <= 59 else { return .invalid(line.text(start..<index)) }
        return .valid(minutes: hour.value * 60 + minute, end: index)
    }

    /// `(5')`, `5 phút`, `5p`, `(10 phút)`: 1 đến 600 phút.
    static func findDuration(_ line: FoldedLine) -> (minutes: Int, range: Range<Int>)? {
        let minuteMarks: Set<Character> = ["'", "\u{2019}", "\u{2032}"]
        for start in 0..<line.count where line.isDigit(start) && !line.isWord(start - 1) {
            guard let number = readNumber(line, at: start, maxDigits: 3), (1...600).contains(number.value) else {
                continue
            }
            var end: Int
            let unit = line.character(number.end) == " " ? number.end + 1 : number.end
            if line.matchesTail(Array("phut"), at: unit) {
                end = unit + 4
            } else if line.matchesTail(Array("p"), at: unit) {
                end = unit + 1
            } else if unit == number.end, let mark = line.character(unit), minuteMarks.contains(mark) {
                end = unit + 1
            } else {
                continue
            }
            var begin = start
            if line.character(start - 1) == "(", line.character(end) == ")" {
                begin -= 1
                end += 1
            }
            return (number.value, begin..<end)
        }
        return nil
    }

    // MARK: - Đề tài, người phụ trách

    /// "Đề tài: …", "Chủ đề: …": tới cuối dòng, hoặc tới dấu ")" khi nằm trong ngoặc, hoặc tới dấu tách dẫn tới người
    /// phụ trách ("… - Mục sư Bình").
    static func findTopic(_ line: FoldedLine) -> (text: String, range: Range<Int>)? {
        for word in topicWords {
            guard let start = line.find(word) else { continue }
            var index = start + word.count
            while let character = line.character(index), " :-\u{2013}".contains(character) { index += 1 }
            var begin = start
            var textEnd = line.count
            var end = line.count
            if line.character(start - 1) == "(" {
                begin = start - 1
                if let close = (index..<line.count).first(where: { line.chars[$0] == ")" }) {
                    textEnd = close
                    end = close + 1
                }
            } else if let stop = (index..<line.count).first(where: { position in
                (isSpacedDash(line, position) || line.chars[position] == "|")
                    && personTitle(line, at: line.skipSpaces(position + 1))
            }) {
                textEnd = stop
                end = stop
            }
            let text = stripQuotes(line.text(index..<textEnd).trimmingSpaces())
            guard !text.isEmpty else { continue }
            return (text, begin..<end)
        }
        return nil
    }

    /// Có từ chỉ người hay ban ở `index`, theo sau là tên.
    static func personTitle(_ line: FoldedLine, at index: Int) -> Bool {
        for (word, match) in personTitles {
            let found: Bool
            switch match {
            case .folded:
                found = line.matches(word, at: index)
            case .exact:
                found = line.matchesExact(word, at: index)
            case .uppercase:
                found =
                    line.matches(word, at: index)
                    && (index..<(index + word.count)).allSatisfy { line.chars[$0].isUppercase }
            }
            guard found else { continue }
            var next = index + word.count
            if line.character(next) == "." { next += 1 }
            next = line.skipSpaces(next)
            if next > index + word.count, line.character(next)?.isLetter == true { return true }
        }
        return false
    }

    /// Chỗ hết phần người phụ trách: dấu tách kế tiếp, hoặc dấu phẩy không dẫn tới người khác.
    static func personEnd(_ line: FoldedLine, from start: Int) -> Int {
        var index = start
        while index < line.count {
            let character = line.chars[index]
            if character == ":" || character == "|" || character == "(" || character == ";" { return index }
            if isSpacedDash(line, index) { return index - 1 }
            if character == ",", !personTitle(line, at: line.skipSpaces(index + 1)) { return index }
            index += 1
        }
        return line.count
    }

    static func isSpacedDash(_ line: FoldedLine, _ index: Int) -> Bool {
        guard let character = line.character(index), rangeDashes.contains(character) else { return false }
        return line.character(index - 1) == " " && (line.character(index + 1) == " " || index + 1 == line.count)
    }

    static func findPerson(_ line: FoldedLine) -> (text: String, range: Range<Int>)? {
        // Trong ngoặc đơn: "(Chấp sự An)", "(phụ trách: Anh Bình)".
        for open in 0..<line.count where line.chars[open] == "(" {
            guard let close = (open + 1..<line.count).first(where: { line.chars[$0] == ")" }) else { break }
            var start = line.skipSpaces(open + 1)
            if let lead = personLeads.first(where: { line.matches($0, at: start) }) {
                start = line.skipSpaces(start + lead.count)
                while let character = line.character(start), character == ":" || character == " " { start += 1 }
            } else if !personTitle(line, at: start) {
                continue
            }
            let text = line.text(start..<close).trimmingSpaces()
            guard !text.isEmpty else { continue }
            return (text, open..<(close + 1))
        }
        // Sau từ dẫn: "phụ trách: Chấp sự An".
        for lead in personLeads {
            guard let index = line.find(lead) else { continue }
            var start = line.skipSpaces(index + lead.count)
            let hasColon = line.character(start) == ":"
            guard index > 0 || hasColon else { continue }
            while let character = line.character(start), character == ":" || character == " " || character == "-" {
                start += 1
            }
            let end = personEnd(line, from: start)
            let text = line.text(start..<end).trimmingSpaces()
            guard !text.isEmpty else { continue }
            var begin = index
            while begin > 0, let character = line.character(begin - 1), " -\u{2013}:,|".contains(character) {
                begin -= 1
            }
            return (text, begin..<end)
        }
        // Sau dấu tách: "Ca ngợi - Ban Thờ phượng: …", "Cầu nguyện: Chấp sự An".
        for separator in 0..<line.count {
            let character = line.chars[separator]
            guard character == ":" || character == "|" || isSpacedDash(line, separator) else { continue }
            let start = line.skipSpaces(separator + 1)
            guard personTitle(line, at: start) else { continue }
            let end = personEnd(line, from: start)
            let text = line.text(start..<end).trimmingSpaces()
            guard !text.isEmpty else { continue }
            let begin = line.character(separator - 1) == " " ? separator - 1 : separator
            return (text, begin..<end)
        }
        return nil
    }

    // MARK: - Bài hát

    static func isSongContext(_ line: FoldedLine) -> Bool {
        if musicWords.contains(where: { line.contains($0) }) { return true }
        var from = 0
        while let index = line.find(Array("bai"), from: from) {
            let next = line.skipSpaces(index + 3)
            if line.isDigit(next) || line.character(next).map({ quoteClosers[$0] != nil }) == true { return true }
            from = index + 3
        }
        return false
    }

    static func extractSongs(_ line: FoldedLine, songContext: Bool, into songs: inout [SongRef]) -> FoldedLine {
        var line = line
        var index = 0
        var guardCount = 0
        while index < line.count, guardCount < 10_000 {
            guardCount += 1
            if let keyword = songKeywords.first(where: { line.matches($0.word, at: index) }),
                let found = readSong(line, at: index, keyword: keyword.word, strong: keyword.strong)
            {
                songs += found.refs
                line = line.removing([index..<found.end])
                index = max(0, index - 1)
                continue
            }
            if songContext, let quoted = readQuote(line, at: index) {
                songs.append(SongRef(query: quoted.text, number: nil, title: quoted.text))
                line = line.removing([index..<quoted.end])
                index = max(0, index - 1)
                continue
            }
            index += 1
        }
        return line
    }

    /// Một hay nhiều bài sau từ khoá: số (1 đến 4 chữ số; nhiều số cách nhau bằng dấu phẩy hay "và"), tên trong ngoặc
    /// kép, hoặc tên sau dấu hai chấm, gạch.
    static func readSong(_ line: FoldedLine, at start: Int, keyword: [Character], strong: Bool) -> (
        refs: [SongRef], end: Int
    )? {
        var index = start + keyword.count
        var sawSeparator = false
        while let character = line.foldedCharacter(index), " :-\u{2013}#.".contains(character) {
            if character != " " && character != "." { sawSeparator = true }
            index += 1
        }
        if line.matches(Array("so"), at: index) {
            index = line.skipSpaces(index + 2)
            while let character = line.foldedCharacter(index), " :.#".contains(character) { index += 1 }
        }
        let keywordText = line.text(start..<(start + keyword.count))
        if line.isDigit(index) {
            var numbers: [String] = []
            var end = index
            while true {
                guard let number = readDigits(line, at: index), !line.isWord(number.end) else { break }
                numbers.append(number.text)
                end = number.end
                var next = line.skipSpaces(number.end)
                if let character = line.character(next), ",&+/;".contains(character) {
                    next += 1
                } else if line.matches(Array("va"), at: next) {
                    next += 2
                } else {
                    break
                }
                next = line.skipSpaces(next)
                guard line.isDigit(next) else { break }
                index = next
            }
            guard !numbers.isEmpty else { return nil }
            if numbers.count > 1 {
                return (numbers.map { SongRef(query: "\(keywordText) \($0)", number: $0, title: nil) }, end)
            }
            var titleStart = line.skipSpaces(end)
            while let character = line.character(titleStart), ":-\u{2013} ".contains(character) { titleStart += 1 }
            var title: String?
            if let quoted = readQuote(line, at: titleStart) {
                title = quoted.text
                end = quoted.end
            }
            return ([SongRef(query: line.text(start..<end), number: numbers[0], title: title)], end)
        }
        if let quoted = readQuote(line, at: index) {
            return ([SongRef(query: quoted.text, number: nil, title: quoted.text)], quoted.end)
        }
        guard let first = line.character(index), first.isLetter, sawSeparator || (strong && first.isUppercase) else {
            return nil
        }
        var end = index
        while end < line.count, !"|(;".contains(line.chars[end]), !isSpacedDash(line, end) { end += 1 }
        let title = cleanName(line.text(index..<end))
        guard !title.isEmpty else { return nil }
        return ([SongRef(query: title, number: nil, title: title)], end)
    }

    /// Số bài 1 đến 4 chữ số; dài hơn thì không phải số bài.
    static func readDigits(_ line: FoldedLine, at index: Int) -> (text: String, end: Int)? {
        var end = index
        while line.isDigit(end) { end += 1 }
        guard end > index, end - index <= 4 else { return nil }
        return (line.text(index..<end), end)
    }

    /// Chữ trong ngoặc kép bắt đầu ở `index`.
    static func readQuote(_ line: FoldedLine, at index: Int) -> (text: String, end: Int)? {
        guard let open = line.character(index), let closers = quoteClosers[open] else { return nil }
        guard let close = (index + 1..<line.count).first(where: { closers.contains(line.chars[$0]) }) else {
            return nil
        }
        let text = line.text((index + 1)..<close).trimmingSpaces()
        guard !text.isEmpty else { return nil }
        return (text, close + 1)
    }

    static func firstQuote(_ line: FoldedLine) -> (text: String, range: Range<Int>)? {
        for index in 0..<line.count {
            if let quoted = readQuote(line, at: index) { return (quoted.text, index..<quoted.end) }
        }
        return nil
    }

    static func stripQuotes(_ text: String) -> String {
        let line = FoldedLine(text)
        if let quoted = readQuote(line, at: 0), quoted.end == line.count { return quoted.text }
        return text
    }

    // MARK: - Kinh Thánh

    /// Tìm các đuôi số dạng chương, chương:câu, dải; lấy tối đa bốn từ đứng trước làm tên sách, thử từ dài tới ngắn.
    func extractScriptures(_ line: FoldedLine, into refs: inout [ScriptureRef]) -> FoldedLine {
        var removed: [Range<Int>] = []
        var floor = 0
        var index = 0
        while index < line.count {
            guard line.isDigit(index), !line.isWord(index - 1) else {
                index += 1
                continue
            }
            var cursor = index
            var lastDigit = index
            while cursor < line.count, isTailCharacter(line, cursor) {
                if line.isDigit(cursor) { lastDigit = cursor }
                cursor += 1
            }
            let tailEnd = lastDigit + 1
            let tail = line.text(index..<tailEnd)
            // "1 Cô-rinh-tô": số thứ tự của tên sách, không phải chương.
            if tail.count == 1, let value = Int(tail), value <= 3, line.character(tailEnd) == " ",
                line.character(tailEnd + 1)?.isUppercase == true
            {
                index = tailEnd
                continue
            }
            let words = Self.wordStarts(line, from: floor, to: index)
            var found: (ScriptureResult, Int)?
            for count in stride(from: min(4, words.count), through: 1, by: -1) {
                var start = words[words.count - count]
                while start < index, !line.isWord(start) { start += 1 }
                guard start < index else { continue }
                let candidate = line.text(start..<index) + tail
                switch parser.parse(candidate) {
                case .reference(let reference):
                    found = (.reference(reference), start)
                case .ambiguousBook(let candidates, _):
                    found = (.ambiguous(candidates), start)
                    continue
                case .incomplete, .invalid:
                    continue
                }
                break
            }
            if found == nil, let last = words.last {
                let word = line.text(last..<index).trimmingSpaces()
                if word.filter(\.isLetter).count >= 3, !parser.bookCandidates(word, limit: 1).isEmpty {
                    found = (.unreadable, last)
                }
            }
            if let found {
                refs.append(ScriptureRef(text: line.text(found.1..<tailEnd), result: found.0))
                removed.append(found.1..<tailEnd)
                floor = tailEnd
            }
            index = max(tailEnd, index + 1)
        }
        return line.removing(removed)
    }

    /// Ký tự thuộc đuôi số chương câu: chữ số, dấu `:` `.` `,` `;` gạch, dấu cách đứng trước chữ số hoặc dấu đó.
    func isTailCharacter(_ line: FoldedLine, _ index: Int) -> Bool {
        guard let character = line.character(index) else { return false }
        if line.isDigit(index) || Self.tailPunctuation.contains(character) { return true }
        guard character == " ", let next = line.character(index + 1) else { return false }
        return line.isDigit(index + 1) || Self.tailPunctuation.contains(next)
    }

    /// Chỗ bắt đầu của các từ trong `from..<to`.
    static func wordStarts(_ line: FoldedLine, from: Int, to: Int) -> [Int] {
        var starts: [Int] = []
        var index = from
        while index < to {
            if line.chars[index] != " ", index == from || line.chars[index - 1] == " " { starts.append(index) }
            index += 1
        }
        return starts
    }

    // MARK: - Tên mục

    static let nameSeparators: Set<Character> = [
        "-", "\u{2013}", "\u{2014}", ":", "|", ",", ";", "/", "&", "+", "\u{00B7}", ".", "(", ")", "[", "]",
    ]
    static let connectors: Set<String> = ["và", "va", "and", "với"]

    /// Phần chữ còn lại, bỏ dấu tách và từ nối thừa ở hai đầu, bỏ ngoặc rỗng.
    static func cleanName(_ text: String) -> String {
        var tokens = text.replacingOccurrences(of: "()", with: " ").replacingOccurrences(of: "( )", with: " ")
            .split(separator: " ").map(String.init)
        func isJunk(_ token: String) -> Bool {
            token.allSatisfy { nameSeparators.contains($0) } || connectors.contains(token.lowercased())
        }
        // Biểu tượng cảm xúc đứng riêng (chương trình chép từ Zalo) không thuộc tên mục.
        tokens.removeAll { token in token.allSatisfy { TextCleaner.isEmoji($0) } }
        while let first = tokens.first, isJunk(first) { tokens.removeFirst() }
        while let last = tokens.last, isJunk(last) { tokens.removeLast() }
        guard !tokens.isEmpty else { return "" }
        var name = tokens.joined(separator: " ")
        let trailing: Set<Character> = [":", ",", ";", "-", "\u{2013}", "|", "/", "(", "&", "+"]
        let leading: Set<Character> = [":", ",", ";", "-", "\u{2013}", "|", "/", ")", "&", "+"]
        while let last = name.last, trailing.contains(last) { name.removeLast() }
        while let first = name.first, leading.contains(first) { name.removeFirst() }
        if name.hasSuffix(")"), name.filter({ $0 == "(" }).count < name.filter({ $0 == ")" }).count {
            name.removeLast()
        }
        if name.hasPrefix("("), name.filter({ $0 == "(" }).count > name.filter({ $0 == ")" }).count {
            name.removeFirst()
        }
        return name.trimmingSpaces()
    }
}
