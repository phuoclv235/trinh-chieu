import CoreModel
import Foundation
import VietText

/// Danh mục bài hát trong bộ nhớ để nối chương trình (TA.2 mục 4.5). Dựng một lần từ thư viện, sau đó chỉ đọc.
///
/// Hai bảng tra: số bài (bỏ số 0 ở đầu) và từ của tên (đã gộp dấu, bỏ dấu câu, mỗi từ một mã số). Khớp tên đếm số từ
/// chung qua bảng từ, nên chỉ đụng tới bài có từ chung. Không đọc ghi tệp nào; không dùng `LibraryIndex` vì cần điểm
/// khớp tên rõ ràng và kết quả tất định theo nội dung danh mục.
public struct SongCatalog: Sendable {
    public struct Entry: Sendable, Hashable, Codable, Identifiable {
        /// `Presentation.id`.
        public var id: UUID
        public var title: String
        /// `SongInfo.number`.
        public var number: String?
        /// `SongInfo.hymnal`.
        public var hymnal: String?

        public init(id: UUID, title: String, number: String? = nil, hymnal: String? = nil) {
            self.id = id
            self.title = title
            self.number = number
            self.hymnal = hymnal
        }
    }

    public enum Reason: String, Sendable, Codable {
        case number, numberAndTitle, exactTitle, titlePrefix, titleWords
    }

    public struct Match: Sendable, Hashable {
        public var entry: Entry
        public var score: Double
        public var reason: Reason

        public init(entry: Entry, score: Double, reason: Reason) {
            self.entry = entry
            self.score = score
            self.reason = reason
        }
    }

    /// Điểm của tên là tiền tố.
    static let prefixScore = 0.85
    /// Điểm tối thiểu của khớp theo từ.
    static let minimumWordScore = 0.6

    let entries: [Entry]
    /// Mã các từ của tên, theo thứ tự (để so tiền tố).
    let titleSequences: [[Int32]]
    /// Số từ khác nhau của tên.
    let titleWordCounts: [Int32]
    /// Từ (đã gộp dấu) tới mã từ.
    let wordIDs: [String: Int32]
    let byNumber: [String: [Int]]
    /// Mã từ tới các bài có từ đó (mỗi bài một lần).
    let byWord: [[Int32]]

    /// Quá `ComposeLimits.maxSongCatalog` bài thì lấy phần đầu.
    public init(entries: [Entry]) {
        let kept = Array(entries.prefix(ComposeLimits.maxSongCatalog))
        var titleSequences: [[Int32]] = []
        var titleWordCounts: [Int32] = []
        var wordIDs: [String: Int32] = [:]
        var byNumber: [String: [Int]] = [:]
        var byWord: [[Int32]] = []
        titleSequences.reserveCapacity(kept.count)
        titleWordCounts.reserveCapacity(kept.count)
        for (index, entry) in kept.enumerated() {
            if let number = entry.number.map(Self.numberKey), !number.isEmpty {
                byNumber[number, default: []].append(index)
            }
            let key = Self.titleKey(entry.title)
            var sequence: [Int32] = []
            for word in key.split(separator: " ") {
                let text = String(word)
                if let id = wordIDs[text] {
                    sequence.append(id)
                } else {
                    let id = Int32(byWord.count)
                    wordIDs[text] = id
                    byWord.append([])
                    sequence.append(id)
                }
            }
            var unique = 0
            for (position, id) in sequence.enumerated() where !sequence[..<position].contains(id) {
                unique += 1
                byWord[Int(id)].append(Int32(index))
            }
            titleSequences.append(sequence)
            titleWordCounts.append(Int32(unique))
        }
        self.entries = kept
        self.titleSequences = titleSequences
        self.titleWordCounts = titleWordCounts
        self.wordIDs = wordIDs
        self.byNumber = byNumber
        self.byWord = byWord
    }

    /// Chỉ lấy bộ trình chiếu loại bài hát (`kind == .song`).
    public init<S: Sequence>(presentations: S) where S.Element == Presentation {
        let entries = presentations.lazy.filter { $0.kind == .song }.map { presentation in
            Entry(
                id: presentation.id, title: presentation.title, number: presentation.song?.number,
                hymnal: presentation.song?.hymnal)
        }
        self.init(entries: Array(entries))
    }

    public var count: Int { entries.count }

    /// Bài có số đúng bằng `number` (so sau khi bỏ số 0 ở đầu). `hymnal` khác `nil` thì bài cùng tập đứng trước.
    public func matches(number: String, hymnal: String?) -> [Match] {
        let key = Self.numberKey(number)
        guard !key.isEmpty, let indices = byNumber[key] else { return [] }
        let preferred = hymnal.map(VietText.fold).flatMap { $0.isEmpty ? nil : $0 }
        let ordered = indices.enumerated().sorted { lhs, rhs in
            let left = preferred != nil && entries[lhs.element].hymnal.map(VietText.fold) == preferred
            let right = preferred != nil && entries[rhs.element].hymnal.map(VietText.fold) == preferred
            if left != right { return left }
            return lhs.offset < rhs.offset
        }
        return ordered.map { Match(entry: entries[$0.element], score: 1, reason: .number) }
    }

    /// Theo tên, điểm cao trước (cùng điểm thì bài đứng trước trong danh mục trước). Trùng tên sau khi gộp dấu: 1,0.
    /// Tên là tiền tố (theo từ): 0,85. Trùng từ: số từ chung trên số từ của tên dài hơn, chỉ nhận từ 0,6 trở lên.
    public func matches(title: String, limit: Int = 5) -> [Match] {
        let query = Self.titleKey(title)
        guard !query.isEmpty, limit > 0 else { return [] }
        // Mã từ của tên tìm; từ không có trong danh mục là -1 (không bài nào chung từ đó).
        let words = query.split(separator: " ").map { wordIDs[String($0)] ?? -1 }
        var uniqueWords: [Int32] = []
        for word in words where !uniqueWords.contains(word) {
            uniqueWords.append(word)
        }
        // Đếm số từ chung của mỗi bài qua bảng từ: chỉ đụng tới bài có ít nhất một từ chung.
        var common = [Int32](repeating: 0, count: entries.count)
        var touched: [Int32] = []
        for word in uniqueWords where word >= 0 {
            for index in byWord[Int(word)] {
                if common[Int(index)] == 0 { touched.append(index) }
                common[Int(index)] += 1
            }
        }
        let queryCount = Int32(uniqueWords.count)
        var top = TopMatches(limit: limit)
        for index32 in touched {
            let index = Int(index32)
            let shared = common[index]
            let titleCount = titleWordCounts[index]
            if shared == queryCount || shared == titleCount {
                if words == titleSequences[index] {
                    top.offer(index, 1, .exactTitle)
                    continue
                }
                if Self.isPrefixMatch(words, titleSequences[index]) {
                    top.offer(index, Self.prefixScore, .titlePrefix)
                    continue
                }
            }
            let score = Double(shared) / Double(max(queryCount, titleCount))
            if score >= Self.minimumWordScore { top.offer(index, score, .titleWords) }
        }
        return top.items.map { Match(entry: entries[$0.index], score: $0.score, reason: $0.reason) }
    }

    /// Giữ `limit` kết quả tốt nhất: điểm cao trước, cùng điểm thì bài đứng trước trong danh mục trước.
    struct TopMatches {
        let limit: Int
        var items: [(index: Int, score: Double, reason: Reason)] = []

        func ranksBefore(_ lhs: (index: Int, score: Double), _ rhs: (index: Int, score: Double)) -> Bool {
            lhs.score != rhs.score ? lhs.score > rhs.score : lhs.index < rhs.index
        }

        mutating func offer(_ index: Int, _ score: Double, _ reason: Reason) {
            if items.count == limit, let last = items.last, !ranksBefore((index, score), (last.index, last.score)) {
                return
            }
            let position =
                items.firstIndex { !ranksBefore(($0.index, $0.score), (index, score)) } ?? items.count
            items.insert((index, score, reason), at: position)
            if items.count > limit { items.removeLast() }
        }
    }

    /// Điểm của tên `title` với một bài (như `matches(title:)`, kể cả dưới 0,6).
    func titleScore(_ title: String, entry: Entry) -> Double {
        let query = Self.titleKey(title)
        let key = Self.titleKey(entry.title)
        guard !query.isEmpty, !key.isEmpty else { return 0 }
        if query == key { return 1 }
        let queryWords = query.split(separator: " ").map(String.init)
        let keyWords = key.split(separator: " ").map(String.init)
        if Self.isPrefixMatch(queryWords, keyWords) { return Self.prefixScore }
        let queryUnique = Set(queryWords)
        let keyUnique = Set(keyWords)
        let shared = queryUnique.intersection(keyUnique).count
        return Double(shared) / Double(max(queryUnique.count, keyUnique.count))
    }

    /// Ước lượng bộ nhớ của danh mục (byte), để test ngân sách.
    var estimatedByteCount: Int {
        var total = entries.count * (MemoryLayout<Entry>.stride + MemoryLayout<Int32>.stride + 32)
        for (index, entry) in entries.enumerated() {
            total += entry.title.utf8.count + (entry.number?.utf8.count ?? 0) + (entry.hymnal?.utf8.count ?? 0)
            total += titleSequences[index].count * MemoryLayout<Int32>.stride
        }
        for (key, list) in byNumber {
            total += key.utf8.count + 16 + list.count * MemoryLayout<Int>.stride + 32
        }
        for (word, _) in wordIDs {
            total += word.utf8.count + 16 + MemoryLayout<Int32>.stride + 16
        }
        for list in byWord {
            total += list.count * MemoryLayout<Int32>.stride + 32
        }
        return total
    }

    // MARK: - Nội bộ

    /// Một tên là phần đầu (trọn từ) của tên kia, và hai tên khác nhau.
    static func isPrefixMatch<T: Equatable>(_ query: [T], _ key: [T]) -> Bool {
        guard !query.isEmpty, !key.isEmpty, query.count != key.count else { return false }
        return query.count < key.count ? key.starts(with: query) : query.starts(with: key)
    }

    static func titleKey(_ title: String) -> String {
        VietText.foldLoose(title)
    }

    /// Số bài để so: gộp dấu, bỏ khoảng trắng và số 0 ở đầu ("012" và "12" là một).
    static func numberKey(_ number: String) -> String {
        let folded =
            number.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
            ? number : VietText.fold(number).replacingOccurrences(of: " ", with: "")
        let trimmed = folded.drop { $0 == "0" }
        if trimmed.isEmpty { return folded.isEmpty ? "" : "0" }
        return String(trimmed)
    }
}
