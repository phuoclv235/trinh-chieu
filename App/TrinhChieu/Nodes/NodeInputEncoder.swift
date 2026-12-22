import CoreMedia
import CoreVideo
import Foundation
import IOSurface
import Metal
import NodeSync
import RenderEngine
import VideoToolbox

/// Một phiên nén phần cứng cho một Nguồn vào chuyển tiếp sang máy con: H.264 của TM.9, TM.12, hay HEVC (H.264 khi có máy
/// con không giải nén được HEVC) của hồ sơ đường xa TM.17. Chỉ dùng bộ nén phần cứng: không
/// có hay tạo phiên lỗi thì `init` trả `nil` (bên gọi tắt chuyển tiếp nguồn đó, không rơi về nén phần mềm).
///
/// Gọi ``encode(_:pts:forceKeyFrame:)`` từ một hàng đợi riêng của bên gọi (không phải luồng chính, không phải vòng
/// dựng hình). Kết quả tới ``onRecord`` trên luồng của VideoToolbox: chỉ dựng bản ghi, không chạm trạng thái
/// `@MainActor`. Trước mỗi khung khoá có một bản ghi cấu hình (bộ tham số, cỡ) để máy con vừa mở hay vừa bị bỏ khung giải
/// nén được ngay. Có `callbackQueue` (TM.17) thì luồng của VideoToolbox chỉ chuyển mẫu sang đó, bản ghi dựng ở đó.
final class NodeInputEncoder: @unchecked Sendable {
    let width: Int
    let height: Int
    let codec: NodeInputCodec
    private let session: VTCompressionSession
    private let callbackQueue: DispatchQueue?
    /// Đặt trần dồn dập theo tốc độ trung bình (hồ sơ đường xa).
    private let limitsBurst: Bool
    /// Số khung lỗi liền nhau thì coi bộ nén là hỏng.
    private let maxErrors: Int
    private let lock = NSLock()
    private var invalidated = false
    private var errorsInRow = 0
    /// Bản ghi mới (cấu hình, khung). Gọi trên luồng của VideoToolbox, hay `callbackQueue`.
    private let onRecord: @Sendable (NodeInputRecord) -> Void
    /// Bộ nén báo lỗi (phần cứng bận, hỏng) đủ `maxErrors` khung liền. Gọi trên luồng của VideoToolbox, một lần.
    private let onFailure: @Sendable (OSStatus) -> Void
    private var failed = false

    init?(
        width: Int, height: Int, bitRate: Int, frameRate: Int, codec: NodeInputCodec = .h264,
        limitsBurst: Bool = false, maxErrors: Int = 1, callbackQueue: DispatchQueue? = nil,
        onRecord: @escaping @Sendable (NodeInputRecord) -> Void,
        onFailure: @escaping @Sendable (OSStatus) -> Void
    ) {
        guard width > 0, height > 0 else { return nil }
        let specification: [String: Any] = [
            kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true
        ]
        var created: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault, width: Int32(width), height: Int32(height),
            codecType: codec == .hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264,
            encoderSpecification: specification as CFDictionary,
            imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
            compressionSessionOut: &created)
        guard status == noErr, let created else { return nil }
        let properties: [(CFString, CFTypeRef)] = [
            (kVTCompressionPropertyKey_RealTime, NSNumber(value: true)),
            (
                kVTCompressionPropertyKey_ProfileLevel,
                codec == .hevc ? kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_H264_High_AutoLevel
            ),
            (kVTCompressionPropertyKey_AllowFrameReordering, NSNumber(value: false)),
            (
                kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration,
                NSNumber(value: NodeInputBudget.keyFrameInterval)
            ),
            (kVTCompressionPropertyKey_AverageBitRate, NSNumber(value: bitRate)),
            (kVTCompressionPropertyKey_ExpectedFrameRate, NSNumber(value: frameRate)),
        ]
        for (key, value) in properties {
            // Thuộc tính không hỗ trợ trên máy này: bỏ qua thuộc tính đó, phiên vẫn chạy (trừ thời gian thực, cần có).
            let result = VTSessionSetProperty(created, key: key, value: value)
            if result != noErr, key == kVTCompressionPropertyKey_RealTime {
                VTCompressionSessionInvalidate(created)
                return nil
            }
        }
        if limitsBurst {
            _ = VTSessionSetProperty(
                created, key: kVTCompressionPropertyKey_DataRateLimits, value: Self.burstLimit(bitRate))
        }
        guard VTCompressionSessionPrepareToEncodeFrames(created) == noErr else {
            VTCompressionSessionInvalidate(created)
            return nil
        }
        self.width = width
        self.height = height
        self.codec = codec
        self.callbackQueue = callbackQueue
        self.limitsBurst = limitsBurst
        self.maxErrors = max(maxErrors, 1)
        session = created
        self.onRecord = onRecord
        self.onFailure = onFailure
    }

    deinit {
        invalidate()
    }

    /// Đổi nhịp mong đợi (30 hay 15 khung/giây, ``NodeInputRateGovernor``).
    func setFrameRate(_ frameRate: Int) {
        _ = VTSessionSetProperty(
            session, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: NSNumber(value: frameRate))
    }

    /// Đổi tốc độ khi đang chạy, không dựng lại phiên (TM.17: đổi bậc trong cùng cỡ hình).
    func setBitRate(_ bitRate: Int) {
        guard bitRate > 0 else { return }
        _ = VTSessionSetProperty(
            session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: bitRate))
        if limitsBurst {
            _ = VTSessionSetProperty(
                session, key: kVTCompressionPropertyKey_DataRateLimits, value: Self.burstLimit(bitRate))
        }
    }

    /// Một cặp (byte, giây): không quá 1,5 lần tốc độ trung bình trong 1 giây.
    private static func burstLimit(_ bitRate: Int) -> CFArray {
        [NSNumber(value: bitRate * 3 / 16), NSNumber(value: 1)] as CFArray
    }

    /// Nén một khung. `pixelBuffer` có cỡ khác phiên thì bộ nén tự thu nhỏ. `pts` là mili giây theo đồng hồ máy chủ,
    /// tăng dần. `false` khi phiên đã đóng hay từ chối khung.
    @discardableResult
    func encode(_ pixelBuffer: CVPixelBuffer, pts: UInt64, forceKeyFrame: Bool) -> Bool {
        let closed = lock.withLock { invalidated || failed }
        guard !closed else { return false }
        let time = CMTime(value: CMTimeValue(pts), timescale: 1000)
        let properties: CFDictionary? =
            forceKeyFrame ? ([kVTEncodeFrameOptionKey_ForceKeyFrame as String: true] as CFDictionary) : nil
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: pixelBuffer, presentationTimeStamp: time, duration: .invalid,
            frameProperties: properties, infoFlagsOut: nil
        ) { [weak self] status, _, sample in
            guard let self else { return }
            guard let callbackQueue = self.callbackQueue else {
                self.output(status: status, sample: sample, pts: pts)
                return
            }
            let box = SampleBox(sample: sample)
            callbackQueue.async { [weak self] in
                self?.output(status: status, sample: box.sample, pts: pts)
            }
        }
        if status != noErr {
            fail(status)
            return false
        }
        return true
    }

    func invalidate() {
        guard markInvalidated() else { return }
        finish()
    }

    /// Thôi phát bản ghi ngay, còn việc chờ VideoToolbox xong rồi huỷ phiên thì làm ở `queue` (TM.17: không chặn nhịp).
    func close(on queue: DispatchQueue) {
        guard markInvalidated() else { return }
        queue.async { self.finish() }
    }

    private func markInvalidated() -> Bool {
        lock.withLock {
            guard !invalidated else { return false }
            invalidated = true
            return true
        }
    }

    private func finish() {
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(session)
    }

    // MARK: - Bên trong (luồng của VideoToolbox, hay `callbackQueue`)

    /// Mẫu đã nén chuyển sang ``callbackQueue``: chỉ đọc, một bên dùng.
    private struct SampleBox: @unchecked Sendable {
        let sample: CMSampleBuffer?
    }

    private func output(status: OSStatus, sample: CMSampleBuffer?, pts: UInt64) {
        if callbackQueue != nil, lock.withLock({ invalidated }) { return }
        guard status == noErr else {
            fail(status)
            return
        }
        // Khung bị bộ nén bỏ (thời gian thực, quá tải): không có mẫu, không phải lỗi.
        guard let sample, CMSampleBufferDataIsReady(sample) else { return }
        let keyFrame = Self.isKeyFrame(sample)
        guard let format = CMSampleBufferGetFormatDescription(sample) else { return }
        var headerLength: Int32 = 4
        if keyFrame {
            guard let config = Self.config(of: format, codec: codec, headerLength: &headerLength),
                let record = codec == .hevc
                    ? NodeInputRecord.configHEVC(config, pts: pts) : NodeInputRecord.config(config, pts: pts)
            else {
                // Không có cấu hình thì máy con không giải nén được gì: tính như một khung lỗi.
                if callbackQueue != nil { fail(kVTInvalidSessionErr) }
                return
            }
            onRecord(record)
        } else {
            _ = Self.parameterSets(of: format, codec: codec, headerLength: &headerLength)
        }
        guard let raw = Self.bytes(of: sample),
            let avcc = NodeH264.normalized(raw, headerLength: Int(headerLength))
        else {
            return
        }
        onRecord(NodeInputRecord(type: .frame, isKeyFrame: keyFrame, pts: pts, payload: avcc))
        if maxErrors > 1 { lock.withLock { errorsInRow = 0 } }
    }

    private func fail(_ status: OSStatus) {
        let first: Bool = lock.withLock {
            guard !failed, !invalidated else { return false }
            errorsInRow += 1
            guard errorsInRow >= maxErrors else { return false }
            failed = true
            return true
        }
        if first {
            onFailure(status)
        }
    }

    static func isKeyFrame(_ sample: CMSampleBuffer) -> Bool {
        guard
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[String: Any]],
            let first = attachments.first
        else {
            // Không có đính kèm nghĩa là khung đồng bộ (khung khoá).
            return true
        }
        return !((first[kCMSampleAttachmentKey_NotSync as String] as? Bool) ?? false)
    }

    static func parameterSets(
        of format: CMFormatDescription, codec: NodeInputCodec, headerLength: inout Int32
    ) -> [Data]? {
        codec == .hevc
            ? hevcParameterSets(of: format, headerLength: &headerLength)
            : parameterSets(of: format, headerLength: &headerLength)
    }

    /// VPS, SPS, PPS theo đúng thứ tự (bỏ các bộ khác bộ nén có thể kèm) và độ dài tiền tố NAL.
    private static func hevcParameterSets(of format: CMFormatDescription, headerLength: inout Int32) -> [Data]? {
        var count = 0
        var length: Int32 = 4
        guard
            CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
                format, parameterSetIndex: 0, parameterSetPointerOut: nil, parameterSetSizeOut: nil,
                parameterSetCountOut: &count, nalUnitHeaderLengthOut: &length) == noErr,
            count >= 3, count <= 16
        else {
            return nil
        }
        headerLength = length
        var sets: [UInt8: Data] = [:]
        for index in 0..<count {
            var pointer: UnsafePointer<UInt8>?
            var size = 0
            guard
                CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
                    format, parameterSetIndex: index, parameterSetPointerOut: &pointer, parameterSetSizeOut: &size,
                    parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil) == noErr,
                let pointer, size > 0
            else {
                return nil
            }
            // Loại NAL là 6 bit sau bit đầu: 32 VPS, 33 SPS, 34 PPS.
            let type = (pointer[0] >> 1) & 0x3F
            if sets[type] == nil { sets[type] = Data(bytes: pointer, count: size) }
        }
        guard let vps = sets[32], let sps = sets[33], let pps = sets[34] else { return nil }
        return [vps, sps, pps]
    }

    /// Bộ tham số H.264 (SPS, PPS) và độ dài tiền tố NAL của định dạng.
    static func parameterSets(of format: CMFormatDescription, headerLength: inout Int32) -> [Data]? {
        var count = 0
        var length: Int32 = 4
        guard
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                format, parameterSetIndex: 0, parameterSetPointerOut: nil, parameterSetSizeOut: nil,
                parameterSetCountOut: &count, nalUnitHeaderLengthOut: &length) == noErr,
            count > 0, count <= NodeInputConfig.maxParameterSets
        else {
            return nil
        }
        headerLength = length
        var sets: [Data] = []
        for index in 0..<count {
            var pointer: UnsafePointer<UInt8>?
            var size = 0
            guard
                CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    format, parameterSetIndex: index, parameterSetPointerOut: &pointer, parameterSetSizeOut: &size,
                    parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil) == noErr,
                let pointer, size > 0
            else {
                return nil
            }
            sets.append(Data(bytes: pointer, count: size))
        }
        return sets
    }

    static func config(
        of format: CMFormatDescription, codec: NodeInputCodec = .h264, headerLength: inout Int32
    ) -> NodeInputConfig? {
        guard let sets = parameterSets(of: format, codec: codec, headerLength: &headerLength) else { return nil }
        let dimensions = CMVideoFormatDescriptionGetDimensions(format)
        return NodeInputConfig(width: Int(dimensions.width), height: Int(dimensions.height), parameterSets: sets)
    }

    static func bytes(of sample: CMSampleBuffer) -> Data? {
        guard let block = CMSampleBufferGetDataBuffer(sample) else { return nil }
        let length = CMBlockBufferGetDataLength(block)
        guard length > 0, length <= NodeInputRecord.maxPayload else { return nil }
        var data = Data(count: length)
        let status = data.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let base = buffer.baseAddress else { return -1 }
            return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
        }
        return status == noErr ? data : nil
    }
}

/// Chép GPU một texture không có IOSurface sang `CVPixelBuffer` IOSurface của bể riêng (đường dự phòng; camera, Zoom,
/// chụp cửa sổ thường đã có IOSurface). Dùng chung cho bộ chuyển tiếp TM.9 ở máy chủ và bộ gửi camera TM.12 ở máy con.
/// Mỗi bên giữ một cái và chỉ gọi trên hàng đợi riêng của mình; chờ GPU xong ở đó, không ở luồng chính hay vòng dựng
/// hình.
final class NodeInputSurfaceCopier {
    private let device = MTLCreateSystemDefaultDevice()
    private lazy var commandQueue = device?.makeCommandQueue()
    private var cache: CVMetalTextureCache?
    private var pool: CVPixelBufferPool?
    private var poolSize: (width: Int, height: Int) = (0, 0)

    func copy(_ texture: any MTLTexture) -> CVPixelBuffer? {
        guard texture.pixelFormat == .bgra8Unorm, let device, let commandQueue else { return nil }
        let width = texture.width
        let height = texture.height
        if cache == nil {
            var created: CVMetalTextureCache?
            guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &created) == kCVReturnSuccess
            else {
                return nil
            }
            cache = created
        }
        if pool == nil || poolSize != (width, height) {
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ]
            var created: CVPixelBufferPool?
            guard
                CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &created)
                    == kCVReturnSuccess
            else {
                return nil
            }
            pool = created
            poolSize = (width, height)
        }
        guard let pool, let cache else { return nil }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
            let buffer
        else {
            return nil
        }
        var wrapped: CVMetalTexture?
        guard
            CVMetalTextureCacheCreateTextureFromImage(
                kCFAllocatorDefault, cache, buffer, nil, .bgra8Unorm, width, height, 0, &wrapped) == kCVReturnSuccess,
            let wrapped, let target = CVMetalTextureGetTexture(wrapped),
            let commands = commandQueue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder()
        else {
            return nil
        }
        blit.copy(from: texture, to: target)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return commands.status == .completed ? buffer : nil
    }
}

/// Bọc khung của một Nguồn vào thành `CVPixelBuffer` cho bộ nén: có IOSurface thì bọc không chép, không có thì chép GPU
/// bằng `copier`. Gọi trên hàng đợi riêng của bên nén.
func nodeInputPixelBuffer(of frame: InputFrame, copier: NodeInputSurfaceCopier) -> CVPixelBuffer? {
    if let surface = frame.texture.iosurface {
        var out: Unmanaged<CVPixelBuffer>?
        guard CVPixelBufferCreateWithIOSurface(kCFAllocatorDefault, surface, nil, &out) == kCVReturnSuccess,
            let buffer = out?.takeRetainedValue()
        else {
            return nil
        }
        return buffer
    }
    return copier.copy(frame.texture)
}
