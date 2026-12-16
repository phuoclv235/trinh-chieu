import Foundation
import Testing

@testable import CurtainKit

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

@Suite("Vùng nhớ chung và ổ cắm của Màn chắn")
struct CurtainTransportTests {
    private static func uniqueShmName() -> String {
        "/tctest-\(UInt32.random(in: 0...UInt32.max) % 1_000_000)-\(getpid() % 10_000)"
    }

    @Test("Tạo, mở chỉ đọc, đọc đúng byte; tên trùng không ghi đè")
    func sharedMemoryRoundTrip() throws {
        let name = Self.uniqueShmName()
        defer { CurtainSharedMemory.unlink(name: name) }
        let writer = try #require(CurtainSharedMemory.create(name: name, byteCount: 4_096))
        let bytes = try #require(writer.mutableBytes)
        bytes.storeBytes(of: 0xAB, toByteOffset: 100, as: UInt8.self)
        #expect(CurtainSharedMemory.create(name: name, byteCount: 4_096) == nil)
        let reader = try #require(CurtainSharedMemory.openReadOnly(name: name, minimumByteCount: 4_096))
        #expect(reader.mutableBytes == nil)
        #expect(reader.bytes.load(fromByteOffset: 100, as: UInt8.self) == 0xAB)
        var out = [UInt8](repeating: 0, count: 4)
        #expect(out.withUnsafeMutableBytes { reader.copy(offset: 99, count: 4, into: $0.baseAddress!) })
        #expect(out == [0, 0xAB, 0, 0])
        #expect(!out.withUnsafeMutableBytes { reader.copy(offset: 4_094, count: 4, into: $0.baseAddress!) })
    }

    @Test("Mở vùng nhỏ hơn cỡ được báo, tên vắng, tên sai: nil")
    func sharedMemoryRejectsBadInput() throws {
        let name = Self.uniqueShmName()
        defer { CurtainSharedMemory.unlink(name: name) }
        _ = try #require(CurtainSharedMemory.create(name: name, byteCount: 1_024))
        #expect(CurtainSharedMemory.openReadOnly(name: name, minimumByteCount: 1_000_000) == nil)
        #expect(CurtainSharedMemory.openReadOnly(name: Self.uniqueShmName(), minimumByteCount: 16) == nil)
        #expect(CurtainSharedMemory.create(name: "khong-co-gach", byteCount: 16) == nil)
        #expect(CurtainSharedMemory.create(name: "/a/b", byteCount: 16) == nil)
    }

    @Test("Bỏ tên sau khi ánh xạ: bên đọc vẫn giữ được hình")
    func unlinkKeepsMapping() throws {
        let name = Self.uniqueShmName()
        let writer = try #require(CurtainSharedMemory.create(name: name, byteCount: 64))
        writer.mutableBytes?.storeBytes(of: 7, toByteOffset: 0, as: UInt8.self)
        let reader = try #require(CurtainSharedMemory.openReadOnly(name: name, minimumByteCount: 64))
        #expect(CurtainSharedMemory.unlink(name: name))
        #expect(CurtainSharedMemory.openReadOnly(name: name, minimumByteCount: 64) == nil)
        #expect(reader.bytes.load(as: UInt8.self) == 7)
    }

    @Test("Bộ đệm đầu ra: không ghi lại ngăn chưa được chép, tin frame đúng ngăn")
    func outputBufferSlots() throws {
        let output = CurtainOutput(
            id: "program", displayUUID: "UUID-1", width: 4, height: 2, bytesPerRow: 16,
            shmName: Self.uniqueShmName())
        let buffer = try #require(CurtainOutputBuffer(output: output))
        defer { buffer.unlink() }
        let first = try #require(buffer.beginWrite())
        first.bytes.initializeMemory(as: UInt8.self, repeating: 1, count: output.slotByteCount)
        #expect(buffer.finishWrite(slot: first.slot) == .frame(outputID: "program", slot: first.slot, sequence: 1))
        let second = try #require(buffer.beginWrite())
        #expect(second.slot != first.slot)
        #expect(buffer.finishWrite(slot: second.slot) == .frame(outputID: "program", slot: second.slot, sequence: 2))
        // Màn chắn chưa báo chép khung 1: không được ghi lại ngăn của nó.
        #expect(buffer.beginWrite() == nil)
        buffer.markCopied(through: 1)
        #expect(buffer.beginWrite()?.slot == first.slot)
        let reader = try #require(
            CurtainSharedMemory.openReadOnly(name: output.shmName, minimumByteCount: output.sharedMemoryByteCount))
        #expect(reader.bytes.load(fromByteOffset: first.slot * output.slotByteCount, as: UInt8.self) == 1)
    }

    @Test("Ổ cắm: nghe, nối, gửi nhận dòng tin, đóng thì bên kia biết")
    func socketExchange() throws {
        let directory = FileManager.default.temporaryDirectory.path
        let path = try #require(CurtainNames.socketPath(directory: directory, bundleID: "test.\(getpid()).\(UUID())"))
        defer { _ = unlink(path) }
        let listener = try #require(CurtainSocket.listen(path: path))
        defer { close(listener) }
        let client = try #require(CurtainSocket.connect(path: path))
        var server: Int32?
        for _ in 0..<200 where server == nil {
            server = CurtainSocket.accept(listener: listener)
            if server == nil { usleep(5_000) }
        }
        let accepted = try #require(server)
        defer { close(accepted) }
        // Đã có bên nghe: bên thứ hai không tranh (lần thử nối của nó để lại một kết nối đóng ngay, bên nghe bỏ qua).
        #expect(CurtainSocket.listen(path: path) == nil)
        let hello = CurtainMessage.hello(protocolVersion: 1, appBuild: "1", pid: 42, crashLoopWindow: 60)
        #expect(CurtainSocket.write(try #require(hello.encodedLine()), to: client) == .sent)
        var decoder = CurtainLineDecoder()
        var received: [CurtainMessage] = []
        for _ in 0..<200 where received.isEmpty {
            if let bytes = CurtainSocket.read(from: accepted) { received += decoder.feed(bytes) }
            if received.isEmpty { usleep(5_000) }
        }
        #expect(received == [hello])
        close(client)
        var closed = false
        for _ in 0..<200 where !closed {
            closed = CurtainSocket.read(from: accepted) == nil
            if !closed { usleep(5_000) }
        }
        #expect(closed)
        #expect(CurtainSocket.write([0x41, 0x0A], to: accepted) == .closed)
    }

    @Test("Tệp ổ cắm cũ còn sót (Màn chắn trước đã chết): nghe lại được")
    func staleSocketFile() throws {
        let directory = FileManager.default.temporaryDirectory.path
        let path = try #require(CurtainNames.socketPath(directory: directory, bundleID: "stale.\(getpid()).\(UUID())"))
        defer { _ = unlink(path) }
        let first = try #require(CurtainSocket.listen(path: path))
        close(first)
        let second = try #require(CurtainSocket.listen(path: path))
        close(second)
    }
}
