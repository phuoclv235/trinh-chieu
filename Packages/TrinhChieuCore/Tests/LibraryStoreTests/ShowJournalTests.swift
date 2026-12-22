import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Trạng thái mẫu: khoá bật, hàng chờ `count` bản, trang `slide` đang chiếu.
func journalState(slide: Int = 1, queue count: Int = 0) -> ShowState {
    var state = ShowState(isLocked: true)
    let source = LiveSource.presentation(id: fixedID(100), arrangementID: nil)
    state.live = LivePosition(
        source: source, slideIndex: slide, slideID: fixedID(slide), wentLiveAt: Date(timeIntervalSince1970: 0))
    state.layers[.slide] = .slide(slideID: fixedID(slide))
    state.audioQueue = (0..<count).map { MediaID(String(format: "%012d", $0)) }
    return state
}

/// Bộ điều khiển kèm sổ trạng thái thật, thư viện rỗng.
@MainActor func journalController(_ journal: ShowJournal) -> ShowController {
    ShowController(
        provider: InMemoryContentProvider(), sink: LastSceneSink(), resolver: SceneResolver(),
        log: InMemoryServiceLog(), clock: ManualShowClock(now: Date(timeIntervalSince1970: 1_800_000_000)),
        journal: journal)
}

@Suite("Sổ trạng thái buổi nhóm (TR.2)")
struct ShowJournalTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let fast = ShowJournal.Timing(
        coalesce: .milliseconds(5), minInterval: .milliseconds(10), audioRefresh: .milliseconds(20))

    func makeJournal(_ directory: URL, savedAt: Date = start) -> ShowJournal {
        ShowJournal(directory: directory, appBuild: "test", timing: Self.fast, now: { savedAt })
    }

    @Test("record rồi flush: ghi show.json; không đổi gì thì không ghi lại; đổi thì giữ bản trước")
    func writesSnapshot() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        journal.record(journalState(slide: 1))
        await journal.flush()
        #expect(await journal.writeCount == 1)
        let first = try #require(await journal.latestSnapshot())
        #expect(first.sameContent(as: ShowSnapshot(state: journalState(slide: 1), savedAt: Self.start, appBuild: "")))

        journal.record(journalState(slide: 1))
        await journal.flush()
        #expect(await journal.writeCount == 1)

        journal.record(journalState(slide: 2))
        await journal.flush()
        #expect(await journal.writeCount == 2)
        #expect(await journal.latestSnapshot()?.live?.slideIndex == 2)
        let previous = try Data(contentsOf: directory.url.appendingPathComponent(ShowJournal.previousName))
        #expect(ShowSnapshot.decode(previous)?.live?.slideIndex == 1)
        #expect(!fileExists(directory.url.appendingPathComponent(ShowJournal.snapshotName + ".tmp")))
    }

    @Test("Không gọi flush: lượt ghi hẹn ở nền vẫn ghi")
    func scheduledWrite() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        journal.record(journalState(slide: 3))
        for _ in 0..<200 where await journal.writeCount == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await journal.latestSnapshot()?.live?.slideIndex == 3)
    }

    @Test("show.json hỏng, rỗng hoặc mất: lấy show.prev.json")
    func fallsBackToPrevious() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        journal.record(journalState(slide: 1))
        await journal.flush()
        journal.record(journalState(slide: 2))
        await journal.flush()
        let current = directory.url.appendingPathComponent(ShowJournal.snapshotName)
        for broken in [Data(), Data("{\"version\":1,\"sav".utf8), Data([0xFF, 0x00, 0x7B])] {
            try broken.write(to: current)
            #expect(await journal.latestSnapshot()?.live?.slideIndex == 1)
        }
        try FileManager.default.removeItem(at: current)
        #expect(await journal.latestSnapshot()?.live?.slideIndex == 1)
        try FileManager.default.removeItem(at: directory.url.appendingPathComponent(ShowJournal.previousName))
        #expect(await journal.latestSnapshot() == nil)
    }

    @Test("Chưa từng chạy hoặc thoát sạch: không khôi phục")
    func cleanExit() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        #expect(await journal.loadForRecovery(now: Self.start) == RecoveryDecision.none)
        await journal.markLaunched(now: Self.start)
        journal.record(journalState())
        await journal.flush()
        await journal.markCleanExit()
        #expect(await journal.loadForRecovery(now: Self.start.addingTimeInterval(300)) == RecoveryDecision.none)
    }

    @Test("Phiên trước: chưa chạy là nil; đang chạy là chưa thoát sạch; thoát rồi là sạch (TR.4)")
    func previousSession() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        #expect(await journal.previousSession() == nil)
        await journal.markLaunched(now: Self.start)
        let running = await journal.previousSession()
        #expect(running == ShowJournal.PreviousSession(launchedAt: Self.start, cleanExit: false))
        await journal.markCleanExit()
        #expect(await journal.previousSession()?.cleanExit == true)
    }

    @Test("Thoát không sạch 5 phút trước: khôi phục; 13 giờ trước: không")
    func uncleanExit() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        await journal.markLaunched(now: Self.start)
        journal.record(journalState(slide: 4))
        await journal.flush()
        let restored = await journal.loadForRecovery(now: Self.start.addingTimeInterval(300))
        guard case .restore(let snapshot) = restored else {
            Issue.record("mong đợi khôi phục, nhận \(restored)")
            return
        }
        #expect(snapshot.live?.slideIndex == 4)
        #expect(await journal.loadForRecovery(now: Self.start.addingTimeInterval(13 * 3_600)) == RecoveryDecision.none)
    }

    @Test("Đồng hồ máy lùi: ảnh chụp ở tương lai gần vẫn khôi phục")
    func clockWentBack() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        await journal.markLaunched(now: Self.start)
        journal.record(journalState(slide: 2))
        await journal.flush()
        let decision = await journal.loadForRecovery(now: Self.start.addingTimeInterval(-3_600))
        guard case .restore = decision else {
            Issue.record("mong đợi khôi phục, nhận \(decision)")
            return
        }
    }

    @Test("Hai lần thoát không sạch trong 60 giây: lần mở thứ ba vào chế độ an toàn")
    func crashLoop() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        await journal.markLaunched(now: Self.start)
        journal.record(journalState(slide: 2))
        await journal.flush()
        // Crash lần 1, mở lại sau 10 giây: khôi phục.
        let second = Self.start.addingTimeInterval(10)
        guard case .restore = await journal.loadForRecovery(now: second) else {
            Issue.record("lần mở thứ hai phải khôi phục")
            return
        }
        await journal.markLaunched(now: second)
        // Crash lần 2, mở lại sau 20 giây nữa: chế độ an toàn, vẫn kèm ảnh chụp để người trực tự khôi phục.
        let third = second.addingTimeInterval(20)
        let decision = await journal.loadForRecovery(now: third)
        guard case .safeMode(let snapshot) = decision else {
            Issue.record("mong đợi chế độ an toàn, nhận \(decision)")
            return
        }
        #expect(snapshot?.live?.slideIndex == 2)
        // Mở lại sau hơn một phút: hết vòng lặp crash, khôi phục bình thường.
        await journal.markLaunched(now: third)
        guard case .restore = await journal.loadForRecovery(now: third.addingTimeInterval(120)) else {
            Issue.record("sau một phút phải khôi phục lại")
            return
        }
    }

    @Test("session.json hỏng: mở bình thường, không sập")
    func brokenSession() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        try Data("{\"launchedAt\":".utf8).write(to: directory.url.appendingPathComponent(ShowJournal.sessionName))
        #expect(await journal.loadForRecovery(now: Self.start) == RecoveryDecision.none)
        await journal.markLaunched(now: Self.start)
        #expect(await journal.loadForRecovery(now: Self.start) == RecoveryDecision.none)
    }

    @Test("Không ghi được (thư mục là một tệp): lệnh vẫn có tác dụng, đúng một cảnh báo")
    @MainActor func writeFailure() async throws {
        let directory = try TemporaryDirectory()
        let blocked = directory.url.appendingPathComponent("not-a-directory")
        try Data("x".utf8).write(to: blocked)
        let journal = ShowJournal(directory: blocked, appBuild: "test", timing: Self.fast)
        let controller = journalController(journal)
        #expect(controller.send(.setLocked(true)) == .applied)
        await journal.flush()
        #expect(controller.send(.setLocked(false)) == .applied)
        await journal.flush()
        #expect(controller.send(.setLocked(true)) == .applied)
        await journal.flush()
        #expect(await journal.warningCount == 1)
        var first: ShowJournalWarning?
        for await warning in journal.warnings {
            first = warning
            break
        }
        guard case .writeFailed? = first else {
            Issue.record("thiếu cảnh báo ghi lỗi")
            return
        }
        #expect(await journal.writeCount == 0)
    }

    @Test("Bộ điều khiển thật ghi qua sổ: mở lại đọc ra đúng trạng thái")
    @MainActor func controllerIntegration() async throws {
        let directory = try TemporaryDirectory()
        let journal = makeJournal(directory.url)
        let controller = journalController(journal)
        controller.send(.setLocked(true))
        controller.send(.setCaptionsVisible(.broadcast, true))
        await journal.flush()
        let snapshot = try #require(await journal.latestSnapshot())
        #expect(snapshot.isLocked)
        #expect(snapshot.captionsVisible == [.broadcast])
    }
}

@Suite("Sổ trạng thái: 20 lệnh cuối cho uncleanExit (TR.4)")
struct ShowJournalCommandsTests {
    static let fast = ShowJournal.Timing(
        coalesce: .milliseconds(5), minInterval: .milliseconds(10), audioRefresh: .milliseconds(20))

    @Test("Ghi kèm ảnh chụp; lần mở sau đọc lại đúng thứ tự, tối đa 20, kể cả khi ảnh chụp không đổi")
    func roundTrip() async throws {
        let directory = try TemporaryDirectory()
        let crumbs = CommandBreadcrumbs()
        let journal = ShowJournal(
            directory: directory.url, appBuild: "test", timing: Self.fast, commandNames: { crumbs.names() })
        crumbs.record(.next)
        journal.record(journalState(slide: 1))
        await journal.flush()
        // Ảnh chụp không đổi nhưng có lệnh mới: danh sách vẫn cập nhật.
        for _ in 0..<25 {
            crumbs.record(.previous)
        }
        crumbs.record(.next)
        journal.record(journalState(slide: 1))
        await journal.flush()
        #expect(await journal.writeCount == 1)

        let reopened = ShowJournal(directory: directory.url, appBuild: "test")
        let names = await reopened.lastCommands()
        #expect(names.count == 20)
        #expect(names.last == "next")
        #expect(names.first == "previous")
    }

    @Test("Không có nguồn lệnh: không tạo commands.json; tệp thiếu hay hỏng thì rỗng")
    func missingOrBroken() async throws {
        let directory = try TemporaryDirectory()
        let journal = ShowJournal(directory: directory.url, appBuild: "test", timing: Self.fast)
        journal.record(journalState(slide: 1))
        await journal.flush()
        let url = directory.url.appendingPathComponent(ShowJournal.commandsName)
        #expect(!fileExists(url))
        #expect(await journal.lastCommands().isEmpty)
        try Data("{hỏng".utf8).write(to: url)
        #expect(await journal.lastCommands().isEmpty)
    }

    @Test("Tệp bị sửa tay mang nội dung lạ: chỉ giữ tên loại lệnh hợp lệ")
    func rejectsForeignNames() async throws {
        let directory = try TemporaryDirectory()
        let file = ShowJournal.CommandsFile(
            savedAt: Date(timeIntervalSince1970: 0),
            names: ["goLive", "Lời bài hát", "/Users/x/a.mov", String(repeating: "a", count: 80), "clearLayer"])
        let data = try JSONEncoder().encode(file)
        try FileManager.default.createDirectory(at: directory.url, withIntermediateDirectories: true)
        try data.write(to: directory.url.appendingPathComponent(ShowJournal.commandsName))
        let journal = ShowJournal(directory: directory.url, appBuild: "test")
        #expect(await journal.lastCommands() == ["goLive", "clearLayer"])
    }
}
