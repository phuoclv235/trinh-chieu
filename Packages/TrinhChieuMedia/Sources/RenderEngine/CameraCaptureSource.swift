@preconcurrency import AVFoundation
import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Metal
import QuartzCore
import os

/// Bắt hình một camera bằng AVFoundation làm Nguồn vào (TV.1 PR 2).
///
/// Một `AVCaptureSession` cho mỗi camera đang cần. Khung tới là đệm BGRA (đi chung đường Metal với Nguồn bắt hình),
/// bọc thành texture qua `CVMetalTextureCache` (không chép điểm ảnh trên CPU), giữ khung mới nhất sau một khoá. Mất
/// camera (rút dây, ứng dụng khác chiếm, phiên báo lỗi, máy ngủ): báo `.lost`, giữ khung cuối ``frameHoldSeconds``.
///
/// Mọi lời gọi AVFoundation (cấu hình, `startRunning`, `stopRunning`) chạy trên hàng đợi riêng của nguồn, có thời hạn
/// ``CaptureSupervisor/callTimeoutSeconds``: quá hạn thì báo ``CameraCaptureError/timedOut``, không bao giờ treo người
/// gọi, luồng chính hay luồng vẽ.
public final class CameraCaptureSource: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, PixelBufferFrameSource,
    @unchecked Sendable
{
    public enum State: Sendable, Equatable {
        case idle
        case running
        /// Mất hình; `inUse`: thiết bị đang bị ứng dụng khác chiếm.
        case lost(String, inUse: Bool)
    }

    public let id: InputSourceID
    /// Mất hình bao lâu thì thôi trả khung cuối.
    public let frameHoldSeconds: CFTimeInterval
    private let textureCache: CVMetalTextureCache
    private let latest = OSAllocatedUnfairLock<InputFrame?>(initialState: nil)
    /// Đệm của khung mới nhất cho bộ tách người (TV.5): cùng khung với `latest`, đã lật gương nếu có.
    private let latestBuffer = OSAllocatedUnfairLock<CameraPixelFrame?>(initialState: nil)
    private let lostAt = OSAllocatedUnfairLock<CFTimeInterval?>(initialState: nil)
    private let stateLock = OSAllocatedUnfairLock<State>(initialState: .idle)
    /// Phiên đang chạy; chỉ đọc ghi trên `sessionQueue`.
    private var session: AVCaptureSession?
    private var observers: [any NSObjectProtocol] = []
    /// Hàng đợi của mọi lời gọi AVFoundation cho nguồn này (cấu hình, chạy, dừng).
    private let sessionQueue = DispatchQueue(label: "app.trinhchieu.camera.session", qos: .userInitiated)
    /// Hàng đợi nhận khung.
    private let frameQueue = DispatchQueue(label: "app.trinhchieu.camera.frames", qos: .userInteractive)
    private let logger = Logger(.input, "Camera")
    /// Gọi trên một luồng nền khi trạng thái đổi.
    public var onStateChange: (@Sendable (State) -> Void)?

    public init(
        id: InputSourceID, device: any MTLDevice, frameHoldSeconds: CFTimeInterval = CaptureSupervisor.frameHoldSeconds
    )
        throws
    {
        self.id = id
        self.frameHoldSeconds = frameHoldSeconds
        var cache: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        guard status == kCVReturnSuccess, let cache else {
            throw RenderEngineError.textureUnavailable
        }
        textureCache = cache
        super.init()
    }

    public var state: State { stateLock.withLock { $0 } }

    /// Khung mới nhất (giữ tới ``frameHoldSeconds`` sau khi mất hình); `nil` khi chưa từng có khung.
    public func latestFrame() -> InputFrame? {
        let lost = lostAt.withLock { $0 }
        guard CaptureSupervisor.holdsFrame(lostAt: lost, now: CACurrentMediaTime(), limit: frameHoldSeconds) else {
            return nil
        }
        return latest.withLock { $0 }
    }

    /// Đệm khung mới nhất (TV.5), cùng quy tắc giữ khung cuối với ``latestFrame()``.
    public func latestPixelBuffer() -> CameraPixelFrame? {
        let lost = lostAt.withLock { $0 }
        guard CaptureSupervisor.holdsFrame(lostAt: lost, now: CACurrentMediaTime(), limit: frameHoldSeconds) else {
            return nil
        }
        return latestBuffer.withLock { $0 }
    }

    /// Bắt đầu bắt hình thiết bị `uniqueID` ở định dạng `format` (`nil`: tự chọn theo ``CameraFormatPicker``).
    /// Đang chạy thì dừng phiên cũ trước. Trả định dạng thật đã đặt.
    @discardableResult
    public func start(uniqueID: String, format: CameraFormat?, mirrored: Bool) async throws -> CameraFormat {
        let chosen = try await CameraCall.run(seconds: CaptureSupervisor.callTimeoutSeconds, queue: sessionQueue) {
            [self] in
            try self.configureAndRun(uniqueID: uniqueID, format: format, mirrored: mirrored)
        }
        lostAt.withLock { $0 = nil }
        setState(.running)
        logger.info(
            "Bắt đầu camera \(self.id.rawValue, privacy: .public) \(chosen.width)x\(chosen.height) ở \(chosen.frameRate) khung/giây"
        )
        return chosen
    }

    /// Dừng bắt hình, giữ khung cuối (tới ``frameHoldSeconds``).
    public func stop() async {
        lostAt.withLock { $0 = $0 ?? CACurrentMediaTime() }
        _ = try? await CameraCall.run(seconds: CaptureSupervisor.callTimeoutSeconds, queue: sessionQueue) { [self] in
            self.tearDown()
        }
        setState(.idle)
    }

    /// Bỏ khung cuối (khi tắt hẳn nguồn).
    public func clearFrame() {
        latest.withLock { $0 = nil }
    }

    // MARK: - Trên sessionQueue

    private func configureAndRun(uniqueID: String, format: CameraFormat?, mirrored: Bool) throws -> CameraFormat {
        tearDown()
        guard let device = AVCaptureDevice(uniqueID: uniqueID) else {
            throw CameraCaptureError.deviceMissing
        }
        if device.isInUseByAnotherApplication {
            throw CameraCaptureError.inUse
        }
        let session = AVCaptureSession()
        session.beginConfiguration()
        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            session.commitConfiguration()
            throw CameraCaptureError.failed(String(describing: error))
        }
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw CameraCaptureError.failed(UIText.t("Không thêm được đầu vào"))
        }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        output.setSampleBufferDelegate(self, queue: frameQueue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            throw CameraCaptureError.failed(UIText.t("Không thêm được đầu ra khung hình"))
        }
        session.addOutput(output)
        // macOS không có preset `.inputPriority`: phiên tự chọn lại định dạng khi chạy, trừ khi thiết bị còn bị khoá cấu hình
        // tới sau `startRunning()` (lời khuyên ở `AVCaptureDevice.lockForConfiguration()`). `apply` giữ khoá, mở ở dưới.
        let (chosen, locked) = Self.apply(format: format, to: device)
        defer { if locked { device.unlockForConfiguration() } }
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
        }
        session.commitConfiguration()
        observe(session)
        self.session = session
        session.startRunning()
        guard session.isRunning else {
            tearDown()
            throw device.isInUseByAnotherApplication ? CameraCaptureError.inUse : .failed(UIText.t("Phiên không chạy"))
        }
        return chosen
    }

    /// Đặt định dạng và tần số khung lên thiết bị; trả định dạng thật và việc thiết bị còn bị khoá cấu hình (bên gọi mở
    /// khoá sau `startRunning()`). Không khoá được thiết bị thì giữ định dạng hiện có (camera vẫn lên hình).
    private static func apply(
        format wanted: CameraFormat?, to device: AVCaptureDevice
    ) -> (format: CameraFormat, locked: Bool) {
        let options = CameraDevices.formats(of: device)
        let current = CameraDevices.describe(device.activeFormat, frameRate: nil)
        guard let target = CameraFormatPicker.pick(wanted: wanted, available: options.map(\.format)),
            let match = options.first(where: { $0.format == target })
        else { return (current, false) }
        do {
            try device.lockForConfiguration()
        } catch {
            return (current, false)
        }
        device.activeFormat = match.native
        let duration = CMTime(value: 1, timescale: CMTimeScale(target.frameRate))
        if match.native.videoSupportedFrameRateRanges.contains(where: {
            $0.minFrameDuration <= duration && duration <= $0.maxFrameDuration
        }) {
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
        }
        return (target, true)
    }

    private func observe(_ session: AVCaptureSession) {
        let center = NotificationCenter.default
        let runtime = center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { [weak self] note in
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
            self?.lose(error.map { String(describing: $0) } ?? UIText.t("Lỗi phiên camera"), inUse: false)
        }
        let interrupted = center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil
        ) { [weak self] _ in
            self?.lose(UIText.t("Camera bị ngắt"), inUse: true)
        }
        observers = [runtime, interrupted]
    }

    private func tearDown() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        guard let session else { return }
        self.session = nil
        if session.isRunning {
            session.stopRunning()
        }
    }

    private func lose(_ reason: String, inUse: Bool) {
        logger.error("Mất camera \(self.id.rawValue, privacy: .public): \(reason, privacy: .public)")
        lostAt.withLock { $0 = $0 ?? CACurrentMediaTime() }
        sessionQueue.async { [self] in self.tearDown() }
        setState(.lost(reason, inUse: inUse))
    }

    /// Thiết bị của nguồn vừa bị rút (bên giám sát gọi khi nhận thông báo ngắt thiết bị).
    public func deviceDisconnected() {
        lose(UIText.t("Camera đã rút"), inUse: false)
    }

    private func setState(_ state: State) {
        let changed = stateLock.withLock { current -> Bool in
            guard current != state else { return false }
            current = state
            return true
        }
        if changed {
            onStateChange?(state)
        }
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    public func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard sampleBuffer.isValid, let pixelBuffer = sampleBuffer.imageBuffer else { return }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, textureCache, pixelBuffer, nil, .bgra8Unorm, width, height, 0, &cvTexture)
        guard status == kCVReturnSuccess, let cvTexture, let texture = CVMetalTextureGetTexture(cvTexture) else {
            return
        }
        let now = CACurrentMediaTime()
        let frame = InputFrame(texture: texture, timestamp: now, retain: cvTexture)
        latest.withLock { $0 = frame }
        let pixelFrame = CameraPixelFrame(buffer: pixelBuffer, timestamp: now)
        latestBuffer.withLock { $0 = pixelFrame }
        lostAt.withLock { $0 = nil }
        if state != .running {
            setState(.running)
        }
    }
}

extension CameraCaptureSource: InputFrameSource {}

public enum CameraCaptureError: Error, Sendable, Equatable {
    /// Lời gọi AVFoundation quá thời hạn.
    case timedOut
    /// Thiết bị không còn (rút, đổi cổng).
    case deviceMissing
    /// Ứng dụng khác đang dùng camera.
    case inUse
    case failed(String)
}

/// Lời gọi AVFoundation có thời hạn: chạy `operation` trên `queue`, ai xong trước (kết quả hay hết hạn) trả cho người
/// gọi. Hết hạn thì lời gọi vẫn chạy nốt trên hàng đợi của nó (AVFoundation không huỷ được), kết quả bị bỏ.
enum CameraCall {
    static func run<Value: Sendable>(
        seconds: Double, queue: DispatchQueue, _ operation: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        let claimed = OSAllocatedUnfairLock(initialState: false)
        @Sendable func claim() -> Bool {
            claimed.withLock { done in
                defer { done = true }
                return !done
            }
        }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let value = try operation()
                    if claim() { continuation.resume(returning: value) }
                } catch {
                    if claim() { continuation.resume(throwing: error) }
                }
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds) {
                if claim() { continuation.resume(throwing: CameraCaptureError.timedOut) }
            }
        }
    }
}
