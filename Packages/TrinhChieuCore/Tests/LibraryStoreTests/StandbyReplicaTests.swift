import CoreModel
import Foundation
import Testing

@testable import LibraryStore
@testable import NodeSync

/// Máy chính giả đọc thẳng thư mục thư viện thật, trả `Range` như máy chính thật. Mỗi tệp đứt một lần giữa chừng.
private final class FolderTransport: NodeMediaTransport, @unchecked Sendable {
    private let files: StandbyLibraryFiles
    private let lock = NSLock()
    private var manifest = LibraryManifest(version: 0, items: [])
    private var cut: Set<String> = []
    private var served: [String] = []

    init(root: URL) {
        files = StandbyLibraryFiles(root: root)
    }

    func set(_ next: LibraryManifest) {
        lock.withLock {
            manifest = next
            served = []
        }
    }

    var paths: [String] { lock.withLock { served } }

    func fetch(_ request: NodeMediaFetch) async -> NodeMediaFetchResponse? {
        let path = String(request.path.dropFirst(StandbyPath.file.count)).removingPercentEncoding ?? ""
        let (item, cuts) = lock.withLock { () -> (LibraryManifestItem?, Bool) in
            served.append(path)
            return (manifest.item(path), cut.insert(path).inserted)
        }
        guard let item, let url = files.url(path), let data = try? Data(contentsOf: url), data.count == item.byteCount
        else {
            return NodeMediaFetchResponse(status: 404, headers: [:], body: AsyncThrowingStream { $0.finish() })
        }
        let plan = NodeMediaResponse.plan(
            byteCount: data.count, etag: item.etag, rangeHeader: request.headers["Range"],
            ifRange: request.headers["If-Range"], ifNoneMatch: nil)
        let part = Data(data.dropFirst(plan.offset).prefix(plan.length))
        return NodeMediaFetchResponse(
            status: plan.status, headers: plan.headers,
            body: AsyncThrowingStream { continuation in
                continuation.yield(cuts ? Data(part.prefix(part.count / 2)) : part)
                continuation.finish(throwing: cuts ? URLError(.networkConnectionLost) : nil)
            })
    }
}

@Suite("TM.11 PR 2: vòng kín máy chính, máy dự phòng")
@MainActor struct StandbyReplicaTests {
    /// Chép tới khi đủ.
    private func synchronize(
        _ syncer: StandbyLibrarySyncer, _ transport: FolderTransport, _ manifest: LibraryManifest, clock: FakeClock
    ) async {
        transport.set(manifest)
        await syncer.setManifest(manifest)
        for _ in 0..<500 {
            switch await syncer.step() {
            case .upToDate: return
            case .waiting(let until): clock.advance(by: until.timeIntervalSince(clock.now) + 0.001)
            default: continue
            }
        }
        Issue.record("chép không xong")
    }

    @Test("Chép thư viện thật, mở bản sao đọc đúng; sửa một bài thì chỉ bài đó chép lại, bản cũ vào thùng rác")
    func library() async throws {
        let directory = try TemporaryDirectory()
        let masterRoot = try directory.child("may-chinh")
        let replicaRoot = try directory.child("may-du-phong")
        let clock = FakeClock()
        let configuration = testConfiguration(clock: clock)
        let master = try await LibraryStore.open(
            at: masterRoot, fileWatcher: NoFileWatching(), configuration: configuration)
        let songs = (1...6).map { makeSong($0) }
        for song in songs {
            master.save(song)
        }
        master.save(ServicePlan(title: "Chúa Nhật", date: "2026-12-27", items: []))
        await master.flush()

        let first = try #require(LibraryManifestBuilder.build(scan: LibraryFileScanner.scan(root: masterRoot)))
        #expect(first.rejectedCount == 0)
        let transport = FolderTransport(root: masterRoot)
        let syncer = StandbyLibrarySyncer(
            store: StandbyLibraryStore(root: replicaRoot), transport: transport, now: { clock.now }, onChange: { _ in })
        await syncer.setSource(
            endpoint: NodeMasterEndpoint(masterID: nil, host: "127.0.0.1", port: 8_717), token: "ma")
        await synchronize(syncer, transport, first.manifest, clock: clock)
        #expect(await syncer.current.isComplete)

        let layout = LibraryLayout(root: replicaRoot)
        let copy = try await LibraryLoader.load(layout, configuration: configuration)
        #expect(copy.problems.isEmpty)
        #expect(copy.presentations == master.presentations)
        #expect(copy.plans == master.plans)
        #expect(copy.themes == master.themes)

        // Sửa một bài ở máy chính.
        let songID = songs[2].id
        let path = LibraryLayout.documentPath(.presentation, songID)
        let old = try Data(contentsOf: replicaRoot.appendingPathComponent(path))
        clock.advance(by: 60)
        var edited = try #require(master.presentations[songID])
        edited.title = "Thánh ca đã sửa"
        master.save(edited)
        await master.flush()
        let second = try #require(
            LibraryManifestBuilder.build(scan: LibraryFileScanner.scan(root: masterRoot), previous: first.manifest))
        #expect(second.manifest.version > first.manifest.version)
        await synchronize(syncer, transport, second.manifest, clock: clock)
        #expect(Set(transport.paths).contains(path))
        #expect(Set(transport.paths).subtracting([path]).allSatisfy { !$0.hasPrefix("presentations/") })

        let updated = try await LibraryLoader.load(layout, configuration: configuration)
        #expect(updated.presentations[songID]?.title == "Thánh ca đã sửa")
        #expect(updated.presentations == master.presentations)
        let trash = replicaRoot.appendingPathComponent(".trash/standby")
        let stamps = try FileManager.default.contentsOfDirectory(atPath: trash.path)
        let kept = stamps.compactMap { try? Data(contentsOf: trash.appendingPathComponent($0 + "/" + path)) }
        #expect(kept == [old])
        // Tên thư mục cùng dạng mốc giờ với thùng rác của thư viện.
        #expect(stamps.allSatisfy { FileTimestamp.date(from: String($0.prefix(16))) != nil })

        // Nhận quyền: thư viện bản sao mở được như thường.
        let promoted = try await LibraryStore.open(
            at: replicaRoot, fileWatcher: NoFileWatching(), configuration: configuration)
        #expect(promoted.presentations == master.presentations)
        #expect(FileManager.default.fileExists(atPath: trash.path))
        await promoted.close()
        await master.close()
    }

    @Test("ShowJournal ghi, phong bì qua mạng, máy dự phòng giữ, ShowJournal của bản sao đọc ra đúng trạng thái")
    func state() async throws {
        #expect(StandbyStateStore.snapshotFileName == ShowJournal.snapshotName)
        #expect(StandbyStateStore.previousFileName == ShowJournal.previousName)
        let directory = try TemporaryDirectory()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let masterFolder = directory.url.appendingPathComponent("so-chinh")
        let replicaFolder = directory.url.appendingPathComponent("so-du-phong")
        let masterJournal = ShowJournal(directory: masterFolder, appBuild: "chinh", now: { start })
        // Máy dự phòng đang chạy: sổ của nó đã đánh dấu phiên chưa thoát sạch.
        let replicaJournal = ShowJournal(directory: replicaFolder, appBuild: "du-phong", now: { start })
        await replicaJournal.markLaunched(now: start)

        let store = StandbyStateStore(directory: replicaFolder)
        for slide in 1...3 {
            var state = journalState(slide: slide, queue: 2)
            state.stageMessage = "Dòng một\nDòng hai\u{2028}“Ha-lê-lu-gia”"
            masterJournal.record(state)
            await masterJournal.flush()
            let written = try Data(contentsOf: masterFolder.appendingPathComponent(ShowJournal.snapshotName))
            let sent = try #require(StandbyStateEnvelope(term: 1, seq: UInt64(slide), snapshot: written))
            let received = try #require(StandbyStateEnvelope(line: sent.line))
            #expect(await store.receive(received, now: start) == .kept(saved: true))
        }
        let expected = try #require(await masterJournal.latestSnapshot())
        #expect(expected.live?.slideIndex == 3)
        #expect(await replicaJournal.latestSnapshot() == expected)
        #expect(await replicaJournal.loadForRecovery(now: start.addingTimeInterval(5)) == .restore(expected))
    }
}
