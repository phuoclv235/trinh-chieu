import CoreMedia
import CoreVideo
import Foundation
import NodeSync
import VideoToolbox

/// Một phiên nén H.264 phần cứng cho một Nguồn vào chuyển tiếp sang máy con (TM.9). Chỉ dùng bộ nén phần cứng: không
/// có hay tạo phiên lỗi thì `init` trả `nil` (bên gọi tắt chuyển tiếp nguồn đó, không rơi về nén phần mềm).
///
/// Gọi ``encode(_:pts:forceKeyFrame:)`` từ một hàng đợi riêng của bên gọi (không phải luồng chính, không phải vòng
/// dựng hình). Kết quả tới ``onRecord`` trên luồng của VideoToolbox: chỉ dựng bản ghi, không chạm trạng thái
/// `@MainActor`. Trước mỗi khung khoá có một bản ghi cấu hình (SPS, PPS, cỡ) để máy con vừa mở hay vừa bị bỏ khung giải
/// nén được ngay.
final class NodeInputEncoder: @unchecked Sendable {
    let width: Int
    let height: Int
    private let session: VTCompressionSession
    private let lock = NSLock()
    private var invalidated = false
    /// Bản ghi mới (cấu hình, khung). Gọi trên luồng của VideoToolbox.
    private let onRecord: @Sendable (NodeInputRecord) -> Void
    /// Bộ nén báo lỗi một khung (phần cứng bận, hỏng). Gọi trên luồng của VideoToolbox, một lần.
    private let onFailure: @Sendable (OSStatus) -> Void
    private var failed = false

    init?(
        width: Int, height: Int, bitRate: Int, frameRate: Int,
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
            codecType: kCMVideoCodecType_H264, encoderSpecification: specification as CFDictionary,
            imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
            compressionSessionOut: &created)
        guard status == noErr, let created else { return nil }
        let properties: [(CFString, CFTypeRef)] = [
            (kVTCompressionPropertyKey_RealTime, NSNumber(value: true)),
            (kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_High_AutoLevel),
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
        guard VTCompressionSessionPrepareToEncodeFrames(created) == noErr else {
            VTCompressionSessionInvalidate(created)
            return nil
        }
        self.width = width
        self.height = height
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
            self?.output(status: status, sample: sample, pts: pts)
        }
        if status != noErr {
            fail(status)
            return false
        }
        return true
    }

    func invalidate() {
        let first: Bool = lock.withLock {
            guard !invalidated else { return false }
            invalidated = true
            return true
        }
        guard first else { return }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(session)
    }

    // MARK: - Bên trong (luồng của VideoToolbox)

    private func output(status: OSStatus, sample: CMSampleBuffer?, pts: UInt64) {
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
            guard let config = Self.config(of: format, headerLength: &headerLength),
                let record = NodeInputRecord.config(config, pts: pts)
            else {
                return
            }
            onRecord(record)
        } else {
            _ = Self.parameterSets(of: format, headerLength: &headerLength)
        }
        guard let raw = Self.bytes(of: sample),
            let avcc = NodeH264.normalized(raw, headerLength: Int(headerLength))
        else {
            return
        }
        onRecord(NodeInputRecord(type: .frame, isKeyFrame: keyFrame, pts: pts, payload: avcc))
    }

    private func fail(_ status: OSStatus) {
        let first: Bool = lock.withLock {
            guard !failed, !invalidated else { return false }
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

    /// Bộ tham số (SPS, PPS) và độ dài tiền tố NAL của định dạng.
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

    static func config(of format: CMFormatDescription, headerLength: inout Int32) -> NodeInputConfig? {
        guard let sets = parameterSets(of: format, headerLength: &headerLength) else { return nil }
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
