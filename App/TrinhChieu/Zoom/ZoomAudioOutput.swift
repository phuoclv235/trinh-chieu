import AVFoundation
import CoreAudio
import Foundation
import os

/// Tiếng Zoom ra hội trường (TZ.13a, bản tối thiểu): nhận tiếng trộn của cả phòng từ Cầu nối (PCM 16 bit, 48 kHz,
/// mỗi tin khoảng 10 ms) và phát ra thiết bị ra âm thanh của Hệ thống (Cài đặt, cùng thiết bị với lớp Âm thanh).
///
/// - Cổng (`setOpen`): chỉ mở khi hình Zoom đang trên LED và không tập dượt; mở, đóng đều mờ dần 0,4 giây.
/// - Độ bền (`plans/do-ben/README.md` mục 5): tiếng tới trên hàng đợi XPC, chỉ chép vào bộ đệm vòng dưới khoá; vòng
///   phát của Core Audio chỉ đọc bộ đệm. Thiếu tiếng thì phát im lặng, đệm quá 0,3 giây thì bỏ phần cũ (độ trễ không
///   dồn). Mở bộ máy tiếng hỏng thì ghi log, thử lại ở tin sau, không ảnh hưởng hình.
final class ZoomAudioOutput: @unchecked Sendable {
    static let sampleRate: Double = 48_000
    /// Đệm trước khi bắt đầu phát (chống giật khi tin tới không đều).
    static let prebuffer = 2_880  // 60 ms
    /// Đệm tối đa: quá thì bỏ phần cũ.
    static let maxBuffered = 14_400  // 300 ms
    static let fadeSeconds: Float = 0.4

    private struct Ring {
        var samples = [Float](repeating: 0, count: 48_000)
        var read = 0
        var count = 0
        var primed = false
        /// Âm lượng hiện tại và đích (0 hoặc 1), đổi dần trong vòng phát.
        var gain: Float = 0
        var target: Float = 0
    }

    private let ring = OSAllocatedUnfairLock(initialState: Ring())
    private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "ZoomAudio")
    // Chỉ dùng trên luồng chính.
    @MainActor private var engine: AVAudioEngine?
    @MainActor private var deviceUID: String?
    @MainActor private var isOpen = false
    @MainActor private var startTask: Task<Void, Never>?

    init() {}

    // MARK: Điều khiển (luồng chính)

    /// Mở hoặc đóng cổng ra loa hội trường.
    @MainActor func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        ring.withLock { $0.target = open ? 1 : 0 }
        if open { startEngineIfNeeded() }
    }

    /// Đổi thiết bị ra (Cài đặt): dựng lại bộ máy tiếng trên thiết bị mới.
    @MainActor func setDevice(_ uniqueID: String?) {
        guard uniqueID != deviceUID else { return }
        deviceUID = uniqueID
        stopEngine()
        if isOpen { startEngineIfNeeded() }
    }

    /// Rời phòng: dừng phát, bỏ đệm.
    @MainActor func reset() {
        stopEngine()
        ring.withLock { ring in
            ring.count = 0
            ring.primed = false
            ring.gain = 0
        }
    }

    @MainActor private func startEngineIfNeeded() {
        guard engine == nil else { return }
        let engine = AVAudioEngine()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1) else { return }
        let source = Self.makeSource(format: format, ring: ring)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        if let uid = deviceUID, let device = Self.deviceID(forUID: uid), let unit = engine.outputNode.audioUnit {
            var id = device
            let status = AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id,
                UInt32(MemoryLayout<AudioDeviceID>.size))
            if status != noErr {
                logger.error("Không chọn được thiết bị ra cho tiếng Zoom: \(status, privacy: .public)")
            }
        }
        engine.prepare()
        do {
            try engine.start()
            self.engine = engine
            logger.info("Tiếng Zoom: bắt đầu phát")
        } catch {
            logger.error("Không mở được bộ máy tiếng Zoom: \(String(describing: error), privacy: .public)")
        }
    }

    @MainActor private func stopEngine() {
        engine?.stop()
        engine = nil
    }

    // MARK: Nhận (hàng đợi XPC)

    /// Một tin tiếng từ Cầu nối. Tin sai định dạng thì bỏ.
    func receive(_ pcm: Data, sampleRate: Int, channels: Int) {
        guard sampleRate == Int(Self.sampleRate), (1...2).contains(channels), pcm.count >= 2 * channels else { return }
        let frames = pcm.count / (2 * channels)
        pcm.withUnsafeBytes { raw in
            let input = raw.bindMemory(to: Int16.self)
            ring.withLockUnchecked { ring in
                let capacity = ring.samples.count
                for frame in 0..<frames {
                    var value: Float = 0
                    for channel in 0..<channels {
                        value += Float(input[frame * channels + channel])
                    }
                    let sample = value / (32_768 * Float(channels))
                    if ring.count == capacity {
                        ring.read = (ring.read + 1) % capacity
                        ring.count -= 1
                    }
                    ring.samples[(ring.read + ring.count) % capacity] = sample
                    ring.count += 1
                }
                if ring.count > Self.maxBuffered {
                    let drop = ring.count - Self.prebuffer
                    ring.read = (ring.read + drop) % capacity
                    ring.count -= drop
                }
            }
        }
    }

    // MARK: Phát (luồng Core Audio)

    /// Khối phát chạy trên luồng thời gian thực của Core Audio: dựng ngoài MainActor (khối gắn MainActor sẽ bị kiểm
    /// luồng và dừng ứng dụng).
    nonisolated private static func makeSource(
        format: AVAudioFormat, ring: OSAllocatedUnfairLock<Ring>
    ) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { @Sendable _, _, frameCount, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            guard let data = list.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            render(into: data, frames: Int(frameCount), ring: ring)
            for extra in list.dropFirst() {
                if let other = extra.mData { memcpy(other, data, Int(frameCount) * MemoryLayout<Float>.size) }
            }
            return noErr
        }
    }

    private static func render(
        into out: UnsafeMutablePointer<Float>, frames: Int, ring lock: OSAllocatedUnfairLock<Ring>
    ) {
        lock.withLockUnchecked { ring in
            if !ring.primed {
                ring.primed = ring.count >= prebuffer
            }
            let step = 1 / (fadeSeconds * Float(sampleRate))
            let capacity = ring.samples.count
            for index in 0..<frames {
                if ring.gain < ring.target {
                    ring.gain = min(ring.target, ring.gain + step)
                } else if ring.gain > ring.target {
                    ring.gain = max(ring.target, ring.gain - step)
                }
                guard ring.primed, ring.count > 0 else {
                    out[index] = 0
                    continue
                }
                out[index] = ring.samples[ring.read] * ring.gain
                ring.read = (ring.read + 1) % capacity
                ring.count -= 1
            }
            // Hết đệm: chờ đệm lại trước khi phát tiếp (giật một lần thay vì giật liên tục).
            if ring.count == 0 { ring.primed = false }
        }
    }

    private static func deviceID(forUID uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var cfUID = uid as CFString
        let status = withUnsafePointer(to: &cfUID) { pointer in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), pointer,
                &size, &device)
        }
        return status == noErr && device != 0 ? device : nil
    }
}
