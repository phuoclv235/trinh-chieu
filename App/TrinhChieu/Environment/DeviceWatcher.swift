import CoreAudio
import Foundation
import os

/// Chỗ duy nhất nghe cắm, rút thiết bị âm thanh (TR.6 PR 2, `plans/do-ben/README.md` quy tắc 0b).
///
/// Core Audio báo `kAudioHardwarePropertyDevices` nhiều lần liên tiếp khi cắm một thiết bị (Wing qua USB khai cả
/// đầu vào lẫn đầu ra, bộ chia HDMI khai lần lượt từng cổng): gộp các báo trong `debounce` rồi mới gọi
/// `onAudioDevicesChanged` một lần, trên luồng chính. Hẹn giờ bằng GCD, không chặn gì.
///
/// Màn hình vẫn do `OutputRouter` nghe (`didChangeScreenParametersNotification`, gắn lại theo UUID màn qua
/// `OutputPlanner`), vì đường đó đã chạy ổn và đã có tính lại sau 1 giây cho bộ chuyển chậm.
@MainActor final class DeviceWatcher {
    /// Khoảng gộp các báo dồn dập.
    static let debounce: DispatchTimeInterval = .milliseconds(500)

    /// Gọi trên luồng chính, một lần sau mỗi đợt thay đổi.
    var onAudioDevicesChanged: () -> Void = {}

    private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "DeviceWatcher")
    private var listener: AudioObjectPropertyListenerBlock?
    private var pending: DispatchWorkItem?

    /// Bắt đầu nghe; gọi lại không đăng ký thêm.
    func start() {
        guard listener == nil else { return }
        let block = Self.makeListener { [weak self] in
            // Đăng ký trên hàng đợi chính nên lời gọi đã ở luồng chính.
            MainActor.assumeIsolated { self?.schedule() }
        }
        var address = Self.devicesAddress
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
        if status == noErr {
            listener = block
        } else {
            logger.error("Không nghe được thay đổi thiết bị âm thanh: \(status, privacy: .public)")
        }
    }

    func stop() {
        pending?.cancel()
        pending = nil
        guard let listener else { return }
        var address = Self.devicesAddress
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, listener)
        self.listener = nil
    }

    /// Hẹn gọi sau `debounce`; báo mới tới trước hạn thì hẹn lại từ đầu.
    private func schedule() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.fire() }
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounce, execute: item)
    }

    private func fire() {
        pending = nil
        onAudioDevicesChanged()
    }

    /// Khối nghe dựng ngoài luồng chính để không mang cách ly `MainActor` vào hàm C.
    nonisolated private static func makeListener(
        _ onChange: @escaping @Sendable () -> Void
    ) -> AudioObjectPropertyListenerBlock {
        { _, _ in onChange() }
    }

    private static var devicesAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }
}

/// Giữ vai của thiết bị âm thanh đã chọn (TR.6 PR 2, bảng 3.2).
///
/// - Thiết bị đã chọn vắng: **không** để tiếng rơi về loa máy (nhạc bật ra loa MacBook giữa hội trường là sự cố); gọi
///   `onLost` để tắt tiếng video, tạm dừng lớp Âm thanh và báo cảnh báo.
/// - Thiết bị có lại (theo `uniqueID`, không theo thứ tự cắm): gọi `onRegained` để gắn lại đúng thiết bị và mở tiếng.
/// - Chọn "theo hệ thống" (`nil`): luôn theo loa hệ thống, không bao giờ im lặng.
///
/// Hỏi Core Audio ở nền (lời hỏi có thể chờ khi `coreaudiod` bận), kết quả về luồng chính; lần hỏi cũ về muộn thì bỏ.
@MainActor final class AudioOutputGuard {
    enum Route: Equatable {
        /// Theo thiết bị mặc định của hệ thống.
        case system
        /// Thiết bị đã chọn đang cắm.
        case device(String)
        /// Thiết bị đã chọn đang vắng: giữ im lặng.
        case silenced(String)
    }

    /// Đường tiếng cho thiết bị muốn dùng `wanted` khi nó có mặt (`present`) hay không.
    nonisolated static func route(wanted: String?, present: Bool) -> Route {
        guard let wanted else { return .system }
        return present ? .device(wanted) : .silenced(wanted)
    }

    /// Thiết bị vừa vắng (`uniqueID`).
    var onLost: (String) -> Void = { _ in }
    /// Thiết bị có lại, hoặc bạn đã chọn thiết bị khác đang cắm hay "theo hệ thống" (`nil`).
    var onRegained: (String?) -> Void = { _ in }

    /// Hỏi Core Audio thiết bị có đang cắm không; chạy ở nền. Đặt được cho test.
    var isPresent: @Sendable (String) -> Bool = { AudioDevices.deviceID(forUniqueID: $0) != nil }
    /// Tên thiết bị đang cắm; chạy ở nền.
    var nameOf: @Sendable (String) -> String? = { uid in
        AudioDevices.deviceID(forUniqueID: uid).flatMap(AudioDevices.name(of:))
    }

    private(set) var route: Route = .system
    /// Tên lần cuối thấy của từng thiết bị, để cảnh báo ghi tên khi thiết bị đã rút.
    private var knownNames: [String: String] = [:]
    private var generation = 0

    /// Tên để hiện cho thiết bị (tên lần cuối thấy, hoặc mã nếu chưa từng thấy).
    func displayName(of uniqueID: String) -> String {
        knownNames[uniqueID] ?? uniqueID
    }

    /// Kiểm lại thiết bị muốn dùng (khi khởi động, khi Core Audio báo đổi, khi bạn đổi trong Cài đặt).
    func evaluate(wanted: String?) {
        generation += 1
        let ticket = generation
        guard let wanted else {
            apply(.system)
            return
        }
        let isPresent = isPresent
        let nameOf = nameOf
        // Giữ chặt `self` trong lời hỏi: bộ giữ sống suốt đời ứng dụng, lời hỏi chỉ kéo dài vài mili giây.
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let present = isPresent(wanted)
            let name = present ? nameOf(wanted) : nil
            DispatchQueue.main.async { [self] in
                MainActor.assumeIsolated {
                    guard ticket == self.generation else { return }
                    if let name { self.knownNames[wanted] = name }
                    self.apply(Self.route(wanted: wanted, present: present))
                }
            }
        }
    }

    /// Chuyển sang `next`, gọi `onLost` hoặc `onRegained` khi đổi giữa im lặng và có tiếng.
    func apply(_ next: Route) {
        guard next != route else { return }
        let previous = route
        route = next
        switch next {
        case .silenced(let uid):
            onLost(uid)
        case .device(let uid):
            if case .silenced = previous { onRegained(uid) }
        case .system:
            if case .silenced = previous { onRegained(nil) }
        }
    }
}
