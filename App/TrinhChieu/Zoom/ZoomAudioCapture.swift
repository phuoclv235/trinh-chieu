import AVFoundation
import CoreAudio
import CoreModel
import Foundation
import os

/// Tiếng hội trường gửi lên Zoom (TZ.13b): thu một cặp kênh của thiết bị chọn ở Cài đặt › Âm thanh › Tiếng gửi lên
/// Zoom (ví dụ Wing USB 25–26, bus ZOOM DI không có tiếng Zoom về), giữ hai kênh trái, phải (Phuoc 18/12: tiếng lên
/// Zoom chất lượng tốt nhất), đổi sang 48 kHz, cắt gói 10 ms PCM 16 bit xen kẽ và đẩy qua `sink` (Cầu nối gửi như micro
/// của Oneway Studio; Zoom không nhận stereo thì Cầu nối tự trộn về một kênh).
///
/// Độ bền (`plans/do-ben/README.md` mục 5): vòng thu chỉ đổi định dạng rồi đẩy gói, không chờ gì; thiết bị rút ra
/// thì im (không tự nghe micro khác, tránh lọt tiếng lạ lên phòng), cắm lại thì tự thu lại; lỗi chỉ ghi log.
/// Mọi việc dựng, mở, dừng `AVAudioEngine` và nghe cắm rút chạy trên `engineQueue`: khi bàn trộn USB rớt, lời gọi
/// xuống Core Audio có thể chờ hàng chục giây, luồng chính không được đứng theo (Phuoc 22/12 "đứng khi mất kết nối
/// thiết bị").
final class ZoomAudioCapture: @unchecked Sendable {
    static let deviceKey = "zoom.send.audioDevice"
    static let channelKey = "zoom.send.audioChannel"
    static let sampleRate: Double = 48_000
    static let packet = 480  // 10 ms, số khung (mỗi khung hai mẫu trái, phải)

    private let logger = Logger(.zoom, "ZoomAudioSend")
    private let lock = NSLock()
    /// Hàng đợi riêng cho vòng đời bộ máy tiếng. `engine` (đọc dưới `lock`), `devicesListener`, `configObserver` chỉ
    /// được gán trên hàng đợi này.
    private let engineQueue = DispatchQueue(label: "app.trinhchieu.zoom-audio-send", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var pending: [Int16] = []
    private var sink: (@Sendable (Data) -> Void)?
    private var devicesListener: AudioObjectPropertyListenerBlock?
    private var configObserver: (any NSObjectProtocol)?
    private var wantsRunning = false
    /// Thiết bị tiếng gửi Zoom vắng (`false`) hay có lại và đã gắn (`true`), gọi trên `engineQueue` (TR.9 PR 6).
    var onPresenceChange: (@Sendable (Bool) -> Void)?
    /// Cắm lại thì chờ đứng yên chừng này giây rồi mới gắn (TR.9 PR 6).
    static let plugSettleSeconds: TimeInterval = 1
    /// Lần cắm rút gần nhất (chỉ trên `engineQueue`): lần chờ cũ bị bỏ khi có lần mới.
    private var plugGeneration = 0
    /// Lúc gắn gần nhất: đổi cấu hình ngay sau khi gắn là do chính việc chọn thiết bị, không gắn lại (tránh vòng lặp).
    private var attachedAt = Date.distantPast
    private var restartPending = false
    /// Số lần gắn lại liền nhau do bộ thu tự dừng ngay sau khi mở.
    private var quickRestarts = 0
    /// Mức đỉnh từ lần ghi trước (0…1) và lúc ghi: mỗi phút ghi một dòng để biết đang gửi tiếng thật hay im lặng
    /// (quyền Micrô bị từ chối, bus trên bàn trộn trống) mà không cần nghe trong phòng Zoom.
    /// Trễ tiếng (TV.3b): mili giây xin, hai đường trễ trái, phải ở 48 kHz. Chưa bao giờ xin trễ thì không đi qua
    /// đường trễ (đường cũ y nguyên); đã dùng thì đi qua luôn, trễ 0 là đi thẳng từng mẫu.
    private var delayMilliseconds = 0
    private var delayEngaged = false
    private var delayLeft = AudioDelayLine(sampleRate: ZoomAudioCapture.sampleRate)
    private var delayRight = AudioDelayLine(sampleRate: ZoomAudioCapture.sampleRate)
    private var levelPeak: Float = 0
    private var levelLoggedAt = Date()
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Thiết bị đã chọn (`nil`: không gửi tiếng) và kênh đầu của cặp (từ 0).
    var route: (deviceUID: String?, firstChannel: Int) {
        (defaults.string(forKey: Self.deviceKey), max(0, defaults.integer(forKey: Self.channelKey)))
    }

    var isConfigured: Bool { route.deviceUID != nil }

    /// Đổi thiết bị hay kênh (Cài đặt): đang thu thì thu lại ngay.
    func setRoute(deviceUID: String?, firstChannel: Int) {
        defaults.set(deviceUID, forKey: Self.deviceKey)
        defaults.set(max(0, firstChannel), forKey: Self.channelKey)
        lock.lock()
        let running = wantsRunning
        let currentSink = sink
        lock.unlock()
        stop()
        if running, deviceUID != nil, let currentSink { start(sink: currentSink) }
    }

    /// Bắt đầu thu (gọi lại khi đang thu thì không làm gì).
    /// Đặt Trễ tiếng (TV.3b, mili giây, kẹp 0...400). Đổi giữa chừng thì mờ chéo 10 ms, không nổ tiếng.
    func setDelay(milliseconds: Int) {
        let clamped = min(max(milliseconds, 0), 400)
        lock.lock()
        let changed = delayMilliseconds != clamped
        delayMilliseconds = clamped
        lock.unlock()
        if changed { logger.info("Tiếng gửi lên Zoom: trễ tiếng \(clamped, privacy: .public) ms") }
    }

    func start(sink: @escaping @Sendable (Data) -> Void) {
        lock.lock()
        if wantsRunning {
            lock.unlock()
            return
        }
        wantsRunning = true
        self.sink = sink
        quickRestarts = 0
        lock.unlock()
        engineQueue.async { [self] in
            if devicesListener == nil {
                let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.devicesChanged() }
                var address = Self.devicesAddress
                if AudioObjectAddPropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject), &address, engineQueue, listener) == noErr
                {
                    devicesListener = listener
                }
            }
            attach()
        }
    }

    func stop() {
        lock.lock()
        wantsRunning = false
        sink = nil
        pending.removeAll()
        lock.unlock()
        engineQueue.async { [self] in
            if let devicesListener {
                var address = Self.devicesAddress
                AudioObjectRemovePropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject), &address, engineQueue, devicesListener)
            }
            devicesListener = nil
            detach()
        }
    }

    private static var devicesAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
    }

    /// Chạy trên `engineQueue`.
    private func devicesChanged() {
        lock.lock()
        let running = wantsRunning
        let attached = engine != nil
        lock.unlock()
        guard running, let uid = route.deviceUID else { return }
        let present = AudioDevices.deviceID(forUniqueID: uid) != nil
        plugGeneration &+= 1
        guard present != attached else { return }
        guard present else {
            detach()
            onPresenceChange?(false)
            return
        }
        // Cắm lại: chờ đứng yên rồi xét lại (rút ra trong lúc chờ thì thôi, lần báo mới thay lần cũ).
        let generation = plugGeneration
        engineQueue.asyncAfter(deadline: .now() + Self.plugSettleSeconds) { [weak self] in
            guard let self, self.plugGeneration == generation else { return }
            self.lock.lock()
            let stillWanted = self.wantsRunning && self.engine == nil
            self.lock.unlock()
            guard stillWanted, AudioDevices.deviceID(forUniqueID: uid) != nil else { return }
            self.attach()
            self.lock.lock()
            let attachedNow = self.engine != nil
            self.lock.unlock()
            if attachedNow { self.onPresenceChange?(true) }
        }
    }

    /// Chạy trên `engineQueue`.
    private func detach() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        lock.lock()
        let old = engine
        engine = nil
        converter = nil
        lock.unlock()
        old?.inputNode.removeTap(onBus: 0)
        old?.stop()
        lock.lock()
        delayLeft.reset()
        delayRight.reset()
        lock.unlock()
    }

    /// Chạy trên `engineQueue`. Đã `stop()` hay đang có bộ máy thì không dựng thêm.
    private func attach() {
        lock.lock()
        let ready = wantsRunning && engine == nil
        lock.unlock()
        guard ready else { return }
        let (uid, first) = route
        guard let uid, let device = AudioDevices.deviceID(forUniqueID: uid) else {
            logger.info("Tiếng gửi lên Zoom: thiết bị chưa cắm, chờ cắm lại")
            return
        }
        let engine = AVAudioEngine()
        let node = engine.inputNode
        if let unit = node.audioUnit {
            var value = device
            let status = AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &value,
                UInt32(MemoryLayout<AudioDeviceID>.size))
            if status != noErr {
                logger.error("Tiếng gửi lên Zoom: không chọn được thiết bị (\(status, privacy: .public))")
                return
            }
        }
        let format = InputNodeFormat.matchDevice(node)
        guard format.sampleRate > 0, format.channelCount > 0,
            let pairFormat = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 2),
            let target = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2)
        else { return }
        let channels = Int(format.channelCount)
        guard let picked = ChannelPair(first: first).inputChannels(channelCount: channels) else { return }
        let left = picked.left
        let right = picked.right
        let converter = format.sampleRate == Self.sampleRate ? nil : AVAudioConverter(from: pairFormat, to: target)
        lock.lock()
        self.converter = converter
        self.engine = engine
        attachedAt = Date()
        lock.unlock()
        node.installTap(onBus: 0, bufferSize: 1_024, format: format) { [weak self] buffer, _ in
            self?.handle(buffer, left: left, right: right, pairFormat: pairFormat, target: target)
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.configurationNotified()
        }
        engine.prepare()
        do {
            try engine.start()
            let pair = "\(left + 1)–\(right + 1) / \(channels)"
            logger.info("Tiếng gửi lên Zoom: thu kênh \(pair, privacy: .public)")
        } catch {
            logger.error("Tiếng gửi lên Zoom: không mở được thiết bị (\(String(describing: error), privacy: .public))")
            detach()
        }
    }

    /// Đổi cấu hình (đổi tần số, thiết bị ngủ dậy): gắn lại một lần sau 1 giây. Tin tới ngay sau khi gắn thường do chính
    /// việc chọn thiết bị, nhưng AVAudioEngine vẫn tự dừng khi nhận tin đó (đo 11/12: bộ thu chết im ngay lúc vào phòng,
    /// không gói tiếng nào lên Zoom): khi ấy chỉ gắn lại nếu bộ thu đã dừng thật, tối đa 3 lần liền để không lặp vô hạn.
    /// Tin đổi cấu hình tới trên luồng bất kỳ: chuyển sang `engineQueue`.
    private func configurationNotified() {
        engineQueue.async { [weak self] in self?.configurationChanged() }
    }

    /// Chạy trên `engineQueue`.
    private func configurationChanged() {
        lock.lock()
        let recent = Date().timeIntervalSince(attachedAt) < 2
        let skip = restartPending || !wantsRunning
        if !skip { restartPending = true }
        lock.unlock()
        guard !skip else { return }
        engineQueue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.restartPending = false
            let running = self.wantsRunning
            let stopped = self.engine?.isRunning != true
            if !recent { self.quickRestarts = 0 }
            let allowed = !recent || (stopped && self.quickRestarts < 3)
            if recent && allowed { self.quickRestarts += 1 }
            self.lock.unlock()
            guard running, allowed else { return }
            if recent { self.logger.notice("Tiếng gửi lên Zoom: bộ thu tự dừng ngay sau khi mở, mở lại") }
            self.detach()
            self.attach()
        }
    }

    /// Luồng thu: tách cặp kênh đã chọn, đổi tần số nếu cần, cắt gói 10 ms stereo xen kẽ.
    private func handle(
        _ buffer: AVAudioPCMBuffer, left: Int, right: Int, pairFormat: AVAudioFormat, target: AVAudioFormat
    ) {
        guard let input = buffer.floatChannelData, buffer.frameLength > 0,
            let pair = AVAudioPCMBuffer(pcmFormat: pairFormat, frameCapacity: buffer.frameLength),
            let out = pair.floatChannelData
        else { return }
        let frames = Int(buffer.frameLength)
        out[0].update(from: input[left], count: frames)
        out[1].update(from: input[right], count: frames)
        pair.frameLength = buffer.frameLength
        lock.lock()
        let converter = converter
        lock.unlock()
        var source = pair
        if let converter {
            let capacity = AVAudioFrameCount(Double(frames) * target.sampleRate / pairFormat.sampleRate) + 32
            guard let result = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var fed = false
            var error: NSError?
            converter.convert(to: result, error: &error) { _, status in
                if fed {
                    status.pointee = .noDataNow
                    return nil
                }
                fed = true
                status.pointee = .haveData
                return pair
            }
            guard error == nil else { return }
            source = result
        }
        guard let channels = source.floatChannelData else { return }
        let l = channels[0]
        let r = channels[1]
        let count = Int(source.frameLength)
        var packets: [Data] = []
        lock.lock()
        if delayMilliseconds > 0 { delayEngaged = true }
        if delayEngaged {
            let seconds = Double(delayMilliseconds) / 1_000
            delayLeft.setDelay(seconds)
            delayRight.setDelay(seconds)
            delayLeft.process(UnsafeMutableBufferPointer(start: l, count: count))
            delayRight.process(UnsafeMutableBufferPointer(start: r, count: count))
        }
        pending.reserveCapacity(pending.count + count * 2)
        var peak = levelPeak
        for index in 0..<count {
            let lv = max(-1, min(1, l[index]))
            let rv = max(-1, min(1, r[index]))
            peak = max(peak, abs(lv), abs(rv))
            pending.append(Int16(lv * 32_767))
            pending.append(Int16(rv * 32_767))
        }
        levelPeak = peak
        let now = Date()
        let logPeak: Float? = now.timeIntervalSince(levelLoggedAt) >= 60 ? peak : nil
        if logPeak != nil {
            levelPeak = 0
            levelLoggedAt = now
        }
        let packetSamples = Self.packet * 2
        while pending.count >= packetSamples {
            packets.append(pending.prefix(packetSamples).withUnsafeBufferPointer { Data(buffer: $0) })
            pending.removeFirst(packetSamples)
        }
        // Không dồn quá 100 ms (Cầu nối chậm thì bỏ phần cũ, độ trễ không dồn); bỏ trọn cặp trái, phải.
        let cap = Self.packet * 2 * 10
        if pending.count > cap { pending.removeFirst(pending.count - cap) }
        let sink = sink
        lock.unlock()
        if let logPeak { logLevel(logPeak) }
        guard let sink else { return }
        for packet in packets { sink(packet) }
    }

    /// Dòng nhật ký mức tiếng mỗi phút. Dưới −60 dBFS coi như im lặng.
    private func logLevel(_ peak: Float) {
        let db = peak > 0 ? 20 * log10(peak) : -120
        let text = db < -60 ? String(localized: "im lặng") : String(localized: "có tiếng")
        let line = "\(Int(db.rounded())) dBFS (\(text))"
        logger.notice("Tiếng gửi lên Zoom: mức đỉnh \(line, privacy: .public)")
    }
}
