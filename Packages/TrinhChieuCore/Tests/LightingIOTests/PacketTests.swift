import CorruptCorpus
import Foundation
import Testing

@testable import LightingIO

private let cid: [UInt8] = Array(0x10...0x1F)

@Suite("Mã hoá gói DMX")
struct PacketTests {
    @Test("sACN: độ dài các tầng, vectơ, đường 1 và 513, viết tay theo E1.31")
    func sacn() {
        let slots: [UInt8] = [1, 2, 3]
        let packet = SACNPacket.data(universe: 513, sequence: 7, cid: cid, sourceName: "Hệ thống", slots: slots)
        var expected: [UInt8] = [0x00, 0x10, 0x00, 0x00]
        expected += [0x41, 0x53, 0x43, 0x2D, 0x45, 0x31, 0x2E, 0x31, 0x37, 0x00, 0x00, 0x00]
        expected += [0x70, 0x71]  // 0x7000 | (129 - 16 = 113)
        expected += [0x00, 0x00, 0x00, 0x04]
        expected += cid
        expected += [0x70, 0x5B]  // 129 - 38 = 91
        expected += [0x00, 0x00, 0x00, 0x02]
        let name = Array("Hệ thống".utf8)
        expected += name + [UInt8](repeating: 0, count: 64 - name.count)
        expected += [100, 0x00, 0x00, 7, 0x00, 0x02, 0x01]  // ưu tiên, đồng bộ, số thứ tự, cờ, đường 513
        expected += [0x70, 0x0E]  // 129 - 115 = 14
        expected += [0x02, 0xA1, 0x00, 0x00, 0x00, 0x01, 0x00, 0x04, 0x00, 1, 2, 3]
        #expect(packet == expected)
        #expect(packet.count == 129)

        let full = SACNPacket.data(
            universe: 1, sequence: 0, priority: 250, cid: cid, sourceName: String(repeating: "a", count: 100),
            slots: [UInt8](repeating: 9, count: 600), terminated: true)
        #expect(full.count == 638)
        #expect(Array(full[16...17]) == [0x72, 0x6E])
        #expect(Array(full[38...39]) == [0x72, 0x58])
        #expect(Array(full[115...116]) == [0x72, 0x0B])
        #expect(full[108] == 200)
        #expect(full[112] == SACNPacket.streamTerminatedFlag)
        #expect(Array(full[113...114]) == [0, 1])
        #expect(full[44 + 63] == 0)  // tên luôn kết thúc bằng 0
        #expect(Array(full[123...124]) == [0x02, 0x01])
        #expect(SACNPacket.multicastAddress(universe: 1) == "239.255.0.1")
        #expect(SACNPacket.multicastAddress(universe: 513) == "239.255.2.1")
    }

    @Test("Art-Net ArtDmx: đường 0 và 300 tách SubUni, Net; độ dài chẵn")
    func artDmx() {
        let packet = ArtNetPacket.dmx(universe: 300, sequence: 5, slots: [1, 2, 3])
        let expected: [UInt8] = [
            0x41, 0x72, 0x74, 0x2D, 0x4E, 0x65, 0x74, 0x00, 0x00, 0x50, 0x00, 14, 5, 0, 0x2C, 0x01, 0x00, 0x04, 1, 2,
            3, 0,
        ]
        #expect(packet == expected)
        let zero = ArtNetPacket.dmx(universe: 0, sequence: 1, slots: [UInt8](repeating: 7, count: 512))
        #expect(zero.count == 18 + 512)
        #expect(Array(zero[14...17]) == [0, 0, 0x02, 0x00])
        #expect(ArtNetPacket.dmx(universe: 40_000, sequence: 1, slots: []).count == 20)
        #expect(Array(ArtNetPacket.dmx(universe: 40_000, sequence: 1, slots: [])[14...15]) == [0xFF, 0x7F])
        #expect(ArtNetPacket.poll() == Array("Art-Net".utf8) + [0, 0x00, 0x20, 0, 14, 0, 0])
    }

    @Test("ENTTEC Pro: tối thiểu 24 kênh, đủ 512")
    func enttec() {
        let short = EnttecProPacket.sendDMX(slots: [255])
        #expect(short.count == 5 + 24 + 1)
        #expect(Array(short[0...5]) == [0x7E, 6, 25, 0, 0, 255])
        #expect(short.last == 0xE7)
        let full = EnttecProPacket.sendDMX(slots: [UInt8](repeating: 1, count: 700))
        #expect(Array(full[0...4]) == [0x7E, 6, 0x01, 0x02, 0])
        #expect(full.count == 518)
    }

    @Test("Số thứ tự: sACN quay vòng 0...255, Art-Net 1...255")
    func sequences() {
        #expect(SACNPacket.nextSequence(255) == 0)
        #expect(SACNPacket.nextSequence(0) == 1)
        #expect(ArtNetPacket.nextSequence(255) == 1)
        #expect(ArtNetPacket.nextSequence(0) == 1)
        #expect(ArtNetPacket.nextSequence(9) == 10)
    }

    /// ArtPollReply viết tay: IP 2.0.0.10, Net 1, Sub 2, 2 cổng ra với SwOut 3 và 4.
    static func pollReply() -> [UInt8] {
        var reply = [UInt8](repeating: 0, count: 239)
        reply.replaceSubrange(0..<8, with: Array("Art-Net".utf8) + [0])
        reply[8] = 0x00
        reply[9] = 0x21
        reply.replaceSubrange(10..<14, with: [2, 0, 0, 10])
        reply[18] = 1
        reply[19] = 2
        reply.replaceSubrange(26..<31, with: Array("Node1".utf8))
        reply.replaceSubrange(44..<52, with: Array("Bo chuyen".utf8.prefix(8)))
        reply[173] = 2
        reply[174] = 0x80
        reply[175] = 0x80
        reply[190] = 3
        reply[191] = 4
        return reply
    }

    @Test("Đọc ArtPollReply đúng; gói cụt, sai, tên không kết thúc bằng 0 trả nil")
    func pollReplyParsing() {
        let info = ArtNetPacket.parsePollReply(Self.pollReply())
        #expect(info?.ip == "2.0.0.10")
        #expect(info?.shortName == "Node1")
        #expect(info?.longName == "Bo chuye")
        #expect(info?.outputPortAddresses == [0x123, 0x124])
        #expect(ArtNetPacket.parsePollReply([]) == nil)
        #expect(ArtNetPacket.parsePollReply(Array(Self.pollReply().prefix(193))) == nil)
        var unterminated = Self.pollReply()
        unterminated.replaceSubrange(26..<44, with: [UInt8](repeating: 0x41, count: 18))
        #expect(ArtNetPacket.parsePollReply(unterminated) == nil)
        var wrongOp = Self.pollReply()
        wrongOp[9] = 0x50
        #expect(ArtNetPacket.parsePollReply(wrongOp) == nil)
        for variant in CorruptCorpus.all(for: Data(Self.pollReply()), kind: .binary) {
            _ = ArtNetPacket.parsePollReply([UInt8](variant.data))
        }
    }
}
