import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import ControlLink

@Suite("OSCCodec: mã hoá, giải mã OSC 1.0")
struct OSCCodecTests {
    @Test("Khứ hồi mọi kiểu, đệm 4 byte")
    func roundTrip() throws {
        let message = OSCMessage(
            "/trinhchieu/message",
            [.int(-7), .float(1.5), .string("Chào"), .string(""), .bool(true), .bool(false), .null, .string("abc")])
        let data = try #require(OSCCodec.encode(message))
        #expect(data.count % 4 == 0)
        #expect(OSCCodec.decode(data) == [message])
    }

    @Test("Byte chuẩn của một thông điệp mẫu")
    func knownBytes() throws {
        let data = try #require(OSCCodec.encode(OSCMessage("/a", [.int(1)])))
        #expect([UInt8](data) == [0x2F, 0x61, 0, 0, 0x2C, 0x69, 0, 0, 0, 0, 0, 1])
    }

    @Test("Gói lồng làm phẳng theo thứ tự; quá 4 tầng bị bỏ")
    func bundles() throws {
        let a = OSCMessage("/a", [.int(1)])
        let b = OSCMessage("/b")
        let inner = try #require(OSCCodec.encodeBundle([a, b]))
        #expect(OSCCodec.decode(inner) == [a, b])
        // Lồng tay: gói chứa gói.
        func wrap(_ element: Data) -> Data {
            var out: [UInt8] = []
            OSCCodec.appendString("#bundle", to: &out)
            OSCCodec.appendInt32(0, to: &out)
            OSCCodec.appendInt32(1, to: &out)
            OSCCodec.appendInt32(UInt32(element.count), to: &out)
            out.append(contentsOf: element)
            return Data(out)
        }
        let three = wrap(wrap(inner))  // 3 tầng
        #expect(OSCCodec.decode(three) == [a, b])
        let five = wrap(wrap(wrap(wrap(inner))))  // 5 tầng
        #expect(OSCCodec.decode(five).isEmpty)
    }

    @Test("Gói hỏng, cụt, kiểu lạ, quá cỡ: rỗng, không ném lỗi")
    func malformed() throws {
        let good = try #require(OSCCodec.encode(OSCMessage("/trinhchieu/slide", [.int(3)])))
        #expect(OSCCodec.decode(good.prefix(good.count - 4)).isEmpty)
        #expect(OSCCodec.decode(Data([0x2F, 0x61, 0, 0, 0x2C, 0x68, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1])).isEmpty)  // kiểu h
        #expect(OSCCodec.decode(Data(repeating: 0x2F, count: 8)).isEmpty)  // không có byte 0
        #expect(OSCCodec.decode(Data([0x61, 0, 0, 0])).isEmpty)  // không bắt đầu bằng /
        #expect(OSCCodec.decode(Data(repeating: 0, count: 8192)).isEmpty)
        #expect(OSCCodec.decode(Data()).isEmpty)
        #expect(OSCCodec.decode(Data([0x2F, 0xFF, 0xFE, 0])).isEmpty)  // không phải UTF-8
        for variant in CorruptCorpus.variants(of: good) {
            _ = OSCCodec.decode(variant.data)
        }
        #expect(OSCCodec.encode(OSCMessage("a")) == nil)
        #expect(OSCCodec.encode(OSCMessage("/a", [.string(String(repeating: "x", count: 5000))])) == nil)
    }

    @Test("Bộ thử ngẫu nhiên: 100.000 gói không sập, không treo")
    func fuzz() throws {
        var random = SeededRandom(seed: 5)
        let seeds = [
            try #require(OSCCodec.encode(OSCMessage("/trinhchieu/next"))),
            try #require(OSCCodec.encodeBundle([OSCMessage("/x", [.float(1), .string("a")])])),
        ]
        for index in 0..<100_000 {
            var bytes = [UInt8](seeds[index % 2])
            let flips = Int.random(in: 1...4, using: &random)
            for _ in 0..<flips {
                bytes[Int.random(in: 0..<bytes.count, using: &random)] = UInt8.random(in: 0...255, using: &random)
            }
            if index % 3 == 0 { bytes = Array(bytes.prefix(Int.random(in: 0...bytes.count, using: &random) / 4 * 4)) }
            _ = OSCCodec.decode(Data(bytes))
        }
    }

    @Test("OSCArgument khứ hồi JSON")
    func argumentJSON() throws {
        let list: [OSCArgument] = [.int(3), .float(0.25), .string("x"), .bool(true), .null]
        let data = try JSONEncoder().encode(list)
        #expect(try JSONDecoder().decode([OSCArgument].self, from: data) == list)
    }
}
