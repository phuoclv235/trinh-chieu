import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import LibraryStore

/// Bảng bấm nhanh trong thư viện (`quick-board.json`, TD.7 PR 1): đọc, ghi nguyên tử, tệp hỏng, theo dõi thay đổi.
@Suite("LibraryStore: Bảng bấm nhanh")
@MainActor
struct QuickBoardStoreTests {
    nonisolated static let fileName = "quick-board.json"

    static func makeBoard() -> QuickBoard {
        let items: [QuickItem] = [
            QuickItem(title: "Logo", target: .media("0123456789ab", layer: .overlay)),
            QuickItem(target: .slide(document: UUID(), slideID: UUID())),
            QuickItem(target: .document(UUID())),
            QuickItem(title: "Đếm ngược 5 phút", target: .macro(UUID())),
        ]
        return QuickBoard(pinned: items)
    }

    /// Tệp hỏng, cụt, 0 byte, sai kiểu, định dạng mới hơn.
    nonisolated static let corruptContents: [String] = [
        "{ không phải JSON", "", #"{"schemaVersion":1,"pinned":[{"id":"#, "[]", #"{"schemaVersion":"1"}"#,
        #"{"schemaVersion":99,"pinned":[]}"#, "\u{0}\u{1}\u{2}",
    ]

    static func open(_ dir: borrowing TemporaryDirectory, watcher: any FileWatching = NoFileWatching()) async throws
        -> LibraryStore
    {
        try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
    }

    @Test("Thư viện chưa có bảng: bảng rỗng, không tạo tệp; lưu, đóng, mở lại: giống hệt")
    func roundTrip() async throws {
        let dir = try TemporaryDirectory()
        let url = dir.url.appendingPathComponent(Self.fileName)
        let store = try await Self.open(dir)
        #expect(store.quickBoard == QuickBoard())
        #expect(!fileExists(url))
        let board = Self.makeBoard()
        store.save(board)
        #expect(store.quickBoard == board)
        await store.close()
        #expect(fileExists(url))

        let reopened = try await Self.open(dir)
        #expect(reopened.quickBoard == board)
        #expect(reopened.loadProblems.isEmpty)
        await reopened.close()
    }

    @Test(
        "Tệp hỏng, cụt, 0 byte, sai kiểu, định dạng mới hơn: bảng rỗng, có vấn đề, bản đĩa giữ ở .bak",
        arguments: corruptContents)
    func corrupt(content: String) async throws {
        let dir = try TemporaryDirectory()
        let url = dir.url.appendingPathComponent(Self.fileName)
        let original = Data(content.utf8)
        try original.write(to: url)
        let store = try await Self.open(dir)
        #expect(store.quickBoard == QuickBoard())
        let problem = try #require(store.loadProblems.first { $0.relativePath == Self.fileName })
        #expect(problem.kind == (content.contains("99") ? .newerSchema : .unreadable))
        #expect(problem.message.contains("\(Self.fileName).bak"))
        #expect(try Data(contentsOf: url.appendingPathExtension("bak")) == original)
        // Không bị ghi đè im lặng: tệp gốc còn nguyên tới khi bạn lưu bảng.
        #expect(try Data(contentsOf: url) == original)
        let board = Self.makeBoard()
        store.save(board)
        await store.close()
        let reopened = try await Self.open(dir)
        #expect(reopened.quickBoard == board)
        await reopened.close()
    }

    @Test("Mọi biến thể của bộ tệp hỏng chuẩn (TR.6): thư viện mở được, không sập; hỏng thì có vấn đề và bản .bak")
    func corruptCorpus() async throws {
        let sample = try DocumentCoding.encode(Self.makeBoard())
        for variant in CorruptCorpus.variants(of: sample) {
            let dir = try TemporaryDirectory()
            let url = dir.url.appendingPathComponent(Self.fileName)
            try variant.data.write(to: url)
            let store = try await Self.open(dir)
            let problems = store.loadProblems.filter { $0.relativePath == Self.fileName }
            if problems.isEmpty {
                #expect(store.quickBoard.pinned.count <= Self.makeBoard().pinned.count, "\(variant.name)")
            } else {
                #expect(store.quickBoard == QuickBoard(), "\(variant.name)")
                #expect(fileExists(url.appendingPathExtension("bak")), "\(variant.name)")
            }
            await store.close()
        }
    }

    @Test("Ô lạ, ô trùng mã, quá 27 ô: bỏ từng ô, phần còn lại đọc được, không phải vấn đề")
    func lenient() async throws {
        let dir = try TemporaryDirectory()
        let items = (0..<30).map { _ in
            #"{"id":"\#(UUID().uuidString)","target":{"type":"document","document":"\#(UUID().uuidString)"}}"#
        }
        let duplicate = #"{"id":"00000000-0000-4000-8000-000000000001","target":{"type":"macro","macro":"\#(UUID())"}}"#
        let unknown = #"{"id":"\#(UUID().uuidString)","target":{"type":"dance"}}"#
        let pinned = ([duplicate, duplicate, unknown] + items).joined(separator: ",")
        try Data(#"{"schemaVersion":1,"pinned":[\#(pinned)]}"#.utf8)
            .write(to: dir.url.appendingPathComponent(Self.fileName))
        let store = try await Self.open(dir)
        #expect(store.quickBoard.pinned.count == QuickBoard.maxPinned)
        #expect(store.quickBoard.pinned.first?.id.uuidString == "00000000-0000-4000-8000-000000000001")
        #expect(store.loadProblems.isEmpty)
        await store.close()
    }

    @Test("Tệp đổi ngoài Hệ thống: nạp lại; tệp hỏng: giữ bảng đang dùng; tệp bị xoá: bảng rỗng")
    func watchesExternalChanges() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await Self.open(dir, watcher: watcher)
        let url = dir.url.appendingPathComponent(Self.fileName)
        let board = Self.makeBoard()
        store.save(board)
        await store.flush()

        // Sự kiện của chính lần ghi: bỏ qua.
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 1)
        #expect(store.quickBoard == board)

        var external = board
        external.setPinned(Array(board.pinned.reversed()))
        try writeDocument(external, to: dir.url, path: Self.fileName)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 2)
        #expect(store.quickBoard == external)

        try Data("hỏng".utf8).write(to: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 3)
        #expect(store.quickBoard == external)
        #expect(store.loadProblems.map(\.kind) == [.unreadable])

        try FileManager.default.removeItem(at: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 4)
        #expect(store.quickBoard == QuickBoard())
        await store.close()
    }

    @Test("Tệp đổi ngoài Hệ thống khi còn thay đổi chưa ghi: giữ bản bộ nhớ, ghi tệp .conflict-")
    func conflict() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await Self.open(dir, watcher: watcher)
        let url = dir.url.appendingPathComponent(Self.fileName)
        let mine = Self.makeBoard()
        store.save(mine)
        try writeDocument(QuickBoard(pinned: [QuickItem(target: .document(UUID()))]), to: dir.url, path: Self.fileName)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 1)
        #expect(store.quickBoard == mine)
        let problem = try #require(store.loadProblems.first)
        #expect(problem.kind == .syncConflict)
        #expect(problem.relativePath.hasPrefix("quick-board.conflict-"))
        #expect(fileExists(dir.url.appendingPathComponent(problem.relativePath)))
        await store.flush()
        #expect(try DocumentCoding.decode(QuickBoard.self, from: Data(contentsOf: url)) == mine)
        await store.close()
    }

    @Test("Dò lỗi T25: thay đổi bạn làm trong lúc Hệ thống đang đọc bản đĩa không bị bản đĩa đè")
    func editDuringReloadKept() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await Self.open(dir, watcher: watcher)
        let url = dir.url.appendingPathComponent(Self.fileName)
        store.save(Self.makeBoard())
        await store.flush()
        let external = QuickBoard(pinned: [QuickItem(target: .document(UUID()))])
        try writeDocument(external, to: dir.url, path: Self.fileName)
        watcher.send(changedFile: url)
        for _ in 0..<3 { await Task.yield() }
        let mine = QuickBoard(pinned: [QuickItem(target: .document(UUID())), QuickItem(target: .document(UUID()))])
        store.save(mine)
        await store.waitForFileEvents(count: 1)
        #expect(store.quickBoard == mine)
        await store.flush()
        #expect(try DocumentCoding.decode(QuickBoard.self, from: Data(contentsOf: url)) == mine)
        await store.close()
    }
}
