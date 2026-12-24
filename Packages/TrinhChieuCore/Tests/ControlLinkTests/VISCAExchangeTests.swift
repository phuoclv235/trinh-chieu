import ControlLink
import CoreModel
import Testing

@Suite("Một lượt gửi VISCA")
struct VISCAExchangeTests {
    @Test("Đã nhận hay xong thì gửi khung kế; lệnh bị huỷ do lệnh dừng không phải lỗi")
    func done() {
        #expect(VISCAExchange.step(after: .ack(socket: 1), retried: false) == .done)
        #expect(VISCAExchange.step(after: .completion(socket: 1), retried: false) == .done)
        #expect(VISCAExchange.step(after: .error(code: 0x04), retried: false) == .done)
    }

    @Test("Sai số thứ tự: đặt lại và gửi lại đúng một lần")
    func sequenceRetry() {
        #expect(VISCAExchange.step(after: .sequenceError, retried: false) == .resetAndRetry)
        #expect(VISCAExchange.step(after: .sequenceError, retried: true) == .failed(.sequence))
    }

    @Test("Lỗi gom theo cách xử lý; lời đáp lạ thì chờ tiếp")
    func failures() {
        #expect(VISCAExchange.step(after: .error(code: 0x02), retried: false) == .failed(.wrongFormat))
        #expect(VISCAExchange.step(after: .messageError, retried: false) == .failed(.wrongFormat))
        #expect(VISCAExchange.step(after: .error(code: 0x03), retried: false) == .failed(.busy))
        #expect(VISCAExchange.step(after: .error(code: 0x41), retried: false) == .failed(.busy))
        #expect(VISCAExchange.step(after: .error(code: 0x05), retried: false) == .failed(.rejected(code: 5)))
        #expect(VISCAExchange.step(after: .unknown, retried: false) == .wait)
        #expect(VISCAExchange.step(after: .controlAck, retried: false) == .wait)
        #expect(VISCAExchange.message(for: .rejected(code: 0x05)) == "camera báo lỗi 05")
    }

    @Test("Chỉ gửi tới mạng nội bộ")
    func localOnly() {
        for host in ["192.168.1.50", "10.0.0.8", "172.20.1.2", "ptz-buc-giang.local", "fe80::1", " 192.168.0.9 "] {
            #expect(VISCAExchange.allows(host: host), "\(host)")
        }
        for host in ["", "8.8.8.8", "camera.example.com", "172.32.0.1", "192.168.1", "999.1.1.1"] {
            #expect(!VISCAExchange.allows(host: host), "\(host)")
        }
    }

    @Test("Khứ hồi với bộ giả lập: mọi lời đáp của ba hãng đều đi tới xong")
    func simulatorReplies() {
        var sequence = VISCASequence()
        for profile in VISCAProfile.allCases {
            let frames = VISCACodec.encode(.stop, framing: profile.framing, sequence: &sequence)
            #expect(frames.count == 2)
            for frame in frames {
                let reply = [UInt8(0x90), 0x41, 0xFF]
                let wrapped =
                    profile.framing == .raw
                    ? reply : [0x01, 0x11, 0x00, UInt8(reply.count), 0, 0, 0, 1] + reply
                #expect(!frame.isEmpty)
                #expect(
                    VISCAExchange.step(
                        after: VISCACodec.decodeReply(wrapped, framing: profile.framing), retried: false) == .done)
            }
        }
    }
}
