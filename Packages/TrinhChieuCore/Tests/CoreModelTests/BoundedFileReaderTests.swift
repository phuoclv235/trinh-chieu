import CorruptCorpus
import Foundation
import Testing

@testable import CoreModel

/// TR.6 mục 3.1: đọc tệp có thời hạn, ổ không phản hồi không dồn luồng chờ.
@Suite("Đọc tệp có thời hạn (TR.6)")
struct BoundedFileReaderTests {
    /// Cổng chặn lần đọc giả lập ổ treo, mở bằng tay.
    final class Gate: @unchecked Sendable {
        private let semaphore = DispatchSemaphore(value: 0)
        func wait() { semaphore.wait() }
        func open() { semaphore.signal() }
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("BoundedFileReaderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Ổ của đường dẫn: /Volumes/<tên> hoặc /")
    func volumes() {
        #expect(BoundedFileReader.volume(of: URL(fileURLWithPath: "/Volumes/NAS/media/a.mp4")) == "/Volumes/NAS")
        #expect(BoundedFileReader.volume(of: URL(fileURLWithPath: "/Volumes/NAS")) == "/Volumes/NAS")
        #expect(BoundedFileReader.volume(of: URL(fileURLWithPath: "/Users/phuoc/a.mp4")) == "/")
        #expect(BoundedFileReader.volume(of: URL(fileURLWithPath: "/Volumes")) == "/")
        let icloud = "/Users/phuoc/Library/Mobile Documents/com~apple~CloudDocs"
        #expect(BoundedFileReader.volume(of: URL(fileURLWithPath: icloud + "/Nen/a.jpg")) == icloud)
        let drive = "/Users/phuoc/Library/CloudStorage/GoogleDrive-x"
        #expect(BoundedFileReader.volume(of: URL(fileURLWithPath: drive + "/b.png")) == drive)
    }

    @Test("Dò lỗi R2: tệp kẹt trên ổ máy không làm lần đọc sau trên ổ máy hỏng theo")
    func systemVolumeNeverMarkedStuck() async {
        let gate = Gate()
        defer { gate.open() }
        let reader = BoundedFileReader(
            timeout: 0.2,
            readData: { url in
                if url.lastPathComponent == "cham.jpg" { gate.wait() }
                return Data("ok".utf8)
            })
        #expect(await reader.read(URL(fileURLWithPath: "/Users/a/cham.jpg")) == .failure(.timedOut(seconds: 0.2)))
        #expect(reader.unresponsiveVolumes.isEmpty)
        #expect(await reader.read(URL(fileURLWithPath: "/Users/a/khac.jpg")) == .success(Data("ok".utf8)))
    }

    @Test("Dò lỗi R9: tệp lớn hơn trần báo quá lớn mà không đọc trọn")
    func tooLargeWithoutFullRead() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("lon.png")
        try Data(count: 64).write(to: url)
        let reader = BoundedFileReader(timeout: 60, maxBytes: 10)
        #expect(await reader.read(url) == .failure(.tooLarge(bytes: 64, limit: 10)))
        let exact = directory.appendingPathComponent("vua.png")
        try Data(count: 10).write(to: exact)
        #expect(await reader.read(exact) == .success(Data(count: 10)))
    }

    @Test("Tệp thật: đọc đủ; tệp hỏng mọi kiểu vẫn trả về trong thời hạn; đường dẫn khó báo lỗi gọn")
    func realFiles() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // Hạn rộng: test này kiểm nội dung đọc được và lỗi gọn. Thời gian chờ của `await` dưới tải song song của bộ
        // test (luồng async bận) không nói gì về bộ đọc; thời hạn được kiểm ở `hangingVolume`.
        let reader = BoundedFileReader(timeout: 60)
        let sample = Data((0..<4_096).map { UInt8(truncatingIfNeeded: $0) })
        for variant in CorruptCorpus.all(for: sample, kind: .binary) {
            let url = directory.appendingPathComponent("\(variant.name).bin")
            try variant.data.write(to: url)
            let result = await reader.read(url)
            #expect(result == .success(variant.data), "\(variant)")
        }
        let oddities = try CorruptCorpus.writeFileSystemOddities(in: directory, fileExtension: "mp4", content: sample)
        for oddity in oddities {
            let result = await reader.read(oddity.url)
            if oddity.isReadable {
                #expect(result == .success(sample), "\(oddity)")
            } else if case .failure(.unreadable) = result {
                // Đúng: lỗi gọn, không treo.
            } else {
                Issue.record("\(oddity): \(result)")
            }
        }
        #expect(reader.unresponsiveVolumes.isEmpty)
    }

    @Test("Bộ kiểm tệp có mặt: tệp có, tệp 0 byte, tệp hỏng đều có mặt; thiếu, thư mục, liên kết vòng báo lỗi gọn")
    func existenceProbe() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // Hạn rộng: test kiểm kết quả, không kiểm giờ (thời hạn đã kiểm ở `hangingVolume`).
        let probe = BoundedFileReader.existenceProbe(timeout: 60)
        let sample = Data((0..<1_024).map { UInt8(truncatingIfNeeded: $0) })
        for variant in CorruptCorpus.all(for: sample, kind: .binary) {
            let url = directory.appendingPathComponent("\(variant.name).mp4")
            try variant.data.write(to: url)
            #expect(await probe.read(url) == .success(Data()), "\(variant)")
        }
        let missing = directory.appendingPathComponent("khong-co.mp4")
        if case .failure(.unreadable) = await probe.read(missing) {
        } else {
            Issue.record("Tệp thiếu phải báo unreadable")
        }
        if case .failure(.unreadable) = await probe.read(directory) {
        } else {
            Issue.record("Thư mục phải báo unreadable")
        }
        let oddities = try CorruptCorpus.writeFileSystemOddities(in: directory, fileExtension: "mp4", content: sample)
        for oddity in oddities {
            let result = await probe.read(oddity.url)
            switch result {
            case .success, .failure(.unreadable):
                break
            default:
                Issue.record("\(oddity): \(result)")
            }
        }
        #expect(probe.unresponsiveVolumes.isEmpty)
    }

    @Test("Tệp quá trần thì báo tooLarge")
    func tooLarge() async {
        let reader = BoundedFileReader(timeout: 5, maxBytes: 10, readData: { _ in Data(count: 11) })
        #expect(await reader.read(URL(fileURLWithPath: "/tmp/a")) == .failure(.tooLarge(bytes: 11, limit: 10)))
    }

    @Test("Ổ treo: quá hạn trả timedOut; lần đọc mới trên cùng ổ báo ngay, ổ khác vẫn đọc; ổ có lại thì đọc tiếp")
    func hangingVolume() async throws {
        let gate = Gate()
        let reader = BoundedFileReader(
            timeout: 0.2,
            readData: { url in
                if url.path.hasPrefix("/Volumes/NAS") { gate.wait() }
                return Data("ok".utf8)
            })
        let nasFile = URL(fileURLWithPath: "/Volumes/NAS/media/nen.mp4")
        // Lần đọc trên ổ NAS không bao giờ tự trả về khi cổng còn đóng: có kết quả `timedOut` tức là hạn chót đã
        // cắt ngang. Không đo bằng đồng hồ vì `await` có thể trễ vài giây khi bộ test chạy song song.
        #expect(await reader.read(nasFile) == .failure(.timedOut(seconds: 0.2)))
        #expect(reader.unresponsiveVolumes == ["/Volumes/NAS"])
        #expect(await reader.read(nasFile) == .failure(.volumeUnresponsive(volume: "/Volumes/NAS")))
        #expect(await reader.read(URL(fileURLWithPath: "/Users/a.png")) == .success(Data("ok".utf8)))

        gate.open()
        // Lần đọc kẹt trả về ở nền: chờ dấu được gỡ.
        var waited = 0
        while !reader.unresponsiveVolumes.isEmpty, waited < 200 {
            try await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        #expect(reader.unresponsiveVolumes.isEmpty)
        gate.open()
        #expect(await reader.read(nasFile) == .success(Data("ok".utf8)))
    }

    @Test("Lần đọc xong sát hạn chót: ổ không bao giờ bị kẹt dấu sau khi mọi lần đọc đã trả về")
    func readFinishingAtDeadline() async throws {
        // Lần đọc ngủ đúng bằng thời hạn, để lần đọc và hạn chót tranh nhau nhiều lần.
        let reader = BoundedFileReader(
            timeout: 0.005,
            readData: { _ in
                Thread.sleep(forTimeInterval: 0.005)
                return Data("ok".utf8)
            })
        let url = URL(fileURLWithPath: "/Volumes/NAS/a.mp4")
        for _ in 0..<100 {
            _ = await reader.read(url)
            var waited = 0
            while !reader.unresponsiveVolumes.isEmpty, waited < 500 {
                try await Task.sleep(for: .milliseconds(2))
                waited += 1
            }
            try #require(reader.unresponsiveVolumes.isEmpty, "ổ còn bị đánh dấu sau khi lần đọc đã trả về")
        }
    }

    @Test("Nhiều lần đọc cùng lúc từ nhiều luồng: mỗi lần trả đúng một kết quả")
    func concurrentReads() async {
        let reader = BoundedFileReader(timeout: 5, readData: { url in Data(url.lastPathComponent.utf8) })
        let results = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for index in 0..<64 {
                group.addTask {
                    let url = URL(fileURLWithPath: "/tmp/tep-\(index)")
                    return await reader.read(url) == .success(Data("tep-\(index)".utf8))
                }
            }
            var collected: [Bool] = []
            for await value in group { collected.append(value) }
            return collected
        }
        #expect(results.count == 64 && results.allSatisfy { $0 })
    }

    @Test("Đọc đồng bộ (giải mã ảnh trên hàng đợi nền): tệp thật đọc đủ, ổ treo trả timedOut rồi volumeUnresponsive")
    func readNowHangingVolume() throws {
        let gate = Gate()
        let reader = BoundedFileReader(
            timeout: 0.2,
            readData: { url in
                if url.path.hasPrefix("/Volumes/NAS") { gate.wait() }
                return Data("ok".utf8)
            })
        let nasImage = URL(fileURLWithPath: "/Volumes/NAS/anh/nen.jpg")
        // Cổng còn đóng: lần đọc chỉ trả về được nhờ hạn chót.
        #expect(reader.readNow(nasImage) == .failure(.timedOut(seconds: 0.2)))
        #expect(reader.readNow(nasImage) == .failure(.volumeUnresponsive(volume: "/Volumes/NAS")))
        #expect(reader.readNow(URL(fileURLWithPath: "/Users/a.png")) == .success(Data("ok".utf8)))
        gate.open()
        var waited = 0
        while !reader.unresponsiveVolumes.isEmpty, waited < 500 {
            Thread.sleep(forTimeInterval: 0.01)
            waited += 1
        }
        #expect(reader.unresponsiveVolumes.isEmpty)
        gate.open()
        #expect(reader.readNow(nasImage) == .success(Data("ok".utf8)))
    }

    @Test("Đọc đồng bộ nhiều luồng cùng lúc trên ổ treo: mọi lần đều trả về, không lần nào chờ mãi")
    func readNowManyThreadsOnHangingVolume() async {
        let gate = Gate()
        defer { for _ in 0..<64 { gate.open() } }
        let reader = BoundedFileReader(
            timeout: 0.2,
            readData: { _ in
                gate.wait()
                return Data()
            })
        let results = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for index in 0..<16 {
                group.addTask {
                    let url = URL(fileURLWithPath: "/Volumes/NAS/anh-\(index).png")
                    let result = await Task.detached { reader.readNow(url) }.value
                    switch result {
                    case .failure(.timedOut), .failure(.volumeUnresponsive): return true
                    default: return false
                    }
                }
            }
            var collected: [Bool] = []
            for await value in group { collected.append(value) }
            return collected
        }
        #expect(results.count == 16 && results.allSatisfy { $0 })
    }

    @Test("Bộ đọc media dùng chung: ảnh đọc đủ, phần đầu tệp chỉ đọc tối đa 512 KB, tệp hỏng và thiếu báo gọn")
    func mediaFileAccess() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let big = Data((0..<(MediaFileAccess.headerBytes + 10_000)).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        let bigURL = directory.appendingPathComponent("lon.png")
        try big.write(to: bigURL)
        #expect(await MediaFileAccess.images.read(bigURL) == .success(big))
        #expect(await MediaFileAccess.imageHeaders.read(bigURL) == .success(big.prefix(MediaFileAccess.headerBytes)))

        let small = Data("PNG nho".utf8)
        let smallURL = directory.appendingPathComponent("nho.png")
        try small.write(to: smallURL)
        #expect(await MediaFileAccess.imageHeaders.read(smallURL) == .success(small))

        for variant in CorruptCorpus.all(for: small, kind: .binary) {
            let url = directory.appendingPathComponent("\(variant.name).jpg")
            try variant.data.write(to: url)
            #expect(
                await MediaFileAccess.imageHeaders.read(url)
                    == .success(variant.data.prefix(MediaFileAccess.headerBytes)))
        }
        let missing = directory.appendingPathComponent("thieu.jpg")
        for reader in [MediaFileAccess.images, MediaFileAccess.imageHeaders, MediaFileAccess.existence] {
            if case .failure(.unreadable) = await reader.read(missing) {
            } else {
                Issue.record("Tệp thiếu phải báo unreadable")
            }
        }
        let oddities = try CorruptCorpus.writeFileSystemOddities(in: directory, fileExtension: "png", content: small)
        for oddity in oddities {
            switch await MediaFileAccess.imageHeaders.read(oddity.url) {
            case .success, .failure(.unreadable):
                break
            case let other:
                Issue.record("\(oddity): \(other)")
            }
        }
        #expect(MediaFileAccess.imageMessage(for: .timedOut(seconds: 5)) == "Không đọc được ổ chứa ảnh")
        #expect(
            MediaFileAccess.imageMessage(for: .volumeUnresponsive(volume: "/Volumes/NAS"))
                == "Không đọc được ổ chứa ảnh")
    }

    @Test("Lịch thử lại: 1, 2, 5 giây rồi thôi")
    func retrySchedule() {
        let schedule = RetrySchedule()
        #expect((0...4).map(schedule.delay(afterFailure:)) == [nil, 1, 2, 5, nil])
    }
}
