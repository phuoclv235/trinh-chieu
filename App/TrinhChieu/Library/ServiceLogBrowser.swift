import AppKit
import CoreModel
import Foundation
import LibraryStore
import Observation
import os

private let browserLog = Logger(.lib, "ServiceLogBrowser")

/// Trạng thái mục "Nhật ký buổi nhóm" của cửa sổ Thư viện (TS.1 PR 2, mẫu `design/service-log.html`): danh sách buổi
/// quét ở nền, báo cáo của buổi đang chọn dựng ở nền, xoá có hoàn tác, xuất. Không giữ luồng chính khi đọc tệp.
@MainActor @Observable final class ServiceLogBrowser {
    enum Detail {
        case none
        case loading(ServiceLogSummary)
        case loaded(ServiceLogSummary, ServiceLogReport)
        /// Tệp mất, hỏng hay quá trần: vẫn hiện tên buổi và câu lý do.
        case unreadable(ServiceLogSummary, String)

        var summary: ServiceLogSummary? {
            switch self {
            case .none: nil
            case .loading(let summary), .loaded(let summary, _), .unreadable(let summary, _): summary
            }
        }
    }

    /// Lần xoá gần nhất, để Hoàn tác.
    struct Undo {
        let ticket: ServiceLogTrashTicket
        let title: String
    }

    /// Loại xuất của hộp Xuất.
    enum ExportKind: String, CaseIterable, Identifiable {
        case summary
        case songs
        case chapters

        var id: String { rawValue }
    }

    private(set) var summaries: [ServiceLogSummary] = []
    private(set) var hasScanned = false
    private(set) var isScanning = false
    private(set) var selectedID: String?
    private(set) var detail: Detail = .none
    private(set) var undo: Undo?
    /// Câu báo ngắn sau khi xuất, chép hay xoá lỗi.
    var note: String?

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var scanTask: Task<Void, Never>?

    // MARK: - Danh sách

    func refresh(library: LibraryStore) {
        scanTask?.cancel()
        isScanning = true
        scanTask = Task { [weak self] in
            let found = await library.serviceLogSummaries()
            guard let self, !Task.isCancelled else { return }
            summaries = found
            hasScanned = true
            isScanning = false
            if let selectedID, let summary = found.first(where: { $0.id == selectedID }) {
                if case .loaded = detail, !summary.isCurrent { return }
                select(summary, library: library)
            } else if let first = found.first {
                select(first, library: library)
            } else {
                selectedID = nil
                detail = .none
            }
        }
    }

    func select(_ summary: ServiceLogSummary, library: LibraryStore) {
        selectedID = summary.id
        loadTask?.cancel()
        if let problem = summary.problem {
            detail = .unreadable(summary, problem)
            return
        }
        detail = .loading(summary)
        let catalog = library.serviceLogCatalog()
        let plans = library.plans
        loadTask = Task { [weak self] in
            guard let log = await library.loadServiceLog(summary) else {
                guard let self, !Task.isCancelled else { return }
                detail = .unreadable(summary, "Không đọc được tệp nhật ký.")
                return
            }
            let plan = log.planID.flatMap { plans[$0] }
            let report = await Task.detached(priority: .utility) {
                ServiceLogReport.build(log, plan: plan, catalog: catalog)
            }.value
            guard let self, !Task.isCancelled, selectedID == summary.id else { return }
            detail = .loaded(summary, report)
        }
    }

    /// Tên buổi: tên chương trình nếu còn, không thì "Buổi nhóm".
    static func title(for summary: ServiceLogSummary, library: LibraryStore?) -> String {
        if let planID = summary.planID, let plan = library?.plans[planID], !plan.title.isEmpty {
            return plan.title
        }
        return "Buổi nhóm"
    }

    // MARK: - Xoá

    func trash(_ summary: ServiceLogSummary, library: LibraryStore) {
        do {
            let ticket = try library.trashServiceLog(summary)
            undo = Undo(ticket: ticket, title: ServiceLogFormat.dayTitle(summary.startedAt))
            summaries.removeAll { $0.id == summary.id }
            if selectedID == summary.id {
                if let next = summaries.first {
                    select(next, library: library)
                } else {
                    selectedID = nil
                    detail = .none
                }
            }
        } catch {
            browserLog.error("Không xoá được nhật ký: \(String(describing: error), privacy: .public)")
            note = "Không xoá được nhật ký này."
        }
    }

    /// Hoàn tác lần xoá gần nhất. `false` khi không có gì để hoàn tác.
    @discardableResult func undoTrash(library: LibraryStore) -> Bool {
        guard let undo else { return false }
        self.undo = nil
        do {
            try library.restoreServiceLog(undo.ticket)
            refresh(library: library)
            return true
        } catch {
            browserLog.error("Không khôi phục được nhật ký: \(String(describing: error), privacy: .public)")
            note = "Không lấy lại được: tệp đã bị dọn khỏi thùng rác."
            return false
        }
    }

    func dismissUndo() {
        undo = nil
    }

    // MARK: - Xuất

    /// Xuất báo cáo đang mở. Tóm tắt và CSV qua hộp lưu, mốc chương chép vào bộ nhớ tạm.
    func export(_ kind: ExportKind, report: ServiceLogReport, title: String) {
        switch kind {
        case .chapters:
            let text = ServiceLogExport.chapters(report, origin: report.startedAt)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            note = "Đã chép mốc chương vào bộ nhớ tạm."
        case .summary:
            save(
                ServiceLogExport.text(report, timeZone: .current),
                suggestedName: ServiceLogFormat.fileName(title: title, date: report.startedAt, ext: "txt"))
        case .songs:
            save(
                ServiceLogExport.songsCSV(report, timeZone: .current),
                suggestedName: ServiceLogFormat.fileName(title: "Bai hat", date: report.startedAt, ext: "csv"))
        }
    }

    private func save(_ text: String, suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data = Data(text.utf8)
        Task { [weak self] in
            let failure: String? = await Task.detached(priority: .utility) {
                do {
                    try data.write(to: url, options: .atomic)
                    return nil
                } catch {
                    return String(describing: error)
                }
            }.value
            guard let self else { return }
            if let failure {
                browserLog.error("Không ghi được tệp xuất: \(failure, privacy: .public)")
                note = "Không ghi được tệp. Bạn chọn thư mục khác thử lại."
            } else {
                note = "Đã xuất \(url.lastPathComponent)."
            }
        }
    }
}

/// Định dạng giờ, ngày, thời lượng cho màn Nhật ký buổi nhóm (giờ máy, kiểu Việt).
enum ServiceLogFormat {
    private static let weekdays = ["Chúa Nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy"]

    /// "Chúa Nhật 21/12".
    static func dayTitle(_ date: Date?) -> String {
        guard let date else { return "Không rõ ngày" }
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: date)
        let parts = calendar.dateComponents([.day, .month], from: date)
        let name = weekdays.indices.contains(weekday - 1) ? weekdays[weekday - 1] : ""
        return String(format: "%@ %02d/%02d", name, parts.day ?? 0, parts.month ?? 0)
    }

    /// "Tháng 12 · 2026".
    static func monthTitle(_ date: Date?) -> String {
        guard let date else { return "Không rõ ngày" }
        let parts = Calendar.current.dateComponents([.month, .year], from: date)
        return "Tháng \(parts.month ?? 0) · \(parts.year ?? 0)"
    }

    /// "08:30".
    static func clock(_ date: Date?) -> String {
        guard let date else { return "--:--" }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// "1:52" (giờ:phút) cho thời lượng dài, "7 phút" khi dưới một giờ và `minutesOnly`.
    static func duration(_ seconds: Double) -> String {
        let total = Int(max(0, seconds) / 60)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// "+7 phút", "-3 phút", "đúng giờ".
    static func drift(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes == 0 { return "đúng giờ" }
        return minutes > 0 ? "+\(minutes) phút" : "\(minutes) phút"
    }

    /// Tên tệp gợi ý: "Nhat-ky-2026-12-21.txt"; bỏ dấu và ký tự lạ để mọi ổ đĩa nhận.
    static func fileName(title: String, date: Date, ext: String) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let stamp = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let folded = title.folding(
            options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi")
        )
        .replacingOccurrences(of: "đ", with: "d")
        let safe = folded.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
            .split(separator: "-").joined(separator: "-")
        return "\(safe.isEmpty ? "Nhat-ky" : safe)-\(stamp).\(ext)"
    }
}
