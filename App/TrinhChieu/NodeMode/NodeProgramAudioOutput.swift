import AVFoundation
import CoreAudio
import CoreModel
import Foundation
import NodeSync
import Synchronization
import os

/// Loa của tiếng chương trình trên máy con (TM.15 mục 6): giữ một ``NodeProgramAudioSpeaker`` trên thiết bị ra mặc định của
/// máy, hay thiết bị chọn ở "Phát ra" (`NodeModeSettings.programAudioDeviceUID`). Mở, hỏi, đóng thiết bị chạy ở hàng đợi
/// riêng có thời hạn 8 giây; luồng chính chỉ gửi việc. Rút thiết bị thì im và hỏi lại mỗi giây; đổi thiết bị mặc định
/// thì mở lại trên thiết bị mới.
@MainActor final class NodeProgramAudioOutput {
    enum State: Equatable {
        case stopped
        case opening
        case running
        case noDevice
        case failed
    }

    /// Khoá cũ của UID thiết bị ra (trước khi có ô "Phát ra"); chỉ còn dùng khi cài đặt trống.
    nonisolated static let deviceKey = "TCNodeProgramAudioDevice"
    nonisolated static let openDeadline: TimeInterval = 8
    nonisolated static let missingRetry: TimeInterval = 1

    private(set) var state = State.stopped
    private let renderer: NodeProgramAudioRenderer
    private let defaults: UserDefaults
    private let logger = Logger(.node, "ProgramAudioOutput")
    private var wanted = false
    /// Thiết bị chọn ở cửa sổ máy con; `nil` là theo khoá cũ, không có thì loa mặc định.
    private var deviceUID: String?
    private var speaker: NodeProgramAudioSpeaker?
    private var deviceQueue = NodeProgramAudioOutput.makeQueue()
    private var generation = 0
    private var openingSince: TimeInterval?
    private var retryAt: TimeInterval?
    private var policy = NodeReconnectPolicy()

    init(renderer: NodeProgramAudioRenderer, defaults: UserDefaults = .standard) {
        self.renderer = renderer
        self.defaults = defaults
    }

    nonisolated private static func makeQueue() -> DispatchQueue {
        DispatchQueue(label: "app.trinhchieu.node.program-audio.output", qos: .userInitiated)
    }

    func setWanted(_ next: Bool) {
        guard next != wanted else { return }
        wanted = next
        if next {
            policy.reset()
            open()
        } else {
            close()
            state = .stopped
        }
    }

    /// UID đang dùng; `nil` là loa mặc định.
    var chosenDevice: String? { deviceUID ?? defaults.string(forKey: Self.deviceKey) }

    /// "Phát ra": đổi thiết bị; đang phát thì đóng loa cũ (mờ xuống) rồi mở loa mới ngay ở hàng đợi riêng.
    /// `dropsLegacyKey`: người dùng vừa tự chọn, nên bỏ khoá cũ (để "Loa mặc định" thật sự là mặc định).
    func setDevice(_ uid: String?, dropsLegacyKey: Bool = false) {
        let previous = chosenDevice
        if dropsLegacyKey { defaults.removeObject(forKey: Self.deviceKey) }
        deviceUID = uid
        guard wanted, chosenDevice != previous else { return }
        logger.notice("Tiếng chương trình: đổi thiết bị phát")
        policy.reset()
        close()
        state = .opening
        open()
    }

    /// "Thử loa": phát một tiếng bíp ngắn ra thiết bị đang chọn bằng một bộ phát riêng, không đụng luồng tiếng đang phát.
    /// Chạy ở hàng đợi riêng của lần thử, nên loa kẹt không giữ luồng chính hay bộ phát. `false` khi không mở được.
    func playTestTone() async -> Bool {
        let uid = chosenDevice
        let queue = Self.makeQueue()
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: NodeProgramAudioSpeaker.beep(uid: uid))
            }
        }
    }

    /// Nhịp 1 giây.
    func tick(now: TimeInterval) {
        guard wanted else { return }
        if let since = openingSince, now - since > Self.openDeadline {
            logger.error("Tiếng chương trình: mở loa quá \(Int(Self.openDeadline), privacy: .public) giây")
            // Hàng cũ có thể đang kẹt trong Core Audio.
            deviceQueue = Self.makeQueue()
            lost(now: now)
        } else if let retryAt, now >= retryAt {
            open()
        } else if let speaker {
            check(speaker)
        }
    }

    private func open() {
        generation += 1
        retryAt = nil
        openingSince = NodeSession.now.uptime
        if state != .noDevice { state = .opening }
        let id = generation
        let uid = chosenDevice
        let renderer = renderer
        deviceQueue.async { [weak self] in
            let result = NodeProgramAudioSpeaker.open(uid: uid, renderer: renderer)
            Task { @MainActor [weak self] in
                guard let self else {
                    if case .opened(let speaker) = result { speaker.close(fade: false) }
                    return
                }
                self.opened(id, result)
            }
        }
    }

    private func opened(_ id: Int, _ result: NodeProgramAudioSpeaker.OpenResult) {
        guard id == generation, wanted else {
            if case .opened(let speaker) = result {
                deviceQueue.async { speaker.close(fade: false) }
            }
            return
        }
        openingSince = nil
        let now = NodeSession.now.uptime
        switch result {
        case .opened(let next):
            speaker = next
            renderer.setOutputLatency(next.latency)
            next.activate()
            state = .running
            let milliseconds = Int((next.latency * 1000).rounded())
            logger.notice("Tiếng chương trình: đã mở loa, trễ thiết bị \(milliseconds, privacy: .public) ms")
        case .missing:
            if state != .noDevice { logger.notice("Tiếng chương trình: không có thiết bị tiếng ra") }
            state = .noDevice
            retryAt = now + Self.missingRetry
        case .failed(let reason):
            logger.error("Tiếng chương trình: không mở được loa (\(reason, privacy: .public))")
            state = .failed
            retryAt = now + policy.nextDelay()
        }
    }

    /// Hỏi Core Audio ở hàng đợi riêng: bộ phát còn chạy, thiết bị còn cắm, thiết bị mặc định chưa đổi.
    private func check(_ speaker: NodeProgramAudioSpeaker) {
        let id = generation
        deviceQueue.async { [weak self] in
            let alive = speaker.isAlive()
            Task { @MainActor [weak self] in
                guard let self, id == self.generation, self.speaker === speaker else { return }
                if alive {
                    self.policy.reset()
                } else {
                    self.logger.notice("Tiếng chương trình: loa rút ra hay đổi thiết bị, mở lại")
                    self.lost(now: NodeSession.now.uptime)
                }
            }
        }
    }

    private func lost(now: TimeInterval) {
        close()
        state = .opening
        retryAt = now + policy.nextDelay()
    }

    private func close() {
        generation += 1
        openingSince = nil
        retryAt = nil
        guard let old = speaker else { return }
        speaker = nil
        deviceQueue.async { old.close(fade: true) }
    }
}

/// Một `AVAudioEngine` phát ``NodeProgramAudioRenderer`` ra một thiết bị. Mọi hàm (trừ ``activate()``) gọi xuống Core Audio
/// nên chỉ gọi ở hàng đợi của ``NodeProgramAudioOutput``.
final class NodeProgramAudioSpeaker: @unchecked Sendable {
    enum OpenResult: Sendable {
        case opened(NodeProgramAudioSpeaker)
        case missing
        case failed(String)
    }

    /// Chỉ loa đang được dùng mới kéo mẫu: loa của lượt mở đã bỏ phát im lặng tới khi đóng.
    private final class Gate: Sendable {
        let isOpen = Atomic<Bool>(false)
    }

    static let sampleRate: Double = 48_000

    /// Giây từ lúc thiết bị nhận mẫu tới lúc ra loa.
    let latency: TimeInterval
    private let engine: AVAudioEngine
    private let device: AudioDeviceID
    /// UID chọn riêng; `nil` là theo thiết bị mặc định.
    private let uid: String?
    private let gate: Gate
    private let renderer: NodeProgramAudioRenderer

    private init(
        engine: AVAudioEngine, device: AudioDeviceID, uid: String?, latency: TimeInterval, gate: Gate,
        renderer: NodeProgramAudioRenderer
    ) {
        self.engine = engine
        self.device = device
        self.uid = uid
        self.latency = latency
        self.gate = gate
        self.renderer = renderer
    }

    static func open(uid: String?, renderer: NodeProgramAudioRenderer) -> OpenResult {
        let gate = Gate()
        switch start(uid: uid, node: { makeSource(format: $0, renderer: renderer, gate: gate) }) {
        case .missing: return .missing
        case .failed(let reason): return .failed(reason)
        case .started(let engine, let device):
            return .opened(
                NodeProgramAudioSpeaker(
                    engine: engine, device: device, uid: uid, latency: engine.outputNode.presentationLatency,
                    gate: gate, renderer: renderer))
        }
    }

    private enum StartResult {
        case started(AVAudioEngine, AudioDeviceID)
        case missing
        case failed(String)
    }

    /// Mở một bộ phát trên thiết bị `uid` (`nil`: mặc định) với nút nguồn `node`.
    private static func start(uid: String?, node: (AVAudioFormat) -> AVAudioSourceNode) -> StartResult {
        let found: AudioDeviceID?
        if let uid {
            found = AudioDevices.deviceID(forUniqueID: uid)
        } else {
            found = AudioDevices.defaultOutputID()
        }
        guard let device = found, AudioDevices.outputChannelCount(device) > 0 else {
            return .missing
        }
        let engine = AVAudioEngine()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
            let unit = engine.outputNode.audioUnit
        else {
            return .failed(String(localized: "không có bộ phát của hệ thống"))
        }
        var value = device
        let status = AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &value,
            UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else {
            return .failed(UIText.s("không chọn được thiết bị (%@)", "\(status)"))
        }
        let source = node(format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            engine.stop()
            return .failed(String(describing: error))
        }
        return .started(engine, device)
    }

    /// Mẫu của tiếng bíp thử và chỗ đang phát tới.
    private final class Beep: Sendable {
        let samples = NodeTestTone.beep(sampleRate: NodeProgramAudioSpeaker.sampleRate)
        let position = Atomic<Int>(0)
    }

    /// Phát một tiếng bíp ngắn ra thiết bị rồi đóng. Chặn hàng đợi gọi nó khoảng một giây: chỉ gọi ở hàng đợi riêng.
    static func beep(uid: String?) -> Bool {
        let beep = Beep()
        guard case .started(let engine, _) = start(uid: uid, node: { makeBeepSource(format: $0, beep: beep) })
        else { return false }
        let length = Double(beep.samples.count) / sampleRate
        Thread.sleep(forTimeInterval: length + min(max(engine.outputNode.presentationLatency, 0), 1) + 0.15)
        engine.stop()
        return beep.position.load(ordering: .relaxed) > 0
    }

    /// Khối chạy trên luồng thời gian thực: chỉ đọc mẫu dựng sẵn, không cấp phát, không khoá.
    nonisolated private static func makeBeepSource(format: AVAudioFormat, beep: Beep) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { @Sendable _, _, frameCount, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            let frames = Int(frameCount)
            guard list.count >= 2, let left = list[0].mData?.assumingMemoryBound(to: Float.self),
                let right = list[1].mData?.assumingMemoryBound(to: Float.self)
            else { return noErr }
            let from = beep.position.load(ordering: .relaxed)
            beep.samples.withUnsafeBufferPointer { samples in
                for frame in 0..<frames {
                    let value = from + frame < samples.count ? samples[from + frame] : 0
                    left[frame] = value
                    right[frame] = value
                }
            }
            beep.position.store(min(from + frames, beep.samples.count), ordering: .relaxed)
            return noErr
        }
    }

    func activate() {
        gate.isOpen.store(true, ordering: .releasing)
    }

    func isAlive() -> Bool {
        guard engine.isRunning else { return false }
        if let uid {
            return AudioDevices.deviceID(forUniqueID: uid) == device
        }
        return AudioDevices.defaultOutputID() == device
    }

    /// `fade`: chờ một chút cho phần mờ xuống ra loa (hàng đợi riêng nên không giữ ai).
    func close(fade: Bool) {
        if fade, engine.isRunning {
            Thread.sleep(forTimeInterval: 0.06)
        }
        gate.isOpen.store(false, ordering: .releasing)
        engine.stop()
        if fade { renderer.outputStopped() }
    }

    /// Khối chạy trên luồng thời gian thực của Core Audio: dựng ngoài MainActor, không cấp phát, không khoá.
    nonisolated private static func makeSource(
        format: AVAudioFormat, renderer: NodeProgramAudioRenderer, gate: Gate
    ) -> AVAudioSourceNode {
        let secondsPerTick = AVAudioTime.seconds(forHostTime: 1_000_000_000) / 1_000_000_000
        return AVAudioSourceNode(format: format) { @Sendable _, timestamp, frameCount, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            let frames = Int(frameCount)
            guard list.count >= 2, let left = list[0].mData?.assumingMemoryBound(to: Float.self),
                let right = list[1].mData?.assumingMemoryBound(to: Float.self)
            else { return noErr }
            guard gate.isOpen.load(ordering: .acquiring) else {
                left.update(repeating: 0, count: frames)
                right.update(repeating: 0, count: frames)
                return noErr
            }
            let ticks =
                timestamp.pointee.mFlags.contains(.hostTimeValid)
                ? timestamp.pointee.mHostTime : mach_absolute_time()
            renderer.render(left: left, right: right, frames: frames, now: Double(ticks) * secondsPerTick)
            return noErr
        }
    }
}
