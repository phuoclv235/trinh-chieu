import Foundation
import Testing

@testable import Importers

/// Nhập tài liệu không nạp tệp quá lớn vào bộ nhớ và không đọc mọi tệp cùng lúc (dò lỗi 25/12, T37).
@Suite("ImportRegistry: trần cỡ tệp, giới hạn số tệp nhập cùng lúc")
struct ImportLimitTests {
    /// Bộ nhập giả: đếm số lượt đang chạy cùng lúc, mỗi lượt giữ chừng 30 ms.
    struct CountingImporter: DocumentImporter {
        /// Đếm bằng `NSLock` thay cho `static let … = Mutex(0)`: Swift 6.1 trên Linux dưới TSan báo "Swift access
        /// race" ở `withLock` của `Mutex` tĩnh khi nhiều luồng gọi cùng lúc (docs/nhat-ky-loi-ci.md CI-72).
        static let running = LockedCount()
        static let peak = LockedCount()
        static let displayName = "Giả"
        static let fileExtensions = ["dem"]
        static func canImport(_ data: Data, filename: String) -> Bool { filename.hasSuffix(".dem") }

        func importDocuments(from data: Data, filename: String) throws -> ImportOutcome {
            let now = Self.running.withLock { value -> Int in
                value += 1
                return value
            }
            Self.peak.withLock { $0 = max($0, now) }
            Thread.sleep(forTimeInterval: 0.03)
            Self.running.withLock { $0 -= 1 }
            return ImportOutcome(presentations: [])
        }
    }

    final class LockedCount: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        func withLock<T>(_ body: (inout Int) -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body(&value)
        }
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("t37-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Tệp lớn hơn trần bị từ chối trước khi đọc, lỗi có tên tệp; tệp khác vẫn nhập")
    func oversizedFileRejectedBeforeReading() async throws {
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let big = folder.appendingPathComponent("rat-lon.txt")
        #expect(FileManager.default.createFile(atPath: big.path, contents: Data("Câu 1\n".utf8)))
        // Tệp thưa: cỡ lớn hơn trần mà không tốn đĩa thật.
        let handle = try FileHandle(forWritingTo: big)
        try handle.truncate(atOffset: UInt64(ImportRegistry.maxFileBytes) + 1)
        try handle.close()
        let small = try fixtureURL("Lyrics/01-nhan-ngoac-vuong.txt")

        let report = await testRegistry.importFiles(at: [big, small])
        #expect(report.files.count == 2)
        guard case .failure(let error) = report.files[0].result else {
            Issue.record("tệp quá trần phải báo lỗi")
            return
        }
        #expect(error.filename == "rat-lon.txt")
        if case .invalidContent(_, let reason) = error {
            #expect(reason.contains("\(ImportRegistry.maxFileBytes / 1_048_576)"))
        } else {
            Issue.record("lỗi phải là sai quy cách có cỡ tệp, nhận \(error)")
        }
        #expect(report.files[1].isSuccess)
    }

    @Test("Nhiều tệp: không quá maxConcurrentFiles tệp chạy cùng lúc, kết quả vẫn theo thứ tự")
    func concurrencyIsBounded() async throws {
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = try (0..<12).map { index -> URL in
            let url = folder.appendingPathComponent("tep-\(index).dem")
            try Data("\(index)".utf8).write(to: url)
            return url
        }
        CountingImporter.peak.withLock { $0 = 0 }
        let report = await ImportRegistry(importers: [CountingImporter()]).importFiles(at: urls)
        #expect(report.files.map(\.filename) == urls.map(\.lastPathComponent))
        #expect(report.files.allSatisfy { $0.isSuccess })
        let peak = CountingImporter.peak.withLock { $0 }
        #expect(peak <= ImportRegistry.maxConcurrentFiles, "chạy cùng lúc \(peak)")
        #expect(peak >= 1)
    }
}
