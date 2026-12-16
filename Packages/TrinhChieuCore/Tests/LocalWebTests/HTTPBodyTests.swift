import Foundation
import Testing

@testable import LocalWeb

@Suite("Giai đoạn 5 X1: bộ đọc HTTP nhận thân")
struct HTTPBodyTests {
    private func post(_ body: String, length: Int? = nil, extra: String = "") -> [UInt8] {
        let count = length ?? body.utf8.count
        return Array("POST /api/action HTTP/1.1\r\nContent-Length: \(count)\r\n\(extra)\r\n\(body)".utf8)
    }

    @Test("Thân đủ: trả yêu cầu kèm thân đúng từng byte")
    func fullBody() {
        var parser = HTTPRequestParser(maxBody: HTTPRequestParser.remoteBodyLimit)
        let result = parser.feed(post("{\"seq\":1}"))
        guard case .request(let request) = result else {
            Issue.record("không đọc được: \(result)")
            return
        }
        #expect(request.method == "POST" && request.path == "/api/action")
        #expect(request.body == Array("{\"seq\":1}".utf8))
    }

    @Test("Thân thiếu: needMore; nạp từng byte tới đủ thì xong")
    func byteByByte() {
        var parser = HTTPRequestParser(maxBody: 64)
        let bytes = post("{\"a\":true}")
        for byte in bytes.dropLast() {
            #expect(parser.feed([byte]) == .needMore)
        }
        guard case .request(let request) = parser.feed([bytes[bytes.count - 1]]) else {
            Issue.record("không đọc được")
            return
        }
        #expect(request.body == Array("{\"a\":true}".utf8))
    }

    @Test("Thân quá trần: 413; trần 4 KB cho lệnh remote")
    func tooLarge() {
        var parser = HTTPRequestParser(maxBody: HTTPRequestParser.remoteBodyLimit)
        #expect(parser.feed(post("", length: 4_097)) == .reject(413))
        var exact = HTTPRequestParser(maxBody: HTTPRequestParser.remoteBodyLimit)
        let body = String(repeating: "x", count: 4_096)
        guard case .request(let request) = exact.feed(post(body)) else {
            Issue.record("thân đúng trần phải nhận")
            return
        }
        #expect(request.body.count == 4_096)
    }

    @Test("Transfer-Encoding: 400; Content-Length sai: 400")
    func badFraming() {
        var chunked = HTTPRequestParser(maxBody: 64)
        #expect(chunked.feed(post("abc", extra: "Transfer-Encoding: chunked\r\n")) == .reject(400))
        for bad in ["-1", "abc", "1 2", "", "9999999999"] {
            var parser = HTTPRequestParser(maxBody: 64)
            let bytes = Array("POST / HTTP/1.1\r\nContent-Length: \(bad)\r\n\r\n".utf8)
            #expect(parser.feed(bytes) == .reject(400), "Content-Length \(bad)")
        }
    }

    @Test("maxBody 0 (trang phụ đề): thân khác 0 vẫn 400; Content-Length 0 nhận")
    func noBodyMode() {
        var parser = HTTPRequestParser()
        #expect(parser.feed(post("hello")) == .reject(400))
        var empty = HTTPRequestParser()
        guard case .request(let request) = empty.feed(post("", length: 0)) else {
            Issue.record("Content-Length 0 phải nhận")
            return
        }
        #expect(request.body.isEmpty)
    }

    @Test("maxBody bị kẹp trong 0...64 KB")
    func clamp() {
        #expect(HTTPRequestParser(maxBody: -5).maxBody == 0)
        #expect(HTTPRequestParser(maxBody: 1_000_000).maxBody == HTTPRequestParser.maxBodyLimit)
    }

    @Test("Byte thừa sau thân bị bỏ; sau khi xong bộ đọc giữ nguyên kết quả")
    func trailingBytes() {
        var parser = HTTPRequestParser(maxBody: 64)
        let first = parser.feed(post("ab") + Array("rác".utf8))
        guard case .request(let request) = first else {
            Issue.record("không đọc được")
            return
        }
        #expect(request.body == Array("ab".utf8))
        #expect(parser.feed(Array("thêm".utf8)) == first)
    }
}
