import AppKit
import CoreModel
import Foundation
import Observation
import RenderEngine
import os

/// Các trang đang chạy của Nguồn trang web (TH.1 PR 2): tạo trang khi nguồn được cần (lên một đầu ra, Xem thử, "Luôn
/// chạy sẵn"), đỗ cửa sổ trang ở góc màn điều khiển (``WebPagePark``), báo số cửa sổ cho bộ chụp, giải phóng trang sau
/// 5 phút không cần, đặt lại chỗ đỗ khi đổi hay rút màn, tải lại theo nhịp khi trang sập.
///
/// Không tạo `WKWebView` nào khi không có Nguồn trang web đang cần. Lỗi của một trang chỉ đổi trạng thái của trang đó.
@MainActor
@Observable
final class WebPageSources {
    /// Trạng thái từng trang cho thẻ nguồn.
    enum Status: Equatable {
        case loading
        case running
        case failed(String)
        case crashed
        /// Không chỗ nào đỗ được mà không chạm màn đầu ra: trang chạy nhưng chưa lên hình.
        case noParking
    }

    private(set) var statuses: [InputSourceID: Status] = [:] {
        didSet { publishProblem() }
    }
    /// Trang có tiến trình nội dung vượt ``WebPageLifecycle/memoryLimit`` ở lần đo gần nhất.
    private(set) var memoryHeavy: Set<InputSourceID> = [] {
        didSet { publishProblem() }
    }
    /// Thanh cảnh báo (mã `input`): trang đang lên màn bị lỗi, sập, không đỗ được, hay ngốn bộ nhớ.
    @ObservationIgnored weak var warnings: WarningCenter?
    /// Nguồn đang Giữ hình: mọi đầu ra đứng ở khung lúc bấm (mẫu mục "Giữ hình").
    private(set) var held: Set<InputSourceID> = []
    /// Lúc bắt đầu Giữ hình, để thẻ nhắc khi quá 2 phút (không tự thả).
    private(set) var heldSince: [InputSourceID: Date] = [:]
    /// Giữ hình quá lâu thì thẻ nhắc nhẹ.
    static let holdReminder: TimeInterval = 120
    /// Tiếng của trang lên hội trường và Zoom (PR 3b).
    let audio = WebPageAudio()
    /// Hộp Thêm/Thiết lập trang web đang mở.
    var editing: WebPageDraft?
    /// Máy đang khoá màn hình: trang ngừng vẽ, đầu ra giữ khung cuối; thẻ nguồn báo nhẹ.
    private(set) var screenLocked = false
    /// Bản WebKit này không tắt được phát hiện che (trang dừng vẽ khi bị che).
    private(set) var occlusionUnavailable = false
    /// Chỉ video (TH.2): trạng thái phát từng nguồn cho thẻ và hàng phát. Chỉ đổi khi giây hiện hay pha đổi, để thẻ
    /// không vẽ lại 4 lần mỗi giây.
    private(set) var videos: [InputSourceID: YouTubePlayback] = [:] {
        didSet { publishProblem() }
    }
    /// Nguồn Chỉ video đang được máy trạng thái giữ hình (dừng, tới chỗ dừng sớm), tách với Giữ hình của người điều
    /// khiển.
    @ObservationIgnored private var autoHeld: Set<InputSourceID> = []

    /// Số cửa sổ trang đang đỗ được, cho bộ chụp.
    @ObservationIgnored var onWindowsChange: (([InputSourceID: CGWindowID]) -> Void)?
    /// Khung các màn đang làm đầu ra (LED, màn nhắc, màn của hình gửi Zoom): chỗ đỗ không bao giờ chạm.
    @ObservationIgnored var outputFrames: () -> [CGRect] = { [] }
    /// Khung màn chứa cửa sổ chính.
    @ObservationIgnored var mainFrame: () -> CGRect? = { NSApp.mainWindow?.screen?.frame }

    /// Bộ nguồn vào chung, để Giữ hình.
    @ObservationIgnored var hub: InputFrameHub?
    /// Nguồn `id` đang lên một lớp (cho viền "Đang lên màn LED" của cửa sổ điều khiển trang).
    @ObservationIgnored var isLive: (InputSourceID) -> Bool = { _ in false }
    /// Lưu thu phóng chỉnh ở cửa sổ điều khiển trang vào nguồn.
    @ObservationIgnored var onZoomChange: ((InputSourceID, Double) -> Void)?
    @ObservationIgnored private var hosts: [InputSourceID: WebPageHost] = [:]
    @ObservationIgnored private var controls: [InputSourceID: WebPageControlWindow] = [:]
    @ObservationIgnored private var onAir: Set<InputSourceID> = []
    @ObservationIgnored private var lifecycles: [InputSourceID: WebPageLifecycle] = [:]
    @ObservationIgnored private var active: Set<InputSourceID> = []
    @ObservationIgnored private var pages: [InputSourceID: WebPageRef] = [:]
    @ObservationIgnored private var sweep: Task<Void, Never>?
    @ObservationIgnored private var memoryWatch: Task<Void, Never>?
    @ObservationIgnored private var names: [InputSourceID: String] = [:]
    @ObservationIgnored private var parkedIDs: Set<InputSourceID> = []
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private let logger = Logger(.input, "WebPages")

    init() {
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reparkAll() }
            })
        let distributed = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            observers.append(
                distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.screenLockChanged(locked) }
                })
        }
    }

    /// Áp danh sách nguồn và các trang đang được cần (đã qua ngân sách ``InputDemand/webPages``).
    /// `onAir`: các trang đang nằm trong một cảnh (không tính "Luôn chạy sẵn"), để "Tải lại mỗi lần lên màn".
    func update(
        list: InputSourceList, active ids: [InputSourceID], onAir airIDs: Set<InputSourceID> = [], now: Date = Date()
    ) {
        var next: [InputSourceID: WebPageRef] = [:]
        for source in list.sources {
            if case .webPage(let page) = source.kind { next[source.id] = page }
        }
        pages = next
        names = Dictionary(list.sources.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        active = Set(ids).filter { next[$0] != nil }
        for id in airIDs.subtracting(onAir) where next[id]?.reloadOnAir == true {
            hosts[id]?.reload()
        }
        let cameOn = airIDs.subtracting(onAir)
        let wentOff = onAir.subtracting(airIDs)
        onAir = airIDs
        for id in cameOn { hosts[id]?.perform { $0.airChanged(onAir: true) } }
        for id in wentOff { hosts[id]?.perform { $0.airChanged(onAir: false) } }
        defer {
            refreshAudio()
            publishProblem()
        }
        for id in held where next[id] == nil { setHold(false, for: id) }
        for id in controls.keys where next[id] == nil { closeControls(id) }
        for id in active { lifecycles[id, default: WebPageLifecycle()].needed(at: now) }
        reconcile(now: now)
        // Tắt Chỉ video (hay đổi sang trang thường): bỏ trạng thái phát cũ khỏi thẻ.
        for id in videos.keys where hosts[id]?.videoLink == nil { videos[id] = nil }
        scheduleSweep()
    }

    private func screenLockChanged(_ locked: Bool) {
        guard screenLocked != locked else { return }
        screenLocked = locked
        logger.notice(
            "Màn hình \(locked ? "khoá" : "mở khoá", privacy: .public): trang web \(locked ? "ngừng vẽ" : "vẽ lại")")
        if !locked { reparkAll() }
    }

    func reload(_ id: InputSourceID) {
        lifecycles[id]?.didLoad()
        hosts[id]?.reload()
    }

    /// Trang của nguồn `id` đang chạy (cho cửa sổ điều khiển trang ở PR 3).
    func host(_ id: InputSourceID) -> WebPageHost? {
        hosts[id]
    }

    // MARK: - Cửa sổ điều khiển trang, Giữ hình

    /// Mở (hay gọi lên) cửa sổ điều khiển trang trên màn điều khiển; trang chưa chạy thì mở ngay.
    func openControls(_ id: InputSourceID) {
        if let open = controls[id] {
            open.bringToFront()
            return
        }
        guard let page = pages[id] else { return }
        lifecycles[id, default: WebPageLifecycle()].needed(at: Date())
        if hosts[id] == nil { make(id, page: page) }
        guard let host = hosts[id] else { return }
        let window = WebPageControlWindow(host: host)
        window.isLive = { [weak self] in self?.isLive(id) ?? false }
        window.onClose = { [weak self] in self?.closeControls(id) }
        window.onHold = { [weak self] on in self?.setHold(on, for: id) }
        window.onZoom = { [weak self] zoom in self?.onZoomChange?(id, zoom) }
        window.video = { [weak self] in self?.isVideo(id) == true ? self?.videos[id] : nil }
        window.onVideo = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggle: self.togglePlayback(id)
            case .restart: self.restart(id)
            case .skip(let delta): self.seek(id, by: delta)
            case .seek(let seconds): self.seek(id, to: seconds)
            }
        }
        window.setHeld(held.contains(id))
        controls[id] = window
        window.show(on: controlScreen())
        parkedIDs.insert(id)
        if statuses[id] == .noParking { statuses[id] = .running }
        publishWindows()
    }

    func closeControls(_ id: InputSourceID) {
        guard let window = controls.removeValue(forKey: id) else { return }
        window.detach()
        if let host = hosts[id] { park(host) }
        lifecycles[id]?.needed(at: Date())
        publishWindows()
        scheduleSweep()
    }

    func isControlling(_ id: InputSourceID) -> Bool {
        controls[id] != nil
    }

    /// Giữ hình: mọi đầu ra đứng ở khung hiện tại của trang; trang vẫn chạy để bạn thao tác. Không tự thả.
    func setHold(_ on: Bool, for id: InputSourceID) {
        guard let hub else { return }
        if on {
            guard hub.setHold(true, for: id) else { return }
            held.insert(id)
            heldSince[id] = Date()
        } else {
            // Máy trạng thái phát đang giữ (video đang dừng): vẫn giữ khung, chỉ bỏ dấu Giữ hình của người điều khiển.
            if !autoHeld.contains(id) { hub.setHold(false, for: id) }
            held.remove(id)
            heldSince[id] = nil
        }
        controls[id]?.setHeld(on && held.contains(id))
        logger.info("Trang \(id.rawValue, privacy: .public) \(on ? "giữ hình" : "thả hình", privacy: .public)")
    }

    // MARK: - Chỉ video (TH.2)

    /// Phát, dừng, tua, về đầu của nguồn Chỉ video (hàng phát, menu chuột phải, phím cách).
    func play(_ id: InputSourceID) { hosts[id]?.perform { $0.requestPlay() } }
    func pause(_ id: InputSourceID) { hosts[id]?.perform { $0.requestPause() } }
    func togglePlayback(_ id: InputSourceID) { hosts[id]?.perform { $0.toggle() } }
    func restart(_ id: InputSourceID) { hosts[id]?.perform { $0.requestRestart() } }
    func seek(_ id: InputSourceID, to seconds: Double) { hosts[id]?.perform { $0.requestSeek(to: seconds) } }
    func seek(_ id: InputSourceID, by delta: Double) {
        guard let time = hosts[id]?.playback?.time else { return }
        seek(id, to: time + delta)
    }

    /// Trang đang ở chế độ Chỉ video (có hàng phát).
    func isVideo(_ id: InputSourceID) -> Bool {
        hosts[id]?.videoLink != nil
    }

    /// Lùi về trang xem YouTube thường (lỗi cấm nhúng, thiếu gốc).
    func openWatchPage(_ id: InputSourceID) {
        setAutoHold(false, for: id)
        videos[id] = nil
        hosts[id]?.openWatchPage()
    }

    private func publishVideo(_ id: InputSourceID, _ playback: YouTubePlayback) {
        // Trang đã giải phóng hay không còn Chỉ video: tin muộn không dựng lại mục cũ.
        guard hosts[id]?.videoLink != nil else {
            videos[id] = nil
            return
        }
        if let old = videos[id], old.phase == playback.phase, Int(old.shownTime) == Int(playback.shownTime),
            Int(old.duration) == Int(playback.duration), old.isHolding == playback.isHolding,
            old.isPreparing == playback.isPreparing
        {
            return
        }
        videos[id] = playback
        controls[id]?.refreshVideo()
        if playback.phase == .buffering { scheduleBufferingCheck(id) }
    }

    /// Chờ mạng quá 3 giây thì thẻ và thanh cảnh báo đổi chữ: kiểm lại một lần sau hạn.
    private func scheduleBufferingCheck(_ id: InputSourceID) {
        guard !bufferingChecks.contains(id) else { return }
        bufferingChecks.insert(id)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(YouTubePlayback.bufferingWarnAfter + 0.2))
            guard let self else { return }
            self.bufferingChecks.remove(id)
            guard self.videos[id]?.phase == .buffering else { return }
            self.publishProblem()
            self.bufferingTick &+= 1
        }
    }

    /// Nguồn đang có một lần kiểm "Chờ mạng" hẹn sẵn (không hẹn chồng).
    @ObservationIgnored private var bufferingChecks: Set<InputSourceID> = []

    /// Đổi khi cần vẽ lại dòng "Chờ mạng" (thời gian trôi mà trạng thái phát không đổi).
    private(set) var bufferingTick = 0

    /// Máy trạng thái xin giữ, thả hình. Thả sau 2 khung (≈ 80 ms) để khung đầu sau khi phát lại không phải khung đen
    /// của trình phát. Người điều khiển đang Giữ hình thì không đụng tới khung của họ.
    private func setAutoHold(_ on: Bool, for id: InputSourceID) {
        guard let hub else { return }
        if on {
            guard !autoHeld.contains(id) else { return }
            autoHeld.insert(id)
            if !held.contains(id), !hub.isHeld(id) { hub.setHold(true, for: id) }
            return
        }
        guard autoHeld.remove(id) != nil else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard let self, !self.autoHeld.contains(id), !self.held.contains(id) else { return }
            self.hub?.setHold(false, for: id)
        }
    }

    private func controlScreen() -> NSScreen? {
        let outputs = outputFrames()
        let frames = NSScreen.screens.map(\.frame)
        guard let frame = WebPagePark.controlScreen(screens: frames, main: mainFrame(), outputs: outputs) else {
            return NSScreen.main
        }
        return NSScreen.screens.first { $0.frame == frame }
    }

    /// Trang được phát tiếng: không tắt tiếng và đang lên đầu ra chính hay Cửa sổ phát.
    private func refreshAudio() {
        let running = Array(hosts.values)
        let audible = Set(running.filter { !$0.page.muted && onAir.contains($0.id) }.map(\.id))
        audio.update(hosts: running, audible: audible)
    }

    func stopAll() {
        sweep?.cancel()
        memoryWatch?.cancel()
        memoryWatch = nil
        memoryHeavy.removeAll()
        audio.stop()
        for id in Array(controls.keys) { closeControls(id) }
        for id in held { hub?.setHold(false, for: id) }
        held.removeAll()
        heldSince.removeAll()
        for id in autoHeld where !held.contains(id) { hub?.setHold(false, for: id) }
        autoHeld.removeAll()
        for host in hosts.values { host.close() }
        hosts.removeAll()
        statuses.removeAll()
        videos.removeAll()
        publishWindows()
    }

    // MARK: - Tạo, giải phóng

    private func reconcile(now: Date) {
        for (id, host) in hosts {
            let page = pages[id]
            let keepAlive = page?.runsAhead ?? false
            let needed = active.contains(id) || controls[id] != nil
            let keeps =
                page != nil && (lifecycles[id]?.keeps(at: now, needed: needed, keepAlive: keepAlive) ?? false)
            if !keeps {
                if held.contains(id) { setHold(false, for: id) }
                setAutoHold(false, for: id)
                videos[id] = nil
                host.close()
                hosts[id] = nil
                lifecycles[id] = nil
                statuses[id] = nil
                logger.info("Giải phóng trang \(id.rawValue, privacy: .public)")
            } else if let page, page != host.page {
                host.apply(page, scale: scale)
            }
        }
        for id in active where hosts[id] == nil {
            guard let page = pages[id] else { continue }
            make(id, page: page)
        }
        publishWindows()
        watchMemory()
    }

    // MARK: - Cảnh báo, bộ nhớ

    /// Đo bộ nhớ các trang mỗi 10 giây khi có trang chạy; đọc số của nhân hệ điều hành, không chặn gì.
    private func watchMemory() {
        if hosts.isEmpty {
            memoryWatch?.cancel()
            memoryWatch = nil
            if !memoryHeavy.isEmpty { memoryHeavy.removeAll() }
            return
        }
        guard memoryWatch == nil else { return }
        memoryWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(WebPageLifecycle.memoryCheck))
                guard !Task.isCancelled, let self else { return }
                self.measureMemory()
            }
        }
    }

    private func measureMemory() {
        var heavy: Set<InputSourceID> = []
        for (id, host) in hosts {
            guard let bytes = host.memoryFootprint, bytes > WebPageLifecycle.memoryLimit else { continue }
            heavy.insert(id)
        }
        let added = heavy.subtracting(memoryHeavy)
        for id in added {
            logger.warning("Trang \(id.rawValue, privacy: .public) dùng quá 1,5 GB bộ nhớ")
        }
        if heavy != memoryHeavy { memoryHeavy = heavy }
    }

    /// Một dòng cho thanh cảnh báo: chỉ trang đang lên màn (trang chạy sẵn lỗi thì thẻ nguồn đã báo), cộng trang ngốn
    /// bộ nhớ. Tình trạng hết thì dòng tự mất.
    private func publishProblem() {
        guard let warnings else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let videoLines = onAir.sorted { (names[$0] ?? "") < (names[$1] ?? "") }.compactMap { id -> String? in
            guard let playback = videos[id] else { return nil }
            let name = names[id] ?? id.rawValue
            if case .failed(let error) = playback.phase {
                return UIText.s("Video \"%@\": %@. %@", name, error.shortText, error.advice)
            }
            if playback.isWaitingForNetwork(now: now) {
                return UIText.s("Video \"%@\": YouTube đang chờ mạng; màn chiếu giữ khung hiện tại.", name)
            }
            return nil
        }
        let base = Self.problemText(
            statuses: statuses, onAir: onAir, memoryHeavy: memoryHeavy, names: names)
        let problem = ([base].compactMap { $0 } + videoLines).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let joined: String? = problem.isEmpty ? nil : problem
        if warnings.webPageProblem != joined { warnings.webPageProblem = joined }
    }

    static func problemText(
        statuses: [InputSourceID: Status], onAir: Set<InputSourceID>, memoryHeavy: Set<InputSourceID>,
        names: [InputSourceID: String]
    ) -> String? {
        func name(_ id: InputSourceID) -> String { names[id] ?? id.rawValue }
        var lines: [String] = []
        for id in onAir.sorted(by: { name($0) < name($1) }) {
            switch statuses[id] {
            case .failed(let message):
                let format = String(localized: "Trang web \"%@\" không tải được (%@); màn chiếu giữ khung cuối.")
                lines.append(String(format: format, name(id), message))
            case .crashed:
                let format = String(
                    localized: "Trang web \"%@\" bị sập; màn chiếu giữ khung cuối, Hệ thống tự tải lại.")
                lines.append(String(format: format, name(id)))
            case .noParking:
                let format = String(localized: "Trang web \"%@\" chưa lên hình: không có chỗ đỗ ngoài màn đầu ra.")
                lines.append(String(format: format, name(id)))
            case .loading, .running, nil:
                break
            }
        }
        for id in memoryHeavy.sorted(by: { name($0) < name($1) }) {
            let format = String(localized: "Trang web \"%@\" dùng quá 1,5 GB bộ nhớ; bấm Tải lại khi tiện.")
            lines.append(String(format: format, name(id)))
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    private func make(_ id: InputSourceID, page: WebPageRef) {
        let host = WebPageHost(id: id, page: page, scale: scale)
        if !host.occlusionOff { occlusionUnavailable = true }
        host.onPhase = { [weak self, weak host] phase in
            guard let self, let host else { return }
            switch phase {
            case .loading: self.statuses[id] = .loading
            case .running:
                self.lifecycles[id]?.didLoad()
                self.statuses[id] = self.parked(host) ? .running : .noParking
            case .failed(let message): self.statuses[id] = .failed(message)
            case .crashed: self.statuses[id] = .crashed
            }
        }
        host.onCrash = { [weak self, weak host] in
            guard let self, let host else { return }
            guard let wait = self.lifecycles[id]?.didCrash() else {
                host.markCrashed()
                return
            }
            Task { [weak host] in
                try? await Task.sleep(for: .seconds(wait))
                host?.reload()
            }
        }
        host.onPlayback = { [weak self] playback in self?.publishVideo(id, playback) }
        host.onAutoHold = { [weak self] on in self?.setAutoHold(on, for: id) }
        hosts[id] = host
        statuses[id] = .loading
        park(host)
        if let playback = host.playback { publishVideo(id, playback) }
        // Trang được tạo đúng lúc lên màn: tự phát khi trình phát sẵn sàng.
        if onAir.contains(id) { host.perform { $0.airChanged(onAir: true) } }
        host.load()
    }

    /// Hết hạn 5 phút của trang thôi cần: kiểm mỗi 30 giây khi còn trang không được cần.
    private func scheduleSweep() {
        sweep?.cancel()
        guard hosts.keys.contains(where: { !active.contains($0) && controls[$0] == nil }) else { return }
        sweep = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, let self else { return }
            self.reconcile(now: Date())
            self.scheduleSweep()
        }
    }

    // MARK: - Đỗ

    private var scale: CGFloat {
        NSScreen.main?.backingScaleFactor ?? 2
    }

    private func parked(_ host: WebPageHost) -> Bool {
        parkedIDs.contains(host.id)
    }

    /// Đỗ cửa sổ trang ở chỗ lộ ít nhất trên màn điều khiển, không bao giờ chạm màn đầu ra. Không chỗ nào được: cất
    /// cửa sổ ra hẳn ngoài màn (trang vẫn chạy, chưa lên hình) và báo.
    private func park(_ host: WebPageHost) {
        guard controls[host.id] == nil else { return }
        let screens = NSScreen.screens.map(\.frame)
        let outputs = outputFrames()
        let control = WebPagePark.controlScreen(screens: screens, main: mainFrame(), outputs: outputs)
        let size = host.window.frame.size
        if let control, let frame = WebPagePark.place(size: size, control: control, screens: screens) {
            host.place(frame)
            parkedIDs.insert(host.id)
            if statuses[host.id] == .noParking { statuses[host.id] = .running }
        } else {
            let union = screens.reduce(CGRect.null) { $0.union($1) }
            host.place(CGRect(origin: CGPoint(x: union.minX - size.width - 400, y: union.minY), size: size))
            parkedIDs.remove(host.id)
            if statuses[host.id] == .running { statuses[host.id] = .noParking }
            logger.notice("Không có chỗ đỗ trang không chạm màn đầu ra")
        }
    }

    /// Đổi, cắm, rút màn: đỗ lại mọi trang.
    func reparkAll() {
        for host in hosts.values { park(host) }
        publishWindows()
    }

    private func publishWindows() {
        var windows: [InputSourceID: CGWindowID] = [:]
        for (id, host) in hosts where parkedIDs.contains(id) {
            let number = host.window.windowNumber
            if number > 0 { windows[id] = CGWindowID(number) }
        }
        onWindowsChange?(windows)
    }
}
