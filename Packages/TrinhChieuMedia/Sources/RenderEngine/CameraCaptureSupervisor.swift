@preconcurrency import AVFoundation
import CoreModel
import Foundation
import Metal
import QuartzCore
import os

/// Chạy các camera (TV.1 PR 2) theo ``CaptureSupervisor``, giống ``ScreenCaptureSupervisor`` cho Nguồn bắt hình: chỉ
/// chạy camera đang được cần, nhận lại đúng thiết bị theo ``CameraMatcher``, thử lại 1, 2, 5 giây khi hỏng, dừng sau 2
/// giây khi thôi cần. Cắm lại camera là tự chạy tiếp (thông báo nối thiết bị làm tính lại ngay), không bấm gì.
///
/// Liệt kê thiết bị chạy ở nền có thời hạn; mọi lời gọi phiên nằm trong ``CameraCaptureSource``. Khung đi vào
/// ``InputFrameHub`` dùng chung, nên lõi dựng hình không cần biết đây là camera.
@MainActor public final class CameraCaptureSupervisor {
    public typealias Status = ScreenCaptureSupervisor.Status

    public let hub: InputFrameHub
    /// Danh sách Nguồn vào của máy (cài đặt). Chỉ nguồn camera chạy ở đây.
    public var sources = InputSourceList() {
        didSet {
            reopenChanged()
            tick()
        }
    }
    /// Gọi trên luồng chính khi trạng thái một camera đổi.
    public var onStatusChange: ((InputSourceID, Status?) -> Void)?
    /// Camera USB cắm lại: chờ chừng này giây rồi mới mở (TR.9 PR 6), vì máy khai báo thiết bị nhiều đợt.
    public static let plugSettleSeconds = 1.0
    /// Gọi khi một camera được nhận lại qua thiết bị có mã khác (đổi cổng cắm): bên gọi lưu định danh mới vào cài đặt.
    public var onIdentityChange: ((InputSourceID, CameraIdentity) -> Void)?

    private let device: any MTLDevice
    private let provider: any CameraDeviceProviding
    private let authorized: @MainActor () -> Bool
    /// Định dạng camera đang chạy thật (sau khi thiết bị nhận), để giao diện hiện trên thẻ và gợi ý hệ khung.
    private var runningFormats: [InputSourceID: CameraFormat] = [:]
    /// Phiên xem trước của hộp Thêm camera; chỉ có khi hộp đang mở.
    private var preview: CameraCaptureSource?
    private var core = CaptureSupervisor(plugSettleSeconds: CameraCaptureSupervisor.plugSettleSeconds)
    private var demanded: [InputSourceID] = []
    private var captures: [InputSourceID: CameraCaptureSource] = [:]
    /// Lần bắt đầu gần nhất theo nguồn, để lần sau xếp hàng sau nó (M8).
    private var startChains: [InputSourceID: Task<Void, Never>] = [:]
    /// Thiết bị đang gắn cho từng camera đang chạy.
    private var boundDevice: [InputSourceID: String] = [:]
    /// Cài đặt mà camera đang chạy đã mở theo, để biết khi nào phải mở lại (M6). Danh tính là danh tính của thiết bị
    /// đã khớp: ứng dụng nhận nó qua ``onIdentityChange`` rồi ghi lại vào danh sách, lần ghi đó không mở lại camera.
    private var startedWith: [InputSourceID: Setup] = [:]

    /// Phần cài đặt của camera mà luồng chụp mở theo; đổi tên, khung cắt, chỉnh hình thì không cần mở lại.
    private struct Setup: Equatable {
        let identity: CameraIdentity
        let format: CameraFormat?
        let mirrored: Bool

        init(identity: CameraIdentity, source: InputSource) {
            self.identity = identity
            format = source.cameraFormat
            mirrored = source.mirrored
        }

        init?(_ source: InputSource) {
            guard case .camera(let identity) = source.kind else { return nil }
            self.init(identity: identity, source: source)
        }
    }
    private var timer: Task<Void, Never>?
    private var lastStatuses: [InputSourceID: Status] = [:]
    private var observers: [any NSObjectProtocol] = []
    private let logger = Logger(.input, "Camera")

    /// `authorized`: quyền Camera đã cho chưa; test thay bằng bản giả để không phụ thuộc quyền của máy CI.
    public init(
        hub: InputFrameHub, device: any MTLDevice, provider: any CameraDeviceProviding = CameraDevices(),
        authorized: @escaping @MainActor () -> Bool = { CameraCaptureSupervisor.isAuthorized }
    ) {
        self.hub = hub
        self.device = device
        self.provider = provider
        self.authorized = authorized
    }

    /// Theo dõi cắm, rút camera. Gọi một lần khi khởi động (test không gọi).
    public func watchDevices() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let connected = center.addObserver(forName: AVCaptureDevice.wasConnectedNotification, object: nil, queue: .main)
        { [weak self] _ in
            MainActor.assumeIsolated { self?.devicesChanged(removed: nil) }
        }
        let disconnected = center.addObserver(
            forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: .main
        ) { [weak self] note in
            let uniqueID = (note.object as? AVCaptureDevice)?.uniqueID
            MainActor.assumeIsolated { self?.devicesChanged(removed: uniqueID) }
        }
        observers = [connected, disconnected]
    }

    /// Quyền Camera của macOS đã cho.
    public static var isAuthorized: Bool {
        AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    }

    /// Xin quyền Camera (chỉ khi người dùng bấm thêm camera). Trả `true` khi được phép.
    public static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    /// Camera đang cắm (đã loại camera ảo của Hệ thống), liệt kê ở nền có thời hạn. Quá hạn thì rỗng.
    public func candidates() async -> [CameraCandidate] {
        let provider = provider
        let queue = DispatchQueue(label: "app.trinhchieu.camera.list", qos: .userInitiated)
        return
            (try? await CameraCall.run(seconds: CaptureSupervisor.callTimeoutSeconds, queue: queue) {
                provider.candidates()
            }) ?? []
    }

    /// Camera đang cần, theo thứ tự ưu tiên (đã cắt theo ngân sách camera).
    public func setDemand(_ active: [InputSourceID]) {
        demanded = active
        tick()
    }

    public func status(of id: InputSourceID) -> Status? {
        lastStatuses[id]
    }

    /// Định dạng camera `id` đang chạy; `nil` khi chưa chạy.
    public func runningFormat(of id: InputSourceID) -> CameraFormat? {
        runningFormats[id]
    }

    /// Dừng mọi camera (khi thoát ứng dụng).
    public func stopAll() async {
        await stopPreview()
        timer?.cancel()
        timer = nil
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        demanded = []
        core = CaptureSupervisor(plugSettleSeconds: CameraCaptureSupervisor.plugSettleSeconds)
        startChains.removeAll()
        startedWith.removeAll()
        let running = captures
        captures.removeAll()
        boundDevice.removeAll()
        runningFormats.removeAll()
        for (id, capture) in running {
            hub.remove(id)
            await capture.stop()
        }
        publishStatuses()
    }

    // MARK: - Xem trước trong hộp Thêm camera

    /// Mã của hình xem trước trong ``hub`` (không phải nguồn trong danh sách, không tính ngân sách).
    public static let previewID = InputSourceID("camera-preview")

    /// Định dạng thiết bị `uniqueID` khai, liệt kê ở nền có thời hạn. Quá hạn hay mất thiết bị thì rỗng.
    public func formats(uniqueID: String) async -> [CameraFormat] {
        let provider = provider
        let queue = DispatchQueue(label: "app.trinhchieu.camera.formats", qos: .userInitiated)
        return
            (try? await CameraCall.run(seconds: CaptureSupervisor.callTimeoutSeconds, queue: queue) {
                provider.formats(uniqueID: uniqueID)
            }) ?? []
    }

    /// Nguồn đang chạy trên thiết bị `uniqueID` (hộp thiết lập dùng luôn hình của nó thay vì mở phiên thứ hai).
    public func runningSource(onDevice uniqueID: String) -> InputSourceID? {
        boundDevice.first { $0.value == uniqueID }?.key
    }

    /// Mở hình xem trước của thiết bị `uniqueID` dưới mã ``previewID`` (thay phiên xem trước cũ). Thiết bị đang chạy
    /// cho một nguồn thì không mở phiên mới, trả mã nguồn đó để lấy hình. Hỏng thì trả `nil`, không ném lỗi.
    public func startPreview(uniqueID: String, format: CameraFormat?, mirrored: Bool) async -> InputSourceID? {
        if let running = runningSource(onDevice: uniqueID) {
            await stopPreview()
            return running
        }
        guard authorized() else { return nil }
        let capture: CameraCaptureSource
        if let existing = preview {
            capture = existing
        } else {
            guard let made = try? CameraCaptureSource(id: Self.previewID, device: device) else { return nil }
            capture = made
            preview = made
        }
        do {
            try await capture.start(uniqueID: uniqueID, format: format, mirrored: mirrored)
        } catch {
            logger.error("Không mở được xem trước camera: \(String(describing: error), privacy: .public)")
            return nil
        }
        // Hộp đã đóng trong lúc chờ: dừng ngay.
        guard preview === capture else {
            await capture.stop()
            return nil
        }
        hub.register(capture)
        return Self.previewID
    }

    /// Đóng hình xem trước (khi hộp đóng hay đổi thiết bị đang chạy).
    public func stopPreview() async {
        guard let capture = preview else { return }
        preview = nil
        hub.remove(Self.previewID)
        await capture.stop()
        capture.clearFrame()
    }

    // MARK: - Nhịp

    private static func now() -> Double {
        CACurrentMediaTime()
    }

    private var wanted: [InputSourceID] {
        demanded.filter { sources[$0]?.kind.isCamera == true }
    }

    private func tick() {
        let actions = core.update(demanded: wanted, now: Self.now())
        for action in actions {
            switch action {
            case .start(let id):
                // Mã lần bắt đầu: kết quả đến muộn của lần cũ không được ghi cho lần mới (dò lỗi 25/12, R3).
                let attempt = core.attempt(of: id)
                // M8: lần bắt đầu cũ kéo quá hạn vẫn đang mở thiết bị trên cùng đối tượng chụp; lần mới chờ lần cũ xong
                // (lần cũ có hạn riêng), và bỏ hẳn nếu trong lúc chờ đã có lần mới hơn.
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

    /// Có camera cắm hay rút: camera đang chạy trên thiết bị vừa rút thì báo mất; camera đang chờ thì thử ngay.
    private func devicesChanged(removed uniqueID: String?) {
        if let uniqueID {
            for (id, bound) in boundDevice where bound == uniqueID {
                captures[id]?.deviceDisconnected()
            }
        }
        core.retryWaitingNow(now: Self.now())
        tick()
    }

    /// Camera đang chạy vừa bị sửa (đổi thiết bị, định dạng, lật gương; dò lỗi 25/12, M6): dừng luồng cũ rồi mở lại
    /// ngay theo cài đặt mới, trong cùng chuỗi bắt đầu của camera (M8). Trước đây camera giữ cài đặt cũ tới khi nghỉ
    /// quá 2 giây.
    private func reopenChanged() {
        let now = Self.now()
        for (id, started) in startedWith.sorted(by: { $0.key < $1.key }) {
            guard let source = sources[id], Setup(source) != started else { continue }
            startedWith[id] = nil
            switch core.restart(id, now: now) {
            case .reopen:
                guard let capture = captures[id] else { continue }
                // Thiết bị cũ nhả ra ngay để lần mở mới (của camera này hay camera khác) lấy được.
                boundDevice[id] = nil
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
        if core.phases[id] == nil {
            captures[id] = nil
            startedWith[id] = nil
            boundDevice[id] = nil
            runningFormats[id] = nil
            hub.remove(id)
        }
        Task { await capture.stop() }
    }

    private func start(_ id: InputSourceID, attempt: UInt64?) async {
        guard let source = sources[id], case .camera(let identity) = source.kind else {
            fail(id, .noTarget, attempt: attempt)
            return
        }
        guard authorized() else {
            fail(id, .notPermitted, attempt: attempt)
            return
        }
        let candidates = await candidates()
        // Thiết bị đã gắn cho camera khác đang chạy không được lấy.
        let taken = Set(boundDevice.filter { $0.key != id }.values)
        // Thiết bị ghi trong danh tính của camera khác (kể cả camera chưa chạy) không lấy theo kiểu máy (M5).
        let reserved = CameraMatcher.reservedIDs(in: sources, except: id)
        guard
            let match = CameraMatcher.bestMatch(for: identity, among: candidates, taken: taken, reserved: reserved)
        else {
            fail(id, .noTarget, attempt: attempt)
            return
        }
        let capture: CameraCaptureSource
        do {
            capture = try captureObject(for: id)
        } catch {
            fail(id, .failed, attempt: attempt)
            return
        }
        let format: CameraFormat
        do {
            format = try await capture.start(
                uniqueID: match.uniqueID, format: source.cameraFormat, mirrored: source.mirrored)
        } catch let error as CameraCaptureError {
            logger.error(
                "Không chạy được camera \(id.rawValue, privacy: .public): \(String(describing: error), privacy: .public)"
            )
            switch error {
            case .timedOut: fail(id, .timedOut, attempt: attempt)
            case .deviceMissing: fail(id, .noTarget, attempt: attempt)
            case .inUse: fail(id, .inUse, attempt: attempt)
            case .failed: fail(id, .failed, attempt: attempt)
            }
            return
        } catch {
            fail(id, .failed, attempt: attempt)
            return
        }
        switch core.didStart(id, attempt: attempt) {
        case .accepted:
            boundDevice[id] = match.uniqueID
            startedWith[id] = Setup(identity: match.identity, source: source)
            runningFormats[id] = format
            hub.register(capture)
            if match.identity != identity {
                onIdentityChange?(id, match.identity)
            }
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

    private func captureObject(for id: InputSourceID) throws -> CameraCaptureSource {
        if let existing = captures[id] {
            return existing
        }
        let capture = try CameraCaptureSource(id: id, device: device)
        capture.onStateChange = { [weak self] state in
            guard case .lost = state else { return }
            Task { @MainActor in self?.lost(id) }
        }
        captures[id] = capture
        return capture
    }

    private func lost(_ id: InputSourceID) {
        boundDevice[id] = nil
        runningFormats[id] = nil
        core.didLose(id, now: Self.now())
        tick()
    }
}
