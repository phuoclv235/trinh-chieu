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
}
