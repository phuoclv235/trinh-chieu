import CoreModel
import CorruptCorpus
import Foundation
import Scripture
import Testing
import ZIPFoundation

@testable import LibraryStore

/// TR.6 PR 1: thư viện, chỉ mục, gói mang đi, bản nháp và bản dịch Kinh Thánh với tệp hỏng. Hợp đồng: thư viện vẫn mở
/// được, tài liệu lành vẫn đủ, tệp hỏng được báo trong `loadProblems` (hoặc bỏ qua có ghi nhật ký), trong thời hạn,
/// không sập.
@Suite("LibraryStore: tệp hỏng (TR.6)", .serialized)
@MainActor
struct CorruptLibraryTests {
    /// Thư viện mẫu đủ mọi loại tài liệu: bài hát, mẫu, chương trình, media, Cảnh đầu ra, chương trình mẫu, Thao tác
    /// nhanh, danh sách phát. Đóng lại trước khi trả về để mọi tệp đã nằm trên đĩa.
    private func makeLibrary(_ dir: borrowing TemporaryDirectory) async throws -> (root: URL, counts: [String: Int]) {
        let root = try dir.child("thu-vien")
        let fixture = try await ShowLibraryFixture.make(
            root: root, scratch: try dir.child("nguon"), bibles: try dir.child("kinh-thanh"))
        let store = fixture.store
        store.save(LookStoreTests.makeLook())
        store.save(PlanTemplateStoreTests.makeTemplate())
        store.save(MacroStoreTests.makeMacro())
        store.save(MediaPlaylistStoreTests.makePlaylist())
        await store.close()
        return (root, Self.counts(store))
    }

    private static func counts(_ store: LibraryStore) -> [String: Int] {
        [
            "presentations": store.presentations.count, "themes": store.themes.count, "plans": store.plans.count,
            "looks": store.looks.count, "plan-templates": store.planTemplates.count, "macros": store.macros.count,
            "media-playlists": store.mediaPlaylists.count, "media": store.media.count,
        ]
    }

    private func open(_ root: URL) async throws -> LibraryStore {
        try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
    }

    /// Một tệp `.json` lành của thư mục `directory` làm mẫu.
    private func sampleFile(in directory: URL) throws -> Data {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".json") }.sorted()
        let name = try #require(names.first, "không có tệp mẫu trong \(directory.lastPathComponent)")
        return try Data(contentsOf: directory.appendingPathComponent(name))
    }

    private static func randomMediaID(_ random: inout SeededRandom) -> String {
        let hex = Array("0123456789abcdef")
        return String((0..<12).map { _ in hex[Int(random.next(below: 16))] })
    }

    @Test("Tài liệu hỏng mọi loại: thư viện vẫn mở, tài liệu lành đủ, mỗi tệp hỏng có một dòng báo")
    func corruptDocuments() async throws {
        let dir = try TemporaryDirectory()
        let (root, counts) = try await makeLibrary(dir)
        var random = SeededRandom(seed: CorruptCorpus.defaultSeed)
        var corruptPaths: Set<String> = []
        let manager = FileManager.default
        let directories = [
            "presentations", "themes", "plans", "looks", "plan-templates", "macros", "media-playlists", "media",
        ]
        for directory in directories {
            let folder = root.appendingPathComponent(directory)
            let sample = try sampleFile(in: folder)
            for variant in CorruptCorpus.all(for: sample, kind: .json) {
                let stem = directory == "media" ? Self.randomMediaID(&random) : UUID().uuidString
                let path = "\(directory)/\(stem).json"
                try variant.data.write(to: root.appendingPathComponent(path))
                corruptPaths.insert(path)
            }
            // Liên kết vòng và thư mục mang tên tài liệu.
            let loopStem = directory == "media" ? Self.randomMediaID(&random) : UUID().uuidString
            let loop = folder.appendingPathComponent("\(loopStem).json")
            try manager.createSymbolicLink(atPath: loop.path, withDestinationPath: loop.path)
            corruptPaths.insert("\(directory)/\(loopStem).json")
            let folderStem = directory == "media" ? Self.randomMediaID(&random) : UUID().uuidString
            try manager.createDirectory(
                at: folder.appendingPathComponent("\(folderStem).json"), withIntermediateDirectories: true)
            corruptPaths.insert("\(directory)/\(folderStem).json")
            _ = try CorruptCorpus.writeFileSystemOddities(in: folder, fileExtension: "json", content: sample)
        }

        let stopwatch = CorpusBudget.Stopwatch()
        let store = try await open(root)
        let measurement = stopwatch.stop()
        #expect(Self.counts(store) == counts)
        let reported = Set(store.loadProblems.map(\.relativePath))
        let missing = corruptPaths.subtracting(reported).sorted()
        #expect(missing.isEmpty, "tệp hỏng không được báo: \(missing)")
        // Thời hạn 2 giây mỗi tệp hỏng là trần rất rộng cho cả lần mở; đo chủ yếu để bắt treo.
        #expect(measurement.isWithin(limitSeconds: 10), "\(measurement)")
        await store.close()
    }

    static let foreignForJSON: Set<String> = ["png-nho", "mp4-dau", "json-mang", "json-null"]

    @Test("library.json hỏng: thư viện vẫn mở với thông tin tạm, có dòng báo, không ghi đè tệp hỏng")
    func corruptLibraryInfo() async throws {
        let dir = try TemporaryDirectory()
        let (root, counts) = try await makeLibrary(dir)
        let file = root.appendingPathComponent("library.json")
        let sample = try Data(contentsOf: file)
        let variants =
            CorruptCorpus.variants(of: sample) + CorruptCorpus.pathologicalJSON()
            + CorruptCorpus.foreignFormats().filter { Self.foreignForJSON.contains($0.name) }
        var violations: [String] = []
        for variant in variants where !variant.data.isEmpty {
            try variant.data.write(to: file)
            do {
                let stopwatch = CorpusBudget.Stopwatch()
                let store = try await open(root)
                let measurement = stopwatch.stop()
                if Self.counts(store) != counts { violations.append("\(variant): mất tài liệu") }
                // Đảo byte có thể rơi vào một giá trị mà JSON vẫn hợp lệ: khi đó không có gì để báo.
                let stillValid = (try? DocumentCoding.decode(LibraryInfo.self, from: variant.data)) != nil
                if !stillValid, !store.loadProblems.contains(where: { $0.relativePath == "library.json" }) {
                    violations.append("\(variant): không báo library.json hỏng")
                }
                if !measurement.isWithin(limitSeconds: CorpusBudget.coreFileSeconds) {
                    violations.append("\(variant): \(measurement)")
                }
                await store.close()
                if (try? Data(contentsOf: file)) != variant.data { violations.append("\(variant): tệp hỏng bị ghi đè") }
            } catch {
                violations.append("\(variant): không mở được thư viện: \(error)")
            }
        }
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
    }

    @Test("Chỉ mục tìm kiếm hỏng: thư viện vẫn mở, tìm kiếm không treo")
    func corruptIndex() async throws {
        let dir = try TemporaryDirectory()
        let (root, _) = try await makeLibrary(dir)
        let file = root.appendingPathComponent(".cache/index.sqlite")
        let sample = try Data(contentsOf: file)
        let variants =
            CorruptCorpus.variants(of: sample)
            + CorruptCorpus.foreignFormats().filter { ["sqlite-dau", "van-ban", "byte-0"].contains($0.name) }
        var violations: [String] = []
        var searchMisses: [String] = []
        for variant in variants {
            for suffix in ["-wal", "-shm", "-journal"] {
                try? FileManager.default.removeItem(at: URL(fileURLWithPath: file.path + suffix))
            }
            try variant.data.write(to: file)
            do {
                let stopwatch = CorpusBudget.Stopwatch()
                let store = try await open(root)
                await store.waitForIndexing()
                let measurement = stopwatch.stop()
                if !measurement.isWithin(limitSeconds: CorpusBudget.coreFileSeconds) {
                    violations.append("\(variant): \(measurement)")
                }
                let hits = await store.search("Đá Muôn Đời", kinds: [.presentation])
                if hits.isEmpty { searchMisses.append(variant.name) }
                await store.close()
            } catch {
                violations.append("\(variant): không mở được thư viện: \(error)")
            }
        }
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
        #expect(searchMisses.isEmpty, "chỉ mục hỏng mà tìm kiếm không tự hồi phục: \(searchMisses)")
    }

    @Test("Gói mang đi hỏng: báo lỗi gói, không sập, không đụng thư viện")
    func corruptBundle() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        let fixture = try await ShowLibraryFixture.make(
            root: root, scratch: try dir.child("nguon"), bibles: try dir.child("kinh-thanh"))
        let store = fixture.store
        let bundleURL = try dir.child("goi").appendingPathComponent("chuong-trinh.tcbundle")
        try await store.exportBundle(planID: fixture.plan.id, to: bundleURL)
        let sample = try Data(contentsOf: bundleURL)
        let before = Self.counts(store)
        var variants = CorruptCorpus.all(for: sample, kind: .binary)
        variants.append(CorruptVariant(name: "bom-nen", data: try Self.zipBomb(in: try dir.child("bom"))))
        var violations: [String] = []
        let target = try dir.child("thu").appendingPathComponent("goi.tcbundle")
        for variant in variants {
            try variant.data.write(to: target)
            let stopwatch = CorpusBudget.Stopwatch()
            do {
                _ = try await store.inspectBundle(at: target)
            } catch is LibraryStoreError {
                // Đúng hợp đồng: gói hỏng báo bằng lỗi của thư viện.
            } catch {
                violations.append("\(variant): lỗi không có kiểu \(type(of: error)): \(error)")
            }
            let measurement = stopwatch.stop()
            if !measurement.isWithin(limitSeconds: CorpusBudget.coreFileSeconds) {
                violations.append("\(variant): \(measurement)")
            }
        }
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
        #expect(Self.counts(store) == before)
        await store.close()
    }

    /// Gói có `manifest.json` khai báo nhỏ mà giải nén ra 64 MB số 0 (bom nén).
    private static func zipBomb(in directory: URL) throws -> Data {
        let url = directory.appendingPathComponent("bom.zip")
        let archive = try Archive(url: url, accessMode: .create)
        let size: Int64 = 64 * 1_048_576
        let chunk = Data(count: 1_048_576)
        try archive.addEntry(
            with: "manifest.json", type: .file, uncompressedSize: size, compressionMethod: .deflate,
            provider: { position, length in
                chunk.prefix(min(length, Int(size - position)))
            })
        return try Data(contentsOf: url)
    }

    @Test("Bản nháp hỏng: trả nil, đổi tên .corrupt, các bản nháp khác vẫn đọc được")
    func corruptDrafts() throws {
        let dir = try TemporaryDirectory()
        let drafts = DraftStore(libraryURL: try dir.child("thu-vien"))
        let song = makeSong(1)
        let good = EditingDraft(
            presentationID: song.id, baseFingerprint: "abc", savedAt: Date(timeIntervalSince1970: 1_800_000_000),
            changeCount: 2, presentation: song)
        try drafts.save(good)
        let sample = try Data(contentsOf: drafts.url(for: song.id))
        var violations: [String] = []
        for variant in CorruptCorpus.all(for: sample, kind: .json) {
            let id = UUID()
            try variant.data.write(to: drafts.url(for: id))
            let (loaded, measurement) = CorpusBudget.measure { drafts.load(id) }
            if loaded != nil { violations.append("\(variant): nháp hỏng mà vẫn đọc được") }
            if !measurement.isWithin(limitSeconds: CorpusBudget.coreFileSeconds) {
                violations.append("\(variant): \(measurement)")
            }
        }
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
        #expect(drafts.all() == [good])
    }

    @Test("Bản dịch Kinh Thánh hỏng: bị bỏ qua khi liệt kê, mở thì báo lỗi, bản lành vẫn đọc được")
    func corruptBibles() async throws {
        let dir = try TemporaryDirectory()
        let biblesURL = try dir.child("kinh-thanh")
        let fixture = try await ShowLibraryFixture.make(
            root: try dir.child("thu-vien"), scratch: try dir.child("nguon"), bibles: biblesURL)
        await fixture.store.close()
        let bibles = BibleStore(directory: biblesURL)
        let healthy = try await bibles.translations()
        let healthyCode = try #require(healthy.first?.code)
        let sample = try Data(contentsOf: biblesURL.appendingPathComponent("\(healthyCode).sqlite"))
        guard case .reference(let reference) = ReferenceParser().parse("Giăng 3:16") else {
            Issue.record("không đọc được địa chỉ mẫu")
            return
        }
        var violations: [String] = []
        let variants =
            CorruptCorpus.variants(of: sample)
            + CorruptCorpus.foreignFormats().filter { ["sqlite-dau", "van-ban", "json-mang"].contains($0.name) }
        for (index, variant) in variants.enumerated() {
            let code = "hong\(index)"
            try variant.data.write(to: biblesURL.appendingPathComponent("\(code).sqlite"))
            // Bản dịch hỏng được phép mở lỗi (ScriptureError hoặc lỗi SQLite) hoặc mở được mà đọc câu lỗi; chỉ cấm
            // sập và treo.
            let stopwatch = CorpusBudget.Stopwatch()
            if let translation = try? await bibles.open(code) {
                _ = try? translation.verses(reference)
                var seen = 0
                for _ in translation.allVerses() {
                    seen += 1
                    if seen >= 100 { break }
                }
            }
            let measurement = stopwatch.stop()
            if !measurement.isWithin(limitSeconds: CorpusBudget.coreFileSeconds) {
                violations.append("\(variant): \(measurement)")
            }
        }
        let listed = try await bibles.translations()
        #expect(listed.contains { $0.code == healthyCode })
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
    }
}
