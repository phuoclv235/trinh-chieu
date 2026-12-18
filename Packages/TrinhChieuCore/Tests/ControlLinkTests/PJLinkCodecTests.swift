import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import ControlLink

@Suite("PJLinkCodec, ShowEventOSC")
struct PJLinkCodecTests {
    @Test("Dòng lệnh lớp 1")
    func lines() {
        #expect(PJLinkCodec.line(for: .powerOn) == "%1POWR 1\r")
        #expect(PJLinkCodec.line(for: .powerOff) == "%1POWR 0\r")
        #expect(PJLinkCodec.line(for: .shutter(true)) == "%1AVMT 31\r")
        #expect(PJLinkCodec.line(for: .shutter(false)) == "%1AVMT 30\r")
        #expect(PJLinkCodec.line(for: .input(31)) == "%1INPT 31\r")
        #expect(PJLinkCodec.line(for: .input(3)) == nil)
    }

    @Test("Lời chào có và không xác thực; xác thực dùng md5(random + mật khẩu)")
    func authentication() {
        #expect(PJLinkCodec.greeting("PJLINK 0\r") == .open)
        #expect(PJLinkCodec.greeting("PJLINK 1 498e4a67\r") == .authenticate(random: "498e4a67"))
        #expect(PJLinkCodec.greeting("PJLINK ERRA\r") == .authenticationError)
        #expect(PJLinkCodec.greeting("PJLINK 1 xyz\r") == nil)
        #expect(PJLinkCodec.greeting("HELLO") == nil)
        // Vector của chuẩn PJLink: random 498e4a67, mật khẩu JBMIAProjectorLink.
        let digest = "5d8409bc1c3fa39749434aa3a5c38682"
        var hashed: String?
        let request = PJLinkCodec.request(
            .powerOn, greeting: .authenticate(random: "498e4a67"), password: "JBMIAProjectorLink",
            md5Hex: {
                hashed = $0
                return digest.uppercased()
            })
        #expect(hashed == "498e4a67JBMIAProjectorLink")
        #expect(request == digest + "%1POWR 1\r")
        #expect(
            PJLinkCodec.request(.powerOn, greeting: .authenticate(random: "1"), password: nil, md5Hex: { $0 }) == nil)
        #expect(
            PJLinkCodec.request(.powerOn, greeting: .authenticate(random: "1"), password: "p", md5Hex: { _ in "zz" })
                == nil)
        #expect(PJLinkCodec.request(.powerOn, greeting: .open, password: nil, md5Hex: { $0 }) == "%1POWR 1\r")
        // N11.5 "Gửi thử": hỏi nguồn, không bật tắt gì.
        #expect(
            PJLinkCodec.request(body: PJLinkCodec.powerQuery, greeting: .open, password: nil, md5Hex: { $0 })
                == "%1POWR ?\r")
        #expect(PJLinkCodec.reply("%1POWR=1\r") == .value("1"))
    }

    @Test("Lời đáp chuẩn, lỗi, cụt, rác")
    func replies() {
        #expect(PJLinkCodec.reply("%1POWR=OK\r") == .ok)
        #expect(PJLinkCodec.reply("%1POWR=ERR3\r") == .error(3))
        #expect(PJLinkCodec.reply("%1INPT=ERR2") == .error(2))
        #expect(PJLinkCodec.reply("PJLINK ERRA") == .authenticationError)
        #expect(PJLinkCodec.reply("%1POWR=1") == .value("1"))
        #expect(PJLinkCodec.reply("%1POWR=") == nil)
        #expect(PJLinkCodec.reply("%1PO") == nil)
        #expect(PJLinkCodec.reply("") == nil)
        #expect(PJLinkCodec.reply(String(repeating: "x", count: 500)) == nil)
        #expect(PJLinkCodec.reply("%1POWR=\u{1}") == nil)
    }

    @Test("Bộ thử ngẫu nhiên: 100.000 lời đáp không sập")
    func fuzz() {
        var random = SeededRandom(seed: 9)
        let alphabet = Array("%1POWRAVMTINPT=OKER0123456789 PJLINK\r\n\u{0}é")
        for _ in 0..<100_000 {
            let length = Int.random(in: 0...20, using: &random)
            let text = String((0..<length).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &random)] })
            _ = PJLinkCodec.reply(text)
            _ = PJLinkCodec.greeting(text)
        }
    }

    @Test("Sự kiện thành OSC /trinhchieu/event/…, số đếm từ 1, mã hoá được")
    func eventOSC() throws {
        let slide = ShowEventOSC.message(for: .slideChanged(index: 0, count: 5, itemTitle: "Thánh ca\u{0} 1"))
        #expect(slide == OSCMessage("/trinhchieu/event/slide", [.int(1), .int(5), .string("Thánh ca 1")]))
        #expect(
            ShowEventOSC.message(for: .layerCleared(.clip)) == OSCMessage("/trinhchieu/event/clear", [.string("clip")]))
        #expect(ShowEventOSC.message(for: .freezeChanged(true)).arguments == [.int(1)])
        #expect(ShowEventOSC.message(for: .timerChanged(slot: 0, running: false)).arguments == [.int(1), .int(0)])
        #expect(ShowEventOSC.message(for: .mediaEnded(.background)).address == "/trinhchieu/event/mediaended")
        _ = try #require(OSCCodec.encode(slide))
    }
}
