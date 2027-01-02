import Testing

@testable import CoreModel

struct ZoomBreakoutPresenceTests {
    @Test("Bị xếp vào phòng phụ: đang tự về; chủ phòng không cho về: ở lại, lời báo nói rõ; ra phòng phụ: hết báo")
    func transitions() {
        var p = ZoomBreakoutPresence.none
        p = p.after(room: "switched", code: 14)
        #expect(p == .returning)
        #expect(p.message?.contains("phòng phụ") == true)
        p = p.after(room: "stuckInBreakout", code: 0)
        #expect(p == .held)
        #expect(p.message?.contains("chờ chủ phòng") == true)
        p = p.after(room: "switched", code: 15)
        #expect(p == .regaining)
        #expect(!p.inBreakout)
        #expect(p.message?.contains("nhận lại hình") == true)
        #expect(ZoomBreakoutPresence.none.after(room: "switched", code: 15) == .none)
    }

    @Test("Rời rồi vào lại phòng chính hay tin lạ: không giữ báo sai")
    func rejoinAndUnknown() {
        #expect(ZoomBreakoutPresence.held.after(room: "rejoinMain", code: -2) == .regaining)
        #expect(ZoomBreakoutPresence.returning.after(room: "lạ", code: nil) == .returning)
        #expect(ZoomBreakoutPresence.none.after(room: "switched", code: 3) == .none)
    }
}
