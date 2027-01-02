import Testing

@testable import CoreModel

struct ZoomSwitchHoldTests {
    @Test("Đổi phòng rồi về trong vài giây: giữ khung, có hình thì chuyển mờ 0,4 giây rồi hình thật")
    func quickReturn() {
        var hold = ZoomSwitchHold()
        #expect(hold.update(switching: false, hasLive: true, now: .seconds(0)) == .live)
        #expect(hold.update(switching: true, hasLive: false, now: .seconds(1)) == .holding)
        #expect(hold.update(switching: true, hasLive: false, now: .seconds(4)) == .holding)
        // Đã về phòng chính nhưng chưa có hình (đang xin quyền ghi): vẫn giữ.
        #expect(hold.update(switching: false, hasLive: false, now: .seconds(5)) == .holding)
        #expect(hold.update(switching: false, hasLive: true, now: .seconds(6)) == .fadingIn(snapshotOpacity: 1))
        #expect(
            hold.update(switching: false, hasLive: true, now: .milliseconds(6_200)) == .fadingIn(snapshotOpacity: 0.5))
        #expect(hold.update(switching: false, hasLive: true, now: .milliseconds(6_400)) == .live)
        #expect(!hold.isActive)
    }

    @Test("Quá 30 giây chưa về: mờ khung đóng băng trong 1 giây cho nền lộ ra; có hình lại thì hiện thẳng")
    func longHold() {
        var hold = ZoomSwitchHold()
        _ = hold.update(switching: true, hasLive: false, now: .seconds(0))
        #expect(hold.update(switching: true, hasLive: false, now: .seconds(29)) == .holding)
        #expect(
            hold.update(switching: true, hasLive: false, now: .milliseconds(30_500))
                == .fadingOut(snapshotOpacity: 0.5))
        #expect(hold.update(switching: true, hasLive: false, now: .seconds(32)) == .released)
        #expect(!hold.update(switching: true, hasLive: false, now: .seconds(40)).usesSnapshot)
        #expect(hold.update(switching: false, hasLive: true, now: .seconds(41)) == .live)
        #expect(!hold.isActive)
    }

    @Test("Bị xếp lại giữa lúc chuyển mờ: giữ tiếp, hạn 30 giây tính từ đầu lượt")
    func switchAgainWhileFading() {
        var hold = ZoomSwitchHold()
        _ = hold.update(switching: true, hasLive: false, now: .seconds(0))
        _ = hold.update(switching: false, hasLive: true, now: .seconds(3))
        #expect(hold.update(switching: true, hasLive: true, now: .milliseconds(3_100)) == .holding)
        #expect(hold.update(switching: true, hasLive: false, now: .seconds(29)) == .holding)
        #expect(hold.update(switching: true, hasLive: false, now: .seconds(32)) == .released)
    }
}
