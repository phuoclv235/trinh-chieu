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
        didSet { tick() }
    }
    /// Gọi trên luồng chính khi trạng thái một camera đổi.
    public var onStatusChange: ((InputSourceID, Status?) -> Void)?
    /// Gọi khi một camera được nhận lại qua thiết bị có mã khác (đổi cổng cắm): bên gọi lưu định danh mới vào cài đặt.
    public var onIdentityChange: ((InputSourceID, CameraIdentity) -> Void)?

    private let device: any MTLDevice
    private let provider: any CameraDeviceProviding
    private let authorized: @MainActor () -> Bool
    /// Định dạng camera đang chạy thật (sau khi thiết bị nhận), để giao diện hiện trên thẻ và gợi ý hệ khung.
    private var runningFormats: [InputSourceID: CameraFormat] = [:]
    private var core = CaptureSupervisor()
    private var demanded: [InputSourceID] = []
    private var captures: [InputSourceID: CameraCaptureSource] = [:]
    /// Thiết bị đang gắn cho từng camera đang chạy.
    private var boundDevice: [InputSourceID: String] = [:]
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
        timer?.cancel()
        timer = nil
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        demanded = []
        core = CaptureSupervisor()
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
                Task { await self.start(id) }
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

    // MARK: - Bắt đầu, dừng

    private func stop(_ id: InputSourceID) {
        guard let capture = captures[id] else { return }
        if core.phases[id] == nil {
            captures[id] = nil
            boundDevice[id] = nil
            runningFormats[id] = nil
            hub.remove(id)
        }
        Task { await capture.stop() }
    }

    private func start(_ id: InputSourceID) async {
        guard let source = sources[id], case .camera(let identity) = source.kind else {
            fail(id, .noTarget)
            return
        }
        guard authorized() else {
            fail(id, .notPermitted)
            return
        }
        let candidates = await candidates()
        // Thiết bị đã gắn cho camera khác đang chạy không được lấy.
        let taken = Set(boundDevice.filter { $0.key != id }.values)
        guard let match = CameraMatcher.bestMatch(for: identity, among: candidates, taken: taken) else {
            fail(id, .noTarget)
            return
        }
        let capture: CameraCaptureSource
        do {
            capture = try captureObject(for: id)
        } catch {
            fail(id, .failed)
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
            case .timedOut: fail(id, .timedOut)
            case .deviceMissing: fail(id, .noTarget)
            case .inUse: fail(id, .inUse)
            case .failed: fail(id, .failed)
            }
            return
        } catch {
            fail(id, .failed)
            return
        }
        if core.didStart(id) {
            boundDevice[id] = match.uniqueID
            runningFormats[id] = format
            hub.register(capture)
            if match.identity != identity {
                onIdentityChange?(id, match.identity)
            }
        } else {
            await capture.stop()
        }
        tick()
    }

    private func fail(_ id: InputSourceID, _ reason: CaptureSupervisor.Reason) {
        core.didFail(id, reason: reason, now: Self.now())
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
