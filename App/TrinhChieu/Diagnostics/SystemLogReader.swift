import CoreModel
import Foundation
import OSLog

/// Nhật ký hệ thống của chính app cho gói chẩn đoán (`nhat-ky-he-thong.txt`, TR.9 mục 3.1 phương án B, PR 8).
///
/// App không có quyền quản trị chỉ đọc được nhật ký của tiến trình đang chạy (`OSLogStore` phạm vi
/// `.currentProcessIdentifier`): lần chạy trước đã nằm ở sổ sự kiện và nhật ký sự cố. Chỉ dòng của `app.trinhchieu`,
/// có trần số dòng và thời gian đọc; chuỗi đánh dấu riêng tư macOS đã che thành `<private>`, phần còn lại qua bộ che
/// của gói như mọi tệp khác. Đọc hỏng thì không có tệp, gói vẫn xuất.
enum SystemLogReader {
    static let maxLines = 5_000
    static let budgetSeconds: TimeInterval = 3

    /// Chạy ở nền (gọi từ `DiagnosticBundleBuilder.build`), không chạm luồng chính.
    @Sendable static func read(since start: Date) -> Data? {
        let store: OSLogStore
        do {
            store = try OSLogStore(scope: .currentProcessIdentifier)
        } catch {
            return Data("Không mở được nhật ký hệ thống: \(error.localizedDescription)\n".utf8)
        }
        let predicate = NSPredicate(format: "subsystem == %@", LogModule.subsystem)
        let entries: AnySequence<OSLogEntry>
        do {
            entries = try store.getEntries(at: store.position(date: start), matching: predicate)
        } catch {
            return Data("Không đọc được nhật ký hệ thống: \(error.localizedDescription)\n".utf8)
        }
        let deadline = ProcessInfo.processInfo.systemUptime + budgetSeconds
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var lines: [String] = []
        var cut = false
        for case let entry as OSLogEntryLog in entries {
            if lines.count >= maxLines || ProcessInfo.processInfo.systemUptime > deadline {
                cut = true
                break
            }
            let time = formatter.string(from: entry.date)
            lines.append("\(time) \(level(entry.level)) [\(entry.category)] \(entry.composedMessage)")
        }
        guard !lines.isEmpty else { return nil }
        if cut { lines.append("… đã cắt: quá \(maxLines) dòng hay quá \(Int(budgetSeconds)) giây đọc") }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    private static func level(_ level: OSLogEntryLog.Level) -> String {
        switch level {
        case .fault: return "FAULT"
        case .error: return "ERROR"
        case .notice: return "NOTICE"
        case .info: return "INFO"
        case .debug: return "DEBUG"
        default: return "-"
        }
    }
}
