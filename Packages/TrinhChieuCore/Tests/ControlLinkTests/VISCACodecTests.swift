import CoreModel
import Foundation
import Testing

@testable import ControlLink

/// TV.4 PR 1: bộ mã VISCA qua mạng (hai kiểu khung), lời đáp, bộ giả lập.
@Suite("VISCA: mã hoá, lời đáp, bộ giả lập")
struct VISCACodecTests {
    @Test("Lệnh chuẩn VISCA đúng byte")
    func payloads() {
        #expect(VISCACodec.payloads(.recallPreset(3)) == [[0x81, 0x01, 0x04, 0x3F, 0x02, 0x03, 0xFF]])
        #expect(VISCACodec.payloads(.savePreset(10)) == [[0x81, 0x01, 0x04, 0x3F, 0x01, 0x0A, 0xFF]])
        #expect(VISCACodec.payloads(.home) == [[0x81, 0x01, 0x06, 0x04, 0xFF]])
        #expect(
            VISCACodec.payloads(.move(pan: -5, tilt: 3)) == [[0x81, 0x01, 0x06, 0x01, 0x05, 0x03, 0x01, 0x01, 0xFF]])
        #expect(
            VISCACodec.payloads(.move(pan: 0, tilt: -2)) == [[0x81, 0x01, 0x06, 0x01, 0x01, 0x02, 0x03, 0x02, 0xFF]])
        #expect(VISCACodec.payloads(.zoom(speed: 3)) == [[0x81, 0x01, 0x04, 0x07, 0x22, 0xFF]])
        #expect(VISCACodec.payloads(.zoom(speed: -8)) == [[0x81, 0x01, 0x04, 0x07, 0x37, 0xFF]])
        #expect(
            VISCACodec.payloads(.stop) == [
                [0x81, 0x01, 0x06, 0x01, 0x01, 0x01, 0x03, 0x03, 0xFF], [0x81, 0x01, 0x04, 0x07, 0x00, 0xFF],
            ])
    }

    @Test("Khung có đầu 8 byte: loại, độ dài, số thứ tự tăng; khung thô giữ nguyên")
    func framing() {
        var sequence = VISCASequence()
        let frames = VISCACodec.encode(.stop, framing: .sonyHeader, sequence: &sequence)
        #expect(frames.count == 2)
        #expect(Array(frames[0].prefix(8)) == [0x01, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x01])
        #expect(Array(frames[1].prefix(8)) == [0x01, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00, 0x02])
        #expect(VISCACodec.encode(.home, framing: .raw, sequence: &sequence) == [[0x81, 0x01, 0x06, 0x04, 0xFF]])
        #expect(VISCACodec.resetSequence(framing: .sonyHeader) == [0x02, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0x01])
        #expect(VISCACodec.resetSequence(framing: .raw) == nil)
        var wrap = VISCASequence(start: .max)
        #expect(wrap.next() == 0)
    }

    @Test("Lời đáp: đã nhận, xong, lỗi, lời đáp điều khiển")
    func replies() {
        #expect(VISCACodec.decodeReply([0x90, 0x41, 0xFF], framing: .raw) == .ack(socket: 1))
        #expect(VISCACodec.decodeReply([0x90, 0x52, 0xFF], framing: .raw) == .completion(socket: 2))
        #expect(VISCACodec.decodeReply([0x90, 0x60, 0x41, 0xFF], framing: .raw) == .error(code: 0x41))
        let header: [UInt8] = [0x01, 0x11, 0x00, 0x03, 0, 0, 0, 9]
        #expect(VISCACodec.decodeReply(header + [0x90, 0x41, 0xFF], framing: .sonyHeader) == .ack(socket: 1))
        #expect(
            VISCACodec.decodeReply([0x02, 0x01, 0, 2, 0, 0, 0, 1, 0x0F, 0x01], framing: .sonyHeader) == .sequenceError)
        // P6: kiểu gói 02 00 cũng là lời đáp điều khiển.
        #expect(
            VISCACodec.decodeReply([0x02, 0x00, 0, 2, 0, 0, 0, 1, 0x0F, 0x01], framing: .sonyHeader) == .sequenceError)
        #expect(VISCACodec.decodeReply([0x02, 0x00, 0, 1, 0, 0, 0, 1, 0x01], framing: .sonyHeader) == .controlAck)
        #expect(VISCACodec.decodeReply([0x02, 0x01, 0, 1, 0, 0, 0, 0, 0x01], framing: .sonyHeader) == .controlAck)
        #expect(
            VISCACodec.decodeReply([0x02, 0x01, 0, 2, 0, 0, 0, 1, 0x0F, 0x02], framing: .sonyHeader) == .messageError)
    }

    @Test("Lời đáp hỏng: cụt, thiếu FF, độ dài sai, quá cỡ đều thành unknown")
    func malformed() {
        #expect(VISCACodec.decodeReply([], framing: .raw) == .unknown)
        #expect(VISCACodec.decodeReply([0x90, 0x41], framing: .raw) == .unknown)
        #expect(VISCACodec.decodeReply([0x80, 0x41, 0xFF], framing: .raw) == .unknown)
        #expect(
            VISCACodec.decodeReply([0x01, 0x11, 0x00, 0x09, 0, 0, 0, 1, 0x90, 0x41, 0xFF], framing: .sonyHeader)
                == .unknown)
        #expect(VISCACodec.decodeReply([0x01, 0x11, 0x00, 0x00, 0, 0, 0, 1, 0x90], framing: .sonyHeader) == .unknown)
        #expect(VISCACodec.decodeReply([UInt8](repeating: 0xFF, count: 200), framing: .raw) == .unknown)
    }

    @Test("Tách luồng TCP: lời đáp gộp, cắt giữa chừng, phần dở để lần sau")
    func split() {
        let (replies, rest) = VISCACodec.splitReplies([0x90, 0x41, 0xFF, 0x90, 0x51, 0xFF, 0x90], framing: .raw)
        #expect(replies == [.ack(socket: 1), .completion(socket: 1)])
        #expect(rest == [0x90])
        let header: [UInt8] = [0x01, 0x11, 0x00, 0x03, 0, 0, 0, 1]
        let stream = header + [0x90, 0x41, 0xFF] + header + [0x90]
        let split = VISCACodec.splitReplies(stream, framing: .sonyHeader)
        #expect(split.replies == [.ack(socket: 1)])
        #expect(split.rest == header + [0x90])
        #expect(VISCACodec.splitReplies([0x01, 0x11, 0xFF, 0xFF, 0, 0, 0, 0], framing: .sonyHeader).rest.isEmpty)
        #expect(VISCACodec.splitReplies([UInt8](repeating: 0x90, count: 100), framing: .raw).rest.isEmpty)
    }

    @Test("Đọc ngược lệnh thô khứ hồi với mọi lệnh")
    func commandRoundTrip() {
        let commands: [VISCACommand] = [
            .recallPreset(0), .recallPreset(127), .savePreset(9), .home, .move(pan: 24, tilt: -20),
            .move(pan: -1, tilt: 0),
            .zoom(speed: 1), .zoom(speed: -8), .zoom(speed: 0),
        ]
        for command in commands {
            #expect(VISCACodec.payloads(command).compactMap(VISCACodec.command(fromPayload:)) == [command])
        }
        #expect(VISCACodec.command(fromPayload: [0x81, 0x09, 0x04, 0x00, 0xFF]) == nil)
    }

    @Test("10.000 khung ngẫu nhiên: không dừng chương trình, không lời đáp nào ngoài kiểu đã biết")
    func fuzz() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<10_000 {
            let bytes = (0..<Int.random(in: 0...40, using: &generator)).map { _ in
                UInt8.random(in: 0...255, using: &generator)
            }
            for framing in VISCAFraming.allCases {
                _ = VISCACodec.decodeReply(bytes, framing: framing)
                _ = VISCACodec.splitReplies(bytes, framing: framing)
                _ = VISCACodec.command(fromPayload: bytes)
            }
            var simulator = VISCASimulator(profile: .sony)
            _ = simulator.receive(bytes)
        }
    }

    @Test("Bộ giả lập Sony: đã nhận, xong; số thứ tự lùi thì báo sai, đặt lại thì nhận tiếp")
    func sonySimulator() {
        var simulator = VISCASimulator(profile: .sony)
        var sequence = VISCASequence()
        let frame = VISCACodec.encode(.recallPreset(2), framing: .sonyHeader, sequence: &sequence)[0]
        let replies = simulator.receive(frame).map { VISCACodec.decodeReply($0.bytes, framing: .sonyHeader) }
        #expect(replies == [.ack(socket: 1), .completion(socket: 1)])
        #expect(
            simulator.receive(frame).map { VISCACodec.decodeReply($0.bytes, framing: .sonyHeader) } == [.sequenceError])
        let reset = VISCACodec.resetSequence(framing: .sonyHeader) ?? []
        #expect(
            simulator.receive(reset).map { VISCACodec.decodeReply($0.bytes, framing: .sonyHeader) } == [.controlAck])
        sequence.reset()
        let again = VISCACodec.encode(.home, framing: .sonyHeader, sequence: &sequence)[0]
        #expect(simulator.receive(again).count == 2)
        #expect(simulator.received == [.recallPreset(2), .home])
    }

    @Test("Bộ giả lập OBSBOT chỉ báo xong; PTZOptics khung thô báo xong khi tới vị trí nhớ")
    func otherSimulators() {
        var sequence = VISCASequence()
        var obsbot = VISCASimulator(profile: .obsbot)
        let replies = obsbot.receive(VISCACodec.encode(.home, framing: .sonyHeader, sequence: &sequence)[0])
        #expect(replies.map { VISCACodec.decodeReply($0.bytes, framing: .sonyHeader) } == [.completion(socket: 1)])
        var ptz = VISCASimulator(profile: .ptzOptics, travelTime: 2)
        let recall = ptz.receive(VISCACodec.payloads(.recallPreset(1))[0])
        #expect(recall.map(\.delay) == [0, 2])
        #expect(
            recall.map { VISCACodec.decodeReply($0.bytes, framing: .raw) } == [.ack(socket: 1), .completion(socket: 1)])
        #expect(
            ptz.receive([0x81, 0x01, 0x7E, 0xFF]).map { VISCACodec.decodeReply($0.bytes, framing: .raw) } == [
                .error(code: 0x02)
            ])
    }
}
