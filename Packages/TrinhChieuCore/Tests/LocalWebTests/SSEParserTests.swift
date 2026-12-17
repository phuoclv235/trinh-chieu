import Foundation
import Testing

@testable import LocalWeb

@Suite("TM.1: bộ đọc luồng SSE phía khách")
struct SSEParserTests {
    /// Luồng mẫu: sự kiện của `SSEFanout`, dòng giữ kết nối, tiếng Việt có dấu, CRLF, CR, nhiều dòng data, sự kiện
    /// không có data, id không phải số.
    private static let sample: Data = {
        var text = SSEMessage(sequence: 1, event: "hello", data: #"{"name":"Hội Thánh Tin Lành"}"#).text
        text += SSEMessage.keepAlive.text
        text += "id: 2\r\nevent: scene\r\ndata: dòng một\r\ndata:dòng hai\r\n\r\n"
        text += "id: 3\revent: assign\rdata: {}\r\r"
        text += "event: trống\n\n"
        text += ": chú thích\nid: abc\nevent: bye\ndata: tạm biệt\nretry: 100\n\n"
        text += "data: không tên\n\n"
        text += SSEMessage(sequence: 9, event: "resync", data: "Chúa Nhật 🙏").text
        return Data(text.utf8)
    }()

    private static let expected: [SSEMessage] = [
        SSEMessage(sequence: 1, event: "hello", data: #"{"name":"Hội Thánh Tin Lành"}"#),
        SSEMessage(sequence: 2, event: "scene", data: "dòng một\ndòng hai"),
        SSEMessage(sequence: 3, event: "assign", data: "{}"),
        SSEMessage(sequence: 3, event: "bye", data: "tạm biệt"),
        SSEMessage(sequence: 3, event: "message", data: "không tên"),
        SSEMessage(sequence: 9, event: "resync", data: "Chúa Nhật 🙏"),
    ]

    @Test("Nạp một lần")
    func whole() {
        var parser = SSEParser()
        let messages = parser.feed(Self.sample)
        #expect(messages == Self.expected)
        #expect(parser.lastEventID == 9)
        #expect(parser.overflowCount == 0)
    }

    @Test("Cắt hai khối ở mọi vị trí byte cho cùng kết quả")
    func everySplit() {
        let bytes = Self.sample
        var mismatches: [Int] = []
        for cut in 0...bytes.count {
            var parser = SSEParser()
            var messages = parser.feed(bytes.prefix(cut))
            messages += parser.feed(bytes.suffix(from: bytes.startIndex + cut))
            if messages != Self.expected {
                mismatches.append(cut)
            }
        }
        #expect(mismatches.isEmpty)
    }

    @Test("Nạp từng byte một")
    func byteByByte() {
        var parser = SSEParser()
        var messages: [SSEMessage] = []
        for byte in Self.sample {
            messages += parser.feed(Data([byte]))
        }
        #expect(messages == Self.expected)
    }

    @Test("Sự kiện quá trần bị bỏ, sự kiện sau vẫn đọc được")
    func overflow() {
        var parser = SSEParser(maxEventBytes: 64)
        let big = String(repeating: "x", count: 500)
        let text = "event: a\ndata: \(big)\ndata: còn nữa\n\nevent: b\ndata: nhỏ\n\n"
        var messages: [SSEMessage] = []
        for byte in Data(text.utf8) {
            messages += parser.feed(Data([byte]))
        }
        #expect(messages == [SSEMessage(sequence: 0, event: "b", data: "nhỏ")])
        #expect(parser.overflowCount == 1)

        // Nhiều dòng data nhỏ cộng lại quá trần cũng bị bỏ.
        var many = SSEParser(maxEventBytes: 64)
        let lines = String(repeating: "data: 0123456789\n", count: 10) + "\n" + "data: ok\n\n"
        #expect(many.feed(Data(lines.utf8)) == [SSEMessage(sequence: 0, event: "message", data: "ok")])
        #expect(many.overflowCount == 1)
    }

    @Test("UTF-8 hỏng thành ký tự thay thế, không sập")
    func invalidUTF8() {
        var parser = SSEParser()
        var bytes = Data("event: x\ndata: a".utf8)
        bytes.append(contentsOf: [0xFF, 0xC3])
        bytes.append(contentsOf: Data("b\n\n".utf8))
        let messages = parser.feed(bytes)
        #expect(messages.count == 1)
        #expect(messages.first?.data.hasPrefix("a") == true)
        #expect(messages.first?.data.contains("\u{FFFD}") == true)
    }

    @Test("Vòng khép kín với SSEMessage.text")
    func roundTrip() {
        let originals = [
            SSEMessage(sequence: 1, event: "scene", data: #"{"a":1}"#),
            SSEMessage(sequence: 2, event: "revoked", data: "{}"),
            SSEMessage(sequence: 3, event: "manifest", data: "có xuống\ndòng"),
            SSEMessage(sequence: 40, event: "resync", data: ""),
        ]
        var parser = SSEParser()
        let text = originals.map(\.text).joined() + SSEMessage.keepAlive.text
        let parsed = parser.feed(Data(text.utf8))
        let expected = originals.map {
            SSEMessage(sequence: $0.sequence, event: $0.event, data: SSEMessage.oneLine($0.data))
        }
        #expect(parsed == expected)
    }
}
