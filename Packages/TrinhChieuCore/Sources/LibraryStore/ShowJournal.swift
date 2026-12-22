import CoreModel
import Foundation

/// Quyết định lúc mở ứng dụng (TR.2).
public enum RecoveryDecision: Sendable, Equatable {
    /// Lần trước thoát sạch, chưa từng chạy, không có ảnh chụp đọc được, hoặc ảnh chụp quá cũ: mở màn trống.
    case none
    /// Lần trước thoát không sạch: mở lại đúng buổi nhóm.
    case restore(ShowSnapshot)
    /// Hai lần thoát không sạch trong 60 giây: không khôi phục lớp nào, người trực tự bấm "Khôi phục buổi nhóm".
    case safeMode(ShowSnapshot?)
}

/// Cảnh báo của sổ trạng thái, để tầng App đưa vào trung tâm cảnh báo.
public enum ShowJournalWarning: Sendable, Equatable {
    /// Không ghi được ảnh chụp (đĩa đầy, mất quyền). Báo một lần cho mỗi chuỗi lỗi liên tiếp.
    case writeFailed(String)
}

/// Sổ trạng thái buổi nhóm (TR.2): giữ ảnh chụp mới nhất trên đĩa để mở lại sau crash, và dấu thoát sạch.
///
/// Thư mục chứa `show.json` (ảnh chụp mới nhất), `show.prev.json` (bản trước), `session.json` (dấu thoát) và
/// `commands.json` (tên loại 20 lệnh gần nhất, cho bản ghi `uncleanExit` của TR.4). `record`
/// trả về ngay trên luồng gọi; actor gộp các lần gọi rồi ghi nguyên tử ở nền. Lỗi ghi không bao giờ chặn trình
/// chiếu: nuốt lỗi và báo qua ``warnings``.
public actor ShowJournal: ShowJournaling {
    public static let snapshotName = "show.json"
    public static let previousName = "show.prev.json"
    public static let sessionName = "session.json"
    /// Tên loại các lệnh gần nhất lúc ghi ảnh chụp (TR.4): lần mở sau ghi vào bản ghi `uncleanExit`.
    public static let commandsName = "commands.json"

    /// Ảnh chụp cũ hơn thì không khôi phục (buổi nhóm tuần trước không tự hiện lại).
    public static let maxSnapshotAge: TimeInterval = 12 * 60 * 60
    /// Hai lần thoát không sạch trong khoảng này thì vào chế độ an toàn.
    public static let crashLoopWindow: TimeInterval = 60
    /// Số mốc thoát không sạch giữ trong `session.json`.
    public static let maxUncleanExits = 5

    /// Cách ghi: chờ gộp sau lần `record` đầu, khoảng tối thiểu giữa hai lần ghi, và khoảng ghi lại khi nhạc đang phát.
    public struct Timing: Sendable {
        public var coalesce: Duration
        public var minInterval: Duration
        public var audioRefresh: Duration

        public init(
            coalesce: Duration = .milliseconds(100), minInterval: Duration = .milliseconds(400),
            audioRefresh: Duration = .seconds(2)
        ) {
            self.coalesce = coalesce
            self.minInterval = minInterval
            self.audioRefresh = audioRefresh
        }
    }

    /// Ô chờ ghi: trạng thái mới nhất và đã có lượt ghi đang hẹn chưa.
    private struct Pending {
        var state: ShowState?
        var scheduled = false
    }

    public nonisolated let directory: URL
    public nonisolated let warnings: AsyncStream<ShowJournalWarning>
    private nonisolated let appBuild: String
    private nonisolated let timing: Timing
    private nonisolated let now: @Sendable () -> Date
    /// Nguồn tên loại lệnh gần nhất (``CoreModel/CommandBreadcrumbs/names()``), `nil` thì không ghi `commands.json`.
    private nonisolated let commandNames: (@Sendable () -> [String])?
    private var lastCommandNames: [String]?
    private nonisolated let pending = LockedValue(Pending())
    private let warningContinuation: AsyncStream<ShowJournalWarning>.Continuation

    private var lastWritten: ShowSnapshot?
    private var lastWriteAt: ContinuousClock.Instant?
    private var failing = false
    /// Số lần ghi `show.json` thành công, cho test.
    public private(set) var writeCount = 0
    /// Số cảnh báo đã phát, cho test.
    public private(set) var warningCount = 0

    public init(
        directory: URL, appBuild: String, timing: Timing = Timing(), now: @escaping @Sendable () -> Date = { Date() },
        commandNames: (@Sendable () -> [String])? = nil
    ) {
        self.directory = directory
        self.commandNames = commandNames
        self.appBuild = appBuild
        self.timing = timing
        self.now = now
        let (stream, continuation) = AsyncStream<ShowJournalWarning>.makeStream(bufferingPolicy: .bufferingNewest(8))
        warnings = stream
        warningContinuation = continuation
    }

    deinit {
        warningContinuation.finish()
    }

    private nonisolated var snapshotURL: URL { directory.appendingPathComponent(Self.snapshotName) }
    private nonisolated var previousURL: URL { directory.appendingPathComponent(Self.previousName) }
    private nonisolated var sessionURL: URL { directory.appendingPathComponent(Self.sessionName) }
    private nonisolated var commandsURL: URL { directory.appendingPathComponent(Self.commandsName) }

    // MARK: - Ghi

    /// Nhận trạng thái mới nhất. Trả về ngay: chỉ đặt vào ô chờ (đè ô cũ) và hẹn một lượt ghi nếu chưa có.
    public nonisolated func record(_ state: ShowState) {
        let schedule = pending.withLock { slot -> Bool in
            slot.state = state
            guard !slot.scheduled else {
                return false
            }
            slot.scheduled = true
            return true
        }
        if schedule {
            Task { await self.drain() }
        }
    }

    /// Ghi ngay trạng thái đang chờ (nếu có). Gọi trước khi thoát.
    public func flush() {
        let state = pending.withLock { slot -> ShowState? in
            defer { slot.state = nil }
            return slot.state
        }
        if let state {
            write(state)
        }
    }

    private func drain() async {
        var delay = timing.coalesce
        if let lastWriteAt {
            let earliest = lastWriteAt.advanced(by: timing.minInterval)
            delay = max(delay, ContinuousClock.now.duration(to: earliest))
        }
        try? await Task.sleep(for: delay)
        let state = pending.withLock { slot -> ShowState? in
            defer {
                slot.state = nil
                slot.scheduled = false
            }
            return slot.state
        }
        if let state {
            write(state)
        }
    }

    private func write(_ state: ShowState) {
        // Trước phép so ảnh chụp: lệnh không đổi trạng thái (bấm lại trang đang chiếu) vẫn vào danh sách.
        writeCommands()
        let snapshot = ShowSnapshot(state: state, savedAt: now(), appBuild: appBuild)
        if let lastWritten, lastWritten.sameContent(as: snapshot) {
            guard snapshot.hasRunningAudio, let lastWriteAt,
                lastWriteAt.duration(to: .now) >= timing.audioRefresh
            else {
                return
            }
        }
        do {
            let data = try snapshot.encoded()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: snapshotURL.path) {
                // Giữ bản trước: `show.json` hỏng thì còn `show.prev.json`.
                try AtomicFile.rename(snapshotURL, to: previousURL)
            }
            try AtomicFile.write(data, to: snapshotURL)
            lastWritten = snapshot
            lastWriteAt = .now
            writeCount += 1
            failing = false
        } catch {
            // Lỗi ghi không chặn trình chiếu; lần ghi sau thử lại.
            lastWriteAt = .now
            warn(error)
        }
    }

    /// Ghi `commands.json` khi danh sách đổi. Chỉ tên loại lệnh (`next`, `goLive`), không tham số (riêng tư, TR.4).
    /// Lỗi ghi chỉ báo qua ``warnings`` như ảnh chụp.
    private func writeCommands() {
        guard let commandNames else {
            return
        }
        let names = Array(commandNames().suffix(Self.maxCommandNames))
        guard names != lastCommandNames else {
            return
        }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(CommandsFile(savedAt: now(), names: names))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try AtomicFile.write(data, to: commandsURL)
            lastCommandNames = names
        } catch {
            warn(error)
        }
    }

    /// Số tên lệnh tối đa giữ trong `commands.json`.
    public static let maxCommandNames = 20

    struct CommandsFile: Codable, Equatable {
        var savedAt: Date
        var names: [String]
    }

    /// Tên loại các lệnh gần nhất lần chạy trước còn ghi được, cũ nhất trước. Gọi lúc mở, **trước** khi phiên này ghi
    /// ảnh chụp đầu tiên. Tệp thiếu hay hỏng thì rỗng; tên lạ (quá dài, có ký tự ngoài chữ và số) bị bỏ, để tệp bị sửa
    /// tay không đưa được nội dung lạ vào nhật ký sự cố.
    public func lastCommands() -> [String] {
        guard let data = try? Data(contentsOf: commandsURL),
            let file = try? JSONDecoder().decode(CommandsFile.self, from: data)
        else {
            return []
        }
        return Array(file.names.filter(Self.isCommandName).suffix(Self.maxCommandNames))
    }

    static func isCommandName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 64 else {
            return false
        }
        return name.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
        }
    }

    private func warn(_ error: any Error) {
        guard !failing else {
            return
        }
        failing = true
        warningCount += 1
        warningContinuation.yield(.writeFailed(error.localizedDescription))
    }

    // MARK: - Đọc khi mở

    /// Ảnh chụp mới nhất đọc được: `show.json`, hỏng thì `show.prev.json`.
    public func latestSnapshot() -> ShowSnapshot? {
        for url in [snapshotURL, previousURL] {
            if let data = try? Data(contentsOf: url), let snapshot = ShowSnapshot.decode(data) {
                return snapshot
            }
        }
        return nil
    }

    /// Quyết định lúc mở, gọi **trước** ``markLaunched(now:)``. Không ghi gì.
    public func loadForRecovery(now: Date) -> RecoveryDecision {
        guard let session = readSession(), !session.cleanExit else {
            return .none
        }
        let snapshot = latestSnapshot()
        // Lần mở này cũng là một lần phát hiện thoát không sạch.
        let recent = session.uncleanExits.filter { abs(now.timeIntervalSince($0)) <= Self.crashLoopWindow }
        if recent.count + 1 >= 2 {
            return .safeMode(snapshot)
        }
        // Đồng hồ máy lùi (giờ ảnh chụp ở tương lai) vẫn khôi phục nếu trong khoảng: ảnh chụp vừa ghi trước khi
        // chỉnh giờ.
        guard let snapshot, abs(now.timeIntervalSince(snapshot.savedAt)) <= Self.maxSnapshotAge else {
            return .none
        }
        return .restore(snapshot)
    }

    /// Phiên trước, đọc **trước** ``markLaunched(now:)``: lúc mở và có thoát sạch không. `nil` khi chưa từng chạy hoặc
    /// `session.json` hỏng. Không ghi gì. Nhật ký sự cố (TR.4) dùng để ghi `uncleanExit` cả khi không khôi phục được.
    public func previousSession() -> PreviousSession? {
        readSession().map { PreviousSession(launchedAt: $0.launchedAt, cleanExit: $0.cleanExit) }
    }

    /// Bắt đầu một phiên: lần trước thoát không sạch thì ghi thêm mốc `now`; đặt `cleanExit = false`.
    public func markLaunched(now: Date) {
        var exits: [Date] = []
        if let previous = readSession() {
            exits = previous.uncleanExits
            if !previous.cleanExit {
                exits.append(now)
            }
        }
        let recent = Array(exits.suffix(Self.maxUncleanExits))
        writeSession(Session(launchedAt: now, cleanExit: false, uncleanExits: recent))
    }

    /// Thoát bình thường: lần mở sau không khôi phục.
    public func markCleanExit() {
        guard var session = readSession() else {
            writeSession(Session(launchedAt: now(), cleanExit: true, uncleanExits: []))
            return
        }
        session.cleanExit = true
        writeSession(session)
    }

    // MARK: - Dấu thoát

    /// Phiên chạy trước, xem ``previousSession()``.
    public struct PreviousSession: Sendable, Equatable {
        public var launchedAt: Date
        public var cleanExit: Bool

        public init(launchedAt: Date, cleanExit: Bool) {
            self.launchedAt = launchedAt
            self.cleanExit = cleanExit
        }
    }

    struct Session: Codable, Equatable {
        var launchedAt: Date
        var cleanExit: Bool
        var uncleanExits: [Date]
    }

    private func readSession() -> Session? {
        guard let data = try? Data(contentsOf: sessionURL) else {
            return nil
        }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    private func writeSession(_ session: Session) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(session)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try AtomicFile.write(data, to: sessionURL)
        } catch {
            warn(error)
        }
    }
}
