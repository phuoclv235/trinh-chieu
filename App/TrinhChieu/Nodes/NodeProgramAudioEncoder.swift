import AVFoundation
import Foundation
import NodeSync

/// Định dạng AAC-LC của luồng tiếng chương trình (TM.15), dùng chung cho bộ nén ở máy chủ và bộ giải mã ở máy con.
enum NodeProgramAudioFormat {
    static let framesPerPacket = 1024

    static func aac(sampleRate: Double, channels: Int) -> AVAudioFormat? {
        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(framesPerPacket), mBytesPerFrame: 0, mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 0, mReserved: 0)
        return AVAudioFormat(streamDescription: &description)
    }
}

/// Bộ nén tiếng chương trình (TM.15 mục 5): stereo float ở tần số của thiết bị, đổi về 48 kHz nếu cần, nén AAC-LC 256 kb/s
/// thành gói 1024 mẫu. Mỗi bộ chỉ dùng ở **một** hàng đợi (``NodeProgramAudioSender``), không ở luồng thu thời gian thực.
/// Lỗi trả `nil`, bên gọi mở bộ mới.
final class NodeProgramAudioEncoder {
    static let sampleRate: Double = 48_000
    static let bitRate = 256_000
    /// Số khung tối đa đưa vào bộ nén mỗi lần.
    private static let chunk = 4096

    /// Bản ghi đứng đầu luồng, kèm trễ thật của bộ nén.
    let config: NodeProgramAudioConfig
    private let input: AVAudioFormat
    private let pcm: AVAudioFormat
    private let resampler: AVAudioConverter?
    private let encoder: AVAudioConverter
    private let compressed: AVAudioCompressedBuffer

    init?(sourceRate: Double) {
        guard sourceRate.isFinite, sourceRate >= 8000, sourceRate <= 384_000,
            let input = AVAudioFormat(standardFormatWithSampleRate: sourceRate, channels: 2),
            let pcm = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2),
            let aac = NodeProgramAudioFormat.aac(sampleRate: Self.sampleRate, channels: 2),
            let encoder = AVAudioConverter(from: pcm, to: aac)
        else {
            return nil
        }
        var resampler: AVAudioConverter?
        if sourceRate != Self.sampleRate {
            guard let converter = AVAudioConverter(from: input, to: pcm) else {
                return nil
            }
            resampler = converter
        }
        let rates = encoder.applicableEncodeBitRates ?? []
        if rates.isEmpty || rates.contains(where: { $0.intValue == Self.bitRate }) {
            encoder.bitRate = Self.bitRate
        }
        let packetSize = encoder.maximumOutputPacketSize
        guard packetSize > 0 else {
            return nil
        }
        self.input = input
        self.pcm = pcm
        self.resampler = resampler
        self.encoder = encoder
        compressed = AVAudioCompressedBuffer(format: aac, packetCapacity: 8, maximumPacketSize: packetSize)
        // Trễ thật của bộ nén (thường 2112 mẫu); số vô lý thì dùng số quen dùng.
        let leading = Int(encoder.primeInfo.leadingFrames)
        config = NodeProgramAudioConfig(
            codecDelaySamples: (1...8192).contains(leading)
                ? leading : NodeProgramAudioConfig.defaultCodecDelaySamples)
    }

    /// Nén một khối; trả các gói đã đủ (có thể rỗng). `nil` khi bộ nén lỗi.
    func encode(left: [Float], right: [Float]) -> [Data]? {
        let frames = min(left.count, right.count)
        var packets: [Data] = []
        var offset = 0
        while offset < frames {
            let count = min(frames - offset, Self.chunk)
            guard let block = makeBlock(left: left, right: right, offset: offset, count: count),
                let ready = resample(block), encode(ready, into: &packets)
            else {
                return nil
            }
            offset += count
        }
        return packets
    }

    private func makeBlock(left: [Float], right: [Float], offset: Int, count: Int) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(count)),
            let channels = buffer.floatChannelData
        else {
            return nil
        }
        for frame in 0..<count {
            channels[0][frame] = left[offset + frame]
            channels[1][frame] = right[offset + frame]
        }
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }

    private func resample(_ block: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let resampler else {
            return block
        }
        let capacity = AVAudioFrameCount(Double(block.frameLength) * Self.sampleRate / input.sampleRate) + 64
        guard let result = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: capacity) else {
            return nil
        }
        var fed = false
        var error: NSError?
        let outcome = resampler.convert(to: result, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return block
        }
        return outcome == .error || error != nil ? nil : result
    }

    private func encode(_ block: AVAudioPCMBuffer, into packets: inout [Data]) -> Bool {
        guard block.frameLength > 0 else {
            return true
        }
        var fed = false
        while true {
            compressed.packetCount = 0
            compressed.byteLength = 0
            var error: NSError?
            let outcome = encoder.convert(to: compressed, error: &error) { _, status in
                if fed {
                    status.pointee = .noDataNow
                    return nil
                }
                fed = true
                status.pointee = .haveData
                return block
            }
            guard outcome != .error, error == nil else {
                return false
            }
            let count = Int(compressed.packetCount)
            if count > 0 {
                guard let descriptions = compressed.packetDescriptions else {
                    return false
                }
                for index in 0..<count {
                    let start = Int(descriptions[index].mStartOffset)
                    let size = Int(descriptions[index].mDataByteSize)
                    guard size > 0, start >= 0, start + size <= Int(compressed.byteLength) else {
                        return false
                    }
                    packets.append(Data(bytes: compressed.data + start, count: size))
                }
            }
            // Đầy bộ nhớ tạm thì lấy tiếp, hết mẫu vào thì thôi.
            guard outcome == .haveData, count > 0 else {
                return true
            }
        }
    }
}
