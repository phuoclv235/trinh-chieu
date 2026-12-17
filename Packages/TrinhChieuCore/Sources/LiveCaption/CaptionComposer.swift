import Foundation

/// Bố cục và nhịp của phụ đề.
public struct CaptionLayout: Sendable, Hashable, Codable {
    public var maxLines = 2
    /// Ngân sách ký tự mỗi dòng; `RenderEngine` vẫn co chữ thật.
    public var maxCharactersPerLine = 42
    public var minimumLineDuration: TimeInterval = 1.5
    public var clearAfterSilence: TimeInterval = 6
    /// "Giữ dòng lại" 0...5 giây trước khi lên màn, để người trực kịp chặn.
    public var holdBeforeShow: TimeInterval = 0
    public var minimumConfidence = 0.5

    /// Hàng đợi dài hơn số dòng này thì rút thời gian hiện tối thiểu xuống ``fastLineDuration``.
    public static let backlogThreshold = 3
    public static let fastLineDuration: TimeInterval = 0.8

    public init(
        maxLines: Int = 2, maxCharactersPerLine: Int = 42, minimumLineDuration: TimeInterval = 1.5,
        clearAfterSilence: TimeInterval = 6, holdBeforeShow: TimeInterval = 0, minimumConfidence: Double = 0.5
    ) {
        self.maxLines = maxLines
        self.maxCharactersPerLine = maxCharactersPerLine
        self.minimumLineDuration = minimumLineDuration
        self.clearAfterSilence = clearAfterSilence
        self.holdBeforeShow = min(max(holdBeforeShow, 0), 5)
        self.minimumConfidence = minimumConfidence
    }

    /// Dòng có độ tin cậy dưới ngưỡng: không vào khung, chỉ hiện mờ ở màn điều khiển.
    public func isBelowConfidence(_ line: CaptionLine) -> Bool {
        guard let confidence = line.confidence else { return false }
        return confidence < minimumConfidence
    }
}

/// Biến các dòng đã chốt và bản dịch thành ``CaptionFrame``. Thuần: nhận thời gian qua tham số, không đọc đồng hồ.
///
/// Quy tắc:
/// 1. Chỉ dòng đã chốt mới vào khung (người gọi không đưa bản nháp vào). Dòng đã vào khung không bao giờ đổi chữ,
///    trừ khi phiên sửa tại chỗ bằng ``replace(lineID:language:text:)`` (lớp chốt sớm TP.3b báo cụm đã chốt bị bộ
///    nhận dạng đổi nhiều); chỉ bị đẩy lên rồi rời khung.
/// 2. Dòng dài hơn ngân sách được tách (``CaptionLineSplitter``). Phần đầu giữ `id` của dòng gốc; các phần sau có
///    `id` suy ra tất định từ `id` gốc và số thứ tự phần.
/// 3. Dòng mới đẩy dòng cũ lên; quá `maxLines` thì dòng cũ nhất rời khung, nhưng không trước khi đã hiện đủ
///    `minimumLineDuration` (dòng mới chờ trong hàng đợi).
/// 4. Hàng đợi dài quá 3 dòng: thời gian hiện tối thiểu còn 0,8 giây cho tới khi hàng đợi về 1.
/// 5. Sau `clearAfterSilence` không có dòng mới lên khung: khung rỗng.
/// 6. Dòng có `confidence` dưới ngưỡng: không vào khung, vẫn trả trong ``pending(at:)``.
/// 7. Mỗi ngôn ngữ một hàng đợi độc lập.
public struct CaptionComposer: Sendable {
    public private(set) var layout: CaptionLayout
    private let splitter: CaptionLineSplitter
    private var tracks: [CaptionLanguage: Track] = [:]
    private var blocked = Set<UUID>()

    struct Entry: Sendable {
        var line: CaptionLine
        var parentID: UUID
        /// Lúc được thêm (dòng tin cậy thấp) hoặc lúc hết thời gian giữ lại (dòng thường).
        var time: Date
    }

    struct Track: Sendable {
        var held: [Entry] = []
        var queue: [Entry] = []
        var shown: [Entry] = []
        var unsure: [Entry] = []
        var lastShownAt: Date?
        var isCatchingUp = false
    }

    public init(layout: CaptionLayout = CaptionLayout(), glossary: Glossary = .standard) {
        self.layout = layout
        self.splitter = CaptionLineSplitter(budget: layout.maxCharactersPerLine, glossary: glossary)
    }

    public mutating func add(_ line: CaptionLine, language: CaptionLanguage, at now: Date) {
        guard !blocked.contains(line.id) else { return }
        var track = tracks[language] ?? Track()
        if layout.isBelowConfidence(line) {
            track.unsure.append(Entry(line: line, parentID: line.id, time: now))
        } else {
            let showAt = now.addingTimeInterval(layout.holdBeforeShow)
            for (index, text) in splitter.split(line.text, language: language).enumerated() {
                var part = line
                part.id = Self.partID(line.id, index: index)
                part.text = text
                track.held.append(Entry(line: part, parentID: line.id, time: showAt))
            }
        }
        tracks[language] = track
    }

    /// Người trực chặn một dòng (theo `id` dòng gốc hoặc `id` một phần): dòng không lên màn, hoặc rời màn ngay.
    public mutating func block(lineID: UUID) {
        blocked.insert(lineID)
        for language in Array(tracks.keys) {
            guard var track = tracks[language] else { continue }
            let keep: (Entry) -> Bool = { $0.line.id != lineID && $0.parentID != lineID }
            track.held.removeAll { !keep($0) }
            track.queue.removeAll { !keep($0) }
            track.shown.removeAll { !keep($0) }
            track.unsure.removeAll { !keep($0) }
            tracks[language] = track
        }
    }

    public mutating func clear() {
        tracks = [:]
    }

    /// Dòng gốc `lineID` (hoặc một phần của nó) còn trong khung, hàng đợi hay đang giữ lại ở `language`.
    public func contains(lineID: UUID, language: CaptionLanguage) -> Bool {
        guard let track = tracks[language] else { return false }
        return [track.held, track.queue, track.shown, track.unsure].contains { entries in
            entries.contains { $0.parentID == lineID || $0.line.id == lineID }
        }
    }

    /// Nguồn của dòng gốc `lineID` ở `language`, nếu còn.
    public func origin(of lineID: UUID, language: CaptionLanguage) -> CaptionOrigin? {
        guard let track = tracks[language] else { return nil }
        for entries in [track.shown, track.queue, track.held, track.unsure] {
            if let entry = entries.first(where: { $0.parentID == lineID }) { return entry.line.origin }
        }
        return nil
    }

    /// Thay chữ của dòng gốc `lineID` ở `language` tại chỗ: giữ vị trí, thời điểm và số phần đang chiếm trong khung
    /// (chữ mới tách lại theo ngân sách; nhiều phần hơn thì phần dư gộp vào phần cuối, ít hơn thì bỏ phần thừa).
    /// Chữ rỗng: dòng rời khung như bị chặn. Trả `false` khi dòng không còn.
    @discardableResult
    public mutating func replace(lineID: UUID, language: CaptionLanguage, text: String) -> Bool {
        guard var track = tracks[language], contains(lineID: lineID, language: language) else { return false }
        let parts = splitter.split(text, language: language)
        guard !parts.isEmpty else {
            let keep: (Entry) -> Bool = { $0.parentID != lineID }
            track.held.removeAll { !keep($0) }
            track.queue.removeAll { !keep($0) }
            track.shown.removeAll { !keep($0) }
            track.unsure.removeAll { !keep($0) }
            tracks[language] = track
            return true
        }
        // Các phần của một dòng nối nhau qua các danh sách theo thứ tự đã lên khung, đang chờ, đang giữ: chia chữ mới
        // một lượt trên cả ba để phần trên màn và phần đang chờ không lặp chữ.
        let count = [track.shown, track.queue, track.held].reduce(0) { total, entries in
            total + entries.filter { $0.parentID == lineID }.count
        }
        var texts = ArraySlice(parts.prefix(count))
        if parts.count > count, count > 0 {
            texts[texts.endIndex - 1] = parts[(count - 1)...].joined(separator: " ")
        }
        track.shown = Self.replacing(track.shown, lineID: lineID, texts: &texts)
        track.queue = Self.replacing(track.queue, lineID: lineID, texts: &texts)
        track.held = Self.replacing(track.held, lineID: lineID, texts: &texts)
        var whole = ArraySlice([parts.joined(separator: " ")])
        track.unsure = Self.replacing(track.unsure, lineID: lineID, texts: &whole)
        tracks[language] = track
        return true
    }

    /// Thay các phần của `lineID` trong một danh sách bằng chữ lấy dần từ đầu `texts`; hết chữ thì bỏ phần thừa.
    private static func replacing(_ entries: [Entry], lineID: UUID, texts: inout ArraySlice<String>) -> [Entry] {
        var result = [Entry]()
        result.reserveCapacity(entries.count)
        for var entry in entries {
            guard entry.parentID == lineID else {
                result.append(entry)
                continue
            }
            guard let text = texts.popFirst() else { continue }
            entry.line.text = text
            result.append(entry)
        }
        return result
    }

    /// Khung tại `now`. Gọi mỗi nhịp: áp giữ lại, cuộn, xoá khi lặng.
    public mutating func frame(at now: Date) -> CaptionFrame {
        var frame = CaptionFrame()
        for language in Array(tracks.keys) {
            guard var track = tracks[language] else { continue }
            advance(&track, now: now)
            tracks[language] = track
            if !track.shown.isEmpty {
                frame.lines[language] = track.shown.map(\.line)
            }
        }
        return frame
    }

    /// Dòng chưa lên khung cho màn điều khiển: dòng đang bị giữ lại, và dòng tin cậy thấp (nhận ra bằng
    /// ``CaptionLayout/isBelowConfidence(_:)``) trong `clearAfterSilence` gần nhất.
    public func pending(at now: Date) -> [CaptionLanguage: [CaptionLine]] {
        var result: [CaptionLanguage: [CaptionLine]] = [:]
        for (language, track) in tracks {
            let held = track.held.filter { $0.time > now }
            let unsure = track.unsure.filter { Self.elapsed(from: $0.time, to: now) < layout.clearAfterSilence }
            let lines = (held + unsure).map(\.line)
            if !lines.isEmpty { result[language] = lines }
        }
        return result
    }

    // MARK: - Nội bộ

    private func advance(_ track: inout Track, now: Date) {
        while let first = track.held.first, first.time <= now {
            track.queue.append(track.held.removeFirst())
        }
        track.unsure.removeAll { Self.elapsed(from: $0.time, to: now) >= layout.clearAfterSilence }

        if track.queue.count > CaptionLayout.backlogThreshold {
            track.isCatchingUp = true
        } else if track.queue.count <= 1 {
            track.isCatchingUp = false
        }
        let normal = layout.minimumLineDuration
        let minimum = track.isCatchingUp ? min(normal, CaptionLayout.fastLineDuration) : normal

        while !track.queue.isEmpty {
            if track.shown.count >= max(layout.maxLines, 1) {
                guard let oldest = track.shown.first, Self.elapsed(from: oldest.time, to: now) >= minimum else { break }
                track.shown.removeFirst()
            }
            var entry = track.queue.removeFirst()
            entry.time = now
            track.shown.append(entry)
            track.lastShownAt = now
        }

        if track.queue.isEmpty, track.held.isEmpty, let last = track.lastShownAt,
            Self.elapsed(from: last, to: now) >= layout.clearAfterSilence
        {
            track.shown.removeAll()
        }
    }

    /// Thời gian đã trôi, cộng 1 micro giây: `Date` ở mốc thời gian thật chỉ chính xác tới khoảng 0,1 micro giây, nên
    /// "đã hiện đủ 0,8 giây" không được hụt vì sai số làm tròn.
    static func elapsed(from start: Date, to now: Date) -> TimeInterval {
        now.timeIntervalSince(start) + 0.000_001
    }

    /// Câu gốc của một dòng phụ đề (TA.3): dòng mang đúng `id` câu gốc, hoặc là phần tách thứ 1 đến
    /// `maxParts` của nó. `nil` khi không câu nào trong `candidates` khớp.
    public static func unitID(ofLine lineID: UUID, candidates: some Sequence<UUID>, maxParts: Int = 32) -> UUID? {
        for candidate in candidates {
            if candidate == lineID { return candidate }
            for index in 1...max(1, maxParts) where partID(candidate, index: index) == lineID {
                return candidate
            }
        }
        return nil
    }

    /// `id` của phần thứ `index` khi tách dòng: phần 0 giữ nguyên, phần sau suy ra tất định.
    static func partID(_ id: UUID, index: Int) -> UUID {
        guard index > 0 else { return id }
        var bytes = id.uuid
        bytes.14 ^= 0x5A
        bytes.15 = bytes.15 &+ UInt8(truncatingIfNeeded: index)
        return UUID(uuid: bytes)
    }
}
