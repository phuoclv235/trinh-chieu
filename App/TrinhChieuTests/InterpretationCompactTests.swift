import CoreModel
import Testing

@testable import TrinhChieu

@Suite("Câu dịch mới nhất ở ô Phiên dịch thu gọn (T1.20)")
struct InterpretationCompactTests {
    @Test("Một chiều lấy dòng cuối của ngôn ngữ đích; hai chiều lấy mỗi ngôn ngữ một dòng có nhãn; dòng trống bỏ qua")
    func latestText() {
        let frame = CaptionFrameSnapshot(lines: [
            "vi": ["Xin chào", "Chúa ban phước"],
            "en": ["Hello", "God bless", "  "],
        ])
        #expect(InterpretationCompactBlock.latestText(frame, direction: .vietnameseToEnglish) == "God bless")
        #expect(InterpretationCompactBlock.latestText(frame, direction: .englishToVietnamese) == "Chúa ban phước")
        #expect(
            InterpretationCompactBlock.latestText(frame, direction: .both) == "EN God bless\nVI Chúa ban phước")
        #expect(InterpretationCompactBlock.latestText(CaptionFrameSnapshot(), direction: .both).isEmpty)
    }
}
