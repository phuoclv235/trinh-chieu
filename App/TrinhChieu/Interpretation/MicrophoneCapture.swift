import AVFoundation
import LiveCaption

/// Thu tiếng từ thiết bị vào mặc định của hệ thống, đổi sang PCM 16 kHz một kênh (kênh 1) và đẩy ra ``samples``
/// theo đúng thứ tự. Đổi thiết bị hay rút cắm lại thì tự gắn lại vào thiết bị vào mặc định mới, không cần Tắt Bật.
final class MicrophoneCapture: @unchecked Sendable {
    let samples: AsyncStream<[Int16]>
    private let continuation: AsyncStream<[Int16]>.Continuation
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var converter = AudioFormatConverter(inputRate: AudioFormatConverter.outputRate)
    private var observer: (any NSObjectProtocol)?
    private var running = false

    init() {
        (samples, continuation) = AsyncStream<[Int16]>.makeStream(bufferingPolicy: .bufferingNewest(200))
    }

    /// Xin quyền micrô nếu chưa có. `false` khi bị từ chối.
    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    /// Bắt đầu thu; `false` khi không mở được thiết bị (thiếu thiết bị, lỗi hệ thống).
    @discardableResult func start() -> Bool {
        lock.lock()
        running = true
        lock.unlock()
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self] _ in
                self?.restart()
            }
        }
        return attach()
    }

    func stop() {
        lock.lock()
        running = false
        lock.unlock()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        continuation.finish()
    }

    private func restart() {
        lock.lock()
        let shouldRun = running
        lock.unlock()
        guard shouldRun else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        attach()
    }

    @discardableResult private func attach() -> Bool {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        lock.lock()
        converter = AudioFormatConverter(inputRate: format.sampleRate)
        lock.unlock()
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

    private func handle(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        let frame = Array(UnsafeBufferPointer(start: channel, count: count))
        lock.lock()
        let output = converter.convert(interleaved: frame, channelCount: 1)
        lock.unlock()
        if !output.isEmpty { continuation.yield(output) }
    }
}
