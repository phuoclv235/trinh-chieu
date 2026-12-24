// visca-sim: camera PTZ giả cho TV.4. Nghe UDP hoặc TCP, trả lời theo kiểu hãng, in lệnh nhận được.
//
//   swift run visca-sim --profile sony                 UDP 52381, khung có đầu 8 byte
//   swift run visca-sim --profile obsbot               UDP 52381, chỉ báo "xong"
//   swift run visca-sim --profile ptzoptics --tcp 5678 TCP, khung thô, "xong" sau 1,5 giây khi gọi vị trí nhớ
//   swift run visca-sim --profile ptzoptics --udp 1259
//   --host 0.0.0.0 để nhận từ máy khác (mặc định 127.0.0.1), --travel 3 để đổi thời gian quay.

import ControlLink
import CoreModel
import Foundation

#if canImport(Glibc)
    import Glibc
    let datagram = Int32(SOCK_DGRAM.rawValue)
    let streamKind = Int32(SOCK_STREAM.rawValue)
#else
    import Darwin
    let datagram = SOCK_DGRAM
    let streamKind = SOCK_STREAM
#endif

let arguments = CommandLine.arguments
func say(_ text: String) {
    print(text)
    fflush(nil)
}
func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}
guard let profile = VISCASimulator.Profile(rawValue: option("--profile") ?? "sony") else {
    say("Kiểu hãng không hợp lệ. Chọn: \(VISCASimulator.Profile.allCases.map(\.rawValue).joined(separator: ", "))")
    exit(2)
}
let host = option("--host") ?? "127.0.0.1"
let travel = Double(option("--travel") ?? "1.5") ?? 1.5
let useTCP = option("--tcp") != nil
let port = UInt16(option("--tcp") ?? option("--udp") ?? (profile == .ptzOptics ? "1259" : "52381")) ?? 52381

final class State: @unchecked Sendable {
    let lock = NSLock()
    var simulator: VISCASimulator
    init(_ simulator: VISCASimulator) { self.simulator = simulator }
    func receive(_ bytes: [UInt8]) -> [VISCASimulator.Reply] {
        lock.lock()
        defer { lock.unlock() }
        let before = simulator.received.count
        let replies = simulator.receive(bytes)
        let hex = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        if simulator.received.count > before, let command = simulator.received.last {
            say("← \(hex)  = \(command.summary)")
        } else if let first = replies.first,
            VISCACodec.decodeReply(first.bytes, framing: simulator.profile.framing) == .sequenceError
        {
            say("← \(hex)  (sai số thứ tự, bỏ; chờ lệnh đặt lại)")
        } else if let first = replies.first,
            VISCACodec.decodeReply(first.bytes, framing: simulator.profile.framing) == .controlAck
        {
            say("← \(hex)  (đặt lại số thứ tự)")
        } else {
            say("← \(hex)  (không phải lệnh camera)")
        }
        return replies
    }
}
let state = State(VISCASimulator(profile: profile, travelTime: travel))

func address(_ host: String, _ port: UInt16) -> sockaddr_in {
    var value = sockaddr_in()
    value.sin_family = sa_family_t(AF_INET)
    value.sin_port = port.bigEndian
    inet_pton(AF_INET, host, &value.sin_addr)
    return value
}

func bindSocket(_ kind: Int32) -> Int32 {
    let fd = socket(AF_INET, kind, 0)
    var yes: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
    var local = address(host, port)
    let result = withUnsafePointer(to: &local) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    guard fd >= 0, result == 0 else {
        say("Không mở được cổng \(host):\(port) (\(String(cString: strerror(errno))))")
        exit(1)
    }
    return fd
}

say("visca-sim \(profile.rawValue) · \(useTCP ? "TCP" : "UDP") \(host):\(port) · Ctrl-C để dừng")
let queue = DispatchQueue(label: "visca-sim.reply")

if useTCP {
    let server = bindSocket(streamKind)
    listen(server, 4)
    while true {
        let client = accept(server, nil, nil)
        guard client >= 0 else { continue }
        say("Máy điều khiển đã nối")
        Thread.detachNewThread {
            var pending: [UInt8] = []
            var buffer = [UInt8](repeating: 0, count: 512)
            while true {
                let count = recv(client, &buffer, buffer.count, 0)
                guard count > 0 else { break }
                pending += buffer.prefix(count)
                // Lệnh thô kết thúc bằng FF: tách từng lệnh.
                while let end = pending.firstIndex(of: 0xFF) {
                    let frame = Array(pending[...end])
                    pending.removeSubrange(...end)
                    for reply in state.receive(frame) {
                        queue.asyncAfter(deadline: .now() + reply.delay) {
                            _ = reply.bytes.withUnsafeBytes { send(client, $0.baseAddress, reply.bytes.count, 0) }
                        }
                    }
                }
                if pending.count > VISCACodec.maxReplyLength { pending.removeAll() }
            }
            say("Máy điều khiển đã ngắt")
            queue.asyncAfter(deadline: .now() + 5) { close(client) }
        }
    }
} else {
    let fd = bindSocket(datagram)
    var buffer = [UInt8](repeating: 0, count: 2048)
    while true {
        var peer = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = withUnsafeMutablePointer(to: &peer) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
        }
        guard count > 0 else { continue }
        let peerCopy = peer
        for reply in state.receive(Array(buffer.prefix(count))) {
            queue.asyncAfter(deadline: .now() + reply.delay) {
                var target = peerCopy
                _ = withUnsafePointer(to: &target) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                        reply.bytes.withUnsafeBytes {
                            sendto(
                                fd, $0.baseAddress, reply.bytes.count, 0, address,
                                socklen_t(MemoryLayout<sockaddr_in>.size))
                        }
                    }
                }
            }
        }
    }
}
