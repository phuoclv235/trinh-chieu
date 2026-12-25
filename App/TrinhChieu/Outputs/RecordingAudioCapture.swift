import AVFoundation
import CoreAudio
import CoreModel
import Foundation
import os

/// Bộ thu tiếng **riêng** của bản ghi (TG.1 PR 2): một `AVAudioEngine` thứ hai trên cùng thiết bị và cặp kênh với
/// "Tiếng gửi lên Zoom" (hoặc thiết bị riêng chọn ở Cài đặt › Ghi hình), lấy stereo, đổi sang 48 kHz, giao gói Float
/// xen kẽ kèm mốc giờ đồng hồ máy. Không đụng `ZoomAudioCapture` (tiếng gửi Zoom đang dùng trong buổi nhóm thật).
///
/// Độ bền: thiết bị rút thì im (bộ ghi tự chèn tiếng im theo đồng hồ), cắm lại thì tự thu lại; lỗi chỉ ghi nhật ký.
/// Mọi việc mở, dừng `AVAudioEngine` và nghe cắm rút chạy trên `engineQueue`, không trên luồng chính: thiết bị rớt thì
/// lời gọi xuống Core Audio có thể chờ lâu, app không được đứng theo (Phuoc 22/12).
final class RecordingAudioCapture: @unchecked Sendable {
    typealias Sink = @Sendable (_ samples: [Float], _ frames: Int, _ hostTime: Double) -> Void

    static let sampleRate: Double = 48_000

    private let logger = Logger(.rec, "RecordingAudio")
    private let lock = NSLock()
    /// Hàng đợi riêng cho vòng đời bộ máy tiếng; `devicesListener`, `configObserver` chỉ được gán trên hàng đợi này.
    private let engineQueue = DispatchQueue(label: "app.trinhchieu.recording-audio", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var sink: Sink?
    private var route: (uid: String, firstChannel: Int)?
    private var devicesListener: AudioObjectPropertyListenerBlock?
    private var configObserver: (any NSObjectProtocol)?
    /// Lúc nhận gói gần nhất, để giao diện báo "không có tiếng".
    private var lastPacketAt = Date.distantPast

    /// Đã nhận tiếng trong 2 giây gần nhất.
    var isReceiving: Bool {
        lock.withLock { Date().timeIntervalSince(lastPacketAt) < 2 }
    }

    /// Bắt đầu thu thiết bị `uid`, cặp kênh bắt đầu từ `firstChannel` (từ 0).
    func start(uid: String, firstChannel: Int, sink: @escaping Sink) {
        stop()
        lock.withLock {
            self.sink = sink
            self.route = (uid, max(0, firstChannel))
        }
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

    /// Dừng thu: không giao gói nào nữa ngay khi gọi, bộ máy tiếng dừng trên `engineQueue`.
    func stop() {
        lock.withLock {
            sink = nil
            route = nil
        }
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
        let (uid, attached) = lock.withLock { (route?.uid, engine != nil) }
        guard let uid else { return }
        let present = AudioDevices.deviceID(forUniqueID: uid) != nil
        if present != attached {
            detach()
            if present {
                logger.info("Thiết bị tiếng của bản ghi cắm lại, thu lại")
                attach()
            } else {
                logger.notice("Thiết bị tiếng của bản ghi rút ra, bản ghi chèn tiếng im")
            }
        }
    }

    /// Chạy trên `engineQueue`.
    private func detach() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        let old = lock.withLock { () -> AVAudioEngine? in
            let old = engine
            engine = nil
            converter = nil
            return old
        }
        old?.inputNode.removeTap(onBus: 0)
        old?.stop()
    }

    /// Chạy trên `engineQueue`. Đang có bộ máy thì không dựng thêm.
    private func attach() {
        lastAttach = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let busy = engine != nil
        lock.unlock()
        guard !busy else { return }
        guard let (uid, first) = lock.withLock({ route }),
            let device = AudioDevices.deviceID(forUniqueID: uid)
        else {
            logger.info("Tiếng bản ghi: thiết bị chưa cắm, chờ cắm lại")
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
                logger.error("Tiếng bản ghi: không chọn được thiết bị (\(status, privacy: .public))")
                return
            }
        }
        let format = InputNodeFormat.matchDevice(node)
        guard format.sampleRate > 0, format.channelCount > 0,
            let stereo = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 2),
            let target = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2),
            let picked = ChannelPair(first: first).inputChannels(channelCount: Int(format.channelCount))
        else { return }
        let converter = format.sampleRate == Self.sampleRate ? nil : AVAudioConverter(from: stereo, to: target)
        lock.withLock {
            self.converter = converter
            self.engine = engine
        }
        node.installTap(onBus: 0, bufferSize: 1_024, format: format) { [weak self] buffer, when in
            self?.handle(buffer, when: when, left: picked.left, right: picked.right, stereo: stereo, target: target)
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.configurationChanged()
        }
        engine.prepare()
        do {
            try engine.start()
            logger.info("Tiếng bản ghi: thu kênh \(picked.left + 1)–\(picked.right + 1)")
        } catch {
            logger.error("Tiếng bản ghi: không mở được thiết bị (\(String(describing: error), privacy: .public))")
            detach()
        }
    }

    /// Đổi cấu hình (ngủ dậy, đổi tần số): gắn lại sau 1 giây, trên `engineQueue`.
    /// Z12: chính lần gắn lại cũng làm máy tiếng báo đổi cấu hình, nên trước đây gắn lại mỗi giây mãi. Bỏ báo tới trong
    /// 2 giây sau một lần gắn, gộp các báo chờ thành một, và giãn dần khi gắn lại liên tục (1, 2, 4… tới 30 giây).
    private func configurationChanged() {
        engineQueue.async { [weak self] in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard !reattachPending, now - lastAttach >= 2 else { return }
            reattachPending = true
            reattachStreak = now - lastAttach < 15 ? reattachStreak + 1 : 0
            let delay = min(pow(2, Double(reattachStreak)), 30)
            engineQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                reattachPending = false
                guard lock.withLock({ route != nil }) else { return }
                detach()
                attach()
            }
        }
    }

    /// Chỉ dùng trên `engineQueue`.
    private var lastAttach: TimeInterval = -.infinity
    private var reattachPending = false
    private var reattachStreak = 0

    /// Luồng thu: lấy hai kênh, đổi tần số nếu cần, xen kẽ và giao gói.
    private func handle(
        _ buffer: AVAudioPCMBuffer, when: AVAudioTime, left: Int, right: Int, stereo: AVAudioFormat,
        target: AVAudioFormat
    ) {
        guard let input = buffer.floatChannelData, buffer.frameLength > 0,
            let pair = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: buffer.frameLength),
            let out = pair.floatChannelData
        else { return }
        let frames = Int(buffer.frameLength)
        out[0].update(from: input[left], count: frames)
        out[1].update(from: input[right], count: frames)
        pair.frameLength = buffer.frameLength
        let (converter, sink) = lock.withLock { (self.converter, self.sink) }
        guard let sink else { return }
        var source = pair
        if let converter {
            let capacity = AVAudioFrameCount(Double(frames) * target.sampleRate / stereo.sampleRate) + 32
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
        let count = Int(source.frameLength)
        guard count > 0 else { return }
        var interleaved = [Float](repeating: 0, count: count * 2)
        for index in 0..<count {
            interleaved[index * 2] = channels[0][index]
            interleaved[index * 2 + 1] = channels[1][index]
        }
        let hostTime =
            when.isHostTimeValid
            ? AVAudioTime.seconds(forHostTime: when.hostTime) : CMClockGetTime(CMClockGetHostTimeClock()).seconds
        lock.withLock { lastPacketAt = Date() }
        sink(interleaved, count, hostTime)
    }
}
