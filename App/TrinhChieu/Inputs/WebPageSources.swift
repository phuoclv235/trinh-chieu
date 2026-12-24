import AppKit
import CoreModel
import Foundation
import Observation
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

    private(set) var statuses: [InputSourceID: Status] = [:]
    /// Máy đang khoá màn hình: trang ngừng vẽ, đầu ra giữ khung cuối; thẻ nguồn báo nhẹ.
    private(set) var screenLocked = false
    /// Bản WebKit này không tắt được phát hiện che (trang dừng vẽ khi bị che).
    private(set) var occlusionUnavailable = false

    /// Số cửa sổ trang đang đỗ được, cho bộ chụp.
    @ObservationIgnored var onWindowsChange: (([InputSourceID: CGWindowID]) -> Void)?
    /// Khung các màn đang làm đầu ra (LED, màn nhắc, màn của hình gửi Zoom): chỗ đỗ không bao giờ chạm.
    @ObservationIgnored var outputFrames: () -> [CGRect] = { [] }
    /// Khung màn chứa cửa sổ chính.
    @ObservationIgnored var mainFrame: () -> CGRect? = { NSApp.mainWindow?.screen?.frame }

    @ObservationIgnored private var hosts: [InputSourceID: WebPageHost] = [:]
    @ObservationIgnored private var lifecycles: [InputSourceID: WebPageLifecycle] = [:]
    @ObservationIgnored private var active: Set<InputSourceID> = []
    @ObservationIgnored private var pages: [InputSourceID: WebPageRef] = [:]
    @ObservationIgnored private var sweep: Task<Void, Never>?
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
    func update(list: InputSourceList, active ids: [InputSourceID], now: Date = Date()) {
        var next: [InputSourceID: WebPageRef] = [:]
        for source in list.sources {
            if case .webPage(let page) = source.kind { next[source.id] = page }
        }
        pages = next
        active = Set(ids).filter { next[$0] != nil }
        for id in active { lifecycles[id, default: WebPageLifecycle()].needed(at: now) }
        reconcile(now: now)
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

    func stopAll() {
        sweep?.cancel()
        for host in hosts.values { host.close() }
        hosts.removeAll()
        statuses.removeAll()
        publishWindows()
    }

    // MARK: - Tạo, giải phóng

    private func reconcile(now: Date) {
        for (id, host) in hosts {
            let page = pages[id]
            let keepAlive = page?.keepAlive ?? false
            let keeps =
                page != nil
                && (lifecycles[id]?.keeps(at: now, needed: active.contains(id), keepAlive: keepAlive) ?? false)
            if !keeps {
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
    }

    private func make(_ id: InputSourceID, page: WebPageRef) {
        let host = WebPageHost(id: id, page: page, scale: scale)
        if !host.occlusionOff { occlusionUnavailable = true }
        host.onPhase = { [weak self, weak host] phase in
            guard let self, let host else { return }
            switch phase {
            case .loading: statuses[id] = .loading
            case .running:
                lifecycles[id]?.didLoad()
                statuses[id] = parked(host) ? .running : .noParking
            case .failed(let message): statuses[id] = .failed(message)
            case .crashed: statuses[id] = .crashed
            }
        }
        host.onCrash = { [weak self, weak host] in
            guard let self, let host else { return }
            guard let wait = lifecycles[id]?.didCrash() else {
                host.markCrashed()
                return
            }
            Task { [weak host] in
                try? await Task.sleep(for: .seconds(wait))
                host?.reload()
            }
        }
        hosts[id] = host
        statuses[id] = .loading
        park(host)
        host.load()
    }

    /// Hết hạn 5 phút của trang thôi cần: kiểm mỗi 30 giây khi còn trang không được cần.
    private func scheduleSweep() {
        sweep?.cancel()
        guard hosts.keys.contains(where: { !active.contains($0) }) else { return }
        sweep = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, let self else { return }
            reconcile(now: Date())
            scheduleSweep()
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
