import CoreModel
import Foundation

/// Tiến độ chép media khi nhập gói mang đi (hộp Mở gói, G2).
public struct BundleImportProgress: Sendable, Hashable {
    public var copiedFiles: Int
    public var totalFiles: Int
    public var copiedBytes: Int
    public var totalBytes: Int

    public init(copiedFiles: Int, totalFiles: Int, copiedBytes: Int, totalBytes: Int) {
        self.copiedFiles = copiedFiles
        self.totalFiles = totalFiles
        self.copiedBytes = copiedBytes
        self.totalBytes = totalBytes
    }

    /// Phần đã xong, 0 đến 1; tính theo dung lượng, gói không có số dung lượng thì theo số tệp.
    public var fraction: Double {
        if totalBytes > 0 { return min(1, Double(copiedBytes) / Double(totalBytes)) }
        return totalFiles > 0 ? min(1, Double(copiedFiles) / Double(totalFiles)) : 1
    }

    /// "Đang chép media 2 / 5 · 0,4 / 1,1 GB".
    public var text: String {
        var line = UIText.s("Đang chép media %@ / %@", "\(copiedFiles)", "\(totalFiles)")
        if totalBytes > 0 {
            // "0,4 / 1,1 GB": số đã chép theo đơn vị của tổng, chỉ ghi đơn vị một lần.
            let copied = BundleImportSummary.size(copiedBytes, unitOf: totalBytes).split(separator: " ").first ?? ""
            line += " · \(copied) / \(BundleImportSummary.size(totalBytes))"
        }
        return line
    }
}

/// Kết quả `LibraryStore.importBundle`: những gì đã thêm, sao, thay, bỏ qua.
public struct BundleImportOutcome: Sendable, Hashable {
    /// Mã các tài liệu đã ghi vào thư viện (mã mới với bản "Giữ cả hai").
    public var importedIDs: Set<UUID>
    /// Mã trong gói → mã mới của bản "(bản sao)".
    public var copies: [UUID: UUID]
    /// Tài liệu thư viện đã thay (bản cũ vào thùng rác), theo mã trong gói.
    public var replacedIDs: Set<UUID>
    /// Mục trùng người trực chọn Bỏ qua.
    public var skippedIDs: Set<UUID>
    /// Tài liệu giống hệt thư viện, không ghi lại.
    public var unchangedCount: Int
    /// Số tệp media đã chép vào thư viện.
    public var copiedMediaCount: Int
    /// Chương trình của gói chương trình, theo mã trong thư viện sau khi nhập (mã mới nếu giữ cả hai).
    public var planID: UUID?

    public init(
        importedIDs: Set<UUID>, copies: [UUID: UUID], replacedIDs: Set<UUID>, skippedIDs: Set<UUID>,
        unchangedCount: Int, copiedMediaCount: Int, planID: UUID?
    ) {
        self.importedIDs = importedIDs
        self.copies = copies
        self.replacedIDs = replacedIDs
        self.skippedIDs = skippedIDs
        self.unchangedCount = unchangedCount
        self.copiedMediaCount = copiedMediaCount
        self.planID = planID
    }
}

/// Chữ và số của hộp "Mở gói mang đi" (G2, mẫu `design/bundle-open.html` phương án A, Phuoc chọn 2026-12-23): ba ô
/// số, danh sách sẽ thêm, mục trùng chọn từng dòng (mặc định Giữ cả hai), dòng media, bản Kinh Thánh thiếu, câu
/// tóm tắt chân hộp và câu báo sau khi nhập. Thuần, không đọc đĩa.
public struct BundleImportSummary: Sendable, Hashable {
    /// Một dòng của danh sách "Sẽ thêm" hay "Trùng, khác nội dung".
    public struct Row: Sendable, Hashable, Identifiable {
        public var id: UUID
        public var kind: LibraryDocumentKind
        /// Bộ trình chiếu: bài hát hay không, để chọn biểu tượng.
        public var isSong: Bool
        public var title: String
        public var detail: String
    }

    public let inspection: BundleInspection
    public let additions: [Row]
    public let conflicts: [Row]

    public init(_ inspection: BundleInspection) {
        self.inspection = inspection
        let conflictIDs = Set(inspection.conflicts.map(\.id))
        var rows: [Row] = []
        var conflictRows: [UUID: Row] = [:]
        func place(_ row: Row) {
            if conflictIDs.contains(row.id) {
                conflictRows[row.id] = row
            } else if !inspection.unchangedIDs.contains(row.id) {
                rows.append(row)
            }
        }
        for plan in inspection.plans {
            place(
                Row(
                    id: plan.id, kind: .plan, isSong: false, title: plan.title,
                    detail: UIText.s("Chương trình · %@ mục", "\(plan.items.count)")))
        }
        for presentation in inspection.presentations {
            let pages = presentation.groups.reduce(0) { $0 + $1.slides.count }
            place(
                Row(
                    id: presentation.id, kind: .presentation, isSong: presentation.kind == .song,
                    title: presentation.title, detail: "\(Self.label(presentation)) · \(pages) trang"))
        }
        for theme in inspection.themes {
            place(Row(id: theme.id, kind: .theme, isSong: false, title: theme.name, detail: UIText.t("Mẫu trình bày")))
        }
        for look in inspection.looks {
            place(Row(id: look.id, kind: .look, isSong: false, title: look.name, detail: UIText.t("Cảnh đầu ra")))
        }
        additions = rows
        conflicts = inspection.conflicts.map { conflict in
            var row =
                conflictRows[conflict.id]
                ?? Row(id: conflict.id, kind: conflict.kind, isSong: false, title: conflict.bundleTitle, detail: "")
            let kindName = row.detail.split(separator: "·").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            let prefix = kindName.isEmpty ? Self.kindName(conflict.kind) : kindName
            row.detail =
                conflict.libraryTitle == conflict.bundleTitle
                ? UIText.s("%@ · cùng tên, khác nội dung", "\(prefix)")
                : UIText.s("%@ · thư viện đang có “%@”", "\(prefix)", "\(conflict.libraryTitle)")
            return row
        }
    }

    // MARK: - Đầu hộp

    /// "Chương trình buổi nhóm · tạo 26/12/2026 21:40 · 14 mục, 14 tệp media".
    public func subtitle(timeZone: TimeZone = .current) -> String {
        let kind = inspection.manifest.kind == .plan ? UIText.t("Chương trình buổi nhóm") : UIText.t("Bộ trình chiếu")
        let documents =
            inspection.plans.count + inspection.presentations.count + inspection.themes.count
            + inspection.looks.count
        return UIText.s(
            "%@ · tạo %@ · %@ mục, ", "\(kind)", "\(Self.stamp(inspection.manifest.createdAt, timeZone: timeZone))",
            "\(documents)")
            + UIText.s("%@ tệp media", "\(inspection.media.count)")
    }

    // MARK: - Ba ô số

    public var addCount: Int { additions.count }
    public var unchangedCount: Int { inspection.unchangedIDs.count }
    public var conflictCount: Int { conflicts.count }

    /// Dòng nhỏ dưới ô "Sẽ thêm": "1 chương trình, 3 bộ, 1 mẫu".
    public var addBreakdown: String {
        guard !additions.isEmpty else { return UIText.t("Không có mục mới") }
        let parts: [(LibraryDocumentKind, String)] = [
            (.plan, UIText.t("chương trình")), (.presentation, UIText.t("bộ")), (.theme, UIText.t("mẫu")),
            (.look, UIText.t("cảnh")),
        ]
        return parts.compactMap { kind, name in
            let count = additions.filter { $0.kind == kind }.count
            return count > 0 ? "\(count) \(name)" : nil
        }
        .joined(separator: ", ")
    }

    // MARK: - Mục trùng

    /// Mặc định mọi mục trùng là Giữ cả hai (không mất gì).
    public var defaultResolutions: [UUID: ConflictResolution] {
        Dictionary(conflicts.map { ($0.id, .keepBoth) }, uniquingKeysWith: { first, _ in first })
    }

    /// Cách xử lý gửi cho `importBundle`: đủ mọi mục trùng; mục đang lên màn (`locked`) không được Thay, về Giữ cả hai.
    public func resolutions(_ choices: [UUID: ConflictResolution], locked: Set<UUID>) -> [UUID: ConflictResolution] {
        var result = defaultResolutions
        for (id, choice) in choices where result[id] != nil {
            result[id] = choice == .replace && locked.contains(id) ? .keepBoth : choice
        }
        return result
    }

    /// Câu chân hộp: "Không có mục trùng", "2 mục trùng: 1 giữ cả hai, 1 thay".
    public func footnote(_ resolutions: [UUID: ConflictResolution]) -> String {
        guard !conflicts.isEmpty else { return UIText.t("Không có mục trùng") }
        let picks = conflicts.map { resolutions[$0.id] ?? .keepBoth }
        let parts: [(ConflictResolution, String)] = [
            (.keepBoth, UIText.t("giữ cả hai")), (.replace, "thay"), (.skip, UIText.t("bỏ qua")),
        ]
        let text = parts.compactMap { choice, name in
            let count = picks.filter { $0 == choice }.count
            return count > 0 ? "\(count) \(name)" : nil
        }
        return UIText.s("%@ mục trùng: ", "\(conflicts.count)") + text.joined(separator: ", ")
    }

    // MARK: - Media, Kinh Thánh

    /// "Media: 14 tệp, 3,2 GB. 9 tệp đã có trong thư viện (cùng nội dung) nên chỉ chép 5 tệp, 1,1 GB." `nil` khi gói
    /// không có media.
    public var mediaNote: (lead: String, rest: String)? {
        let all = inspection.media
        guard !all.isEmpty else { return nil }
        let bytes = { (items: [MediaAssetInfo]) in items.reduce(0) { $0 + max(0, $1.byteCount ?? 0) } }
        let copied = all.filter { $0.origin.kind == .copied }
        let linked = all.count - copied.count
        let toCopy = copied.filter { !inspection.existingMediaIDs.contains($0.id) }
        let existing = all.filter { inspection.existingMediaIDs.contains($0.id) }.count
        let lead = UIText.s(
            "Media: %@ tệp%@.", "\(all.count)", bytes(copied) > 0 ? ", \(Self.size(bytes(copied)))" : "")
        var rest: [String] = []
        if toCopy.isEmpty {
            rest.append(UIText.t("Mọi tệp đã có trong thư viện (cùng nội dung) nên không chép lại."))
        } else if existing > 0 {
            rest.append(
                UIText.s(
                    "%@ tệp đã có trong thư viện (cùng nội dung) nên chỉ chép %@ tệp", "\(existing)", "\(toCopy.count)")
                    + (bytes(toCopy) > 0 ? ", \(Self.size(bytes(toCopy)))." : "."))
        } else {
            rest.append(UIText.s("Chép cả %@ tệp vào thư viện.", "\(toCopy.count)"))
        }
        if linked > 0 {
            rest.append(
                UIText.s("%@ tệp liên kết ngoài thư viện, không chép; máy này cần mở được đường dẫn đó.", "\(linked)"))
        }
        return (lead, rest.joined(separator: " "))
    }

    /// "Gói cần bản Kinh Thánh KJV mà thư viện chưa có." `nil` khi đủ.
    public var bibleNote: (lead: String, rest: String)? {
        let codes = inspection.missingTranslations
        guard !codes.isEmpty else { return nil }
        let names = codes.map { $0.uppercased() }.joined(separator: ", ")
        return (
            UIText.s("Gói cần bản Kinh Thánh %@ mà thư viện chưa có.", "\(names)"),
            UIText.t("Câu Kinh Thánh bản đó sẽ hiện trống cho tới khi bạn nhập bản dịch ở Cài đặt › Kinh Thánh.")
        )
    }

    // MARK: - Sau khi nhập

    /// "Đã thêm 5 mục và 5 tệp media. Bỏ qua 4 mục giống hệt. “A (bản sao)” nằm cạnh bản cũ; “B” bản cũ đã vào
    /// Thùng rác."
    public func doneText(_ outcome: BundleImportOutcome) -> (lead: String, rest: String) {
        let added = outcome.importedIDs.count
        var lead = added == 0 ? UIText.t("Không thêm mục nào") : UIText.s("Đã thêm %@ mục", "\(added)")
        lead += outcome.copiedMediaCount > 0 ? UIText.s(" và %@ tệp media.", "\(outcome.copiedMediaCount)") : "."
        var rest: [String] = []
        if outcome.unchangedCount > 0 { rest.append(UIText.s("Bỏ qua %@ mục giống hệt.", "\(outcome.unchangedCount)")) }
        let titles = Dictionary(conflicts.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        func names(_ ids: [UUID], _ format: (String) -> String) -> String? {
            let list = ids.compactMap { titles[$0] }.sorted()
            guard !list.isEmpty else { return nil }
            let shown = list.prefix(2).map(format).joined(separator: ", ")
            return list.count > 2 ? UIText.s("%@ và %@ mục khác", "\(shown)", "\(list.count - 2)") : shown
        }
        var notes: [String] = []
        if let copies = names(Array(outcome.copies.keys), { UIText.s("“%@ (bản sao)”", "\($0)") }) {
            notes.append(UIText.s("%@ nằm cạnh bản cũ", "\(copies)"))
        }
        if let replaced = names(Array(outcome.replacedIDs), { "“\($0)”" }) {
            notes.append(UIText.s("%@: bản cũ đã vào Thùng rác", "\(replaced)"))
        }
        if let skipped = names(Array(outcome.skippedIDs), { "“\($0)”" }) {
            notes.append(UIText.s("%@: giữ bản của thư viện", "\(skipped)"))
        }
        if !notes.isEmpty { rest.append(notes.joined(separator: "; ") + ".") }
        return (lead, rest.joined(separator: " "))
    }

    // MARK: - Định dạng

    static func label(_ presentation: Presentation) -> String {
        if presentation.kind == .song { return UIText.t("Bài hát") }
        switch presentation.category {
        case .sermon: return UIText.t("Bài giảng")
        case .announcement: return UIText.t("Thông báo")
        case .talk: return UIText.t("Trình bày")
        case nil: return UIText.t("Bộ trình chiếu")
        }
    }

    static func kindName(_ kind: LibraryDocumentKind) -> String {
        switch kind {
        case .plan: UIText.t("Chương trình")
        case .presentation: UIText.t("Bộ trình chiếu")
        case .theme: UIText.t("Mẫu trình bày")
        case .look: UIText.t("Cảnh đầu ra")
        default: UIText.t("Tài liệu")
        }
    }

    static func stamp(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.day, .month, .year, .hour, .minute], from: date)
        func two(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
        return "\(two(c.day))/\(two(c.month))/\(c.year ?? 0) \(two(c.hour)):\(two(c.minute))"
    }

    /// Dung lượng kiểu Việt: "3,2 GB", "640 MB", "12 KB". `unitOf`: dùng đơn vị của số khác (cho "0,4 / 1,1 GB").
    public static func size(_ bytes: Int, unitOf reference: Int? = nil) -> String {
        let basis = reference ?? bytes
        let value = Double(max(0, bytes))
        if basis >= 1_000_000_000 { return decimal(value / 1_000_000_000) + " GB" }
        if basis >= 1_000_000 { return "\(Int((value / 1_000_000).rounded())) MB" }
        return "\(max(bytes > 0 ? 1 : 0, Int((value / 1_000).rounded()))) KB"
    }

    private static func decimal(_ value: Double) -> String {
        let tenths = Int((value * 10).rounded())
        return "\(tenths / 10),\(tenths % 10)"
    }
}
