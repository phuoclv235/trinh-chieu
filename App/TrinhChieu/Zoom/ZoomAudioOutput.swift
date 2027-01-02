import AVFoundation
import CoreAudio
import CoreModel
import Foundation
import QuartzCore
import os

/// Tiếng Zoom ra hội trường (TZ.13a, bản tối thiểu): nhận tiếng trộn của cả phòng từ Cầu nối (PCM 16 bit, 48 kHz,
/// mỗi tin khoảng 10 ms) và phát ra thiết bị, cặp kênh chọn ở Cài đặt › Âm thanh › Tiếng Zoom về (mặc định: thiết bị
/// của media, kênh 1–2). Chọn được kênh riêng trên bàn trộn (ví dụ Wing USB 5–6) nên không cần dây 3.5 vào Aux.
///
/// - Cổng (`setOpen`): chỉ mở khi hình Zoom đang trên LED và không tập dượt; mở, đóng đều mờ dần 0,4 giây.
/// - Độ bền (`plans/do-ben/README.md` mục 5): tiếng tới trên hàng đợi XPC, chỉ chép vào bộ đệm vòng dưới khoá; vòng
///   phát của Core Audio chỉ đọc bộ đệm. Thiếu tiếng thì phát im lặng, đệm quá 0,3 giây thì bỏ phần cũ (độ trễ không
///   dồn). Mở bộ máy tiếng hỏng thì ghi log, thử lại ở tin sau, không ảnh hưởng hình.
/// Khi nào tiếng Zoom ra hội trường (Phuoc 2026-12-10: "không lên hình mà vẫn lên tiếng zoom", bật tắt được).
enum ZoomAudioMode: String, CaseIterable, Sendable {
    /// Chỉ khi hình Zoom đang trên LED (mặc định).
    case withVideo
    /// Luôn có tiếng khi đang trong phòng, kể cả khi LED không có hình Zoom.
    case on
    case off

    static let key = "zoom.audio.mode"

    var title: String {
        switch self {
        case .withVideo: String(localized: "Theo hình")
        case .on: String(localized: "Bật")
        case .off: String(localized: "Tắt")
        }
    }
}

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

    /// Đo tiếng nhận về để kiểm bằng nhật ký (thử thật 2/1/2027: không biết tiếng về có chạy lại sau đổi phòng không).
    private struct Meter {
        var windowStart: CFTimeInterval = 0
        var lastPacket: CFTimeInterval = 0
        var peak: Float = 0
        var sumSquares: Double = 0
        var samples = 0
        var packets = 0
    }

    private let meter = OSAllocatedUnfairLock(initialState: Meter())
    /// Ngưng nhận lâu hơn mức này rồi có lại thì ghi một dòng "tiếng về chạy lại".
    static let resumeGap: CFTimeInterval = 2
    static let meterWindow: CFTimeInterval = 60
    private let logger = Logger(.zoom, "ZoomAudio")
    /// Hàng đợi mở, đóng bộ máy tiếng (các lệnh Core Audio có thể chờ lâu; không chạy trên luồng chính).
    private let engineQueue = DispatchQueue(label: "TrinhChieu.ZoomAudioOutput", qos: .userInitiated)
    /// Chỉ dùng trên `engineQueue`.
    private var engine: AVAudioEngine?
    /// Z8: lần mở đang chờ thiết bị đã chọn cắm vào (chỉ đọc ghi trên `engineQueue`). Tăng mỗi lần mở hay đóng để
    /// lần thử lại cũ tự bỏ.
    private var engineWanted = 0
    private var waitingForDevice = false
    // Chỉ dùng trên luồng chính.
    @MainActor private var deviceUID: String?
    /// Thiết bị riêng cho tiếng Zoom (`nil`: theo thiết bị media) và kênh đầu của cặp (từ 0).
    @MainActor private var zoomDeviceUID: String?
    @MainActor private var firstChannel = 0
    static let deviceKey = "zoom.audio.device"
    static let channelKey = "zoom.audio.channel"
    @MainActor private var isOpen = false
    /// Dựng bộ máy tiếng cho thiết bị và kênh đầu; test thay bằng bộ dựng giả. `nil`: ``makeEngine(target:firstChannel:)``.
    private let engineFactory: EngineFactory?

    typealias EngineFactory = @Sendable (_ target: String?, _ firstChannel: Int) -> AVAudioEngine?

    @MainActor init(defaults: UserDefaults = .standard, engineFactory: EngineFactory? = nil) {
        self.engineFactory = engineFactory
        zoomDeviceUID = defaults.string(forKey: Self.deviceKey)
        firstChannel = max(0, defaults.integer(forKey: Self.channelKey))
    }

    // MARK: Điều khiển (luồng chính)

    /// Mở hoặc đóng cổng ra loa hội trường.
    @MainActor func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        ring.withLock { $0.target = open ? 1 : 0 }
        if open { startEngineIfNeeded() }
    }

    /// Đổi thiết bị ra của media (Cài đặt): tiếng Zoom theo nó khi chưa chọn thiết bị riêng.
    @MainActor func setDevice(_ uniqueID: String?) {
        guard uniqueID != deviceUID else { return }
        deviceUID = uniqueID
        if zoomDeviceUID == nil { restart() }
    }

    /// Thiết bị riêng và cặp kênh cho tiếng Zoom (Cài đặt › Âm thanh). Lưu lại cho lần mở sau.
    @MainActor func setRoute(deviceUID uid: String?, firstChannel channel: Int, defaults: UserDefaults = .standard) {
        let channel = max(0, channel)
        guard uid != zoomDeviceUID || channel != firstChannel else { return }
        zoomDeviceUID = uid
        firstChannel = channel
        defaults.set(uid, forKey: Self.deviceKey)
        defaults.set(channel, forKey: Self.channelKey)
        restart()
    }

    @MainActor var route: (deviceUID: String?, firstChannel: Int) { (zoomDeviceUID, firstChannel) }

    @MainActor private func restart() {
        stopEngine()
        if isOpen { startEngineIfNeeded() }
    }

    /// Vào phòng: cổng còn mở từ phòng trước thì mở lại bộ máy tiếng mà ``reset()`` đã dừng. Lúc đó ``setOpen(_:)``
    /// không đổi gì nên không tự mở lại được (N3: vào lại phòng mà hội trường mất tiếng Zoom).
    @MainActor func resume() {
        if isOpen { startEngineIfNeeded() }
    }

    /// Bộ máy tiếng đang mở hay không, sau khi mọi việc mở, đóng đã xếp hàng chạy xong. Chỉ dùng trong test: chờ hàng
    /// đợi Core Audio.
    var hasEngineForTesting: Bool { engineQueue.sync { engine != nil } }

    /// Rời phòng: dừng phát, bỏ đệm. Cổng giữ nguyên; vào phòng khác thì gọi ``resume()``.
    @MainActor func reset() {
        stopEngine()
        ring.withLock { ring in
            ring.count = 0
            ring.primed = false
            ring.gain = 0
        }
    }

    /// Mở bộ máy tiếng ở hàng đợi riêng: dựng, chọn thiết bị và `start()` của `AVAudioEngine` gọi xuống Core Audio,
    /// có thể chờ hàng chục giây khi thiết bị (bàn trộn USB) bận. Luồng chính chỉ gửi việc rồi đi tiếp (vụ đứng app
    /// 39,6 giây khi live 2026-12-11).
    @MainActor private func startEngineIfNeeded() {
        let target = zoomDeviceUID ?? deviceUID
        let channel = firstChannel
        engineQueue.async { [self] in
            guard engine == nil else { return }
            engineWanted &+= 1
            openEngine(target: target, channel: channel, generation: engineWanted)
        }
    }

    /// Chạy trên `engineQueue`. Thiết bị đã chọn chưa cắm thì không phát ra loa mặc định của máy (Z8): chờ, thử lại
    /// mỗi 3 giây tới khi cắm vào hay cổng đóng.
    private func openEngine(target: String?, channel: Int, generation: Int) {
        guard engine == nil, generation == engineWanted else { return }
        if engineFactory == nil, let uid = target, Self.deviceID(forUID: uid) == nil {
            if !waitingForDevice {
                waitingForDevice = true
                logger.notice("Tiếng Zoom: thiết bị ra đã chọn chưa cắm, chờ cắm vào (không phát ra loa máy)")
            }
            engineQueue.asyncAfter(deadline: .now() + 3) { [self] in
                openEngine(target: target, channel: channel, generation: generation)
            }
            return
        }
        waitingForDevice = false
        engine = engineFactory.map { $0(target, channel) } ?? makeEngine(target: target, firstChannel: channel)
    }

    @MainActor private func stopEngine() {
        engineQueue.async { [self] in
            engineWanted &+= 1
            waitingForDevice = false
            engine?.stop()
            engine = nil
        }
    }

    /// Chạy trên `engineQueue`.
    private func makeEngine(target: String?, firstChannel: Int) -> AVAudioEngine? {
        let engine = AVAudioEngine()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1) else { return nil }
        let source = Self.makeSource(format: format, ring: ring)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        if let uid = target, let device = Self.deviceID(forUID: uid), let unit = engine.outputNode.audioUnit {
            var id = device
            let status = AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id,
                UInt32(MemoryLayout<AudioDeviceID>.size))
            if status != noErr {
                logger.error("Không chọn được thiết bị ra cho tiếng Zoom: \(status, privacy: .public)")
            }
        }
        applyChannelMap(engine, target: target, firstChannel: firstChannel)
        engine.prepare()
        do {
            try engine.start()
            logger.info("Tiếng Zoom: bắt đầu phát")
            return engine
        } catch {
            logger.error("Không mở được bộ máy tiếng Zoom: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Đưa cặp kênh trái, phải của bộ trộn vào kênh `firstChannel`, `firstChannel + 1` của thiết bị; kênh khác im.
    /// Thiết bị ít kênh hơn lựa chọn (đã rút, đổi thiết bị) thì về kênh 1–2. Chạy trên `engineQueue`.
    private func applyChannelMap(_ engine: AVAudioEngine, target: String?, firstChannel: Int) {
        let device = target.flatMap(Self.deviceID(forUID:)) ?? AudioDevices.defaultOutputID()
        let count = device.map(AudioDevices.outputChannelCount) ?? 2
        guard count > 2 else { return }
        let pair = ChannelPair(first: firstChannel)
        let first = pair.resolved(channelCount: count).first
        engine.outputNode.auAudioUnit.channelMap = pair.channelMap(channelCount: count).map { NSNumber(value: $0) }
        logger.info(
            "Tiếng Zoom: kênh \(first + 1, privacy: .public)–\(first + 2, privacy: .public) / \(count, privacy: .public)"
        )
    }

    // MARK: Nhận (hàng đợi XPC)

    /// Một tin tiếng từ Cầu nối. Tin sai định dạng thì bỏ.
    func receive(_ pcm: Data, sampleRate: Int, channels: Int) {
        guard sampleRate == Int(Self.sampleRate), (1...2).contains(channels), pcm.count >= 2 * channels else { return }
        let frames = pcm.count / (2 * channels)
        var peak: Float = 0
        var sumSquares: Double = 0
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
                    peak = max(peak, abs(sample))
                    sumSquares += Double(sample * sample)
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
        measure(peak: peak, sumSquares: sumSquares, samples: frames)
    }

    /// Ghi nhật ký mỗi phút mức tiếng về (đỉnh, trung bình, số gói), và một dòng khi tiếng về có lại sau khi ngưng.
    private func measure(peak: Float, sumSquares: Double, samples: Int) {
        let now = CACurrentMediaTime()
        let report = meter.withLock { meter -> (resumedAfter: Double?, minute: (Float, Double, Int)?) in
            let gap = meter.lastPacket > 0 ? now - meter.lastPacket : 0
            meter.lastPacket = now
            if meter.windowStart == 0 { meter.windowStart = now }
            meter.peak = max(meter.peak, peak)
            meter.sumSquares += sumSquares
            meter.samples += samples
            meter.packets += 1
            var minute: (Float, Double, Int)?
            if now - meter.windowStart >= Self.meterWindow {
                let rms = meter.samples > 0 ? (meter.sumSquares / Double(meter.samples)).squareRoot() : 0
                minute = (meter.peak, rms, meter.packets)
                meter = Meter(windowStart: now, lastPacket: now)
            }
            return (gap > Self.resumeGap ? gap : nil, minute)
        }
        if let gap = report.resumedAfter {
            logger.info("Tiếng Zoom về chạy lại sau \(String(format: "%.1f", gap), privacy: .public) giây ngưng")
        }
        if let minute = report.minute {
            let peakDB = 20 * log10(max(Double(minute.0), 1e-6))
            let rmsDB = 20 * log10(max(minute.1, 1e-6))
            let packets = minute.2
            // giữ tiếng Việt: nhật ký
            let text = String(format: "đỉnh %.1f dBFS, trung bình %.1f dBFS, %d gói", peakDB, rmsDB, packets)
            logger.info("Tiếng Zoom về 1 phút: \(text, privacy: .public)")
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
