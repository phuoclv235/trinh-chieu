import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Metal
import QuartzCore
import ScreenCaptureKit
import os

/// Tên cũ từ TZ.3 (chụp cửa sổ Zoom), giữ cho mã đang dùng.
public typealias WindowCaptureSource = ScreenCaptureSource

/// Chụp một cửa sổ, ứng dụng hay màn hình bằng ScreenCaptureKit làm nguồn vào (TZ.3, tổng quát hoá ở TZ.4 PR 2).
///
/// Khung tới là đệm IOSurface BGRA, bọc thành texture qua `CVMetalTextureCache` (không sao chép điểm ảnh trên CPU),
/// giữ khung mới nhất sau một khoá. Luồng dừng (cửa sổ đóng, thu nhỏ, lỗi): báo `.lost` và giữ khung cuối, tối đa
/// ``frameHoldSeconds`` nếu có đặt (Nguồn bắt hình: 5 giây rồi trống; Nguồn Zoom của TZ.3: giữ mãi).
///
/// Lời gọi ScreenCaptureKit (bắt đầu, dừng) có thời hạn ``CaptureSupervisor/callTimeoutSeconds``: quá hạn thì báo lỗi
/// ``ScreenCaptureError/timedOut``, không bao giờ treo người gọi.
public final class ScreenCaptureSource: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    public enum State: Sendable, Equatable {
        case idle
        case running
        case lost(String)
    }

    /// Cỡ ra tối đa của khung chụp.
    public static let maximumSize = CGSize(width: 1920, height: 1080)
    /// Tần số chụp.
    public static let framesPerSecond: Int32 = 30

    public let id: InputSourceID
    /// Mất hình bao lâu thì thôi trả khung cuối; `nil`: giữ mãi.
    public let frameHoldSeconds: CFTimeInterval?
    private let textureCache: CVMetalTextureCache
    private let latest = OSAllocatedUnfairLock<InputFrame?>(initialState: nil)
    /// Luồng đang chạy; đọc ghi dưới `streamLock` (SCStream không Sendable).
    private var activeStream: SCStream?
    private let streamLock = NSLock()
    private let stateLock = OSAllocatedUnfairLock<State>(initialState: .idle)
    /// Lúc mất hình (`CACurrentMediaTime`); `nil` khi đang có hình hay chưa từng chạy.
    private let lostAt = OSAllocatedUnfairLock<CFTimeInterval?>(initialState: nil)
    private let queue = DispatchQueue(label: "app.trinhchieu.capture", qos: .userInteractive)
    private let logger = Logger(.input, "WindowCapture")
    /// Gọi trên một luồng nền khi trạng thái đổi.
    public var onStateChange: (@Sendable (State) -> Void)?

    public init(id: InputSourceID, device: any MTLDevice, frameHoldSeconds: CFTimeInterval? = nil) throws {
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

    /// Khung mới nhất (giữ cả khi luồng đã dừng, tới ``frameHoldSeconds``); `nil` khi chưa từng có khung.
    public func latestFrame() -> InputFrame? {
        if let frameHoldSeconds {
            let lost = lostAt.withLock { $0 }
            let now = CACurrentMediaTime()
            guard CaptureSupervisor.holdsFrame(lostAt: lost, now: now, limit: frameHoldSeconds) else {
                return nil
            }
        }
        return latest.withLock { $0 }
    }

    /// Cỡ ra cho cửa sổ cỡ `windowSize` điểm trên màn `scale`x: giữ tỉ lệ, không quá 1920×1080, số chẵn.
    public static func outputSize(windowSize: CGSize, scale: CGFloat) -> CGSize {
        let pixels = CGSize(width: windowSize.width * max(scale, 1), height: windowSize.height * max(scale, 1))
        guard pixels.width > 0, pixels.height > 0 else { return .zero }
        let factor = min(1, maximumSize.width / pixels.width, maximumSize.height / pixels.height)
        func even(_ value: CGFloat) -> CGFloat { max(2, (value * factor / 2).rounded(.down) * 2) }
        return CGSize(width: even(pixels.width), height: even(pixels.height))
    }

    /// Bắt đầu chụp `window`. Đang chụp cửa sổ khác thì dừng trước.
    public func start(window: SCWindow, scale: CGFloat) async throws {
        try await start(
            filter: SCContentFilter(desktopIndependentWindow: window), contentSize: window.frame.size, scale: scale)
    }

    /// Bắt đầu chụp theo `filter` (cửa sổ, ứng dụng trên một màn, cả màn hình trừ cửa sổ của Hệ thống). Đang chụp thì
    /// dừng luồng cũ trước. `contentSize` tính bằng điểm; cỡ ra giữ tỉ lệ, không quá 1920×1080.
    public func start(
        filter: SCContentFilter, contentSize: CGSize, scale: CGFloat,
        framesPerSecond: Int = InputSource.defaultFrameRate, showsCursor: Bool = false
    ) async throws {
        await stop(keepState: true)
        let configuration = SCStreamConfiguration()
        let size = Self.outputSize(windowSize: contentSize, scale: scale)
        configuration.width = Int(size.width)
        configuration.height = Int(size.height)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        let rate = InputSource.frameRates.contains(framesPerSecond) ? framesPerSecond : InputSource.defaultFrameRate
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(rate))
        // 5 bề mặt: luồng vẽ giữ khung tới lần vẽ sau khi GPU xong (lần văng 24/12), màn xem trước và LED cùng giữ;
        // bể 3 bề mặt dễ cạn làm hình Zoom trên LED rớt khung (dò lỗi 25/12, P4). Thêm khoảng 16 MB ở 1080p.
        configuration.queueDepth = 5
        configuration.showsCursor = showsCursor
        configuration.capturesAudio = false
        configuration.colorSpaceName = CGColorSpace.sRGB
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        let box = StreamBox(stream: stream)
        do {
            try await ScreenCaptureCall.run(seconds: CaptureSupervisor.callTimeoutSeconds) {
                try await box.stream.startCapture()
            }
        } catch {
            // Quá hạn: luồng có thể vẫn mở muộn, dừng nó ở nền.
            Task.detached { try? await box.stream.stopCapture() }
            throw error
        }
        streamLock.withLock { activeStream = stream }
        lostAt.withLock { $0 = nil }
        setState(.running)
        logger.info("Bắt đầu chụp \(Int(size.width))x\(Int(size.height)) ở \(rate) khung/giây")
    }

    /// Dừng chụp, giữ khung cuối (tới ``frameHoldSeconds`` nếu có đặt).
    public func stop() async {
        lostAt.withLock { $0 = $0 ?? CACurrentMediaTime() }
        await stop(keepState: false)
    }

    private func stop(keepState: Bool) async {
        let stream = streamLock.withLock { () -> SCStream? in
            defer { activeStream = nil }
            return activeStream
        }
        if let stream {
            let box = StreamBox(stream: stream)
            try? await ScreenCaptureCall.run(seconds: CaptureSupervisor.callTimeoutSeconds) {
                try await box.stream.stopCapture()
            }
        }
        if !keepState {
            setState(.idle)
        }
    }

    /// Bỏ khung cuối (khi tắt hẳn nguồn).
    public func clearFrame() {
        latest.withLock { $0 = nil }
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

    // MARK: - SCStreamOutput, SCStreamDelegate

    public func stream(
        _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType
    ) {
        guard type == .screen, sampleBuffer.isValid, Self.isCompleteFrame(sampleBuffer),
            let pixelBuffer = sampleBuffer.imageBuffer
        else { return }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, textureCache, pixelBuffer, nil, .bgra8Unorm, width, height, 0, &cvTexture)
        guard status == kCVReturnSuccess, let cvTexture, let texture = CVMetalTextureGetTexture(cvTexture) else {
            return
        }
        let frame = InputFrame(texture: texture, timestamp: CACurrentMediaTime(), retain: cvTexture)
        latest.withLock { $0 = frame }
        lostAt.withLock { $0 = nil }
        if state != .running {
            setState(.running)
        }
    }

    public func stream(_ stream: SCStream, didStopWithError error: any Error) {
        streamLock.withLock {
            if activeStream === stream { activeStream = nil }
        }
        logger.error("Luồng chụp dừng: \(String(describing: error), privacy: .public)")
        lostAt.withLock { $0 = $0 ?? CACurrentMediaTime() }
        setState(.lost(error.localizedDescription))
    }

    /// Khung có hình thật (ScreenCaptureKit gửi cả khung "không đổi" hay "trống" khi cửa sổ đứng yên hoặc bị che).
    private static func isCompleteFrame(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let raw = attachments.first?[.status] as? Int,
            let status = SCFrameStatus(rawValue: raw)
        else { return false }
        return status == .complete
    }
}

extension ScreenCaptureSource: InputFrameSource {}

/// SCStream không Sendable; hộp này đưa nó vào lời gọi có thời hạn (chỉ gọi hàm của chính SCStream).
private struct StreamBox: @unchecked Sendable {
    let stream: SCStream
}

public enum ScreenCaptureError: Error, Sendable, Equatable {
    /// Lời gọi ScreenCaptureKit quá thời hạn.
    case timedOut
}

/// Lời gọi ScreenCaptureKit có thời hạn. ScreenCaptureKit không nhận huỷ, nên không dùng nhóm việc (nhóm chờ mọi việc
/// con xong): việc gọi chạy riêng, ai xong trước (kết quả hay hết hạn) trả cho người gọi, việc kia bị bỏ.
enum ScreenCaptureCall {
    static func run<Value: Sendable>(
        seconds: Double, _ operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let claimed = OSAllocatedUnfairLock(initialState: false)
        @Sendable func claim() -> Bool {
            claimed.withLock { done in
                defer { done = true }
                return !done
            }
        }
        return try await withCheckedThrowingContinuation { continuation in
            let work = Task {
                do {
                    let value = try await operation()
                    if claim() { continuation.resume(returning: value) }
                } catch {
                    if claim() { continuation.resume(throwing: error) }
                }
            }
            // Hẹn giờ bằng GCD, không bằng Task.sleep: khi các luồng của Swift Concurrency đang bận (việc treo, máy
            // đang tải), thời hạn vẫn tới đúng giờ.
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds) {
                if claim() {
                    work.cancel()
                    continuation.resume(throwing: ScreenCaptureError.timedOut)
                }
            }
        }
    }
}

/// Bộ nguồn vào dùng chung cho mọi đầu ra: tra khung mới nhất theo mã nguồn. Nhận mọi nguồn khung
/// (``InputFrameSource``): chụp màn hình, sau này luồng Zoom qua Cầu nối (TZ.7), camera.
public final class InputFrameHub: InputFrameProvider, @unchecked Sendable {
    private let sources = OSAllocatedUnfairLock<[InputSourceID: any InputFrameSource]>(initialState: [:])

    public init() {}

    /// Thêm hoặc thay nguồn cùng mã.
    public func register(_ source: any InputFrameSource) {
        sources.withLock { $0[source.id] = source }
    }

    public func remove(_ id: InputSourceID) {
        sources.withLock { $0[id] = nil }
        holds.withLock { $0[id] = nil }
    }

    /// Nguồn đang đăng ký với mã `id`.
    public func source(_ id: InputSourceID) -> (any InputFrameSource)? {
        sources.withLock { $0[id] }
    }

    /// Mã các nguồn đang đăng ký.
    public var registeredIDs: Set<InputSourceID> {
        sources.withLock { Set($0.keys) }
    }

    public func latestTexture(for id: InputSourceID, consumer: OutputRole) -> InputFrame? {
        let held = holds.withLock { $0[id] }
        guard var frame = held ?? sources.withLock({ $0[id] })?.latestFrame() else { return nil }
        frame.adjust = adjusts.withLock { $0[id] }
        frame.chroma = chromas.withLock { $0[id] }
        return frame
    }

    /// Khung giữ lại của nguồn đang "Giữ hình" (TH.1: thao tác riêng trong trang mà LED không thấy). Giữ khung là giữ
    /// luôn bộ đệm điểm ảnh của nó (`retain`), nên bộ chụp không ghi đè lên khung đang giữ.
    private let holds = OSAllocatedUnfairLock<[InputSourceID: InputFrame]>(initialState: [:])

    /// Bật thì mọi đầu ra đứng ở khung hiện tại của nguồn `id` tới khi tắt. Nguồn chưa có khung nào thì không giữ gì
    /// (trả `false`).
    @discardableResult
    public func setHold(_ on: Bool, for id: InputSourceID) -> Bool {
        guard on else {
            holds.withLock { $0[id] = nil }
            return true
        }
        guard let frame = sources.withLock({ $0[id] })?.latestFrame() else { return false }
        holds.withLock { $0[id] = frame }
        return true
    }

    /// Nguồn `id` đang Giữ hình.
    public func isHeld(_ id: InputSourceID) -> Bool {
        holds.withLock { $0[id] != nil }
    }

    /// Chỉnh hình theo nguồn (N3a.2). Đổi ở đây không khởi động lại phiên bắt hình, không tạo lại texture.
    private let adjusts = OSAllocatedUnfairLock<[InputSourceID: SourceAdjust]>(initialState: [:])

    /// Đặt chỉnh hình của một nguồn. `nil` hoặc không chỉnh gì: vẽ nguyên khung ("So với gốc" đẩy `nil`).
    public func setAdjust(_ adjust: SourceAdjust?, for id: InputSourceID) {
        let cleaned = adjust?.clamped()
        adjusts.withLock { $0[id] = cleaned?.isNone == false ? cleaned : nil }
    }

    /// Khoá màu theo nguồn (TV.7): bộ số shader tính sẵn một lần khi danh sách đổi, không tính mỗi khung.
    private let chromas = OSAllocatedUnfairLock<[InputSourceID: ChromaKey.Parameters]>(initialState: [:])

    /// Thay cả bảng chỉnh hình và Khoá màu theo danh sách nguồn (mỗi lần danh sách đổi).
    public func setAdjusts(from sources: [InputSource]) {
        var table: [InputSourceID: SourceAdjust] = [:]
        var keys: [InputSourceID: ChromaKey.Parameters] = [:]
        for source in sources {
            if let adjust = source.adjust?.clamped(), !adjust.isNone { table[source.id] = adjust }
            if source.matteMode == .chroma, let key = source.chromaKey { keys[source.id] = key.parameters }
        }
        let final = table
        let finalKeys = keys
        adjusts.withLock { $0 = final }
        chromas.withLock { $0 = finalKeys }
    }

    /// Đặt Khoá màu của một nguồn ngay (hộp chỉnh đang kéo thanh trượt), không chờ lưu danh sách. `nil` hay tắt: bỏ.
    public func setChroma(_ key: ChromaKey?, for id: InputSourceID) {
        let parameters = key.flatMap { $0.enabled ? $0.parameters : nil }
        chromas.withLock { $0[id] = parameters }
    }

    private let matteSource = OSAllocatedUnfairLock<PersonMatteEngine?>(initialState: nil)

    /// Gắn bộ tách người (TV.5). `nil`: mọi camera vẽ nguyên khung.
    public func setMatteSource(_ engine: PersonMatteEngine?) {
        matteSource.withLock { $0 = engine }
    }

    public func latestMatte(for id: InputSourceID, at time: CFTimeInterval) -> InputMatte? {
        matteSource.withLock { $0 }?.latestMatte(for: id, at: time)
    }
}
