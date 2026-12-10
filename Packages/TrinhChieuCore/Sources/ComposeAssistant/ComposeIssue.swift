import Foundation

/// Giới hạn đầu vào của trợ lý soạn (TA.2 mục 4.2). Nhờ các giới hạn này, mỗi lần soạn chỉ mất vài mili giây.
public enum ComposeLimits {
    /// Quá thì chỉ xét phần đầu, có cảnh báo `truncated`.
    public static let maxCharacters = 20_000
    /// Quá thì chỉ xét các dòng đầu, có cảnh báo `truncated`.
    public static let maxLines = 600
    /// Dòng dài hơn bị cắt ở đây, có cảnh báo `lineCut`.
    public static let maxLineCharacters = 400
    /// Số bài tối đa đưa vào `SongCatalog`.
    public static let maxSongCatalog = 20_000
}

/// Một điều trợ lý soạn báo cho bạn: chỗ đã bỏ, đã ngắt, chưa chắc, chưa khớp.
public struct ComposeIssue: Sendable, Hashable, Codable {
    public enum Severity: String, Sendable, Codable {
        case info, warning
    }

    public enum Code: String, Sendable, Codable {
        case empty, truncated, lineCut, junkRemoved, chordsRemoved, repeatMarkRemoved
        case longLineBroken, pageOverBudget, noSections, translationMismatch, unknownOrderName
        case songUncertain, songUnmatched, scriptureUnmatched, scriptureAmbiguous, timeUnreadable, unknownLine
        /// Lớp AI (PR 4) đã sắp lại bản nháp.
        case aiArranged
    }

    public var code: Code
    public var severity: Severity
    /// Dòng của văn bản bạn dán, đếm từ 1; `nil` khi áp cho cả văn bản.
    public var line: Int?
    /// Tiếng Việt, xưng "Hệ thống" và "bạn".
    public var message: String

    public init(code: Code, severity: Severity, line: Int?, message: String) {
        self.code = code
        self.severity = severity
        self.line = line
        self.message = message
    }

    static func info(_ code: Code, line: Int?, _ message: String) -> ComposeIssue {
        ComposeIssue(code: code, severity: .info, line: line, message: message)
    }

    static func warning(_ code: Code, line: Int?, _ message: String) -> ComposeIssue {
        ComposeIssue(code: code, severity: .warning, line: line, message: message)
    }

    /// Xếp theo dòng (cảnh báo cho cả văn bản đứng đầu), giữ thứ tự thêm vào khi cùng dòng.
    static func sorted(_ issues: [ComposeIssue]) -> [ComposeIssue] {
        issues.enumerated().sorted { lhs, rhs in
            let left = lhs.element.line ?? 0
            let right = rhs.element.line ?? 0
            if left != right { return left < right }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}
