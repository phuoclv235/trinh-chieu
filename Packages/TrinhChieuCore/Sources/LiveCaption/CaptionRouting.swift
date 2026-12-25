import CoreModel
import Foundation
import Scripture

// Nơi phụ đề hiện là `OutputTarget` của `CoreModel` (TB.1): `program`, `broadcast`, `stage`.

extension CaptionFrame {
    /// Khung phụ đề dạng `CoreModel` để đẩy vào lõi bằng `ShowCommand.updateCaptions`: mã ngôn ngữ tới chữ các dòng.
    public var snapshot: CaptionFrameSnapshot {
        var lines: [String: [String]] = [:]
        for (language, captionLines) in self.lines {
            lines[language.rawValue] = captionLines.map(\.text)
        }
        return CaptionFrameSnapshot(lines: lines)
    }
}

/// Khi lời gốc đã đúng ngôn ngữ đích: hiện lời gốc hay để trống.
public enum SameLanguagePolicy: String, Sendable, Codable {
    case showOriginal, hide
}

/// Với một đoạn lời gốc và ngôn ngữ đích: dịch máy, lấy Kinh Thánh, giữ nguyên, hay bỏ.
public enum CaptionPlan: Sendable, Hashable {
    case translate
    case scripture(ScriptureReference)
    case passthrough
    case skip
    /// Dùng bản dịch sẵn của dòng trang chiếu có mã này (TP.8): ``plan(for:target:policy:references:candidates:)``
    /// không trả giá trị này, ``CaptionSession`` đặt khi câu chính là một dòng của trang.
    case prepared(UUID)
}

/// Một câu Kinh Thánh vừa được nêu, kèm nguyên văn trong bản dịch của ngôn ngữ nguồn (TP.3 lấy từ `BibleStore`).
public struct ScriptureCandidate: Sendable, Hashable {
    public var reference: ScriptureReference
    /// Giây tính từ đầu phiên, cùng thang với ``TranscriptSegment/startTime``.
    public var spokenAt: TimeInterval
    /// Nguyên văn câu (hoặc đoạn) trong bản dịch nguồn.
    public var sourceText: String

    public init(reference: ScriptureReference, spokenAt: TimeInterval, sourceText: String) {
        self.reference = reference
        self.spokenAt = spokenAt
        self.sourceText = sourceText
    }
}

public enum CaptionRouting {
    /// Đoạn đọc câu Kinh Thánh phải bắt đầu trong khoảng này sau khi địa chỉ được nêu.
    public static let readingWindow: TimeInterval = 20
    /// Độ trùng âm tiết tối thiểu để coi đoạn là lời đọc nguyên văn.
    public static let readingOverlap = 0.7
    /// Đoạn quá ngắn ("A-men") không đủ để nhận là lời đọc Kinh Thánh.
    public static let minimumReadingWords = 4
    /// Nguyên văn dài hơn chừng này (cả chương, "Thi Thiên 23") không hiện một lần thành một khối chữ: các cụm đọc được
    /// dịch máy như thường (K1).
    public static let maxScriptureCharacters = 600
}

/// Chọn cách làm phụ đề cho một đoạn lời gốc và một ngôn ngữ đích.
///
/// - Lời gốc đã đúng ngôn ngữ đích: theo `policy` (giữ nguyên hoặc bỏ).
/// - Đoạn có nêu địa chỉ (`references` khác rỗng, "chúng ta mở Giăng 3:16"): dịch máy.
/// - Đoạn bắt đầu trong 20 giây sau khi một câu trong `candidates` được nêu và trùng âm tiết với nguyên văn câu đó
///   từ 70% trở lên: lấy nguyên văn Kinh Thánh.
/// - Còn lại: dịch máy.
public func plan(
    for segment: TranscriptSegment, target: CaptionLanguage, policy: SameLanguagePolicy,
    references: [SpokenReference], candidates: [ScriptureCandidate] = []
) -> CaptionPlan {
    if segment.language == target {
        return policy == .showOriginal ? .passthrough : .skip
    }
    guard references.isEmpty else { return .translate }
    let recent = candidates.filter { candidate in
        let elapsed = segment.startTime - candidate.spokenAt
        return elapsed >= 0 && elapsed <= CaptionRouting.readingWindow
    }
    let newestFirst = recent.sorted { $0.spokenAt > $1.spokenAt }
    let reading = newestFirst.first { candidate in
        syllableOverlap(segment.text, with: candidate.sourceText) >= CaptionRouting.readingOverlap
    }
    if let reading { return .scripture(reading.reference) }
    return .translate
}

/// Tỉ lệ âm tiết (từ, đã gộp dấu và bỏ dấu câu) của `text` có mặt trong `source`, tính cả số lần lặp.
///
/// Trả 0 khi `text` ít hơn ``CaptionRouting/minimumReadingWords`` từ.
public func syllableOverlap(_ text: String, with source: String) -> Double {
    let words = TextWords.split(text).map(\.key).filter { !$0.isEmpty }
    guard words.count >= CaptionRouting.minimumReadingWords else { return 0 }
    var available: [String: Int] = [:]
    for key in TextWords.split(source).map(\.key) where !key.isEmpty {
        available[key, default: 0] += 1
    }
    var matched = 0
    for word in words {
        if let count = available[word], count > 0 {
            available[word] = count - 1
            matched += 1
        }
    }
    return Double(matched) / Double(words.count)
}
