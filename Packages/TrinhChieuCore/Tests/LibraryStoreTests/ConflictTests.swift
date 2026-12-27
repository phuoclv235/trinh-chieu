import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import LibraryStore

/// TS.2: liệt kê và xử lý tệp xung đột.
@Suite("LibraryStore: xử lý xung đột")
@MainActor
struct ConflictTests {
    static let stamp = "20261201T080000Z"

    func conflictName(_ id: UUID, suffix: String = "") -> String {
        "\(id.uuidString).conflict-\(Self.stamp)\(suffix).json"
    }

    @Test("Liệt kê đúng tên có hậu tố, bỏ tên gần giống, đủ mọi loại tài liệu, cũ trước")
    func listsConflicts() async throws {
        let dir = try TemporaryDirectory()
        let song = makeSong(1, title: "Bài có xung đột")
        try writeDocument(song, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        try writeDocument(song, to: dir.url, path: "presentations/\(conflictName(song.id))")
        try writeDocument(song, to: dir.url, path: "presentations/\(conflictName(song.id, suffix: "-1"))")
        try writeDocument(song, to: dir.url, path: "presentations/\(song.id.uuidString).conflict-x.json")
        try writeDocument(song, to: dir.url, path: "presentations/\(conflictName(song.id, suffix: "-a"))")
        let plan = ServicePlan(title: "Chúa Nhật", date: "2026-12-20")
        let older = "\(plan.id.uuidString).conflict-20261130T080000Z.json"
        try writeDocument(plan, to: dir.url, path: "plans/\(older)")
        let macro = Macro(name: "Nhạc dạo")
        try writeDocument(macro, to: dir.url, path: "macros/\(conflictName(macro.id))")
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))

        let files = await store.conflictFiles()
        #expect(
            files.map(\.id) == [
                "plans/\(older)", "macros/\(conflictName(macro.id))", "presentations/\(conflictName(song.id))",
                "presentations/\(conflictName(song.id, suffix: "-1"))",
            ])
        #expect(files.allSatisfy { $0.readable })
        #expect(files[0].title == "(đã xoá)")
        #expect(files[2].title == "Bài có xung đột")
        let pair = await store.loadPresentationConflict(files[2])
        #expect(pair.mine?.id == song.id && pair.theirs?.id == song.id)
        await store.close()
    }

    @Test("Tệp xung đột tới khi thư viện đang mở thì số phiên bản xung đột tăng, tệp khác thì không")
    func conflictArrivalBumpsRevision() async throws {
        let dir = try TemporaryDirectory()
        let song = makeSong(1, title: "Bài")
        try writeDocument(song, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        let watcher = ManualFileWatcher()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
        let start = store.conflictRevision

        watcher.send(changedFile: dir.url.appendingPathComponent("presentations/\(song.id.uuidString).json"))
        await store.waitForFileEvents(count: 1)
        #expect(store.conflictRevision == start)

        let name = conflictName(song.id)
        try writeDocument(song, to: dir.url, path: "presentations/\(name)")
        watcher.send(changedFile: dir.url.appendingPathComponent("presentations/\(name)"))
        await store.waitForFileEvents(count: 2)
        #expect(store.conflictRevision == start + 1)
        #expect(await store.conflictFiles().map(\.id) == ["presentations/\(name)"])

        watcher.send(changedFile: dir.url.appendingPathComponent("quick-board.conflict-\(Self.stamp).json"))
        await store.waitForFileEvents(count: 3)
        #expect(store.conflictRevision == start + 2)
        await store.close()
    }

    @Test("Áp dụng bản gộp: tệp xung đột và bản cũ vào thùng rác, bớt cảnh báo, chỉ mục thấy lời mới")
    func resolvesMerged() async throws {
        let dir = try TemporaryDirectory()
        var song = makeSong(1, title: "Bài gộp")
        try writeDocument(song, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        var theirs = song
        theirs.groups[0].slides[0].setPrimaryText("Lời mới từ máy khác")
        let name = conflictName(song.id)
        try writeDocument(theirs, to: dir.url, path: "presentations/\(name)")
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        #expect(store.loadProblems.filter { $0.kind == .syncConflict }.count == 1)
        let file = try #require(await store.conflictFiles().first)
        let pair = await store.loadPresentationConflict(file)
        song = try #require(pair.mine)
        let comparison = PresentationDiff.compare(mine: song, theirs: try #require(pair.theirs))
        let merged = PresentationDiff.merge(
            mine: song, theirs: theirs, choices: .all(.theirs, for: comparison), now: Date())

        await #expect(throws: LibraryStoreError.documentOnAir(song.id)) {
            try await store.resolveConflict(file, outcome: .merged(merged), onAir: true)
        }
        try await store.resolveConflict(file, outcome: .merged(merged))
        #expect(store.loadProblems.filter { $0.kind == .syncConflict }.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: dir.url.appendingPathComponent("presentations/\(name)").path))
        let trash = try FileManager.default.contentsOfDirectory(atPath: dir.url.appendingPathComponent(".trash").path)
        #expect(trash.filter { $0.hasPrefix(song.id.uuidString) }.count == 2)
        #expect(store.presentations[song.id]?.groups[0].slides[0].primaryText == "Lời mới từ máy khác")
        await store.waitForIndexing()
        let hits = await store.search("loi moi tu may khac", kinds: [.presentation])
        #expect(hits.first?.title == "Bài gộp")
        #expect(await store.conflictFiles().isEmpty)
        await store.close()
    }

    @Test("Lấy cả bản của máy khác cho tài liệu đã xoá: khôi phục với mã cũ; giữ bản của bạn chỉ dọn tệp")
    func keepTheirsAndMine() async throws {
        let dir = try TemporaryDirectory()
        let plan = ServicePlan(title: "Chương trình máy kia", date: "2026-12-20")
        try writeDocument(plan, to: dir.url, path: "plans/\(conflictName(plan.id))")
        let song = makeSong(2, title: "Giữ bản này")
        try writeDocument(song, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        var other = song
        other.title = "Bản kia"
        try writeDocument(other, to: dir.url, path: "presentations/\(conflictName(song.id))")
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let files = await store.conflictFiles()
        let planFile = try #require(files.first { $0.kind == .plan })
        let songFile = try #require(files.first { $0.kind == .presentation })
        try await store.resolveConflict(planFile, outcome: .keepTheirs)
        #expect(store.plans[plan.id]?.title == "Chương trình máy kia")
        try await store.resolveConflict(songFile, outcome: .keepMine)
        #expect(store.presentations[song.id]?.title == "Giữ bản này")
        #expect(await store.conflictFiles().isEmpty)
        await store.close()
    }

    @Test("Tệp xung đột hỏng, rỗng, lược đồ tương lai: không sập, không đọc được, vẫn bỏ được")
    func corruptConflicts() async throws {
        let dir = try TemporaryDirectory()
        let song = makeSong(3, title: "Bài")
        try writeDocument(song, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        let sample = try DocumentCoding.encode(song)
        let folder = dir.url.appendingPathComponent("presentations")
        var count = 0
        for (index, variant) in CorruptCorpus.variants(of: sample).enumerated() {
            let name = conflictName(song.id, suffix: "-\(index + 1)")
            try variant.data.write(to: folder.appendingPathComponent(name))
            count += 1
        }
        var future = String(decoding: sample, as: UTF8.self)
        future = future.replacingOccurrences(
            of: "\"schemaVersion\" : \(DocumentMigration.currentSchemaVersion)", with: "\"schemaVersion\" : 999")
        try Data(future.utf8).write(to: folder.appendingPathComponent(conflictName(song.id, suffix: "-99")))
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let files = await store.conflictFiles()
        #expect(files.count == count + 1)
        let futureFile = try #require(files.first { $0.id.hasSuffix("-99.json") })
        #expect(!futureFile.readable)
        #expect(futureFile.problem == "Tệp tạo bởi bản mới hơn")
        let empty = try #require(files.first { $0.id.hasSuffix("-1.json") })
        #expect(!empty.readable)
        await #expect(throws: LibraryStoreError.self) {
            try await store.resolveConflict(empty, outcome: .keepTheirs)
        }
        for file in files {
            try await store.resolveConflict(file, outcome: .keepMine)
        }
        #expect(await store.conflictFiles().isEmpty)
        #expect(store.presentations[song.id]?.title == "Bài")
        await store.close()
    }

    @Test("Tệp biến mất trước khi áp dụng: không lỗi")
    func vanishedFile() async throws {
        let dir = try TemporaryDirectory()
        let song = makeSong(4, title: "Bài")
        try writeDocument(song, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        let path = "presentations/\(conflictName(song.id))"
        try writeDocument(song, to: dir.url, path: path)
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let file = try #require(await store.conflictFiles().first)
        try FileManager.default.removeItem(at: dir.url.appendingPathComponent(path))
        try await store.resolveConflict(file, outcome: .keepTheirs)
        #expect(store.loadProblems.filter { $0.kind == .syncConflict }.isEmpty)
        await store.close()
    }
}

/// Dò lỗi 25/12, T26: tệp xung đột của Bảng bấm nhanh và bố cục Sân khấu được liệt kê và xử lý được trong app.
@Suite("LibraryStore: xung đột của Bảng bấm nhanh và bố cục Sân khấu")
@MainActor
struct SharedConflictTests {
    static let stamp = "20261201T080000Z"

    @Test("Liệt kê tệp xung đột ở gốc thư viện, bỏ tên gần giống, báo tệp hỏng")
    func listsSharedConflicts() async throws {
        let dir = try TemporaryDirectory()
        let theirs = QuickBoard(pinned: [QuickItem(id: fixedID(10), target: .macro(fixedID(4)))])
        try writeDocument(theirs, to: dir.url, path: "quick-board.conflict-\(Self.stamp).json")
        try writeDocument(theirs, to: dir.url, path: "quick-board.conflict-x.json")
        try Data("{".utf8).write(to: dir.url.appendingPathComponent("stage-presets.conflict-\(Self.stamp)-1.json"))
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))

        let files = await store.conflictFiles()
        #expect(
            files.map(\.id) == [
                "quick-board.conflict-\(Self.stamp).json", "stage-presets.conflict-\(Self.stamp)-1.json",
            ])
        #expect(files[0].shared == .quickBoard && files[0].readable && !files[0].isPresentation)
        #expect(files[1].shared == .stagePresets && !files[1].readable && files[1].problem != nil)
        let pair = await store.loadConflict(files[0])
        #expect(pair.theirs != nil && pair.mine != nil)
        await store.close()
    }

    @Test("Lấy bản kia: bảng đổi theo, bản đang dùng và tệp xung đột vào thùng rác, bớt cảnh báo")
    func takesTheirQuickBoard() async throws {
        let dir = try TemporaryDirectory()
        let mine = QuickBoard(pinned: [QuickItem(id: fixedID(11), target: .macro(fixedID(5)))])
        let theirs = QuickBoard(pinned: [QuickItem(id: fixedID(10), target: .macro(fixedID(4)))])
        try writeDocument(mine, to: dir.url, path: "quick-board.json")
        let name = "quick-board.conflict-\(Self.stamp).json"
        try writeDocument(theirs, to: dir.url, path: name)
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let file = try #require(await store.conflictFiles().first)

        try await store.resolveConflict(file, outcome: .keepTheirs)
        #expect(store.quickBoard.pinned.map(\.id) == [fixedID(10)])
        #expect(!FileManager.default.fileExists(atPath: dir.url.appendingPathComponent(name).path))
        let trash =
            (try? FileManager.default.contentsOfDirectory(atPath: dir.url.appendingPathComponent(".trash").path))
            ?? []
        #expect(trash.filter { $0.hasPrefix("quick-board.conflict.") }.count == 1, "\(trash)")
        #expect(trash.filter { $0.hasPrefix("quick-board.2") }.count == 1, "\(trash)")
        #expect(!store.loadProblems.contains { $0.relativePath == name })
        #expect(await store.conflictFiles().isEmpty)
        await store.close()
    }

    @Test("Giữ bản của bạn: bố cục Sân khấu không đổi, tệp xung đột vào thùng rác; tệp hỏng vẫn bỏ được")
    func keepsMineStagePresets() async throws {
        let dir = try TemporaryDirectory()
        let mine = StagePresetBook(presets: [StagePreset(name: "Hai người", order: ["Bình", "An"])])
        try writeDocument(mine, to: dir.url, path: "stage-presets.json")
        let name = "stage-presets.conflict-\(Self.stamp).json"
        try writeDocument(StagePresetBook(), to: dir.url, path: name)
        let broken = "quick-board.conflict-\(Self.stamp).json"
        try Data("{".utf8).write(to: dir.url.appendingPathComponent(broken))
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let files = await store.conflictFiles()
        let presets = try #require(files.first { $0.shared == .stagePresets })
        let board = try #require(files.first { $0.shared == .quickBoard })

        await #expect(throws: LibraryStoreError.self) { try await store.resolveConflict(board, outcome: .keepTheirs) }
        try await store.resolveConflict(board, outcome: .keepMine)
        try await store.resolveConflict(presets, outcome: .keepMine)
        #expect(store.stagePresets.presets.map(\.name) == ["Hai người"])
        #expect(!FileManager.default.fileExists(atPath: dir.url.appendingPathComponent(name).path))
        #expect(!FileManager.default.fileExists(atPath: dir.url.appendingPathComponent(broken).path))
        #expect(await store.conflictFiles().isEmpty)
        await store.close()
    }
}
