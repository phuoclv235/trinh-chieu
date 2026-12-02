import CoreModel
import Foundation
import os

private let transcriptLog = Logger(subsystem: "app.trinhchieu", category: "Transcript")

/// Ghi lời gốc và bản dịch của một lần phiên dịch ra tệp văn bản (Tài liệu › TrinhChieu › Phiên dịch), để xem lại
/// hay dùng làm bối cảnh cho buổi sau. Ghi ở hàng đợi nền; lỗi ghi chỉ ghi nhật ký, không bao giờ làm phiền trình
/// chiếu. Bản dịch chỉ ghi khi dòng đã bị dòng mới đẩy lên (đã chốt), dòng cuối ghi lúc Tắt.
final class TranscriptLog: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.trinhchieu.transcript", qos: .utility)
    private let handle: FileHandle
    // Chỉ đọc, ghi trong `queue`.
    private var lastLines: [String: [String]] = [:]

    private init(handle: FileHandle) {
        self.handle = handle
    }

    /// Tạo tệp mới; không tạo được thì trả `nil` và phiên dịch vẫn chạy bình thường.
    static func start(direction: String, eventContext: String) -> TranscriptLog? {
        let manager = FileManager.default
        guard let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let folder = documents.appendingPathComponent("TrinhChieu/Phiên dịch", isDirectory: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = folder.appendingPathComponent("Phiên dịch \(formatter.string(from: Date())).txt")
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            guard manager.createFile(atPath: url.path, contents: nil) else { return nil }
            let log = TranscriptLog(handle: try FileHandle(forWritingTo: url))
            var header = "Phiên dịch \(direction), bắt đầu \(formatter.string(from: Date()))\n"
            let context = eventContext.trimmingCharacters(in: .whitespacesAndNewlines)
            if !context.isEmpty { header += "Bối cảnh buổi nhóm:\n\(context)\n" }
            log.write(header + "\n")
            transcriptLog.notice("Ghi lời phiên dịch vào \(url.path, privacy: .public)")
            return log
        } catch {
            transcriptLog.error("Không tạo được tệp lời phiên dịch: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Một câu gốc đã gom xong.
    func recordSource(_ text: String, language: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let stamp = Self.stamp()
        queue.async { self.write("[\(stamp)] Gốc (\(language)): \(text)\n") }
    }

    /// Dòng đánh dấu (đổi người nói, đổi chiều, bật lại).
    func mark(_ note: String) {
        let stamp = Self.stamp()
        queue.async { self.write("[\(stamp)] --- \(note) ---\n") }
    }

    /// Khung phụ đề: dòng nào vừa bị đẩy khỏi vị trí cuối là bản dịch đã chốt.
    func record(_ frame: CaptionFrameSnapshot) {
        let stamp = Self.stamp()
        queue.async {
            for language in Set(frame.lines.keys).union(self.lastLines.keys) {
                let current = frame.lines(for: language)
                if let finished = self.lastLines[language]?.last, current.last != finished,
                    current.isEmpty || current.contains(finished)
                {
                    self.writeTranslation(finished, language: language, stamp: stamp)
                }
                self.lastLines[language] = current
            }
        }
    }

    /// Ghi các dòng cuối còn trên màn rồi đóng tệp.
    func finish() {
        let stamp = Self.stamp()
        queue.async {
            self.writeLastLines(stamp: stamp)
            try? self.handle.close()
        }
    }

    /// Tạm dừng (Tắt, đổi chiều): ghi các dòng cuối còn trên màn và dòng đánh dấu, giữ tệp mở cho lần bật sau.
    func pause(_ note: String) {
        let stamp = Self.stamp()
        queue.async {
            self.writeLastLines(stamp: stamp)
            self.write("[\(stamp)] --- \(note) ---\n")
        }
    }

    private func writeLastLines(stamp: String) {
        for (language, lines) in lastLines {
            if let last = lines.last { writeTranslation(last, language: language, stamp: stamp) }
        }
        lastLines = [:]
    }

    private func writeTranslation(_ text: String, language: String, stamp: String) {
        write("[\(stamp)] Dịch (\(language)): \(text)\n")
    }

    private func write(_ text: String) {
        do {
            try handle.write(contentsOf: Data(text.utf8))
        } catch {
            transcriptLog.error("Không ghi được lời phiên dịch: \(String(describing: error), privacy: .public)")
        }
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }
}
