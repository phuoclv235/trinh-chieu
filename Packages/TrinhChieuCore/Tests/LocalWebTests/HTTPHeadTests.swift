import Foundation
import Testing

@testable import LocalWeb

@Suite("Giai đoạn 5 X3: phần đầu trả lời, địa chỉ của máy")
struct HTTPHeadTests {
    @Test("Trả một lần có độ dài và đóng; luồng giữ kết nối, không có độ dài")
    func heads() {
        let full = String(
            decoding: HTTPHead.full(status: 429, headers: ["Retry-After": "1"], body: Data("ab".utf8)),
            as: UTF8.self)
        #expect(full.hasPrefix("HTTP/1.1 429 Too Many Requests\r\n"))
        #expect(full.contains("Content-Length: 2\r\n"))
        #expect(full.contains("Connection: close\r\n"))
        #expect(full.hasSuffix("\r\n\r\nab"))
        let stream = String(
            decoding: HTTPHead.data(status: 200, headers: ["Content-Length": "9"], contentLength: nil), as: UTF8.self)
        #expect(!stream.contains("Content-Length"))
        #expect(stream.contains("Connection: keep-alive\r\n"))
    }

    @Test("Tiêu đề mang xuống dòng bị bỏ (chống chèn tiêu đề)")
    func headerInjection() {
        let text = String(
            decoding: HTTPHead.data(status: 200, headers: ["X-A": "1\r\nSet-Cookie: x"], contentLength: 0),
            as: UTF8.self)
        #expect(!text.contains("Set-Cookie"))
        #expect(!text.contains("X-A"))
    }

    @Test("Chuẩn hoá địa chỉ máy gọi")
    func normalize() {
        #expect(LocalAddresses.normalize("fe80::1%en0") == "fe80::1")
        #expect(LocalAddresses.normalize("::ffff:192.168.1.5") == "192.168.1.5")
        #expect(LocalAddresses.normalize("[FE80::AB]") == "fe80::ab")
        #expect(LocalAddresses.normalize("192.168.1.5") == "192.168.1.5")
    }

    @Test("Địa chỉ của máy có loopback và không trùng")
    func current() {
        let addresses = LocalAddresses.current()
        #expect(addresses.contains("127.0.0.1") || addresses.isEmpty)
        #expect(Set(addresses).count == addresses.count)
        #expect(!addresses.contains { $0.contains("%") })
    }
}
