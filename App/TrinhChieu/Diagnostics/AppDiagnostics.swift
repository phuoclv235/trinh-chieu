import AppKit
import CoreModel
import Foundation
import LibraryStore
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
    private var watchdog: MainThreadWatchdog?
    private var metricKit: MetricKitReceiver?
    /// Thiết bị đang vắng (TR.6): khoá chỉ giữ trong bộ nhớ, bản ghi không mang tên hay mã thiết bị.
    private var devices = DeviceIncidentTracker()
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
        let activity = activity
        let breadcrumbs = breadcrumbs
        let context = context
        let sampler = HangSampler(directory: directory)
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
            onIdleFlush: { log.writeDue() })
        watchdog.start()
        self.watchdog = watchdog
        let receiver = MetricKitReceiver(log: log, appVersion: Self.appVersion, osVersion: Self.osVersion)
        receiver.start()
        metricKit = receiver
        logger.info("Bật giám sát treo và nhật ký sự cố cục bộ")
    }

    /// Dừng bộ canh, ghi các bản đang gộp (khi thoát).
    func shutdown() async {
        watchdog?.stop()
        watchdog = nil
        metricKit?.stop()
        metricKit = nil
        await log?.flush()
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
            onNotice?(IncidentNotice.renderStallEnded(duration: duration))
        }
    }

    // MARK: - Thiết bị rớt (TR.6)

    /// Thiết bị âm thanh đã chọn vừa vắng: ghi `deviceLost` (chưa có thời lượng).
    func audioDeviceLost(_ uniqueID: String) {
        guard let record = devices.lost(uniqueID, role: .audioOutput, at: Date(), context: deviceContext()) else {
            return
        }
        log?.record(record)
    }

    /// Thiết bị âm thanh có lại, hoặc bạn chọn thiết bị khác hay "theo hệ thống": vai âm thanh hết vắng, đóng bản ghi
    /// đang mở (chỉ có tối đa một, vì chỉ có một thiết bị được chọn).
    func audioDeviceRegained() {
        let now = Date()
        for key in devices.missing(.audioOutput).sorted() {
            if let record = devices.regained(key, at: now) { log?.record(record) }
        }
    }

    /// Danh sách màn đã gán mà đang vắng đổi (OutputRouter tính lại sau cắm, rút, đổi cài đặt). Lúc mở máy mà màn đã gán
    /// chưa cắm cũng ghi (đúng sự thật: màn vắng); bỏ gán một màn đang vắng thì bản ghi được đóng như có lại.
    func displaysMissingChanged(_ uuids: Set<String>) {
        for record in devices.reconcile(missing: uuids, role: .display, at: Date(), context: deviceContext()) {
            log?.record(record)
        }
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

    /// "Xuất gói chẩn đoán…": chọn nơi lưu rồi gom nhật ký và báo cáo MetricKit thành một tệp ZIP. Bạn tự quyết có gửi
    /// cho ai không.
    func exportBundle() {
        guard let log else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Xuất gói chẩn đoán")
        panel.message =
            String(localized: "Gói gồm nhật ký sự cố và báo cáo của macOS, không có lời bài hát, tên bài hay tên tệp. ")
            + String(
                localized: "Dữ liệu này chỉ nằm trên máy của bạn; bạn tự quyết có gửi cho người phát triển hay không.")
        panel.nameFieldStringValue = "Chẩn đoán TrinhChieu \(Self.dayStamp()).zip"
        panel.allowedContentTypes = [.zip]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try await log.exportBundle(to: url)
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } catch {
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = String(localized: "Hệ thống chưa xuất được gói chẩn đoán")
                    alert.informativeText = error.localizedDescription
                    alert.runModal()
                }
            }
        }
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
