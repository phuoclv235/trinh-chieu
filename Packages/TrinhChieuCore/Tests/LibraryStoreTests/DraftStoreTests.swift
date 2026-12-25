import CoreModel
import Foundation
import Testing
import ZIPFoundation

@testable import LibraryStore

/// Kho bản nháp `.cache/drafts/` (T1.14a mục 2).
@Suite("DraftStore: bản nháp khi sửa bộ đang lên màn")
struct DraftStoreTests {
    static let savedAt = Date(timeIntervalSince1970: 1_795_000_000)

    static func draft(_ presentation: Presentation, base: Presentation? = nil, changes: Int = 1) -> EditingDraft {
        EditingDraft(
            presentationID: presentation.id, baseFingerprint: DraftStore.fingerprint(of: base ?? presentation),
            savedAt: savedAt, changeCount: changes, presentation: presentation)
    }

    static func edited(_ song: Presentation, _ text: String = "Lời đã sửa") -> Presentation {
        var copy = song
        copy.groups[0].slides[0].elements = [.text(TextElement(slot: .body, text: text))]
        return copy
    }

    @Test("Khứ hồi: ghi rồi đọc lại đúng bản đã ghi, đúng chỗ")
    func roundTrip() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let song = makeSong(1)
        let draft = Self.draft(Self.edited(song), base: song, changes: 3)
        try store.save(draft)
        #expect(store.load(song.id) == draft)
        let expected = dir.url.appendingPathComponent(".cache/drafts/\(song.id.uuidString).json")
        #expect(fileExists(expected))
        #expect(store.url(for: song.id).standardizedFileURL == expected.standardizedFileURL)
    }

    @Test("Ghi đè: lần ghi sau thay lần trước")
    func overwrite() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let song = makeSong(1)
        try store.save(Self.draft(Self.edited(song, "Lần một"), base: song, changes: 1))
        let second = Self.draft(Self.edited(song, "Lần hai"), base: song, changes: 2)
        try store.save(second)
        #expect(store.load(song.id) == second)
        #expect(store.all() == [second])
    }

    @Test("Không có nháp: nil, all rỗng, status none")
    func missing() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let song = makeSong(1)
        #expect(store.load(song.id) == nil)
        #expect(store.all().isEmpty)
        #expect(store.status(for: song) == .none)
    }

    @Test("Mã các bộ có nháp: chỉ tệp <mã>.json, bỏ tệp hỏng và tệp lạ, thiếu thư mục là rỗng")
    func draftIDs() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        #expect(store.draftIDs().isEmpty)
        let first = makeSong(1)
        let second = makeSong(2)
        try store.save(Self.draft(Self.edited(first), base: first))
        try store.save(Self.draft(Self.edited(second), base: second))
        try Data("x".utf8).write(to: store.directory.appendingPathComponent("\(UUID().uuidString).json.corrupt"))
        try Data("x".utf8).write(to: store.directory.appendingPathComponent("ghi-chu.json"))
        #expect(store.draftIDs() == [first.id, second.id])
        store.remove(first.id)
        #expect(store.draftIDs() == [second.id])
    }

    @Test("Không thay đổi nào (changeCount 0): không ghi, xoá nháp cũ")
    func zeroChangesRemoves() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let song = makeSong(1)
        try store.save(Self.draft(Self.edited(song), base: song))
        try store.save(Self.draft(song, changes: 0))
        #expect(store.load(song.id) == nil)
        #expect(!fileExists(store.url(for: song.id)))
    }

    @Test("Xoá nháp")
    func remove() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let song = makeSong(1)
        try store.save(Self.draft(Self.edited(song), base: song))
        store.remove(song.id)
        #expect(store.load(song.id) == nil)
        store.remove(song.id)
    }

    @Test("Tệp hỏng: trả nil, ghi cảnh báo, đổi tên thành .corrupt")
    func corruptFile() throws {
        let dir = try TemporaryDirectory()
        let log = InMemoryLogSink()
        let store = DraftStore(libraryURL: dir.url, log: log)
        let song = makeSong(1)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try Data("{ không phải JSON".utf8).write(to: store.url(for: song.id))
        #expect(store.load(song.id) == nil)
        #expect(!fileExists(store.url(for: song.id)))
        #expect(fileExists(store.url(for: song.id).appendingPathExtension("corrupt")))
        #expect(log.entries.contains { $0.level == .warning && $0.category == "drafts" })
        #expect(store.status(for: song) == .none)
    }

    @Test("Tệp mang mã bộ khác tên tệp: coi là hỏng")
    func mismatchedID() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let first = makeSong(1)
        let second = makeSong(2)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try DocumentCoding.encode(Self.draft(Self.edited(first), base: first)).write(to: store.url(for: second.id))
        #expect(store.load(second.id) == nil)
        #expect(fileExists(store.url(for: second.id).appendingPathExtension("corrupt")))
    }

    @Test("Bản nháp định dạng mới hơn: bỏ qua, để nguyên tệp")
    func newerSchema() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let song = makeSong(1)
        var draft = Self.draft(Self.edited(song), base: song)
        draft.schemaVersion = 2
        try store.save(draft)
        #expect(store.load(song.id) == nil)
        #expect(fileExists(store.url(for: song.id)))
    }

    /// Dò lỗi 25/12, T24: nháp do bản mới hơn ghi bị ghi đè không giữ `.bak`.
    @Test("Ghi đè bản nháp định dạng mới hơn: giữ bản .bak trước")
    func savingOverNewerKeepsBackup() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let id = fixedID(8)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let text = #"{"schemaVersion": 2, "presentationID": "\#(id.uuidString)", "content": {"kind": "future"}}"#
        try Data(text.utf8).write(to: store.url(for: id))
        var song = makeSong(1)
        song.id = id
        try store.save(Self.draft(Self.edited(song), base: song))
        let backup = store.directory.appendingPathComponent("\(id.uuidString).json.bak")
        #expect(try Data(contentsOf: backup) == Data(text.utf8))
        #expect(store.load(id) != nil)
    }

    @Test("Bản nháp mới hơn có cấu trúc lạ: vẫn bỏ qua và giữ nguyên tệp, không coi là hỏng")
    func newerSchemaWithNewShape() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let id = fixedID(9)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let text = #"{"schemaVersion": 2, "presentationID": "\#(id.uuidString)", "content": {"kind": "future"}}"#
        try Data(text.utf8).write(to: store.url(for: id))
        #expect(store.load(id) == nil)
        #expect(fileExists(store.url(for: id)))
        #expect(!fileExists(store.url(for: id).appendingPathExtension("corrupt")))
    }

    @Test("Trạng thái: bản thư viện chưa đổi thì khôi phục được")
    func statusRestorable() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let song = makeSong(1)
        let draft = Self.draft(Self.edited(song), base: song)
        try store.save(draft)
        #expect(store.status(for: song) == .restorable(draft))
    }

    @Test("Trạng thái: bản thư viện đã đổi từ ngoài thì xung đột")
    func statusConflicting() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let song = makeSong(1)
        let draft = Self.draft(Self.edited(song), base: song)
        try store.save(draft)
        var changedOutside = song
        changedOutside.title = "Đổi tên ở máy khác"
        #expect(store.status(for: changedOutside) == .conflicting(draft))
    }

    @Test("Mọi bản nháp, theo mã bộ; bỏ qua tệp lạ và tệp hỏng")
    func allDrafts() throws {
        let dir = try TemporaryDirectory()
        let store = DraftStore(libraryURL: dir.url)
        let songs = (1...3).map { makeSong($0) }
        for song in songs { try store.save(Self.draft(Self.edited(song), base: song)) }
        try Data("rác".utf8).write(to: store.directory.appendingPathComponent("ghi-chu.txt"))
        try Data("{".utf8).write(to: store.directory.appendingPathComponent("\(UUID().uuidString).json"))
        let ids = store.all().map(\.presentationID)
        #expect(ids == songs.map(\.id).sorted { $0.uuidString < $1.uuidString })
    }

    @Test("Hai kho cùng thư mục ghi xen kẽ 100 lần: luôn đọc được bản trọn vẹn")
    func interleavedWriters() throws {
        let dir = try TemporaryDirectory()
        let first = DraftStore(libraryURL: dir.url)
        let second = DraftStore(libraryURL: dir.url)
        let song = makeSong(1)
        for round in 0..<100 {
            let writer = round.isMultiple(of: 2) ? first : second
            let draft = Self.draft(Self.edited(song, "Lượt \(round)"), base: song, changes: round + 1)
            try writer.save(draft)
            let reader = round.isMultiple(of: 2) ? second : first
            #expect(reader.load(song.id) == draft, "Lượt \(round)")
        }
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: first.directory.path)
        #expect(leftovers == ["\(song.id.uuidString).json"])
    }

    @Test("Dấu vân tay tất định: cùng nội dung cùng dấu, khác nội dung khác dấu, dạng <số byte>-<uuid>")
    func fingerprint() throws {
        let song = makeSong(1)
        let value = DraftStore.fingerprint(of: song)
        #expect(value == DraftStore.fingerprint(of: song))
        #expect(value != DraftStore.fingerprint(of: Self.edited(song)))
        let parts = value.split(separator: "-", maxSplits: 1)
        let bytes = try DocumentCoding.encode(song).count
        #expect(parts.first.map(String.init) == String(bytes))
        #expect(parts.last.flatMap { UUID(uuidString: String($0)) } != nil)
    }

    @Test("Dấu vân tay không đổi sau khi lưu rồi đọc lại tài liệu (so được giữa hai lần mở ứng dụng)")
    func fingerprintSurvivesRoundTrip() throws {
        let song = makeSong(7, title: "Ân Điển Lạ Lùng")
        let decoded = try DocumentCoding.decode(Presentation.self, from: try DocumentCoding.encode(song))
        #expect(DraftStore.fingerprint(of: decoded) == DraftStore.fingerprint(of: song))
    }

    @Test("Dấu vân tay chốt cứng: giống nhau trên Linux và macOS")
    func fingerprintIsStableAcrossPlatforms() {
        let text = TextElement(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!, slot: .body,
            text: "Chúa là Đấng chăn giữ tôi")
        let group = SlideGroup(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000010")!, label: GroupLabel(kind: .verse, number: 1),
            slides: [
                Slide(
                    id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
                    elements: [.text(text)])
            ])
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        let presentation = Presentation(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000100")!, kind: .song, title: "Thánh ca",
            createdAt: date, modifiedAt: date, groups: [group])
        let value = DraftStore.fingerprint(of: presentation)
        reportMeasurement("dấu vân tay mẫu \(value)")
        #expect(value == DraftStoreTests.pinnedFingerprint)
    }

    /// Ghi từ lần chạy CI Linux đầu tiên; CI macOS phải ra đúng chuỗi này (điểm dừng của đặc tả nếu lệch).
    static let pinnedFingerprint = "994-B3FA8253-1BC3-8771-AE75-3F933561569C"
}

/// `.cache/` không phải tài liệu: trình theo dõi tệp bỏ qua, gói mang đi không mang theo.
@Suite("DraftStore: nằm ngoài tài liệu thư viện")
@MainActor
struct DraftStoreLibraryTests {
    @Test("Trình theo dõi tệp không coi .cache/drafts là thay đổi tài liệu")
    func watcherIgnoresDrafts() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: ManualFileWatcher(), configuration: testConfiguration(clock: FakeClock()))
        let song = makeSong(1)
        let drafts = DraftStore(libraryURL: dir.url)
        try drafts.save(DraftStoreTests.draft(DraftStoreTests.edited(song), base: song))
        #expect(store.classify(drafts.url(for: song.id)) == nil)
        #expect(store.classify(drafts.directory) == nil)
        #expect(store.classify(dir.url.appendingPathComponent(".cache")) == nil)
        await store.close()
    }

    @Test("Gói mang đi không mang bản nháp")
    func bundleSkipsDrafts() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        let store = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let song = makeSong(1)
        store.save(song)
        await store.flush()
        try DraftStore(libraryURL: root).save(DraftStoreTests.draft(DraftStoreTests.edited(song), base: song))
        let bundle = dir.url.appendingPathComponent("bai.tcbundle")
        try await store.exportBundle(presentationIDs: [song.id], to: bundle)
        let archive = try Archive(url: bundle, accessMode: .read)
        let paths = archive.map(\.path)
        #expect(!paths.isEmpty)
        #expect(!paths.contains { $0.contains(".cache") || $0.contains("drafts") })
        await store.close()
    }

    @Test("Nguồn nội dung thư viện tra ngược mã trang, bỏ bảng khi thư viện đổi")
    func providerSlideOwners() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let first = makeSong(1)
        store.save(first)
        let provider = LibraryContentProvider(store: store)
        let slide = first.groups[0].slides[1].id
        #expect(provider.presentationID(containingSlide: slide) == first.id)
        #expect(provider.hasSlideOwners)
        #expect(provider.presentationID(containingSlide: UUID()) == nil)

        let second = makeSong(2)
        store.save(second)
        provider.libraryDidChange(LibraryChange(reason: .saved, documentIDs: [second.id]))
        #expect(!provider.hasSlideOwners)
        #expect(provider.presentationID(containingSlide: second.groups[0].slides[0].id) == second.id)

        // Trang chuyển sang bộ khác, bảng chưa bị bỏ (thay đổi chưa đến): không trả về chủ cũ.
        var moved = first
        let movedSlide = moved.groups[0].slides.removeLast()
        var receiver = second
        receiver.groups[0].slides.append(movedSlide)
        store.save(moved)
        store.save(receiver)
        #expect(provider.hasSlideOwners)
        #expect(provider.presentationID(containingSlide: movedSlide.id) == second.id)
        await store.close()
    }

    @Test("Bộ đang lên màn tính qua nguồn nội dung thư viện: nền của bộ A, chữ của bộ B")
    func onAirWithLibraryProvider() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let first = makeSong(1)
        let second = makeSong(2)
        store.save(first)
        store.save(second)
        let provider = LibraryContentProvider(store: store)
        let slide = second.groups[0].slides[0].id
        let state = ShowState(
            live: LivePosition(
                source: .presentation(id: second.id, arrangementID: nil), slideIndex: 0, slideID: slide,
                wentLiveAt: Date(timeIntervalSince1970: 0)),
            layers: [
                .slide: .slide(slideID: slide),
                .background: .background(.color(RGBA(red: 0, green: 0, blue: 0)), origin: first.groups[0].slides[1].id),
            ])
        #expect(state.presentationsOnAir(provider: provider) == [first.id, second.id])
        await store.close()
    }
}

/// Tra ngược mã trang trên thư viện 5.000 bài. Tên có "PerformanceTests" nên `scripts/check.sh` chạy riêng.
@Suite("LibraryContentProvider: hiệu năng tra ngược mã trang", .serialized)
@MainActor
struct SlideOwnerPerformanceTests {
    #if os(Linux)
        static let budget: Duration = .milliseconds(50)
    #else
        static let budget: Duration = .milliseconds(150)
    #endif

    @Test("1.000 lần tra trên 5.000 bài dưới 50 ms (Linux)")
    func lookups() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        var slides: [UUID] = []
        for number in 1...5_000 {
            var song = makeSong(number)
            song.groups[0].slides += (0..<5).map { _ in Slide() }
            store.presentations[song.id] = song
            slides += song.groups[0].slides.map(\.id)
        }
        let provider = LibraryContentProvider(store: store)
        let clock = ContinuousClock()
        let build = clock.measure { _ = provider.presentationID(containingSlide: slides[0]) }
        var found = 0
        let elapsed = clock.measure {
            for index in 0..<1_000 {
                let slide = slides[(index * 7_919) % slides.count]
                if provider.presentationID(containingSlide: slide) != nil { found += 1 }
            }
        }
        reportMeasurement("dựng bảng tra ngược 5.000 bài: \(build); 1.000 lần tra: \(elapsed)")
        #expect(found == 1_000)
        #expect(elapsed < Self.budget)
        await store.close()
    }
}
