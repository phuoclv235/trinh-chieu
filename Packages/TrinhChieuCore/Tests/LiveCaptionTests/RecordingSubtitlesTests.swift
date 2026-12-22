import Foundation
import Testing

@testable import LiveCaption

/// Phụ đề đi kèm bản ghi hình (TG.1 + TA.3). Câu tự đặt.
@Suite("Phụ đề cạnh bản ghi hình: mốc theo phần ghi, gộp nhiều lần phiên dịch")
struct RecordingSubtitlesTests {
    let t0 = Date(timeIntervalSince1970: 1_795_000_000)

    func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    func source(_ text: String, _ start: Double, _ end: Double, _ language: CaptionLanguage = .vietnamese)
        -> TranscriptEntry
    {
        TranscriptEntry(
            kind: .source, at: at(end), start: at(start), end: at(end), language: language, text: text, unitID: UUID())
    }

    func translation(_ text: String, _ start: Double) -> TranscriptEntry {
        TranscriptEntry(
            kind: .translation, at: at(start), start: at(start), language: .english, text: text, lineID: UUID())
    }

    func document(_ entries: [TranscriptEntry]) -> TranscriptDocument {
        let data = entries.reduce(into: Data()) { $0.append(TranscriptCoding.encodeLine($1)) }
        return TranscriptCoding.decode(data)
    }

    @Test("Mốc 0 là lúc phần ghi bắt đầu; câu trước đó bị bỏ, câu sau lúc dừng bị bỏ")
    func window() throws {
        let doc = document([
            source("Câu trước khi ghi", 0, 3),
            source("Chào mừng cả nhà", 12, 15),
            source("Câu sau khi dừng", 80, 83),
        ])
        let files = RecordingSubtitles.files(from: [doc], start: at(10), end: at(70))
        let vi = try #require(files.first { $0.language == .vietnamese })
        #expect(vi.cueCount == 1)
        #expect(vi.srt.contains("00:00:02,000 --> 00:00:05,000"))
        #expect(vi.srt.contains("Chào mừng cả nhà"))
        #expect(!vi.srt.contains("trước khi ghi"))
        #expect(!vi.srt.contains("sau khi dừng"))
    }

    @Test("Câu vắt qua lúc dừng thì cắt về cuối phần ghi")
    func clipsAtEnd() throws {
        let files = RecordingSubtitles.files(
            from: [document([source("Câu cuối cùng của phần", 8, 14)])], start: at(0), end: at(10))
        let vi = try #require(files.first)
        #expect(vi.srt.contains("00:00:08,000 --> 00:00:10,000"))
    }

    @Test("Gộp hai lần phiên dịch; mỗi ngôn ngữ một tệp; không có câu thì không có tệp")
    func mergesAndSplits() {
        let first = document([source("Lần một", 5, 7), translation("First time", 7)])
        let second = document([source("Lần hai", 40, 42)])
        let files = RecordingSubtitles.files(from: [second, first], start: at(0), end: at(60))
        #expect(files.map(\.language) == [.vietnamese, .english])
        #expect(files.first?.cueCount == 2)
        #expect(RecordingSubtitles.files(from: [], start: at(0), end: at(60)).isEmpty)
        #expect(RecordingSubtitles.files(from: [first], start: at(10), end: at(10)).isEmpty)
    }
}
