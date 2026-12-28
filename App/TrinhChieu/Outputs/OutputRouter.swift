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
    /// Gọi sau mỗi lần tính lại với các đầu ra màn hình đang gắn và cỡ điểm ảnh của chúng (Màn chắn, TR.3).
    @ObservationIgnored var onDisplayOutputsChange: (@MainActor ([CurtainClient.Display]) -> Void)?
    /// Lần gắn kế tiếp chờ khung đứng yên đầu tiên rồi mới hiện (mở lại sau khi sập, TR.3 mục 1.7). Tự tắt sau lần
    /// tính lại đầu tiên.
    @ObservationIgnored var revealNextAttachWhenSettled = false
    /// Giữ màn hình thức khi có đầu ra (N4). `nil`: không giữ (máy con tự lo, `NodeModeController.keepAwake`).
    @ObservationIgnored var displayAwake: DisplayAwake?
    /// Tình trạng cửa sổ phát (TZ.1), cho đèn "Phát" trên thanh công cụ.
    private(set) var broadcast: BroadcastStatus = .off
    /// Gọi khi cửa sổ phát dời hoặc đổi cỡ (đã gộp 0,5 giây), để lưu khung.
    @ObservationIgnored var onBroadcastFrameChange: (@MainActor (CGRect) -> Void)?
    /// Mã đầu ra cố định của cửa sổ phát.
    static let broadcastID = OutputID("window-broadcast")
    /// Nút LIVE đang tắt (T1.25): bạn chủ ý gỡ màn LED khỏi Đầu ra chính. Khác "rớt màn": không cảnh báo, cắm lại
    /// không tự gắn.
    private(set) var isMainHeld = false
    /// Màn LED đã gán cho Đầu ra chính, đang cắm, trong lúc Live tắt (`nil` khi Live bật hay màn đã rút).
    private(set) var heldDisplay: DisplayDescriptor?
    /// Ảnh thử đang bật theo vai (N6 PR 2). Không lưu: mở lại app là không còn ảnh thử.
    private(set) var testPatterns: [OutputRole: TestPattern] = [:]

    @ObservationIgnored private weak var engine: RenderEngine?
    @ObservationIgnored private var assignments: @MainActor () -> [OutputAssignment] = { [] }
    @ObservationIgnored private var mainHold: @MainActor () -> MainOutputHold = { .attached }
    @ObservationIgnored private var blackout: NSWindow?
    @ObservationIgnored private var current: [OutputID: OutputPlanner.Target] = [:]
    @ObservationIgnored private var screens: [String: NSScreen] = [:]
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private weak var mainWindow: NSWindow?
    @ObservationIgnored private let logger = Logger(.output, "Outputs")
    @ObservationIgnored private var broadcastSettings: @MainActor () -> BroadcastWindowSettings = {
        BroadcastWindowSettings()
    }
    @ObservationIgnored private var broadcastWindow: BroadcastWindow?
    @ObservationIgnored private var pendingFrame: CGRect?
    @ObservationIgnored private var frameSaveTask: Task<Void, Never>?
    /// Lần kiểm lại sau khi đổi màn; đổi màn tiếp thì bỏ lần cũ.
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    /// Luật giữ kết nối chung cho màn đã gán (TR.9 PR 5): màn có lại phải đứng yên mới gắn, chập chờn thì chờ lâu hơn.
    @ObservationIgnored private var displayGate = DisplayLinkGate()
    /// Màn đang chờ lâu vì chập chờn đã được báo ở lần cắm này.
    @ObservationIgnored private var announcedWaits: Set<String> = []
    /// Màn đầu ra đã cắm lại nhưng đang chập chờn nên chờ `seconds` giây đứng yên mới gắn (TR.9).
    @ObservationIgnored var onFlappingWait: (@MainActor (Int) -> Void)?
    @ObservationIgnored private var gateTask: Task<Void, Never>?
    /// Màn điều khiển gần nhất không bị đầu ra nào phủ: nơi đưa cửa sổ về khi macOS dồn chúng xuống dưới màn nhắc.
    @ObservationIgnored private var home: ControlDisplayRescue.Identity?
    /// Đang nhờ macOS bật lại màn điều khiển; không gọi chồng.
    @ObservationIgnored private var isReconnecting = false
    /// Gọi khi vừa bật lại màn điều khiển mà macOS đã ngắt.
    @ObservationIgnored var onControlDisplayRestored: (@MainActor () -> Void)?

    init() {
        readScreens()
    }

    /// Bắt đầu gắn đầu ra. `assignments` đọc cài đặt mới nhất mỗi lần tính lại.
    func start(
        engine: RenderEngine, assignments: @escaping @MainActor () -> [OutputAssignment],
        broadcast: @escaping @MainActor () -> BroadcastWindowSettings = { BroadcastWindowSettings() },
        mainHold: @escaping @MainActor () -> MainOutputHold = { .attached }
    ) {
        self.assignments = assignments
        self.mainHold = mainHold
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

    /// Khung các màn đang làm đầu ra (LED, màn nhắc, màn của hình gửi Zoom): cửa sổ trang web đỗ không chạm (TH.1).
    var outputScreenFrames: [CGRect] {
        attached.values.compactMap { screens[$0.uuid]?.frame }
    }

    /// Vẽ số lớn lên từng màn trong 3 giây, đúng số thứ tự trong Cài đặt.
    func identifyScreens() {
        let ordered = displays.compactMap { screens[$0.uuid] }
        engine?.identifyScreens(ordered, duration: 3)
    }

    /// Tính lại và gắn, gỡ cho khớp cài đặt.
    /// Bật hay tắt ảnh thử cho một vai. Nhãn giữa màn là tên màn đang gắn, không thì tên đầu ra.
    func setTestPattern(_ pattern: TestPattern?, for role: OutputRole, viewingArea: ViewingArea) {
        guard let engine else { return }
        if let pattern {
            let label = attached[role]?.name ?? role.localizedName
            engine.setTestPattern(
                TestPatternRequest(pattern: pattern, label: label, viewingArea: viewingArea), for: role)
            testPatterns[role] = pattern
            logger.notice(
                "Ảnh thử \(role.rawValue, privacy: .public): \(pattern.rawValue, privacy: .public)")
        } else if testPatterns[role] != nil {
            engine.setTestPattern(nil, for: role)
            testPatterns[role] = nil
            logger.notice("Tắt ảnh thử \(role.rawValue, privacy: .public)")
        }
    }

    /// Đẩy kéo góc của một màn ngay vào vòng vẽ (đang kéo tay nắm trong bảng chỉnh, N8.3), không dựng lại các đầu ra.
    func previewWarp(_ warp: OutputWarp?, forDisplay uuid: String) {
        guard let engine else { return }
        let id = OutputPlanner.outputID(forDisplay: uuid)
        guard current[id] != nil else { return }
        engine.setOutputWarp(warp, for: id)
    }

    func refresh() {
        readScreens()
        controlDisplayUUID = mainWindow?.screen.flatMap(Self.uuid(of:))
        rememberHome()
        guard let engine else { return }
        // Nút LIVE tắt: bỏ vai Đầu ra chính khỏi bản tính, cửa sổ đầu ra chính đóng; vai khác giữ nguyên.
        // Đo CPU lúc đứng yên (T1.16): không gắn đầu ra nào.
        var wanted = DiagnosticSwitches.noOutputs ? [] : assignments()
        let hold = mainHold()
        var heldUUID: String?
        if hold != .attached, let index = wanted.firstIndex(where: { $0.role == .program }) {
            heldUUID = wanted[index].displayUUID
            wanted.remove(at: index)
        }
        if isMainHeld != (hold != .attached) {
            isMainHeld = hold != .attached
        }
        let held = heldUUID.flatMap { uuid in displays.first { $0.uuid == uuid } }
        if heldDisplay != held {
            heldDisplay = held
        }
        // Màn đã gán vừa có lại mà chưa đứng yên: tính như vắng tới khi bộ luật cho gắn (hẹn tính lại đúng lúc đó).
        let assigned = Set(wanted.map(\.displayUUID))
        let present = Set(displays.map(\.uuid))
        let ready = displayGate.admit(assigned: assigned, present: present, now: ProcessInfo.processInfo.systemUptime)
        let waiting = assigned.intersection(present).subtracting(ready)
        if !waiting.isEmpty {
            logger.notice("Màn đầu ra có lại, chờ đứng yên rồi mới gắn (\(waiting.count, privacy: .public) màn)")
        }
        // Chờ lâu vì chập chờn: một dòng ở màn điều khiển cho mỗi lần cắm, nói rõ còn chờ bao lâu.
        let longWaits = displayGate.flappingWaits(now: ProcessInfo.processInfo.systemUptime)
        for (uuid, seconds) in longWaits where !announcedWaits.contains(uuid) {
            onFlappingWait?(Int(saturating: seconds.rounded(.up)))
        }
        announcedWaits = Set(longWaits.keys)
        scheduleGateRefresh()
        let plan = OutputPlanner.plan(
            assignments: wanted, displays: displays.filter { !waiting.contains($0.uuid) },
            controlDisplayUUID: controlDisplayUUID, attached: Set(current.keys))
        // Màn khác vừa tắt hay bật làm màn này đổi chỗ: dời cửa sổ, hình đang lên không gián đoạn.
        for (id, old) in current {
            guard let next = plan.outputs[id], next.isMoved(from: old), let screen = screens[next.display.uuid],
                engine.moveDisplayOutput(id, to: screen)
            else { continue }
            current[id] = next
            logger.notice("Dời đầu ra \(id.rawValue, privacy: .public) theo sắp xếp màn mới")
        }
        for (id, target) in current where plan.outputs[id] != target {
            engine.detachOutput(id)
            current[id] = nil
            logger.notice("Gỡ đầu ra \(id.rawValue, privacy: .public)")
        }
        var failures: [String: String] = [:]
        for (id, target) in plan.outputs where current[id] == nil {
            guard let screen = screens[target.display.uuid] else { continue }
            do {
                try engine.attachDisplayOutput(
                    id: id, screen: screen, role: target.role, revealWhenSettled: revealNextAttachWhenSettled)
                current[id] = target
                logger.notice(
                    "Gắn \(target.role.rawValue, privacy: .public) lên \(target.display.name, privacy: .public)")
            } catch {
                failures[target.display.uuid] = String(describing: error)
                logger.error("Gắn đầu ra lỗi: \(String(describing: error), privacy: .public)")
            }
        }
        attachFailures = failures
        revealNextAttachWhenSettled = false
        // Kéo góc (N8.2) theo UUID màn: cắm màn khác vào cùng cổng thì không áp nhầm.
        let warps = Dictionary(assignments().map { ($0.displayUUID, $0.warp) }, uniquingKeysWith: { first, _ in first })
        for (id, target) in current {
            engine.setOutputWarp(warps[target.display.uuid] ?? nil, for: id)
        }
        onDisplayOutputsChange?(curtainDisplays())
        refreshBlackout(uuid: hold == .black ? heldUUID : nil)
        refreshBroadcast(engine: engine)
        displayAwake?.update(
            DisplayAwake.Demand(
                displayOutputs: current.count, holdsBlack: blackout != nil, broadcastWindow: broadcastWindow != nil))
        if plan.missing != missing {
            // Mức `notice` để nhật ký hệ thống giữ lại (mức `info` không được lưu): lần mất máy chiếu 22/12 8:00 không
            // có dòng nào của đầu ra.
            let names = plan.missing.map { "\($0.role.rawValue) “\($0.displayName)”" }.joined(separator: ", ")
            let text = names.isEmpty ? String(localized: "đủ màn") : String(localized: "vắng ") + names
            logger.notice("Màn đầu ra: \(text, privacy: .public)")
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

    /// Đầu ra màn hình đang gắn kèm cỡ drawable (như `OutputWindow`), theo thứ tự mã cho tên vùng nhớ ổn định.
    private func curtainDisplays() -> [CurtainClient.Display] {
        current.sorted { $0.key.rawValue < $1.key.rawValue }.compactMap { id, target in
            guard let screen = screens[target.display.uuid] else { return nil }
            let scale = screen.backingScaleFactor
            return CurtainClient.Display(
                id: id, displayUUID: target.display.uuid, width: Int(screen.frame.width * scale),
                height: Int(screen.frame.height * scale))
        }
    }

    /// Gỡ mọi đầu ra (khi thoát).
    func stop() {
        settleTask?.cancel()
        settleTask = nil
        gateTask?.cancel()
        gateTask = nil
        for id in current.keys {
            engine?.detachOutput(id)
        }
        closeBroadcast()
        refreshBlackout(uuid: nil)
        displayAwake?.update(DisplayAwake.Demand())
        current.removeAll()
        attached.removeAll()
        onDisplayOutputsChange?([])
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    // MARK: - Màn LED đen khi Live tắt

    /// Giữ một cửa sổ đen không viền phủ kín màn `uuid` (Live tắt, ô "để màn LED đen" bật); `nil` thì đóng. Không phủ
    /// màn đang chứa cửa sổ chính, và màn đã rút thì thôi.
    private func refreshBlackout(uuid: String?) {
        guard let uuid, uuid != controlDisplayUUID, let screen = screens[uuid] else {
            blackout?.orderOut(nil)
            blackout = nil
            return
        }
        if let window = blackout {
            if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
            return
        }
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.title = "TrinhChieu Blackout"
        window.setFrame(screen.frame, display: false)
        window.orderFrontRegardless()
        blackout = window
        logger.info("Live tắt: giữ đen màn \(screen.localizedName, privacy: .public)")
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
        rescueWindows()
        rescueCursor()
        // Danh sách màn của AppKit có khi cập nhật chậm hơn thông báo một nhịp khi cắm màn qua bộ chuyển: tính lại
        // thêm một lần sau 1 giây.
        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.refresh()
            self?.rescueWindows()
            self?.rescueCursor()
            self?.reconnectControlDisplay()
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.rebuildStoppedOutputs()
        }
    }

    /// Hẹn tính lại khi màn đang chờ đứng yên tới hạn (``DisplayLinkGate``); lần hẹn mới thay lần cũ.
    private func scheduleGateRefresh() {
        gateTask?.cancel()
        gateTask = nil
        guard let deadline = displayGate.nextDeadline else { return }
        let delay = max(0.05, deadline - ProcessInfo.processInfo.systemUptime)
        gateTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))  // im-lang: hẹn bị huỷ khi có lần tính lại mới
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// Sau khi đổi màn, đầu ra nào không còn được macOS gọi nhịp vẽ thì dựng lại một lần, để màn còn lại không đứng hình.
    private func rebuildStoppedOutputs() {
        guard let engine else { return }
        let stopped = current.keys.filter { engine.hasStoppedTicking($0, for: 1) }
        guard !stopped.isEmpty else { return }
        for id in stopped {
            logger.warning("Đầu ra \(id.rawValue, privacy: .public) ngừng nhịp sau khi đổi màn: dựng lại")
            engine.detachOutput(id)
            current[id] = nil
        }
        refresh()
    }

    /// Khung các màn đang bị cửa sổ đầu ra phủ kín.
    private var coveredFrames: [CGRect] {
        current.values.compactMap { screens[$0.display.uuid]?.frame }
    }

    private func rememberHome() {
        guard let uuid = controlDisplayUUID, home?.uuid != uuid, mainWindow?.isVisible == true,
            !current.values.contains(where: { $0.display.uuid == uuid }),
            let id = screens[uuid].flatMap(Self.displayID(of:))
        else { return }
        home = DisplayReconnector.identity(of: id, uuid: uuid)
    }

    /// Đổi màn làm macOS dồn cửa sổ của Hệ thống xuống dưới một màn đầu ra: đưa về màn điều khiển. Chỉ chạy ngay sau khi
    /// đổi màn, không đụng cửa sổ bạn tự kéo.
    private func rescueWindows() {
        let covered = coveredFrames
        let outputs = Set(current.values.map(\.display.uuid))
        guard !covered.isEmpty,
            let uuid = ControlDisplayRescue.destination(
                home: home?.uuid, displays: displays.map(\.uuid), outputs: outputs),
            let target = screens[uuid]
        else { return }
        var moved = 0
        for window in NSApp.windows
        where window.isVisible && !window.isMiniaturized && window.styleMask.contains(.titled)
            && !window.styleMask.contains(.fullScreen) && window.level.rawValue < NSWindow.Level.screenSaver.rawValue
            && window.parent == nil
            && window.sheetParent == nil && window !== broadcastWindow?.window
        {
            guard
                let frame = ControlDisplayRescue.frame(
                    moving: window.frame, outputs: covered, to: target.visibleFrame)
            else { continue }
            window.setFrame(frame, display: true)
            moved += 1
        }
        guard moved > 0 else { return }
        logger.notice("Đưa \(moved, privacy: .public) cửa sổ từ dưới màn đầu ra về màn điều khiển sau khi đổi màn")
    }

    /// macOS ngắt màn điều khiển dù nó còn cắm, cửa sổ điều khiển kẹt dưới màn đầu ra: nhờ macOS bật lại. Màn có lại thì
    /// thông báo đổi màn tới, ``rescueWindows()`` đưa cửa sổ về. Màn rút thật thì không làm gì.
    private func reconnectControlDisplay() {
        guard !isReconnecting, let home, screens[home.uuid] == nil,
            let uuid = controlDisplayUUID, current.values.contains(where: { $0.display.uuid == uuid })
        else { return }
        isReconnecting = true
        Task { @MainActor [weak self] in
            let accepted = await Task.detached { DisplayReconnector.reconnect(home) }.value
            guard let self else { return }
            isReconnecting = false
            switch accepted {
            case true?:
                logger.notice("macOS ngắt màn điều khiển dù còn cắm: đã bật lại")
                onControlDisplayRestored?()
            case false?:
                logger.error("macOS ngắt màn điều khiển dù còn cắm: bật lại không được")
            case nil:
                logger.notice("Màn điều khiển vắng: đã rút hoặc macOS này không cho bật lại")
            }
        }
    }

    /// Con trỏ rơi vào màn đầu ra sau khi đổi màn (macOS chọn màn nhắc làm màn chính): đưa về cửa sổ điều khiển và hiện
    /// lại. Không đụng con trỏ khi nó đang ở chỗ khác.
    private func rescueCursor() {
        guard let engine, let window = mainWindow, let screen = window.screen,
            let primary = NSScreen.screens.first
        else { return }
        let covered = coveredFrames
        let shown = window.isVisible ? window.frame.intersection(screen.visibleFrame) : .zero
        let control = shown.isEmpty ? screen.visibleFrame : shown
        guard let target = CursorRescue.destination(cursor: NSEvent.mouseLocation, outputs: covered, control: control)
        else { return }
        CGWarpMouseCursorPosition(CursorRescue.quartzPoint(target, primaryHeight: primary.frame.height))
        // Dời con trỏ làm macOS bỏ qua chuột khoảng 0,25 giây; nối lại ngay để tay không thấy khựng.
        CGAssociateMouseAndMouseCursorPosition(1)
        engine.showCursorOverOutputs()
        logger.notice("Đưa con trỏ từ màn đầu ra về màn điều khiển sau khi đổi màn")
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

/// Nút LIVE (T1.25): Đầu ra chính gắn lên màn LED, hay đang gỡ (để màn đen hoặc trả màn cho macOS).
enum MainOutputHold: Equatable, Sendable {
    case attached
    /// Gỡ, giữ cửa sổ đen trên màn LED.
    case black
    /// Gỡ, trả hẳn màn cho macOS.
    case released
}
