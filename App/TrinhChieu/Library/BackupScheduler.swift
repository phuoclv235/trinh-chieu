import AppKit
import CoreModel
import Foundation
import LibraryStore
import Observation
import os

private let backupLog = Logger(.lib, "BackupScheduler")

/// Tự xuất gói mang đi của chương trình sắp tới (TS.4 PR 2): xét mỗi phút, khi ổ gắn vào và khi bấm "Sao lưu ngay";
/// quyết định bằng `BundleBackupPolicy` của lõi, xuất ở nền bằng `LibraryStore.exportBackup`, rồi dọn bản cũ (chỉ tệp
/// có nhãn " (sao lưu).tcbundle"). Không bao giờ xuất khi màn chính đang có nội dung; lỗi chỉ hiện ở dòng trạng thái và
/// nhật ký, không có hộp thoại.
@MainActor @Observable final class BackupScheduler {
    private static let settingsKey = "backup.settings"
    private static let folderKey = "backup.folderBookmark"
    private static let lastKey = "backup.last"

    private(set) var settings: BundleBackupSettings
    private(set) var folder: URL?
    private(set) var last: BundleBackupRecord?
    private(set) var isRunning = false
    /// Dòng trạng thái ở Cài đặt › Sao lưu.
    private(set) var status = ""
    /// Lần lỗi gần nhất (ổ đầy, thư mục mất…), `nil` khi lần chạy sau thành công.
    private(set) var problem: String?

    @ObservationIgnored private weak var environment: AppEnvironment?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var mountObserver: NSObjectProtocol?
    @ObservationIgnored private var job: Task<Void, Never>?
    /// Đang kiểm thư mục sao lưu ở nền (có không, còn bao nhiêu chỗ).
    @ObservationIgnored private var isCheckingFolder = false
    /// Canh lúc lên màn khi đang xuất: buổi nhóm bắt đầu thì huỷ ngay, bản cũ còn nguyên (TS.4 mục 5).
    @ObservationIgnored private var liveWatch: Task<Void, Never>?
    /// Mốc lịch quá hạn đã báo ở thanh cảnh báo: mỗi mốc báo một lần, bạn đóng thì không hiện lại.
    @ObservationIgnored private var reportedOverdue: Date?
    @ObservationIgnored private var lastRevision = -1
    @ObservationIgnored private var lastActivity = Date.distantPast

    init() {
        let defaults = UserDefaults.standard
        settings =
            defaults.data(forKey: Self.settingsKey).flatMap {
                try? JSONDecoder().decode(BundleBackupSettings.self, from: $0)
            }
            ?? BundleBackupSettings()
        last = defaults.data(forKey: Self.lastKey).flatMap {
            try? JSONDecoder().decode(BundleBackupRecord.self, from: $0)
        }
        folder = Self.resolveBookmark(defaults.data(forKey: Self.folderKey))
        refreshStatus()
    }

    /// Bắt đầu xét lịch. Gọi một lần khi ứng dụng mở.
    func start(environment: AppEnvironment) {
        self.environment = environment
        timer?.invalidate()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(manual: false) }
        }
        timer.tolerance = 15
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        mountObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didMountNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(manual: false) }
        }
    }

    // MARK: - Cài đặt

    func update(_ change: (inout BundleBackupSettings) -> Void) {
        var copy = settings
        change(&copy)
        copy.keep = min(
            max(copy.keep, BundleBackupSettings.keepRange.lowerBound), BundleBackupSettings.keepRange.upperBound)
        guard copy != settings else { return }
        settings = copy
        if let data = try? JSONEncoder().encode(copy) { UserDefaults.standard.set(data, forKey: Self.settingsKey) }
        refreshStatus()
    }

    func chooseFolder() {
        guard
            let url = FilePicker.folder(
                message: String(localized: "Chọn thư mục để Hệ thống tự lưu gói mang đi của chương trình"),
                prompt: String(localized: "Chọn"),
                startingAt: folder)
        else { return }
        do {
            let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: Self.folderKey)
            folder = url
            problem = nil
            refreshStatus()
        } catch {
            backupLog.error(
                "Không lưu được dấu trang thư mục sao lưu: \(String(describing: error), privacy: .public)")
            problem = String(localized: "Không ghi nhớ được thư mục này. Bạn chọn thư mục khác.")
        }
    }

    /// "Sao lưu ngay": xuất chương trình sắp tới, bỏ qua lịch (vẫn không chạy khi đang có nội dung trên màn chính).
    func backupNow() {
        tick(manual: true)
    }

    // MARK: - Xét lịch

    private func tick(manual: Bool) {
        guard job == nil, !isCheckingFolder, let environment, let library = environment.library else { return }
        if environment.contentRevision != lastRevision {
            if lastRevision >= 0 { lastActivity = Date() }
            lastRevision = environment.contentRevision
        }
        reportOverdue(environment)
        guard manual || settings.enabled else { return }
        guard let folder else {
            if manual { problem = String(localized: "Chưa chọn thư mục sao lưu.") }
            refreshStatus()
            return
        }
        // Xét lịch và trạng thái trình chiếu trước, không đụng đĩa: phần lớn các phút không có gì để sao lưu, và ổ sao
        // lưu (ổ mạng treo, ổ ngoài đang ngủ) không bao giờ được kiểm trên luồng chính (dò lỗi 25/12, T14).
        let policy = BundleBackupPolicy(settings: settings)
        let now = Date()
        let plans = Array(library.plans.values)
        let isLive = environment.isShowingOnProgram
        let decision: BundleBackupDecision
        if manual {
            guard !isLive else {
                problem = String(localized: "Đang có nội dung trên màn chính: xoá hết lớp rồi sao lưu.")
                return
            }
            guard let plan = policy.targetPlan(in: plans, today: now) else {
                problem = String(localized: "Không có chương trình nào từ hôm nay trở đi để sao lưu.")
                return
            }
            decision = .run(planID: plan.id, fileName: policy.fileName(for: plan), reason: .manual)
        } else {
            decision = policy.decide(
                now: now, plans: plans, fingerprint: { library.backupFingerprint(of: $0) }, last: last,
                isLive: isLive, lastUserActivity: lastActivity)
        }
        guard case .run(let planID, let fileName, let reason) = decision else {
            refreshStatus()
            return
        }
        let estimate = library.estimatedBundleBytes(planID: planID)
        isCheckingFolder = true
        Task { [weak self] in
            let (exists, free) = await Task.detached(priority: .utility) {
                let exists = FileManager.default.fileExists(atPath: folder.path)
                let free =
                    exists
                    ? (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                        .volumeAvailableCapacityForImportantUsage ?? Int64.max : 0
                return (exists, free)
            }
            .value
            guard let self else { return }
            self.isCheckingFolder = false
            guard exists else {
                self.problem = String(localized: "Chưa thấy thư mục sao lưu (ổ chưa cắm?).")
                self.refreshStatus()
                return
            }
            guard BundleBackupPolicy.hasRoom(estimatedBytes: estimate, freeBytes: free) else {
                self.problem = UIText.s(
                    "Ổ sao lưu không đủ chỗ (cần khoảng %@).", "\(MediaCleanupPane.bytes(estimate))")
                self.refreshStatus()
                return
            }
            // Trong lúc kiểm ổ, buổi nhóm có thể đã bắt đầu.
            guard self.job == nil, self.environment?.isShowingOnProgram == false,
                let library = self.environment?.library
            else { return }
            self.run(
                library: library, planID: planID, fileName: fileName, folder: folder, reason: reason, policy: policy)
        }
    }

    private func run(
        library: LibraryStore, planID: UUID, fileName: String, folder: URL, reason: BundleBackupDecision.Reason,
        policy: BundleBackupPolicy
    ) {
        isRunning = true
        status = String(localized: "Đang sao lưu…")
        liveWatch?.cancel()
        liveWatch = Task { [weak self, weak environment] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, let environment else { return }
                if environment.isShowingOnProgram {
                    backupLog.notice("Buổi nhóm bắt đầu: huỷ bản sao lưu đang xuất")
                    self.cancelForService()
                    return
                }
            }
        }
        backupLog.notice("Sao lưu chương trình (\(reason.rawValue, privacy: .public))")
        job = Task(priority: .utility) { [weak self] in
            do {
                let record = try await library.exportBackup(planID: planID, to: folder, fileName: fileName)
                // Dọn bản cũ ở nền, không trên luồng chính.
                await Task.detached(priority: .utility) {
                    let existing = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                    for name in policy.filesToPrune(existing: existing, justWritten: fileName) {
                        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
                    }
                }
                .value
                self?.finish(record: record, problem: nil)
            } catch is CancellationError {
                self?.finish(record: nil, problem: nil)
            } catch {
                backupLog.error("Sao lưu không thành: \(String(describing: error), privacy: .public)")
                self?.finish(
                    record: nil, problem: String(localized: "Lần sao lưu gần nhất không thành. Bản cũ vẫn còn."))
            }
        }
    }

    private func finish(record: BundleBackupRecord?, problem: String?) {
        job = nil
        liveWatch?.cancel()
        liveWatch = nil
        isRunning = false
        if let record {
            last = record
            if let data = try? JSONEncoder().encode(record) { UserDefaults.standard.set(data, forKey: Self.lastKey) }
            // Cảnh báo "Chưa có bản sao lưu… từ lịch" và dòng "chưa có bản sao lưu mới" của bảng Kiểm tra hết ngay khi
            // sao lưu xong, không chờ lượt xét lịch sau hay mở lại app (Mac Studio thử PR 687).
            if let environment { reportOverdue(environment) }
            if let environment, let library = environment.library,
                preflightMissing(plan: environment.activePlan, library: library) == nil
            {
                environment.preflight.dropFindings(of: .backupMissing)
            }
        }
        self.problem = problem
        refreshStatus()
    }

    /// Đang nhóm thì huỷ bản đang xuất (bản cũ còn nguyên).
    func cancelForService() {
        job?.cancel()
    }

    /// Quá 24 giờ sau lịch mà chưa có bản: một cảnh báo nhẹ ở thanh cảnh báo, mỗi mốc lịch một lần (TS.4 PR 2).
    private func reportOverdue(_ environment: AppEnvironment) {
        let policy = BundleBackupPolicy(settings: settings)
        guard let slot = policy.overdueSlot(lastFinished: last?.finishedAt, now: Date()) else {
            reportedOverdue = nil
            environment.warnings.backupProblem = nil
            return
        }
        guard slot != reportedOverdue else { return }
        reportedOverdue = slot
        let day = ServiceLogFormat.dayTitle(slot)
        let reason = problem.map { " \($0)" } ?? ""
        environment.warnings.backupProblem =
            UIText.s(
                "Chưa có bản sao lưu chương trình từ lịch %@ %@.%@", "\(day)", "\(ServiceLogFormat.clock(slot))",
                "\(reason)")
    }

    /// Dòng phụ cho phép kiểm trước buổi nhóm (TS.4): `nil` khi tự sao lưu tắt, không có chương trình, hay bản gần nhất
    /// đã là của đúng chương trình này và chương trình không sửa từ đó.
    ///
    /// Chỉ báo khi `plan` đúng là chương trình mà "Sao lưu ngay" và lịch sẽ sao lưu: chương trình đã qua ngày, hay có
    /// chương trình khác gần hơn, thì bấm Sao lưu cũng không sao lưu nó (Phuoc 31/12).
    func preflightMissing(plan: ServicePlan?, library: LibraryStore, now: Date = Date()) -> String? {
        guard settings.enabled, let plan else { return nil }
        let policy = BundleBackupPolicy(settings: settings)
        guard policy.isBackupTarget(plan, in: Array(library.plans.values), today: now) else { return nil }
        if let last, last.planID == plan.id, last.planFingerprint == library.backupFingerprint(of: plan) {
            return nil
        }
        guard let last else { return String(localized: "Chưa có bản nào") }
        return UIText.s(
            "Bản gần nhất: %@ %@", "\(ServiceLogFormat.dayTitle(last.finishedAt))",
            "\(ServiceLogFormat.clock(last.finishedAt))")
            + (last.planID == plan.id
                ? String(localized: ", chương trình đã sửa sau đó") : String(localized: ", của chương trình khác"))
    }

    private func refreshStatus() {
        guard !isRunning else { return }
        if let last {
            let day = ServiceLogFormat.dayTitle(last.finishedAt)
            let time = ServiceLogFormat.clock(last.finishedAt)
            status = UIText.s(
                "Bản gần nhất: %@ %@ · %@", "\(day)", "\(time)", "\(MediaCleanupPane.bytes(last.byteCount))")
            if !last.missingMedia.isEmpty { status += UIText.s(" · thiếu %@ media", "\(last.missingMedia.count)") }
        } else {
            status = settings.enabled ? String(localized: "Chưa có bản sao lưu nào.") : String(localized: "Đang tắt.")
        }
    }

    private static func resolveBookmark(_ data: Data?) -> URL? {
        guard let data else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    }
}
