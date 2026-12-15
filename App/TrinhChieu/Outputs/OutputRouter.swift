import AppKit
import CoreGraphics
import CoreModel
import Observation
import RenderEngine
import os

/// Gắn đầu ra theo cài đặt và giữ chúng đúng màn: cắm, rút, đổi sắp xếp màn, kéo cửa sổ chính sang màn khác.
@MainActor @Observable final class OutputRouter {
    /// Các màn đang cắm, theo thứ tự hiển thị.
    private(set) var displays: [DisplayDescriptor] = []
    /// Vai đang có hình trên một màn thật.
    private(set) var attached: [OutputRole: DisplayDescriptor] = [:]
    private(set) var missing: [OutputAssignment] = []
    private(set) var blocked: [OutputAssignment] = []
    /// Gắn đầu ra lỗi (ví dụ không tạo được vòng vẽ): mã màn → lời báo.
    private(set) var attachFailures: [String: String] = [:]
    /// Màn đang chứa cửa sổ chính.
    private(set) var controlDisplayUUID: String?
    /// Gọi khi màn mang một vai đổi (gắn, gỡ, đổi độ phân giải), để khung vẽ theo màn được tính lại.
    @ObservationIgnored var onAttachedChange: (@MainActor () -> Void)?
    /// Gọi khi danh sách màn đã gán mà đang vắng đổi (để ghi thiết bị rớt vào nhật ký sự cố, TR.6).
    @ObservationIgnored var onMissingChange: (@MainActor ([OutputAssignment]) -> Void)?
    /// Tình trạng cửa sổ phát (TZ.1), cho đèn "Phát" trên thanh công cụ.
    private(set) var broadcast: BroadcastStatus = .off
    /// Gọi khi cửa sổ phát dời hoặc đổi cỡ (đã gộp 0,5 giây), để lưu khung.
    @ObservationIgnored var onBroadcastFrameChange: (@MainActor (CGRect) -> Void)?
    /// Mã đầu ra cố định của cửa sổ phát.
    static let broadcastID = OutputID("window-broadcast")

    @ObservationIgnored private weak var engine: RenderEngine?
    @ObservationIgnored private var assignments: @MainActor () -> [OutputAssignment] = { [] }
    @ObservationIgnored private var current: [OutputID: OutputPlanner.Target] = [:]
    @ObservationIgnored private var screens: [String: NSScreen] = [:]
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private weak var mainWindow: NSWindow?
    @ObservationIgnored private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "Outputs")
    @ObservationIgnored private var broadcastSettings: @MainActor () -> BroadcastWindowSettings = {
        BroadcastWindowSettings()
    }
    @ObservationIgnored private var broadcastWindow: BroadcastWindow?
    @ObservationIgnored private var pendingFrame: CGRect?
    @ObservationIgnored private var frameSaveTask: Task<Void, Never>?

    init() {
        readScreens()
    }

    /// Bắt đầu gắn đầu ra. `assignments` đọc cài đặt mới nhất mỗi lần tính lại.
    func start(
        engine: RenderEngine, assignments: @escaping @MainActor () -> [OutputAssignment],
        broadcast: @escaping @MainActor () -> BroadcastWindowSettings = { BroadcastWindowSettings() }
    ) {
        self.assignments = assignments
        broadcastSettings = broadcast
        guard self.engine == nil else {
            refresh()
            return
        }
        self.engine = engine
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensDidChange() }
            })
        refresh()
    }

    /// Theo dõi màn chứa cửa sổ chính (gọi khi cửa sổ xuất hiện).
    func observeMainWindow(_ window: NSWindow) {
        guard window !== mainWindow else { return }
        mainWindow = window
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeScreenNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        refresh()
    }

    /// Màn đang cắm theo UUID.
    func screen(for uuid: String) -> NSScreen? {
        screens[uuid]
    }

    /// Vẽ số lớn lên từng màn trong 3 giây, đúng số thứ tự trong Cài đặt.
    func identifyScreens() {
        let ordered = displays.compactMap { screens[$0.uuid] }
        engine?.identifyScreens(ordered, duration: 3)
    }

    /// Tính lại và gắn, gỡ cho khớp cài đặt.
    func refresh() {
        readScreens()
        controlDisplayUUID = mainWindow?.screen.flatMap(Self.uuid(of:))
        guard let engine else { return }
        let plan = OutputPlanner.plan(
            assignments: assignments(), displays: displays, controlDisplayUUID: controlDisplayUUID,
            attached: Set(current.keys))
        for (id, target) in current where plan.outputs[id] != target {
            engine.detachOutput(id)
            current[id] = nil
            logger.info("Gỡ đầu ra \(id.rawValue, privacy: .public)")
        }
        var failures: [String: String] = [:]
        for (id, target) in plan.outputs where current[id] == nil {
            guard let screen = screens[target.display.uuid] else { continue }
            do {
                try engine.attachDisplayOutput(id: id, screen: screen, role: target.role)
                current[id] = target
                logger.info(
                    "Gắn \(target.role.rawValue, privacy: .public) lên \(target.display.name, privacy: .public)")
            } catch {
                failures[target.display.uuid] = String(describing: error)
                logger.error("Gắn đầu ra lỗi: \(String(describing: error), privacy: .public)")
            }
        }
        attachFailures = failures
        refreshBroadcast(engine: engine)
        if plan.missing != missing {
            missing = plan.missing
            onMissingChange?(missing)
        }
        blocked = plan.blocked
        var roles: [OutputRole: DisplayDescriptor] = [:]
        for target in current.values {
            roles[target.role] = target.display
        }
        guard roles != attached else { return }
        attached = roles
        onAttachedChange?()
    }

    /// Gỡ mọi đầu ra (khi thoát).
    func stop() {
        for id in current.keys {
            engine?.detachOutput(id)
        }
        closeBroadcast()
        current.removeAll()
        attached.removeAll()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    // MARK: - Cửa sổ phát

    /// Mở, đóng hoặc mở lại cửa sổ phát cho khớp cài đặt.
    private func refreshBroadcast(engine: RenderEngine) {
        let config = broadcastSettings()
        guard config.enabled else {
            closeBroadcast()
            return
        }
        if let window = broadcastWindow, window.pixelSize == config.pixelSize {
            return
        }
        let frame = broadcastWindow?.window.frame ?? config.frame
        closeBroadcast()
        do {
            let window = try engine.attachWindowOutput(
                id: Self.broadcastID, role: .broadcast, title: String(localized: "System: Broadcast window"),
                pixelSize: config.pixelSize, frame: frame, screen: mainWindow?.screen)
            window.onHealthChange = { [weak self] health in
                self?.broadcast = BroadcastStatus(health)
            }
            window.onFrameChange = { [weak self] frame in
                self?.scheduleFrameSave(frame)
            }
            broadcastWindow = window
            broadcast = BroadcastStatus(window.health)
            logger.info("Mở cửa sổ phát \(Int(config.pixelSize.height))p")
        } catch {
            broadcast = .failed(String(describing: error))
            logger.error("Mở cửa sổ phát lỗi: \(String(describing: error), privacy: .public)")
        }
    }

    private func closeBroadcast() {
        guard let window = broadcastWindow else {
            broadcast = .off
            return
        }
        flushFrameSave(window.window.frame)
        engine?.detachOutput(Self.broadcastID)
        broadcastWindow = nil
        broadcast = .off
    }

    /// Lưu khung sau 0,5 giây không dời nữa (kéo cửa sổ gọi nhiều lần mỗi giây).
    private func scheduleFrameSave(_ frame: CGRect) {
        pendingFrame = frame
        frameSaveTask?.cancel()
        frameSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, let frame = self.pendingFrame else { return }
            self.flushFrameSave(frame)
        }
    }

    private func flushFrameSave(_ frame: CGRect) {
        frameSaveTask?.cancel()
        frameSaveTask = nil
        pendingFrame = nil
        onBroadcastFrameChange?(frame)
    }

    // MARK: - Bên trong

    private func screensDidChange() {
        refresh()
        // Danh sách màn của AppKit có khi cập nhật chậm hơn thông báo một nhịp khi cắm màn qua bộ chuyển: tính lại
        // thêm một lần sau 1 giây.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.refresh()
        }
    }

    private func readScreens() {
        var map: [String: NSScreen] = [:]
        var list: [DisplayDescriptor] = []
        for screen in NSScreen.screens {
            guard let descriptor = Self.descriptor(for: screen) else { continue }
            map[descriptor.uuid] = screen
            list.append(descriptor)
        }
        screens = map
        let ordered = OutputPlanner.ordered(list)
        if ordered != displays {
            displays = ordered
        }
    }

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value
    }

    static func uuid(of screen: NSScreen) -> String? {
        displayID(of: screen).flatMap(uuid(ofDisplay:))
    }

    static func uuid(ofDisplay id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    private static func descriptor(for screen: NSScreen) -> DisplayDescriptor? {
        guard let id = displayID(of: screen), let uuid = uuid(ofDisplay: id) else { return nil }
        let mode = CGDisplayCopyDisplayMode(id)
        return DisplayDescriptor(
            uuid: uuid,
            displayID: id,
            name: screen.localizedName,
            frame: screen.frame,
            pixelWidth: mode?.pixelWidth ?? Int(screen.frame.width * screen.backingScaleFactor),
            pixelHeight: mode?.pixelHeight ?? Int(screen.frame.height * screen.backingScaleFactor),
            refreshRate: screen.maximumFramesPerSecond,
            isBuiltIn: CGDisplayIsBuiltin(id) != 0
        )
    }
}
