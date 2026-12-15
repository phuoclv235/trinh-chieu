import Foundation
import Testing

@testable import TrinhChieu

/// Bộ cài Cầu nối (TZ.16): tổng SHA-256 của tệp tải về. Bản 0.9.7 coi `nil` của `FileHandle.read(upToCount:)` ở cuối
/// tệp là lỗi, nên mọi lần cài từ kho báo "Tệp tải về bị hỏng".
@Suite("Bộ cài Cầu nối Zoom")
struct ZoomBridgeKitInstallerTests {
    private func temporaryFile(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kit-\(UUID().uuidString).bin")
        try data.write(to: url)
        return url
    }

    @Test("Tệp nhỏ: đúng tổng chuẩn của \"abc\"")
    func smallFile() throws {
        let url = try temporaryFile(Data("abc".utf8))
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(
            ZoomBridgeKitInstaller.sha256Hex(ofFileAt: url)
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("Tệp rỗng và tệp dài hơn một khúc 8 MB đều tính được")
    func emptyAndMultiChunk() throws {
        let empty = try temporaryFile(Data())
        defer { try? FileManager.default.removeItem(at: empty) }
        #expect(
            ZoomBridgeKitInstaller.sha256Hex(ofFileAt: empty)
                == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        let big = try temporaryFile(Data(repeating: 0x61, count: (8 << 20) + 3))
        defer { try? FileManager.default.removeItem(at: big) }
        #expect(
            ZoomBridgeKitInstaller.sha256Hex(ofFileAt: big)
                == "d54a99c4e178084df6568d4af925039332e50826c4aadf42546934123e9a369d")
    }

    @Test("Tệp không có: trả nil, không sập")
    func missingFile() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("khong-co-\(UUID().uuidString)")
        #expect(ZoomBridgeKitInstaller.sha256Hex(ofFileAt: url) == nil)
    }
}
