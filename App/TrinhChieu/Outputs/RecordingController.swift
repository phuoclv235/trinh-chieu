import AppKit
import CoreMedia
import CoreModel
import Foundation
import LiveCaption
import Observation
import Recording
import RenderEngine
import os

/// Ghi hình một đầu ra kèm tiếng (TG.1 PR 2): chạy ``RecordingMachine``, gắn đầu ra bề mặt `recording` chỉ khi đang
/// ghi, mở bộ ghi ``MovieRecorder`` và bộ thu tiếng riêng ``RecordingAudioCapture``, ghi sổ ghi dở để báo sau khi sập,
/// đọc chỗ trống mỗi 10 giây, ghi tệp mốc chương khi dừng.
///
/// Trạng thái ghi nằm ngoài `ShowState` (việc của máy, không phải của buổi chiếu). Độ bền: mọi lỗi của bộ ghi chỉ dừng
/// bản ghi hoặc đổi sang thư mục dự phòng; vòng dựng hình của đầu ra chính không bao giờ chờ bộ ghi.
@MainActor @Observable final class RecordingController {
    static let outputID = OutputID("recording")

    /// Pha hiện tại của máy trạng thái (giao diện đọc).
    private(set) var phase: RecordingMachine.Phase = .idle
    /// Cảnh báo đang hiện (sắp đầy, đã chuyển ổ, không có tiếng).
    private(set) var warning: RecordingMachine.Warning?
    /// Lúc bắt đầu phần đầu của lần ghi này (để hiện thời lượng).
    private(set) var startedAt: Date?
    /// Tệp đang ghi (phần mới nhất).
    private(set) var currentURL: URL?
    /// Các tệp của lần ghi gần nhất (để "Hiện trong Finder").
    private(set) var parts: [URL] = []
    /// Lý do không bắt đầu được hay đã dừng vì lỗi.
    private(set) var lastError: String?
    /// Phút ghi còn lại theo chỗ trống của thư mục đang ghi.
    private(set) var minutesLeft: Int?
    /// Khung đã ghi và khung bỏ của cả bản ghi (cộng các phần), đọc mỗi giây khi đang ghi.
    private(set) var frameStats = RecordingStats()
    /// Tệp của lần ghi trước chưa kết thúc đúng cách (đọc từ sổ ghi dở lúc mở app).
    private(set) var unfinishedFiles: [String] = []
    /// Lúc dừng vì lỗi và thời lượng đã ghi tới lúc đó (bảng chi tiết: "Đã dừng ghi lúc 10:05").
    private(set) var failedAt: Date?
    private(set) var failedDuration: TimeInterval = 0
    /// Lần ghi do hành động Bắt đầu ghi hình mở (TG.2); `nil` khi ghi tay hay không ghi.
    private(set) var autoRun: AutoRecordingRun?
    /// Dải báo của tự ghi: còn ít phút tới trần, đã chạm trần, vẫn ghi sau khi đóng chương trình.
    private(set) var autoNotice: AutoRecordingNotice?
    /// Tra tên mục theo mã (TG.2: "Bắt đầu ở mục …"). App đặt.
    @ObservationIgnored var itemTitle: (UUID) -> String? = { _ in nil }
    /// Chương trình đang mở: đổi chương trình khi đang tự ghi thì hiện dải "Vẫn đang ghi hình".
    @ObservationIgnored var activePlanID: () -> UUID? = { nil }
    /// Mục phía sau có hành động Dừng ghi hình (tính từ mục đã cho); `nil` khi chưa có.
    @ObservationIgnored var stopItemTitle: (UUID?) -> String? = { _ in nil }

    var isActive: Bool { machine.isActive }
    var isRecording: Bool {
        if case .recording = phase { return true }
        return false
    }

    @ObservationIgnored private var machine = RecordingMachine()
    @ObservationIgnored private var actionGuard = RecordingActionGuard()
    @ObservationIgnored private weak var engine: RenderEngine?
    @ObservationIgnored private var settings: () -> RecordingSettings = { RecordingSettings() }
    @ObservationIgnored private var audioRoute: () -> (uid: String, firstChannel: Int)? = { nil }
    @ObservationIgnored private var planTitle: () -> String? = { nil }
    @ObservationIgnored private var currentItem: () -> (title: String, index: Int)? = { nil }
    @ObservationIgnored private var recorder: MovieRecorder?
    /// Khung của các phần đã đóng trong bản ghi đang chạy.
    @ObservationIgnored private var closedStats = RecordingStats()
    @ObservationIgnored private let audio = RecordingAudioCapture()
    @ObservationIgnored private var session: RecordingSession?
    @ObservationIgnored private var chapters = RecordingChapterLog()
    /// Lúc phần ghi hiện tại bắt đầu (giờ máy): mốc 0 của phụ đề `.srt` đi kèm.
    @ObservationIgnored private var partStartedAt: Date?
    @ObservationIgnored private var lastItemTitle: String?
    @ObservationIgnored private var deadlineTask: Task<Void, Never>?
    @ObservationIgnored private var watchTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(.rec, "Recording")

    /// Gắn lõi dựng hình và các nguồn đọc cài đặt; đọc sổ ghi dở của lần trước.
    func start(
        engine: RenderEngine, settings: @escaping () -> RecordingSettings,
        audioRoute: @escaping () -> (uid: String, firstChannel: Int)?, planTitle: @escaping () -> String?,
        currentItem: @escaping () -> (title: String, index: Int)?
    ) {
        self.engine = engine
        self.settings = settings
        self.audioRoute = audioRoute
        self.planTitle = planTitle
        self.currentItem = currentItem
        let data = try? Data(contentsOf: Self.journalURL)
        unfinishedFiles = RecordingRecovery.unfinished(journal: data) { FileManager.default.fileExists(atPath: $0) }
        if !unfinishedFiles.isEmpty {
            logger.notice("Lần ghi trước chưa kết thúc đúng cách: \(self.unfinishedFiles.count) tệp")
        }
        try? FileManager.default.removeItem(at: Self.journalURL)
    }

    /// Bỏ dải báo sau khi sập.
    func dismissUnfinished() {
        unfinishedFiles = []
    }

    // MARK: - Bắt đầu, dừng

    /// Bắt đầu ghi do người điều khiển bấm (đang ghi thì không làm gì). Hành động Dừng ghi hình không dừng bản này.
    func startRecording() {
        beginRecording()
        if machine.isActive { actionGuard.manualStarted() }
    }

    /// Mở bản ghi (đang ghi thì không làm gì). Kiểm thư mục và chỗ trống trước khi mở.
    private func beginRecording() {
        guard !machine.isActive else { return }
        lastError = nil
        failedAt = nil
        closedStats = RecordingStats()
        frameStats = RecordingStats()
        let settings = settings()
        guard
            let folder = Self.prepareFolder(Self.folder(for: settings, fallback: false))
                ?? Self.prepareFolder(Self.defaultFolder)
        else {
            lastError = String(localized: "Không ghi được vào thư mục ghi hình nào. Kiểm lại Cài đặt › Ghi hình.")
            perform(machine.handle(.noFolder, now: Self.now()))
            return
        }
        if let free = Self.freeBytes(at: folder),
            case .full = RecordingSpaceGuard.level(freeBytes: free, settings: settings)
        {
            lastError = String(localized: "Ổ ghi còn dưới 2 GB. Chọn thư mục ở ổ khác hoặc dọn bớt rồi bấm Ghi lại.")
            return
        }
        parts = []
        chapters = RecordingChapterLog()
        lastItemTitle = nil
        startedAt = Date()
        session = RecordingSession(startedAt: Date(), appVersion: Self.appVersion)
        perform(machine.handle(.userStart, now: Self.now()))
    }

    /// Dừng ghi (đóng tệp sạch).
    func stopRecording() {
        perform(machine.handle(.userStop, now: Self.now()))
    }

    func toggle() {
        machine.isActive ? stopRecording() : startRecording()
    }

    /// Thoát app khi đang ghi: đóng tệp trong thời hạn rồi mới trả lời.
    func stopForQuit() async {
        guard machine.isActive else { return }
        stopRecording()
        let deadline = Date().addingTimeInterval(RecordingMachine.stopTimeoutSeconds)
        while machine.isActive, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: - Làm theo máy trạng thái

    private func perform(_ actions: [RecordingMachine.Action]) {
        phase = machine.phase
        for action in actions {
            switch action {
            case .openPart(let part, let fallback):
                openPart(part, fallback: fallback)
            case .closePart:
                closePart()
            case .writeJournal:
                writeJournal()
            case .clearJournal:
                try? FileManager.default.removeItem(at: Self.journalURL)
            case .warn(let warning):
                self.warning = warning
            case .clearWarning:
                warning = nil
            }
        }
        if case .failed(let failure) = machine.phase {
            if lastError == nil { lastError = Self.describe(failure) }
            if failedAt == nil {
                failedAt = Date()
                failedDuration = startedAt.map { Date().timeIntervalSince($0) } ?? 0
            }
        }
        scheduleDeadline()
        updateWatch()
        if !machine.isActive { autoEnded() }
    }

    private func openPart(_ part: Int, fallback: Bool) {
        let settings = settings()
        guard let engine,
            let folder = Self.prepareFolder(Self.folder(for: settings, fallback: fallback))
        else {
            perform(machine.handle(.writerFailed, now: Self.now()))
            return
        }
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let name = RecordingFileNamer.name(
            start: startedAt ?? Date(), timeZone: .current, planTitle: planTitle(), part: part, existing: existing)
        let url = folder.appendingPathComponent(name)
        let route = settings.recordsAudio ? audioRoute() : nil
        let recorder: MovieRecorder
        do {
            recorder = try MovieRecorder(config: .init(url: url, settings: settings, audio: route != nil))
        } catch {
            logger.error("Không tạo được bộ ghi: \(String(describing: error), privacy: .public)")
            perform(machine.handle(.writerFailed, now: Self.now()))
            return
        }
        recorder.onFailure = { [weak self] _ in
            Task { @MainActor in self?.recorderFailed(recorder) }
        }
        self.recorder = recorder
        Task { [self] in
            do {
                try await recorder.start()
            } catch {
                logger.error("Không mở được tệp ghi: \(String(describing: error), privacy: .public)")
                guard self.recorder === recorder else { return }
                perform(machine.handle(.writerFailed, now: Self.now()))
                return
            }
            guard self.recorder === recorder else {
                _ = await recorder.finish(timeout: 2)
                return
            }
            attachSurface(engine: engine, recorder: recorder, settings: settings)
            if let route {
                audio.start(uid: route.uid, firstChannel: route.firstChannel) { [weak recorder] samples, frames, time in
                    recorder?.appendAudio(samples, frames: frames, hostTime: time)
                }
            }
            currentURL = url
            isOnFallback = fallback
            parts.append(url)
            session?.parts.append(url.path)
            chapters.beginPart(at: Self.now())
            partStartedAt = Date()
            if let item = currentItem() { chapters.itemChanged(title: item.title, index: item.index, at: Self.now()) }
            perform(machine.handle(.writerStarted, now: Self.now()))
            if route == nil, settings.recordsAudio {
                warning = .noAudio
            }
        }
    }

    private func attachSurface(engine: RenderEngine, recorder: MovieRecorder, settings: RecordingSettings) {
        let role: OutputRole = settings.target == .program ? .program : .broadcast
        do {
            try engine.attachSurfaceOutput(
                id: Self.outputID, role: role, pixelSize: RecordingSettings.pixelSize,
                frameRate: Float(settings.frameRate)
            ) { [weak recorder] buffer, time in
                recorder?.appendVideo(buffer, time: time)
            }
            engine.setSurfaceOutputActive(Self.outputID, true)
        } catch {
            logger.error("Không gắn được đầu ra ghi: \(String(describing: error), privacy: .public)")
        }
    }

    private func closePart() {
        engine?.detachOutput(Self.outputID)
        audio.stop()
        guard let recorder else {
            perform(machine.handle(.writerFinished, now: Self.now()))
            return
        }
        self.recorder = nil
        let partIndex = max(0, parts.count - 1)
        let text = chapters.render(part: partIndex)
        let url = recorder.config.url
        let partStart = partStartedAt
        partStartedAt = nil
        let stats = recorder.stats
        closedStats = closedStats + stats
        frameStats = closedStats
        Task { [self] in
            let ok = await recorder.finish()
            logger.info(
                "Đóng phần ghi: \(ok ? "sạch" : "quá hạn hoặc lỗi", privacy: .public), \(stats.framesWritten) khung, bỏ \(stats.framesDropped)"
            )
            Self.writeChapters(text, next: url, logger: logger)
            if let partStart {
                let logger = logger
                let end = Date()
                Task.detached(priority: .utility) {
                    Self.writeSubtitles(next: url, start: partStart, end: end, logger: logger)
                }
            }
            if case .stopping = machine.phase {
                perform(machine.handle(.writerFinished, now: Self.now()))
            }
        }
    }

    private func recorderFailed(_ failed: MovieRecorder) {
        guard recorder === failed else { return }
        perform(machine.handle(.writerFailed, now: Self.now()))
    }

    private func writeJournal() {
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        do {
            try FileManager.default.createDirectory(
                at: Self.journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: Self.journalURL, options: .atomic)
        } catch {
            logger.error("Không ghi được sổ ghi dở: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Hẹn giờ

    private func scheduleDeadline() {
        deadlineTask?.cancel()
        guard let deadline = machine.nextDeadline else {
            deadlineTask = nil
            return
        }
        let delay = max(0.05, deadline - Self.now())
        deadlineTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.perform(self.machine.handle(.tick, now: Self.now()))
        }
    }

    /// Đang ghi: mỗi giây theo dõi mục chương trình (mốc chương), mỗi 10 giây đọc chỗ trống, kiểm có tiếng.
    private func updateWatch() {
        guard machine.isActive else {
            watchTask?.cancel()
            watchTask = nil
            minutesLeft = nil
            return
        }
        guard watchTask == nil else { return }
        watchTask = Task { [weak self] in
            var second = 0
            while !Task.isCancelled {
                self?.watchItem()
                self?.tickAuto()
                self?.refreshFrameStats()
                if second % 10 == 0 { self?.checkSpace() }
                if second % 5 == 4 { self?.checkAudio() }
                second += 1
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func watchItem() {
        guard isRecording, let item = currentItem(), item.title != lastItemTitle else { return }
        lastItemTitle = item.title
        chapters.itemChanged(title: item.title, index: item.index, at: Self.now())
    }

    private func refreshFrameStats() {
        let next = closedStats + (recorder?.stats ?? RecordingStats())
        if next != frameStats { frameStats = next }
    }

    private func checkSpace() {
        guard let url = currentURL, let free = Self.freeBytes(at: url.deletingLastPathComponent()) else { return }
        let settings = settings()
        minutesLeft = RecordingSpaceGuard.minutesLeft(freeBytes: free, settings: settings)
        perform(machine.handle(.space(RecordingSpaceGuard.level(freeBytes: free, settings: settings)), now: Self.now()))
    }

    private func checkAudio() {
        guard isRecording, settings().recordsAudio else { return }
        let silent = !audio.isReceiving
        if silent, warning == nil {
            warning = .noAudio
        } else if !silent, warning == .noAudio {
            warning = nil
        }
    }

    // MARK: - Cho giao diện

    var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    /// Đang ghi vào thư mục dự phòng (ổ chọn bị rút hay lỗi).
    private(set) var isOnFallback = false

    /// Thư mục, ổ, chỗ trống, tên tệp sẽ ghi: bảng chi tiết lúc chưa ghi và Cài đặt › Ghi hình.
    func prospect() -> RecordingProspect {
        let settings = settings()
        let folder = currentURL?.deletingLastPathComponent() ?? Self.folder(for: settings, fallback: false)
        let probe = FileManager.default.fileExists(atPath: folder.path) ? folder : folder.deletingLastPathComponent()
        let free = Self.freeBytes(at: probe)
        let volume = (try? probe.resourceValues(forKeys: [.volumeLocalizedNameKey]))?.volumeLocalizedName
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let name =
            currentURL?.lastPathComponent
            ?? RecordingFileNamer.name(
                start: Date(), timeZone: .current, planTitle: planTitle(), part: 1, existing: existing)
        return RecordingProspect(
            folder: folder, volume: volume, freeBytes: free,
            minutesLeft: free.map { RecordingSpaceGuard.minutesLeft(freeBytes: $0, settings: settings) },
            fileName: name, settings: settings, audioDescription: audioDescription())
    }

    /// "Wing · kênh 25–26", "Không ghi tiếng", "Chưa chọn thiết bị tiếng".
    private func audioDescription() -> String {
        guard settings().recordsAudio else { return String(localized: "Không ghi tiếng") }
        guard let route = audioRoute() else { return String(localized: "Chưa chọn thiết bị tiếng") }
        let name =
            AudioDevices.deviceID(forUniqueID: route.uid).flatMap(AudioDevices.name(of:))
            ?? String(localized: "Thiết bị đang không cắm")
        return UIText.s("%@ · kênh %@", "\(name)", "\(ChannelPair(first: route.firstChannel).title)")
    }

    /// Hiện các tệp của lần ghi gần nhất (hoặc thư mục ghi) trong Finder.
    func revealInFinder(_ files: [URL]? = nil) {
        let urls = (files ?? parts).filter { FileManager.default.fileExists(atPath: $0.path) }
        if urls.isEmpty {
            NSWorkspace.shared.open(prospect().folder)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    // MARK: - Tiện ích

    static func now() -> Double {
        CMClockGetTime(CMClockGetHostTimeClock()).seconds
    }

    static var defaultFolder: URL {
        let movies =
            FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Movies")
        return movies.appendingPathComponent("TrinhChieu", isDirectory: true)
    }

    static func folder(for settings: RecordingSettings, fallback: Bool) -> URL {
        guard !fallback, let path = settings.folderPath else { return defaultFolder }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    /// Tạo thư mục nếu chưa có; `nil` khi không tạo hay không ghi được.
    static func prepareFolder(_ url: URL) -> URL? {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        return FileManager.default.isWritableFile(atPath: url.path) ? url : nil
    }

    static func freeBytes(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    static var journalURL: URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let bundle = Bundle.main.bundleIdentifier ?? "TrinhChieu"
        return support.appendingPathComponent(bundle, isDirectory: true)
            .appendingPathComponent(RecordingSession.fileName)
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    static func describe(_ failure: RecordingMachine.Failure) -> String {
        switch failure {
        case .noFolder: String(localized: "Không ghi được vào thư mục ghi hình nào.")
        case .diskFull:
            String(localized: "Ổ ghi còn dưới 2 GB nên Hệ thống đã dừng ghi sạch. Phần đã ghi vẫn xem được.")
        case .writerFailed:
            String(localized: "Bộ ghi lỗi ở cả thư mục dự phòng nên đã dừng. Buổi chiếu không bị ảnh hưởng.")
        case .startTimedOut: String(localized: "Mở tệp ghi quá lâu nên đã dừng. Bấm Ghi để thử lại.")
        }
    }

    /// `<tên bản ghi>.vi.srt`, `.en.srt` cạnh tệp `.mov` (TG.1 + TA.3): lời gốc và bản dịch của các lần phiên dịch
    /// chạy trong lúc ghi phần này, đọc từ Bản chép buổi nhóm (`.jsonl`, chỉ có khi bật "Lưu lời buổi nhóm"). Chạy ở
    /// nền; tệp lớn quá 64 MB bị bỏ; lỗi chỉ ghi nhật ký.
    nonisolated static func writeSubtitles(next movie: URL, start: Date, end: Date, logger: Logger) {
        guard let folder = TranscriptLog.folder else { return }
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .creationDateKey, .fileSizeKey]
        guard
            let urls = try? manager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        else { return }
        var documents: [TranscriptDocument] = []
        for url in urls where url.pathExtension == "jsonl" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                let modified = values.contentModificationDate, modified >= start,
                (values.creationDate ?? .distantPast) <= end, (values.fileSize ?? 0) <= 64 << 20,
                let data = try? Data(contentsOf: url, options: .mappedIfSafe)
            else { continue }
            documents.append(TranscriptCoding.decode(data))
        }
        guard !documents.isEmpty else { return }
        for file in RecordingSubtitles.files(from: documents, start: start, end: end) {
            let target = movie.deletingPathExtension().appendingPathExtension("\(file.language.rawValue).srt")
            do {
                try file.srt.write(to: target, atomically: true, encoding: .utf8)
                logger.info("Ghi phụ đề \(file.language.rawValue, privacy: .public): \(file.cueCount) câu")
            } catch {
                logger.error("Không ghi được phụ đề: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// `<tên bản ghi>.chapters.txt` cạnh tệp `.mov`. Lỗi chỉ ghi nhật ký.
    nonisolated static func writeChapters(_ text: String, next movie: URL, logger: Logger) {
        guard !text.isEmpty else { return }
        let url = movie.deletingPathExtension().appendingPathExtension("chapters.txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            logger.error("Không ghi được tệp mốc chương: \(String(describing: error), privacy: .public)")
        }
    }
}

extension RecordingSettings {
    /// Có ghi tiếng (không phải "Không ghi tiếng").
    var recordsAudio: Bool {
        if case .none = audio { return false }
        return true
    }
}

/// Ảnh chụp những gì bản ghi kế tiếp (hay đang ghi) sẽ dùng.
struct RecordingProspect {
    var folder: URL
    var volume: String?
    var freeBytes: Int64?
    var minutesLeft: Int?
    var fileName: String
    var settings: RecordingSettings
    var audioDescription: String
}

// MARK: - Tự ghi theo mục (TG.2)

/// Lần ghi do hành động mở, như giao diện cần: mục bắt đầu, chương trình, mốc tự dừng (giờ máy).
struct AutoRecordingRun: Equatable {
    var itemID: UUID?
    var itemTitle: String?
    var planID: UUID?
    var startedAt: Date
    var stopAt: Date
    /// Trần của lần ghi tính cả Ghi thêm, phút.
    var capMinutes: Int
}

/// Dải báo của tự ghi (mẫu `design/recording.html` trạng thái "auto-warn", "auto-cap", "auto-orphan").
enum AutoRecordingNotice: Equatable {
    /// Còn ít phút tới trần: có nút Ghi thêm 30 phút.
    case warn(stopAt: Date)
    /// Đã chạm trần và dừng sạch, không hỏi lại.
    case capped(at: Date, capMinutes: Int, file: String?)
    /// Chương trình đã đóng mà bản tự ghi vẫn chạy.
    case orphan
}

extension RecordingController: RecordingActionSink {
    /// Hành động Bắt đầu ghi hình. Đang ghi (tay hay tự ghi) thì không làm gì; không mở được thì báo như bấm tay.
    func startRecordingByAction(maxMinutes: Int, itemID: UUID?) {
        let now = Self.now()
        let decision = actionGuard.actionStart(maxMinutes: maxMinutes, itemID: itemID, now: now)
        guard decision == .start else {
            logger.info("Hành động Bắt đầu ghi hình bỏ qua: đang ghi")
            return
        }
        beginRecording()
        guard machine.isActive else {
            actionGuard.recordingEnded()
            logger.notice("Hành động Bắt đầu ghi hình không mở được bộ ghi")
            return
        }
        autoNotice = nil
        syncAutoRun(planID: activePlanID())
        logger.notice("Tự ghi bắt đầu, trần \(maxMinutes) phút")
    }

    /// Hành động Dừng ghi hình: chỉ dừng bản tự ghi, không hỏi lại.
    func stopRecordingByAction() {
        switch actionGuard.actionStop() {
        case .stop:
            logger.notice("Hành động Dừng ghi hình: dừng bản tự ghi")
            autoNotice = nil
            stopRecording()
        case .ignore(.manualRecording):
            logger.info("Hành động Dừng ghi hình bỏ qua: bản ghi bấm tay")
        case .ignore, .start:
            break
        }
    }

    /// "Ghi thêm 30 phút".
    func extendAutoRecording() {
        guard actionGuard.extend(now: Self.now()) else { return }
        if case .warn? = autoNotice { autoNotice = nil }
        syncAutoRun(planID: autoRun?.planID)
        logger.notice("Tự ghi: ghi thêm \(RecordingActionGuard.extendMinutes) phút")
    }

    func dismissAutoNotice() {
        autoNotice = nil
    }

    /// Mỗi giây khi đang ghi: báo trước, chạm trần thì dừng; đổi chương trình thì báo vẫn đang ghi.
    fileprivate func tickAuto() {
        guard autoRun != nil else { return }
        switch actionGuard.tick(now: Self.now()) {
        case .warn?:
            if let run = autoRun { autoNotice = .warn(stopAt: run.stopAt) }
        case .stopAtCap?:
            let file = currentURL?.lastPathComponent
            let cap = autoRun?.capMinutes ?? 0
            logger.notice("Tự ghi chạm trần \(cap) phút: dừng")
            autoRun = nil
            stopRecording()
            autoNotice = .capped(at: Date(), capMinutes: cap, file: file)
            return
        case nil:
            break
        }
        if let run = autoRun, let planID = run.planID, activePlanID() != planID {
            // Một lần cho mỗi lần tự ghi: bỏ qua dải thì không hiện lại.
            autoRun?.planID = nil
            if autoNotice == nil { autoNotice = .orphan }
        }
    }

    /// Bản ghi đã kết thúc vì bất kỳ lý do gì.
    fileprivate func autoEnded() {
        actionGuard.recordingEnded()
        guard autoRun != nil else { return }
        autoRun = nil
        switch autoNotice {
        case .warn?, .orphan?: autoNotice = nil
        case .capped?, nil: break
        }
    }

    private func syncAutoRun(planID: UUID?) {
        guard let run = actionGuard.run else {
            autoRun = nil
            return
        }
        let now = Self.now()
        let wall = Date()
        autoRun = AutoRecordingRun(
            itemID: run.itemID, itemTitle: run.itemID.flatMap(itemTitle), planID: planID,
            startedAt: wall.addingTimeInterval(run.startedAt - now), stopAt: wall.addingTimeInterval(run.stopAt - now),
            capMinutes: Int(((run.stopAt - run.startedAt) / 60).rounded()))
    }
}
