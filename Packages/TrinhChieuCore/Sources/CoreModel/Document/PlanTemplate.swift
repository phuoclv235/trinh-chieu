import Foundation

// Tệp nguy hiểm: định dạng tệp `plan-templates/<uuid>.json` (docs/dinh-dang-tep.md mục 11).

/// Chương trình mẫu: khung của một buổi nhóm (tiêu đề phần, ghi chú, thời lượng dự kiến, mục cố định) để mỗi tuần tạo
/// chương trình mới trong vài giây (TD.1). Không có ngày; không lẫn vào danh sách chương trình.
public struct PlanTemplate: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int
    public var id: UUID
    /// Tên mẫu, ví dụ "Chúa Nhật thường".
    public var name: String
    /// Giờ bắt đầu dự kiến dạng `HH:mm`, chép sang chương trình mới.
    public var plannedStart: String?
    public var items: [ServicePlanItem]

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, id: UUID = UUID(), name: String,
        plannedStart: String? = nil, items: [ServicePlanItem] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.plannedStart = plannedStart
        self.items = items
    }
}

extension PlanTemplate {
    /// Chữ của ghi chú giữ chỗ thay cho mục nội dung khi lưu mẫu không giữ nội dung.
    public enum Placeholder {
        public static let presentation = "Bài hát"
        public static let scripture = "Kinh Thánh"
        public static let media = "Video"
    }

    /// Mẫu từ một chương trình có sẵn. `keepContent == false`: chỉ giữ tiêu đề phần và ghi chú (kèm thời lượng);
    /// bài hát, Kinh Thánh, media bị thay bằng ghi chú giữ chỗ mang cùng thời lượng ("Bài hát", "Kinh Thánh", "Video").
    public init(from plan: ServicePlan, name: String, keepContent: Bool, id: UUID = UUID()) {
        let items = plan.items.map { item -> ServicePlanItem in
            guard !keepContent else {
                return item
            }
            let text: String
            switch item {
            case .header, .note:
                return item
            case .presentation:
                text = Placeholder.presentation
            case .scripture:
                text = Placeholder.scripture
            case .media:
                text = Placeholder.media
            }
            return .note(PlanNoteItem(id: item.id, text: text, plannedDuration: item.plannedDuration))
        }
        self.init(id: id, name: name, plannedStart: plan.plannedStart, items: items)
    }

    /// Chương trình mới từ mẫu. Mọi mục nhận mã mới (`makeID`), thứ tự và thời lượng giữ nguyên. Mục trỏ tới bộ trình
    /// chiếu hay media đã bị xoá vẫn được tạo (hiện "Không tìm thấy" như chương trình thường).
    public func makePlan(title: String, date: String, makeID: () -> UUID = UUID.init) -> ServicePlan {
        let planID = makeID()
        let planItems = self.items.map { $0.withID(makeID()) }
        return ServicePlan(id: planID, title: title, date: date, plannedStart: plannedStart, items: planItems)
    }

    /// Tên chương trình mặc định khi tạo từ mẫu: `"<tên mẫu> <dd/MM/yyyy>"`. `date` dạng `yyyy-MM-dd`; sai dạng thì
    /// ghi nguyên chuỗi.
    public func defaultTitle(date: String) -> String {
        let parts = date.split(separator: "-")
        guard parts.count == 3 else {
            return "\(name) \(date)"
        }
        return "\(name) \(parts[2])/\(parts[1])/\(parts[0])"
    }

    /// Ngày mặc định dạng `yyyy-MM-dd`: Chúa Nhật gần nhất tính từ `now` (hôm nay là Chúa Nhật thì là hôm nay), theo
    /// `calendar` (lịch Gregory, múi giờ của máy).
    public static func defaultDate(from now: Date, calendar: Calendar) -> String {
        let weekday = calendar.component(.weekday, from: now)
        // Lịch Gregory: 1 là Chúa Nhật.
        let days = (8 - weekday) % 7
        let sunday = calendar.date(byAdding: .day, value: days, to: now) ?? now
        let parts = calendar.dateComponents([.year, .month, .day], from: sunday)
        let year = parts.year ?? 0
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        return "\(year)-\(Self.twoDigits(month))-\(Self.twoDigits(day))"
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : String(value)
    }
}

// MARK: - Mẫu dựng sẵn

extension PlanTemplate {
    /// Ba mẫu dựng sẵn: chỉ có tiêu đề phần kèm thời lượng dự kiến (phút trong bảng, lưu bằng giây). Mã cố định băm từ
    /// `plan-template:builtin:<tên>`; nằm trong mã, không ghi ra đĩa. Thời lượng là giá trị khởi đầu, bạn sửa sau khi
    /// "Lưu thành mẫu".
    public static var builtIns: [PlanTemplate] {
        let regular: [(String, Double)] = [
            ("Chào mừng", 3), ("Ca ngợi và thờ phượng", 20), ("Cầu nguyện", 5), ("Đọc Kinh Thánh", 3),
            ("Dâng hiến", 5), ("Giảng luận", 35), ("Đáp ứng", 5), ("Thông báo", 5), ("Chúc phước", 2),
        ]
        var communion = regular
        if let sermon = communion.firstIndex(where: { $0.0 == "Giảng luận" }) {
            communion.insert(("Tiệc Thánh", 15), at: sermon + 1)
        }
        let christmas: [(String, Double)] = [
            ("Chào mừng", 5), ("Thánh ca Giáng Sinh", 25), ("Đọc Kinh Thánh", 5), ("Tiết mục đặc biệt", 20),
            ("Sứ điệp Giáng Sinh", 25), ("Mời gọi", 5), ("Chúc phước", 2),
        ]
        return [
            builtIn("Chúa Nhật thường", sections: regular),
            builtIn("Tiệc Thánh", sections: communion),
            builtIn("Giáng Sinh", sections: christmas),
        ]
    }

    /// Mã của một mẫu dựng sẵn theo tên.
    public static func builtInID(name: String) -> UUID {
        UUID(hashing: "plan-template:builtin:\(name)")
    }

    /// Mã thuộc một mẫu dựng sẵn.
    public static func isBuiltIn(_ id: UUID) -> Bool {
        builtIns.contains { $0.id == id }
    }

    private static func builtIn(_ name: String, sections: [(String, Double)]) -> PlanTemplate {
        let id = builtInID(name: name)
        let items = sections.enumerated().map { index, section in
            ServicePlanItem.header(
                PlanHeaderItem(
                    id: UUID(hashing: "plan-template:builtin:\(name):\(index)"), title: UIText.t(section.0),
                    plannedDuration: section.1 * 60))
        }
        // Mã băm từ tên tiếng Việt (giữ mã cũ); tên hiện theo ngôn ngữ giao diện (TQ.1).
        return PlanTemplate(id: id, name: UIText.t(name), items: items)
    }
}

extension ServicePlanItem {
    /// Cùng mục với mã khác.
    fileprivate func withID(_ id: UUID) -> ServicePlanItem {
        switch self {
        case .header(var item):
            item.id = id
            return .header(item)
        case .presentation(var item):
            item.id = id
            return .presentation(item)
        case .scripture(var item):
            item.id = id
            return .scripture(item)
        case .media(var item):
            item.id = id
            return .media(item)
        case .note(var item):
            item.id = id
            return .note(item)
        }
    }
}
