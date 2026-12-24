import CoreAudio
import CoreModel
import Darwin
import Foundation
import Observation
import Synchronization
import os

/// Tiếng của Nguồn trang web lên hội trường và người dự Zoom (TH.1 PR 3b, đặc tả mục 7 đường B): thu tiếng các tiến
/// trình WebKit của Hệ thống bằng process tap của Core Audio (tắt đường ra gốc để khỏi vang đôi), rồi phát thẳng ra
/// đúng thiết bị và cặp kênh của tiếng clip (Wing kênh 25 → bus ZOOM DI). Bản thử PR 0: thu được, trễ khoảng 300 ms.
///
/// Một bộ thu chung cho mọi trang (WebKit phát tiếng qua tiến trình GPU dùng chung). Trang không được phát (tắt tiếng,
/// chưa lên màn) thì tắt tiếng ngay trong trang; không trang nào được phát thì tiếng mờ tắt trong 0,3 giây.
///
/// Độ bền: thu tiếng hỏng chỉ mất tiếng trang kèm một dòng báo (``problem``); hình trang, tiếng clip, tiếng Zoom không bị
/// đụng. Thiết bị vắng thì tắt tiếng mọi trang (không lọt ra loa máy), có lại thì dựng lại.
@MainActor
@Observable
final class WebPageAudio {
    /// Câu báo khi có trang cần tiếng mà tiếng trang chưa tới được đường tiếng clip; `nil` khi ổn.
    private(set) var problem: String?

    @ObservationIgnored private var device: String?
    @ObservationIgnored private var pair = ChannelPair.firstTwo
    @ObservationIgnored private var lost = false
    @ObservationIgnored private var hosts: [WebPageHost] = []
    @ObservationIgnored private var audible: Set<InputSourceID> = []
    @ObservationIgnored private var session: TapSession?
    @ObservationIgnored private var processes: [AudioObjectID] = []
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(.audio, "WebPageAudio")

    /// Thiết bị và cặp kênh của tiếng clip (gọi cùng chỗ với `ClipAudioRoute.apply`).
    func apply(device: String?, pair: ChannelPair?) {
        self.device = device
        self.pair = pair ?? .firstTwo
        lost = false
        rebuild()
        // Thiết bị có lại: dựng bộ thu trước rồi mới mở tiếng các trang, để tiếng không lọt ra loa máy.
        applyPageMutes()
    }

    /// Thiết bị đã chọn vắng: tắt tiếng mọi trang và bỏ bộ thu (không để tiếng trang rơi ra loa máy).
    func deviceLost() {
        lost = true
        stopSession()
        applyPageMutes()
    }

    /// Các trang đang chạy và trang nào được phát tiếng (không tắt tiếng và đang lên đầu ra chính hay Cửa sổ phát).
    func update(hosts: [WebPageHost], audible: Set<InputSourceID>) {
        self.hosts = hosts
        self.audible = audible
        applyPageMutes()
        let wanted = hosts.contains { !$0.page.muted }
        if wanted {
            if scan == nil { startScanning() }
            session?.setTarget(audible.isEmpty ? 0 : 1)
        } else {
            scan?.cancel()
            scan = nil
            stopSession()
            problem = nil
        }
    }

    func stop() {
        scan?.cancel()
        scan = nil
        stopSession()
    }

    // MARK: - Trang

    private func applyPageMutes() {
        for host in hosts {
            // Chưa có bộ thu thì vẫn tắt tiếng trang không được phát: tiếng không bao giờ ra nhầm loa máy.
            host.setAudioMuted(lost || !audible.contains(host.id) || host.page.muted)
        }
    }

    // MARK: - Bộ thu

    /// Tìm lại tiến trình WebKit mỗi 2 giây: tiến trình nội dung có thể sập và mở lại, tiến trình GPU mở khi trang phát.
    private func startScanning() {
        scan = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshProcesses()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func refreshProcesses() {
        let pids = Set(hosts.compactMap(\.webProcessID))
        let found = WebKitAudioProcesses.objects(contentPIDs: pids)
        guard found != processes || (session == nil && !found.isEmpty) else { return }
        processes = found
        rebuild()
    }

    private func rebuild() {
        // Tắt tiếng trong trang trong lúc đổi bộ thu: bỏ bộ thu cũ là tiếng trang về đường ra gốc (có thể là loa máy).
        if session != nil {
            for host in hosts { host.setAudioMuted(true) }
        }
        defer { applyPageMutes() }
        stopSession()
        guard !lost, !processes.isEmpty else { return }
        let outputUID = device ?? AudioDevices.defaultOutputID().flatMap(AudioDevices.uniqueID(of:))
        guard let outputUID, let outputID = AudioDevices.deviceID(forUniqueID: outputUID) else {
            problem = String(localized: "Người dự Zoom chưa nghe được tiếng trang web: chưa thấy thiết bị ra tiếng.")
            return
        }
        let channels = AudioDevices.outputChannelCount(outputID)
        let resolved = pair.resolved(channelCount: channels)
        switch TapSession.make(processes: processes, outputUID: outputUID, pair: resolved) {
        case .success(let made):
            session = made
            made.setTarget(audible.isEmpty ? 0 : 1)
            problem = nil
            logger.info("Thu tiếng trang web: \(self.processes.count) tiến trình, cặp kênh \(resolved.first + 1)")
        case .failure(let failure):
            problem = failure.message
            logger.error("Không thu được tiếng trang web: \(failure.log, privacy: .public)")
        }
    }

    private func stopSession() {
        session?.close()
        session = nil
    }
}

/// Lỗi dựng bộ thu, kèm câu cho người dùng.
struct WebAudioFailure: Error {
    let message: String
    let log: String
}

/// Process tap + thiết bị gộp riêng tư (thiết bị ra của tiếng clip và tap), IOProc chép tiếng tap vào cặp kênh.
final class TapSession: @unchecked Sendable {
    private let tap: AudioObjectID
    private let device: AudioObjectID
    private let procID: AudioDeviceIOProcID
    private let mixer: TapMixer

    private init(tap: AudioObjectID, device: AudioObjectID, procID: AudioDeviceIOProcID, mixer: TapMixer) {
        self.tap = tap
        self.device = device
        self.procID = procID
        self.mixer = mixer
    }

    static let queue = DispatchQueue(label: "app.trinhchieu.web-audio", qos: .userInteractive)

    static func make(processes: [AudioObjectID], outputUID: String, pair: ChannelPair) -> Result<
        TapSession, WebAudioFailure
    > {
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        description.name = "TrinhChieu web"
        var tap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &tap)
        guard tapStatus == noErr else {
            return .failure(
                WebAudioFailure(
                    message: String(
                        localized:
                            "Người dự Zoom chưa nghe được tiếng trang web: Hệ thống chưa được phép thu âm thanh. Mở Cài đặt macOS › Quyền riêng tư › Ghi âm thanh hệ thống."
                    ), log: "tap \(tapStatus)"))
        }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "TrinhChieu web",
            kAudioAggregateDeviceUIDKey: ClipAudioRoute.uidPrefix + "web." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]
            ],
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        let aggregateStatus = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
        guard aggregateStatus == noErr else {
            AudioHardwareDestroyProcessTap(tap)
            return .failure(
                WebAudioFailure(
                    message: String(
                        localized: "Người dự Zoom chưa nghe được tiếng trang web: không mở được đường tiếng."),
                    log: "aggregate \(aggregateStatus)"))
        }
        let rate = Self.sampleRate(device)
        let mixer = TapMixer(pairFirst: pair.first, sampleRate: rate)
        var procID: AudioDeviceIOProcID?
        let procStatus = AudioDeviceCreateIOProcIDWithBlock(&procID, device, queue) { _, input, _, output, _ in
            mixer.render(input: input, output: output)
        }
        guard procStatus == noErr, let procID, AudioDeviceStart(device, procID) == noErr else {
            if let procID { AudioDeviceDestroyIOProcID(device, procID) }
            AudioHardwareDestroyAggregateDevice(device)
            AudioHardwareDestroyProcessTap(tap)
            return .failure(
                WebAudioFailure(
                    message: String(
                        localized: "Người dự Zoom chưa nghe được tiếng trang web: không mở được đường tiếng."),
                    log: "ioproc \(procStatus)"))
        }
        return .success(TapSession(tap: tap, device: device, procID: procID, mixer: mixer))
    }

    /// Đích âm lượng 0 hay 1; tiếng đi tới đích trong 0,3 giây.
    func setTarget(_ gain: Float) {
        mixer.setTarget(gain)
    }

    func close() {
        AudioDeviceStop(device, procID)
        AudioDeviceDestroyIOProcID(device, procID)
        AudioHardwareDestroyAggregateDevice(device)
        AudioHardwareDestroyProcessTap(tap)
    }

    private static func sampleRate(_ device: AudioObjectID) -> Double {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate)
        return status == noErr && rate > 0 ? rate : 48_000
    }
}

/// Phần chạy trên luồng tiếng: chép hai kênh cuối của đầu vào (kênh tap, sau các kênh vào của thiết bị) vào cặp kênh ra,
/// các kênh ra khác để im; âm lượng đi dần tới đích. Không cấp phát, không khoá.
final class TapMixer: @unchecked Sendable {
    private let pairFirst: Int
    private let step: Float
    private let target = Atomic<UInt32>(0)
    /// Chỉ luồng tiếng đọc, ghi.
    private var gain: Float = 0

    init(pairFirst: Int, sampleRate: Double) {
        self.pairFirst = pairFirst
        step = Float(1 / max(sampleRate * WebPageLifecycle.audioFade, 1))
    }

    func setTarget(_ value: Float) {
        target.store(min(max(value, 0), 1).bitPattern, ordering: .relaxed)
    }

    func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outputs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        let inputChannels = inputs.reduce(0) { $0 + Int($1.mNumberChannels) }
        guard inputChannels > 0,
            let left = Self.channel(inputChannels - min(2, inputChannels), in: inputs),
            let right = Self.channel(inputChannels - 1, in: inputs),
            let outLeft = Self.channel(pairFirst, in: outputs)
        else { return }
        let outRight = Self.channel(pairFirst + 1, in: outputs)
        let frames = min(left.frames, right.frames, outLeft.frames)
        let goal = Float(bitPattern: target.load(ordering: .relaxed))
        var current = gain
        for frame in 0..<frames {
            if current < goal {
                current = min(goal, current + step)
            } else if current > goal {
                current = max(goal, current - step)
            }
            outLeft.base[frame * outLeft.stride] = left.base[frame * left.stride] * current
            if let outRight, frame < outRight.frames {
                outRight.base[frame * outRight.stride] = right.base[frame * right.stride] * current
            }
        }
        gain = current
    }

    private struct Channel {
        let base: UnsafeMutablePointer<Float>
        let stride: Int
        let frames: Int
    }

    /// Kênh thứ `index` (từ 0) tính qua mọi bộ đệm, xen kẽ hay không.
    private static func channel(_ index: Int, in list: UnsafeMutableAudioBufferListPointer) -> Channel? {
        guard index >= 0 else { return nil }
        var start = 0
        for buffer in list {
            let count = Int(buffer.mNumberChannels)
            if index < start + count, count > 0, let data = buffer.mData {
                let samples = data.assumingMemoryBound(to: Float.self)
                let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * count)
                return Channel(base: samples + (index - start), stride: count, frames: frames)
            }
            start += count
        }
        return nil
    }
}

/// Tìm đối tượng tiến trình Core Audio của các tiến trình WebKit thuộc Hệ thống: tiến trình nội dung của từng trang
/// (theo PID) và tiến trình GPU của WebKit mà Hệ thống chịu trách nhiệm (không bao giờ của Safari hay app khác).
enum WebKitAudioProcesses {
    static func objects(contentPIDs: Set<pid_t>) -> [AudioObjectID] {
        let own = getpid()
        var result: [AudioObjectID] = []
        for object in processList() {
            guard let pid = pid(of: object) else { continue }
            if contentPIDs.contains(pid) {
                result.append(object)
            } else if let bundle = bundleID(of: object), bundle.hasPrefix("com.apple.WebKit"),
                responsiblePID(for: pid) == own
            {
                result.append(object)
            }
        }
        return result.sorted()
    }

    private static func processList() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return objects
    }

    private static func pid(of object: AudioObjectID) -> pid_t? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func bundleID(of object: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let value else {
            return nil
        }
        return value.takeRetainedValue() as String
    }

    /// Tiến trình chịu trách nhiệm (dịch vụ XPC của WebKit thuộc app mở nó). Lệnh của libsystem, tra có kiểm tồn tại;
    /// không có thì chỉ dùng PID tiến trình nội dung.
    private static func responsiblePID(for pid: pid_t) -> pid_t? {
        typealias Lookup = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        let lookup = unsafeBitCast(symbol, to: Lookup.self)
        let result = lookup(pid)
        return result > 0 ? result : nil
    }
}
