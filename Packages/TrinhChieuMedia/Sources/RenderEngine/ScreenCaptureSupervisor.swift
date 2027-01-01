import CoreGraphics
import CoreModel
import Foundation
import Metal
import QuartzCore
import ScreenCaptureKit
import os

/// Chạy các Nguồn bắt hình (TZ.4 PR 2) theo ``CaptureSupervisor``: chỉ chụp nguồn đang được cần, nhận lại cửa sổ theo
/// ``WindowMatcher``, thử lại 1, 2, 5 giây khi hỏng, dừng sau 2 giây khi thôi cần, mọi lời gọi ScreenCaptureKit có
/// thời hạn 5 giây. Khung đi vào ``InputFrameHub`` dùng chung với Nguồn Zoom, nên lõi dựng hình không cần biết.
///
/// Không bao giờ chụp cửa sổ của chính Hệ thống (tránh gương vô hạn); chụp cả màn hình thì loại cửa sổ của Hệ thống
/// khỏi bộ lọc. Luồng Zoom qua Cầu nối (``InputSource/Kind/zoomFeed(_:)``) không chạy ở đây (TZ.7).
@MainActor public final class ScreenCaptureSupervisor {
    /// Trạng thái từng nguồn cho màn điều khiển.
    public enum Status: Sendable, Equatable {
        case connecting
        case running
        case waiting(CaptureSupervisor.Reason)
    }

    public let hub: InputFrameHub
    /// Danh sách Nguồn bắt hình của máy (cài đặt ứng dụng). Nguồn bị bỏ khỏi danh sách thì dừng ở lần cập nhật sau.
    public var sources = InputSourceList() {
        didSet {
            reopenChanged()
            tick()
        }
    }
    /// Cửa sổ trang của Nguồn trang web (TH.1): ứng dụng tạo, đỗ và báo số cửa sổ ở đây; chỉ nguồn có cửa sổ mới chụp.
    /// Đây là ngoại lệ duy nhất của luật "không chụp cửa sổ của chính Hệ thống": cửa sổ trang không bao giờ hiện hình
    /// trình chiếu nên không có gương vô hạn.
    public var webPageWindows: [InputSourceID: CGWindowID] = [:] {
        didSet { if webPageWindows != oldValue { tick() } }
    }
    /// Gọi trên luồng chính khi trạng thái một nguồn đổi.
    public var onStatusChange: ((InputSourceID, Status?) -> Void)?

    private let device: any MTLDevice
    private let ownBundleID: String?
    private var core = CaptureSupervisor()
    private var demanded: [InputSourceID] = []
    private var captures: [InputSourceID: ScreenCaptureSource] = [:]
    /// Lần bắt đầu gần nhất theo nguồn, để lần sau xếp hàng sau nó (M8).
    private var startChains: [InputSourceID: Task<Void, Never>] = [:]
    private var timer: Task<Void, Never>?
    private var lastStatuses: [InputSourceID: Status] = [:]
    /// Cài đặt mà luồng đang chạy đã mở theo, để biết khi nào phải mở lại (M6).
    private var startedWith: [InputSourceID: Setup] = [:]
    private let logger = Logger(.input, "ScreenCapture")

    /// Phần cài đặt của nguồn mà luồng chụp mở theo; đổi tên, khung cắt, chỉnh hình thì không cần mở lại.
    private struct Setup: Equatable {
        let kind: InputSource.Kind
        let frameRate: Int
        let showsCursor: Bool

        init(_ source: InputSource) {
            kind = source.kind
            frameRate = source.frameRate
            showsCursor = source.showsCursor
        }
    }

    public init(hub: InputFrameHub, device: any MTLDevice, ownBundleID: String? = Bundle.main.bundleIdentifier) {
        self.hub = hub
        self.device = device
        self.ownBundleID = ownBundleID
    }

    /// Nguồn đang cần chụp, theo thứ tự ưu tiên (``InputDemand/required(program:broadcast:preview:recording:limit:cameraLimit:)``).
    public func setDemand(_ active: [InputSourceID]) {
        demanded = active
        tick()
    }

    public func status(of id: InputSourceID) -> Status? {
        lastStatuses[id]
    }

    /// Dừng mọi luồng (khi thoát ứng dụng).
    public func stopAll() async {
        timer?.cancel()
        timer = nil
        demanded = []
        core = CaptureSupervisor()
        startChains.removeAll()
        startedWith.removeAll()
        let running = captures
        captures.removeAll()
        for (id, capture) in running {
            hub.remove(id)
            await capture.stop()
        }
        publishStatuses()
    }

    // MARK: - Nhịp

    private static func now() -> Double {
        CACurrentMediaTime()
    }

    /// Chỉ nguồn có trong danh sách và bắt bằng ScreenCaptureKit.
    private var wanted: [InputSourceID] {
        demanded.filter { id in
            guard let source = sources[id] else { return false }
            switch source.kind {
            // TH.1: nguồn trang web chụp cửa sổ trang của chính app khi cửa sổ đã có.
            case .webPage: return webPageWindows[id] != nil
            case .zoomFeed, .camera, .nodeCamera: return false
            case .window, .application, .display: return true
            }
        }
    }

    private func tick() {
        let actions = core.update(demanded: wanted, now: Self.now())
        for action in actions {
            switch action {
            case .start(let id):
                // Mã lần bắt đầu: kết quả đến muộn của lần cũ không được ghi cho lần mới (dò lỗi 25/12, R3).
                let attempt = core.attempt(of: id)
                // M8: lần bắt đầu cũ kéo quá hạn 5 giây vẫn đang gọi ScreenCaptureKit trên cùng đối tượng chụp; lần mới
                // chờ lần cũ xong rồi mới chạy (lần cũ có hạn riêng), và bỏ hẳn nếu trong lúc chờ đã có lần mới hơn.
                // Trước đây hai lần chạy chồng nhau: nguồn đứng hình rồi trống mà trạng thái vẫn "đang chạy".
                let previous = startChains[id]
                startChains[id] = Task {
                    await previous?.value
                    guard self.core.attempt(of: id) == attempt else { return }
                    await self.start(id, attempt: attempt)
                }
            case .stop(let id):
                stop(id)
            }
        }
        publishStatuses()
        scheduleTimer()
    }

    private func scheduleTimer() {
        timer?.cancel()
        guard let deadline = core.nextDeadline else {
            timer = nil
            return
        }
        let delay = max(0.05, deadline - Self.now())
        timer = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            self?.tick()
        }
    }

    private func publishStatuses() {
        var statuses: [InputSourceID: Status] = [:]
        for (id, phase) in core.phases {
            switch phase {
            case .starting: statuses[id] = .connecting
            case .running, .lingering: statuses[id] = .running
            case .waiting(_, let reason): statuses[id] = .waiting(reason)
            }
        }
        let changed = Set(statuses.keys).union(lastStatuses.keys).filter { statuses[$0] != lastStatuses[$0] }
        lastStatuses = statuses
        for id in changed.sorted() {
            onStatusChange?(id, statuses[id])
        }
    }

    /// Nguồn đang chạy vừa bị sửa (đổi cửa sổ, tần số khung, con trỏ; dò lỗi 25/12, M6): dừng luồng cũ rồi mở lại ngay
    /// theo cài đặt mới, trong cùng chuỗi bắt đầu của nguồn (không chồng lời gọi lên cùng đối tượng chụp, M8). Hub giữ
    /// khung cuối trong lúc mở lại. Trước đây luồng giữ cài đặt cũ tới khi nguồn nghỉ quá 2 giây.
    private func reopenChanged() {
        let now = Self.now()
        for (id, started) in startedWith.sorted(by: { $0.key < $1.key }) {
            guard let source = sources[id], Setup(source) != started else { continue }
            startedWith[id] = nil
            switch core.restart(id, now: now) {
            case .reopen:
                guard let capture = captures[id] else { continue }
                let attempt = core.attempt(of: id)
                let previous = startChains[id]
                startChains[id] = Task {
                    await previous?.value
                    await capture.stop()
                    guard self.core.attempt(of: id) == attempt else { return }
                    await self.start(id, attempt: attempt)
                }
            case .stop:
                stop(id)
            case .nothing:
                break
            }
        }
    }

    // MARK: - Bắt đầu, dừng

    private func stop(_ id: InputSourceID) {
        guard let capture = captures[id] else { return }
        // Thôi cần hẳn (không còn trạng thái): bỏ nguồn khỏi bộ nguồn; quá hạn khi bắt đầu: giữ để thử lại.
        if core.phases[id] == nil {
            captures[id] = nil
            startedWith[id] = nil
            hub.remove(id)
        }
        Task { await capture.stop() }
    }

    private func start(_ id: InputSourceID, attempt: UInt64?) async {
        guard let source = sources[id] else {
            fail(id, .noTarget, attempt: attempt)
            return
        }
        // Nguồn trang web chụp cửa sổ của chính Hệ thống: lấy qua nội dung của tiến trình hiện tại, không cần quyền Ghi
        // màn hình nên macOS không hiện hộp "bypass the system private window picker" giữa giờ nhóm (thử tay PR 676,
        // 01/01). Không được thì đi đường cũ có quyền.
        var ownTarget: CaptureTarget?
        if case .webPage = source.kind, let windowID = webPageWindows[id] {
            ownTarget = await Self.ownProcessWindow(windowID)?.target
        }
        // Không dùng `CGPreflightScreenCaptureAccess()` thẳng: nó giữ kết quả cũ tới khi app mở lại (Phuoc 30/12).
        if ownTarget == nil {
            guard await ScreenCaptureAccess.confirm() else {
                fail(id, .notPermitted, attempt: attempt)
                return
            }
        }
        let target: CaptureTarget
        if let ownTarget {
            target = ownTarget
        } else {
            do {
                // Liệt kê và dò đích ở ngoài luồng chính, có thời hạn: `SCShareableContent.info(for:)` trong lúc dò
                // là lời gọi đồng bộ tới tiến trình chụp của macOS, từng làm luồng chính đứng khoảng 10 giây khi hộp
                // quyền đang hiện (thử tay PR 507, 25/12).
                let kind = source.kind
                let windowID = webPageWindows[id]
                let ownBundleID = ownBundleID
                let box = try await ScreenCaptureCall.run(seconds: CaptureSupervisor.callTimeoutSeconds) {
                    let content = try await Self.shareableContent()
                    ScreenCaptureAccess.noteSucceeded()
                    if case .webPage = kind {
                        return TargetBox(target: windowID.flatMap { CaptureTarget.ownWindow($0, in: content) })
                    }
                    return TargetBox(target: CaptureTarget.resolve(kind, in: content, ownBundleID: ownBundleID))
                }
                guard let found = box.target else {
                    fail(id, .noTarget, attempt: attempt)
                    return
                }
                target = found
            } catch {
                logger.error("Không liệt kê được nguồn: \(String(describing: error), privacy: .public)")
                fail(id, ScreenCaptureAccess.isGranted ? .failed : .notPermitted, attempt: attempt)
                return
            }
        }
        let capture: ScreenCaptureSource
        do {
            capture = try captureObject(for: id)
        } catch {
            fail(id, .failed, attempt: attempt)
            return
        }
        // Bộ lọc chỉ đọc; ScreenCaptureKit dùng nó trên luồng của mình.
        nonisolated(unsafe) let filter = target.filter
        do {
            try await capture.start(
                filter: filter, contentSize: target.contentSize, scale: target.scale,
                framesPerSecond: source.frameRate, showsCursor: source.showsCursor)
        } catch {
            let reason = String(describing: error)
            logger.error("Không chụp được \(id.rawValue, privacy: .public): \(reason, privacy: .public)")
            fail(id, (error as? ScreenCaptureError) == .timedOut ? .timedOut : .failed, attempt: attempt)
            return
        }
        switch core.didStart(id, attempt: attempt) {
        case .accepted:
            startedWith[id] = Setup(source)
            hub.register(capture)
        case .unwanted:
            await capture.stop()
        case .stale:
            // Đã có lần bắt đầu mới hơn dùng cùng đối tượng chụp: để lần đó quyết.
            break
        }
        tick()
    }

    private func fail(_ id: InputSourceID, _ reason: CaptureSupervisor.Reason, attempt: UInt64? = nil) {
        core.didFail(id, attempt: attempt, reason: reason, now: Self.now())
        tick()
    }

    private func captureObject(for id: InputSourceID) throws -> ScreenCaptureSource {
        if let existing = captures[id] {
            return existing
        }
        let capture = try ScreenCaptureSource(
            id: id, device: device, frameHoldSeconds: CaptureSupervisor.frameHoldSeconds)
        capture.onStateChange = { [weak self] state in
            guard case .lost = state else { return }
            Task { @MainActor in self?.lost(id) }
        }
        captures[id] = capture
        return capture
    }

    private func lost(_ id: InputSourceID) {
        core.didLose(id, now: Self.now())
        tick()
    }

    // MARK: - ScreenCaptureKit

    /// SDK macOS 15 chưa đánh dấu `SCShareableContent` là Sendable: kết quả đi qua hộp này (chỉ đọc).
    private struct ShareableBox: @unchecked Sendable {
        let content: SCShareableContent
    }

    /// Đích chụp đi qua ranh giới luồng (bộ lọc chỉ đọc sau khi dựng).
    private struct TargetBox: @unchecked Sendable {
        let target: CaptureTarget?
    }

    /// Cửa sổ trang của chính Hệ thống qua `SCShareableContent.currentProcess` (macOS 14.4): theo tài liệu trong
    /// tệp đầu của ScreenCaptureKit, nội dung này "available to capture by current process without user consent via
    /// TCC". `nil` khi không lấy được hay không có cửa sổ đó (đi đường có quyền).
    private nonisolated static func ownProcessWindow(_ windowID: CGWindowID) async -> TargetBox? {
        // im-lang: lỗi thì đi đường có quyền, ``start(_:attempt:)`` ghi nhật ký nếu đường đó cũng hỏng.
        let box = try? await ScreenCaptureCall.run(seconds: CaptureSupervisor.callTimeoutSeconds) {
            let content = try await SCShareableContent.currentProcess
            return TargetBox(target: CaptureTarget.ownWindow(windowID, in: content))
        }
        return box?.target == nil ? nil : box
    }

    private nonisolated static func shareableContent() async throws -> SCShareableContent {
        let box = try await ScreenCaptureCall.run(seconds: CaptureSupervisor.callTimeoutSeconds) {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ShareableBox, any Error>) in
                SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: false) { content, error in
                    if let content {
                        continuation.resume(returning: ShareableBox(content: content))
                    } else {
                        continuation.resume(throwing: error ?? CancellationError())
                    }
                }
            }
        }
        return box.content
    }
}

/// Đích chụp đã nhận ra cho một Nguồn bắt hình.
struct CaptureTarget {
    let filter: SCContentFilter
    /// Cỡ nội dung tính bằng điểm.
    let contentSize: CGSize
    let scale: CGFloat

    /// Cửa sổ nhỏ hơn cỡ này (thanh công cụ, bảng nổi) không tính là ứng viên.
    static let minimumWindowSize = CGSize(width: 160, height: 90)

    static func resolve(
        _ kind: InputSource.Kind, in content: SCShareableContent, ownBundleID: String?
    ) -> CaptureTarget? {
        let windows = content.windows.filter { window in
            guard let bundleID = window.owningApplication?.bundleIdentifier, bundleID != ownBundleID else {
                return false
            }
            return window.windowLayer == 0 && window.frame.width >= minimumWindowSize.width
                && window.frame.height >= minimumWindowSize.height
        }
        switch kind {
        case .window:
            guard let window = match(kind, windows) else { return nil }
            return make(SCContentFilter(desktopIndependentWindow: window), fallback: window.frame.size)
        case .application(let bundleID):
            guard let window = match(kind, windows),
                let application = content.applications.first(where: { $0.bundleIdentifier == bundleID }),
                let display = content.displays.first(where: { $0.frame.intersects(window.frame) })
                    ?? content.displays.first
            else { return nil }
            let filter = SCContentFilter(display: display, including: [application], exceptingWindows: [])
            return make(filter, fallback: display.frame.size)
        case .display(let stableID):
            guard let display = content.displays.first(where: { stableIdentifier(of: $0.displayID) == stableID })
            else { return nil }
            let own = content.applications.filter { $0.bundleIdentifier == ownBundleID }
            let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            return make(filter, fallback: display.frame.size)
        case .zoomFeed, .camera, .nodeCamera, .webPage:
            return nil
        }
    }

    /// Cửa sổ trang của chính Hệ thống (Nguồn trang web, TH.1), tìm theo số cửa sổ. Cửa sổ đang đỗ gần hết ngoài màn
    /// nên không lọc theo cỡ hay `isOnScreen`.
    static func ownWindow(_ windowID: CGWindowID, in content: SCShareableContent) -> CaptureTarget? {
        guard let window = content.windows.first(where: { $0.windowID == windowID }) else { return nil }
        return make(SCContentFilter(desktopIndependentWindow: window), fallback: window.frame.size)
    }

    /// Định danh bền của một màn hình (giữ qua khởi động lại và đổi cổng cắm), dạng chuỗi UUID.
    static func stableIdentifier(of displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid).map { $0 as String }
    }

    private static func match(_ kind: InputSource.Kind, _ windows: [SCWindow]) -> SCWindow? {
        let candidates = windows.map { window in
            WindowCandidate(
                bundleID: window.owningApplication?.bundleIdentifier ?? "", title: window.title ?? "",
                size: PixelSize(width: Double(window.frame.width), height: Double(window.frame.height)),
                isOnScreen: window.isOnScreen)
        }
        guard let best = WindowMatcher.bestMatch(for: kind, among: candidates),
            let index = candidates.firstIndex(of: best)
        else { return nil }
        return windows[index]
    }

    private static func make(_ filter: SCContentFilter, fallback: CGSize) -> CaptureTarget {
        let info = SCShareableContent.info(for: filter)
        let size = info.contentRect.size.width > 0 ? info.contentRect.size : fallback
        return CaptureTarget(filter: filter, contentSize: size, scale: CGFloat(max(info.pointPixelScale, 1)))
    }
}
