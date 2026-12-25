import CoreModel
import Foundation

/// Một dòng của Bản chép buổi nhóm (TA.3). Mỗi dòng một đối tượng JSON trong tệp `.jsonl` cạnh tệp lời `.txt`.
public struct TranscriptEntry: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable {
        case header, source, translation, mark
        /// Bản nháp nhận dạng có mốc giờ (TA.7), chỉ ghi khi bật công tắc gỡ lỗi để đo bộ dò theo lời hát. Bộ xuất bỏ
        /// qua. `unitID` là mã đoạn nhận dạng (bản nháp dài dần của cùng đoạn cùng mã).
        case partial
    }

    public var kind: Kind
    /// Giờ máy lúc ghi.
    public var at: Date
    /// Lúc bắt đầu nói (`source`) hoặc lúc dòng dịch lên màn (`translation`).
    public var start: Date?
    /// `source`: lúc hết câu; `translation`: `nil`, bộ xuất tự tính.
    public var end: Date?
    public var language: CaptionLanguage?
    public var text: String
    /// Câu gốc; dòng dịch mang mã câu gốc nó dịch khi biết.
    public var unitID: UUID?
    /// `CaptionLine.id`: dòng sửa lại (cùng mã) thay dòng cũ.
    public var lineID: UUID?
    /// Người nói (TA.4); thiếu là không biết.
    public var speaker: String?
    /// Với `mark`: "Người nói mới", "Tạm dừng", "Tiếp tục", "Đổi chiều"; với `header`: phiên bản.
    public var note: String?

    public init(
        kind: Kind, at: Date, start: Date? = nil, end: Date? = nil, language: CaptionLanguage? = nil, text: String,
        unitID: UUID? = nil, lineID: UUID? = nil, speaker: String? = nil, note: String? = nil
    ) {
        self.kind = kind
        self.at = at
        self.start = start
        self.end = end
        self.language = language
        self.text = text
        self.unitID = unitID
        self.lineID = lineID
        self.speaker = speaker
        self.note = note
    }

    /// Mốc dùng để sắp: `start` nếu có, không thì `at`.
    public var time: Date { start ?? at }

    public static let pauseNote = UIText.t("Tạm dừng")
    /// Dòng đánh dấu có phải "Tạm dừng" không, ở bất kỳ ngôn ngữ giao diện nào lúc ghi (P11, dò lỗi 25/12): ghi chú lưu
    /// bằng chữ đã dịch, nên bản chép ghi khi app tiếng Anh mà xuất lúc app tiếng Việt vẫn phải nhận ra mốc tạm dừng.
    public static func isPauseNote(_ note: String?) -> Bool {
        guard let note else { return false }
        return note == pauseNote || note == "Tạm dừng" || note == "Pause"
    }
    public static let resumeNote = UIText.t("Tiếp tục")
    public static let newSpeakerNote = UIText.t("Người nói mới")
    public static let directionNote = UIText.t("Đổi chiều")
}

/// Bản chép đã đọc từ tệp `.jsonl`.
public struct TranscriptDocument: Sendable, Hashable {
    /// Dòng đầu: hướng dịch, phiên bản.
    public var header: TranscriptEntry?
    /// Đã sắp theo ``TranscriptEntry/time``, ổn định; dòng cùng `lineID` chỉ còn bản sau.
    public var entries: [TranscriptEntry]
    /// Số dòng hỏng, cắt cụt hay vượt trần bị bỏ.
    public var skipped: Int
    /// Ngôn ngữ theo thứ tự xuất hiện.
    public var languages: [CaptionLanguage]

    public init(
        header: TranscriptEntry? = nil, entries: [TranscriptEntry] = [], skipped: Int = 0,
        languages: [CaptionLanguage] = []
    ) {
        self.header = header
        self.entries = entries
        self.skipped = skipped
        self.languages = languages
    }
}

/// Mã hoá và đọc dòng của Bản chép buổi nhóm.
public enum TranscriptCoding {
    public static let version = 1
    /// Trần số dòng khi đọc (buổi 3 giờ khoảng 20 000 dòng).
    public static let defaultMaxEntries = 200_000

    /// Một dòng JSON kết thúc bằng `\n`; khoá sắp theo bảng chữ cái; ngày ISO 8601 giờ UTC có mili giây.
    public static func encodeLine(_ entry: TranscriptEntry) -> Data {
        guard var data = try? encoder.encode(entry) else { return Data() }
        data.append(0x0A)
        return data
    }

    /// Đọc khoan dung: dòng hỏng, dòng cắt cụt ở cuối tệp, dòng không phải UTF-8 đều bỏ qua và đếm vào `skipped`.
    public static func decode(_ data: Data, maxEntries: Int = defaultMaxEntries) -> TranscriptDocument {
        var document = TranscriptDocument()
        var raw: [TranscriptEntry] = []
        let decoder = makeDecoder()
        var lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)
            .filter { !$0.allSatisfy { $0 == 0x20 || $0 == 0x0D || $0 == 0x09 } }
        if lines.count > maxEntries {
            document.skipped += lines.count - maxEntries
            lines.removeLast(lines.count - maxEntries)
        }
        // Đường nhanh: cả tệp lành thì giải mã một lần như mảng JSON; hỏng thì đọc từng dòng.
        var decoded: [TranscriptEntry]?
        if !lines.isEmpty {
            var joined = Data([UInt8(ascii: "[")])
            joined.reserveCapacity(data.count + lines.count + 2)
            for (index, line) in lines.enumerated() {
                if index > 0 { joined.append(UInt8(ascii: ",")) }
                joined.append(contentsOf: line)
            }
            joined.append(UInt8(ascii: "]"))
            decoded = try? decoder.decode([TranscriptEntry].self, from: joined)
        }
        let all: [TranscriptEntry] =
            decoded
            ?? lines.compactMap { line in
                if let entry = try? decoder.decode(TranscriptEntry.self, from: Data(line)) { return entry }
                document.skipped += 1
                return nil
            }
        for entry in all {
            if entry.kind == .header {
                if document.header == nil { document.header = entry }
                continue
            }
            raw.append(entry)
        }
        // Dòng cùng lineID: bản sau thay bản trước, giữ chỗ của bản trước.
        var positions: [UUID: Int] = [:]
        var merged: [TranscriptEntry] = []
        merged.reserveCapacity(raw.count)
        for entry in raw {
            if let lineID = entry.lineID, let index = positions[lineID] {
                var replacement = entry
                replacement.start = replacement.start ?? merged[index].start
                replacement.unitID = replacement.unitID ?? merged[index].unitID
                merged[index] = replacement
            } else {
                if let lineID = entry.lineID { positions[lineID] = merged.count }
                merged.append(entry)
            }
        }
        document.entries = merged.enumerated()
            .sorted { $0.element.time == $1.element.time ? $0.offset < $1.offset : $0.element.time < $1.element.time }
            .map(\.element)
        var seen: Set<CaptionLanguage> = []
        for entry in document.entries {
            if let language = entry.language, seen.insert(language).inserted { document.languages.append(language) }
        }
        return document
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(isoString(date))
        }
        return encoder
    }()

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = parseISO(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Ngày sai")
            }
            return date
        }
        return decoder
    }

    /// `2026-12-20T02:15:30.125Z`. Tính lịch tay (thuật toán ngày dân dụng), không qua `Calendar` cho nhanh.
    static func isoString(_ date: Date) -> String {
        let millis = Int64((date.timeIntervalSince1970 * 1_000).rounded(.down))
        let totalSeconds = floorDiv(millis, 1_000)
        let fraction = Int(millis - totalSeconds * 1_000)
        let days = floorDiv(totalSeconds, 86_400)
        let secondOfDay = Int(totalSeconds - days * 86_400)
        let (year, month, day) = civil(fromDays: days)
        return String(
            format: "%04lld-%02d-%02dT%02d:%02d:%02d.%03dZ", year, month, day, secondOfDay / 3_600,
            secondOfDay / 60 % 60, secondOfDay % 60, fraction)
    }

    static func parseISO(_ text: String) -> Date? {
        var utf8 = text.utf8
        return utf8.withContiguousStorageIfAvailable { parseISO(bytes: $0) }
            ?? {
                let copy = Array(utf8)
                utf8 = text.utf8
                return copy.withUnsafeBufferPointer { parseISO(bytes: $0) }
            }()
    }

    private static func parseISO(bytes: UnsafeBufferPointer<UInt8>) -> Date? {
        guard bytes.count >= 20, bytes.count <= 40, bytes[bytes.count - 1] == UInt8(ascii: "Z") else { return nil }
        func number(_ lower: Int, _ upper: Int) -> Int? {
            var value = 0
            for index in lower..<upper {
                let byte = bytes[index]
                guard byte >= 48, byte <= 57 else { return nil }
                value = value * 10 + Int(byte - 48)
            }
            return value
        }
        guard let year = number(0, 4), let month = number(5, 7), let day = number(8, 10),
            let hour = number(11, 13), let minute = number(14, 16), let second = number(17, 19),
            (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60, second < 61
        else { return nil }
        var millis = 0.0
        if bytes.count > 20, bytes[19] == UInt8(ascii: ".") {
            let digits = bytes.count - 21
            guard digits >= 1, digits <= 9, let value = number(20, 20 + digits) else { return nil }
            millis = Double(value) / pow(10, Double(digits)) * 1_000
        }
        let days = daysFromCivil(Int64(year), month, day)
        let seconds = Double(days * 86_400) + Double(hour * 3_600 + minute * 60 + second)
        return Date(timeIntervalSince1970: seconds + millis.rounded() / 1_000)
    }

    /// Số ngày từ 1970-01-01 (H. Hinnant).
    static func daysFromCivil(_ year: Int64, _ month: Int, _ day: Int) -> Int64 {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let m = Int64(month)
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + Int64(day) - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func civil(fromDays days: Int64) -> (Int64, Int, Int) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let day = Int(doy - (153 * mp + 2) / 5 + 1)
        let month = Int(mp < 10 ? mp + 3 : mp - 9)
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }

    private static func floorDiv(_ value: Int64, _ divisor: Int64) -> Int64 {
        let quotient = value / divisor
        return (value % divisor != 0 && (value < 0) != (divisor < 0)) ? quotient - 1 : quotient
    }
}
