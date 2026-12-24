@preconcurrency import AVFoundation
import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import os

/// Lỗi của bộ ghi. Không bao giờ ném ra ngoài vòng dựng hình: bên gọi chỉ thấy khi mở, đóng hoặc qua `onFailure`.
public enum MovieRecorderError: Error, Sendable, Equatable {
    case cannotCreate(String)
    case timedOut
    case failed(String)
}

/// Ghi một tệp `.mov` phân mảnh (TG.1 PR 2): một đầu vào hình từ đầu ra bề mặt `recording`, một đầu vào tiếng AAC
/// stereo từ ``appendAudio(_:frames:hostTime:)``.
///
/// - **Không bao giờ chặn:** ``appendVideo(_:time:)`` chạy trên hàng đợi của `SurfaceLoop`, chỉ đẩy đệm vào hàng đợi
///   riêng của bộ ghi với trần ``maxPendingFrames``; đầy hoặc bộ mã hoá chưa sẵn sàng thì bỏ khung và đếm.
/// - Mốc giờ hình và tiếng cùng theo đồng hồ máy; tiếng cộng bù trễ rồi đi qua ``RecordingAudioTimeline`` để chèn tiếng
///   im khi thiết bị rút hay trôi nhịp, hình tiếng không bao giờ lệch dần.
/// - Phân mảnh: đoạn đầu 1 giây, sau đó mỗi 2 giây; sập giữa chừng thì tệp vẫn phát tới đoạn cuối đã ghi.
public final class MovieRecorder: @unchecked Sendable {
    public struct Config: Sendable {
        public var url: URL
        public var pixelSize: PixelSize
        public var frameRate: Int
        public var codec: RecordingSettings.Codec
        public var videoBitsPerSecond: Int
        /// Có ghi tiếng (tạo rãnh tiếng; không có gói nào thì rãnh là tiếng im).
        public var audio: Bool
        /// Tiếng dịch đi so với hình (giây, dương là muộn hơn).
        public var audioOffset: Double

        public init(
            url: URL, pixelSize: PixelSize = RecordingSettings.pixelSize, frameRate: Int,
            codec: RecordingSettings.Codec,
            videoBitsPerSecond: Int, audio: Bool, audioOffset: Double
        ) {
            self.url = url
            self.pixelSize = pixelSize
            self.frameRate = frameRate
            self.codec = codec
            self.videoBitsPerSecond = videoBitsPerSecond
            self.audio = audio
            self.audioOffset = audioOffset
        }

        public init(url: URL, settings: RecordingSettings, audio: Bool) {
            self.init(
                url: url, frameRate: settings.frameRate, codec: settings.codec,
                videoBitsPerSecond: settings.videoBitsPerSecond, audio: audio,
                audioOffset: Double(settings.audioOffsetMilliseconds) / 1_000)
        }
    }

    /// Số khung chờ mã hoá tối đa; quá thì bỏ khung mới.
    public static let maxPendingFrames = 4
    /// Mẫu im tối đa trong một gói chèn.
    static let silenceChunk: Int64 = 4_800

    public let config: Config
    /// Gọi một lần (trên hàng đợi của bộ ghi) khi bộ ghi hỏng giữa chừng (ổ rút, ổ đầy, lỗi mã hoá).
    public var onFailure: (@Sendable (String) -> Void)?

    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let audioFormat: CMAudioFormatDescription?
    private let queue = DispatchQueue(label: "app.trinhchieu.recorder", qos: .userInitiated)
    private let logger = Logger(.rec, "MovieRecorder")

    /// Trạng thái chia sẻ giữa luồng gọi và hàng đợi của bộ ghi.
    private struct Shared {
        var pending = 0
        var stats = RecordingStats()
        var accepting = false
        var failed = false
    }

    private let shared = OSAllocatedUnfairLock(initialState: Shared())
    // Chỉ đọc ghi trên `queue`.
    private var sessionStart: CMTime?
    private var timeline = RecordingAudioTimeline()
    private var lastVideoTime: CMTime?

    public init(config: Config) throws {
        self.config = config
        do {
            writer = try AVAssetWriter(outputURL: config.url, fileType: .mov)
        } catch {
            throw MovieRecorderError.cannotCreate(String(describing: error))
        }
        writer.movieFragmentInterval = CMTime(value: 2, timescale: 1)
        writer.initialMovieFragmentInterval = CMTime(value: 1, timescale: 1)
        writer.shouldOptimizeForNetworkUse = false
        let width = config.pixelSize.width
        let height = config.pixelSize.height
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: config.videoBitsPerSecond,
            AVVideoMaxKeyFrameIntervalKey: config.frameRate * 2,
            AVVideoExpectedSourceFrameRateKey: config.frameRate,
            AVVideoAllowFrameReorderingKey: false,
        ]
        if config.codec == .h264 {
            compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        }
        let video = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: config.codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: compression,
            ])
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: video,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ])
        guard writer.canAdd(video) else { throw MovieRecorderError.cannotCreate(UIText.t("Không thêm được rãnh hình")) }
        writer.add(video)
        videoInput = video
        if config.audio {
            let audio = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: RecordingAudioTimeline.sampleRate,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: RecordingSettings.audioBitsPerSecond,
                ])
            audio.expectsMediaDataInRealTime = true
            guard writer.canAdd(audio) else {
                throw MovieRecorderError.cannotCreate(UIText.t("Không thêm được rãnh tiếng"))
            }
            writer.add(audio)
            audioInput = audio
            audioFormat = Self.makeAudioFormat()
        } else {
            audioInput = nil
            audioFormat = nil
        }
    }

    /// Số khung đã ghi, đã bỏ.
    public var stats: RecordingStats { shared.withLock { $0.stats } }

    /// Mở tệp. Quá ``RecordingMachine/startTimeoutSeconds`` thì báo quá hạn.
    public func start() async throws {
        let ok = try await Self.run(seconds: RecordingMachine.startTimeoutSeconds, queue: queue) { [self] in
            writer.startWriting()
        }
        guard ok else {
            throw MovieRecorderError.failed(
                writer.error.map { String(describing: $0) } ?? UIText.t("Không mở được tệp"))
        }
        shared.withLock { $0.accepting = true }
        logger.info("Bắt đầu ghi \(self.config.url.lastPathComponent, privacy: .public)")
    }

    /// Một khung hình (gọi từ vòng vẽ bề mặt). Không chặn.
    public func appendVideo(_ buffer: CVPixelBuffer, time: CMTime) {
        let admitted = shared.withLock { state -> Bool in
            guard state.accepting, !state.failed else { return false }
            guard state.pending < Self.maxPendingFrames else {
                state.stats.framesDropped += 1
                return false
            }
            state.pending += 1
            return true
        }
        guard admitted else { return }
        queue.async { [self] in
            defer { shared.withLock { $0.pending -= 1 } }
            writeVideo(buffer, time: time)
        }
    }

    /// Một gói tiếng 48 kHz stereo xen kẽ (`samples.count == frames * 2`), mẫu đầu ở `hostTime` (giây, đồng hồ máy).
    public func appendAudio(_ samples: [Float], frames: Int, hostTime: Double) {
        guard audioInput != nil, frames > 0, samples.count >= frames * 2 else { return }
        guard shared.withLock({ $0.accepting && !$0.failed }) else { return }
        queue.async { [self] in
            var cursor = timeline.written
            let steps = timeline.audio(at: hostTime + config.audioOffset, frames: frames)
            for step in steps {
                switch step {
                case .silence(let count):
                    writeSilence(count, from: cursor)
                    cursor += count
                case .samples(let skip, let count):
                    samples.withUnsafeBufferPointer { pointer in
                        writeAudio(pointer.baseAddress.map { $0 + skip * 2 }, frames: count, first: cursor)
                    }
                    cursor += Int64(count)
                }
            }
        }
    }

    /// Đóng tệp. `false` khi quá hạn hay bộ ghi đã hỏng (tệp phân mảnh vẫn xem được tới đoạn cuối).
    public func finish(timeout: Double = RecordingMachine.stopTimeoutSeconds) async -> Bool {
        shared.withLock { $0.accepting = false }
        let writer = writer
        let videoInput = videoInput
        let audioInput = audioInput
        let logger = logger
        let name = config.url.lastPathComponent
        return await withCheckedContinuation { continuation in
            let once = OSAllocatedUnfairLock(initialState: false)
            let resume: @Sendable (Bool) -> Void = { value in
                let first = once.withLock { done -> Bool in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(returning: value) }
            }
            queue.async { [self] in
                guard writer.status == .writing, sessionStart != nil else {
                    if writer.status == .writing { writer.cancelWriting() }
                    resume(false)
                    return
                }
                videoInput.markAsFinished()
                audioInput?.markAsFinished()
                if let last = lastVideoTime { writer.endSession(atSourceTime: last) }
                writer.finishWriting {
                    let ok = writer.status == .completed
                    if ok {
                        logger.info("Đã đóng tệp ghi \(name, privacy: .public)")
                    } else {
                        let reason = writer.error.map { String(describing: $0) } ?? UIText.t("không rõ")
                        logger.error("Đóng tệp ghi lỗi: \(reason, privacy: .public)")
                    }
                    resume(ok)
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                resume(false)
            }
        }
    }

    // MARK: - Trên `queue`

    private func writeVideo(_ buffer: CVPixelBuffer, time: CMTime) {
        guard checkHealthy() else { return }
        if sessionStart == nil {
            writer.startSession(atSourceTime: time)
            sessionStart = time
            timeline.begin(at: time.seconds)
        }
        if let last = lastVideoTime, CMTimeCompare(time, last) <= 0 {
            return
        }
        guard videoInput.isReadyForMoreMediaData else {
            shared.withLock { $0.stats.framesDropped += 1 }
            return
        }
        if adaptor.append(buffer, withPresentationTime: time) {
            lastVideoTime = time
            shared.withLock { $0.stats.framesWritten += 1 }
        } else {
            _ = checkHealthy()
        }
        if audioInput != nil {
            let cursor = timeline.written
            let fill = timeline.video(at: time.seconds)
            if fill > 0 { writeSilence(fill, from: cursor) }
        }
    }

    /// Ghi `total` mẫu im bắt đầu ở mẫu số `first` của dòng thời gian.
    private func writeSilence(_ total: Int64, from first: Int64) {
        let chunk = [Float](repeating: 0, count: Int(Self.silenceChunk) * 2)
        var offset: Int64 = 0
        while offset < total {
            let count = Int(min(total - offset, Self.silenceChunk))
            chunk.withUnsafeBufferPointer { writeAudio($0.baseAddress, frames: count, first: first + offset) }
            offset += Int64(count)
        }
    }

    /// Ghi `frames` mẫu stereo xen kẽ, mẫu đầu là mẫu số `first` của dòng thời gian.
    private func writeAudio(_ samples: UnsafePointer<Float>?, frames: Int, first: Int64) {
        guard let samples, frames > 0, let audioInput, let audioFormat, let start = sessionStart else { return }
        guard checkHealthy(), audioInput.isReadyForMoreMediaData else { return }
        let pts = CMTimeAdd(start, CMTime(value: first, timescale: CMTimeScale(RecordingAudioTimeline.sampleRate)))
        guard let sample = Self.sampleBuffer(samples, frames: frames, format: audioFormat, pts: pts) else { return }
        if !audioInput.append(sample) {
            _ = checkHealthy()
        }
    }

    /// Bộ ghi còn chạy; hỏng thì báo `onFailure` đúng một lần.
    private func checkHealthy() -> Bool {
        guard writer.status == .failed || writer.status == .cancelled else { return true }
        let first = shared.withLock { state -> Bool in
            defer { state.failed = true }
            return !state.failed
        }
        if first {
            let reason = writer.error.map { String(describing: $0) } ?? UIText.t("bộ ghi dừng")
            logger.error("Bộ ghi hỏng: \(reason, privacy: .public)")
            onFailure?(reason)
        }
        return false
    }

    // MARK: - Tiện ích

    private static func makeAudioFormat() -> CMAudioFormatDescription? {
        var description = AudioStreamBasicDescription(
            mSampleRate: Double(RecordingAudioTimeline.sampleRate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1,
            mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0,
            magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        return status == noErr ? format : nil
    }

    private static func sampleBuffer(
        _ samples: UnsafePointer<Float>, frames: Int, format: CMAudioFormatDescription, pts: CMTime
    ) -> CMSampleBuffer? {
        let bytes = frames * 8
        var block: CMBlockBuffer?
        guard
            CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag,
                blockBufferOut: &block) == kCMBlockBufferNoErr,
            let block,
            CMBlockBufferReplaceDataBytes(
                with: UnsafeRawPointer(samples), blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes)
                == kCMBlockBufferNoErr
        else { return nil }
        var sample: CMSampleBuffer?
        let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: frames,
            presentationTimeStamp: pts, packetDescriptions: nil, sampleBufferOut: &sample)
        return status == noErr ? sample : nil
    }

    /// Chạy `operation` trên `queue`, quá `seconds` thì ném ``MovieRecorderError/timedOut`` (không chờ lời gọi treo).
    static func run<Value: Sendable>(
        seconds: Double, queue: DispatchQueue, _ operation: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            let once = OSAllocatedUnfairLock(initialState: false)
            let claim: @Sendable () -> Bool = {
                once.withLock { done -> Bool in
                    defer { done = true }
                    return !done
                }
            }
            queue.async {
                let result = Result { try operation() }
                if claim() { continuation.resume(with: result) }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) {
                if claim() { continuation.resume(throwing: MovieRecorderError.timedOut) }
            }
        }
    }
}
