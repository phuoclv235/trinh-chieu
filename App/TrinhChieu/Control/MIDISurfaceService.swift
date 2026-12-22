import ControlLink
import CoreModel
import Foundation
import os

/// Cần gạt và đèn nút của bàn MIDI (TL.13 PR 2, đặc tả `plans/den/TL.13-cau-grandma2-va-ban-midi.md` mục 5, 6).
///
/// - Cần gạt (`AppSettings.midiFaders`): CC vào qua ``MIDIInputService`` → bắt kịp mềm (``MIDIFaderPickup``) → cần tổng
///   Đèn, hay fader executor grandMA2 (tối đa 20 lệnh mỗi giây, ``GrandMA2FaderThrottle``, giữ giá trị cuối).
/// - Đèn nút (`AppSettings.midiPadFeedback`, mặc định tắt): mỗi ``padInterval`` giây so trạng thái Cảnh đèn với lần gửi
///   trước, chỉ gửi nút đổi (``MIDIPadFeedbackPlanner``). Bàn cắm lại thì gửi đủ. Tắt cài đặt thì tắt hết đèn một lần.
///
/// Độ bền: không đọc ghi đĩa; gửi MIDI ra chạy ở nền; lỗi chỉ ghi nhật ký `remote`.
@MainActor
final class MIDISurfaceService {
    static let padInterval: Duration = .milliseconds(250)

    private let logger = Logger(.remote, "MIDISurface")
    private weak var environment: AppEnvironment?
    private var pickups: [UUID: MIDIFaderPickup] = [:]
    /// Mức đã gửi tới fader executor MA2 (0...1), theo cần.
    private var ma2Levels: [UUID: Double] = [:]
    private var throttles: [UUID: GrandMA2FaderThrottle] = [:]
    private var flushes: [UUID: Task<Void, Never>] = [:]
    /// Mức cần tổng do cần gạt đặt lần cuối: khác mức hiện tại là có nơi khác vừa đổi, cần phải bắt kịp lại.
    private var lastMaster: Double?
    /// Đèn nút đã gửi, theo bàn.
    private var sentPads: [String: [MIDIPadFeedbackPlanner.Pad: MIDIPadState]] = [:]
    private var padTask: Task<Void, Never>?
    private var connected: [String] = []

    nonisolated init() {}

    func start(_ environment: AppEnvironment) {
        self.environment = environment
        guard padTask == nil else { return }
        padTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshPads()
                try? await Task.sleep(for: Self.padInterval)
            }
        }
    }

    func stop() {
        padTask?.cancel()
        padTask = nil
        for task in flushes.values { task.cancel() }
        flushes = [:]
    }

    /// Danh sách bàn đang cắm đổi: bàn vừa cắm lại thì quên trạng thái cần và đèn để gửi đủ.
    func devicesChanged(_ names: [String]) {
        let added = Set(names).subtracting(connected)
        connected = names
        guard !added.isEmpty, let faders = environment?.settings.value.midiFaders else { return }
        for binding in faders where binding.trigger.device.map({ name in added.contains(name) }) ?? true {
            pickups[binding.id]?.reset()
        }
        for name in added { sentPads[name] = nil }
    }

    // MARK: - Cần gạt

    func receive(_ changes: [MIDIControlChange]) {
        guard let environment else { return }
        let faders = environment.settings.value.midiFaders
        guard !faders.isEmpty else { return }
        for change in changes {
            let message = change.trigger
            for binding in faders where binding.matches(message) {
                apply(change.value, to: binding, environment: environment)
            }
        }
    }

    private func apply(_ value: UInt8, to binding: MIDIFaderBinding, environment: AppEnvironment) {
        var pickup = pickups[binding.id] ?? MIDIFaderPickup()
        defer { pickups[binding.id] = pickup }
        switch binding.target {
        case .lightingGrandMaster:
            guard let current = environment.lighting.grandMasterLevel else { return }
            if let lastMaster, abs(lastMaster - current) > 0.01 { pickup.externalChange() }
            guard let level = pickup.receive(value: value, current: current) else {
                lastMaster = current
                return
            }
            environment.lighting.setGrandMaster(level)
            lastMaster = level
        case .grandMA2Fader(let device, let executor):
            // Chưa biết mức trên MA2 thì coi như cần đang ở đúng mức (bắt ngay).
            let current = ma2Levels[binding.id] ?? Double(value) / 127
            guard let level = pickup.receive(value: value, current: current) else { return }
            ma2Levels[binding.id] = level
            let command = GrandMA2Command.fader(executor, percent: level * 100)
            var throttle = throttles[binding.id] ?? GrandMA2FaderThrottle()
            let now = ProcessInfo.processInfo.systemUptime
            if let ready = throttle.offer(command, now: now) {
                _ = environment.devices.send(.grandMA2(ready), to: device)
            } else {
                scheduleFlush(binding.id, device: device)
            }
            throttles[binding.id] = throttle
        }
    }

    /// Giá trị cuối của cần đang bị nén: gửi sau 1/20 giây để fader MA2 dừng đúng chỗ tay dừng.
    private func scheduleFlush(_ id: UUID, device: UUID) {
        guard flushes[id] == nil else { return }
        flushes[id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(1000 / GrandMA2FaderThrottle.maxPerSecond)))
            guard let self, !Task.isCancelled else { return }
            flushes[id] = nil
            var throttle = throttles[id] ?? GrandMA2FaderThrottle()
            let command = throttle.tick(now: ProcessInfo.processInfo.systemUptime)
            throttles[id] = throttle
            if let command {
                _ = environment?.devices.send(.grandMA2(command), to: device)
            } else if throttle.pending != nil {
                scheduleFlush(id, device: device)
            }
        }
    }

    // MARK: - Đèn nút

    private func refreshPads() {
        guard let environment else { return }
        let settings = environment.settings.value.midiPadFeedback
        guard settings.isEnabled else {
            turnOffAll()
            return
        }
        let snapshot = environment.lighting.padSnapshot
        let bindings = environment.settings.value.effectiveKeyBindings
        let targets = settings.device.map { [$0] } ?? connected
        var outgoing: [(String, [MIDIOutMessage])] = []
        for device in targets
        where connected.contains(where: { $0.caseInsensitiveCompare(device) == .orderedSame }) {
            var states: [MIDIPadFeedbackPlanner.Pad: MIDIPadState] = [:]
            for (pad, action) in MIDIPadFeedbackPlanner.pads(of: bindings, device: device) {
                guard case .lightScene(let index) = action else { continue }
                states[pad] = MIDIPadState.lightScene(
                    index: index, sceneIDs: snapshot?.order ?? [], lit: snapshot?.lit ?? [],
                    enabled: snapshot != nil)
            }
            let messages = MIDIPadFeedbackPlanner.plan(
                states: states, previous: sentPads[device], profile: settings.profile)
            sentPads[device] = states
            if !messages.isEmpty { outgoing.append((device, messages)) }
        }
        send(outgoing)
    }

    /// Cài đặt vừa tắt: tắt đèn mọi nút đã bật một lần rồi quên.
    private func turnOffAll() {
        guard !sentPads.isEmpty, let environment else { return }
        let profile = environment.settings.value.midiPadFeedback.profile
        let outgoing = sentPads.map { device, previous in
            (device, MIDIPadFeedbackPlanner.plan(states: [:], previous: previous, profile: profile))
        }
        sentPads = [:]
        send(outgoing.filter { !$0.1.isEmpty })
    }

    private func send(_ outgoing: [(String, [MIDIOutMessage])]) {
        guard !outgoing.isEmpty else { return }
        let logger = self.logger
        Task.detached(priority: .utility) {
            for (device, messages) in outgoing {
                for message in messages {
                    if case .failed(let reason, _) = MIDIOutput.shared.send(message.bytes, to: device) {
                        logger.info("Không gửi được đèn nút MIDI: \(reason, privacy: .public)")
                        break
                    }
                }
            }
        }
    }
}
