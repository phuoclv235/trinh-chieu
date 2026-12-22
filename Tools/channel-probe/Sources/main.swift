// TK.1 PR 0: bản thử chọn đường cho tiếng clip theo cặp kênh. Không vào sản phẩm.
//
// Câu hỏi: `AVPlayer` phát ra một thiết bị gộp riêng tư (private aggregate) có tuân theo "kênh stereo ưa dùng"
// (`kAudioDevicePropertyPreferredChannelsForStereo`) của thiết bị gộp đó không?
//
// Cách đo không cần nghe: thiết bị gộp gồm một thiết bị bất kỳ (A, 2 kênh) và BlackHole 2ch (B). BlackHole đưa
// tiếng ra trở lại thành tiếng vào, nên đọc mức tiếng vào của BlackHole là biết tiếng có rơi vào cặp kênh của nó.
// Thứ tự trong thiết bị gộp: A là kênh 1–2, BlackHole là kênh 3–4.
//   - cặp 3–4: BlackHole phải có tiếng.   - cặp 1–2: BlackHole phải im.
// Đạt điều (1) khi cả hai đúng. Điều (2): đổi cặp khi đang phát mà thời gian phát vẫn chạy.
// Điều (3): huỷ rồi dựng lại thiết bị gộp (giả rút cắm), gán lại cho bộ phát, tiếng về trong 3 giây.
// Điều (4): thiết bị gộp không hiện ở `system_profiler`; `--hold` giữ tiến trình để thử `kill -9` từ ngoài.
//
// Dựng: `Tools/channel-probe/build.sh`. Chạy: `./channel-probe [--other "Tên thiết bị A"] [--hold]`.

import AVFoundation
import CoreAudio
import Foundation

setvbuf(stdout, nil, _IONBF, 0)

/// Chờ mà vẫn chạy vòng sự kiện của luồng chính (AVPlayer cần nó để nạp tệp và báo trạng thái).
func wait(_ seconds: Double) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

let arguments = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}
let otherName = option("--other") ?? "LCD"
let hold = arguments.contains("--hold")
let aggregateUID = "app.trinhchieu.channel-probe.aggregate"
let aggregateName = "TrinhChieu Probe Aggregate"

// MARK: - Core Audio

func devices() -> [AudioObjectID] {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr
    else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr
    else { return [] }
    return ids
}

func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var address = AudioObjectPropertyAddress(
        mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
    return value.takeRetainedValue() as String
}

func channelCount(_ id: AudioObjectID, scope: AudioObjectPropertyScope) -> Int {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyStreamConfiguration, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
    let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
    defer { raw.deallocate() }
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
    let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
    return list.reduce(0) { $0 + Int($1.mNumberChannels) }
}

func find(_ predicate: (String) -> Bool) -> (id: AudioObjectID, uid: String, name: String)? {
    for id in devices() {
        guard let name = string(id, kAudioObjectPropertyName), let uid = string(id, kAudioDevicePropertyDeviceUID)
        else { continue }
        if predicate(name) { return (id, uid, name) }
    }
    return nil
}

func deviceID(uid: String) -> AudioObjectID? {
    devices().first { string($0, kAudioDevicePropertyDeviceUID) == uid }
}

func createAggregate(subdevices: [String], clock: String) -> AudioObjectID? {
    let description: [String: Any] = [
        kAudioAggregateDeviceUIDKey: aggregateUID,
        kAudioAggregateDeviceNameKey: aggregateName,
        kAudioAggregateDeviceIsPrivateKey: 1,
        kAudioAggregateDeviceIsStackedKey: 0,
        kAudioAggregateDeviceMainSubDeviceKey: clock,
        kAudioAggregateDeviceSubDeviceListKey: subdevices.map { uid -> [String: Any] in
            [kAudioSubDeviceUIDKey: uid, kAudioSubDeviceDriftCompensationKey: uid == clock ? 0 : 1]
        },
    ]
    var id = AudioObjectID(0)
    let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &id)
    guard status == noErr else {
        print("  ! Không dựng được thiết bị gộp: \(status)")
        return nil
    }
    // Thiết bị gộp cần một nhịp để sẵn sàng.
    wait(0.5)
    return id
}

func destroyAggregate(_ id: AudioObjectID) {
    let status = AudioHardwareDestroyAggregateDevice(id)
    if status != noErr { print("  ! Huỷ thiết bị gộp lỗi \(status)") }
}

/// `first`, `second` đánh số từ 1 như Core Audio.
@discardableResult
func setStereoPair(_ id: AudioObjectID, _ first: UInt32, _ second: UInt32) -> OSStatus {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyPreferredChannelsForStereo, mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)
    var pair: [UInt32] = [first, second]
    let status = AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size * 2), &pair)
    var settable: DarwinBoolean = false
    AudioObjectIsPropertySettable(id, &address, &settable)
    var readBack: [UInt32] = [0, 0]
    var size = UInt32(MemoryLayout<UInt32>.size * 2)
    AudioObjectGetPropertyData(id, &address, 0, nil, &size, &readBack)
    print("  Đặt cặp \(first)–\(second): status \(status), settable \(settable.boolValue), đọc lại \(readBack)")
    return status
}

// MARK: - Tệp tiếng thử: 440 Hz, -20 dBFS, 60 giây, stereo

func makeTone() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("channel-probe-tone.caf")
    try? FileManager.default.removeItem(at: url)
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let frames = AVAudioFrameCount(48_000)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
    buffer.frameLength = frames
    for frame in 0..<Int(frames) {
        let sample = Float(0.1 * sin(2 * Double.pi * 440 * Double(frame) / 48_000))
        buffer.floatChannelData![0][frame] = sample
        buffer.floatChannelData![1][frame] = sample
    }
    for _ in 0..<60 { try file.write(from: buffer) }
    return url
}

// MARK: - Đo mức tiếng vào của BlackHole

final class Meter: @unchecked Sendable {
    private let lock = NSLock()
    private var peak: [Float] = [0, 0]
    let engine = AVAudioEngine()

    func start(inputDevice: AudioObjectID) throws {
        let unit = engine.inputNode.audioUnit!
        var device = inputDevice
        let status = AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device,
            UInt32(MemoryLayout<AudioObjectID>.size))
        if status != noErr { print("  ! Không gắn được tiếng vào BlackHole: \(status)") }
        let format = engine.inputNode.outputFormat(forBus: 0)
        engine.inputNode.installTap(onBus: 0, bufferSize: 4_096, format: format) { [weak self] buffer, _ in
            guard let self, let data = buffer.floatChannelData else { return }
            var local: [Float] = [0, 0]
            for channel in 0..<min(2, Int(buffer.format.channelCount)) {
                for frame in 0..<Int(buffer.frameLength) { local[channel] = max(local[channel], abs(data[channel][frame])) }
            }
            self.lock.lock()
            self.peak = zip(self.peak, local).map { max($0, $1) }
            self.lock.unlock()
        }
        try engine.start()
    }

    /// Đỉnh từng kênh trong `seconds` giây tới, tính bằng dBFS.
    func measure(_ seconds: Double) -> [Double] {
        lock.lock()
        peak = [0, 0]
        lock.unlock()
        wait(seconds)
        lock.lock()
        defer { lock.unlock() }
        return peak.map { $0 <= 0 ? -120 : (20 * log10(Double($0))).rounded() }
    }
}

func loud(_ levels: [Double]) -> Bool { levels.contains { $0 > -40 } }
func silent(_ levels: [Double]) -> Bool { levels.allSatisfy { $0 < -60 } }

// MARK: - Chạy

print("TK.1 PR 0 · bản thử thiết bị gộp riêng tư")
print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
for id in devices() {
    let name = string(id, kAudioObjectPropertyName) ?? "?"
    print("  thiết bị: \(name) · vào \(channelCount(id, scope: kAudioDevicePropertyScopeInput)) · ra \(channelCount(id, scope: kAudioDevicePropertyScopeOutput))")
}
guard let blackHole = find({ $0.localizedCaseInsensitiveContains("BlackHole") }) else {
    print("KHÔNG THỬ ĐƯỢC: thiếu BlackHole.")
    exit(2)
}
guard let other = find({ $0.localizedCaseInsensitiveContains(otherName) && !$0.contains("BlackHole") }),
    channelCount(other.id, scope: kAudioDevicePropertyScopeOutput) >= 2
else {
    print("KHÔNG THỬ ĐƯỢC: không thấy thiết bị ra 2 kênh tên chứa \"\(otherName)\". Dùng --other.")
    exit(2)
}
print("Thiết bị gộp: [\(other.name)] kênh 1–2 + [\(blackHole.name)] kênh 3–4, đồng hồ theo BlackHole")

guard var aggregate = createAggregate(subdevices: [other.uid, blackHole.uid], clock: blackHole.uid) else { exit(1) }
print("  thiết bị gộp \(aggregate), ra \(channelCount(aggregate, scope: kAudioDevicePropertyScopeOutput)) kênh")

let meter = Meter()
do { try meter.start(inputDevice: blackHole.id) } catch {
    print("KHÔNG THỬ ĐƯỢC: không mở được tiếng vào BlackHole (\(error)). Cần quyền Micro cho tiến trình chạy lệnh.")
    destroyAggregate(aggregate)
    exit(1)
}
print("Lặng trước khi phát (đo nền): \(meter.measure(1))")

let tone = try makeTone()
print("Quyền Micro: \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue) (3 = đã cho, 0 = chưa hỏi)")
let player = AVPlayer(url: tone)
player.audioOutputDeviceUniqueID = aggregateUID
setStereoPair(aggregate, 3, 4)
player.play()
for _ in 0..<50 where player.currentItem?.status != .readyToPlay { wait(0.1) }
print("  bộ phát: status \(player.currentItem?.status.rawValue ?? -1) (1 = sẵn sàng), lỗi \(String(describing: player.currentItem?.error))")
wait(1.5)

var results: [String: Bool] = [:]

print("\n[1a] Cặp 3–4 (BlackHole): mong có tiếng")
let a = meter.measure(2)
print("  BlackHole: \(a) dBFS → \(loud(a) ? "CÓ TIẾNG" : "IM")")

print("[1b] Đổi sang cặp 1–2 khi đang phát: mong BlackHole im")
let before = player.currentTime().seconds
setStereoPair(aggregate, 1, 2)
wait(0.5)
let b = meter.measure(2)
let after = player.currentTime().seconds
print("  BlackHole: \(b) dBFS → \(loud(b) ? "CÓ TIẾNG" : "IM")")
print("  thời gian phát \(String(format: "%.2f", before)) → \(String(format: "%.2f", after)), rate \(player.rate)")
results["1 đúng cặp kênh"] = loud(a) && silent(b)
results["2 đổi cặp khi phát không đứng"] = after - before > 2

print("[1c] Về lại 3–4: mong có tiếng")
setStereoPair(aggregate, 3, 4)
wait(0.5)
let c = meter.measure(2)
print("  BlackHole: \(c) dBFS → \(loud(c) ? "CÓ TIẾNG" : "IM")")
if !loud(c) { results["1 đúng cặp kênh"] = false }

print("\n[1d] Đối chứng: bộ phát gắn thẳng BlackHole (không qua thiết bị gộp)")
player.audioOutputDeviceUniqueID = blackHole.uid
wait(0.8)
print("  BlackHole: \(meter.measure(1.5)) dBFS")
player.audioOutputDeviceUniqueID = aggregateUID
wait(0.8)

print("\n[3] Giả rút cắm: huỷ thiết bị gộp, dựng lại cùng UID, gán lại bộ phát")
destroyAggregate(aggregate)
wait(1)
let duringGone = player.currentTime().seconds
print("  khi vắng: rate \(player.rate), lỗi \(String(describing: player.currentItem?.error)), BlackHole \(meter.measure(1))")
let rebuiltAt = Date()
guard let rebuilt = createAggregate(subdevices: [other.uid, blackHole.uid], clock: blackHole.uid) else { exit(1) }
aggregate = rebuilt
setStereoPair(aggregate, 3, 4)
player.audioOutputDeviceUniqueID = aggregateUID
if player.rate == 0 { player.play() }
var recovered: Double?
for _ in 0..<6 {
    let level = meter.measure(0.5)
    if loud(level) {
        recovered = Date().timeIntervalSince(rebuiltAt)
        break
    }
}
let afterRebuild = player.currentTime().seconds
print("  tiếng về sau \(recovered.map { String(format: "%.1f s", $0) } ?? "không về trong 3 s"), thời gian phát \(String(format: "%.2f", duringGone)) → \(String(format: "%.2f", afterRebuild)), item status \(player.currentItem?.status.rawValue ?? -1)")
results["3 dựng lại thiết bị gộp, tiếng về trong 3 s"] = (recovered ?? 99) <= 3 && player.currentItem?.status == .readyToPlay

print("\n[3b] Cách app sẽ làm: chuyển bộ phát về loa hệ thống TRƯỚC khi huỷ, dựng lại rồi gán lại")
// Item ở [3] đã hỏng: thay item mới, tua về chỗ cũ, để [3b] bắt đầu từ bộ phát lành.
let resumeAt = player.currentTime()
player.replaceCurrentItem(with: AVPlayerItem(url: tone))
for _ in 0..<50 where player.currentItem?.status != .readyToPlay { wait(0.1) }
player.seek(to: resumeAt)
player.play()
wait(1)
print("  item mới: status \(player.currentItem?.status.rawValue ?? -1), BlackHole \(meter.measure(1))")
// Không dùng nil: trên máy thử, loa mặc định là BlackHole nên phép đo sẽ đạt giả. Dùng thiết bị A (không phải BlackHole).
player.audioOutputDeviceUniqueID = other.uid
wait(0.3)
destroyAggregate(aggregate)
wait(1)
let gone3b = player.currentTime().seconds
print("  khi vắng (đang ra \(other.name)): BlackHole \(meter.measure(1)), status \(player.currentItem?.status.rawValue ?? -1), lỗi \(String(describing: player.currentItem?.error))")
let rebuilt3bAt = Date()
guard let rebuilt3b = createAggregate(subdevices: [other.uid, blackHole.uid], clock: blackHole.uid) else { exit(1) }
aggregate = rebuilt3b
setStereoPair(aggregate, 3, 4)
player.audioOutputDeviceUniqueID = aggregateUID
var recovered3b: Double?
for _ in 0..<6 {
    if loud(meter.measure(0.5)) {
        recovered3b = Date().timeIntervalSince(rebuilt3bAt)
        break
    }
}
let after3b = player.currentTime().seconds
print("  tiếng về sau \(recovered3b.map { String(format: "%.1f s", $0) } ?? "không về trong 3 s"), thời gian phát \(String(format: "%.2f", gone3b)) → \(String(format: "%.2f", after3b)), status \(player.currentItem?.status.rawValue ?? -1)")
results["3b về loa hệ thống trước khi huỷ, tiếng về trong 3 s"] =
    (recovered3b ?? 99) <= 3 && player.currentItem?.status == .readyToPlay && after3b > gone3b

print("\n[4] Thiết bị gộp có hiện với ứng dụng khác không (system_profiler)")
let profiler = Process()
profiler.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
profiler.arguments = ["SPAudioDataType"]
let pipe = Pipe()
profiler.standardOutput = pipe
try profiler.run()
let listing = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
profiler.waitUntilExit()
let visible = listing.contains(aggregateName)
print("  \(visible ? "CÓ hiện" : "không hiện") trong system_profiler")
results["4a thiết bị gộp không hiện với ứng dụng khác"] = !visible

print("\n=== KẾT QUẢ ===")
for (key, value) in results.sorted(by: { $0.key < $1.key }) { print("  \(value ? "ĐẠT " : "KHÔNG") · \(key)") }
print("  (5) trễ hình tiếng và 4b kill -9: thử riêng")

if hold {
    print("\n--hold: giữ tiến trình, PID \(ProcessInfo.processInfo.processIdentifier). Thử kill -9 rồi xem system_profiler.")
    while true { wait(1) }
}
player.pause()
destroyAggregate(aggregate)
