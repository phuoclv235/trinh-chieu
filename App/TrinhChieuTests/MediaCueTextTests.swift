import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("N3b.2: chữ của mốc trên clip")
struct MediaCueTextTests {
    @Test("Đọc giờ m:ss, số giây; chữ lạ trả nil")
    func parseClock() {
        #expect(MediaCueText.parseClock("1:30") == 90)
        #expect(MediaCueText.parseClock(" 0:05 ") == 5)
        #expect(MediaCueText.parseClock("45") == 45)
        #expect(MediaCueText.parseClock("1:2:3") == nil)
        #expect(MediaCueText.parseClock("a:10") == nil)
        #expect(MediaCueText.parseClock("-3") == nil)
        #expect(MediaCueText.parseClock("") == nil)
    }

    @Test("Thời điểm, cách tính, việc làm, nhãn mặc định")
    func texts() {
        let start = MediaCue(anchor: .fromStart(150), label: "Nhắc ban hát lên bục", effect: .nextSlide)
        let end = MediaCue(anchor: .fromEnd(30), effect: .stageMessage("Còn 30 giây", hold: 10))
        #expect(MediaCueText.time(start) == "2:30")
        #expect(MediaCueText.anchor(start) == "từ đầu")
        #expect(MediaCueText.time(end) == "còn 0:30")
        #expect(MediaCueText.anchor(end) == "tính lùi")
        #expect(MediaCueText.label(start) == "Nhắc ban hát lên bục")
        #expect(MediaCueText.label(end) == "Còn 30 giây")
        #expect(MediaCueText.effect(end.effect, macroName: nil) == "Lời nhắn lên màn hình nhắc · 10 giây")
        #expect(MediaCueText.effect(.runMacro(UUID()), macroName: "Đèn xem clip") == "Thao tác nhanh “Đèn xem clip”")
        #expect(MediaCueText.effect(.runMacro(UUID()), macroName: nil) == "Thao tác nhanh đã bị xoá · bỏ qua")
        #expect(MediaCueText.effect(.nextItem, macroName: nil) == "Sang mục kế trong chương trình")
        let blank = MediaCue(anchor: .fromStart(65), effect: .nextSlide)
        #expect(MediaCueText.label(blank) == "Mốc 1:05")
    }
}
