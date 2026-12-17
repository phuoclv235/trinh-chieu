import Foundation
import Testing

@testable import TrinhChieu

@Suite("Ghi hình: định dạng số trên nút Ghi")
struct RecordingFormatTests {
    @Test("Thời lượng giờ:phút:giây, âm thì về 0")
    func elapsed() {
        #expect(RecordingFormat.elapsed(0) == "0:00:00")
        #expect(RecordingFormat.elapsed(4328) == "1:12:08")
        #expect(RecordingFormat.elapsed(-5) == "0:00:00")
    }

    @Test("Giờ ghi còn lại: dưới 2 giờ đếm phút")
    func hoursLeft() {
        #expect(RecordingFormat.hoursLeft(minutes: 14) == "14 phút")
        #expect(RecordingFormat.hoursLeft(minutes: 119) == "119 phút")
        #expect(RecordingFormat.hoursLeft(minutes: 3480) == "58 giờ")
    }
}
