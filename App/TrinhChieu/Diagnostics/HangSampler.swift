import Darwin
import Foundation
import os

/// Chụp stack khi luồng chính đứng (vụ 0.9.4 đứng 39,6 giây giữa buổi nhóm 2026-12-11, macOS không ghi lại stack).
///
/// Bộ canh luồng chính báo `stall` vừa vượt ngưỡng (2 giây, nghẽn còn đang diễn ra) thì gọi ``capture(startedAt:)``
/// trên luồng canh. Hàm chạy `/usr/bin/sample` (công cụ của macOS, như "Lấy mẫu tiến trình" trong Theo dõi hoạt động)
/// lên chính tiến trình này vài giây ở nền, ghi `treo-<giờ>.txt` vào thư mục chẩn đoán. Tệp có stack của mọi luồng,
/// luồng chính đứng ở đâu đọc là biết.
///
/// - Không bao giờ chặn: tiến trình con chạy riêng, hàm trả về ngay; công cụ thiếu hay hỏng thì bỏ qua.
/// - Mỗi lần chụp cách nhau tối thiểu ``minimumInterval``; giữ tối đa ``keepFiles`` tệp mới nhất.
final class HangSampler: @unchecked Sendable {
    static let tool = URL(fileURLWithPath: "/usr/bin/sample")
    /// Số giây lấy mẫu; nghẽn ngắn hơn vẫn đủ thấy luồng chính kẹt ở đâu.
    static let seconds = 4
    static let minimumInterval: TimeInterval = 60
    static let keepFiles = 10
    static let filePrefix = "treo-"

    private let directory: URL
    private let tool: URL
    private let now: @Sendable () -> Date
    private let state = OSAllocatedUnfairLock<Date?>(initialState: nil)
    private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "HangSampler")

    init(directory: URL, tool: URL = HangSampler.tool, now: @escaping @Sendable () -> Date = Date.init) {
        self.directory = directory
        self.tool = tool
        self.now = now
    }

    /// Có được chụp lúc `time` không (cách lần trước đủ lâu); được thì ghi nhận lần này.
    func claim(at time: Date) -> Bool {
        state.withLock { last in
            if let last, time.timeIntervalSince(last) < Self.minimumInterval { return false }
            last = time
            return true
        }
    }

    /// Tên tệp cho lần đứng bắt đầu lúc `startedAt` (giờ máy, sắp xếp được theo tên).
    static func fileName(startedAt: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "\(filePrefix)\(formatter.string(from: startedAt)).txt"
    }

    /// Các tệp cần xoá để còn `keep` tệp mới nhất (tên theo giờ nên sắp theo tên là theo thời gian).
    static func filesToPrune(_ names: [String], keep: Int) -> [String] {
        let ours = names.filter { $0.hasPrefix(filePrefix) && $0.hasSuffix(".txt") }.sorted()
        return Array(ours.dropLast(keep))
    }

    /// Gọi trên luồng canh khi luồng chính vừa đứng quá ngưỡng. Trả về ngay.
    func capture(startedAt: Date) {
        guard claim(at: now()) else { return }
        guard FileManager.default.isExecutableFile(atPath: tool.path) else { return }
        let output = directory.appendingPathComponent(Self.fileName(startedAt: startedAt))
        let process = Process()
        process.executableURL = tool
        process.arguments = [String(getpid()), String(Self.seconds), "-mayDie", "-file", output.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let directory = directory
        let logger = logger
        process.terminationHandler = { _ in
            Self.prune(directory)
            logger.notice("Đã chụp stack lúc đứng: \(output.lastPathComponent, privacy: .public)")
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try process.run()
        } catch {
            logger.error("Không chạy được công cụ chụp stack: \(String(describing: error), privacy: .public)")
        }
    }

    private static func prune(_ directory: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in filesToPrune(names, keep: keepFiles) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
}
