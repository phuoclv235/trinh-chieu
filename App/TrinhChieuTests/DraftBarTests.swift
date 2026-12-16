import Foundation
import Testing

@testable import TrinhChieu

@Suite("Dải nháp của trình soạn (T1.14)")
struct DraftBarTests {
    @Test("Trạng thái theo đang lên màn, Live, bản giữ, sửa ở nơi khác")
    func states() {
        #expect(DraftBarModel.state(onAir: false, holdsLive: true, hasHeld: false, externalChange: false) == .hidden)
        #expect(DraftBarModel.state(onAir: true, holdsLive: true, hasHeld: false, externalChange: false) == .onAirClean)
        #expect(DraftBarModel.state(onAir: true, holdsLive: false, hasHeld: false, externalChange: false) == .live)
        #expect(DraftBarModel.state(onAir: true, holdsLive: true, hasHeld: true, externalChange: false) == .draft)
        // Thôi lên màn mà nháp còn: dải vẫn hiện để Áp dụng hoặc Bỏ nháp.
        #expect(DraftBarModel.state(onAir: false, holdsLive: true, hasHeld: true, externalChange: false) == .draft)
        #expect(DraftBarModel.state(onAir: true, holdsLive: true, hasHeld: true, externalChange: true) == .conflict)
    }
}
