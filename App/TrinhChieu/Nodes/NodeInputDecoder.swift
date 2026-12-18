import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Metal
import NodeSync
import QuartzCore
import RenderEngine
import VideoToolbox

/// Nguồn khung của một Nguồn vào nhận qua mạng (TM.9 ở máy con, camera máy con ở máy chủ TM.12) trong `InputFrameHub`.
/// Khung mới nhất giữ dưới khoá; lõi dựng hình chỉ đọc (không chặn). Mất luồng thì khung cuối vẫn giữ.
final class NodeInputFrameSource: InputFrameSource, @unchecked Sendable {
    let id: InputSourceID
    private let lock = NSLock()
    private var frame: InputFrame?
    private var lastFrameAt: TimeInterval?

    init(id: InputSourceID) {
        self.id = id
    }

    func latestFrame() -> InputFrame? {
        lock.withLock { frame }
    }

    func store(_ next: InputFrame, uptime: TimeInterval) {
        lock.withLock {
            frame = next
            lastFrameAt = uptime
        }
    }

    /// Có khung trong ``NodeInputStreamHealth/silenceLimit`` giây vừa qua.
    func hasRecentFrame(now: TimeInterval) -> Bool {
        lock.withLock { lastFrameAt.map { now - $0 <= NodeInputStreamHealth.silenceLimit } ?? false }
    }
}

/// Giải nén H.264 phần cứng một nguồn (không lùi về phần mềm), dùng chung cho TM.9 (máy con, ``NodeInputLink``) và
/// TM.12 (máy chủ, ``NodeUplinkReceiver``). Chỉ dùng tuần tự từ một tác vụ hay một hàng đợi; giải nén đồng bộ (gọi lại
/// xong trước khi `decode` trả) nên không có trạng thái chia sẻ với luồng khác ngoài ``NodeInputFrameSource``.
final class NodeInputDecoder: @unchecked Sendable {
    private let source: NodeInputFrameSource
    private let cache: CVMetalTextureCache
    private var config: NodeInputConfig?
    private var format: CMVideoFormatDescription?
    private var session: VTDecompressionSession?
    /// Chờ khung khoá (mới mở, vừa đổi cấu hình, vừa lỗi): khung thường bị bỏ.
    private var waitingForKeyFrame = true

    init?(device: any MTLDevice, source: NodeInputFrameSource) {
        var created: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &created) == kCVReturnSuccess,
            let created
        else {
            return nil
        }
        cache = created
        self.source = source
    }

    deinit {
        reset()
    }

    /// Một bản ghi. `false` khi giải nén lỗi (bên gọi đếm bằng `NodeInputStreamHealth`).
    func handle(_ record: NodeInputRecord) -> Bool {
        switch record.type {
        case .config:
            guard let next = NodeInputConfig(payload: record.payload) else { return false }
            return configure(next)
        case .frame:
            if waitingForKeyFrame {
                guard record.isKeyFrame else { return true }
            }
            guard session != nil, decode(record) else {
                waitingForKeyFrame = true
                return false
            }
            waitingForKeyFrame = false
            return true
        case .heartbeat, nil:
            return true
        }
    }

    /// Cấu hình (SPS, PPS) đã đọc: tạo lại phiên giải nén khi khác cấu hình đang dùng. `false` khi không tạo được.
    func configure(_ next: NodeInputConfig) -> Bool {
        guard next != config || session == nil else { return true }
        reset()
        config = next
        return makeSession(next)
    }

    /// Chờ khung khoá kế tiếp (bên gọi vừa bỏ khung vì chậm): khung thường tới trước đó bị bỏ.
    func waitForKeyFrame() {
        waitingForKeyFrame = true
    }

    /// Luồng nối lại: chờ cấu hình, khung khoá mới (khung cuối vẫn giữ ở nguồn).
    func reset() {
        if let session {
            VTDecompressionSessionInvalidate(session)
        }
        session = nil
        format = nil
        config = nil
        waitingForKeyFrame = true
    }

    private func makeSession(_ config: NodeInputConfig) -> Bool {
        let sets = config.parameterSets
        let buffers = sets.map { set -> UnsafeMutablePointer<UInt8> in
            let pointer = UnsafeMutablePointer<UInt8>.allocate(capacity: set.count)
            set.copyBytes(to: pointer, count: set.count)
            return pointer
        }
        defer {
            for buffer in buffers {
                buffer.deallocate()
            }
        }
        let pointers = buffers.map { UnsafePointer($0) }
        let sizes = sets.map(\.count)
        var created: CMFormatDescription?
        let status = pointers.withUnsafeBufferPointer { pointerBuffer -> OSStatus in
            sizes.withUnsafeBufferPointer { sizeBuffer -> OSStatus in
                guard let pointerBase = pointerBuffer.baseAddress, let sizeBase = sizeBuffer.baseAddress else {
                    return -1
                }
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault, parameterSetCount: sets.count, parameterSetPointers: pointerBase,
                    parameterSetSizes: sizeBase, nalUnitHeaderLength: 4, formatDescriptionOut: &created)
            }
        }
        guard status == noErr, let created else { return false }
        let specification: [String: Any] = [
            kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder as String: true
        ]
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        var decompression: VTDecompressionSession?
        let made = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault, formatDescription: created,
            decoderSpecification: specification as CFDictionary, imageBufferAttributes: attributes as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &decompression)
        guard made == noErr, let decompression else { return false }
        format = created
        session = decompression
        return true
    }

    private func decode(_ record: NodeInputRecord) -> Bool {
        guard let session, let format, !record.payload.isEmpty else { return false }
        let length = record.payload.count
        var block: CMBlockBuffer?
        guard
            CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: length,
                blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: length,
                flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr,
            let block
        else {
            return false
        }
        let copied = record.payload.withUnsafeBytes { bytes -> OSStatus in
            guard let base = bytes.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: base, blockBuffer: block, offsetIntoDestination: 0, dataLength: length)
        }
        guard copied == noErr else { return false }
        var timing = CMSampleTimingInfo(
            duration: .invalid, presentationTimeStamp: CMTime(value: CMTimeValue(record.pts), timescale: 1000),
            decodeTimeStamp: .invalid)
        var sampleSize = length
        var sample: CMSampleBuffer?
        guard
            CMSampleBufferCreateReady(
                allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: 1,
                sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
                sampleSizeArray: &sampleSize, sampleBufferOut: &sample) == noErr,
            let sample
        else {
            return false
        }
        let decoded = DecodeFlag()
        // Không cờ giải nén bất đồng bộ: gọi lại xong trước khi hàm trả.
        let status = VTDecompressionSessionDecodeFrame(
            session, sampleBuffer: sample, flags: [], infoFlagsOut: nil
        ) { [self] status, _, imageBuffer, _, _ in
            guard status == noErr, let imageBuffer else { return }
            decoded.set(store(imageBuffer))
        }
        return status == noErr && decoded.value
    }

    /// Kết quả của gọi lại giải nén (closure có thể là `@Sendable` nên không ghi thẳng vào biến cục bộ).
    private final class DecodeFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = false

        var value: Bool {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }

        func set(_ newValue: Bool) {
            lock.lock()
            stored = newValue
            lock.unlock()
        }
    }

    private func store(_ pixelBuffer: CVPixelBuffer) -> Bool {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var wrapped: CVMetalTexture?
        guard
            CVMetalTextureCacheCreateTextureFromImage(
                kCFAllocatorDefault, cache, pixelBuffer, nil, .bgra8Unorm, width, height, 0, &wrapped)
                == kCVReturnSuccess,
            let wrapped, let texture = CVMetalTextureGetTexture(wrapped)
        else {
            return false
        }
        source.store(
            InputFrame(texture: texture, timestamp: CACurrentMediaTime(), retain: wrapped),
            uptime: ProcessInfo.processInfo.systemUptime)
        return true
    }
}
