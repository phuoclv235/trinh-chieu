import AVFoundation
import AudioToolbox

/// Khớp định dạng phía app của nút vào với thiết bị vừa gắn.
///
/// `AVAudioEngine.inputNode` giữ định dạng của thiết bị vào mặc định lúc tạo (micrô MacBook: 1 kênh 48 kHz). Đặt
/// `kAudioOutputUnitProperty_CurrentDevice` sang thiết bị khác không đổi định dạng đó, nên `outputFormat(forBus: 0)` vẫn
/// báo 1 kênh và chỉ kênh 1 của Wing (48 kênh) đi qua: chọn cặp 25–26 hay kênh 3 đều thành kênh 1. Gọi hàm này ngay
/// sau khi đặt thiết bị, trước `installTap`, để nút vào mở đủ số kênh và đúng tần số của thiết bị.
enum InputNodeFormat {
    /// Trả định dạng nút vào sau khi khớp; không khớp được thì trả định dạng cũ (vẫn chạy, chỉ thiếu kênh).
    @discardableResult static func matchDevice(_ node: AVAudioInputNode) -> AVAudioFormat {
        let device = node.inputFormat(forBus: 0)
        let current = node.outputFormat(forBus: 0)
        guard let unit = node.audioUnit, device.sampleRate > 0, device.channelCount > 0,
            device.channelCount != current.channelCount || device.sampleRate != current.sampleRate
        else { return current }
        // Dùng thẳng mô tả của thiết bị (Float32, tách kênh): `AVAudioFormat(commonFormat:channels:)` trả nil khi quá 2
        // kênh mà không có sơ đồ kênh, nên không dựng lại định dạng 48 kênh của Wing.
        var description = device.streamDescription.pointee
        let status = AudioUnitSetProperty(
            unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &description,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size))
        return status == noErr ? node.outputFormat(forBus: 0) : current
    }
}
