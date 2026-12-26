import AVFoundation
import CoreAudio
import CoreModel
import Foundation
import NodeSync

/// Bộ thu tiếng chương trình (TM.15 mục 5): một `AVAudioEngine` riêng trên thiết bị và cặp kênh đã chọn, theo khuôn
/// `RecordingAudioCapture`; không đụng `ZoomAudioCapture`. Lấy mẫu bằng `AVAudioSinkNode` (khối cỡ của thiết bị, khoảng
/// 10 ms) thay cho `installTap`: tap giao khối tới 100 ms, quá nửa độ trễ phát 200 ms của máy con.
///
/// Luồng thời gian thực chỉ chép hai kênh vào ``NodeProgramAudioCaptureRing``. Mở, hỏi tình trạng và đóng đều gọi xuống
/// Core Audio (có thể chờ lâu khi bàn trộn USB bận) nên chỉ gọi ở hàng đợi thiết bị của ``NodeProgramAudioSender``.
final class NodeProgramAudioCapture: @unchecked Sendable {
    enum OpenResult: Sendable {
        case opened(NodeProgramAudioCapture)
        /// Thiết bị không cắm.
        case missing
        case failed(String)
    }

    /// Cỡ khối xin thiết bị (khung).
    static let blockFrames: UInt32 = 512

    let ring: NodeProgramAudioCaptureRing
    let sampleRate: Double
    /// "25–26 / 48", cho nhật ký.
    let channelTitle: String
    private let uid: String
    private let engine: AVAudioEngine
    private let sink: AVAudioSinkNode

    private init(
        ring: NodeProgramAudioCaptureRing, sampleRate: Double, channelTitle: String, uid: String,
        engine: AVAudioEngine, sink: AVAudioSinkNode
    ) {
        self.ring = ring
        self.sampleRate = sampleRate
        self.channelTitle = channelTitle
        self.uid = uid
        self.engine = engine
        self.sink = sink
    }

    static func open(uid: String, pair: ChannelPair) -> OpenResult {
        guard let device = AudioDevices.deviceID(forUniqueID: uid) else {
            return .missing
        }
        let engine = AVAudioEngine()
        let node = engine.inputNode
        guard let unit = node.audioUnit else {
            return .failed(String(localized: "không có bộ thu của hệ thống"))
        }
        var value = device
        let status = AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &value,
            UInt32(MemoryLayout<AudioDeviceID>.size))
        // Không chọn được thì thôi: thu micrô khác là gửi tiếng lạ sang phòng phụ.
        guard status == noErr else {
            return .failed(UIText.s("không chọn được thiết bị (%@)", "\(status)"))
        }
        // Xin khối ngắn; thiết bị không nhận thì dùng cỡ của nó.
        var frames = blockFrames
        AudioUnitSetProperty(
            unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &frames,
            UInt32(MemoryLayout<UInt32>.size))
        let format = InputNodeFormat.matchDevice(node)
        guard format.sampleRate > 0, format.channelCount > 0, format.commonFormat == .pcmFormatFloat32,
            let picked = pair.inputChannels(channelCount: Int(format.channelCount))
        else {
            return .failed(String(localized: "thiết bị không có kênh vào dùng được"))
        }
        let ring = NodeProgramAudioCaptureRing(capacity: Int(format.sampleRate) * 2)
        let sink = makeSink(ring: ring, left: picked.left, right: picked.right)
        engine.attach(sink)
        engine.connect(node, to: sink, format: format)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            engine.stop()
            return .failed(String(describing: error))
        }
        return .opened(
            NodeProgramAudioCapture(
                ring: ring, sampleRate: format.sampleRate,
                channelTitle: "\(picked.left + 1)–\(picked.right + 1) / \(format.channelCount)", uid: uid,
                engine: engine, sink: sink))
    }

    /// Bộ thu còn chạy và thiết bị còn cắm. `AVAudioEngine` tự dừng khi thiết bị đổi cấu hình (đổi tần số, ngủ dậy).
    func isAlive() -> Bool {
        engine.isRunning && AudioDevices.deviceID(forUniqueID: uid) != nil
    }

    func close() {
        engine.stop()
        engine.detach(sink)
    }

    /// Khối chạy trên luồng thời gian thực của Core Audio: không cấp phát, không khoá, không ghi nhật ký.
    nonisolated private static func makeSink(
        ring: NodeProgramAudioCaptureRing, left: Int, right: Int
    ) -> AVAudioSinkNode {
        AVAudioSinkNode { @Sendable timestamp, frameCount, list in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
            let frames = Int(frameCount)
            let ticks =
                timestamp.pointee.mFlags.contains(.hostTimeValid)
                ? timestamp.pointee.mHostTime : mach_absolute_time()
            guard !buffers.isEmpty else { return noErr }
            let interleaved = Int(buffers[0].mNumberChannels)
            if interleaved > 1 {
                guard left < interleaved, right < interleaved,
                    let data = buffers[0].mData?.assumingMemoryBound(to: Float.self)
                else { return noErr }
                ring.write(
                    left: data + left, right: data + right, stride: interleaved, frames: frames, hostTicks: ticks)
            } else {
                guard left < buffers.count, right < buffers.count,
                    let first = buffers[left].mData?.assumingMemoryBound(to: Float.self),
                    let second = buffers[right].mData?.assumingMemoryBound(to: Float.self)
                else { return noErr }
                ring.write(left: first, right: second, stride: 1, frames: frames, hostTicks: ticks)
            }
            return noErr
        }
    }
}
