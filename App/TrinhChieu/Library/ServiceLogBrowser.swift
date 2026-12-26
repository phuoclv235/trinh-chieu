import AppKit
import CoreModel
import Foundation
import LibraryStore
import LiveCaption
import Observation
import os

private let browserLog = Logger(.lib, "ServiceLogBrowser")

/// Trạng thái mục "Nhật ký buổi nhóm" của cửa sổ Thư viện (TS.1 PR 2, mẫu `design/service-log.html`): danh sách buổi
/// quét ở nền, báo cáo của buổi đang chọn dựng ở nền, xoá có hoàn tác, xuất. Không giữ luồng chính khi đọc tệp.
@MainActor @Observable final class ServiceLogBrowser {
    /// Buổi đã đọc xong (để giao diện chờ trước khi mở hộp Xuất).
    var loadedID: String? {
        if case .loaded(let summary, _) = detail { return summary.id }
        return nil
    }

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
        /// Bản chép buổi nhóm (TA.3): lời gốc và bản dịch có mốc giờ, khi có tệp `.jsonl` cùng ngày.
        case transcript

        var id: String { rawValue }
    }

    /// Định dạng của Bản chép buổi nhóm.
    enum TranscriptFormat: String, CaseIterable, Identifiable {
        case srt, vtt, txt, md

        var id: String { rawValue }
    }

    /// Mốc 0:00 của phụ đề.
    enum TranscriptOrigin: Hashable {
        /// Lúc buổi nhóm bắt đầu (sự kiện Lên màn đầu tiên).
        case serviceStart
        /// Lúc bật phiên dịch (dòng đầu tệp).
        case interpretationStart
        /// Lúc bắt đầu ghi hình (TG.1) cùng ngày, để phụ đề khớp bản ghi.
        case recordingStart(Date)
    }

    /// Lựa chọn của mục Bản chép buổi nhóm trong hộp Xuất.
    struct TranscriptChoice: Hashable {
        var format: TranscriptFormat = .srt
        var language = CaptionLanguage(rawValue: "en")
        var origin: TranscriptOrigin = .serviceStart
    }

    /// Tệp `.jsonl` của ngày buổi đang mở (Tài liệu › TrinhChieu › Phiên dịch); rỗng khi không có.
    private(set) var transcriptFiles: [URL] = []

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

    /// `selectNewest`: chọn buổi mới nhất thay vì giữ buổi đang chọn (nút "Xuất lời buổi này…" của bảng Phiên dịch).
    func refresh(library: LibraryStore, selectNewest: Bool = false) {
        if selectNewest { selectedID = nil }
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
            let files = await Task.detached(priority: .utility) {
                Self.transcriptFiles(on: report.startedAt)
            }.value
            guard let self, !Task.isCancelled, selectedID == summary.id else { return }
            transcriptFiles = files
            detail = .loaded(summary, report)
        }
    }

    /// Tệp Bản chép buổi nhóm cùng ngày, theo tên tệp do `TranscriptLog` đặt ("Phiên dịch yyyy-MM-dd HH.mm.ss.jsonl").
    nonisolated static func transcriptFiles(on date: Date) -> [URL] {
        guard let folder = TranscriptLog.folder else { return [] }
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasSuffix(".jsonl") && $0.contains(day) }.sorted()
            .map { folder.appendingPathComponent($0) }
    }

    /// Tên buổi: tên chương trình nếu còn, không thì "Buổi nhóm".
    static func title(for summary: ServiceLogSummary, library: LibraryStore?) -> String {
        if let planID = summary.planID, let plan = library?.plans[planID], !plan.title.isEmpty {
            return plan.title
        }
        return String(localized: "Buổi nhóm")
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
            note = String(localized: "Không xoá được nhật ký này.")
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
            browserLog.error(
                "Không khôi phục được nhật ký: \(String(describing: error), privacy: .public)")
            note = String(localized: "Không lấy lại được: tệp đã bị dọn khỏi thùng rác.")
            return false
        }
    }

    func dismissUndo() {
        undo = nil
    }

    // MARK: - Xuất

    /// Xuất báo cáo đang mở. Tóm tắt và CSV qua hộp lưu, mốc chương chép vào bộ nhớ tạm.
    func export(
        _ kind: ExportKind, report: ServiceLogReport, title: String, transcript: TranscriptChoice = TranscriptChoice()
    ) {
        switch kind {
        case .transcript:
            exportTranscript(transcript, report: report, title: title)
        case .chapters:
            let text = ServiceLogExport.chapters(report, origin: report.startedAt)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            note = String(localized: "Đã chép mốc chương vào bộ nhớ tạm.")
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

    /// Trần một tệp `.jsonl` khi đọc để xuất (buổi 3 giờ khoảng 5 MB).
    nonisolated static let transcriptMaxBytes = 64 * 1_024 * 1_024

    private func exportTranscript(_ choice: TranscriptChoice, report: ServiceLogReport, title: String) {
        let files = transcriptFiles
        guard !files.isEmpty else {
            note = String(localized: "Không có Bản chép buổi nhóm cho ngày này.")
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ServiceLogFormat.fileName(
            title: "Ban chep \(choice.language.rawValue)", date: report.startedAt, ext: choice.format.rawValue)
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let serviceStart = report.startedAt
        Task { [weak self] in
            let failure: String? = await Task.detached(priority: .utility) {
                var data = Data()
                for file in files {
                    let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    guard size <= Self.transcriptMaxBytes, let chunk = try? Data(contentsOf: file) else { continue }
                    data.append(chunk)
                    if data.last != 0x0A { data.append(0x0A) }
                }
                let document = TranscriptCoding.decode(data)
                guard !document.entries.isEmpty else {
                    return String(localized: "Bản chép buổi nhóm không có dòng nào đọc được.")
                }
                let origin: Date
                switch choice.origin {
                case .serviceStart: origin = serviceStart
                case .interpretationStart: origin = document.header?.at ?? document.entries[0].at
                case .recordingStart(let start): origin = start
                }
                let text: String
                switch choice.format {
                case .srt:
                    text = TranscriptExport.srt(
                        TranscriptExport.cues(document, language: choice.language, origin: origin))
                case .vtt:
                    text = TranscriptExport.vtt(
                        TranscriptExport.cues(document, language: choice.language, origin: origin))
                case .txt: text = TranscriptExport.text(document, timeZone: .current)
                case .md: text = TranscriptExport.markdown(document, timeZone: .current)
                }
                do {
                    try Data(text.utf8).write(to: url, options: .atomic)
                    return nil
                } catch {
                    return String(localized: "Không ghi được tệp. Bạn chọn thư mục khác thử lại.")
                }
            }.value
            guard let self else { return }
            note = failure ?? UIText.s("Đã xuất %@.", "\(url.lastPathComponent)")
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
                note = String(localized: "Không ghi được tệp. Bạn chọn thư mục khác thử lại.")
            } else {
                note = UIText.s("Đã xuất %@.", "\(url.lastPathComponent)")
            }
        }
    }
}

/// Định dạng giờ, ngày, thời lượng cho màn Nhật ký buổi nhóm (giờ máy, kiểu Việt).
enum ServiceLogFormat {
    private static let weekdays = [
        String(localized: "Chúa Nhật"), String(localized: "Thứ Hai"), String(localized: "Thứ Ba"),
        String(localized: "Thứ Tư"), String(localized: "Thứ Năm"), String(localized: "Thứ Sáu"),
        String(localized: "Thứ Bảy"),
    ]

    /// "Chúa Nhật 21/12".
    static func dayTitle(_ date: Date?) -> String {
        guard let date else { return String(localized: "Không rõ ngày") }
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: date)
        let parts = calendar.dateComponents([.day, .month], from: date)
        let name = weekdays.indices.contains(weekday - 1) ? weekdays[weekday - 1] : ""
        return String(format: "%@ %02d/%02d", name, parts.day ?? 0, parts.month ?? 0)
    }

    /// "Tháng 12 · 2026"; giao diện tiếng Anh "December 2026" (thử tay 26/12: bản cũ hiện "MONTH 12 · 2026").
    static func monthTitle(_ date: Date?) -> String {
        guard let date else { return String(localized: "Không rõ ngày") }
        let parts = Calendar.current.dateComponents([.month, .year], from: date)
        if InterfaceLanguage.current == .vietnamese {
            return UIText.s("Tháng %@ · %@", "\(parts.month ?? 0)", "\(parts.year ?? 0)")
        }
        return date.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "en_US")))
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
        return minutes > 0 ? UIText.s("+%@ phút", "\(minutes)") : UIText.s("%@ phút", "\(minutes)")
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
