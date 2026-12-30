import CoreModel
import Foundation
import LiveCaption
import os

private let transcriptLog = Logger(.caption, "Transcript")

/// Ghi lời gốc và bản dịch của một lần phiên dịch ra tệp văn bản (Tài liệu › TrinhChieu › Phiên dịch), để xem lại
/// hay dùng làm bối cảnh cho buổi sau. Ghi ở hàng đợi nền; lỗi ghi chỉ ghi nhật ký, không bao giờ làm phiền trình
/// chiếu. Bản dịch chỉ ghi khi dòng đã bị dòng mới đẩy lên (đã chốt), dòng cuối ghi lúc Tắt.
///
/// Bản chép buổi nhóm (TA.3 PR 2): cùng lúc ghi tệp `.jsonl` cùng tên (một dòng JSON mỗi câu gốc, dòng dịch, dòng đánh
/// dấu, có mốc giờ) bằng `TranscriptRecorder`, để xuất `.srt`, `.vtt`, văn bản song ngữ. Không tạo được tệp `.jsonl` thì
/// tệp `.txt` vẫn ghi như cũ.
final class TranscriptLog: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.trinhchieu.transcript", qos: .utility)
    private let handle: FileHandle
    // Chỉ đọc, ghi trong `queue`.
    private let entries: FileHandle?
    private var recorder: TranscriptRecorder
    // Chỉ đọc, ghi trong `queue`.
    private var lastLines: [String: [String]] = [:]
    /// Các dòng dịch đã ghi mà còn trên màn, theo ngôn ngữ, để không ghi trùng (câu lặp lại sau đó vẫn được ghi).
    private var written: [String: [String]] = [:]

    private init(handle: FileHandle, entries: FileHandle?, recorder: TranscriptRecorder) {
        self.handle = handle
        self.entries = entries
        self.recorder = recorder
    }

    /// Thư mục Tài liệu › TrinhChieu › Phiên dịch.
    static var folder: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            // giữ tiếng Việt: tên thư mục trên đĩa
            .appendingPathComponent("TrinhChieu/Phiên dịch", isDirectory: true)
    }

    /// Tạo tệp mới; không tạo được thì trả `nil` và phiên dịch vẫn chạy bình thường.
    static func start(direction: String, eventContext: String) -> TranscriptLog? {
        let manager = FileManager.default
        guard let folder else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = folder.appendingPathComponent("Phiên dịch \(formatter.string(from: Date())).txt")
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            guard manager.createFile(atPath: url.path, contents: nil) else { return nil }
            let startedAt = Date()
            var recorder = TranscriptRecorder(direction: direction, startedAt: startedAt)
            let entriesURL = url.deletingPathExtension().appendingPathExtension("jsonl")
            var entries: FileHandle?
            if manager.createFile(atPath: entriesURL.path, contents: recorder.header()) {
                entries = try? FileHandle(forWritingTo: entriesURL)
                _ = try? entries?.seekToEnd()
            } else {
                transcriptLog.error("Không tạo được tệp Bản chép buổi nhóm .jsonl")
            }
            let log = TranscriptLog(
                handle: try FileHandle(forWritingTo: url), entries: entries, recorder: recorder)
            var header = UIText.s("Phiên dịch %@, bắt đầu %@\n", "\(direction)", "\(formatter.string(from: Date()))")
            let context = eventContext.trimmingCharacters(in: .whitespacesAndNewlines)
            if !context.isEmpty { header += UIText.s("Bối cảnh buổi nhóm:\n%@\n", "\(context)") }
            log.write(header + "\n")
            transcriptLog.notice("Ghi lời phiên dịch vào \(url.path, privacy: .public)")
            return log
        } catch {
            transcriptLog.error(
                "Không tạo được tệp lời phiên dịch: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Một câu gốc đã gom xong.
    func recordSource(_ text: String, language: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let stamp = Self.stamp()
        queue.async { self.write(UIText.s("[%@] Gốc (%@): %@\n", "\(stamp)", "\(language)", "\(text)")) }
    }

    /// Câu gốc cho Bản chép buổi nhóm, có mốc giờ thật (`sessionStart` cộng giây của phiên).
    func recordSource(_ unit: SourceUnit, sessionStart: Date) {
        let now = Date()
        queue.async { self.writeEntries(self.recorder.source(unit, sessionStart: sessionStart, at: now)) }
    }

    /// Khung đầy đủ (mỗi dòng có id) cho Bản chép buổi nhóm: chỉ dòng mới hay đổi chữ được ghi.
    func recordCaptionFrame(_ frame: CaptionFrame) {
        let now = Date()
        queue.async { self.writeEntries(self.recorder.frame(frame, at: now)) }
    }

    /// Dòng đánh dấu (đổi người nói, đổi chiều, bật lại). `entryNote` là dấu của Bản chép buổi nhóm
    /// (`TranscriptEntry.newSpeakerNote`...); `nil` thì chỉ ghi vào tệp văn bản.
    func mark(_ note: String, entryNote: String? = nil) {
        let stamp = Self.stamp()
        let now = Date()
        queue.async {
            self.write("[\(stamp)] --- \(note) ---\n")
            if let entryNote { self.writeEntries(self.recorder.mark(entryNote, at: now)) }
        }
    }

    /// Khung phụ đề: mọi dòng không còn ở vị trí cuối (đã có dòng mới sau nó) hoặc đã rời khung là bản dịch đã chốt.
    /// Ghi từng dòng một lần (thử trên Mac 2026-12-03: hai dòng vào cùng một khung thì dòng trước không được ghi).
    func record(_ frame: CaptionFrameSnapshot) {
        let stamp = Self.stamp()
        queue.async {
            for language in Set(frame.lines.keys).union(self.lastLines.keys) {
                let current = frame.lines(for: language)
                let gone = (self.lastLines[language] ?? []).filter { !current.contains($0) }
                for line in gone + current.dropLast() {
                    self.writeOnce(line, language: language, stamp: stamp)
                }
                self.lastLines[language] = current
                self.written[language] = self.written[language]?.filter { current.contains($0) }
            }
        }
    }

    private func writeOnce(_ line: String, language: String, stamp: String) {
        var recent = written[language] ?? []
        guard !recent.contains(line) else { return }
        writeTranslation(line, language: language, stamp: stamp)
        recent.append(line)
        written[language] = recent
    }

    /// Ghi các dòng cuối còn trên màn rồi đóng tệp.
    func finish() {
        let stamp = Self.stamp()
        queue.async {
            self.writeLastLines(stamp: stamp)
            try? self.handle.close()
            try? self.entries?.close()
        }
    }

    /// Chờ mọi lệnh ghi đã xếp hàng chạy xong, tối đa `timeout` giây (khi thoát app, Z16).
    func drained(timeout: TimeInterval = 2) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [queue] in
                await withCheckedContinuation { continuation in queue.async { continuation.resume() } }
            }
            group.addTask { try? await Task.sleep(for: .seconds(timeout)) }
            await group.next()
            group.cancelAll()
        }
    }

    /// Tạm dừng (Tắt, đổi chiều): ghi các dòng cuối còn trên màn và dòng đánh dấu, giữ tệp mở cho lần bật sau.
    func pause(_ note: String) {
        let stamp = Self.stamp()
        let now = Date()
        queue.async {
            self.writeLastLines(stamp: stamp)
            self.write("[\(stamp)] --- \(note) ---\n")
            self.writeEntries(self.recorder.mark(TranscriptEntry.pauseNote, at: now))
        }
    }

    private func writeLastLines(stamp: String) {
        for (language, lines) in lastLines {
            for line in lines { writeOnce(line, language: language, stamp: stamp) }
        }
        lastLines = [:]
    }

    private func writeTranslation(_ text: String, language: String, stamp: String) {
        write(UIText.s("[%@] Dịch (%@): %@\n", "\(stamp)", "\(language)", "\(text)"))
    }

    private func write(_ text: String) {
        do {
            try handle.write(contentsOf: Data(text.utf8))
        } catch {
            transcriptLog.error(
                "Không ghi được lời phiên dịch: \(String(describing: error), privacy: .public)")
        }
    }

    private func writeEntries(_ data: Data) {
        guard let entries, !data.isEmpty else { return }
        do {
            try entries.write(contentsOf: data)
        } catch {
            transcriptLog.error(
                "Không ghi được Bản chép buổi nhóm: \(String(describing: error), privacy: .public)")
        }
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }
}
