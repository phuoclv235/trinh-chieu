import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import LibraryStore

/// Bố cục sân khấu đã lưu trong thư viện (`stage-presets.json`, TZ.10 PR 3): đọc, ghi nguyên tử, tệp hỏng, theo dõi
/// thay đổi, xung đột đồng bộ.
@Suite("LibraryStore: Bố cục sân khấu đã lưu")
@MainActor
struct StagePresetStoreTests {
    nonisolated static let fileName = "stage-presets.json"

    static func makeBook() -> StagePresetBook {
        StagePresetBook(presets: [
            StagePreset(
                name: "Phỏng vấn", layout: .sideBySide, order: ["Mục sư An", "Bình"], spotlit: ["Mục sư An", "Bình"]),
            StagePreset(
                name: "Cầu nguyện", layout: .spotlightStrip, stripEdge: .right, order: ["Chi", "Khách"],
                hidden: ["Khách"], spotlit: ["Chi"], hidesNoVideo: true, followsSpeaker: true),
        ])
    }

    /// Tệp hỏng, cụt, 0 byte, sai kiểu, định dạng mới hơn.
    nonisolated static let corruptContents: [String] = [
        "{ không phải JSON", "", #"{"schemaVersion":1,"presets":[{"id":"#, "[]", #"{"schemaVersion":"1"}"#,
        #"{"schemaVersion":99,"presets":[]}"#, "\u{0}\u{1}\u{2}",
    ]

    static func open(_ dir: borrowing TemporaryDirectory, watcher: any FileWatching = NoFileWatching()) async throws
        -> LibraryStore
    {
        try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
    }

    @Test("Thư viện chưa có tệp: danh sách trống, không tạo tệp; lưu, đóng, mở lại: giống hệt")
    func roundTrip() async throws {
        let dir = try TemporaryDirectory()
        let url = dir.url.appendingPathComponent(Self.fileName)
        let store = try await Self.open(dir)
        #expect(store.stagePresets == StagePresetBook())
        #expect(!fileExists(url))
        let book = Self.makeBook()
        store.save(book)
        #expect(store.stagePresets == book)
        await store.close()
        #expect(fileExists(url))

        let reopened = try await Self.open(dir)
        #expect(reopened.stagePresets == book)
        #expect(reopened.loadProblems.isEmpty)
        await reopened.close()
    }

    @Test("Lưu từng bố cục, tên trùng thêm số, xoá; đủ 50 bố cục thì không thêm")
    func saveAndRemove() async throws {
        let dir = try TemporaryDirectory()
        let store = try await Self.open(dir)
        let first = StagePreset(name: "Lưới")
        #expect(store.saveStagePreset(first))
        #expect(store.saveStagePreset(StagePreset(name: "Lưới")))
        #expect(store.stagePresets.presets.map(\.name) == ["Lưới", "Lưới 2"])
        store.removeStagePreset(first.id)
        #expect(store.stagePresets.presets.map(\.name) == ["Lưới 2"])
        for index in 1..<StagePresetBook.maxPresets {
            #expect(store.saveStagePreset(StagePreset(name: "Bố cục \(index)")))
        }
        #expect(!store.saveStagePreset(StagePreset(name: "Thừa")))
        #expect(store.stagePresets.presets.count == StagePresetBook.maxPresets)
        await store.close()
        let reopened = try await Self.open(dir)
        #expect(reopened.stagePresets.presets.count == StagePresetBook.maxPresets)
        await reopened.close()
    }

    @Test(
        "Tệp hỏng, cụt, 0 byte, sai kiểu, định dạng mới hơn: danh sách trống, có vấn đề, bản đĩa giữ ở .bak",
        arguments: corruptContents)
    func corrupt(content: String) async throws {
        let dir = try TemporaryDirectory()
        let url = dir.url.appendingPathComponent(Self.fileName)
        let original = Data(content.utf8)
        try original.write(to: url)
        let store = try await Self.open(dir)
        #expect(store.stagePresets == StagePresetBook())
        let problem = try #require(store.loadProblems.first { $0.relativePath == Self.fileName })
        #expect(problem.kind == (content.contains("99") ? .newerSchema : .unreadable))
        #expect(problem.message.contains("\(Self.fileName).bak"))
        #expect(try Data(contentsOf: url.appendingPathExtension("bak")) == original)
        // Không bị ghi đè im lặng: tệp gốc còn nguyên tới khi bạn lưu.
        #expect(try Data(contentsOf: url) == original)
        let book = Self.makeBook()
        store.save(book)
        await store.close()
        let reopened = try await Self.open(dir)
        #expect(reopened.stagePresets == book)
        await reopened.close()
    }

    @Test("Mọi biến thể của bộ tệp hỏng chuẩn (TR.6): thư viện mở được, không sập; hỏng thì có vấn đề và bản .bak")
    func corruptCorpus() async throws {
        let sample = try DocumentCoding.encode(Self.makeBook())
        for variant in CorruptCorpus.variants(of: sample) {
            let dir = try TemporaryDirectory()
            let url = dir.url.appendingPathComponent(Self.fileName)
            try variant.data.write(to: url)
            let store = try await Self.open(dir)
            let problems = store.loadProblems.filter { $0.relativePath == Self.fileName }
            if problems.isEmpty {
                #expect(store.stagePresets.presets.count <= Self.makeBook().presets.count, "\(variant.name)")
            } else {
                #expect(store.stagePresets == StagePresetBook(), "\(variant.name)")
                #expect(fileExists(url.appendingPathExtension("bak")), "\(variant.name)")
            }
            await store.close()
        }
    }

    @Test("Bố cục hỏng, mã trùng, bố cục lạ: bỏ hoặc sửa từng bố cục, phần còn lại đọc được, không phải vấn đề")
    func lenient() async throws {
        let dir = try TemporaryDirectory()
        let kept = #"{"id":"00000000-0000-4000-8000-000000000001","name":"Giữ","layout":"grid"}"#
        let duplicate = #"{"id":"00000000-0000-4000-8000-000000000001","name":"Trùng mã"}"#
        let future = #"{"id":"\#(UUID().uuidString)","name":"Bản mới","layout":"hologram","order":"An"}"#
        let broken = #"{"name":"Thiếu mã"}"#
        try Data(#"{"schemaVersion":1,"presets":[\#(kept),\#(duplicate),\#(future),\#(broken),42]}"#.utf8)
            .write(to: dir.url.appendingPathComponent(Self.fileName))
        let store = try await Self.open(dir)
        #expect(store.stagePresets.presets.map(\.name) == ["Giữ", "Bản mới"])
        #expect(store.stagePresets.presets.last?.layout == .grid)
        #expect(store.stagePresets.presets.last?.order == [])
        #expect(store.loadProblems.isEmpty)
        await store.close()
    }

    @Test("Tệp đổi ngoài Hệ thống: nạp lại; tệp hỏng: giữ danh sách đang dùng; tệp bị xoá: danh sách trống")
    func watchesExternalChanges() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await Self.open(dir, watcher: watcher)
        let url = dir.url.appendingPathComponent(Self.fileName)
        let book = Self.makeBook()
        store.save(book)
        await store.flush()

        // Sự kiện của chính lần ghi: bỏ qua.
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 1)
        #expect(store.stagePresets == book)

        var external = book
        external.save(StagePreset(name: "Từ máy khác"))
        try writeDocument(external, to: dir.url, path: Self.fileName)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 2)
        #expect(store.stagePresets == external)

        try Data("hỏng".utf8).write(to: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 3)
        #expect(store.stagePresets == external)
        #expect(store.loadProblems.map(\.kind) == [.unreadable])

        try FileManager.default.removeItem(at: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 4)
        #expect(store.stagePresets == StagePresetBook())
        await store.close()
    }

    @Test("Tệp đổi ngoài Hệ thống khi còn thay đổi chưa ghi: giữ bản bộ nhớ, ghi tệp .conflict-")
    func conflict() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await Self.open(dir, watcher: watcher)
        let url = dir.url.appendingPathComponent(Self.fileName)
        let mine = Self.makeBook()
        store.save(mine)
        let theirs = StagePresetBook(presets: [StagePreset(name: "Của máy khác")])
        try writeDocument(theirs, to: dir.url, path: Self.fileName)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 1)
        #expect(store.stagePresets == mine)
        let problem = try #require(store.loadProblems.first)
        #expect(problem.kind == .syncConflict)
        #expect(problem.relativePath.hasPrefix("stage-presets.conflict-"))
        #expect(fileExists(dir.url.appendingPathComponent(problem.relativePath)))
        await store.flush()
        #expect(try DocumentCoding.decode(StagePresetBook.self, from: Data(contentsOf: url)) == mine)
        await store.close()
    }
}
