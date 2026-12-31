import AVFoundation
import MediaToolbox
import NodeSync

/// Đo mức tiếng của lớp Âm thanh cho khối sóng ở ô Lớp (Phuoc 2026-12-30 "Khối sống của âm thanh ... sẽ có animation
/// theo cái tiếng"). Gắn một `MTAudioProcessingTap` vào `audioMix` của `AVPlayerItem`: tiếng đi qua nguyên vẹn, bộ đo
/// chỉ đọc đỉnh mẫu của từng khối rồi ghi vào ``NodeAudioLevelMeter`` (một số nguyên tử, không khoá, không cấp phát),
/// nên không chặn luồng tiếng, không làm trễ hay ngắt nhạc. Giao diện đọc 12 lần mỗi giây.
///
/// Độ bền: nạp rãnh ở nền (tệp NAS treo chỉ làm khối sóng đứng); tệp không có rãnh tiếng, định dạng không phải số
/// thực 32 bit hay tạo tap lỗi thì không đo, nhạc vẫn phát như cũ.
enum AudioLevelTap {
    /// `audioMix` đo mức cho tệp `url`. `nonisolated`: rãnh `AVAssetTrack` không Sendable nên nạp và dùng cùng một nơi,
    /// rồi trao `audioMix` cho bên gọi bằng `sending` (CI-72). Chỉ lấy mã rãnh, nên `audioMix` gắn được vào
    /// `AVPlayerItem(url:)` đã tạo trên main.
    nonisolated static func meteringMix(url: URL, meter: NodeAudioLevelMeter) async -> sending AVMutableAudioMix? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let info = Unmanaged.passRetained(TapStorage(meter: meter)).toOpaque()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: info,
            init: tapInit, finalize: tapFinalize, prepare: tapPrepare, unprepare: nil, process: tapProcess)
        // CI-82: SDK macOS 15 (Xcode 16.4, Swift 6.1, máy GitHub) trả tap qua `Unmanaged` (+1); SDK mới (Swift 6.2 trở
        // lên, Mac Studio) trả thẳng `MTAudioProcessingTap?`.
        #if compiler(>=6.2)
            var tap: MTAudioProcessingTap?
            let status = MTAudioProcessingTapCreate(
                kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        #else
            var unmanagedTap: Unmanaged<MTAudioProcessingTap>?
            let status = MTAudioProcessingTapCreate(
                kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &unmanagedTap)
            let tap = unmanagedTap?.takeRetainedValue()
        #endif
        guard status == noErr, let tap else {
            // Tap không thành: tự trả phần giữ đã trao cho `clientInfo`.
            Unmanaged<TapStorage>.fromOpaque(info).release()
            return nil
        }
        let parameters = AVMutableAudioMixInputParameters()
        parameters.trackID = track.trackID
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }

    /// Mức hiển thị của vạch `index` lúc `time` từ đỉnh mẫu `peak` (0...1): căn bậc hai để tiếng nhỏ vẫn thấy, mỗi vạch
    /// dao động riêng quanh mức chung cho ra dáng sóng; im lặng thì nằm sát đáy.
    static func barLevel(_ index: Int, peak: Float, time: Double) -> Double {
        let clean = peak.isFinite ? min(max(peak, 0), 1) : 0
        let loud = Double(clean).squareRoot()
        let own = 0.5 + 0.5 * sin(time * (5.1 + Double(index) * 0.73) + Double(index) * 1.9)
        return min(1, max(0.12, loud * (0.45 + 0.55 * own)))
    }
}

/// Thứ tap giữ suốt đời: bộ đo và định dạng (chỉ đo số thực 32 bit). Chỉ luồng tiếng ghi `measurable` (lúc chuẩn bị)
/// rồi đọc (lúc xử lý), không có chỗ đọc ghi song song.
private final class TapStorage: @unchecked Sendable {
    let meter: NodeAudioLevelMeter
    var measurable = false

    init(meter: NodeAudioLevelMeter) {
        self.meter = meter
    }
}

private func tapInit(
    _ tap: MTAudioProcessingTap, _ clientInfo: UnsafeMutableRawPointer?,
    _ tapStorageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>
) {
    tapStorageOut.pointee = clientInfo
}

private func tapFinalize(_ tap: MTAudioProcessingTap) {
    Unmanaged<TapStorage>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}

private func tapPrepare(
    _ tap: MTAudioProcessingTap, _ maxFrames: CMItemCount, _ format: UnsafePointer<AudioStreamBasicDescription>
) {
    let storage = Unmanaged<TapStorage>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    let description = format.pointee
    storage.measurable =
        description.mFormatID == kAudioFormatLinearPCM && description.mFormatFlags & kAudioFormatFlagIsFloat != 0
        && description.mBitsPerChannel == 32
}

/// Lấy tiếng nguồn vào đúng bộ đệm của khối (tiếng đi tiếp nguyên vẹn), đo đỉnh rồi ghi một số nguyên tử.
private func tapProcess(
    _ tap: MTAudioProcessingTap, _ frames: CMItemCount, _ flags: MTAudioProcessingTapFlags,
    _ bufferList: UnsafeMutablePointer<AudioBufferList>, _ framesOut: UnsafeMutablePointer<CMItemCount>,
    _ flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>
) {
    guard MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, nil, framesOut) == noErr else {
        return
    }
    let storage = Unmanaged<TapStorage>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    guard storage.measurable else { return }
    var peak: Float = 0
    for buffer in UnsafeMutableAudioBufferListPointer(bufferList) {
        guard let data = buffer.mData else { continue }
        let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        let samples = data.assumingMemoryBound(to: Float.self)
        var index = 0
        while index < count {
            peak = max(peak, abs(samples[index]))
            index += 1
        }
    }
    storage.meter.note(left: peak, right: peak)
}
