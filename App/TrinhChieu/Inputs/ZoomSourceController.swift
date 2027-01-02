import AppKit
import CoreGraphics
import CoreModel
import IOSurface
import Metal
import Observation
import RenderEngine
import ScreenCaptureKit
import os

/// Một cửa sổ Zoom có thể chọn làm nguồn.
struct ZoomWindowCandidate: Identifiable, Equatable {
    let id: CGWindowID
    let title: String
    let size: CGSize
    var thumbnail: CGImage?

    static func == (lhs: ZoomWindowCandidate, rhs: ZoomWindowCandidate) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.size == rhs.size
            && (lhs.thumbnail == nil) == (rhs.thumbnail == nil)
    }
}

/// Cài đặt Nguồn Zoom (TZ.3): vùng cắt và tiêu đề cửa sổ đã chọn lần trước. Đọc khoan dung.
struct ZoomSourceSettings: Codable, Equatable, Sendable {
    /// Vùng cắt đặt sẵn: bỏ thanh trên 8% và thanh nút dưới 10% của cửa sổ Zoom.
    static let zoomBarsCrop = UnitRect(x: 0, y: 0.08, width: 1, height: 0.82)

    var crop: UnitRect = .full
    /// Tiêu đề cửa sổ đã chọn; lần sau tự chọn lại khi chỉ có một cửa sổ khớp.
    var windowTitle: String?

    init(crop: UnitRect = .full, windowTitle: String? = nil) {
        self.crop = crop
        self.windowTitle = windowTitle
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        crop = ((try? container.decodeIfPresent(UnitRect.self, forKey: .crop)) ?? nil) ?? .full
        windowTitle = (try? container.decodeIfPresent(String.self, forKey: .windowTitle)) ?? nil
    }
}

/// Tìm cửa sổ Zoom, xin quyền, chụp cửa sổ làm nguồn vào `zoom-window` (TZ.3).
@MainActor @Observable final class ZoomSourceController {
    enum Phase: Equatable {
        /// Chưa hỏi quyền Ghi màn hình (hiện một câu giải thích trước khi macOS hỏi).
        case needsPermission
        /// macOS đã chặn quyền.
        case denied
        case zoomNotRunning
        case choosing([ZoomWindowCandidate])
        /// Đã chọn cửa sổ, đang chụp (chưa chắc đã lên màn).
        case ready(title: String)
        /// Mất hình (cửa sổ đóng, thu nhỏ): giữ khung cuối, thử nối lại mỗi 2 giây.
        case lost(title: String)
    }

    /// Mã gói của Zoom trên macOS.
    static let zoomBundleID = "us.zoom.xos"
    static let minimumWindowSize = CGSize(width: 320, height: 180)

    private(set) var phase: Phase = .needsPermission
    /// Hộp chọn cửa sổ, khung cắt hoặc xin quyền đang mở.
    var isPresentingSetup = false
    /// Đang ở bước khung cắt của hộp.
    var isCropping = false
    /// Ảnh mới nhất của cửa sổ đang chọn (cho khung cắt và ảnh xem trước khi rê chuột).
    private(set) var previewImage: CGImage?

    let hub = InputFrameHub()
    @ObservationIgnored private var source: WindowCaptureSource?
    @ObservationIgnored private var selectedWindowID: CGWindowID?
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var settings: @MainActor () -> ZoomSourceSettings = { ZoomSourceSettings() }
    @ObservationIgnored private var saveSettings: @MainActor (ZoomSourceSettings) -> Void = { _ in }
    @ObservationIgnored private let logger = Logger(.input, "ZoomSource")

    /// Gắn đọc ghi cài đặt.
    func configure(
        settings: @escaping @MainActor () -> ZoomSourceSettings,
        save: @escaping @MainActor (ZoomSourceSettings) -> Void
    ) {
        self.settings = settings
        saveSettings = save
        // Trước đây ô "Nhận về" đứng ở `.needsPermission` tới khi bấm Nguồn Zoom, nên đòi "Cấp quyền…" cả khi quyền
        // đã bật (Phuoc 30/12). Có quyền thì đọc ngay danh sách cửa sổ Zoom (không tự bắt hình).
        Task { await refreshPermission(userInitiated: false) }
    }

    /// Đọc lại quyền khi đang ở bước xin quyền: đã có (kể cả vừa bật lúc app đang chạy) thì sang bước chọn cửa sổ.
    /// `userInitiated`: bạn vừa bấm nút, nên hỏi thẳng ScreenCaptureKit thay vì chỉ đọc preflight của macOS.
    func refreshPermission(userInitiated: Bool) async {
        switch phase {
        case .needsPermission, .denied: break
        default: return
        }
        let granted =
            userInitiated ? await ScreenCaptureAccess.confirm(userInitiated: true) : ScreenCaptureAccess.isGranted
        guard granted else { return }
        await refreshWindows(autoSelect: false)
    }

    /// App vừa được kích hoạt lại khi hộp đang ở bước xin quyền: chỉ hỏi ScreenCaptureKit nếu bạn vừa bấm mở Cài đặt hệ
    /// thống, nên bấm qua lại giữa các app không làm hộp xin quyền của macOS hiện lặp (Phuoc 02/01/2027).
    func refreshPermissionAfterSettings() async {
        switch phase {
        case .needsPermission, .denied: break
        default: return
        }
        guard await ScreenCaptureAccess.confirmAfterSettings() else { return }
        await refreshWindows(autoSelect: false)
    }

    /// Vùng cắt hiện tại.
    var crop: UnitRect { settings().crop }

    /// Nguồn đã sẵn (đã chọn cửa sổ, có quyền).
    var isReady: Bool {
        switch phase {
        case .ready, .lost: return true
        default: return false
        }
    }

    /// Dòng phụ trên nút lớp "Nguồn Zoom".
    func detail(isLive: Bool) -> String {
        switch phase {
        case .lost: return String(localized: "Picture lost · holding last frame")
        case .ready(let title):
            return isLive
                ? String(format: String(localized: "On screen · %@"), title)
                : String(format: String(localized: "Ready · %@"), title)
        case .needsPermission, .denied: return String(localized: "Needs screen recording permission")
        case .zoomNotRunning: return String(localized: "Zoom is not open")
        case .choosing: return String(localized: "Choose a Zoom window")
        }
    }

    // MARK: - Quyền và tìm cửa sổ

    /// Bấm nút lớp lần đầu hoặc chưa sẵn: kiểm quyền, tìm cửa sổ, mở hộp thiết lập khi cần. Trả `true` khi đã sẵn.
    @discardableResult func prepare() async -> Bool {
        if isReady { return true }
        guard await ScreenCaptureAccess.confirm(userInitiated: true) else {
            phase = .needsPermission
            isPresentingSetup = true
            return false
        }
        await refreshWindows(autoSelect: true)
        if isReady { return true }
        isPresentingSetup = true
        return false
    }

    /// Người dùng bấm "Tiếp" ở bước giải thích: macOS hỏi quyền (chỉ hỏi một lần; đã từ chối thì không hỏi lại).
    func requestPermission() async {
        // Không viết `a || await b`: vế phải của `||` là autoclosure không nhận `await` (CI-81).
        var granted = CGRequestScreenCaptureAccess()
        if !granted { granted = await ScreenCaptureAccess.confirm(userInitiated: true) }
        if granted {
            await refreshWindows(autoSelect: false)
        } else {
            phase = .denied
        }
    }

    /// Mở đúng trang Ghi màn hình trong Cài đặt hệ thống.
    func openSystemSettings() {
        ScreenCaptureAccess.expectGrant()
        let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        if let url { NSWorkspace.shared.open(url) }
    }

    /// Liệt kê cửa sổ Zoom đang hiện. `autoSelect`: chỉ có một cửa sổ khớp tiêu đề lần trước (hoặc chỉ một cửa sổ)
    /// thì chọn luôn.
    func refreshWindows(autoSelect: Bool) async {
        let windows: [SCWindow]
        do {
            windows = try await Self.zoomWindows()
        } catch {
            logger.error("Không liệt kê được cửa sổ: \(String(describing: error), privacy: .public)")
            phase = ScreenCaptureAccess.isGranted ? .zoomNotRunning : .denied
            return
        }
        guard !windows.isEmpty else {
            phase = .zoomNotRunning
            return
        }
        if autoSelect,
            let pick = Self.autoPick(windows.map { ($0.windowID, $0.title ?? "") }, remembered: settings().windowTitle),
            let window = windows.first(where: { $0.windowID == pick })
        {
            await start(window)
            return
        }
        var candidates = windows.map {
            ZoomWindowCandidate(id: $0.windowID, title: Self.title(of: $0), size: $0.frame.size, thumbnail: nil)
        }
        phase = .choosing(candidates)
        for (index, window) in windows.enumerated() {
            candidates[index].thumbnail = await Self.snapshot(window, width: 480)
            if case .choosing = phase { phase = .choosing(candidates) }
        }
    }

    /// Chọn tự động: nhớ tiêu đề lần trước và chỉ một cửa sổ có tiêu đề đó, hoặc chỉ có một cửa sổ.
    nonisolated static func autoPick(_ windows: [(id: CGWindowID, title: String)], remembered: String?) -> CGWindowID? {
        if let remembered {
            let matches = windows.filter { $0.title == remembered }
            if matches.count == 1 { return matches[0].id }
        }
        return windows.count == 1 ? windows[0].id : nil
    }

    /// Chọn một cửa sổ trong hộp chọn rồi sang bước khung cắt.
    func choose(_ candidate: ZoomWindowCandidate) async {
        guard let window = try? await Self.zoomWindows().first(where: { $0.windowID == candidate.id }) else {
            await refreshWindows(autoSelect: false)
            return
        }
        await start(window)
        isCropping = true
    }

    /// Lưu vùng cắt mới. Đang lên màn thì ghim lại để vùng cắt mới có hiệu lực ngay.
    func saveCrop(_ crop: UnitRect) {
        var value = settings()
        value.crop = crop
        saveSettings(value)
    }

    /// Ref hiện tại cho `ShowContentProvider.inputRef(for:)`.
    var inputRef: InputRef? {
        isReady ? InputRef(id: .zoomWindow, crop: settings().crop) : nil
    }

    // MARK: - Chụp

    private func start(_ window: SCWindow) async {
        reconnectTask?.cancel()
        let title = Self.title(of: window)
        do {
            let capture: WindowCaptureSource
            if let source {
                capture = source
            } else {
                guard let device = MTLCreateSystemDefaultDevice() else { return }
                capture = try WindowCaptureSource(id: .zoomWindow, device: device)
                capture.onStateChange = { [weak self] state in
                    Task { @MainActor in self?.captureStateChanged(state) }
                }
                source = capture
                hub.register(capture)
            }
            let scale = Self.backingScale(forWindowFrame: window.frame)
            // SCWindow chỉ đọc; ScreenCaptureKit dùng nó trên luồng của mình để dựng bộ lọc.
            nonisolated(unsafe) let captured = window
            try await capture.start(window: captured, scale: scale)
            selectedWindowID = window.windowID
            var value = settings()
            value.windowTitle = window.title ?? value.windowTitle
            saveSettings(value)
            phase = .ready(title: title)
            previewImage = await Self.snapshot(window, width: 960)
        } catch {
            logger.error("Không chụp được cửa sổ Zoom: \(String(describing: error), privacy: .public)")
            phase = ScreenCaptureAccess.isGranted ? .lost(title: title) : .denied
            scheduleReconnect(title: title)
        }
    }

    /// Z30: `SCWindow.frame` theo toạ độ Core Graphics (gốc trên trái màn chính, trục y đi xuống), `NSScreen.frame` theo
    /// toạ độ Cocoa (gốc dưới trái, y đi lên): đổi trước khi so, chọn màn chứa phần lớn cửa sổ.
    static func backingScale(forWindowFrame frame: CGRect) -> CGFloat {
        let screens = NSScreen.screens
        guard let main = screens.first else { return 2 }
        let cocoa = CGRect(
            x: frame.minX, y: main.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        let best = screens.max { a, b in
            a.frame.intersection(cocoa).area < b.frame.intersection(cocoa).area
        }
        guard let best, !best.frame.intersection(cocoa).isNull else { return main.backingScaleFactor }
        return best.backingScaleFactor
    }

    private func captureStateChanged(_ state: WindowCaptureSource.State) {
        switch state {
        case .lost:
            let title: String
            switch phase {
            case .ready(let current), .lost(let current): title = current
            default: return
            }
            phase = .lost(title: title)
            scheduleReconnect(title: title)
        case .running:
            if case .lost(let title) = phase { phase = .ready(title: title) }
        case .idle:
            break
        }
    }

    /// Mỗi 2 giây tìm lại cửa sổ cùng ứng dụng (ưu tiên cùng tiêu đề) và nối lại.
    private func scheduleReconnect(title: String) {
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled, case .lost = self.phase else { return }
                guard let windows = try? await Self.zoomWindows(), !windows.isEmpty else { continue }
                let window =
                    windows.first { $0.windowID == self.selectedWindowID }
                    ?? windows.first { Self.title(of: $0) == title } ?? windows[0]
                await self.start(window)
                if case .ready = self.phase { return }
            }
        }
    }

    /// Bề mặt IOSurface của khung chụp mới nhất (dùng chung với đầu ra, không chụp thêm); `nil` khi chưa có khung.
    /// Nguồn mất hình thì vẫn là khung cuối.
    func latestSurface() -> IOSurface? {
        source?.latestFrame()?.texture.iosurface
    }

    /// Ảnh xem trước mới cho khi rê chuột lên nút lớp (tối đa mỗi giây một lần).
    func refreshPreview() async {
        guard isReady, let id = selectedWindowID,
            let window = try? await Self.zoomWindows().first(where: { $0.windowID == id })
        else { return }
        previewImage = await Self.snapshot(window, width: 480)
    }

    // MARK: - ScreenCaptureKit

    /// Hộp không kiểm Sendable: SDK macOS 15 chưa đánh dấu `SCShareableContent` là Sendable, nên kết quả từ luồng
    /// của ScreenCaptureKit đi qua hộp này về luồng chính (chỉ đọc).
    private struct ShareableBox: @unchecked Sendable {
        let content: SCShareableContent
    }

    /// Hàm gọi lại của ScreenCaptureKit chạy trên hàng đợi XPC nền (replayd), nên phải `@Sendable`: closure viết trong
    /// lớp `@MainActor` mà không đánh dấu thì Swift 6 coi là thuộc MainActor và dừng app khi nó chạy ở luồng khác (app
    /// văng khi bấm Nguồn Zoom lúc chưa vào phòng, 0.9.29, 21/12).
    private static func shareableContent() async throws -> SCShareableContent {
        let box: ShareableBox = try await withCheckedThrowingContinuation { continuation in
            SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { @Sendable content, error in
                if let content {
                    ScreenCaptureAccess.noteSucceeded()
                    continuation.resume(returning: ShareableBox(content: content))
                } else {
                    continuation.resume(throwing: error ?? CancellationError())
                }
            }
        }
        return box.content
    }

    private static func zoomWindows() async throws -> [SCWindow] {
        let content = try await shareableContent()
        return content.windows.filter { window in
            window.owningApplication?.bundleIdentifier == zoomBundleID
                && window.frame.width >= minimumWindowSize.width && window.frame.height >= minimumWindowSize.height
                && window.windowLayer == 0
        }
    }

    private static func title(of window: SCWindow) -> String {
        let raw = window.title?.trimmingCharacters(in: .whitespaces) ?? ""
        return raw.isEmpty ? String(localized: "Zoom meeting") : raw
    }

    private static func snapshot(_ window: SCWindow, width: CGFloat) async -> CGImage? {
        let configuration = SCStreamConfiguration()
        let aspect = window.frame.height / max(window.frame.width, 1)
        configuration.width = Int(width)
        configuration.height = Int((width * aspect).rounded())
        configuration.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        // Bản completion handler: SDK macOS 15 chưa đánh dấu SCContentFilter là Sendable cho bản async. Hàm gọi lại chạy
        // trên hàng đợi nền nên phải `@Sendable` (xem `shareableContent`).
        let box: ImageBox = await withCheckedContinuation { continuation in
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) {
                @Sendable image, _ in
                continuation.resume(returning: ImageBox(image: image))
            }
        }
        return box.image
    }

    private struct ImageBox: @unchecked Sendable {
        let image: CGImage?
    }
}

extension CGRect {
    /// Diện tích; hình rỗng hay `null` là 0.
    fileprivate var area: CGFloat { isNull ? 0 : width * height }
}
