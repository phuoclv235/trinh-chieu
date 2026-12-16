import Foundation
import Testing

@testable import ControlWeb

@Suite("Giai đoạn 5 X2: giữ remote trong mạng nội bộ")
struct PeerPolicyTests {
    @Test("Địa chỉ nội bộ được nhận")
    func local() {
        let addresses = [
            "10.1.2.3", "172.16.0.1", "172.31.255.254", "192.168.1.20", "169.254.3.4", "127.0.0.1", "::1",
            "fe80::1c2b:3a4f:fe5d:6e7f%en0", "FD12:3456::1", "fc00::1", "::ffff:192.168.0.9", "[::1]",
        ]
        for address in addresses {
            #expect(PeerPolicy.isLocal(address), "\(address)")
        }
    }

    @Test("Địa chỉ công cộng và chuỗi lạ bị từ chối")
    func publicAddresses() {
        let addresses = [
            "8.8.8.8", "172.32.0.1", "172.15.9.9", "192.169.1.1", "100.64.0.1", "2001:4860:4860::8888",
            "::ffff:8.8.8.8", "", "localhost", "192.168.1", "fe80", "fec0::1", "::", "1.2.3.4.5", "abc::xyz",
        ]
        for address in addresses {
            #expect(!PeerPolicy.isLocal(address), "\(address)")
        }
    }

    @Test("Host: địa chỉ của máy hoặc tên .local; cổng bỏ qua; lạ thì không (chống DNS rebinding)")
    func host() {
        let local = ["192.168.1.20", "fe80::1"]
        #expect(PeerPolicy.isAllowedHost("192.168.1.20:8717", localAddresses: local, hostName: "May-Chieu"))
        #expect(PeerPolicy.isAllowedHost("[fe80::1]:8717", localAddresses: local, hostName: nil))
        #expect(PeerPolicy.isAllowedHost("may-chieu.local:8717", localAddresses: local, hostName: "May-Chieu"))
        #expect(PeerPolicy.isAllowedHost("May-Chieu.local", localAddresses: local, hostName: "may-chieu.local"))
        #expect(!PeerPolicy.isAllowedHost("evil.example.com:8717", localAddresses: local, hostName: "May-Chieu"))
        #expect(!PeerPolicy.isAllowedHost("192.168.1.21:8717", localAddresses: local, hostName: nil))
        #expect(!PeerPolicy.isAllowedHost(nil, localAddresses: local, hostName: nil))
        #expect(!PeerPolicy.isAllowedHost("", localAddresses: local, hostName: nil))
    }

    @Test("Origin phải trùng Host")
    func origin() {
        #expect(PeerPolicy.isAllowedOrigin("http://192.168.1.20:8717", host: "192.168.1.20:8717"))
        #expect(!PeerPolicy.isAllowedOrigin("http://192.168.1.20:8718", host: "192.168.1.20:8717"))
        #expect(!PeerPolicy.isAllowedOrigin("https://192.168.1.20:8717", host: "192.168.1.20:8717"))
        #expect(!PeerPolicy.isAllowedOrigin(nil, host: "192.168.1.20:8717"))
        #expect(!PeerPolicy.isAllowedOrigin("null", host: "192.168.1.20:8717"))
    }
}

@Suite("Giai đoạn 5 X2: chống bấm đúp, giới hạn tốc độ")
struct RemoteCommandLedgerTests {
    let start = Date(timeIntervalSince1970: 5_000)

    @Test("seq lặp không chạy hai lần: trả lại kết quả cũ")
    func duplicate() {
        var ledger = RemoteCommandLedger()
        #expect(ledger.check(device: "a", seq: 1, now: start) == .proceed)
        ledger.record(device: "a", seq: 1, result: .applied)
        #expect(ledger.check(device: "a", seq: 1, now: start) == .duplicate(.applied))
        #expect(ledger.check(device: "b", seq: 1, now: start) == .proceed)
        #expect(ledger.lastSeq(device: "a") == 1)
    }

    @Test("seq cũ hơn phần còn nhớ: stale; nhớ tối đa 64")
    func stale() {
        var ledger = RemoteCommandLedger()
        for seq in 1...100 {
            let now = start.addingTimeInterval(Double(seq))
            #expect(ledger.check(device: "a", seq: seq, now: now) == .proceed)
            ledger.record(device: "a", seq: seq, result: .ignored("locked"))
        }
        let later = start.addingTimeInterval(200)
        #expect(ledger.check(device: "a", seq: 10, now: later) == .stale)
        #expect(ledger.check(device: "a", seq: 50, now: later) == .duplicate(.ignored("locked")))
        #expect(ledger.check(device: "a", seq: 101, now: later) == .proceed)
    }

    @Test("Quá 20 lệnh mỗi giây: 429; sang giây sau chạy lại được")
    func rate() {
        var ledger = RemoteCommandLedger()
        for seq in 1...20 {
            #expect(ledger.check(device: "a", seq: seq, now: start) == .proceed)
            ledger.record(device: "a", seq: seq, result: .applied)
        }
        #expect(ledger.check(device: "a", seq: 21, now: start.addingTimeInterval(0.5)) == .rateLimited)
        #expect(ledger.check(device: "a", seq: 21, now: start.addingTimeInterval(1)) == .proceed)
    }

    @Test("Quên thiết bị bị gỡ")
    func forget() {
        var ledger = RemoteCommandLedger()
        ledger.record(device: "a", seq: 5, result: .applied)
        ledger.forget(device: "a")
        #expect(ledger.lastSeq(device: "a") == 0)
        #expect(ledger.check(device: "a", seq: 1, now: start) == .proceed)
    }
}
