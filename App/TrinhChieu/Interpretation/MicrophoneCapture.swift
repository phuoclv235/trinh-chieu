import AVFoundation
import AudioToolbox
import CoreAudio
import CoreModel
import LiveCaption
import os

private let captureLog = Logger(.caption, "Interpretation")

/// Thiết bị và kênh phiên dịch nghe. `deviceUID` `nil` là thiết bị vào mặc định của hệ thống; `channel` tính từ 0.
struct CaptureInput: Equatable, Sendable {
    var deviceUID: String?
    var channel: Int
}

/// Thu tiếng từ thiết bị đã chọn (mặc định: thiết bị vào của hệ thống), lấy một kênh đã chọn, đổi sang PCM 16 kHz
/// một kênh và đẩy ra ``samples`` theo đúng thứ tự. Đổi thiết bị hay rút cắm lại thì tự gắn lại, không cần Tắt Bật:
/// thiết bị đã chọn đang rút thì tạm nghe thiết bị mặc định, cắm lại là về đúng thiết bị đó.
///
/// Mọi việc mở, dừng `engine` và nghe cắm rút chạy trên `engineQueue`, không trên luồng chính: khi thiết bị (bàn trộn
/// USB) rớt, lời gọi xuống Core Audio có thể chờ lâu, app không được đứng theo (Phuoc 22/12).
final class MicrophoneCapture: @unchecked Sendable {
    let samples: AsyncStream<[Int16]>
    private let continuation: AsyncStream<[Int16]>.Continuation
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    /// Hàng đợi riêng cho vòng đời `engine`; `observer`, `devicesListener` chỉ được gán trên hàng đợi này.
    private let engineQueue = DispatchQueue(label: "app.trinhchieu.interpretation-capture", qos: .userInitiated)
    private var converter = AudioFormatConverter(inputRate: AudioFormatConverter.outputRate)
    private var observer: (any NSObjectProtocol)?
    private var devicesListener: AudioObjectPropertyListenerBlock?
    private var running = false
    private var input: CaptureInput
    /// Kênh đang lấy trong bộ đệm của thiết bị (đã kẹp vào số kênh thật).
    private var channelIndex = 0
    private var deviceName = ""
    private var usesFallback = false
    private var channelMissing = false
    /// Đang thu mà không có bộ đệm nào tới (mở lại sau khi cắm rút thất bại, thiết bị kẹt): báo ở dòng tình trạng và
    /// tự thử gắn lại (Z2). Trước đây bàn trộn USB rớt rồi cắm lại có thể làm phiên dịch câm hẳn mà vẫn như đang nghe.
    private var stalled = false
    private var lastBufferAt = Date.distantPast
    private var watchdog: (any DispatchSourceTimer)?
    /// Không có bộ đệm quá chừng này giây thì coi là câm và gắn lại.
    static let stallTimeout: TimeInterval = 4
    /// Thiết bị đã chọn cắm lại: chờ đứng yên chừng này giây rồi mới gắn (TR.9 PR 6), cổng lỏng không làm tiếng bật tắt.
    static let plugSettleSeconds: TimeInterval = 1
    /// Thiết bị đã chọn vắng (`false`, đang tạm nghe mặc định) hay có lại (`true`), gọi trên `engineQueue` (TR.9 PR 6).
    var onPresenceChange: (@Sendable (Bool) -> Void)?
    /// Lần cắm rút gần nhất (chỉ đọc ghi trên `engineQueue`): lần chờ đứng yên cũ bị bỏ khi có lần mới.
    private var plugGeneration = 0

    /// Tình trạng nguồn đang nghe, để báo ở dòng tình trạng phiên dịch.
    struct Status: Equatable, Sendable {
        /// Tên thiết bị đang nghe.
        var deviceName: String
        /// Thiết bị đã chọn đang rút nên đang tạm nghe thiết bị mặc định.
        var usesFallback: Bool
        /// Kênh đã chọn vượt số kênh của thiết bị nên đang nghe kênh 1.
        var channelMissing: Bool
        /// Không nhận được bộ đệm nào từ thiết bị: đang tự thử gắn lại (Z2).
        var stalled = false
    }

    var status: Status {
        lock.lock()
        defer { lock.unlock() }
        return Status(
            deviceName: deviceName, usesFallback: usesFallback, channelMissing: channelMissing, stalled: stalled)
    }

    init(input: CaptureInput = CaptureInput(deviceUID: nil, channel: 0)) {
        self.input = input
        (samples, continuation) = AsyncStream<[Int16]>.makeStream(bufferingPolicy: .bufferingNewest(200))
    }

    /// Đổi thiết bị hay kênh khi đang thu: gắn lại ngay, không cần Tắt Bật phiên dịch.
    func reconfigure(_ newInput: CaptureInput) {
        lock.lock()
        let changed = newInput != input
        input = newInput
        lock.unlock()
        if changed { engineQueue.async { [self] in restart() } }
    }

    /// Xin quyền micrô nếu chưa có. `false` khi bị từ chối.
    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    /// Bắt đầu thu; `false` khi không mở được thiết bị (thiếu thiết bị, lỗi hệ thống). Việc mở chạy trên
    /// `engineQueue`, người gọi chỉ chờ kết quả (không giữ luồng chính).
    @discardableResult func start() async -> Bool {
        // `NSLock.lock()` bị cấm trong hàm async: dùng `withLock`.
        lock.withLock { running = true }
        return await withCheckedContinuation { continuation in
            engineQueue.async { [self] in
                continuation.resume(returning: startOnQueue())
            }
        }
    }

    /// Chạy trên `engineQueue`.
    private func startOnQueue() -> Bool {
        lock.lock()
        let shouldRun = running
        lock.unlock()
        guard shouldRun else { return false }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
            ) { [weak self] _ in
                self?.configurationNotified()
            }
        }
        if devicesListener == nil {
            // Cắm, rút thiết bị: thiết bị đã chọn quay lại thì gắn lại vào đúng nó.
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.devicesChanged() }
            var address = Self.devicesAddress
            if AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, engineQueue, listener) == noErr
            {
                devicesListener = listener
            }
        }
        startWatchdog()
        lock.withLock { lastBufferAt = Date() }
        return attach()
    }

    /// Mỗi giây kiểm có bộ đệm tới không. Câm quá ``stallTimeout`` thì báo và gắn lại; trong lúc câm vẫn đẩy một khối
    /// rỗng mỗi giây để bên nghe ``samples`` thức dậy cập nhật dòng tình trạng. Chạy trên `engineQueue`.
    private func startWatchdog() {
        guard watchdog == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: engineQueue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.checkStall() }
        timer.resume()
        watchdog = timer
    }

    /// Chạy trên `engineQueue`.
    private func checkStall() {
        lock.lock()
        let shouldRun = running
        let silentFor = Date().timeIntervalSince(lastBufferAt)
        let wasStalled = stalled
        if shouldRun, silentFor > Self.stallTimeout { stalled = true }
        let isStalled = stalled
        lock.unlock()
        guard shouldRun, isStalled else { return }
        continuation.yield([])
        if !wasStalled {
            captureLog.error("Không nhận được tiếng từ thiết bị vào \(Int(silentFor)) giây: gắn lại")
        }
        // Thử gắn lại mỗi lần câm thêm một quãng `stallTimeout` (không dồn dập mỗi giây).
        if Int(silentFor) % Int(Self.stallTimeout) == 0 { restart() }
    }

    private static var devicesAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    /// Chỉ gắn lại khi thiết bị đã chọn vừa cắm lại (đang tạm nghe mặc định) hoặc vừa rút ra (sang mặc định). Cắm rút
    /// thiết bị khác không làm ngắt tiếng. Chạy trên `engineQueue`.
    private func devicesChanged() {
        lock.lock()
        let shouldRun = running
        let uid = input.deviceUID
        let fallback = usesFallback
        lock.unlock()
        guard shouldRun, let uid else { return }
        let present = AudioDevices.deviceID(forUniqueID: uid) != nil
        plugGeneration &+= 1
        guard present == fallback else { return }
        guard present else {
            restart()
            return
        }
        // Cắm lại: chờ đứng yên, rồi xét lại (rút ra trong lúc chờ thì thôi).
        let generation = plugGeneration
        engineQueue.asyncAfter(deadline: .now() + Self.plugSettleSeconds) { [weak self] in
            guard let self, self.plugGeneration == generation else { return }
            self.lock.lock()
            let stillFallback = self.usesFallback
            self.lock.unlock()
            if stillFallback, AudioDevices.deviceID(forUniqueID: uid) != nil { self.restart() }
        }
    }

    /// Dừng thu: dòng mẫu đóng ngay, bộ máy tiếng dừng trên `engineQueue`.
    func stop() {
        lock.lock()
        running = false
        lock.unlock()
        continuation.finish()
        engineQueue.async { [self] in
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            if let devicesListener {
                var address = Self.devicesAddress
                AudioObjectRemovePropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject), &address, engineQueue, devicesListener)
            }
            devicesListener = nil
            watchdog?.cancel()
            watchdog = nil
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    /// Tin đổi cấu hình tới trên luồng bất kỳ: chuyển sang `engineQueue`.
    private func configurationNotified() {
        engineQueue.async { [weak self] in self?.restart() }
    }

    /// Chạy trên `engineQueue`.
    private func restart() {
        lock.lock()
        let shouldRun = running
        lock.unlock()
        guard shouldRun else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        attach()
    }

    /// Chạy trên `engineQueue`.
    @discardableResult private func attach() -> Bool {
        lock.lock()
        let wanted = input
        lock.unlock()
        let node = engine.inputNode
        let chosen = wanted.deviceUID.flatMap(AudioDevices.deviceID(forUniqueID:))
        let fallback = wanted.deviceUID != nil && chosen == nil
        if let device = chosen ?? AudioDevices.defaultInputID() {
            select(device, on: node)
        }
        let format = InputNodeFormat.matchDevice(node)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        let channels = Int(format.channelCount)
        let current = currentDevice(of: node)
        lock.lock()
        converter = AudioFormatConverter(inputRate: format.sampleRate)
        channelIndex = wanted.channel < channels ? max(0, wanted.channel) : 0
        channelMissing = wanted.channel >= channels
        let wasFallback = usesFallback
        usesFallback = fallback
        deviceName = current.flatMap(AudioDevices.name(of:)) ?? ""
        let report = onPresenceChange
        lock.unlock()
        if wasFallback != fallback { report?(!fallback) }
        let input = node
        input.installTap(onBus: 0, bufferSize: 4_096, format: format) { [weak self] buffer, _ in
            self?.handle(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
            return true
        } catch {
            input.removeTap(onBus: 0)
            return false
        }
    }

    /// Đặt thiết bị cho nút vào (chỉ khi khác thiết bị đang gắn, để không tự gây đổi cấu hình lặp vòng).
    private func select(_ device: AudioDeviceID, on node: AVAudioInputNode) {
        guard let unit = node.audioUnit, currentDevice(of: node) != device else { return }
        var value = device
        let status = AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &value,
            UInt32(MemoryLayout<AudioDeviceID>.size))
        if status != noErr {
            captureLog.error("Không chọn được thiết bị vào \(device): \(status)")
        }
    }

    private func currentDevice(of node: AVAudioInputNode) -> AudioDeviceID? {
        guard let unit = node.audioUnit else { return nil }
        var value = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioUnitGetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &value, &size)
        return status == noErr && value != 0 ? value : nil
    }

    private func handle(_ buffer: AVAudioPCMBuffer) {
        let count = Int(buffer.frameLength)
        guard count > 0, let data = buffer.floatChannelData else { return }
        lock.lock()
        let index = channelIndex < Int(buffer.format.channelCount) ? channelIndex : 0
        lastBufferAt = Date()
        if stalled {
            stalled = false
            captureLog.notice("Thiết bị vào có tiếng lại")
        }
        lock.unlock()
        // Bộ đệm xen kẽ (hiếm với nút vào): lấy mẫu theo bước bằng số kênh.
        let stride = buffer.stride
        let start = buffer.format.isInterleaved ? data[0] + index : data[index]
        let frame = (0..<count).map { start[$0 * stride] }
        lock.lock()
        let output = converter.convert(interleaved: frame, channelCount: 1)
        lock.unlock()
        if !output.isEmpty { continuation.yield(output) }
    }
}
