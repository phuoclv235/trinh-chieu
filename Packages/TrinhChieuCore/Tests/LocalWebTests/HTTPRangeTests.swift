import Foundation
import Testing

@testable import LocalWeb

@Suite("TM.3: đọc tiêu đề Range")
struct HTTPRangeTests {
    @Test("Không có tiêu đề, dạng lạ, nhiều dải: trả cả tệp")
    func whole() {
        let cases: [String?] = [
            nil, "", "bytes", "bytes=", "bytes=-", "items=0-5", "bytes=0-1,5-9", "bytes=a-b", "bytes=5-2",
            "bytes=1 0-20", "bytes=+1-2", "bytes=-1-2", "bytes=0x10-", "bytes=١-٢",
            String(repeating: "9", count: 300),
        ]
        for header in cases {
            #expect(HTTPRange.parse(header: header, totalBytes: 100) == .whole, "\(header ?? "nil")")
        }
    }

    @Test("Ba dạng một dải, cắt cuối về cuối tệp")
    func partial() {
        #expect(HTTPRange.parse(header: "bytes=0-9", totalBytes: 100) == .partial(offset: 0, length: 10))
        #expect(HTTPRange.parse(header: "bytes=10-", totalBytes: 100) == .partial(offset: 10, length: 90))
        #expect(HTTPRange.parse(header: "bytes=-30", totalBytes: 100) == .partial(offset: 70, length: 30))
        #expect(HTTPRange.parse(header: "bytes=90-500", totalBytes: 100) == .partial(offset: 90, length: 10))
        #expect(HTTPRange.parse(header: "bytes=-500", totalBytes: 100) == .partial(offset: 0, length: 100))
        #expect(HTTPRange.parse(header: "bytes=99-99", totalBytes: 100) == .partial(offset: 99, length: 1))
    }

    @Test("Ngoài tệp: a >= tổng, tệp rỗng, -0")
    func unsatisfiable() {
        #expect(HTTPRange.parse(header: "bytes=100-", totalBytes: 100) == .unsatisfiable)
        #expect(HTTPRange.parse(header: "bytes=100-200", totalBytes: 100) == .unsatisfiable)
        #expect(HTTPRange.parse(header: "bytes=0-", totalBytes: 0) == .unsatisfiable)
        #expect(HTTPRange.parse(header: "bytes=0-5", totalBytes: 0) == .unsatisfiable)
        #expect(HTTPRange.parse(header: "bytes=-5", totalBytes: 0) == .unsatisfiable)
        #expect(HTTPRange.parse(header: "bytes=-0", totalBytes: 100) == .unsatisfiable)
        #expect(HTTPRange.parse(header: "bytes=5-", totalBytes: -3) == .unsatisfiable)
    }

    @Test("Số tràn Int, dấu cách hai đầu, chữ hoa")
    func overflowAndSpaces() {
        let huge = "99999999999999999999999999"
        #expect(HTTPRange.parse(header: "bytes=\(huge)-", totalBytes: 100) == .unsatisfiable)
        #expect(HTTPRange.parse(header: "bytes=10-\(huge)", totalBytes: 100) == .partial(offset: 10, length: 90))
        #expect(HTTPRange.parse(header: "bytes=-\(huge)", totalBytes: 100) == .partial(offset: 0, length: 100))
        #expect(HTTPRange.parse(header: "bytes=\(huge)-5", totalBytes: 100) == .whole)
        #expect(HTTPRange.parse(header: "bytes=\(huge)-\(huge)", totalBytes: 100) == .unsatisfiable)
        let big = Int.max
        #expect(HTTPRange.parse(header: "bytes=0-", totalBytes: big) == .partial(offset: 0, length: big))
        #expect(HTTPRange.parse(header: "  bytes= 5 - 9 ", totalBytes: 100) == .partial(offset: 5, length: 5))
        #expect(HTTPRange.parse(header: "\tbytes=5-9", totalBytes: 100) == .partial(offset: 5, length: 5))
        #expect(HTTPRange.parse(header: "Bytes=5-9", totalBytes: 100) == .partial(offset: 5, length: 5))
        #expect(HTTPRange.parse(header: "BYTES=-1", totalBytes: 100) == .partial(offset: 99, length: 1))
    }

    @Test("Content-Range")
    func contentRange() {
        #expect(HTTPRange.contentRange(offset: 10, length: 90, totalBytes: 100) == "bytes 10-99/100")
        #expect(HTTPRange.contentRange(offset: 0, length: 1, totalBytes: 1) == "bytes 0-0/1")
        #expect(HTTPRange.unsatisfiedContentRange(totalBytes: 100) == "bytes */100")
    }

    @Test("Mọi đầu vào ngẫu nhiên: không sập, đoạn luôn nằm trong tệp")
    func fuzz() {
        let alphabet = Array("bytes=-,0123456789 Bx\t")
        var state: UInt64 = 0x1234_5678
        for _ in 0..<5_000 {
            state = state &* 6_364_136_223_846_793_005 &+ 1
            let length = Int(state >> 59)
            var text = ""
            for index in 0..<length {
                let pick = Int((state >> UInt64(index % 50)) % UInt64(alphabet.count))
                text.append(alphabet[pick])
            }
            let total = Int(state >> 40) % 1_000
            if case .partial(let offset, let count) = HTTPRange.parse(header: "bytes=" + text, totalBytes: total) {
                #expect(offset >= 0 && count > 0 && offset + count <= total, "\(text) \(total)")
            }
        }
    }
}
