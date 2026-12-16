import CorruptCorpus
import Foundation
import Testing

@testable import CurtainKit

private let led = CurtainOutput(
    id: "led", displayUUID: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0", width: 3_840, height: 2_160,
    bytesPerRow: 15_360, shmName: CurtainNames.shmName(bundleID: "vn.example.app", outputIndex: 0, generation: 1)
)
private let stage = CurtainOutput(
    id: "stage", displayUUID: "11111111-2222-3333-4444-555555555555", width: 1_920, height: 1_080,
    bytesPerRow: 7_680, shmName: CurtainNames.shmName(bundleID: "vn.example.app", outputIndex: 1, generation: 7)
)

let sampleMessages: [CurtainMessage] = [
    .hello(protocolVersion: CurtainProtocol.version, appBuild: "0.9.9 (301)", pid: 4_242, crashLoopWindow: 60),
    .outputs([led, stage]),
    .outputs([]),
    .frame(outputID: "led", slot: 1, sequence: 1 << 40),
    .bye,
    .ready(protocolVersion: CurtainProtocol.version, helperBuild: "301"),
    .copied(outputID: "stage", sequence: 12),
]

private func line(_ message: CurtainMessage) throws -> [UInt8] {
    try #require(message.encodedLine())
}

@Suite("Tin Màn chắn")
struct CurtainMessageTests {
    @Test("Khứ hồi mọi loại tin", arguments: sampleMessages)
    func roundTrip(message: CurtainMessage) throws {
        var decoder = CurtainLineDecoder()
        let bytes = try line(message)
        #expect(bytes.last == 0x0A)
        #expect(bytes.count <= CurtainProtocol.maxLineBytes + 1)
        #expect(decoder.feed(bytes) == [message])
        #expect(decoder.droppedLines == 0)
    }

    @Test("Nhiều tin dính liền và tin bị cắt giữa hai lần đọc")
    func streamSplitAnywhere() throws {
        let stream = try sampleMessages.flatMap(line)
        for cut in 0...stream.count {
            var decoder = CurtainLineDecoder()
            let first = decoder.feed(Array(stream[..<cut]))
            let second = decoder.feed(Array(stream[cut...]))
            #expect(first + second == sampleMessages)
        }
    }

    @Test("Tin không hợp lệ không được mã hoá")
    func invalidMessagesAreNotEncoded() {
        var bad = led
        bad.width = 0
        #expect(CurtainMessage.outputs([bad]).encodedLine() == nil)
        #expect(CurtainMessage.outputs([led, led]).encodedLine() == nil)
        #expect(CurtainMessage.frame(outputID: "led", slot: 2, sequence: 1).encodedLine() == nil)
        #expect(CurtainMessage.frame(outputID: "", slot: 0, sequence: 1).encodedLine() == nil)
        #expect(
            CurtainMessage.hello(protocolVersion: 1, appBuild: "", pid: 0, crashLoopWindow: 60).encodedLine() == nil)
        #expect(
            CurtainMessage.hello(protocolVersion: 1, appBuild: "", pid: 1, crashLoopWindow: .nan).encodedLine() == nil
        )
        let many = (0..<17).map { index in
            CurtainOutput(
                id: "o\(index)", displayUUID: "d\(index)", width: 8, height: 8, bytesPerRow: 32,
                shmName: "/tc-\(index)"
            )
        }
        #expect(CurtainMessage.outputs(many).encodedLine() == nil)
    }

    @Test("Kiểm biên đầu ra")
    func outputValidity() {
        #expect(led.isValid)
        #expect(led.slotByteCount == 15_360 * 2_160)
        #expect(led.sharedMemoryByteCount == led.slotByteCount * 2)
        #expect(led.offset(ofSlot: 1) == led.slotByteCount)
        #expect(led.offset(ofSlot: 2) == nil)
        #expect(led.offset(ofSlot: -1) == nil)
        var check = led
        check.width = 8_193
        #expect(!check.isValid)
        check = led
        check.bytesPerRow = led.width * 4 - 1
        #expect(!check.isValid)
        check = led
        check.bytesPerRow = Int.max
        #expect(!check.isValid)
        check = led
        check.height = -1
        #expect(!check.isValid)
        for name in ["", "/", "tc-1", "/a/b", "/" + String(repeating: "a", count: 31), "/tên"] {
            check.shmName = name
            #expect(!check.isValid, "\(name)")
        }
        check.shmName = "/" + String(repeating: "a", count: 30)
        check.height = 1
        #expect(check.isValid)
    }

    @Test("Hello khác phiên bản bị bỏ, ready khác phiên bản vẫn tới để Hệ thống thấy Màn chắn cũ")
    func protocolVersionMismatch() throws {
        var decoder = CurtainLineDecoder()
        let otherHello =
            Array(
                #"{"appBuild":"x","crashLoopWindow":60,"pid":5,"protocolVersion":2,"type":"hello"}"#.utf8
            ) + [0x0A]
        #expect(decoder.feed(otherHello).isEmpty)
        #expect(decoder.droppedLines == 1)
        let otherReady = Array(#"{"helperBuild":"x","protocolVersion":2,"type":"ready"}"#.utf8) + [0x0A]
        #expect(decoder.feed(otherReady) == [.ready(protocolVersion: 2, helperBuild: "x")])
    }

    @Test("Dòng hỏng, sai kiểu, loại lạ bị bỏ; tin sau vẫn tới")
    func malformedLines() throws {
        let junk = [
            "{", "null", "[]", "42", #"{"type":"nope"}"#, #"{"type":"frame","outputID":"led","slot":"1","sequence":1}"#,
            #"{"type":"frame","outputID":"led","slot":1,"sequence":-1}"#,
            #"{"type":"frame","outputID":"led","slot":1}"#,
            #"{"type":"outputs","outputs":[{"id":"x"}]}"#,
            #"{"type":"hello","protocolVersion":1,"appBuild":"a","pid":99999999999,"crashLoopWindow":60}"#,
            "\u{FEFF}garbage", "\r",
        ]
        var decoder = CurtainLineDecoder()
        var bytes: [UInt8] = []
        for text in junk { bytes += Array(text.utf8) + [0x0A] }
        bytes += try line(.bye)
        #expect(decoder.feed(bytes) == [.bye])
        #expect(decoder.droppedLines == junk.count)
    }

    @Test("Dòng quá 4 KB bị bỏ trọn, không giữ thêm bộ nhớ")
    func oversizedLine() throws {
        var decoder = CurtainLineDecoder()
        let huge = [UInt8](repeating: UInt8(ascii: "a"), count: 1_000_000)
        #expect(decoder.feed(huge).isEmpty)
        #expect(decoder.feed(huge + [0x0A] + (try line(.bye))) == [.bye])
        #expect(decoder.droppedLines == 1)
        // Tin đúng nhưng dài hơn giới hạn cũng bị bỏ.
        let padded = #"{"type":"bye","pad":""# + String(repeating: " ", count: CurtainProtocol.maxLineBytes) + #""}"#
        #expect(decoder.feed(Array(padded.utf8) + [0x0A]).isEmpty)
    }

    @Test("Bộ tệp hỏng và cắt cụt ở mọi byte: không sập, chỉ ra tin hợp lệ")
    func corruptCorpus() throws {
        let stream = try sampleMessages.flatMap(line)
        var samples = CorruptCorpus.variants(of: Data(stream)).map(\.data)
        samples += CorruptCorpus.pathologicalJSON().map(\.data)
        samples += CorruptCorpus.foreignFormats().map(\.data)
        for sample in samples {
            var decoder = CurtainLineDecoder()
            for message in decoder.feed([UInt8](sample)) {
                #expect(message.isValid)
            }
        }
        for message in sampleMessages {
            let bytes = try line(message)
            for cut in 0..<(bytes.count - 1) {
                var decoder = CurtainLineDecoder()
                // Cắt cụt rồi xuống dòng: dòng thiếu không bao giờ thành một tin.
                #expect(decoder.feed(Array(bytes[..<cut]) + [0x0A]).isEmpty)
            }
        }
    }

    @Test("Tên ổ cắm và vùng nhớ ổn định, trong giới hạn")
    func names() {
        #expect(CurtainNames.bundleHash("") == "811c9dc5")
        #expect(CurtainNames.bundleHash("a") == "e40c292c")
        #expect(CurtainNames.socketFileName(bundleID: "a") == "tc-curtain-e40c292c.sock")
        #expect(CurtainNames.socketPath(directory: "/tmp/", bundleID: "a") == "/tmp/tc-curtain-e40c292c.sock")
        let longDirectory = "/" + String(repeating: "d", count: 80)
        #expect(CurtainNames.socketPath(directory: longDirectory, bundleID: "a") == nil)
        let worst = CurtainNames.shmName(bundleID: "vn.example.app", outputIndex: 999, generation: .max)
        #expect(worst.utf8.count <= CurtainProtocol.maxShmNameBytes)
        #expect(CurtainNames.isValidShmName(worst))
        #expect(
            CurtainNames.shmName(bundleID: "x", outputIndex: 0, generation: 1)
                != CurtainNames.shmName(bundleID: "x", outputIndex: 0, generation: 2)
        )
    }
}
