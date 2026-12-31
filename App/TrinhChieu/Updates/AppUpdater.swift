import AppKit
import CoreModel
import Sparkle
import os

/// Tự cập nhật bằng Sparkle (TU.1): kiểm mỗi lần mở app và mỗi 6 giờ, hỏi trước khi tải và cài, **không bao giờ** kiểm hay
/// khởi động lại để cài khi đang trình chiếu (``UpdateGate``). Lưu bản đang chạy làm bản trước ngay trước khi cài.
///
/// Mọi lỗi của Sparkle (mất mạng, GitHub chậm, chữ ký sai) chỉ hiện trong hộp thoại của Sparkle khi bạn tự bấm kiểm,
/// không ảnh hưởng phần còn lại của Hệ thống.
@MainActor @Observable final class AppUpdater: NSObject, SPUUpdaterDelegate {
    static let releasesPage = URL(string: "https://github.com/phuoclv235/trinh-chieu/releases")

    private(set) var availability: UpdateGate.Availability = .disabled(reason: String(localized: "Đang khởi động."))
    private(set) var previous: PreviousVersion.Info?

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var activity: @MainActor () -> UpdateGate.Activity = { .idle }
    @ObservationIgnored private var postponeTask: Task<Void, Never>?
    @ObservationIgnored private var launchCheckTask: Task<Void, Never>?
    /// Lượt Sparkle đang chạy là lượt kiểm khi mở app (``scheduleLaunchCheck``), không phải lượt 6 giờ.
    @ObservationIgnored private var launchCheckInFlight = false
    @ObservationIgnored private let logger = Logger(.update, "Update")

    /// Phiên bản đang chạy, dạng "0.9.0 (412)".
    var currentVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// Gọi một lần khi cửa sổ chính hiện. `activity` cho biết những gì đang chạy để chặn cập nhật khi trình chiếu.
    func start(activity: @escaping @MainActor () -> UpdateGate.Activity) {
        guard controller == nil else { return }
        self.activity = activity
        previous = PreviousVersion.saved()
        if PreviousVersion.takeFailureMark() {
            // R20: lần quay về trước không thay được bản đang cài; báo sau khi cửa sổ chính hiện xong.
            Task { @MainActor in
                Self.inform(
                    String(localized: "Chưa quay về được bản trước"),
                    String(
                        localized:
                            "Lần trước Hệ thống không thay được bản đang cài nên vẫn chạy bản mới. Hãy tải bản cũ ở trang Mọi bản phát hành."
                    ))
            }
        }
        let info = Bundle.main.infoDictionary ?? [:]
        availability = UpdateGate.availability(
            channel: info["TCUpdateChannel"] as? String, publicKey: info["SUPublicEDKey"] as? String,
            feedURL: info["SUFeedURL"] as? String)
        guard availability == .enabled else { return }
        let controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        do {
            try controller.updater.start()
        } catch {
            availability = .disabled(reason: String(localized: "Bộ cập nhật không khởi động được."))
            logger.error("Sparkle không khởi động: \(error.localizedDescription, privacy: .public)")
            return
        }
        scheduleLaunchCheck()
    }

    /// Mỗi lần mở app đều kiểm bản mới (Phuoc 28/12), không chờ đủ 6 giờ từ lần kiểm trước như lịch của Sparkle.
    /// Kiểm ngầm: chỉ hiện hộp hỏi cài khi có bản mới; mất mạng hay GitHub chậm thì im lặng, app vẫn chạy bình thường.
    /// Đợi `UpdateGate.launchCheckDelay` để cửa sổ chính hiện xong; lúc đó đang trình chiếu thì `mayPerform` bỏ lượt.
    /// Mở app lúc đang trình chiếu thì chờ yên liên tục 10 phút rồi mới kiểm (`UpdateGate.mayRunLaunchCheck`).
    private func scheduleLaunchCheck() {
        launchCheckTask?.cancel()
        launchCheckTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: UpdateGate.launchCheckDelay)
            var firstLook = true
            var quietSince: ContinuousClock.Instant?
            while !Task.isCancelled, let self {
                let now = ContinuousClock.now
                quietSince = UpdateGate.verdict(self.activity()).isAllowed ? (quietSince ?? now) : nil
                if UpdateGate.mayRunLaunchCheck(firstLook: firstLook, quietSince: quietSince, now: now) { break }
                if firstLook { self.logger.info("Mở app lúc đang trình chiếu: kiểm bản mới khi đã yên 10 phút") }
                firstLook = false
                try? await Task.sleep(for: .seconds(15))
            }
            guard !Task.isCancelled, let self, let updater = self.controller?.updater else { return }
            // Sparkle đang tự kiểm theo lịch (quá 6 giờ từ lần trước) thì không kiểm chồng.
            guard !updater.sessionInProgress else { return }
            self.logger.info("Kiểm bản mới khi mở app")
            self.launchCheckInFlight = true
            updater.checkForUpdatesInBackground()
        }
    }

    /// Bấm "Kiểm tra cập nhật…". Đang trình chiếu thì báo lý do, không mở hộp thoại Sparkle.
    func checkForUpdates() {
        if case .disabled(let reason) = availability {
            Self.inform(String(localized: "Không kiểm tra cập nhật được"), reason)
            return
        }
        if case .blocked(let reasons) = UpdateGate.verdict(activity()) {
            Self.inform(
                String(localized: "Đang trình chiếu"),
                String(localized: "Hệ thống chỉ kiểm và cài bản mới khi không có gì đang phát.\n\n")
                    + reasons.joined(separator: "\n")
                    + String(localized: "\n\nHãy thử lại sau buổi nhóm."))
            return
        }
        controller?.checkForUpdates(nil)
    }

    /// Bấm "Quay về bản …". Hỏi lại trước khi thoát.
    func restorePrevious() {
        guard let previous = PreviousVersion.saved() else {
            Self.inform(
                String(localized: "Chưa có bản trước"),
                String(localized: "Bản trước được lưu tự động lần đầu Hệ thống cài bản mới."))
            return
        }
        if case .blocked(let reasons) = UpdateGate.verdict(activity()) {
            let text = String(localized: "Hãy quay về bản trước sau buổi nhóm.\n\n") + reasons.joined(separator: "\n")
            Self.inform(String(localized: "Đang trình chiếu"), text)
            return
        }
        let alert = NSAlert()
        alert.messageText = UIText.s("Quay về bản %@ (%@)?", "\(previous.version)", "\(previous.build)")
        alert.informativeText =
            UIText.s(
                "Hệ thống sẽ thoát, thay bản %@ bằng bản trước rồi mở lại. Thư viện, cài đặt và khoá ",
                "\(currentVersion)")
            + String(
                localized: """
                    API giữ nguyên. Nếu bản mới đã chuyển đổi tệp sang định dạng mới, bản cũ của tệp nằm cạnh tệp đó \
                    với đuôi .bak.\n\nLần kiểm sau, bản mới sẽ được đề nghị lại: bấm \"Bỏ qua bản này\" nếu muốn ở lại \
                    bản trước.
                    """)
        alert.addButton(withTitle: String(localized: "Quay về bản trước"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try PreviousVersion.restore(previous)
        } catch PreviousVersion.RestoreError.notWritable(let folder) {
            logger.error("Không quay về bản trước: không ghi được vào \(folder, privacy: .public)")
            Self.inform(
                String(localized: "Không quay về bản trước được"),
                UIText.s(
                    "Tài khoản này không ghi được vào thư mục %@. Đăng nhập tài khoản quản trị rồi thử lại, hoặc tải bản cũ ở trang Mọi bản phát hành.",
                    folder))
        } catch {
            logger.error("Không quay về bản trước: \(error.localizedDescription, privacy: .public)")
            Self.inform(
                String(localized: "Không quay về bản trước được"),
                String(localized: "Hãy tải bản cũ ở trang Mọi bản phát hành."))
        }
    }

    func openReleasesPage() {
        guard let page = Self.releasesPage else { return }
        NSWorkspace.shared.open(page)
    }

    private static func inform(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: String(localized: "Đóng"))
        alert.runModal()
    }

    // MARK: - SPUUpdaterDelegate (Sparkle gọi trên luồng chính)

    /// Kiểm tự động khi đang trình chiếu thì bỏ lượt này; Sparkle thử lại ở lượt hẹn sau.
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        if case .blocked(let reasons) = UpdateGate.verdict(activity()) {
            throw NSError(
                domain: "TrinhChieu.Update", code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: String(localized: "Đang trình chiếu. ") + reasons.joined(separator: " ")
                ])
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        launchCheckInFlight = false
    }

    /// Lưu bản đang chạy làm bản trước. Lỗi chép không chặn việc cài (chỉ mất đường quay về lần này).
    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        do {
            try PreviousVersion.save()
        } catch {
            logger.error("Không lưu được bản trước: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Bắt đầu trình chiếu giữa lúc Sparkle sắp khởi động lại để cài: hoãn tới khi hết trình chiếu.
    func updater(
        _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        guard !UpdateGate.verdict(activity()).isAllowed else { return false }
        logger.info("Hoãn cài bản mới tới khi hết trình chiếu")
        let handler = UncheckedHandler(run: installHandler)
        postponeTask?.cancel()
        postponeTask = Task { @MainActor [weak self] in
            // Chỉ cài khi đã yên liên tục `UpdateGate.relaunchQuietPeriod`; bận lại thì đếm lại từ đầu (R1).
            var quietSince: ContinuousClock.Instant?
            while let self, !Task.isCancelled {
                let now = ContinuousClock.now
                if UpdateGate.verdict(self.activity()).isAllowed {
                    quietSince = quietSince ?? now
                } else {
                    quietSince = nil
                }
                if UpdateGate.mayRelaunch(quietSince: quietSince, now: now) { break }
                try? await Task.sleep(for: .seconds(5))
            }
            guard !Task.isCancelled, let self else { return }
            self.logger.info("Đã yên đủ lâu: khởi động lại để cài bản mới")
            handler.run()
        }
        return true
    }
}

// MARK: - SPUStandardUserDriverDelegate (hộp "Có bản mới" của Sparkle)

/// Giao thức này của Sparkle không khai báo luồng chính (khác `SPUUpdaterDelegate`), nhưng bộ hiện hộp chuẩn luôn gọi
/// trên luồng chính: `@preconcurrency` để Swift 6 kiểm điều đó lúc chạy.
extension AppUpdater: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Lượt kiểm khi mở app tìm thấy bản mới mà Sparkle định hoãn hộp (quá 3 giây "vừa mở app" của Sparkle): Hệ thống
    /// tự đưa hộp lên ngay (``standardUserDriverWillHandleShowingUpdate(_:forUpdate:state:)``).
    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        !UpdateGate.showsLaunchUpdateItself(
            immediateFocus: immediateFocus, fromLaunchCheck: launchCheckInFlight, appActive: NSApp.isActive)
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate else { return }
        logger.info("Có bản mới \(update.displayVersionString, privacy: .public): hiện hộp hỏi ngay khi mở app")
        // Gọi kiểm khi hộp đã sẵn thì Sparkle chỉ đưa hộp đó lên trước (`showUpdateInFocus`), không kiểm lại.
        // Chờ một vòng chạy để Sparkle ghi xong trạng thái đang hiện bản mới.
        Task { @MainActor [weak self] in
            self?.controller?.updater.checkForUpdates()
        }
    }
}

/// Sparkle gọi khối cài trên luồng chính; bọc lại để mang qua `Task` (Swift 6).
private struct UncheckedHandler: @unchecked Sendable {
    let run: () -> Void
}
