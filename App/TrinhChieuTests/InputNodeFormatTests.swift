import AVFoundation
import Foundation
import Testing

@testable import TrinhChieu

/// Nút vào mở đủ số kênh của thiết bị (lỗi buổi nhóm 11/12: Wing 48 kênh chỉ thu kênh 1).
@Suite("Định dạng nút vào")
struct InputNodeFormatTests {
    @Test("Wing 48 kênh mà nút vào đang 1 kênh: cần khớp; đã khớp thì thôi")
    func decidesFromChannelsAndRate() {
        #expect(InputNodeFormat.needsMatch(device: (48, 48_000), current: (1, 48_000)))
        #expect(InputNodeFormat.needsMatch(device: (2, 44_100), current: (2, 48_000)))
        #expect(!InputNodeFormat.needsMatch(device: (48, 48_000), current: (48, 48_000)))
    }

    @Test("Máy không có thiết bị vào hay số lạ: giữ nguyên, không đặt định dạng")
    func keepsCurrentOnInvalidDevice() {
        #expect(!InputNodeFormat.needsMatch(device: (0, 48_000), current: (1, 48_000)))
        #expect(!InputNodeFormat.needsMatch(device: (2, 0), current: (1, 48_000)))
        #expect(!InputNodeFormat.needsMatch(device: (2, -1), current: (1, 48_000)))
        #expect(!InputNodeFormat.needsMatch(device: (2, .nan), current: (1, 48_000)))
        #expect(!InputNodeFormat.needsMatch(device: (2, .infinity), current: (1, 48_000)))
    }

    /// Chạm thiết bị âm thanh thật: chỉ chạy khi đặt `TRINHCHIEU_AUDIO_HW=1` (coreaudiod treo thì mỗi lần hỏi chờ
    /// 30 giây, từng làm bước test App kéo dài tới 12 phút).
    @Test(
        "Thiết bị thật: khớp số kênh và tần số với thiết bị vào",
        .enabled(if: ProcessInfo.processInfo.environment["TRINHCHIEU_AUDIO_HW"] == "1"),
        .timeLimit(.minutes(1)))
    func matchesRealDevice() {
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
