import CoreModel
import Foundation

/// Một buổi nhóm đã ghi trong `logs/` (TS.1), cho danh sách ở màn xem lại.
public struct ServiceLogSummary: Sendable, Hashable, Identifiable {
    /// Tên tệp không đuôi.
    public var id: String
    /// `logs/<tên tệp>`.
    public var relativePath: String
    /// `nil` khi không đọc được.
    public var startedAt: Date?
    public var planID: UUID?
    public var eventCount: Int
    public var byteCount: Int
    /// `true` với nhật ký đang ghi (đọc từ bộ nhớ, không đọc tệp đang ghi dở).
    public var isCurrent: Bool
    /// Câu tiếng Việt khi tệp hỏng; buổi vẫn hiện trong danh sách.
    public var problem: String?

    public init(
        id: String, relativePath: String, startedAt: Date?, planID: UUID?, eventCount: Int, byteCount: Int,
        isCurrent: Bool = false, problem: String? = nil
    ) {
        self.id = id
        self.relativePath = relativePath
        self.startedAt = startedAt
        self.planID = planID
        self.eventCount = eventCount
        self.byteCount = byteCount
        self.isCurrent = isCurrent
        self.problem = problem
    }
}

/// Phiếu hoàn tác khi chuyển một nhật ký vào thùng rác.
public struct ServiceLogTrashTicket: Sendable, Hashable {
    public var relativePath: String
    public var trashFileName: String
}

extension LibraryStore {
    /// Trần một tệp nhật ký (byte); lớn hơn thì báo "Tệp nhật ký quá lớn".
    public static let serviceLogMaxBytes = 8 * 1_024 * 1_024

    /// Các buổi đã ghi, mới nhất trước, tối đa `limit`. Quét và đọc ở nền, không ném: tệp hỏng thành dòng có `problem`,
    /// tệp không phải JSON có tên lạ thì bỏ qua lặng lẽ. Nhật ký đang ghi đứng đầu.
    public func serviceLogSummaries(limit: Int = 200) async -> [ServiceLogSummary] {
        let directory = layout.url(LibraryLayout.logsDirectory)
        let currentPath = serviceLog?.relativePath
        let current = serviceLog.map { state in
            ServiceLogSummary(
                id: Self.logID(state.relativePath), relativePath: state.relativePath, startedAt: state.log.startedAt,
                planID: state.log.planID, eventCount: state.log.events.count, byteCount: 0, isCurrent: true)
        }
        let maxBytes = Self.serviceLogMaxBytes
        let scanned = await Task.detached(priority: .utility) {
            Self.scanServiceLogs(in: directory, skipping: currentPath, maxBytes: maxBytes, limit: limit)
        }.value
        let sorted = scanned.sorted { lhs, rhs in
            let left = lhs.startedAt?.timeIntervalSince1970 ?? -.infinity
            let right = rhs.startedAt?.timeIntervalSince1970 ?? -.infinity
            return left == right ? lhs.id > rhs.id : left > right
        }
        return Array(((current.map { [$0] } ?? []) + sorted).prefix(max(0, limit)))
    }

    /// Đọc một nhật ký; `nil` khi tệp mất, hỏng hay quá trần. Nhật ký đang ghi trả bản trong bộ nhớ.
    public func loadServiceLog(_ summary: ServiceLogSummary) async -> ServiceLog? {
        if let state = serviceLog, state.relativePath == summary.relativePath { return state.log }
        let url = layout.url(summary.relativePath)
        let reader = BoundedFileReader(maxBytes: Self.serviceLogMaxBytes)
        guard case .success(let data) = await reader.read(url) else { return nil }
        return await Task.detached(priority: .utility) {
            try? DocumentCoding.decode(ServiceLog.self, from: data)
        }.value
    }

    /// Báo cáo của một nhật ký, tên lấy từ thư viện hiện tại.
    public func serviceLogReport(for log: ServiceLog) -> ServiceLogReport {
        ServiceLogReport.build(log, plan: log.planID.flatMap { plans[$0] }, catalog: serviceLogCatalog())
    }

    /// Bảng tên chụp từ thư viện hiện tại, dùng được ở nền.
    public func serviceLogCatalog() -> ServiceLogCatalog {
        let titles = presentations.mapValues(\.title)
        let kinds = presentations.mapValues(\.kind)
        let songs = presentations.compactMapValues(\.song)
        let media = media.mapValues(\.originalName)
        return ServiceLogCatalog(
            presentationTitle: { titles[$0] }, presentationKind: { kinds[$0] }, song: { songs[$0] },
            mediaName: { media[$0] })
    }

    /// Chuyển tệp nhật ký vào `.trash/` (dọn hẳn sau thời gian giữ như tài liệu khác). Nhật ký đang ghi thì không xoá.
    public func trashServiceLog(_ summary: ServiceLogSummary) throws -> ServiceLogTrashTicket {
        guard serviceLog?.relativePath != summary.relativePath else {
            throw LibraryStoreError.writeFailed(path: summary.relativePath, reason: UIText.t("Nhật ký đang ghi"))
        }
        let source = layout.url(summary.relativePath)
        let trashDirectory = layout.url(LibraryLayout.trashDirectory)
        try FileManager.default.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        let base = (summary.relativePath as NSString).lastPathComponent
        var name = "log-" + base
        var attempt = 1
        while FileManager.default.fileExists(atPath: trashDirectory.appendingPathComponent(name).path) {
            attempt += 1
            name = "log-\(attempt)-" + base
        }
        let target = trashDirectory.appendingPathComponent(name)
        try FileManager.default.moveItem(at: source, to: target)
        // Thùng rác dọn theo giờ sửa tệp khi tên không mang thời điểm: đặt về lúc xoá để được giữ đủ hạn.
        try? FileManager.default.setAttributes([.modificationDate: configuration.now()], ofItemAtPath: target.path)
        return ServiceLogTrashTicket(relativePath: summary.relativePath, trashFileName: name)
    }

    /// Hoàn tác ``trashServiceLog(_:)``. Ném ``LibraryStoreError/writeFailed(path:reason:)`` khi tệp đã bị dọn khỏi thùng rác.
    public func restoreServiceLog(_ ticket: ServiceLogTrashTicket) throws {
        let trashed = layout.url(LibraryLayout.trashDirectory).appendingPathComponent(ticket.trashFileName)
        guard FileManager.default.fileExists(atPath: trashed.path) else {
            throw LibraryStoreError.writeFailed(
                path: ticket.relativePath, reason: UIText.t("Tệp đã bị dọn khỏi thùng rác"))
        }
        let target = layout.url(ticket.relativePath)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: trashed, to: target)
    }

    nonisolated static func logID(_ relativePath: String) -> String {
        let name = (relativePath as NSString).lastPathComponent
        return name.hasSuffix(".json") ? String(name.dropLast(5)) : name
    }

    /// Quét `logs/` (chạy ở nền). Chỉ đọc phần đầu để lấy giờ, mã chương trình và số sự kiện.
    ///
    /// Chỉ đọc đủ các ngày mới nhất cho `limit` buổi (tên tệp mang ngày): trước đây đọc, giải mã mọi tệp rồi mới cắt
    /// còn 200 dòng (dò lỗi 25/12, T31). Ngày cuối được đọc trọn để thứ tự theo giờ bắt đầu vẫn đúng.
    nonisolated static func scanServiceLogs(
        in directory: URL, skipping: String?, maxBytes: Int, limit: Int = .max
    ) -> [ServiceLogSummary] {
        guard let all = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return [] }
        let names = all.filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
            // Tên chuẩn theo ngày, mới trước; tên lạ đọc sau cùng.
            .sorted { lhs, rhs in
                let left = isLogFileName(lhs)
                let right = isLogFileName(rhs)
                if left != right { return left }
                return lhs > rhs
            }
        let reader = BoundedFileReader(maxBytes: maxBytes)
        var result: [ServiceLogSummary] = []
        var lastDay: Substring?
        for name in names {
            let day = isLogFileName(name) ? name.prefix(10) : nil
            if result.count >= limit, day == nil || day != lastDay {
                break
            }
            lastDay = day
            let path = "\(LibraryLayout.logsDirectory)/\(name)"
            guard path != skipping else { continue }
            let url = directory.appendingPathComponent(name)
            let wellNamed = Self.isLogFileName(name)
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            var summary = ServiceLogSummary(
                id: logID(path), relativePath: path, startedAt: nil, planID: nil, eventCount: 0, byteCount: size)
            switch reader.readNow(url) {
            case .success(let data):
                if let log = try? DocumentCoding.decode(ServiceLog.self, from: data) {
                    summary.startedAt = log.startedAt
                    summary.planID = log.planID
                    summary.eventCount = log.events.count
                } else if wellNamed {
                    summary.problem = UIText.t("Không đọc được tệp nhật ký")
                } else {
                    continue
                }
            case .failure(.tooLarge):
                summary.problem = UIText.t("Tệp nhật ký quá lớn")
            case .failure:
                guard wellNamed else { continue }
                summary.problem = UIText.t("Không đọc được tệp nhật ký")
            }
            result.append(summary)
        }
        return result
    }

    /// `<yyyy-mm-dd>-<uuid>.json`.
    nonisolated static func isLogFileName(_ name: String) -> Bool {
        guard name.hasSuffix(".json"), name.count == 10 + 1 + 36 + 5 else { return false }
        let stem = name.dropLast(5)
        let day = stem.prefix(10)
        let uuid = stem.dropFirst(11)
        return day.split(separator: "-").count == 3 && UUID(uuidString: String(uuid)) != nil
    }
}
