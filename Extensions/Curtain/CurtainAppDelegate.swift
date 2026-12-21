import AppKit
import CurtainKit
import IOKit.pwr_mgt
import os

/// Luồng chính của Màn chắn: cửa sổ giữ hình theo UUID màn, chính sách mở lại (`CurtainRelaunchPolicy`), hộp thoại khi
/// thôi không mở nữa (TR.3 mục 1.4 đến 1.6).
@MainActor
final class CurtainAppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu.Curtain", category: "App")
    private var server: CurtainServer?
    private var policy = CurtainRelaunchPolicy(now: ProcessInfo.processInfo.systemUptime)
    private var windows: [String: HoldWindow] = [:]
    /// Màn đầu ra mà Hệ thống báo gần nhất; giữ cả khi màn đang rút để cắm lại thì hiện đúng hình.
    private var displays: Set<String> = []
    private var images: [String: CGImage] = [:]
    private var holding = false
    private var sleepAssertion: IOPMAssertionID = 0
    private var tickTimer: Timer?
    private var alertShowing = false
    private var socketPath: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let appBundleID = Self.appBundleID, let appURL = Self.appURL,
            let path = CurtainNames.socketPath(
                directory: FileManager.default.temporaryDirectory.path, bundleID: appBundleID)
        else {
            logger.error("Màn chắn không nằm trong gói Hệ thống hoặc đường dẫn ổ cắm quá dài: thoát")
            NSApp.terminate(nil)
            return
        }
        logger.info("Màn chắn chạy cho \(appURL.path, privacy: .private)")
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let server = CurtainServer(helperBuild: build)
        server.onEvent = { [weak self] event in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(event) } }
        }
        guard server.start(path: path) else {
            logger.info("Đã có Màn chắn khác đang chạy: thoát")
            NSApp.terminate(nil)
            return
        }
        self.server = server
        socketPath = path
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self, selector: #selector(powerOff), name: NSWorkspace.willPowerOffNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply(.tick) }
        }
    }

    // MARK: - Sự kiện

    private func handle(_ event: CurtainServer.Event) {
        switch event {
        case .appConnected(let window):
            setHolding(false)
            if alertShowing { NSApp.abortModal() }
            apply(.appConnected(crashLoopWindow: window))
        case .appSaidBye:
            apply(.appSaidBye)
        case .connectionLost:
            logger.notice("Hệ thống dừng đột ngột: giữ hình")
            apply(.connectionLost)
        case .displays(let list):
            displays = Set(list)
            for key in images.keys where !displays.contains(key) { images[key] = nil }
            syncWindows()
        case .image(let uuid, let box):
            guard displays.contains(uuid) else { return }
            images[uuid] = box.image
            windows[uuid]?.setImage(box.image)
        }
    }

    private func apply(_ event: CurtainRelaunchPolicy.Event) {
        for action in policy.handle(event, now: ProcessInfo.processInfo.systemUptime) {
            switch action {
            case .hold:
                setHolding(true)
            case .relaunch(let delay):
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    MainActor.assumeIsolated { self?.relaunchApp() }
                }
            case .showGiveUpAlert:
                // Sau luồng hiện tại, để hộp thoại không chặn lần xử lý này.
                DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.showGiveUpAlert() } }
            case .closeWindowsAndExit:
                // Bỏ tệp ổ cắm để thư mục tạm không còn tệp sót (lần sau vẫn nghe lại được nếu sót).
                if let socketPath { unlink(socketPath) }
                for window in windows.values { window.close() }
                windows.removeAll()
                setHolding(false)
                NSApp.terminate(nil)
            }
        }
    }

    @objc private func powerOff() {
        apply(.powerOff)
    }

    @objc private func screensChanged() {
        syncWindows()
    }

    // MARK: - Cửa sổ

    /// Mỗi màn đầu ra đang cắm một cửa sổ, gắn theo UUID; màn rút thì đóng (giữ ảnh), cắm lại thì mở đúng hình.
    private func syncWindows() {
        var screens: [String: NSScreen] = [:]
        for screen in NSScreen.screens {
            if let uuid = HoldWindow.uuid(of: screen) { screens[uuid] = screen }
        }
        for (uuid, window) in windows where !displays.contains(uuid) || screens[uuid] == nil {
            window.close()
            windows[uuid] = nil
        }
        for uuid in displays {
            guard let screen = screens[uuid] else { continue }
            if let window = windows[uuid] {
                window.move(to: screen)
            } else {
                let window = HoldWindow(displayUUID: uuid, screen: screen)
                window.setImage(images[uuid])
                windows[uuid] = window
            }
        }
    }

    private func setHolding(_ value: Bool) {
        guard holding != value else { return }
        holding = value
        if value {
            for window in windows.values { window.bringForward() }
            // Đang giữ hình thì màn không được ngủ.
            let created = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Màn chắn đang giữ hình trên màn đầu ra" as CFString, &sleepAssertion)
            if created != kIOReturnSuccess { sleepAssertion = 0 }
        } else if sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
        }
    }

    // MARK: - Mở lại Hệ thống

    private func relaunchApp() {
        guard let url = Self.appURL, FileManager.default.fileExists(atPath: url.path) else {
            // Đang cài bản mới: không mở lại.
            apply(.bundleMissing)
            return
        }
        logger.notice("Mở lại Hệ thống")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = ["-TCRelaunchedByCurtain", "1"]
        configuration.activates = true
        configuration.addsToRecentItems = false
        // Hàm gọi lại chạy trên hàng đợi nền của LaunchServices: `@Sendable` để Swift 6 không coi là thuộc MainActor
        // (không có thì Màn chắn văng mỗi lần mở lại Hệ thống, 21/12).
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { @Sendable [logger] _, error in
            if let error { logger.error("Không mở lại được Hệ thống: \(error.localizedDescription, privacy: .public)") }
        }
    }

    private func showGiveUpAlert() {
        guard policy.phase == .gaveUp, !alertShowing else { return }
        alertShowing = true
        logger.notice("Thôi mở lại Hệ thống: hiện hộp thoại")
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Hệ thống đã dừng đột ngột và không tự mở lại được."
        alert.informativeText = "Màn đầu ra đang giữ hình cuối."
        // Không nút nào nhận phím Return hay Esc: hộp thoại giành tiêu điểm, phím người trực đang gõ ở cửa sổ khác
        // (Zoom, trình duyệt) không được tự chọn thay (thử trên MacBook 2026-12-16). Phải bấm chuột.
        alert.addButton(withTitle: "Mở lại Hệ thống").keyEquivalent = ""
        alert.addButton(withTitle: "Bỏ hình đang giữ").keyEquivalent = ""
        let response = alert.runModal()
        alertShowing = false
        switch response {
        case .alertFirstButtonReturn:
            logger.notice("Người trực chọn Mở lại Hệ thống")
            apply(.userChoseReopen)
        case .alertSecondButtonReturn:
            logger.notice("Người trực chọn Bỏ hình đang giữ")
            apply(.userChoseDismiss)
        default:
            logger.notice("Hệ thống đã nối lại khi hộp thoại đang hiện: đóng hộp thoại")
            return
        }
    }

    // MARK: - Gói

    /// Màn chắn nằm ở `TrinhChieu.app/Contents/Helpers/TrinhChieuCurtain.app`: chỉ mở đúng gói đang chứa nó.
    static var appURL: URL? {
        let helpers = Bundle.main.bundleURL.deletingLastPathComponent()
        let contents = helpers.deletingLastPathComponent()
        let app = contents.deletingLastPathComponent()
        guard helpers.lastPathComponent == "Helpers", contents.lastPathComponent == "Contents",
            app.pathExtension == "app"
        else { return nil }
        return app
    }

    /// Mã gói của Hệ thống: mã của Màn chắn bỏ đuôi `.Curtain`.
    static var appBundleID: String? {
        guard let own = Bundle.main.bundleIdentifier, own.hasSuffix(".Curtain") else { return nil }
        return String(own.dropLast(".Curtain".count))
    }
}
