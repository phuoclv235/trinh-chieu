import Foundation
import Testing

@testable import ControlWeb

@Suite("TM.14 PR 2: cài đặt đang áp, trần kết nối và nhật ký từ chối của dải VPN")
struct RemoteGateTests {
    @Test("Khoá thử: có thì một mình nó quyết định; rỗng, sai dạng, quá rộng, quá 4 dải là tắt; vắng thì theo cài đặt")
    func effective() throws {
        let saved = try RemoteRangeTests.access("100.64.0.0/24")
        #expect(RemoteAccess.effective(saved: saved, testField: nil) == saved)
        #expect(RemoteAccess.effective(saved: .off, testField: nil) == .off)
        #expect(
            try RemoteAccess.effective(saved: .off, testField: "10.8.0.0/24, 100.64.0.0/24")
                == RemoteRangeTests.access("10.8.0.0/24,100.64.0.0/24"))
        for bad in [
            "", " , ", "rác", "10.8.0.0", "10.0.0.0/8", "0.0.0.0/0", "127.0.0.0/16", "10.8.0.0/24,rác",
            "10.8.0.0/24,10.8.1.0/24,10.8.2.0/24,10.8.3.0/24,10.8.4.0/24",
        ] {
            #expect(RemoteAccess.effective(saved: saved, testField: bad) == .off, "\(bad)")
        }
    }

    @Test(
        "Lệnh điều khiển (OSC): bật thì dải VPN bị chặn kể cả RFC1918, mạng nội bộ khác không đổi; tắt thì y như isLocal"
    )
    func control() throws {
        let addresses = [
            "10.8.0.12", "::ffff:10.8.0.12", "10.8.0.12%utun3", "100.64.0.7", "10.8.1.12", "192.168.1.20", "127.0.0.1",
            "::1", "fe80::1%en0", "192.0.2.1", "rác", "",
        ]
        let box = RemoteAccessBox()
        for address in addresses {
            #expect(box.allowsControl(address) == PeerPolicy.isLocal(address), "\(address)")
        }
        let access = try RemoteRangeTests.access("10.8.0.0/24,100.64.0.0/24")
        #expect(box.set(access))
        #expect(!box.set(access))
        #expect(box.value == access)
        let allowed = addresses.filter { box.allowsControl($0) }
        #expect(allowed == ["10.8.1.12", "192.168.1.20", "127.0.0.1", "::1", "fe80::1%en0"])
        #expect(box.set(.off))
        #expect(box.allowsControl("10.8.0.12"))
    }

    @Test("Trần 12 mỗi địa chỉ trước xác thực; xác thực xong trả chỗ địa chỉ và tính theo thiết bị")
    func limiter() throws {
        let limiter = RemoteConnectionLimiter()
        var first: [RemoteConnectionLimiter.Ticket] = []
        for _ in 0..<12 {
            first.append(try #require(limiter.open(address: "10.8.0.1")))
        }
        #expect(limiter.open(address: "10.8.0.1") == nil)
        #expect(limiter.open(address: "10.8.0.2") != nil)
        // Hai máy con sau một địa chỉ (NAT): mỗi máy đủ 12 kết nối riêng.
        for ticket in first {
            #expect(limiter.identify(ticket, device: "A"))
            #expect(limiter.identify(ticket, device: "A"))
        }
        let extra = try #require(limiter.open(address: "10.8.0.1"))
        #expect(!limiter.identify(extra, device: "A"))
        #expect(limiter.identify(extra, device: "B"))
        limiter.close(first[0])
        limiter.close(first[0])
        #expect(!limiter.identify(first[0], device: "B"))
        let again = try #require(limiter.open(address: "10.8.0.1"))
        #expect(limiter.identify(again, device: "A"))
        let over = try #require(limiter.open(address: "10.8.0.1"))
        #expect(!limiter.identify(over, device: "A"))
        // Bị từ chối theo thiết bị thì vẫn giữ chỗ của địa chỉ tới khi đóng.
        for _ in 0..<11 {
            #expect(limiter.open(address: "10.8.0.1") != nil)
        }
        #expect(limiter.open(address: "10.8.0.1") == nil)
        limiter.close(over)
        #expect(limiter.open(address: "10.8.0.1") != nil)
    }

    @Test("Nhật ký từ chối: dòng đầu ngay, sau đó tối đa một dòng mỗi phút kèm số lần gộp")
    func refusals() {
        var log = RefusalLog()
        #expect(log.note(now: 100) == 1)
        for step in 1...50 {
            #expect(log.note(now: 100 + Double(step)) == nil)
        }
        #expect(log.note(now: 160) == 51)
        #expect(log.note(now: 161) == nil)
        #expect(log.note(now: 1000) == 2)
    }
}
