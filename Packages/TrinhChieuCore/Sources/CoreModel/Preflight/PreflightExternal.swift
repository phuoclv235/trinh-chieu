import Foundation

/// Một dòng kết quả do phần khác của Hệ thống kiểm (TM.18: phòng phụ, xét ở `NodeSync`) đưa vào Kiểm tra trước buổi nhóm.
/// Kiểu trung gian thuần để `CoreModel` không phụ thuộc phần đó; chữ đã là tiếng Việt, sẵn để hiện.
public struct PreflightExternalFinding: Sendable, Hashable {
    /// Tên thứ được kiểm (tên máy con của phòng phụ).
    public var source: String
    /// Vị trí trong bảng kiểm, để các dòng giữ thứ tự cố định.
    public var order: Int
    public var title: String
    public var detail: String
    public var severity: PreflightFinding.Severity

    public init(source: String, order: Int, title: String, detail: String, severity: PreflightFinding.Severity) {
        self.source = source
        self.order = order
        self.title = title
        self.detail = detail
        self.severity = severity
    }

    /// `subject` là `<tên>\u{1F}<thứ tự hai chữ số>\u{1F}<tên dòng>\u{1F}<kết quả>`.
    public func finding(_ kind: PreflightFinding.Kind) -> PreflightFinding {
        let index = min(max(order, 0), 99)
        let place = index < 10 ? "0\(index)" : "\(index)"
        let parts = [source, place, title, detail].map { $0.replacingOccurrences(of: "\u{1F}", with: " ") }
        return PreflightFinding(kind: kind, severity: severity, subject: parts.joined(separator: "\u{1F}"))
    }

    /// Đọc lại từ `subject`; thiếu phần nào thì phần đó rỗng.
    public init(_ finding: PreflightFinding) {
        let parts = finding.subject.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
        func part(_ index: Int) -> String { parts.indices.contains(index) ? parts[index] : "" }
        self.init(
            source: part(0), order: Int(part(1)) ?? 0, title: part(2), detail: part(3), severity: finding.severity)
    }
}
