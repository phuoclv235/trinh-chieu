import CoreAudio
import CoreModel
import Foundation

/// Một thiết bị Core Audio có đầu ra (loa, giao diện âm thanh, HDMI).
struct AudioOutputDevice: Identifiable, Hashable, Sendable {
    /// `kAudioDevicePropertyDeviceUID`, ổn định giữa các lần cắm; truyền cho `AVPlayer.audioOutputDeviceUniqueID`.
    let uniqueID: String
    let name: String
    /// Tổng số kênh ra (Wing qua USB có tới 48 kênh); 0 khi không đọc được.
    var channelCount: Int = 0

    var id: String { uniqueID }
}

/// Một thiết bị Core Audio có đầu vào (micrô, bàn trộn qua USB), cho phiên dịch chọn nguồn tiếng.
struct AudioInputDevice: Identifiable, Hashable, Sendable {
    let uniqueID: String
    let name: String
    /// Tổng số kênh vào (Wing qua USB có tới 48 kênh).
    let channelCount: Int
    /// Tên từng kênh nếu thiết bị có khai (chỉ số từ 0); chuỗi rỗng khi không có tên.
    let channelNames: [String]

    var id: String { uniqueID }

    /// Nhãn kênh `index` (từ 0) cho danh sách chọn: "Kênh 3" hoặc "Kênh 3 · Lời nói".
    func channelTitle(_ index: Int) -> String {
        let name = index < channelNames.count ? channelNames[index] : ""
        return name.isEmpty ? UIText.s("Kênh %@", "\(index + 1)") : UIText.s("Kênh %@ · %@", "\(index + 1)", "\(name)")
    }
}

enum AudioDevices {
    /// Các thiết bị có ít nhất một kênh vào, theo tên.
    static func inputs() -> [AudioInputDevice] {
        allDeviceIDs()
            .compactMap { id -> AudioInputDevice? in
                let count = inputChannelCount(id)
                guard count > 0, let uid = string(id, kAudioDevicePropertyDeviceUID),
                    let name = string(id, kAudioObjectPropertyName)
                else { return nil }
                let names = (0..<min(count, 64)).map { channelName(id, element: UInt32($0 + 1)) ?? "" }
                return AudioInputDevice(uniqueID: uid, name: name, channelCount: count, channelNames: names)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Mã thiết bị đang cắm có `uniqueID`; `nil` khi đang rút.
    static func deviceID(forUniqueID uniqueID: String) -> AudioDeviceID? {
        allDeviceIDs().first { string($0, kAudioDevicePropertyDeviceUID) == uniqueID }
    }

    /// Thiết bị ra mặc định của hệ thống.
    static func defaultOutputID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    /// Thiết bị vào mặc định của hệ thống.
    static func defaultInputID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    /// `uniqueID` của một thiết bị.
    static func uniqueID(of id: AudioDeviceID) -> String? {
        string(id, kAudioDevicePropertyDeviceUID)
    }

    /// Tên hiển thị của một thiết bị.
    static func name(of id: AudioDeviceID) -> String? {
        string(id, kAudioObjectPropertyName)
    }

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    /// Tổng số kênh ra của một thiết bị.
    static func outputChannelCount(_ id: AudioDeviceID) -> Int {
        channelCount(id, scope: kAudioObjectPropertyScopeOutput)
    }

    private static func inputChannelCount(_ id: AudioDeviceID) -> Int {
        channelCount(id, scope: kAudioObjectPropertyScopeInput)
    }

    /// Tổng số kênh của các luồng (`kAudioDevicePropertyStreamConfiguration`) ở phạm vi vào hoặc ra.
    private static func channelCount(_ id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    /// Tên kênh vào `element` (từ 1) nếu thiết bị có khai.
    private static func channelName(_ id: AudioDeviceID, element: UInt32) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyElementName,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: element
        )
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        let text = (value.takeRetainedValue() as String).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    /// Các thiết bị có ít nhất một luồng ra, theo tên.
    static func outputs() -> [AudioOutputDevice] {
        allDeviceIDs()
            .filter(hasOutput)
            .compactMap { id in
                guard let uid = string(id, kAudioDevicePropertyDeviceUID),
                    let name = string(id, kAudioObjectPropertyName),
                    // Thiết bị gộp riêng của tiếng clip (TK.1) không phải lựa chọn của bạn.
                    !uid.hasPrefix(ClipAudioRoute.uidPrefix)
                else { return nil }
                return AudioOutputDevice(uniqueID: uid, name: name, channelCount: outputChannelCount(id))
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
