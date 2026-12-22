import Foundation
import LocalWeb
import Testing

@testable import ControlWeb

@Suite("TM.14: dải địa chỉ VPN và lọc máy gọi")
struct RemoteRangeTests {
    static func access(_ field: String, enabled: Bool = true) throws -> RemoteAccess {
        RemoteAccess(enabled: enabled, ranges: try RemoteAccess.parse(field).get())
    }

    @Test("TM.14m: ô dải VPN để trống là tắt; bỏ một dải đang bật thì phải hỏi ngắt máy con")
    func fieldState() throws {
        let both = try Self.access("10.8.0.0/24, 100.64.0.0/24")
        #expect(both.fieldText == "10.8.0.0/24, 100.64.0.0/24")
        let one = RemoteAccess(field: Array(both.ranges.prefix(1)))
        let none = RemoteAccess(field: [])
        #expect(one.enabled && !none.enabled && none.fieldText.isEmpty)
        #expect(both.losesRange(changingTo: one) && both.losesRange(changingTo: none))
        #expect(!one.losesRange(changingTo: both) && !none.losesRange(changingTo: one))
        #expect(RemoteAccess(enabled: false, ranges: both.ranges).fieldText.isEmpty)
    }

    @Test("Dải đúng: chuẩn hoá bit ngoài tiền tố, IPv6 viết gọn")
    func normalized() {
        let cases = [
            "10.8.0.0/24": "10.8.0.0/24", "10.8.0.77/24": "10.8.0.0/24", " 10.8.255.255/16 ": "10.8.0.0/16",
            "192.0.2.9/32": "192.0.2.9/32", "100.64.0.0/24": "100.64.0.0/24",
            "2001:DB8:0:1::5/64": "2001:db8:0:1::/64", "fd00:0:0:0:0:0:0:1/128": "fd00::1/128",
            "2001:db8:1:2:3:4:5:6/128": "2001:db8:1:2:3:4:5:6/128", "2001:db8::1:0:0:1/128": "2001:db8::1:0:0:1/128",
            "2001:db8:0:0:1::/80": "2001:db8:0:0:1::/80", "2001:db8:ffff::/48": "2001:db8:ffff::/48",
        ]
        for (text, expected) in cases {
            #expect(RemoteRange(text)?.text == expected, "\(text)")
            #expect(RemoteRange(expected) == RemoteRange(text))
        }
    }

    @Test("Dải sai dạng bị từ chối")
    func malformed() {
        let texts = [
            "", "/", "/24", "10.8.0.0", "10.8.0.0/", "10.8.0.0/33", "10.8.0.0/-1", "10.8.0.0/+24", "10.8.0.0/024",
            "10.8.0.0/24/24", "10.8.0/24", "10.8.0.0.0/24", "10.8.0.256/24", "010.8.0.0/24", "10.8.00.0/24",
            "10.8.0.0 /24", "10.8.0.0/ 24", "10.8.0.0/2 4", "10.8.0.0/٢٤", "10.8.0.0/24%en0", "10.8.0.0%en0/24",
            "vpn.example/24", "[2001:db8::]/64", "2001:db8::/129", "2001:db8::%en0/64", "2001:db8:::/64",
            "2001::db8::/64", "2001:db8/64", "2001:db8:1:2:3:4:5:6:7/64", "1:2:3:4:5:6:7::8/64", "2001:dbg::/64",
            "2001:db8:12345::/64", "2001:db8:1.2.3.4::/64", ":2001:db8::/64", "*", "10.8.0.0-10.8.0.9",
            String(repeating: "1", count: 100) + "/24",
        ]
        for text in texts {
            #expect(RemoteRange(text) == nil, "\(text)")
            #expect(RemoteAccess.parse(text.isEmpty ? "x" : text) == .failure(.invalid), "\(text)")
        }
    }

    @Test("Dải rộng hơn /16 (IPv4) hay /48 (IPv6) bị từ chối với lời báo riêng")
    func tooWide() {
        for text in ["10.0.0.0/8", "10.8.0.0/15", "0.0.0.0/0", "2001:db8::/47", "::/0", "fd00::/8"] {
            #expect(RemoteAccess.parse(text) == .failure(.tooWide), "\(text)")
        }
        #expect(RemoteRangeError.tooWide.message == "Dải quá rộng. Hãy nhập đúng dải của VPN")
        #expect(RemoteRangeError.invalid.message == "Dải không hợp lệ. Ví dụ 10.8.0.0/24")
    }

    @Test("Dải chạm loopback, liên kết cục bộ, địa chỉ rỗng, multicast hay viết IPv4 kiểu IPv6 bị từ chối")
    func forbidden() {
        let texts = [
            "127.0.0.0/16", "127.0.0.1/32", "169.254.0.0/16", "169.254.7.0/24", "0.0.0.0/16", "224.0.0.0/24",
            "255.255.255.255/32", "::1/128", "::/128", "::/48", "::/64", "::/96", "fe80::/64", "febf:1::/64",
            "fe80::1/128", "ff02::/64", "::ffff:10.8.0.0/120", "::ffff:0:0/96", "::ffff:0a08:0/112", "::fffe:0:0/95",
        ]
        for text in texts {
            #expect(RemoteAccess.parse(text) == .failure(.invalid), "\(text)")
        }
    }

    @Test("Ô nhập: nhiều dải, trùng thì bỏ, dải chồng nhau giữ cả hai, quá 4 là lỗi, một dải sai thì cả ô sai")
    func field() throws {
        #expect(try RemoteAccess.parse("").get().isEmpty)
        #expect(try RemoteAccess.parse(" , ").get().isEmpty)
        #expect(
            try RemoteAccess.parse("10.8.0.0/24, 100.64.0.0/24,10.8.0.9/24,").get().map(\.text)
                == ["10.8.0.0/24", "100.64.0.0/24"])
        #expect(try RemoteAccess.parse("10.8.0.0/16,10.8.1.0/24").get().count == 2)
        #expect(
            RemoteAccess.parse("10.8.0.0/24,10.8.1.0/24,10.8.2.0/24,10.8.3.0/24,10.8.4.0/24") == .failure(.tooMany))
        #expect(RemoteAccess.parse("10.8.0.0/24,rác") == .failure(.invalid))
        #expect(RemoteAccess.parse("10.8.0.0/24;10.8.1.0/24") == .failure(.invalid))
        #expect(RemoteAccess.parse(String(repeating: ",", count: 600)) == .failure(.invalid))
    }

    @Test("contains: biên dải, IPv4 ánh xạ trong IPv6 kể cả viết hex, ngoặc vuông, vùng; khác họ thì không")
    func contains() throws {
        let range = try #require(RemoteRange("10.8.0.0/23"))
        for address in [
            "10.8.0.0", "10.8.1.255", "::ffff:10.8.0.12", "::FFFF:10.8.0.12", "::ffff:0a08:000c",
            "0:0:0:0:0:ffff:10.8.0.12", "[::ffff:10.8.0.12]", "10.8.0.12%utun3", "::ffff:10.8.0.12%utun3",
            " 10.8.0.12 ",
        ] {
            #expect(range.contains(address), "\(address)")
        }
        for address in [
            "10.7.255.255", "10.8.2.0", "::ffff:10.8.2.0", "::10.8.0.12", "64:ff9b::10.8.0.12", "10.8.0", "",
            "10.8.0.12.", "10.8.0.12/24", "10.8.0.12:8717", "%", "[]",
            "10.8.0.12%" + String(repeating: "x", count: 80),
        ] {
            #expect(!range.contains(address), "\(address)")
        }
        let six = try #require(RemoteRange("2001:db8:0:8::/62"))
        #expect(six.contains("2001:db8:0:b:ffff::1"))
        #expect(!six.contains("2001:db8:0:c::1"))
        #expect(!six.contains("10.8.0.12"))
        let half = try #require(RemoteRange("2001:db8:0:1::/65"))
        #expect(half.contains("2001:db8:0:1:7fff::1"))
        #expect(!half.contains("2001:db8:0:1:8000::1"))
    }

    @Test("Bật: dải VPN là remote kể cả RFC1918; mạng nội bộ khác vẫn local; ngoài dải là outside")
    func originEnabled() throws {
        let access = try Self.access("10.8.0.0/24, 100.64.0.0/24, 2001:db8:0:1::/64")
        let expected: [(String, PeerOrigin)] = [
            ("10.8.0.12", .remote), ("::ffff:10.8.0.12", .remote), ("::ffff:a08:c", .remote),
            ("10.8.0.12%utun3", .remote), ("[::ffff:10.8.0.12]", .remote), ("100.64.0.7", .remote),
            ("2001:db8:0:1::9", .remote), ("10.8.1.12", .local), ("192.168.1.20", .local), ("172.16.0.4", .local),
            ("fd12::1", .local), ("::ffff:192.168.1.20", .local), ("127.0.0.1", .local), ("::1", .local),
            ("169.254.1.2", .local), ("fe80::1%en0", .local), ("100.64.1.7", .outside), ("192.0.2.1", .outside),
            ("8.8.8.8", .outside), ("2001:db8:0:2::9", .outside), ("", .outside), ("localhost", .outside),
        ]
        for (address, origin) in expected {
            #expect(PeerPolicy.origin(address, access: access) == origin, "\(address)")
        }
    }

    @Test("Bật: cách viết lạ của địa chỉ (isLocal cũ nhận khoan dung) là outside, không lọt thành mạng nội bộ")
    func originStrict() throws {
        let access = try Self.access("fd00:8:0:1::/64")
        for address in ["fd00:8:0:1:::5", "fd00:8:0:1::5::", "fd00:8:0:1:0:0:0:0:5", "fd00:8:0:1.5"] {
            #expect(PeerPolicy.isLocal(address))
            #expect(PeerPolicy.origin(address, access: access) == .outside, "\(address)")
        }
        #expect(PeerPolicy.origin("FD00:8:0:1::5%utun3", access: access) == .remote)
    }

    @Test("Dải chồng nhau: ở trong một dải là đủ")
    func overlapping() throws {
        let access = try Self.access("10.8.0.0/16, 10.8.1.0/24")
        #expect(PeerPolicy.origin("10.8.1.4", access: access) == .remote)
        #expect(PeerPolicy.origin("10.8.200.4", access: access) == .remote)
        #expect(PeerPolicy.origin("10.9.1.4", access: access) == .local)
    }

    @Test("Tắt, hay bật mà không có dải nào: đúng như isLocal, không bao giờ remote")
    func originDisabled() throws {
        let off = try Self.access("10.8.0.0/24, 100.64.0.0/24", enabled: false)
        let addresses = [
            "10.8.0.12", "100.64.0.7", "192.168.1.20", "8.8.8.8", "::1", "fe80::1%en0", "::ffff:10.8.0.12",
            "::ffff:a08:c", "fd00:8:0:1:::5", "FD12:3456::1", "[::1]", "", "rác", "2001:db8::1",
        ]
        for access in [off, .off, RemoteAccess(enabled: true, ranges: [])] {
            for address in addresses {
                let expected: PeerOrigin = PeerPolicy.isLocal(address) ? .local : .outside
                #expect(PeerPolicy.origin(address, access: access) == expected, "\(address)")
            }
        }
    }

    @Test("Chuỗi dài quá 64 ký tự là outside; 1000 chuỗi rác không sập, không bao giờ remote ngoài dải")
    func garbage() throws {
        let access = try Self.access("10.8.0.0/24")
        #expect(PeerPolicy.origin("10.0.0.1" + String(repeating: " ", count: 80), access: .off) == .outside)
        #expect(PeerPolicy.origin("10.8.0.1%" + String(repeating: "a", count: 80), access: access) == .outside)
        var state: UInt64 = 20_261_222
        func next() -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33)
        }
        let alphabet = Array("0123456789abcdef:./%[]- ,xéđ\u{0}\u{301}🙂")
        for _ in 0..<1000 {
            let text = String((0..<(next() % 70)).map { _ in alphabet[next() % alphabet.count] })
            _ = RemoteRange(text)
            _ = RemoteAccess.parse(text)
            if PeerPolicy.origin(text, access: access) == .remote {
                #expect(PeerPolicy.bareAddress(text).contains("10.8.0."), "\(text)")
            }
        }
    }

    @Test("Cài đặt: vòng kín; đọc khoan dung bỏ dải hỏng, công tắc hỏng là tắt; cắt còn 4 dải")
    func coding() throws {
        let access = try Self.access("10.8.0.0/24, 2001:db8:0:1::/64")
        let data = try JSONEncoder().encode(access)
        #expect(try JSONDecoder().decode(RemoteAccess.self, from: data) == access)
        func read(_ json: String) throws -> RemoteAccess {
            try JSONDecoder().decode(RemoteAccess.self, from: Data(json.utf8))
        }
        let mixed = try read(#"{"enabled":true,"ranges":["10.8.0.0/24",7,null,"0.0.0.0/0","127.0.0.0/24",{"a":1}]}"#)
        #expect(mixed.enabled && mixed.ranges.map(\.text) == ["10.8.0.0/24"])
        for json in ["{}", "[]", "3", #"{"enabled":"có","ranges":"10.8.0.0/24"}"#, #"{"ranges":{}}"#] {
            #expect(try read(json) == .off, "\(json)")
        }
        var many = RemoteAccess.off
        many.ranges = (0..<9).compactMap { RemoteRange("10.8.\($0 / 2).0/24") }
        #expect(many.ranges.map(\.text) == ["10.8.0.0/24", "10.8.1.0/24", "10.8.2.0/24", "10.8.3.0/24"])
    }
}

@Suite("TM.14: máy ở dải VPN chỉ tới được đường máy con")
struct RemoteAccessConnectionTests {
    let base = RemoteConnectionTests()

    func peer(_ address: String) -> RemotePeer {
        RemotePeer(address: address, localAddresses: ["192.168.1.20", "10.8.0.1"], hostName: "may-chieu")
    }

    func get(_ path: String, method: String = "GET") -> FakeTransport {
        FakeTransport(
            "\(method) \(path) HTTP/1.1\r\nHost: 10.8.0.1:8717\r\nOrigin: http://10.8.0.1:8717\r\n\r\n", chunkSize: 64)
    }

    @Test("Dải VPN: /node/… tới takeover kèm origin remote; mọi đường khác 403 thân rỗng, không hỏi trang nào khác")
    func onlyNodeRoutes() async throws {
        let access = try RemoteRangeTests.access("10.8.0.0/24, 100.64.0.0/24")
        let router = base.makeRouter()
        let touched = ClosedFlag()
        let other: RemoteConnection.OtherRoutes = { _, _ in
            await touched.mark()
            return .full(status: 200, headers: [:], body: Data("lộ".utf8))
        }
        let takeover = RemoteConnection.Takeover(
            maxBody: 65_536, handles: { $0 == "/node" || $0.hasPrefix("/node/") },
            serve: { _, peer, _ in .answered(peer.origin == .remote ? 299 : 298) })
        for address in ["10.8.0.12", "100.64.0.7", "::ffff:10.8.0.12", "10.8.0.12%utun3"] {
            let node = get("/node/events")
            #expect(
                await RemoteConnection.serve(
                    node, peer: peer(address), router: router, other: other, takeover: takeover, access: access)
                    == .answered(299), "\(address)")
            for (method, path) in [
                ("GET", "/"), ("GET", "/remote"), ("GET", "/remote/"), ("GET", "/remote/events"),
                ("GET", "/remote/state"), ("POST", "/remote/pair"), ("POST", "/remote/do"), ("GET", "/api/v1/state"),
                ("POST", "/api/v1/do"), ("GET", "/phu-de"), ("GET", "/nodes"), ("GET", "/NODE/events"),
                ("GET", "//node/events"), ("GET", "/%6eode/events"), ("GET", "/remote/../node/events"),
            ] {
                let transport = get(path, method: method)
                #expect(
                    await RemoteConnection.serve(
                        transport, peer: peer(address), router: router, other: other, takeover: takeover,
                        access: access) == .refused, "\(address) \(path)")
                let text = await transport.text
                #expect(text.hasPrefix("HTTP/1.1 403"))
                #expect(text.hasSuffix("\r\n\r\n"), "thân phải rỗng: \(path)")
                #expect(await transport.closed)
            }
        }
        #expect(await touched.count == 0)
    }

    @Test("Dải VPN mà máy con chưa bật: đóng ngay như máy lạ, không trả gì")
    func noTakeover() async throws {
        let access = try RemoteRangeTests.access("10.8.0.0/24")
        let transport = get("/remote/")
        #expect(
            await RemoteConnection.serve(transport, peer: peer("10.8.0.12"), router: base.makeRouter(), access: access)
                == .abandoned)
        #expect(await transport.sent.isEmpty)
        #expect(await transport.closed)
    }

    @Test("Ngoài dải, hay công tắc tắt với dải 100.64: đóng ngay kể cả đường /node/")
    func outside() async throws {
        let on = try RemoteRangeTests.access("100.64.0.0/24")
        let off = try RemoteRangeTests.access("100.64.0.0/24", enabled: false)
        for (address, access) in [
            ("100.64.1.7", on), ("192.0.2.4", on), ("2001:db8::1", on), ("100.64.0.7", off), ("100.64.0.7", .off),
        ] {
            let transport = get("/node/events")
            #expect(
                await RemoteConnection.serve(
                    transport, peer: peer(address), router: base.makeRouter(), takeover: base.nodeTakeover(),
                    access: access) == .abandoned)
            #expect(await transport.sent.isEmpty)
        }
    }

    @Test(
        "Tắt, hay không truyền access: máy 10.8.x vẫn là mạng nội bộ, trả lời giống từng byte; bật thì máy LAN khác không đổi"
    )
    func unchangedWhenOff() async throws {
        let off = try RemoteRangeTests.access("10.8.0.0/24", enabled: false)
        let on = try RemoteRangeTests.access("10.8.0.0/24")
        for (address, access) in [("10.8.0.12", off), ("192.168.1.50", off), ("192.168.1.50", on)] {
            for path in ["/remote", "/remote/state", "/khac", "/node/scene"] {
                let before = get(path)
                let after = get(path)
                let first = await RemoteConnection.serve(
                    before, peer: peer(address), router: base.makeRouter(), takeover: base.nodeTakeover())
                let second = await RemoteConnection.serve(
                    after, peer: peer(address), router: base.makeRouter(), takeover: base.nodeTakeover(),
                    access: access)
                #expect(first == second)
                #expect(await before.sent == after.sent, "\(address) \(path)")
            }
        }
    }

    @Test("Bảng đường remote tự chặn máy có origin remote dù địa chỉ thuộc RFC1918; origin bên gọi điền không được tin")
    func routerRefusesRemote() async throws {
        let router = base.makeRouter()
        var remote = peer("10.8.0.12")
        remote.origin = .remote
        let request = HTTPRequest(method: "GET", path: "/remote/", headers: ["host": "10.8.0.1:8717"])
        #expect(await router.respond(to: request, from: remote).status == 403)
        // Tầng mạng điền nhầm `local`: phục vụ kết nối vẫn tính lại theo cài đặt.
        remote.origin = .local
        let access = try RemoteRangeTests.access("10.8.0.0/24")
        #expect(
            await RemoteConnection.serve(
                get("/remote/"), peer: remote, router: router, takeover: base.nodeTakeover(), access: access)
                == .refused)
    }
}
