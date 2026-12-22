import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import NodeSync

/// Thư mục tạm, xoá khi xong.
private final class ReplicaFolder {
    let outer: URL
    let root: URL

    init() throws {
        outer = FileManager.default.temporaryDirectory.appendingPathComponent("Standby-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        root = outer.appendingPathComponent("thu-vien")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: outer)
    }

    func write(_ path: String, _ data: Data) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    func read(_ path: String) -> Data? {
        try? Data(contentsOf: root.appendingPathComponent(path))
    }

    /// Mọi tệp trong thư mục, kể cả thùng rác và sổ.
    func all() -> [String] {
        let names = FileManager.default.enumerator(atPath: root.path)?.compactMap { $0 as? String } ?? []
        return names.filter { StandbyDisk.facts(root.appendingPathComponent($0).path).kind != .directory }.sorted()
    }
}

private let at = Date(timeIntervalSince1970: 1_800_000_000)
private let stamp = "20270115T080000Z"

private func item(_ path: String, _ data: Data, millis: Int64 = 1_790_000_000_123) -> LibraryManifestItem {
    LibraryManifestItem(
        path: path, byteCount: data.count, modifiedAt: millis,
        etag: MediaManifestBuilder.etag(
            byteCount: data.count, modifiedAt: Date(timeIntervalSince1970: Double(millis) / 1_000)))
}

private func bytes(_ count: Int, _ seed: UInt8 = 1) -> Data {
    Data((0..<count).map { UInt8(truncatingIfNeeded: $0) &* 31 &+ seed })
}

@Suite("TM.11 PR 2: thư viện bản sao trên đĩa")
struct StandbyLibraryStoreTests {
    @Test("Đứt giữa chừng, store mới nối tiếp đúng chỗ; tệp cụt không bao giờ lộ")
    func resumesInNewStore() async throws {
        let folder = try ReplicaFolder()
        let data = bytes(5_000)
        let song = item("presentations/a.json", data)
        let first = StandbyLibraryStore(root: folder.root)
        #expect(await first.begin(song) == .resume(at: 0))
        #expect(await first.append(data.prefix(2_000), to: song.path) == .written(bytesOnDisk: 2_000))
        #expect(await first.finish(song, trashedAt: at) == .incomplete(bytesOnDisk: 2_000))
        #expect(folder.read(song.path) == nil)

        let second = StandbyLibraryStore(root: folder.root)
        let snapshot = try #require(await second.snapshot())
        #expect(snapshot.files.isEmpty)
        #expect(snapshot.partials == [LibraryPartialFile(path: song.path, etag: song.etag, bytesOnDisk: 2_000)])
        #expect(await second.begin(song) == .resume(at: 2_000))
        #expect(await second.append(data.suffix(3_000), to: song.path) == .written(bytesOnDisk: 5_000))
        // Đủ byte mà chưa kịp đổi tên (mất điện): mở lại thì chốt luôn, không tải.
        let third = StandbyLibraryStore(root: folder.root)
        #expect(await third.begin(song) == .complete)
        #expect(await third.finish(song, trashedAt: at) == .finished)
        #expect(folder.read(song.path) == data)
        #expect(!folder.all().contains { $0.hasSuffix(".part") })
        // Mốc sửa theo máy chính: thư mục này đổi vai làm máy chính thì danh sách ra cùng `etag`.
        let rebuilt = try #require(LibraryManifestBuilder.build(scan: LibraryFileScanner.scan(root: folder.root)))
        #expect(rebuilt.manifest.items == [song])
    }

    @Test("Tệp dở của phiên bản khác bị bỏ; byte thừa bị huỷ; tệp rỗng khỏi tải")
    func partialRules() async throws {
        let folder = try ReplicaFolder()
        let store = StandbyLibraryStore(root: folder.root)
        let old = item("media/aabbccddeeff.mp4", bytes(100), millis: 1)
        _ = await store.begin(old)
        _ = await store.append(bytes(60), to: old.path)
        let new = item("media/aabbccddeeff.mp4", bytes(80), millis: 2)
        #expect(await store.begin(new) == .resume(at: 0))
        #expect(await store.append(bytes(81), to: new.path) == .overflow)
        #expect(await store.append(bytes(1), to: new.path) == .notStarted)
        #expect(await store.finish(new, trashedAt: at) == .notStarted)
        let empty = item("logs/a.json", Data())
        #expect(await store.begin(empty) == .complete)
        #expect(await store.finish(empty, trashedAt: at) == .finished)
        #expect(folder.read("logs/a.json") == Data())
        // Tệp `.part` không rõ lai lịch: kế hoạch bỏ nó.
        try folder.write("media/la.mp4.part", bytes(10))
        let snapshot = try #require(await store.snapshot())
        let plan = LibrarySyncPlanner.plan(manifest: LibraryManifest(version: 1, items: [empty]), replica: snapshot)
        #expect(plan.discardPartials == ["media/la.mp4"])
        await store.discardPartials(plan.discardPartials)
        #expect(folder.read("media/la.mp4.part") == nil)
    }

    @Test("Tệp bị thay, tệp thừa nằm nguyên trong thùng rác; trùng thời điểm thì thêm số; dọn sau 30 ngày")
    func trash() async throws {
        let folder = try ReplicaFolder()
        let store = StandbyLibraryStore(root: folder.root)
        try folder.write("presentations/a.json", bytes(10, 1))
        for seed in UInt8(2)...3 {
            let next = item("presentations/a.json", bytes(10, seed), millis: Int64(seed))
            _ = await store.begin(next)
            _ = await store.append(bytes(10, seed), to: next.path)
            #expect(await store.finish(next, trashedAt: at) == .finished)
        }
        #expect(folder.read("presentations/a.json") == bytes(10, 3))
        #expect(folder.read(".trash/standby/\(stamp)/presentations/a.json") == bytes(10, 1))
        #expect(folder.read(".trash/standby/\(stamp)-1/presentations/a.json") == bytes(10, 2))
        #expect(await store.moveToTrash(["presentations/a.json", "khong-co.json"], at: at) == 1)
        #expect(folder.read(".trash/standby/\(stamp)-2/presentations/a.json") == bytes(10, 3))
        #expect(try #require(await store.snapshot()).files.isEmpty)

        try folder.write(".trash/standby/ghi-chu/x", bytes(1))
        #expect(await store.purgeTrash(now: at.addingTimeInterval(29 * 86_400)) == 0)
        #expect(await store.purgeTrash(now: at.addingTimeInterval(31 * 86_400)) == 3)
        #expect(folder.read(".trash/standby/ghi-chu/x") != nil)
    }

    @Test("Đường dẫn độc hại và liên kết mềm: không ghi, không chuyển, không đọc gì ngoài thư mục gốc")
    func containment() async throws {
        let folder = try ReplicaFolder()
        let outside = folder.outer.appendingPathComponent("ngoai")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let secret = outside.appendingPathComponent("a.json")
        try bytes(10).write(to: secret)
        try FileManager.default.createSymbolicLink(
            at: folder.root.appendingPathComponent("songs"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(
            at: folder.root.appendingPathComponent("lien-ket.json"), withDestinationURL: secret)
        try FileManager.default.createDirectory(
            at: folder.root.appendingPathComponent("la-thu-muc.json"), withIntermediateDirectories: true)

        let store = StandbyLibraryStore(root: folder.root)
        #expect(try #require(await store.snapshot()).files.isEmpty)
        for path in [
            "../ngoai/a.json", "/etc/passwd", "a/../../b", "", ".trash/x.json", ".cache/index.sqlite", "x.tmp",
            "songs/a.json", "songs/moi.json", "la-thu-muc.json",
        ] {
            #expect(await store.begin(item(path, bytes(5))) == .refused, "\(path)")
            #expect(await store.append(bytes(5), to: path) == .notStarted)
            #expect(await store.moveToTrash([path], at: at) == 0)
        }
        await store.discardPartials(["../ngoai/a", "songs/a"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path) == ["a.json"])
        #expect(try Data(contentsOf: secret) == bytes(10))
        // Liên kết mềm ở đúng chỗ của tệp: thay chính liên kết, tệp nó trỏ tới còn nguyên.
        let replacement = item("lien-ket.json", bytes(7, 9))
        #expect(await store.begin(replacement) == .resume(at: 0))
        _ = await store.append(bytes(7, 9), to: replacement.path)
        #expect(await store.finish(replacement, trashedAt: at) == .finished)
        #expect(folder.read("lien-ket.json") == bytes(7, 9))
        #expect(try Data(contentsOf: secret) == bytes(10))
        // Thùng rác bị trỏ ra ngoài: không chuyển, tệp còn nguyên chỗ cũ.
        try FileManager.default.removeItem(at: folder.root.appendingPathComponent(".trash"))
        try FileManager.default.createSymbolicLink(
            at: folder.root.appendingPathComponent(".trash"), withDestinationURL: outside)
        #expect(await store.moveToTrash(["lien-ket.json"], at: at) == 0)
        #expect(folder.read("lien-ket.json") == bytes(7, 9))
        #expect(await store.purgeTrash(now: .distantFuture) == 0)
    }

    @Test("Ổ rớt: không coi là thư viện rỗng, không tự tạo lại thư mục gốc")
    func missingRoot() async throws {
        let folder = try ReplicaFolder()
        let store = StandbyLibraryStore(root: folder.root)
        try FileManager.default.removeItem(at: folder.root)
        #expect(await store.snapshot() == nil)
        #expect(await store.begin(item("a.json", bytes(5))) == .ioFailure)
        #expect(await store.ioFailures == 1)
        #expect(!FileManager.default.fileExists(atPath: folder.root.path))
        #expect(LibraryManifestBuilder.build(scan: LibraryFileScanner.scan(root: folder.root)) == nil)
    }

    @Test("Thư mục có sẵn: media cùng số byte thì nhận, tài liệu so mốc sửa; sổ hỏng không làm hỏng gì")
    func existingFolder() async throws {
        let folder = try ReplicaFolder()
        try folder.write("media/aabbccddeeff.mp4", bytes(50))
        try folder.write("presentations/a.json", bytes(20))
        for variant in CorruptCorpus.variants(of: Data("[{\"path\":\"a\"}]".utf8), seed: 7) {
            try folder.write(".cache/standby/files.json", variant.data)
            try folder.write(".cache/standby/partials.json", variant.data)
            let store = StandbyLibraryStore(root: folder.root)
            let files = try #require(await store.snapshot()).files.sorted { $0.path < $1.path }
            #expect(files.map(\.path) == ["media/aabbccddeeff.mp4", "presentations/a.json"])
            #expect(files.first?.etag == "" && files.last?.etag != "")
        }
    }
}

/// Máy chính giả giữ tệp trong bộ nhớ, trả `Range`, `If-Range` như máy chính thật.
private final class MasterFiles: NodeMediaTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [String: (data: Data, item: LibraryManifestItem)] = [:]
    private var cuts: [String: Int] = [:]
    private var statuses: [(Int, [String: String])] = []
    private var log: [NodeMediaFetch] = []

    func set(_ path: String, _ data: Data, millis: Int64 = 1_790_000_000_000) {
        lock.withLock { files[path] = (data, item(path, data, millis: millis)) }
    }

    func remove(_ path: String) {
        lock.withLock { files[path] = nil }
    }

    /// Lần tải kế tiếp của tệp này đứt sau chừng này byte.
    func cut(_ path: String, after count: Int) {
        lock.withLock { cuts[path] = count }
    }

    func answer(_ status: Int, _ headers: [String: String] = [:]) {
        lock.withLock { statuses.append((status, headers)) }
    }

    func manifest(_ version: UInt64 = 1) -> LibraryManifest {
        lock.withLock { LibraryManifest(version: version, items: files.values.map(\.item)) }
    }

    var requests: [NodeMediaFetch] { lock.withLock { log } }

    func fetch(_ request: NodeMediaFetch) async -> NodeMediaFetchResponse? {
        reply(request)
    }

    private func reply(_ request: NodeMediaFetch) -> NodeMediaFetchResponse? {
        lock.lock()
        defer { lock.unlock() }
        log.append(request)
        if !statuses.isEmpty {
            let next = statuses.removeFirst()
            return NodeMediaFetchResponse(status: next.0, headers: next.1, body: AsyncThrowingStream { $0.finish() })
        }
        let path = String(request.path.dropFirst(StandbyPath.file.count)).removingPercentEncoding ?? ""
        guard let file = files[path] else {
            return NodeMediaFetchResponse(status: 404, headers: [:], body: AsyncThrowingStream { $0.finish() })
        }
        let plan = NodeMediaResponse.plan(
            byteCount: file.data.count, etag: file.item.etag, rangeHeader: request.headers["Range"],
            ifRange: request.headers["If-Range"], ifNoneMatch: nil)
        let whole = file.data.dropFirst(plan.offset).prefix(plan.length)
        let cut = cuts.removeValue(forKey: path)
        let body = cut.map { Data(whole.prefix($0)) } ?? Data(whole)
        return NodeMediaFetchResponse(
            status: plan.status, headers: plan.headers,
            body: AsyncThrowingStream { continuation in
                var rest = body[...]
                while !rest.isEmpty {
                    continuation.yield(Data(rest.prefix(700)))
                    rest = rest.dropFirst(700)
                }
                continuation.finish(throwing: cut == nil ? nil : URLError(.networkConnectionLost))
            })
    }
}

private final class ManualNow: @unchecked Sendable {
    private let lock = NSLock()
    private var value = at

    var now: Date { lock.withLock { value } }

    func advance(_ seconds: TimeInterval) {
        lock.withLock { value = value.addingTimeInterval(seconds) }
    }
}

private actor StandbyStatusLog {
    private(set) var all: [StandbyLibraryStatus] = []

    func add(_ status: StandbyLibraryStatus) {
        all.append(status)
    }
}

@Suite("TM.11 PR 2: chép thư viện từ máy chính")
struct StandbyLibrarySyncerTests {
    private let folder: ReplicaFolder
    private let master = MasterFiles()
    private let clock = ManualNow()
    private let log = StandbyStatusLog()
    private let endpoint = NodeMasterEndpoint(masterID: nil, host: "10.0.0.2", port: 8_717)

    init() throws {
        folder = try ReplicaFolder()
    }

    private func syncer(_ store: StandbyLibraryStore? = nil) async -> StandbyLibrarySyncer {
        let clock = clock
        let log = log
        let result = StandbyLibrarySyncer(
            store: store ?? StandbyLibraryStore(root: folder.root), transport: master, now: { clock.now },
            onChange: { await log.add($0) })
        await result.setSource(endpoint: endpoint, token: "ma")
        return result
    }

    /// Bước tới khi xong, tự đẩy đồng hồ khi phải chờ.
    @discardableResult
    private func drain(_ syncer: StandbyLibrarySyncer, limit: Int = 200) async -> [StandbySyncStep] {
        var steps: [StandbySyncStep] = []
        for _ in 0..<limit {
            let step = await syncer.step()
            steps.append(step)
            switch step {
            case .upToDate, .idle: return steps
            case .waiting(let until): clock.advance(until.timeIntervalSince(clock.now) + 0.001)
            default: continue
            }
        }
        Issue.record("không xong sau \(limit) bước")
        return steps
    }

    @Test("Chép đủ: tài liệu trước, media đang lên màn trước media khác; báo tiến độ tới đủ")
    func copiesInOrder() async throws {
        master.set("media/1.mp4", bytes(3_000))
        master.set("media/2.mp4", bytes(2_000))
        master.set("presentations/Thánh ca 12.json", bytes(500))
        let syncer = await syncer()
        #expect(await syncer.step() == .idle)
        await syncer.setManifest(master.manifest(4))
        await syncer.setUrgent(["media/2.mp4"])
        let steps = await drain(syncer)
        #expect(
            steps == [
                .finished("presentations/Thánh ca 12.json"), .finished("media/2.mp4"), .finished("media/1.mp4"),
                .upToDate,
            ])
        #expect(folder.read("media/1.mp4") == bytes(3_000))
        let last = try #require(await log.all.last)
        #expect(last.isComplete && last.problem == nil && last.manifestVersion == 4)
        #expect(last.progress == StandbyAck.Library(have: 3, need: 3, bytesLeft: 0))
        #expect(await log.all.first?.progress == StandbyAck.Library(have: 0, need: 3, bytesLeft: 5_500))
        #expect(master.requests.allSatisfy { $0.headers["Authorization"] == "Bearer ma" })
        // Danh sách mới giống hệt: không tải gì.
        await syncer.setManifest(master.manifest(5))
        #expect(await drain(syncer) == [.upToDate])
        #expect(master.requests.count == 3)
    }

    @Test("Đang chép media, có media vừa lên màn: xếp lại hàng, không quét lại, không mất tệp nào")
    func reprioritizes() async {
        for index in 1...4 {
            master.set("media/\(index).mp4", bytes(100 * index))
        }
        let syncer = await syncer()
        await syncer.setManifest(master.manifest())
        #expect(await syncer.step() == .finished("media/1.mp4"))
        await syncer.setUrgent(["media/4.mp4"])
        #expect(await syncer.step() == .finished("media/4.mp4"))
        await drain(syncer)
        #expect(await syncer.current.progress.have == 4)
    }

    @Test("Đứt giữa chừng: chờ rồi nối tiếp bằng Range, kể cả sau khi mở lại ứng dụng")
    func resumes() async {
        let data = bytes(5_000)
        master.set("media/a.mp4", data)
        master.cut("media/a.mp4", after: 2_100)
        let first = await syncer()
        await first.setManifest(master.manifest())
        guard case .waiting = await first.step() else {
            Issue.record("phải chờ sau khi đứt")
            return
        }
        #expect(await first.current.problem == .network)
        #expect(await first.current.progress.bytesLeft == 2_900)
        #expect(folder.read("media/a.mp4") == nil)

        let second = await syncer(StandbyLibraryStore(root: folder.root))
        await second.setManifest(master.manifest())
        await drain(second)
        #expect(folder.read("media/a.mp4") == data)
        #expect(master.requests.last?.headers["Range"] == "bytes=2100-")
        #expect(master.requests.last?.headers["If-Range"]?.contains("5000-") == true)
    }

    @Test("Máy chính đổi tệp giữa chừng: 200 lúc nối tiếp thì ghi lại từ đầu")
    func restartsOnFullBody() async throws {
        master.set("media/a.mp4", bytes(3_000))
        master.cut("media/a.mp4", after: 1_400)
        let syncer = await syncer()
        await syncer.setManifest(master.manifest())
        _ = await syncer.step()
        // Cùng `etag` với danh sách nhưng máy chính không chịu nối tiếp.
        let manifest = master.manifest()
        clock.advance(10)
        let full = AsyncThrowingStream<Data, any Error> { continuation in
            continuation.yield(bytes(3_000))
            continuation.finish()
        }
        let transport = OneReply(
            NodeMediaFetchResponse(status: 200, headers: ["ETag": "\"\(manifest.items[0].etag)\""], body: full))
        let clock = clock
        let again = StandbyLibrarySyncer(
            store: StandbyLibraryStore(root: folder.root), transport: transport, now: { clock.now }, onChange: { _ in })
        await again.setSource(endpoint: endpoint, token: "ma")
        await again.setManifest(manifest)
        #expect(await again.step() == .finished("media/a.mp4"))
        #expect(folder.read("media/a.mp4") == bytes(3_000))
    }

    @Test("Máy chính trả phiên bản khác danh sách: không ghi vào thư viện, chờ danh sách mới")
    func staleVersion() async {
        master.set("a.json", bytes(100), millis: 1)
        let old = master.manifest(1)
        master.set("a.json", bytes(100, 7), millis: 2)
        let syncer = await syncer()
        await syncer.setManifest(old)
        guard case .waiting = await syncer.step() else {
            Issue.record("phải chờ")
            return
        }
        #expect(folder.read("a.json") == nil)
        await syncer.setManifest(master.manifest(2))
        #expect(await drain(syncer).last == .upToDate)
        #expect(folder.read("a.json") == bytes(100, 7))
    }

    @Test("503 chờ theo Retry-After có trần; 404 bỏ qua và không báo đủ; 401 thôi chép")
    func serverAnswers() async throws {
        master.set("a.json", bytes(10))
        master.set("b.json", bytes(10))
        let syncer = await syncer()
        await syncer.setManifest(master.manifest())
        master.answer(503, ["Retry-After": "9999"])
        #expect(await syncer.step() == .waiting(until: at.addingTimeInterval(NodeMediaSyncRules.maxRetryAfter)))
        #expect(await syncer.current.problem == .busy)
        clock.advance(NodeMediaSyncRules.maxRetryAfter + 1)
        master.answer(404)
        #expect(await syncer.step() == .skipped("a.json"))
        await drain(syncer)
        let status = await syncer.current
        #expect(!status.isComplete && status.problem == .skipped)
        #expect(status.progress == StandbyAck.Library(have: 1, need: 2, bytesLeft: 10))
        // Danh sách đổi thì thử lại.
        await syncer.setManifest(master.manifest(2))
        master.answer(401)
        #expect(await syncer.step() == .idle)
        #expect(await syncer.current.problem == .unauthorized)
        await syncer.setSource(endpoint: endpoint, token: "ma-moi")
        await drain(syncer)
        #expect(await syncer.current.isComplete)
    }

    @Test("Một tệp hỏng mãi không chặn các tệp khác")
    func badFileGivesWay() async {
        master.set("a.json", bytes(10))
        master.set("b.json", bytes(10))
        var items = master.manifest().items
        // Danh sách nói 5 byte nhưng máy chính gửi 10.
        items[0].byteCount = 5
        let syncer = await syncer()
        await syncer.setManifest(LibraryManifest(version: 1, items: items))
        var finished: [String] = []
        for _ in 0..<12 {
            switch await syncer.step() {
            case .finished(let path): finished.append(path)
            case .waiting(let until): clock.advance(until.timeIntervalSince(clock.now) + 0.001)
            default: break
            }
        }
        #expect(finished == ["b.json"])
        #expect(folder.read("a.json") == nil)
        #expect(await !syncer.current.isComplete)
    }

    @Test("Máy chính xoá tệp: vào thùng rác; danh sách rỗng thì giữ hết")
    func surplus() async {
        master.set("a.json", bytes(10))
        master.set("b.json", bytes(20))
        let syncer = await syncer()
        await syncer.setManifest(master.manifest(1))
        await drain(syncer)
        master.remove("b.json")
        await syncer.setManifest(master.manifest(2))
        await drain(syncer)
        #expect(folder.read("b.json") == nil)
        #expect(folder.read(".trash/standby/\(stamp)/b.json") == bytes(20))
        #expect(await syncer.current.trashed == 1)
        await syncer.setManifest(LibraryManifest(version: 3, items: []))
        await drain(syncer)
        #expect(folder.read("a.json") == bytes(10))
        #expect(await syncer.current.heldTrash == 1)
        #expect(await !syncer.current.isComplete)
    }

    @Test("Ổ đĩa rớt: báo lỗi đĩa và chờ, có lại thì chép tiếp")
    func diskGone() async throws {
        master.set("a.json", bytes(10))
        let syncer = await syncer()
        try FileManager.default.removeItem(at: folder.root)
        await syncer.setManifest(master.manifest())
        guard case .waiting(let until) = await syncer.step() else {
            Issue.record("phải chờ")
            return
        }
        #expect(await syncer.current.problem == .disk)
        try FileManager.default.createDirectory(at: folder.root, withIntermediateDirectories: true)
        clock.advance(until.timeIntervalSince(clock.now) + 0.001)
        await drain(syncer)
        #expect(await syncer.current.isComplete)
    }

    @Test("Vòng chạy: có danh sách là chép, huỷ là dừng", .timeLimit(.minutes(1)))
    func runLoop() async throws {
        master.set("a.json", bytes(10))
        let syncer = StandbyLibrarySyncer(
            store: StandbyLibraryStore(root: folder.root), transport: master, onChange: { _ in })
        let task = Task { await syncer.run(idlePoll: 3_600) }
        try await Task.sleep(for: .milliseconds(20))
        await syncer.setSource(endpoint: endpoint, token: "ma")
        await syncer.setManifest(master.manifest())
        while await !syncer.current.isComplete {
            try await Task.sleep(for: .milliseconds(5))
        }
        task.cancel()
        await task.value
    }
}

private struct OneReply: NodeMediaTransport {
    let response: NodeMediaFetchResponse

    init(_ response: NodeMediaFetchResponse) {
        self.response = response
    }

    func fetch(_ request: NodeMediaFetch) async -> NodeMediaFetchResponse? { response }
}

@Suite("TM.11 PR 2: giữ ảnh chụp trạng thái ở máy dự phòng")
struct StandbyStateStoreTests {
    private func snapshot(locked: Bool, version: Int? = nil) throws -> Data {
        let data = try ShowSnapshot(state: ShowState(isLocked: locked), savedAt: at, appBuild: "t").encoded()
        guard let version else {
            return data
        }
        let text = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\"version\":1", with: "\"version\":\(version)")
        return Data(text.utf8)
    }

    private func envelope(_ term: Int, _ seq: UInt64, _ data: Data) throws -> StandbyStateEnvelope {
        try #require(StandbyStateEnvelope(term: term, seq: seq, snapshot: data))
    }

    @Test("Bản cũ, nhiệm kỳ thấp bị bỏ; máy chính mở lại thì đếm lại từ đầu")
    func ordering() async throws {
        let folder = try ReplicaFolder()
        let store = StandbyStateStore(directory: folder.root.appendingPathComponent("so"))
        #expect(await !store.isReady)
        #expect(await store.seq == 0)
        #expect(await !store.persist())
        #expect(try await store.receive(envelope(3, 5, snapshot(locked: true)), now: at) == .kept(saved: true))
        #expect(try await store.receive(envelope(3, 5, snapshot(locked: false)), now: at) == .stale)
        #expect(try await store.receive(envelope(2, 99, snapshot(locked: false)), now: at) == .stale)
        await store.masterConnected()
        #expect(try await store.receive(envelope(2, 100, snapshot(locked: false)), now: at) == .stale)
        #expect(try await store.receive(envelope(3, 1, snapshot(locked: false)), now: at) == .kept(saved: true))
        #expect(try await store.receive(envelope(3, 1, snapshot(locked: true)), now: at) == .stale)
        #expect(await store.staleCount == 4)
        #expect(folder.read("so/show.json") == (try snapshot(locked: false)))
        #expect(folder.read("so/show.prev.json") == (try snapshot(locked: true)))
    }

    @Test("Bản lạ, hỏng không thay bản đang giữ, trong bộ nhớ lẫn trên đĩa; có bản đọc được thì hết báo")
    func unreadable() async throws {
        let folder = try ReplicaFolder()
        let store = StandbyStateStore(directory: folder.root)
        let good = try snapshot(locked: true)
        _ = try await store.receive(envelope(1, 1, good), now: at)
        var seq: UInt64 = 1
        for bad in [try snapshot(locked: false, version: 99), Data("{}".utf8), Data("{\"version\":\"x\"}".utf8)] {
            seq += 1
            #expect(try await store.receive(envelope(1, seq, bad), now: at) == .unreadable)
            #expect(await store.isMismatched)
            #expect(await !store.isReady)
            #expect(await store.snapshot == good)
            #expect(folder.read("show.json") == good)
        }
        #expect(await store.unreadableCount == 3)
        #expect(try await store.receive(envelope(1, seq + 1, good), now: at) == .kept(saved: true))
        #expect(await store.isReady)
    }

    @Test("Máy dự phòng tự khởi động lại: dùng bản trên đĩa, hỏng thì bản trước")
    func restores() async throws {
        let folder = try ReplicaFolder()
        let first = StandbyStateStore(directory: folder.root)
        _ = try await first.receive(envelope(1, 1, snapshot(locked: true)), now: at)
        _ = try await first.receive(envelope(1, 2, snapshot(locked: false)), now: at)
        #expect(await StandbyStateStore(directory: folder.root).snapshot == (try snapshot(locked: false)))
        try folder.write("show.json", Data("{\"version\":1".utf8))
        let second = StandbyStateStore(directory: folder.root)
        #expect(await second.snapshot == (try snapshot(locked: true)))
        // Bản hỏng trên đĩa không được đè bản trước còn tốt.
        _ = try await second.receive(envelope(1, 1, snapshot(locked: false)), now: at)
        #expect(folder.read("show.prev.json") == (try snapshot(locked: true)))
        #expect(folder.read("show.json") == (try snapshot(locked: false)))
    }

    @Test("Không ghi được đĩa: vẫn giữ trong bộ nhớ, ghi lại được sau")
    func diskFailure() async throws {
        let folder = try ReplicaFolder()
        let blocked = folder.root.appendingPathComponent("so")
        try bytes(1).write(to: blocked)
        let store = StandbyStateStore(directory: blocked)
        #expect(try await store.receive(envelope(1, 1, snapshot(locked: true)), now: at) == .kept(saved: false))
        #expect(await store.isReady)
        #expect(await store.writeFailures == 1)
        try FileManager.default.removeItem(at: blocked)
        #expect(await store.persist())
        #expect(folder.read("so/show.json") == (try snapshot(locked: true)))
    }
}

@Suite("TM.11 PR 2: câu chữ Máy dự phòng")
struct StandbyTextTests {
    private let zone = TimeZone(secondsFromGMT: 7 * 3_600) ?? .current

    private func facts() -> StandbyReplicaFacts {
        StandbyReplicaFacts(
            name: "MacBook dự phòng", isConnected: true, library: .init(have: 1_284, need: 1_284), stateLag: 0.31,
            hasSettings: true, hasAPIKeys: true, hasZoomBridge: true, version: "0.9.17", masterVersion: "0.9.17",
            lastRehearsal: at)
    }

    @Test("Sẵn sàng: mọi ô xanh, dấu trên thanh công cụ, không có dải báo")
    func ready() {
        let facts = facts()
        let readiness = StandbyReadiness(facts)
        #expect(readiness == .ready)
        let cells = StandbyText.cells(facts, timeZone: zone)
        #expect(cells.map(\.label) == ["Thư viện", "Trạng thái", "Cài đặt", "Khoá API", "Zoom", "Phiên bản"])
        #expect(cells.allSatisfy { $0.level == .ok })
        #expect(cells[0].value == "Đủ · 1\u{00A0}284 tệp")
        #expect(cells[1].value == "Trễ 0,3 giây")
        #expect(StandbyText.toolbarTitle(readiness) == "Dự phòng")
        #expect(StandbyText.toolbarTitle(nil) == "Chưa có dự phòng")
        #expect(StandbyText.notReadyBanner(facts) == nil && StandbyText.handoverBlocked(readiness) == nil)
        #expect(facts.preflight.issues(now: at).isEmpty)
        #expect(
            StandbyText.preflightReady(facts, timeZone: zone).detail
                == "MacBook dự phòng · thư viện đủ, trễ 0,3 giây, bản 0.9.17 · diễn tập 15/01")
    }

    @Test("Đang chép và từng lý do chưa sẵn sàng")
    func notReady() {
        var facts = facts()
        facts.library = .init(have: 1_272, need: 1_284, bytesLeft: 1_200_000_000)
        #expect(StandbyReadiness(facts) == .copying(files: 12, bytes: 1_200_000_000))
        #expect(StandbyText.cells(facts, timeZone: zone)[0].value == "Còn 12 tệp · 1,2 GB")
        #expect(
            StandbyText.toolbarTip(StandbyReadiness(facts)) == "Máy dự phòng đang chép thư viện, còn 12 tệp")
        #expect(StandbyText.preflight(.missingFiles(12), facts: facts, timeZone: zone).title.contains("thiếu 12 tệp"))
        facts.stateLag = nil
        facts.library = .init(have: 1, need: 1)
        #expect(StandbyReadiness(facts) == .notReady(.noState))
        facts.library = nil
        #expect(StandbyReadiness(facts) == .notReady(.libraryUnknown))
        facts.isStateUnreadable = true
        facts.stateHeldAt = at
        #expect(StandbyReadiness(facts) == .notReady(.stateUnreadable))
        #expect(StandbyText.cells(facts, timeZone: zone)[1].note == "Đang giữ bản lúc 15:00:00")
        facts.version = "0.9.16"
        #expect(
            StandbyText.notReadyBanner(facts)?.contains("khác phiên bản (máy đó 0.9.16, máy này 0.9.17)") == true)
        facts.isConnected = false
        #expect(StandbyReadiness(facts) == .notReady(.disconnected))
    }

    @Test("Bảng lớn: chỉ khi mất hay đứng, có đếm ngược khi bật Tự nhận sau; số lạ không sập")
    func alert() throws {
        func alert(_ condition: MasterCondition, _ seconds: TimeInterval, auto: TimeInterval? = nil)
            -> StandbyText.Alert?
        {
            StandbyText.alert(
                condition, seconds: seconds, masterName: "Mac mini", now: at, timeZone: zone, autoSecondsLeft: auto)
        }
        #expect(alert(.normal, 0) == nil && alert(.suspect, 3) == nil)
        let lost = try #require(alert(.lost, 6.9))
        #expect(lost.spoken == "Mất liên lạc với máy chính 6 giây")
        #expect(lost.lead.contains("từ 14:59:54") && lost.primary == "Nhận điều khiển")
        let stalled = try #require(alert(.stalled, 7, auto: 3.2))
        #expect(stalled.spoken == "Máy chính đang đứng 7 giây")
        #expect(stalled.hint == "Hệ thống tự nhận điều khiển sau 4 giây")
        #expect(alert(.lost, .nan)?.seconds == 0 && alert(.lost, .infinity)?.seconds == 0)
    }

    @Test("Dải sau khi nhận quyền, hộp hỏi khi quay lại, lời báo chuyển quyền")
    func afterTakeover() {
        #expect(StandbyText.tookOver(since: at, timeZone: zone) == "Máy này đang điều khiển từ 15:00")
        #expect(
            StandbyText.missingSummary([
                .audio(device: "Wing"), .zoom(bridgeInstalled: true), .interpretation(hasKeys: false),
                .step(.relaunch), .step(.saveState), .step(.restoreState),
            ]) == "Chưa có: Tiếng Wing, Zoom, Phiên dịch, Trạng thái buổi nhóm")
        #expect(StandbyText.missingSummary([]) == nil)
        let prompt = StandbyText.returnPrompt(standbyName: "MacBook", since: at, timeZone: zone)
        #expect(prompt.title == "Máy dự phòng đang điều khiển buổi nhóm từ 15:00")
        #expect(StandbyText.handover(.none, standbyName: "MacBook", now: at) == nil)
        #expect(
            StandbyText.handover(.waiting(until: at.addingTimeInterval(9.2)), standbyName: "MacBook", now: at)
                == "Đang chờ MacBook nhận quyền điều khiển, còn 10 giây")
    }
}
