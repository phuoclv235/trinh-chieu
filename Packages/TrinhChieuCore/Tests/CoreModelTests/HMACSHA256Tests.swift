import CoreModel
import Foundation
import Testing

/// Véc-tơ RFC 4231 (HMAC-SHA256) cho câu chứng minh của máy chủ (TM.19 mục 4.6).
@Suite("HMAC-SHA256 (RFC 4231)")
struct HMACSHA256Tests {
    static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    static let vectors: [(key: [UInt8], message: [UInt8], mac: String)] = [
        (
            [UInt8](repeating: 0x0b, count: 20), Array("Hi There".utf8),
            "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"
        ),
        (
            Array("Jefe".utf8), Array("what do ya want for nothing?".utf8),
            "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"
        ),
        (
            [UInt8](repeating: 0xaa, count: 20), [UInt8](repeating: 0xdd, count: 50),
            "773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe"
        ),
        (
            [UInt8](repeating: 0xaa, count: 131),
            Array("Test Using Larger Than Block-Size Key - Hash Key First".utf8),
            "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54"
        ),
    ]

    @Test("Véc-tơ chuẩn: bản thuần Swift và bản của nền tảng ra cùng kết quả")
    func vectors() {
        for vector in Self.vectors {
            #expect(Self.hex(HMACSHA256.portable(key: vector.key, message: vector.message)) == vector.mac)
            #expect(Self.hex(HMACSHA256.mac(key: vector.key, message: vector.message)) == vector.mac)
        }
    }

    @Test("So bằng: khác độ dài, khác một byte, bằng nhau")
    func equal() {
        #expect(HMACSHA256.equal([1, 2, 3], [1, 2, 3]))
        #expect(!HMACSHA256.equal([1, 2, 3], [1, 2, 4]))
        #expect(!HMACSHA256.equal([1, 2, 3], [1, 2]))
        #expect(HMACSHA256.equal([], []))
    }

    @Test("SHA-256 rỗng và \"abc\"")
    func sha() {
        var empty = StreamingSHA256()
        #expect(Self.hex(empty.finalize()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        var abc = StreamingSHA256()
        abc.update(Data("abc".utf8))
        #expect(Self.hex(abc.finalize()) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
