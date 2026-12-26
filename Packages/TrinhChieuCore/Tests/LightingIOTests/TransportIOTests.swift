import Foundation
import Testing

@testable import LightingIO

/// Bộ đọc sACN viết riêng cho test (không dùng lại bộ mã hoá): trả đường và kênh.
private func decodeSACN(_ bytes: [UInt8]) -> (universe: Int, sequence: UInt8, slots: [UInt8])? {
    guard bytes.count >= 126, bytes[4..<16].elementsEqual(Array("ASC-E1.17".utf8) + [0, 0, 0]) else { return nil }
    let count = Int(bytes[123]) << 8 | Int(bytes[124])
    guard count >= 1, bytes.count == 125 + count, bytes[125] == 0 else { return nil }
    return (Int(bytes[113]) << 8 | Int(bytes[114]), bytes[111], Array(bytes[126...]))
}

private func decodeArtDmx(_ bytes: [UInt8]) -> (universe: Int, slots: [UInt8])? {
    guard bytes.count >= 18, bytes[0..<8].elementsEqual(Array("Art-Net".utf8) + [0]), bytes[8] == 0, bytes[9] == 0x50
    else { return nil }
    let length = Int(bytes[16]) << 8 | Int(bytes[17])
    guard bytes.count == 18 + length else { return nil }
    return (Int(bytes[15]) << 8 | Int(bytes[14]), Array(bytes[18...]))
}

@Suite("Gửi nhận UDP và cổng nối tiếp", .serialized)
struct TransportIOTests {
    @Test("Vòng lặp sACN và Art-Net qua 127.0.0.1")
    func loopback() throws {
        let receiver = try UDPReceiver(port: 0, bindAddress: "127.0.0.1")
        let sender = try UDPSender()
        let slots = (0..<512).map { UInt8($0 % 256) }
        let error = sender.send(
            SACNPacket.data(
                universe: 3, sequence: 42, cid: [UInt8](repeating: 1, count: 16), sourceName: "x", slots: slots),
            to: "127.0.0.1", port: receiver.port)
        #expect(error == nil)
        let first = receiver.receive(timeout: 2)
        let decoded = first.flatMap { decodeSACN($0.bytes) }
        #expect(decoded?.universe == 3)
        #expect(decoded?.sequence == 42)
        #expect(decoded?.slots == slots)
        #expect(first?.from == "127.0.0.1")

        sender.send(ArtNetPacket.dmx(universe: 300, sequence: 1, slots: slots), to: "127.0.0.1", port: receiver.port)
        let art = receiver.receive(timeout: 2).flatMap { decodeArtDmx($0.bytes) }
        #expect(art?.universe == 300)
        #expect(art?.slots == slots)
        #expect(receiver.receive(timeout: 0.05) == nil)
    }

    @Test("Địa chỉ sai, giao diện sai, gửi sau khi đóng: trả lỗi, không sập")
    func sendErrors() throws {
        let sender = try UDPSender()
        #expect(sender.send([1], to: "không phải IP", port: 1)?.kind == .badAddress)
        sender.close()
        #expect(sender.send([1], to: "127.0.0.1", port: 9)?.kind == .deviceLost)
        #expect(throws: DMXIOError.self) { try UDPSender(interface: "abc") }
        #expect(throws: DMXIOError.self) { try UDPReceiver(port: 0, bindAddress: "x") }
        for kind in [Int32(EHOSTUNREACH), EPERM, ENETDOWN, ENOENT, ENOTTY, ENXIO, EAGAIN, EINVAL, 9_999] {
            #expect(!(DMXIOError.fromErrno(kind, operation: "thử").errorDescription ?? "").isEmpty)
        }
        #expect(DMXIOError.fromErrno(EHOSTUNREACH, operation: "").kind == .localNetworkDenied)
        #expect(DMXIOError.fromErrno(ENETUNREACH, operation: "").kind == .networkDown)
    }

    @Test("Cổng nối tiếp: đường dẫn không có, tệp thường trả lỗi ngay")
    func serialErrors() throws {
        let start = Date()
        #expect(throws: DMXIOError.self) { try SerialPort(path: "/dev/khong-co-cong-nay") }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("serial-\(UUID().uuidString)")
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            _ = try SerialPort(path: file.path)
            Issue.record("tệp thường mà mở được như cổng nối tiếp")
        } catch let error as DMXIOError {
            #expect(error.kind == .notSerialPort)
        }
        #expect(Date().timeIntervalSince(start) < 2)
        #expect(SerialPort.candidatePorts(directory: "/khong-co").isEmpty)
    }

    @Test("Cổng nối tiếp giả (openpty): khung ENTTEC đi đúng byte, rút đầu kia thì báo lỗi")
    func pseudoTerminal() throws {
        var master: Int32 = -1
        var slave: Int32 = -1
        var name = [CChar](repeating: 0, count: 128)
        guard openpty(&master, &slave, &name, nil, nil) == 0 else {
            Issue.record("không mở được openpty")
            return
        }
        let path = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let port = try SerialPort(path: path)
        let frame = EnttecProPacket.sendDMX(slots: [10, 20, 30])
        #expect(port.write(frame) == nil)
        var received: [UInt8] = []
        let deadline = Date().addingTimeInterval(2)
        while received.count < frame.count && Date() < deadline {
            var buffer = [UInt8](repeating: 0, count: 1_024)
            let count = buffer.withUnsafeMutableBytes { read(master, $0.baseAddress, $0.count) }
            if count > 0 { received += buffer.prefix(count) } else { usleep(1_000) }
        }
        #expect(received == frame)
        port.close()
        #expect(port.write(frame)?.kind == .deviceLost)
        #expect(port.readAvailable().isEmpty)
        close(master)
        close(slave)
    }

    @Test("D25: bộ đệm cổng đầy giữa khung: phần còn lại gửi trước khung sau, luồng byte gồm toàn khung trọn")
    func partialWriteKeepsFrames() throws {
        var master: Int32 = -1
        var slave: Int32 = -1
        var name = [CChar](repeating: 0, count: 128)
        guard openpty(&master, &slave, &name, nil, nil) == 0 else {
            Issue.record("không mở được openpty")
            return
        }
        defer {
            close(master)
            close(slave)
        }
        let path = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let port = try SerialPort(path: path)
        defer { port.close() }
        let frame = EnttecProPacket.sendDMX(slots: (0..<512).map { UInt8($0 % 251) })
        var blocked = false
        for _ in 0..<2_000 where !blocked {
            if let error = port.write(frame) {
                #expect(error.kind == .wouldBlock)
                blocked = true
            }
        }
        guard blocked else { return }  // máy không bao giờ đầy bộ đệm: không thử được
        func drain() -> [UInt8] {
            var received: [UInt8] = []
            var idle = 0
            while idle < 50 {
                var buffer = [UInt8](repeating: 0, count: 8_192)
                let count = buffer.withUnsafeMutableBytes { read(master, $0.baseAddress, $0.count) }
                if count > 0 {
                    received += buffer.prefix(count)
                    idle = 0
                } else {
                    usleep(1_000)
                    idle += 1
                }
            }
            return received
        }
        let flags = fcntl(master, F_GETFL, 0)
        _ = fcntl(master, F_SETFL, flags | O_NONBLOCK)
        var stream = drain()
        #expect(port.write(frame) == nil)
        stream += drain()
        #expect(stream.count % frame.count == 0)
        let whole = stream == Array([[UInt8]](repeating: frame, count: stream.count / frame.count).joined())
        #expect(whole, "luồng byte có khung bị cắt")
    }
}
