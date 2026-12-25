import AppKit
import CoreModel
import Foundation
import Observation
import RenderEngine
import SystemExtensions
import os

/// Trạng thái camera ảo trên giao diện (TZ.2).
enum VirtualCameraState: Equatable, Sendable {
    /// Chưa cài tiện ích.
    case notInstalled
    /// Đã gửi yêu cầu cài, chờ bạn duyệt trong Cài đặt hệ thống.
    case needsApproval
    /// Vừa cài xong trong lần chạy này nhưng ứng dụng chưa thấy camera: macOS chỉ nạp danh sách camera lúc ứng dụng
    /// khởi động, nên phải thoát và mở lại.
    case needsRelaunch
    /// Đã cài, chưa phần mềm nào mở camera.
    case installed
    /// Có phần mềm đang mở camera.
    case inUse(clients: Int)
    /// Cài, gỡ hoặc nối lỗi.
    case failed(String)

    /// Camera đã cài (có hay không có người dùng).
    var isInstalled: Bool {
        switch self {
        case .installed, .inUse: return true
        case .notInstalled, .needsApproval, .needsRelaunch, .failed: return false
        }
    }

    /// Có phần mềm đang dùng.
    var isInUse: Bool {
        if case .inUse = self { return true }
        return false
    }

    /// Tính trạng thái từ một lần dò thiết bị và yêu cầu cài đang chờ (nếu có). Thuần, test được.
    static func from(
        devicePresent: Bool, clients: Int, awaitingApproval: Bool, installedThisRun: Bool = false
    ) -> VirtualCameraState {
        if devicePresent {
            return clients > 0 ? .inUse(clients: clients) : .installed
        }
        if awaitingApproval {
            return .needsApproval
        }
        return installedThisRun ? .needsRelaunch : .notInstalled
    }
}

/// Cài, gỡ và nối camera ảo với đầu ra bề mặt của lõi dựng hình.
///
/// Dò thiết bị mỗi giây trên hàng đợi nền (API CoreMediaIO có thể chậm khi tiện ích đang khởi động), rồi bật vòng vẽ
/// bề mặt chỉ khi có phần mềm mở camera. Lỗi của camera ảo chỉ hiện ở dòng Camera ảo trong Cài đặt, không ảnh hưởng
/// đầu ra khác.
@MainActor @Observable final class VirtualCameraController {
    private(set) var state: VirtualCameraState = .notInstalled
    /// Đang chờ hệ thống trả lời yêu cầu cài hoặc gỡ.
    private(set) var isBusy = false

    /// Mã đầu ra cố định của camera ảo.
    static let outputID = OutputID("virtual-camera")
    /// Cỡ hình gửi sang tiện ích. Phần mềm họp chọn 720 thì tiện ích tự thu nhỏ.
    static let pixelSize = PixelSize(width: 1920, height: 1080)

    @ObservationIgnored private weak var engine: RenderEngine?
    @ObservationIgnored private let sink = VirtualCameraSink()
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var surfaceAttached = false
    @ObservationIgnored private var surfaceActive = false
    @ObservationIgnored private var awaitingApproval = false
    /// Hệ thống báo cài xong trong lần chạy này (sau khi bạn duyệt).
    @ObservationIgnored private var installedThisRun = false
    /// Z27: yêu cầu đang chạy là gỡ (xong thì không báo "cần mở lại").
    @ObservationIgnored private var removing = false
    @ObservationIgnored private var delegate: RequestDelegate?
    @ObservationIgnored private let pollQueue = DispatchQueue(label: "app.trinhchieu.virtualcamera.poll", qos: .utility)
    @ObservationIgnored private let logger = Logger(.output, "VirtualCamera")

    /// Mã gói của tiện ích đi kèm bản ứng dụng đang chạy.
    private static var extensionID: String {
        VirtualCameraIdentity.extensionBundleID(hostBundleID: Bundle.main.bundleIdentifier)
    }

    /// Ứng dụng đang nằm trong `/Applications`: điều kiện để hệ thống cho cài tiện ích.
    var isInApplicationsFolder: Bool {
        Self.isInApplicationsFolder(Bundle.main.bundleURL)
    }

    nonisolated static func isInApplicationsFolder(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return path.hasPrefix("/Applications/")
    }

    /// Bắt đầu dò. Gọi một lần sau khi lõi dựng hình sẵn sàng.
    func start(engine: RenderEngine) {
        guard self.engine == nil else { return }
        self.engine = engine
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollOnce()
                // Z23: chưa cài camera (và không đang chờ cài, duyệt) thì dò thưa, 10 giây một lần.
                try? await Task.sleep(for: .seconds(self?.pollInterval ?? 1))
            }
        }
    }

    /// Dừng dò, đóng luồng nhận, gỡ đầu ra bề mặt (khi thoát).
    func stop() {
        pollTask?.cancel()
        pollTask = nil
        detachSurface()
        let sink = sink
        pollQueue.async { sink.disconnect() }
    }

    // MARK: - Cài, gỡ

    func install() {
        removing = false
        submit(
            OSSystemExtensionRequest.activationRequest(
                forExtensionWithIdentifier: Self.extensionID, queue: .main))
    }

    func uninstall() {
        installedThisRun = false
        removing = true
        detachSurface()
        submit(
            OSSystemExtensionRequest.deactivationRequest(
                forExtensionWithIdentifier: Self.extensionID, queue: .main))
    }

    /// Mở Cài đặt hệ thống ở trang Phần mở rộng để bạn bật camera.
    func openExtensionSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
            "x-apple.systempreferences:com.apple.preferences.extensions",
        ]
        for text in urls {
            if let url = URL(string: text), NSWorkspace.shared.open(url) { return }
        }
    }

    /// Thoát và mở lại ứng dụng để macOS nạp camera vừa cài. Thoát theo đường thường (ghi thư viện như ⌘Q); một tiến
    /// trình nhỏ chờ 1 giây rồi mở lại đúng gói đang chạy.
    func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Z27: chờ đúng tiến trình này thoát hẳn (ghi thư viện có thể lâu hơn 1 giây; tối đa 60 giây) rồi mới mở lại,
        // không thì `open` gặp app còn chạy và không làm gì.
        process.arguments = [
            "-c",
            "i=0; while kill -0 \"$1\" 2>/dev/null && [ $i -lt 300 ]; do sleep 0.2; i=$((i+1)); done; /usr/bin/open \"$0\"",
            Bundle.main.bundleURL.path, String(ProcessInfo.processInfo.processIdentifier),
        ]
        do {
            try process.run()
        } catch {
            logger.error("Không mở lại được: \(String(describing: error), privacy: .public)")
            return
        }
        NSApp.terminate(nil)
    }

    /// Mở thư mục Ứng dụng trong Finder.
    func openApplicationsFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true))
    }

    private func submit(_ request: OSSystemExtensionRequest) {
        let delegate = RequestDelegate { [weak self] outcome in
            self?.handle(outcome)
        }
        self.delegate = delegate
        request.delegate = delegate
        isBusy = true
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    private func handle(_ outcome: RequestDelegate.Outcome) {
        switch outcome {
        case .needsApproval:
            awaitingApproval = true
            isBusy = false
            state = .needsApproval
        case .completed:
            awaitingApproval = false
            installedThisRun = !removing
            removing = false
            isBusy = false
            Task { await pollOnce() }
        case .failed(let message):
            awaitingApproval = false
            removing = false
            isBusy = false
            state = .failed(message)
            logger.error("Camera ảo lỗi: \(message, privacy: .public)")
        }
    }

    // MARK: - Dò và nối

    private var pollInterval: Double {
        lastProbePresent || isBusy || awaitingApproval || installedThisRun ? 1 : 10
    }

    @ObservationIgnored private var lastProbePresent = false

    private func pollOnce() async {
        let sink = sink
        let probe = await withCheckedContinuation { continuation in
            pollQueue.async { continuation.resume(returning: sink.poll()) }
        }
        apply(probe)
    }

    private func apply(_ probe: VirtualCameraSink.Probe) {
        lastProbePresent = probe.devicePresent
        if probe.devicePresent {
            awaitingApproval = false
            attachSurfaceIfNeeded()
        } else {
            detachSurface()
        }
        let next = VirtualCameraState.from(
            devicePresent: probe.devicePresent, clients: probe.clients, awaitingApproval: awaitingApproval,
            installedThisRun: installedThisRun)
        // Lỗi cài giữ nguyên cho tới khi thiết bị xuất hiện hoặc bạn bấm lại.
        if case .failed = state, !probe.devicePresent {
            return
        }
        if next != state {
            state = next
        }
        let active = probe.clients > 0 && surfaceAttached
        if active != surfaceActive {
            surfaceActive = active
            engine?.setSurfaceOutputActive(Self.outputID, active)
            logger.info("Vòng vẽ camera ảo \(active ? "chạy" : "dừng", privacy: .public)")
        }
    }

    private func attachSurfaceIfNeeded() {
        guard !surfaceAttached, let engine else { return }
        let sink = sink
        do {
            try engine.attachSurfaceOutput(
                id: Self.outputID, role: .broadcast, pixelSize: Self.pixelSize,
                frameRate: Float(VirtualCameraIdentity.frameRate)
            ) { buffer, time in
                sink.send(buffer, time: time)
            }
            surfaceAttached = true
            surfaceActive = false
        } catch {
            state = .failed(String(describing: error))
            logger.error("Không gắn được đầu ra camera ảo: \(String(describing: error), privacy: .public)")
        }
    }

    private func detachSurface() {
        guard surfaceAttached else { return }
        engine?.detachOutput(Self.outputID)
        surfaceAttached = false
        surfaceActive = false
    }
}

/// Nhận trả lời của hệ thống cho yêu cầu cài, gỡ. Yêu cầu gửi với `queue: .main` nên trả lời về luồng chính.
private final class RequestDelegate: NSObject, OSSystemExtensionRequestDelegate, @unchecked Sendable {
    enum Outcome: Sendable {
        case needsApproval
        case completed
        case failed(String)
    }

    private let onOutcome: @MainActor (Outcome) -> Void

    init(onOutcome: @escaping @MainActor (Outcome) -> Void) {
        self.onOutcome = onOutcome
    }

    func request(
        _ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension ext: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        .replace
    }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        deliver(.needsApproval)
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        deliver(.completed)
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: any Error) {
        deliver(.failed(Self.message(for: error)))
    }

    private func deliver(_ outcome: Outcome) {
        let onOutcome = onOutcome
        DispatchQueue.main.async {
            MainActor.assumeIsolated { onOutcome(outcome) }
        }
    }

    /// Lời báo tiếng Việt cho các lỗi thường gặp.
    static func message(for error: any Error) -> String {
        let code = (error as NSError).code
        switch OSSystemExtensionError.Code(rawValue: code) {
        case .unsupportedParentBundleLocation:
            return String(localized: "Move the app to the Applications folder, then open it again.")
        case .missingEntitlement, .codeSignatureInvalid, .validationFailed:
            return String(localized: "This build is not signed for the virtual camera. Use a signed build.")
        case .requestCanceled:
            return String(localized: "The request was cancelled.")
        case .authorizationRequired:
            return String(localized: "macOS did not allow the install. Approve it in System Settings.")
        default:
            return error.localizedDescription
        }
    }
}
