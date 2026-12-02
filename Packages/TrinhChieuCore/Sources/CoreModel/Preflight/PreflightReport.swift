import Foundation

/// Một điểm cần xem trước buổi nhóm (TD.8). Câu chữ tiếng Việt cho từng loại thuộc tầng App; lõi chỉ mang dữ liệu.
public struct PreflightFinding: Sendable, Hashable, Codable, Identifiable {
    /// Mức nặng: Biết thôi, Nên sửa, Chặn.
    public enum Severity: Int, Sendable, Codable, Comparable {
        case info
        case shouldFix
        case blocking

        public static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// Loại điểm cần xem. PR 2 (Mac) thêm các loại của nhóm Máy.
    public enum Kind: String, Sendable, Codable, CaseIterable {
        /// Mục trỏ tới bài hát hoặc bài trình chiếu không còn trong thư viện.
        case missingDocument
        /// Media (của mục, nhạc của mục, nền hay ảnh, video trong trang) không có trong thư viện.
        case missingMedia
        /// Media có bản ghi nhưng tệp trên đĩa thiếu hoặc 0 byte (ổ NAS chưa gắn).
        case missingMediaFile
        /// Mục Kinh Thánh dùng bản dịch chưa nhập.
        case missingTranslation
        /// Địa chỉ Kinh Thánh không phân giải được.
        case unresolvedReference
        /// Bài không có trang nào.
        case emptyPresentation
        /// Có trang mà mọi ô chữ đều rỗng.
        case emptyTextBox
        /// Mẫu trình bày mà mục hoặc bài trỏ tới không còn.
        case missingTheme
        /// Cảnh đầu ra mà một đầu ra đang dùng không còn.
        case missingLook
        /// Cảnh đầu ra đang dùng có vùng Nguồn vào mà máy này không có trong danh sách Nguồn bắt hình (TZ.4).
        case missingInput
        /// Thời lượng dự kiến cộng lại vượt giờ kết thúc dự kiến.
        case overPlannedTime
        /// Một phép kiểm quá thời hạn hoặc gặp lỗi: chưa kiểm được phần đó.
        case checkIncomplete
    }

    /// Ổn định qua các lần kiểm: loại, mục và đối tượng. Giao diện dùng để giữ trạng thái mở, đóng.
    public var id: String
    public var kind: Kind
    public var severity: Severity
    /// Mục chương trình, cho nút "Tới mục". `nil` là điểm chung (đầu ra, giờ).
    public var planItemID: UUID?
    /// Tên bài, đường dẫn tệp (giao diện hiện tên tệp), mã bản dịch: dữ liệu, không phải câu chữ giao diện.
    public var subject: String

    public init(kind: Kind, severity: Severity, planItemID: UUID? = nil, subject: String) {
        self.kind = kind
        self.severity = severity
        self.planItemID = planItemID
        self.subject = subject
        id = [kind.rawValue, planItemID?.uuidString ?? "-", subject].joined(separator: ":")
    }
}

/// Các điểm cùng loại, gộp thành một dòng mở ra được ("3 mục thiếu media").
public struct PreflightGroup: Sendable, Hashable {
    public var kind: PreflightFinding.Kind
    /// Mức nặng nhất trong nhóm.
    public var severity: PreflightFinding.Severity
    public var findings: [PreflightFinding]
}

/// Kết quả một lần kiểm tra trước buổi nhóm.
public struct PreflightReport: Sendable, Hashable, Codable {
    /// Đã sắp: mức nặng trước, rồi theo thứ tự mục trong chương trình, điểm chung cuối.
    public var findings: [PreflightFinding]
    public var checkedAt: Date
    public var itemCount: Int

    public init(findings: [PreflightFinding], checkedAt: Date, itemCount: Int) {
        self.findings = findings
        self.checkedAt = checkedAt
        self.itemCount = itemCount
    }

    /// Mức nặng nhất, `nil` khi sạch.
    public var worst: PreflightFinding.Severity? {
        findings.map(\.severity).max()
    }

    /// Gộp theo loại, theo thứ tự xuất hiện của loại trong danh sách đã sắp.
    public func grouped() -> [PreflightGroup] {
        var order: [PreflightFinding.Kind] = []
        var byKind: [PreflightFinding.Kind: [PreflightFinding]] = [:]
        for finding in findings {
            if byKind[finding.kind] == nil {
                order.append(finding.kind)
            }
            byKind[finding.kind, default: []].append(finding)
        }
        return order.map { kind in
            let members = byKind[kind] ?? []
            let severity = members.map(\.severity).max() ?? .info
            return PreflightGroup(kind: kind, severity: severity, findings: members)
        }
    }

    /// Sắp các điểm: mức nặng trước, rồi thứ tự mục trong chương trình (điểm chung sau cùng), rồi loại, rồi `id`.
    public static func sorted(_ findings: [PreflightFinding], itemOrder: [UUID: Int]) -> [PreflightFinding] {
        findings.sorted { lhs, rhs in
            if lhs.severity != rhs.severity {
                return lhs.severity > rhs.severity
            }
            let left = lhs.planItemID.flatMap { itemOrder[$0] } ?? Int.max
            let right = rhs.planItemID.flatMap { itemOrder[$0] } ?? Int.max
            if left != right {
                return left < right
            }
            if lhs.kind != rhs.kind {
                return lhs.kind.rawValue < rhs.kind.rawValue
            }
            return lhs.id < rhs.id
        }
    }
}
