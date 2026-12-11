import AVFoundation
import Testing

@testable import TrinhChieu

/// Nút vào mở đủ số kênh của thiết bị (lỗi buổi nhóm 11/12: Wing 48 kênh chỉ thu kênh 1).
@Suite("Định dạng nút vào")
struct InputNodeFormatTests {
    @Test("Khớp số kênh và tần số với thiết bị vào; máy không có thiết bị vào thì giữ nguyên")
    func matchesDevice() {
        let engine = AVAudioEngine()
        let node = engine.inputNode
        let device = node.inputFormat(forBus: 0)
        let format = InputNodeFormat.matchDevice(node)
        guard device.channelCount > 0, device.sampleRate > 0 else {
            #expect(format == node.outputFormat(forBus: 0))
            return
        }
        #expect(format.channelCount == device.channelCount)
        #expect(format.sampleRate == device.sampleRate)
        #expect(node.outputFormat(forBus: 0).channelCount == device.channelCount)
    }
}
