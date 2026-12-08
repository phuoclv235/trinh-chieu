import Foundation

/// Dịch sẵn các dòng của trang chiếu (TP.8 lớp 2): dịch trước từng dòng của trang đang chiếu và trang kế; khi người
/// giảng **đọc đúng** một dòng thì dùng ngay bản đã dịch, không gọi bộ dịch.
///
/// Kiểu giá trị do ``CaptionSession`` giữ: phiên quyết khi nào gửi yêu cầu dịch sẵn (chỉ dùng chỗ trống trong giới
/// hạn lời gọi đồng thời, nhường ngay cho câu đang nói), sổ này giữ hàng chờ, bộ nhớ đệm và phép khớp. Mỗi dòng dịch
/// một lần cho mỗi ngôn ngữ đích, nhớ theo nội dung dòng: trang lặp lại không dịch lại.
///
/// Quy tắc an toàn (đặc tả mục 2): chỉ dịch điều đã nói. Một câu chỉ dùng bản dịch sẵn khi nó **là** dòng đó: trùng
/// âm tiết hai chiều từ ngưỡng trở lên, số từ lệch trong ``Limits/lengthTolerance``, phần lệch không có từ phủ định.
/// Câu chỉ đọc một phần dòng thì dịch máy như thường, không bao giờ hiện phần dòng chưa nói.
public struct SlidePhraseBook: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        /// Trùng âm tiết tối thiểu (cả hai chiều) giữa câu nói và dòng của trang, khi đang bám trang.
        public var matchOverlap: Double
        /// Như trên, khi đang nói tự do (``ContextRelevance/Mode/free``).
        public var freeModeOverlap: Double
        /// Số từ của câu lệch không quá tỉ lệ này so với dòng.
        public var lengthTolerance: Double
        /// Dòng (và câu) ngắn hơn không dùng để khớp, không dịch sẵn.
        public var minWords: Int
        /// Trần số dòng nhớ; vượt thì bỏ dòng của trang cũ nhất.
        public var maxLines: Int
        /// Thời hạn một lời gọi dịch sẵn (giây); quá hạn thì bỏ dòng đó.
        public var prepareTimeout: TimeInterval

        public init(
            matchOverlap: Double = 0.8, freeModeOverlap: Double = 0.92, lengthTolerance: Double = 0.3,
            minWords: Int = 4, maxLines: Int = 200, prepareTimeout: TimeInterval = 8
        ) {
            self.matchOverlap = Self.unit(matchOverlap, default: 0.8)
            self.freeModeOverlap = max(Self.unit(freeModeOverlap, default: 0.92), self.matchOverlap)
            self.lengthTolerance = Self.unit(lengthTolerance, default: 0.3)
            self.minWords = max(minWords, CaptionRouting.minimumReadingWords)
            self.maxLines = max(maxLines, 1)
            self.prepareTimeout = prepareTimeout.isFinite && prepareTimeout > 0 ? prepareTimeout : 8
        }

        private static func unit(_ value: Double, default fallback: Double) -> Double {
            value.isFinite ? min(max(value, 0), 1) : fallback
        }

        enum CodingKeys: String, CodingKey {
            case matchOverlap, freeModeOverlap, lengthTolerance, minWords, maxLines, prepareTimeout
        }

        /// Thiếu trường dùng mặc định; giá trị hỏng bị kẹp như khi tạo.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = Limits()
            let timeout = try container.decodeIfPresent(TimeInterval.self, forKey: .prepareTimeout)
            self.init(
                matchOverlap: try container.decodeIfPresent(Double.self, forKey: .matchOverlap)
                    ?? defaults.matchOverlap,
                freeModeOverlap: try container.decodeIfPresent(Double.self, forKey: .freeModeOverlap)
                    ?? defaults.freeModeOverlap,
                lengthTolerance: try container.decodeIfPresent(Double.self, forKey: .lengthTolerance)
                    ?? defaults.lengthTolerance,
                minWords: try container.decodeIfPresent(Int.self, forKey: .minWords) ?? defaults.minWords,
                maxLines: try container.decodeIfPresent(Int.self, forKey: .maxLines) ?? defaults.maxLines,
                prepareTimeout: timeout ?? defaults.prepareTimeout)
        }
    }

    /// Một dòng của trang và bản dịch sẵn của nó sang một ngôn ngữ đích.
    public struct PreparedLine: Sendable, Hashable, Identifiable {
        public var id: UUID
        /// Chữ dòng của trang (đã làm sạch).
        public var source: String
        public var sourceLanguage: CaptionLanguage
        public var target: CaptionLanguage
        /// Bản dịch; `nil` khi chưa xong hoặc lỗi.
        public var text: String?
    }

    enum State: Sendable, Hashable {
        case pending
        case running
        case ready
        case failed
    }

    struct Key: Sendable, Hashable {
        /// Khoá các từ của dòng (`TextWords`), nối bằng dấu cách: hai dòng chỉ khác dấu câu, hoa thường là một.
        var words: String
        var target: CaptionLanguage
    }

    struct Entry: Sendable, Hashable {
        var line: PreparedLine
        var keys: [String]
        var state: State
        /// 0: trang đang chiếu, 1: trang kế.
        var priority: Int
        /// Lần cuối dòng thuộc trang đang chiếu hoặc trang kế (tăng dần), để bỏ dòng cũ nhất khi đầy.
        var touched: Int
    }

    public let limits: Limits
    private var entries: [Key: Entry] = [:]
    private var keysByID: [UUID: Key] = [:]
    /// Dòng của trang đang chiếu và trang kế hiện tại: chỉ những dòng này được khớp.
    private var active: Set<Key> = []
    private var clock = 0

    public init(limits: Limits = Limits()) {
        self.limits = limits
    }

    // MARK: - Chuẩn bị

    /// Đổi trang: các dòng của trang đang chiếu (trước) và trang kế cần dịch sang mọi ngôn ngữ đích khác ngôn ngữ của
    /// trang. Dòng đã dịch giữ trong bộ nhớ; dòng còn chờ của trang cũ bị bỏ (không tốn tiền cho trang đã qua).
    /// `nil` (bài hát, Kinh Thánh, trang trống, tắt bối cảnh): không còn dòng nào khớp được.
    public mutating func prepare(_ context: SlideContext?, targets: Set<CaptionLanguage>) {
        clock += 1
        active = []
        var wanted: Set<Key> = []
        if let context {
            let groups = [(context.current, 0), (context.next, 1)]
            for (lines, priority) in groups {
                for source in lines {
                    let keys = TextWords.keys(of: source)
                    guard keys.count >= limits.minWords else { continue }
                    for target in targets.sorted(by: { $0.rawValue < $1.rawValue })
                    where target != context.language && target != .undetermined {
                        let key = Key(words: keys.joined(separator: " "), target: target)
                        guard !active.contains(key) else { continue }
                        active.insert(key)
                        wanted.insert(key)
                        if var entry = entries[key] {
                            entry.touched = clock
                            entry.priority = min(entry.priority, priority)
                            if entry.state == .failed { entry.state = .pending }
                            entries[key] = entry
                        } else {
                            let line = PreparedLine(
                                id: UUID(), source: source, sourceLanguage: context.language, target: target,
                                text: nil)
                            entries[key] = Entry(
                                line: line, keys: keys, state: .pending, priority: priority, touched: clock)
                            keysByID[line.id] = key
                        }
                    }
                }
            }
        }
        // Dòng còn chờ của trang cũ: bỏ.
        for (key, entry) in entries where entry.state == .pending && !wanted.contains(key) {
            remove(key)
        }
        trim()
    }

    /// Lấy dòng chờ dịch sẵn kế tiếp (trang đang chiếu trước) và đánh dấu đang chạy.
    public mutating func nextRequest() -> PreparedLine? {
        let candidate = entries.filter { $0.value.state == .pending && active.contains($0.key) }
            .min { lhs, rhs in
                (lhs.value.priority, lhs.value.touched, lhs.value.line.source)
                    < (rhs.value.priority, rhs.value.touched, rhs.value.line.source)
            }
        guard let (key, entry) = candidate else { return nil }
        entries[key]?.state = .running
        return entry.line
    }

    /// Kết quả dịch sẵn: `text` rỗng hoặc `nil` là lỗi (dòng không dùng được tới lần đổi trang sau).
    public mutating func complete(_ id: UUID, text: String?) {
        guard let key = keysByID[id], var entry = entries[key], entry.state == .running else { return }
        if let text, !text.isEmpty {
            entry.state = .ready
            entry.line.text = text
        } else {
            entry.state = .failed
        }
        entries[key] = entry
    }

    /// Lời gọi bị huỷ để nhường chỗ cho câu đang nói, hay phiên dừng: dòng trở lại hàng chờ.
    public mutating func requeue(_ id: UUID) {
        guard let key = keysByID[id], entries[key]?.state == .running else { return }
        entries[key]?.state = .pending
    }

    /// Mọi dòng đang chạy trở lại hàng chờ.
    public mutating func requeueAll() {
        for (key, entry) in entries where entry.state == .running {
            entries[key]?.state = .pending
        }
    }

    /// Còn dòng chờ dịch sẵn của trang hiện tại.
    public var hasPending: Bool {
        entries.contains { $0.value.state == .pending && active.contains($0.key) }
    }

    /// Số dòng đang nhớ (mọi trạng thái), cho test và thống kê.
    public var count: Int { entries.count }

    /// Số dòng đã có bản dịch.
    public var readyCount: Int { entries.values.filter { $0.state == .ready }.count }

    // MARK: - Khớp

    /// Bản dịch sẵn của dòng mà câu `text` (ngôn ngữ `language`) chính là dòng đó; `nil` khi không có dòng nào đủ
    /// chắc. Chỉ xét dòng của trang đang chiếu và trang kế, đã dịch xong sang `target`.
    public func match(
        _ text: String, language: CaptionLanguage, target: CaptionLanguage, mode: ContextRelevance.Mode
    ) -> PreparedLine? {
        let spoken = TextWords.keys(of: text)
        guard spoken.count >= limits.minWords else { return nil }
        let threshold = mode == .free ? limits.freeModeOverlap : limits.matchOverlap
        var best: (score: Double, line: PreparedLine)?
        for key in active where key.target == target {
            guard let entry = entries[key], entry.state == .ready, entry.line.text != nil,
                entry.line.sourceLanguage == language
            else { continue }
            let ratio = Double(spoken.count) / Double(entry.keys.count)
            guard abs(ratio - 1) <= limits.lengthTolerance + 1e-9 else { continue }
            let score = min(Self.overlap(spoken, in: entry.keys), Self.overlap(entry.keys, in: spoken))
            guard score >= threshold else { continue }
            guard !Self.negationDiffers(text, entry.line.source) else { continue }
            if best.map({ score > $0.score }) ?? true {
                best = (score, entry.line)
            }
        }
        return best?.line
    }

    /// Bản dịch sẵn theo mã dòng (đã xong).
    public func line(id: UUID) -> PreparedLine? {
        guard let key = keysByID[id], let entry = entries[key], entry.state == .ready else { return nil }
        return entry.line
    }

    /// Tỉ lệ khoá của `words` có mặt trong `pool`, tính cả số lần lặp.
    static func overlap(_ words: [String], in pool: [String]) -> Double {
        guard !words.isEmpty else { return 0 }
        var available: [String: Int] = [:]
        for word in pool { available[word, default: 0] += 1 }
        var matched = 0
        for word in words {
            if let count = available[word], count > 0 {
                available[word] = count - 1
                matched += 1
            }
        }
        return Double(matched) / Double(words.count)
    }

    /// Phần lệch giữa hai câu có từ phủ định ("không phải bởi việc làm" và "bởi việc làm"): khác nghĩa hẳn dù trùng
    /// gần hết. So theo từ có dấu, chữ thường (khoá bỏ dấu sẽ lẫn "chưa" với "Chúa").
    static func negationDiffers(_ lhs: String, _ rhs: String) -> Bool {
        let a = negations(in: lhs)
        let b = negations(in: rhs)
        return a != b
    }

    /// Đếm từng từ phủ định trong câu.
    static func negations(in text: String) -> [String: Int] {
        var result: [String: Int] = [:]
        for word in TextWords.split(text) {
            let plain = word.text.lowercased().precomposedStringWithCanonicalMapping
                .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols))
                .replacingOccurrences(of: "’", with: "'")
            if vietnameseNegations.contains(plain) || englishNegations.contains(plain) || plain.hasSuffix("n't") {
                result[plain, default: 0] += 1
            }
        }
        return result
    }

    static let vietnameseNegations: Set<String> = ["không", "chẳng", "chả", "chưa", "đừng", "chớ"]
    static let englishNegations: Set<String> = [
        "not", "no", "never", "nor", "neither", "none", "nothing", "nobody", "cannot", "without",
    ]

    // MARK: - Riêng

    private mutating func remove(_ key: Key) {
        guard let entry = entries.removeValue(forKey: key) else { return }
        keysByID[entry.line.id] = nil
        active.remove(key)
    }

    /// Vượt ``Limits/maxLines``: bỏ dòng ít được dùng gần đây nhất, trừ dòng của trang hiện tại.
    private mutating func trim() {
        guard entries.count > limits.maxLines else { return }
        let removable = entries.filter { !active.contains($0.key) }
            .sorted { $0.value.touched < $1.value.touched }
        for (key, _) in removable.prefix(entries.count - limits.maxLines) {
            remove(key)
        }
        // Một trang có hơn ``Limits/maxLines`` dòng: bỏ cả dòng của trang kế, rồi dòng cuối của trang đang chiếu.
        if entries.count > limits.maxLines {
            let extra = entries.sorted { lhs, rhs in
                (lhs.value.priority, lhs.value.line.source) > (rhs.value.priority, rhs.value.line.source)
            }
            for (key, _) in extra.prefix(entries.count - limits.maxLines) {
                remove(key)
            }
        }
    }
}
