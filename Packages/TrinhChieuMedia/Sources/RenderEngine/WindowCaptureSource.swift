import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Metal
import QuartzCore
import ScreenCaptureKit
import os

/// Chụp một cửa sổ (Zoom) bằng ScreenCaptureKit làm nguồn vào (TZ.3).
///
/// Khung tới là đệm IOSurface BGRA, bọc thành texture qua `CVMetalTextureCache` (không sao chép điểm ảnh trên CPU),
/// giữ khung mới nhất sau một khoá. Luồng dừng (cửa sổ đóng, thu nhỏ, lỗi): báo `.lost` và **giữ khung cuối**.
public final class WindowCaptureSource: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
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
    private let textureCache: CVMetalTextureCache
    private let latest = OSAllocatedUnfairLock<InputFrame?>(initialState: nil)
    /// Luồng đang chạy; đọc ghi dưới `streamLock` (SCStream không Sendable).
    private var activeStream: SCStream?
    private let streamLock = NSLock()
    private let stateLock = OSAllocatedUnfairLock<State>(initialState: .idle)
    private let queue = DispatchQueue(label: "app.trinhchieu.capture", qos: .userInteractive)
    private let logger = Logger(subsystem: "app.trinhchieu.RenderEngine", category: "WindowCapture")
    /// Gọi trên một luồng nền khi trạng thái đổi.
    public var onStateChange: (@Sendable (State) -> Void)?

    public init(id: InputSourceID, device: any MTLDevice) throws {
        self.id = id
        var cache: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        guard status == kCVReturnSuccess, let cache else {
            throw RenderEngineError.textureUnavailable
        }
        textureCache = cache
        super.init()
    }

    public var state: State { stateLock.withLock { $0 } }

    /// Khung mới nhất (giữ cả khi luồng đã dừng); `nil` khi chưa từng có khung.
    public func latestFrame() -> InputFrame? {
        latest.withLock { $0 }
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
        await stop(keepState: true)
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        let size = Self.outputSize(windowSize: window.frame.size, scale: scale)
        configuration.width = Int(size.width)
        configuration.height = Int(size.height)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: Self.framesPerSecond)
        configuration.queueDepth = 3
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.colorSpaceName = CGColorSpace.sRGB
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        streamLock.withLock { activeStream = stream }
        setState(.running)
        logger.info("Bắt đầu chụp cửa sổ \(Int(size.width))x\(Int(size.height))")
    }

    /// Dừng chụp, giữ khung cuối.
    public func stop() async {
        await stop(keepState: false)
    }

    private func stop(keepState: Bool) async {
        let stream = streamLock.withLock { () -> SCStream? in
            defer { activeStream = nil }
            return activeStream
        }
        if let stream {
            try? await stream.stopCapture()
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
        if state != .running {
            setState(.running)
        }
    }

    public func stream(_ stream: SCStream, didStopWithError error: any Error) {
        streamLock.withLock {
            if activeStream === stream { activeStream = nil }
        }
        logger.error("Luồng chụp dừng: \(String(describing: error), privacy: .public)")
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

/// Bộ nguồn vào dùng chung cho mọi đầu ra: tra khung mới nhất theo mã nguồn.
public final class InputFrameHub: InputFrameProvider, @unchecked Sendable {
    private let sources = OSAllocatedUnfairLock<[InputSourceID: WindowCaptureSource]>(initialState: [:])

    public init() {}

    public func register(_ source: WindowCaptureSource) {
        sources.withLock { $0[source.id] = source }
    }

    public func remove(_ id: InputSourceID) {
        sources.withLock { $0[id] = nil }
    }

    public func latestTexture(for id: InputSourceID, consumer: OutputRole) -> InputFrame? {
        sources.withLock { $0[id] }?.latestFrame()
    }
}
