import Foundation

/// Phụ đề đi kèm bản ghi hình (TG.1 + TA.3): mỗi phần ghi `.mov` có thêm `<tên>.vi.srt`, `<tên>.en.srt` lấy từ Bản chép
/// buổi nhóm của các lần phiên dịch chạy trong lúc ghi, mốc 0 là lúc phần ghi bắt đầu. Tải bản ghi lên YouTube thì
/// chọn tệp `.srt` làm phụ đề, không phải canh giờ lại.
public enum RecordingSubtitles {
    /// Một tệp phụ đề cần ghi: hậu tố ngôn ngữ (`vi`, `en`) và nội dung `.srt`.
    public struct File: Sendable, Hashable {
        public var language: CaptionLanguage
        public var srt: String
        public var cueCount: Int
    }

    /// Gộp các Bản chép (một buổi có thể bật tắt phiên dịch nhiều lần, mỗi lần một tệp) rồi dựng phụ đề cho phần ghi
    /// từ `start` tới `end`. Phụ đề bắt đầu từ lúc `end` trở đi bị bỏ, phụ đề vắt qua `end` cắt về `end`. Ngôn ngữ
    /// không có câu nào thì không có tệp. Thứ tự: theo ngôn ngữ xuất hiện trước.
    public static func files(
        from documents: [TranscriptDocument], start: Date, end: Date, options: SubtitleOptions = .init()
    ) -> [File] {
        let duration = end.timeIntervalSince(start)
        guard duration > 0 else { return [] }
        var merged = TranscriptDocument()
        for document in documents {
            merged.entries.append(contentsOf: document.entries)
            for language in document.languages where !merged.languages.contains(language) {
                merged.languages.append(language)
            }
        }
        merged.entries = merged.entries.enumerated()
            .sorted { $0.element.time == $1.element.time ? $0.offset < $1.offset : $0.element.time < $1.element.time }
            .map(\.element)
        var result: [File] = []
        for language in merged.languages where language != .undetermined {
            var cues = TranscriptExport.cues(merged, language: language, origin: start, options: options)
                .filter { $0.start < duration }
            for index in cues.indices {
                cues[index].end = min(cues[index].end, duration)
                cues[index].index = index + 1
            }
            cues.removeAll { $0.end - $0.start < 0.05 }
            for index in cues.indices { cues[index].index = index + 1 }
            guard !cues.isEmpty else { continue }
            result.append(File(language: language, srt: TranscriptExport.srt(cues), cueCount: cues.count))
        }
        return result
    }
}
