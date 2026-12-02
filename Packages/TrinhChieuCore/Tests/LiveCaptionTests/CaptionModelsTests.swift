import Foundation
import Testing

@testable import LiveCaption

@Suite("Mô hình phụ đề")
struct CaptionModelsTests {
    @Test("Lời gốc được chuẩn hoá NFC")
    func transcriptIsNFC() {
        let decomposed = "Gia\u{0306}ng"  // "Giăng" dạng tổ hợp rời
        let segment = TranscriptSegment(
            language: .vietnamese, text: decomposed, isFinal: true, startTime: 0, endTime: 1)
        #expect(segment.text.unicodeScalars.count == 5)
        #expect(segment.text == "Giăng")
    }

    @Test("Yêu cầu dịch giữ tối đa 8 đoạn ngữ cảnh gần nhất")
    func translationContextIsCapped() {
        let context = (1...9).map { "Câu \($0)" }
        let request = TranslationRequest(text: "Mười", source: .vietnamese, target: .english, context: context)
        #expect(request.context == Array(context.suffix(8)))
    }

    @Test("Ngôn ngữ làm khoá từ điển JSON là chuỗi mã")
    func languageAsDictionaryKey() throws {
        let frame = CaptionFrame(lines: [
            .vietnamese: [CaptionLine(id: UUID(), text: "Xin chào", readyAt: Date(timeIntervalSince1970: 0))]
        ])
        let data = try JSONEncoder().encode(frame)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let lines = try #require(object["lines"] as? [String: Any])
        #expect(lines.keys.sorted() == ["vi"])
        #expect(try JSONDecoder().decode(CaptionFrame.self, from: data) == frame)
    }

    @Test("Khung có danh sách rỗng vẫn là khung rỗng")
    func frameEmptiness() {
        #expect(CaptionFrame().isEmpty)
        #expect(CaptionFrame(lines: [.english: []]).isEmpty)
        #expect(!CaptionFrame(lines: [.english: [CaptionLine(id: UUID(), text: "Hi", readyAt: Date())]]).isEmpty)
    }
}
