import AVFoundation
import Foundation
import NodeSync

/// Giải mã AAC-LC của tiếng chương trình (TM.15 mục 6) thành stereo float 48 kHz. Mỗi bộ chỉ dùng trong một tác vụ nền
/// của ``NodeProgramAudioPlayer``, không ở luồng chính hay luồng kéo mẫu.
final class NodeProgramAudioDecoder {
    /// Vị trí mẫu kế tiếp bộ giải mã sẽ nhả ra; `nil` tới khi có gói đầu.
    private var nextOutput: Int64?
    /// `sampleIndex` của gói liền sau gói vừa đưa vào.
    private var expectedInput: Int64?
    private let frameSamples: Int64
    private let input: AVAudioFormat
    private let output: AVAudioFormat
    private let converter: AVAudioConverter

    /// `nil` khi cấu hình không phải AAC-LC 48 kHz stereo (bản này chỉ phát loại đó) hay hệ thống không dựng được.
    init?(config: NodeProgramAudioConfig) {
        // 5 bit đầu của AudioSpecificConfig là loại AAC; 2 là LC.
        guard config.sampleRate == 48_000, config.channels == 2,
            config.frameSamples == NodeProgramAudioFormat.framesPerPacket,
            let first = config.specificConfig.first, first >> 3 == 2,
            let input = NodeProgramAudioFormat.aac(sampleRate: Double(config.sampleRate), channels: config.channels),
            let output = AVAudioFormat(standardFormatWithSampleRate: Double(config.sampleRate), channels: 2),
            let converter = AVAudioConverter(from: input, to: output)
        else {
            return nil
        }
        self.input = input
        self.output = output
        self.converter = converter
        frameSamples = Int64(config.frameSamples)
    }

    /// Giải mã một gói rồi đưa mẫu cho `sink` kèm vị trí mẫu đầu. `false` khi gói hỏng.
    func decode(
        _ frame: NodeProgramAudioFrame,
        sink: (_ left: UnsafePointer<Float>, _ right: UnsafePointer<Float>, _ frames: Int, _ sampleIndex: Int64) -> Void
    ) -> Bool {
        if expectedInput != frame.sampleIndex {
            // Khung bị bỏ ở giữa: trạng thái chồng phổ cũ không còn nghĩa.
            if expectedInput != nil { converter.reset() }
            nextOutput = frame.sampleIndex
        }
        expectedInput = frame.sampleIndex + frameSamples
        let size = frame.packet.count
        guard size > 0,
            let result = AVAudioPCMBuffer(
                pcmFormat: output, frameCapacity: AVAudioFrameCount(NodeProgramAudioFormat.framesPerPacket * 2))
        else {
            return fail()
        }
        let packet = AVAudioCompressedBuffer(format: input, packetCapacity: 1, maximumPacketSize: size)
        guard let descriptions = packet.packetDescriptions else {
            return fail()
        }
        frame.packet.copyBytes(to: packet.data.assumingMemoryBound(to: UInt8.self), count: size)
        descriptions[0] = AudioStreamPacketDescription(
            mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(size))
        packet.packetCount = 1
        packet.byteLength = UInt32(size)
        var fed = false
        var error: NSError?
        let outcome = converter.convert(to: result, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return packet
        }
        guard outcome != .error, error == nil else {
            return fail()
        }
        let frames = Int(result.frameLength)
        if frames > 0, let channels = result.floatChannelData, let start = nextOutput {
            sink(channels[0], channels[1], frames, start)
            nextOutput = start + Int64(frames)
        }
        return true
    }

    /// Gói hỏng: gói sau bắt đầu lại từ vị trí của chính nó.
    private func fail() -> Bool {
        converter.reset()
        expectedInput = nil
        nextOutput = nil
        return false
    }
}
