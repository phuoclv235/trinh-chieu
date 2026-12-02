import Foundation
import Testing

@testable import CaptionWeb

@Suite("TP.7: bộ đọc yêu cầu HTTP")
struct HTTPRequestParserTests {
    @Test("GET có truy vấn và tiêu đề; tên tiêu đề viết thường, trùng thì lấy cái đầu")
    func parsesGet() {
        let text =
            "GET /events?lang=en&x=1 HTTP/1.1\r\nHost: 192.168.1.20:8717\r\nLast-Event-ID: 42\r\n"
            + "last-event-id: 7\r\n\r\n"
        guard case .request(let request) = HTTPRequestParser.parse(text) else {
            Issue.record("không đọc được")
            return
        }
        #expect(request.method == "GET" && request.path == "/events")
        #expect(request.query == ["lang": "en", "x": "1"])
        #expect(request.headers["last-event-id"] == "42")
        #expect(request.headers["host"] == "192.168.1.20:8717")
    }

    @Test("Nạp từng byte: needMore tới khi đủ phần đầu; sau đó giữ nguyên kết quả")
    func incremental() {
        var parser = HTTPRequestParser()
        let bytes = Array("HEAD / HTTP/1.0\r\nAccept: */*\r\n\r\n".utf8)
        for byte in bytes.dropLast() {
            #expect(parser.feed([byte]) == .needMore)
        }
        let result = parser.feed([bytes[bytes.count - 1]])
        #expect(result == .request(HTTPRequest(method: "HEAD", path: "/", headers: ["accept": "*/*"])))
        #expect(parser.feed(Array("rác".utf8)) == result)
    }

    @Test("Dòng yêu cầu quá 2 KB: 400; phần đầu quá 8 KB: 431; quá 64 tiêu đề: 431")
    func limits() {
        let longTarget = "GET /" + String(repeating: "a", count: 2_100) + " HTTP/1.1\r\n\r\n"
        #expect(HTTPRequestParser.parse(longTarget) == .reject(400))
        var unterminated = HTTPRequestParser()
        #expect(unterminated.feed(Array(String(repeating: "G", count: 2_100).utf8)) == .reject(400))
        let bigHeader = "GET / HTTP/1.1\r\nX-A: " + String(repeating: "b", count: 9_000) + "\r\n\r\n"
        #expect(HTTPRequestParser.parse(bigHeader) == .reject(431))
        var endless = HTTPRequestParser()
        _ = endless.feed(Array("GET / HTTP/1.1\r\n".utf8))
        var result = HTTPRequestParser.Result.needMore
        for _ in 0..<1_000 where result == .needMore {
            result = endless.feed(Array("X-Filler: 0123456789\r\n".utf8))
        }
        #expect(result == .reject(431))
        let many = (0..<70).map { "X-\($0): 1\r\n" }.joined()
        #expect(HTTPRequestParser.parse("GET / HTTP/1.1\r\n" + many + "\r\n") == .reject(431))
    }

    @Test(
        "Yêu cầu sai luôn bị từ chối",
        arguments: [
            "GET / HTTP/1.1\n\n", "GET / HTTP/1.1\r\nHost: a\n\r\n\r\n", "GET / HTTP/1.1\rX\r\n\r\n",
            "GET  / HTTP/1.1\r\n\r\n", "GET /\r\n\r\n", "GET / HTTP/1.1 extra\r\n\r\n", "/ GET HTTP/1.1\r\n\r\n",
            "G(T / HTTP/1.1\r\n\r\n", "GET index.html HTTP/1.1\r\n\r\n", "GET / FTP/1.0\r\n\r\n",
            "GET / HTTP/1.1\r\n Folded: yes\r\n\r\n", "GET / HTTP/1.1\r\nNoColon\r\n\r\n",
            "GET / HTTP/1.1\r\n: empty\r\n\r\n", "GET / HTTP/1.1\r\nBad Name: x\r\n\r\n",
            "GET / HTTP/1.1\r\nContent-Length: 5\r\n\r\nhello", "GET / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n",
            "GET /\u{0}x HTTP/1.1\r\n\r\n", "GET /a\u{7F} HTTP/1.1\r\n\r\n", "GET /phở HTTP/1.1\r\n\r\n",
        ])
    func rejectsMalformed(text: String) {
        guard case .reject(let status) = HTTPRequestParser.parse(text) else {
            Issue.record("không từ chối: \(text.debugDescription)")
            return
        }
        #expect([400, 431].contains(status))
    }

    @Test("Phiên bản HTTP khác 1.0, 1.1: 505")
    func unsupportedVersion() {
        #expect(HTTPRequestParser.parse("GET / HTTP/2.0\r\n\r\n") == .reject(505))
    }

    @Test("Yêu cầu cắt cụt chỉ là needMore, không treo, không sập")
    func truncated() {
        let full = Array("GET /state?lang=vi HTTP/1.1\r\nHost: a\r\n\r\n".utf8)
        for cut in 0..<full.count {
            var parser = HTTPRequestParser()
            #expect(parser.feed(full[0..<cut]) == .needMore, "cắt ở \(cut)")
        }
    }

    @Test("Byte ngẫu nhiên có hạt giống: luôn needMore hoặc từ chối, không sập; đủ 8 KB thì chắc chắn kết thúc")
    func randomBytes() {
        for seed in 1...200 {
            var rng = SeededRandom(state: UInt64(seed) &* 2_654_435_761)
            var parser = HTTPRequestParser()
            var result = HTTPRequestParser.Result.needMore
            var fed = 0
            while result == .needMore, fed <= HTTPRequestParser.maxHead + 512 {
                let count = Int.random(in: 1...300, using: &rng)
                let alphabet: [UInt8] = Array("GET /?=&:\r\n HTTP/1.1aZ09".utf8)
                var bytes: [UInt8] = []
                for _ in 0..<count {
                    let typical = alphabet[Int.random(in: 0..<alphabet.count, using: &rng)]
                    bytes.append(Bool.random(using: &rng) ? typical : UInt8.random(in: 0...255, using: &rng))
                }
                result = parser.feed(bytes)
                fed += count
            }
            #expect(result != .needMore, "hạt giống \(seed)")
        }
    }

    @Test("Đường dẫn lạ (/../, mã phần trăm, // ) không khớp bảng đường: 404")
    func pathTraversalIs404() async {
        let router = CaptionWebRouter(hub: CaptionBroadcastHub(clock: TestClock()))
        let paths = ["/../etc/passwd", "/app.js/../index.html", "/%2e%2e/", "//", "/index.html", "/APP.JS", "/app.js/"]
        for path in paths {
            let response = await router.respond(to: HTTPRequest(method: "GET", path: path))
            #expect(response.status == 404, "\(path)")
        }
    }
}
