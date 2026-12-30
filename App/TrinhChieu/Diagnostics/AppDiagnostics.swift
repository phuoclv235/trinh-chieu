import AppKit
import CoreModel
import Foundation
import LibraryStore
import Network
import QuartzCore
import RenderEngine
import Synchronization
import UniformTypeIdentifiers
import os

/// Ngữ cảnh ghi kèm sự cố (chế độ, có đang chiếu), luồng chính ghi, luồng canh đọc, không khoá.
final class DiagnosticsContext: Sendable {
    /// 0: chưa biết, 1: Trực tiếp, 2: Soạn thảo.
    private let mode = Atomic<UInt8>(0)
    private let rehearsal = Atomic<Bool>(false)
    private let showing = Atomic<Bool>(false)

    func set(mode value: WorkspaceMode) {
        mode.store(value == .live ? 1 : 2, ordering: .relaxed)
    }

    func set(rehearsal value: Bool, showing isShowing: Bool) {
        rehearsal.store(value, ordering: .relaxed)
        showing.store(isShowing, ordering: .relaxed)
    }

    /// `live`, `editor`, `rehearsal`; `nil` khi chưa biết.
    var modeName: String? {
        if rehearsal.load(ordering: .relaxed) { return "rehearsal" }
        switch mode.load(ordering: .relaxed) {
        case 1: return "live"
        case 2: return "editor"
        default: return nil
        }
    }

    var isShowing: Bool { showing.load(ordering: .relaxed) }
}

/// Chẩn đoán cục bộ của ứng dụng (TR.4 PR 2): bộ canh luồng chính, báo cáo MetricKit, thoát không sạch, lời báo ở màn
/// điều khiển. Mọi thứ nằm ở `Application Support/TrinhChieu/Diagnostics`, **không gửi đi đâu**.
///
/// Không bao giờ làm hỏng trình chiếu: ghi nhật ký chạy ở hàng đợi nền của ``IncidentLog`` (lỗi đĩa bị nuốt), luồng
/// canh chỉ đọc số nguyên tử, lời báo dùng thanh cảnh báo sẵn có.
@MainActor final class AppDiagnostics {
    /// Dấu việc đang chạy trên luồng chính (nhãn hằng tiếng Việt, dạng "mở thư viện").
    let activity = ActivityMarker()
    /// 20 lệnh gần nhất, `ShowController` ghi vào.
    let breadcrumbs = CommandBreadcrumbs()
    let context = DiagnosticsContext()
    /// Mốc bận, rảnh của luồng chính; ngoài bộ canh còn có nhịp tim của máy chính (TM.11) đọc.
    let mainThreadBeacon = MainThreadBeacon()
    /// Thư mục chẩn đoán; bản thử (bundle khác) dùng thư mục riêng.
    let directory: URL = AppDiagnostics.makeDirectory()
    /// Lời báo lên thanh cảnh báo (luồng chính).
    var onNotice: ((String) -> Void)?

    private(set) var log: IncidentLog?
    /// Sổ sự kiện (TR.9 mục 3.2), `su-kien/<ngày>.jsonl`.
    private(set) var journal: EventJournalStore?
    /// Số đo sức khoẻ mỗi 10 giây (TR.9 mục 3.4), `suc-khoe/<ngày>.jsonl`.
    private(set) var health: HealthLog?
    private var sampler: HealthSampler?
    /// Lúc mở app lần này: khoảng "Buổi này" của gói chẩn đoán.
    let launchedAt = Date()
    private var exportWindow: DiagnosticExportWindow?
    private var boardWindow: HealthBoardWindow?
    private var watchdog: MainThreadWatchdog?
    private var metricKit: MetricKitReceiver?
    /// Thiết bị đang vắng (TR.6): khoá chỉ giữ trong bộ nhớ, bản ghi không mang tên hay mã thiết bị.
    private var devices = DeviceIncidentTracker()
    /// Bộ nghe chập chờn của màn và loa (TR.9 PR 5 bước 1): mã cũ vẫn tự gắn lại, bộ này chỉ nhận ra đợt chập chờn.
    private var links = LinkObserver()
    /// Vắng từ lúc nào của các thiết bị chỉ quan sát (TR.9 PR 6), để không ghi lặp và có lại mang thời lượng.
    private var presence = LinkPresenceBook()
    /// Bộ nghe mạng dùng chung cho sổ sự kiện (TR.9 PR 7): một cái cho cả app, các dịch vụ mạng vẫn tự nối lại.
    private var networkMonitor: NWPathMonitor?
    private var linkTick: Task<Void, Never>?
    private let logger = Logger(.diag, "Diagnostics")

    nonisolated static let appVersion: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }()

    nonisolated static let osVersion: String = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }()

    /// Khoá cài đặt: sự cố bắt đầu trước mốc này đã được báo lúc mở.
    nonisolated private static let notifiedThroughKey = "diagnostics.notifiedThrough"

    /// Mở nhật ký, bật bộ canh và nhận MetricKit. Gọi một lần lúc khởi động.
    func start() {
        guard log == nil else { return }
        let log = IncidentLog(directory: directory)
        self.log = log
        let journal = EventJournalStore(diagnosticsDirectory: directory)
        self.journal = journal
        let health = HealthLog(diagnosticsDirectory: directory)
        self.health = health
        let activity = activity
        let breadcrumbs = breadcrumbs
        let context = context
        let sampler = HangSampler(directory: directory)
        let launched = launchedAt
        let watchdog = MainThreadWatchdog(
            beacon: mainThreadBeacon,
            // Giữ `self` mạnh: `AppDiagnostics` sống suốt phiên chạy cùng `AppEnvironment`; `shutdown()` dừng bộ canh.
            onFinding: { finding, startedAt in
                // Trên luồng canh: chỉ đọc nhãn, lệnh, ngữ cảnh rồi giao cho hàng đợi nền của nhật ký.
                let record = IncidentRecord(
                    id: finding.id, kind: finding.kind, startedAt: startedAt, duration: finding.duration,
                    activity: activity.current, recentCommands: breadcrumbs.names(), mode: context.modeName,
                    isShowing: context.isShowing, appVersion: Self.appVersion, osVersion: Self.osVersion,
                    module: activity.currentModule)
                log.record(record)
                // Khựng ngắn trong 20 giây đầu (mở thư viện, dựng giao diện) là bình thường: chỉ vào nhật ký sự cố.
                let warmingUp = finding.kind == .hitch && startedAt < launched.addingTimeInterval(20)
                if finding.hasEnded, !warmingUp {
                    journal.record(
                        DiagnosticEvent(
                            at: startedAt, code: finding.kind == .stall ? .diagStall : .diagHitch,
                            duration: finding.duration))
                }
                // Đứng vừa quá ngưỡng, còn đang diễn ra: chụp stack ngay lúc này (chạy tiến trình con, trả về ngay).
                if finding.kind == .stall, !finding.hasEnded {
                    sampler.capture(startedAt: startedAt)
                }
                if finding.kind == .stall, let duration = finding.duration {
                    let text = IncidentNotice.stallEnded(duration: duration, activity: record.activity)
                    Task { @MainActor in
                        self.onNotice?(text)
                    }
                }
            },
            onIdleFlush: {
                log.writeDue()
                journal.writeDue()
            })
        watchdog.start()
        self.watchdog = watchdog
        let receiver = MetricKitReceiver(log: log, appVersion: Self.appVersion, osVersion: Self.osVersion)
        receiver.start()
        metricKit = receiver
        let healthSampler = HealthSampler(log: health) { events in
            // Trên hàng đợi của bộ đo: ghi sổ ngay, lời báo chuyển về luồng chính.
            for event in events { journal.record(event) }
            Task { @MainActor in
                for event in events { self.noticeHealth(event) }
            }
        }
        healthSampler.start()
        self.sampler = healthSampler
        startNetworkWatch()
        logger.info("Bật giám sát treo, nhật ký sự cố, sổ sự kiện và bộ đo sức khoẻ cục bộ")
    }

    /// Dừng bộ canh, ghi các bản đang gộp (khi thoát).
    func shutdown() async {
        linkTick?.cancel()
        networkMonitor?.cancel()
        networkMonitor = nil
        watchdog?.stop()
        watchdog = nil
        metricKit?.stop()
        metricKit = nil
        sampler?.stop()
        sampler = nil
        await log?.flush()
        await journal?.flush()
        await health?.flush()
    }

    /// Lúc mở: lần trước không thoát sạch thì ghi `uncleanExit`; rồi báo nhẹ sự cố nghiêm trọng của lần chạy trước
    /// (mỗi sự cố chỉ báo một lần).
    ///
    /// - Parameters:
    ///   - previous: phiên trước theo sổ trạng thái (TR.2), đọc trước khi đánh dấu phiên này.
    ///   - lastAlive: lần cuối lần trước còn ghi sổ (ảnh chụp mới nhất), nếu có.
    ///   - lastCommands: tên loại 20 lệnh cuối lần trước, đọc từ sổ (`commands.json`), cũ nhất trước.
    ///   - launchedAt: mốc mở lần này (cùng mốc đã ghi vào sổ).
    ///   - recoveryShown: dải khôi phục (TR.2) đã báo việc thoát không sạch.
    func reportPreviousRun(
        previous: ShowJournal.PreviousSession?, lastAlive: Date?, lastCommands: [String] = [], launchedAt: Date,
        recoveryShown: Bool
    ) async {
        guard let log else { return }
        if let previous, !previous.cleanExit {
            let alive = max(previous.launchedAt, lastAlive ?? previous.launchedAt)
            log.record(
                IncidentRecord(
                    kind: .uncleanExit, startedAt: min(alive, launchedAt), recentCommands: lastCommands,
                    appVersion: Self.appVersion, osVersion: Self.osVersion))
            journal?.record(DiagnosticEvent(at: min(alive, launchedAt), code: .diagUncleanExit))
        }
        let defaults = UserDefaults.standard
        let since =
            defaults.object(forKey: Self.notifiedThroughKey) as? Date
            ?? launchedAt.addingTimeInterval(-7 * 24 * 60 * 60)
        defaults.set(launchedAt, forKey: Self.notifiedThroughKey)
        let pending = await log.records().filter { $0.startedAt >= since && $0.startedAt < launchedAt }
        guard
            let text = IncidentNotice.previousRun(pending, recoveryShown: recoveryShown, now: Date())
        else { return }
        onNotice?(text)
    }

    // MARK: - Đầu ra đứng hình (TR.4 mục 3)

    /// Nhận báo đứng hình của lõi dựng hình: ghi `renderStall` (dòng lúc vượt 0,5 giây, dòng cùng `id` lúc hết) và báo
    /// nhẹ khi hết. Bộ canh chạy trên hàng đợi riêng; ở đây chỉ đổi mốc giờ rồi chuyển về luồng chính.
    func watchRenderStalls(_ monitor: RenderStallMonitor) {
        // Giữ `self` mạnh như bộ canh luồng chính: `AppDiagnostics` sống suốt phiên chạy cùng `AppEnvironment`.
        monitor.onEvent = { event in
            let startedAt = Date().addingTimeInterval(-(CACurrentMediaTime() - event.startedAt))
            Task { @MainActor in
                self.recordRenderStall(event, startedAt: startedAt)
            }
        }
    }

    private func recordRenderStall(_ event: RenderStallEvent, startedAt: Date) {
        let record = IncidentRecord(
            id: event.id, kind: .renderStall, startedAt: startedAt, duration: event.duration,
            activity: activity.current, recentCommands: breadcrumbs.names(), mode: context.modeName,
            isShowing: context.isShowing, appVersion: Self.appVersion, osVersion: Self.osVersion)
        log?.record(record)
        if let duration = event.duration {
            journal?.record(DiagnosticEvent(at: startedAt, code: .renderStall, duration: duration))
            onNotice?(IncidentNotice.renderStallEnded(duration: duration))
        }
    }

    // MARK: - Đầu ra bề mặt bỏ khung (dò lỗi 25/12, M19)

    /// Ghi hình, camera ảo gửi Zoom hay Hình chia sẻ bỏ nhịp lâu vì bên nhận chậm (pool hết đệm): một sự kiện vào sổ và
    /// một lời báo nhẹ (mỗi đầu ra tối đa một lần mỗi phút, ``SurfaceDropWatch``); giao khung lại thì sự kiện có lại.
    /// `output` là tên đầu ra cho người trực đọc.
    func surfaceDrops(_ change: SurfaceDropWatch.Change, output: String) {
        switch change {
        case .started(let dropped):
            record(DiagnosticEvent(at: Date(), code: .renderSurfaceBackpressure, count: dropped))
            onNotice?(UIText.s("%@ đang bỏ khung vì bên nhận chậm; màn LED không ảnh hưởng.", output))
        case .recovered(let duration, let dropped):
            record(DiagnosticEvent(at: Date(), code: .renderSurfaceRecovered, duration: duration, count: dropped))
        }
    }

    // MARK: - Thiết bị rớt (TR.6)

    /// Thiết bị âm thanh đã chọn vừa vắng: ghi `deviceLost` (chưa có thời lượng).
    func audioDeviceLost(_ uniqueID: String) {
        guard let record = devices.lost(uniqueID, role: .audioOutput, at: Date(), context: deviceContext()) else {
            return
        }
        log?.record(record)
        self.record(DiagnosticEvent(at: record.startedAt, code: DeviceRole.audioOutput.lostCode, role: .audioOutput))
        observeLinks(links.lost(.audioOutput, device: uniqueID, now: Self.uptime(), date: record.startedAt))
    }

    /// Thiết bị âm thanh có lại, hoặc bạn chọn thiết bị khác hay "theo hệ thống": vai âm thanh hết vắng, đóng bản ghi
    /// đang mở (chỉ có tối đa một, vì chỉ có một thiết bị được chọn).
    func audioDeviceRegained() {
        let now = Date()
        for key in devices.missing(.audioOutput).sorted() {
            if let record = devices.regained(key, at: now) {
                log?.record(record)
                self.record(
                    DiagnosticEvent(
                        at: now, code: DeviceRole.audioOutput.backCode, role: .audioOutput, duration: record.duration))
                observeLinks(links.back(.audioOutput, device: key, now: Self.uptime(), date: now))
            }
        }
    }

    /// Danh sách màn đã gán mà đang vắng đổi (OutputRouter tính lại sau cắm, rút, đổi cài đặt). Lúc mở máy mà màn đã gán
    /// chưa cắm cũng ghi (đúng sự thật: màn vắng); bỏ gán một màn đang vắng thì bản ghi được đóng như có lại.
    func displaysMissingChanged(_ uuids: Set<String>) {
        let before = devices.missing(.display)
        defer {
            let now = Self.uptime()
            let date = Date()
            for uuid in uuids.subtracting(before).sorted() {
                observeLinks(links.lost(.display, device: uuid, now: now, date: date))
            }
            for uuid in before.subtracting(uuids).sorted() {
                observeLinks(links.back(.display, device: uuid, now: now, date: date))
            }
        }
        for record in devices.reconcile(missing: uuids, role: .display, at: Date(), context: deviceContext()) {
            log?.record(record)
            let back = record.duration != nil
            self.record(
                DiagnosticEvent(
                    at: back ? Date() : record.startedAt,
                    code: back ? DeviceRole.display.backCode : DeviceRole.display.lostCode, role: .display,
                    duration: record.duration))
        }
    }

    // MARK: - Thiết bị chỉ quan sát (TR.9 PR 6)

    /// Mạng của máy có, mất (remote web, trang hội chúng, phụ đề, phiên dịch, Kết nối Claude dùng chung): vào sổ, Bảng
    /// Tình trạng và cảnh báo gộp khi chập chờn. Nghe trên hàng đợi riêng, chỉ báo khi trạng thái đổi.
    private func startNetworkWatch() {
        guard networkMonitor == nil else { return }
        let monitor = NWPathMonitor()
        let lastSatisfied = OSAllocatedUnfairLock<Bool?>(initialState: nil)
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            let changed = lastSatisfied.withLock { last -> Bool in
                defer { last = satisfied }
                return last != satisfied
            }
            guard changed else { return }
            Task { @MainActor in
                if satisfied {
                    self?.linkBack(.network, device: "network")
                } else {
                    self?.linkLost(.network, device: "network")
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "app.trinhchieu.diagnostics-network", qos: .utility))
        networkMonitor = monitor
    }

    /// Camera, tiếng vào, bàn MIDI, dây USB-DMX hay Cầu nối Zoom vắng (phần gắn lại do module của nó làm): một sự kiện
    /// mất vào sổ (chỉ lần đầu của mỗi đợt vắng) và báo bộ nghe chập chờn. `device` chỉ dùng trong bộ nhớ, không ghi.
    func linkLost(_ role: DeviceRole, device: String) {
        let date = Date()
        guard presence.lost(role, device: device, at: date) else { return }
        record(DiagnosticEvent(at: date, code: role.lostCode, role: role))
        observeLinks(links.lost(role, device: device, now: Self.uptime(), date: date))
    }

    /// Thiết bị đó có lại: sự kiện có lại kèm thời lượng vắng. Có lại khi chưa từng vắng (lần nối đầu) thì bỏ qua.
    func linkBack(_ role: DeviceRole, device: String) {
        let date = Date()
        guard let duration = presence.back(role, device: device, at: date) else { return }
        record(DiagnosticEvent(at: date, code: role.backCode, role: role, duration: duration))
        observeLinks(links.back(role, device: device, now: Self.uptime(), date: date))
    }

    /// Thôi theo dõi (bỏ chọn thiết bị, xoá nguồn, tắt tính năng): quên đợt vắng đang mở, không ghi có lại.
    func linkForget(_ role: DeviceRole, device: String) {
        presence.forget(role, device: device)
    }

    #if DEBUG
        /// TR.9 mục 4.4: menu ẩn "Thử: giả rớt thiết bị" (chỉ bản dựng thử với `TRINHCHIEU_DIAGNOSTICS_TEST=1`). Phát
        /// `times` lần rớt 2 giây rồi có lại cho một vai, qua đúng đường `linkLost`/`linkBack` của thiết bị thật, để kiểm
        /// sổ sự kiện, Bảng Tình trạng và cảnh báo gộp mà không cần rút dây. Thiết bị giả có định danh riêng, không đụng
        /// thiết bị đang gắn; không gắn hay tháo gì thật.
        func simulateLinkDrops(_ role: DeviceRole, times: Int) {
            let device = "thu-\(role.rawValue)"
            Task { [weak self] in
                for index in 0..<max(1, times) {
                    if index > 0 { try? await Task.sleep(for: .seconds(3)) }
                    self?.linkLost(role, device: device)
                    try? await Task.sleep(for: .seconds(2))
                    self?.linkBack(role, device: device)
                }
            }
        }
    #endif

    /// Việc của bộ nghe chập chờn: sự kiện chập chờn vào sổ, một lời báo gộp cho cả đợt (thay câu cũ), bản ghi sự cố
    /// gộp `deviceFlapping` khi đợt hết; hẹn lần xét kế tiếp.
    private func observeLinks(_ outputs: [LinkObserver.Output]) {
        for output in outputs {
            switch output {
            case .record(let event):
                record(event)
            case .warn(_, let text):
                onNotice?(text)
            case .ended(let role, let drops, let duration, let startedAgo):
                let context = deviceContext()
                log?.record(
                    IncidentRecord(
                        kind: .deviceFlapping, startedAt: Date().addingTimeInterval(-startedAgo), duration: duration,
                        activity: context.activity, recentCommands: context.recentCommands, mode: context.mode,
                        isShowing: context.isShowing, appVersion: context.appVersion, osVersion: context.osVersion,
                        count: drops, device: role))
            }
        }
        scheduleLinkTick()
    }

    private func scheduleLinkTick() {
        linkTick?.cancel()
        guard let deadline = links.nextDeadline else {
            linkTick = nil
            return
        }
        let delay = max(0.5, deadline - Self.uptime())
        linkTick = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))  // im-lang: hẹn bị huỷ khi có lần báo mới
            guard !Task.isCancelled, let self else { return }
            self.observeLinks(self.links.tick(now: Self.uptime(), date: Date()))
        }
    }

    /// Đồng hồ đơn điệu cho bộ nghe chập chờn (không nhảy khi đổi giờ máy).
    nonisolated private static func uptime() -> Double {
        ProcessInfo.processInfo.systemUptime
    }

    private func deviceContext() -> DeviceIncidentTracker.Context {
        DeviceIncidentTracker.Context(
            activity: activity.current, recentCommands: breadcrumbs.names(), mode: context.modeName,
            isShowing: context.isShowing, appVersion: Self.appVersion, osVersion: Self.osVersion)
    }

    /// Mở thư mục chẩn đoán trong Finder.
    func openFolder() {
        let directory = directory
        Task.detached(priority: .userInitiated) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            await MainActor.run {
                _ = NSWorkspace.shared.open(directory)
            }
        }
    }

    /// "Xuất gói chẩn đoán…": mở hộp xem trước (TR.9 mục 2.3, mẫu `design/diagnostics.html` mục 3). Bạn thấy gói có gì,
    /// Hệ thống đã che gì, rồi mới chọn nơi lưu; bạn tự quyết có gửi cho ai không.
    func exportBundle() {
        if let exportWindow {
            exportWindow.show()
            return
        }
        let window = DiagnosticExportWindow(sources: bundleSources()) { [weak self] in
            self?.exportWindow = nil
        }
        window.onSaved = { [weak self] bundle in
            self?.record(DiagnosticEvent(at: Date(), code: .diagRedacted, count: max(1, bundle.redactedTotal)))
        }
        exportWindow = window
        window.show()
    }

    /// "Bảng Tình trạng" (TR.9 mục 2.2, `⌥⌘I`): cửa sổ riêng, đọc sổ và số đo mỗi 2 giây chỉ khi đang mở.
    func openHealthBoard() {
        if let boardWindow {
            boardWindow.show()
            return
        }
        let sampler = sampler
        let model = HealthBoardModel(journal: journal, launchedAt: launchedAt) { sampler?.recentSamples() ?? [] }
        let window = HealthBoardWindow(
            model: model, mark: { [weak self] in self?.markNow() }, export: { [weak self] in self?.exportBundle() },
            onClose: { [weak self] in self?.boardWindow = nil })
        boardWindow = window
        window.show()
    }

    /// "Đánh dấu lúc này" (`⌥⌘J`): một mốc `diag-001` trong sổ, để sau buổi biết chỗ người trực thấy lạ.
    func markNow() {
        record(DiagnosticEvent(at: Date(), code: .diagMark))
        onNotice?(String(localized: "Đã đánh dấu lúc này trong sổ sự kiện"))
    }

    /// Nguồn dữ liệu của gói: các sổ, máy (không tên), thiết bị và cài đặt đã lọc.
    func bundleSources() -> DiagnosticBundleSources {
        DiagnosticBundleSources(
            diagnosticsDirectory: directory, incidentLog: log, journal: journal, health: health,
            machine: DiagnosticFacts.machine(appVersion: Self.appVersion, osVersion: Self.osVersion),
            devices: DiagnosticFacts.devicesJSON(), settings: DiagnosticFacts.settingsJSON(),
            hostNames: DiagnosticFacts.hostNames(), launchedAt: launchedAt, systemLog: SystemLogReader.read)
    }

    // MARK: - Sổ sự kiện (TR.9)

    /// Ghi một sự kiện vào sổ (nền) và một dòng nhật ký hệ thống cùng mã, để `/usr/bin/log` thấy cùng mã.
    func record(_ event: DiagnosticEvent) {
        journal?.record(event)
        let text = event.text()
        switch event.severity {
        case .error: logger.error("\(event.code.rawValue, privacy: .public): \(text, privacy: .public)")
        case .warning: logger.warning("\(event.code.rawValue, privacy: .public): \(text, privacy: .public)")
        case .info: logger.info("\(event.code.rawValue, privacy: .public): \(text, privacy: .public)")
        }
    }

    /// Bộ đo sức khoẻ, để vòng thống kê khung đưa khung rớt vào (không qua luồng chính).
    var healthSampler: HealthSampler? { sampler }

    /// Ổ thư viện đang mở, để đo chỗ trống.
    func setLibraryFolder(_ url: URL?) {
        sampler?.setDiskFolder(url)
    }

    /// Lời báo nhẹ cho người trực về sức khoẻ máy: câu của bảng mã kèm việc nên làm.
    private func noticeHealth(_ event: DiagnosticEvent) {
        guard let definition = EventCatalog.definition(for: event.code) else { return }
        let english = UIText.isEnglish
        var text = definition.text(english: english)
        if event.code == .diagMemoryGrowth, let rate = event.value {
            text = UIText.s("Bộ nhớ đang tăng đều %@ MB mỗi phút", DiagnosticSummary.number(rate))
        }
        onNotice?(text + ". " + definition.action(english: english))
    }

    private static func dayStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// `Application Support/TrinhChieu/Diagnostics` (cạnh sổ trạng thái `Journal`, không nằm trong thư viện nên không
    /// theo gói mang đi).
    nonisolated private static func makeDirectory() -> URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let bundle = Bundle.main.bundleIdentifier ?? "app.trinhchieu.TrinhChieu"
        let name = bundle == "app.trinhchieu.TrinhChieu" ? "Diagnostics" : "Diagnostics-\(bundle)"
        return support.appendingPathComponent("TrinhChieu/\(name)", isDirectory: true)
    }
}
