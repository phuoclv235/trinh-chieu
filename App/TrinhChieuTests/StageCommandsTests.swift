import Testing

@testable import TrinhChieu

@Suite("Đếm ngược màn hình nhắc: đọc phút giây")
struct StageCommandsTests {
    @Test("Phút, phút:giây, giây; ngoài khoảng hay sai dạng là nil")
    func parse() {
        #expect(CountdownInput.seconds("5") == 300)
        #expect(CountdownInput.seconds(" 4:30 ") == 270)
        #expect(CountdownInput.seconds("4.05") == 245)
        #expect(CountdownInput.seconds("90s") == 90)
        #expect(CountdownInput.seconds("0:59") == 59)
        #expect(CountdownInput.seconds("0") == nil)
        #expect(CountdownInput.seconds("5:75") == nil)
        #expect(CountdownInput.seconds("abc") == nil)
        #expect(CountdownInput.seconds("") == nil)
        #expect(CountdownInput.seconds("1:2:3") == nil)
        #expect(CountdownInput.seconds("100000") == nil)
        #expect(CountdownInput.text(270) == "04:30")
    }

    @Test("G39: số phút cực lớn không tràn số làm văng app; giá trị hỏng trong cài đặt hiện 00:00")
    func hugeValues() {
        #expect(CountdownInput.seconds("9223372036854775807:00") == nil)
        #expect(CountdownInput.seconds("153722867280912930:59") == nil)
        #expect(CountdownInput.seconds("-5:00") == nil)
        #expect(CountdownInput.seconds("9223372036854775807") == nil)
        #expect(CountdownInput.text(.infinity) == "00:00")
        #expect(CountdownInput.text(.nan) == "00:00")
        #expect(CountdownInput.text(1e300) == "1440:00")
    }

    @Test("Ô đếm ngược của dải màn hình: chuỗi phút:giây, âm có dấu trừ")
    func cellText() {
        #expect(StageCell.countdownText(seconds: 298) == "4:58")
        #expect(StageCell.countdownText(seconds: 0) == "0:00")
        #expect(StageCell.countdownText(seconds: -12) == "−0:12")
    }
}
