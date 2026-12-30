import ControlLink
import CoreMIDI
import CoreModel
import Foundation
import os

/// Nhận nút từ bàn MIDI (N11.3, đặc tả `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.2): một `MIDIClient`,
/// một cổng vào giao thức MIDI 1.0 nối với mọi nguồn đang cắm. Hàm gọi lại của CoreMIDI chạy trên luồng riêng của
/// CoreMIDI: chỉ đọc gói, đổi thành lần nhấn (``MIDIPressDetector``, có trần tốc độ) rồi chuyển sang luồng chính.
///
/// Độ bền: thêm, rút thiết bị thì nối lại mọi nguồn (CoreMIDI báo `setupChanged`); rút ra thì quên trạng thái cần gạt
/// của thiết bị đó; gói hỏng bị ``MIDIParser`` bỏ qua. Không tạo được client hay cổng (máy không có dịch vụ MIDI): chỉ
/// ghi nhật ký, phần còn lại chạy bình thường.
final class MIDIInputService: @unchecked Sendable {
    /// Một lần nhấn nút, kèm tên thiết bị (đã gán vào `trigger.device`).
    typealias Handler = @MainActor @Sendable (MIDITrigger) -> Void
    /// Danh sách bàn đang nối đổi (cắm, rút): tên các bàn, gọi trên luồng chính.
    typealias DevicesHandler = @MainActor @Sendable ([String]) -> Void
    /// Cần gạt (CC) vừa đổi (TL.13): giá trị cuối của mỗi cần trong một gói, gọi trên luồng chính.
    typealias ControlHandler = @MainActor @Sendable ([MIDIControlChange]) -> Void

    private let logger = Logger(.remote, "MIDI")
    private let handler: Handler
    private let onDevices: DevicesHandler?
    private let onControl: ControlHandler?
    // Chỉ đụng trên `queue`.
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    /// Nguồn đang nối: mã nối (refCon) → tên thiết bị. Đọc ghi dưới khoá vì hàm gọi lại chạy trên luồng CoreMIDI.
    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    private struct State {
        var names: [Int: String] = [:]
        var connected: [MIDIEndpointRef] = []
        var nextTag = 1
        var detector = MIDIPressDetector()
        /// Lần báo `setupChanged` gần nhất: chỉ lần cuối của một loạt được nối lại.
        var setupGeneration = 0
    }

    /// Bàn MIDI USB khai báo nhiều đợt khi cắm: chờ đứng yên chừng này giây sau lần báo cuối rồi mới nối (TR.9 PR 6),
    /// thay vì ngắt, nối lại mọi nguồn ở từng đợt.
    static let settleSeconds = 0.8
    /// Hàng nối tiếp cho mọi việc với client và cổng: mở, đóng, nối lại. `MIDIClientCreate` gọi XPC đồng bộ tới
    /// midiserver; lần đầu sau khi máy khởi động có thể mất hơn một giây (mẫu Mac Studio 26/12: nhịp khựng 1,46 giây
    /// lúc mở app) nên không bao giờ chạy trên luồng chính. midiserver treo thì chỉ hàng này chờ, app vẫn chạy.
    private let queue = DispatchQueue(label: "app.trinhchieu.midi", qos: .userInitiated)
    /// Mở client lâu hơn chừng này thì ghi nhật ký (midiserver chậm hay treo).
    static let slowOpenSeconds = 2.0

    init(handler: @escaping Handler, onDevices: DevicesHandler? = nil, onControl: ControlHandler? = nil) {
        self.handler = handler
        self.onDevices = onDevices
        self.onControl = onControl
    }

    /// Tên các bàn MIDI đang nối (cho nhật ký và Cài đặt sau này).
    var deviceNames: [String] {
        state.withLockUnchecked { Array(Set($0.names.values)).sorted() }
    }

    /// Mở client và cổng, nối mọi nguồn, ở nền (trả về ngay). Gọi lại khi đã mở thì không làm gì; `start` rồi `stop`
    /// liền nhau chạy đúng thứ tự trên ``queue``, không bao giờ ra hai client.
    func start() {
        // Giữ `self` tới khi mở xong: ``stop()`` xếp sau trên cùng hàng nên luôn đóng được client đã mở.
        queue.async { self.open() }
    }

    func stop() {
        queue.async { self.close() }
    }

    /// Đã mở client chưa, sau khi mọi việc đã xếp hàng chạy xong (cho test; chặn tới khi hàng rảnh).
    var isOpenAfterPendingWork: Bool {
        queue.sync { client != 0 }
    }

    private func open() {
        guard client == 0 else { return }
        let began = ProcessInfo.processInfo.systemUptime
        defer {
            let took = ProcessInfo.processInfo.systemUptime - began
            if took > Self.slowOpenSeconds {
                logger.warning(
                    "Mở MIDI mất \(took, format: .fixed(precision: 1), privacy: .public) giây (midiserver chậm)")
            }
        }
        let status = MIDIClientCreateWithBlock("TrinhChieu" as CFString, &client) { [weak self] notification in
            // Thiết bị thêm, rút, đổi tên: nối lại toàn bộ (vài nguồn, rẻ).
            if notification.pointee.messageID == .msgSetupChanged {
                self?.scheduleReconnect()
            }
        }
        guard status == noErr else {
            logger.error("Không mở được MIDI (mã \(status, privacy: .public)): bỏ qua bàn MIDI")
            client = 0
            return
        }
        let portStatus = MIDIInputPortCreateWithProtocol(
            // giữ tiếng Việt: tên cổng MIDI
            client, "TrinhChieu vào" as CFString, ._1_0, &port
        ) { [weak self] list, refCon in
            self?.receive(list, tag: Int(bitPattern: refCon))
        }
        guard portStatus == noErr else {
            logger.error("Không mở được cổng MIDI vào (mã \(portStatus, privacy: .public))")
            MIDIClientDispose(client)
            client = 0
            return
        }
        reconnect()
    }

    private func close() {
        guard client != 0 else { return }
        MIDIClientDispose(client)
        client = 0
        port = 0
        state.withLockUnchecked { $0 = State() }
    }

    // MARK: - Nối nguồn

    /// Gộp một loạt `setupChanged`: nối lại một lần, ``settleSeconds`` sau lần báo cuối.
    private func scheduleReconnect() {
        let generation = state.withLockUnchecked { state -> Int in
            state.setupGeneration += 1
            return state.setupGeneration
        }
        queue.asyncAfter(deadline: .now() + Self.settleSeconds) { [weak self] in
            guard let self, self.state.withLockUnchecked({ $0.setupGeneration }) == generation else { return }
            self.reconnect()
        }
    }

    private func reconnect() {
        guard port != 0 else { return }
        let previous = state.withLockUnchecked { $0.connected }
        for source in previous { MIDIPortDisconnectSource(port, source) }
        var names: [Int: String] = [:]
        var connected: [MIDIEndpointRef] = []
        var tag = state.withLockUnchecked { $0.nextTag }
        for index in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(index)
            guard source != 0 else { continue }
            let name = Self.displayName(of: source)
            let refCon = UnsafeMutableRawPointer(bitPattern: tag)
            if MIDIPortConnectSource(port, source, refCon) == noErr {
                names[tag] = name
                connected.append(source)
                tag += 1
            }
        }
        let gone = state.withLockUnchecked { state -> Set<String> in
            let before = Set(state.names.values)
            state.names = names
            state.connected = connected
            state.nextTag = tag
            let removed = before.subtracting(names.values)
            for device in removed { state.detector.forget(device: device) }
            return removed
        }
        let list = Set(names.values).sorted().joined(separator: ", ")
        logger.notice("Bàn MIDI đang nối: \(list.isEmpty ? "không có" : list, privacy: .public)")
        for device in gone {
            logger.warning("Mất bàn MIDI \(device, privacy: .public)")
        }
        if let onDevices {
            let current = Array(Set(names.values)).sorted()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { onDevices(current) }
            }
        }
    }

    private static func displayName(of endpoint: MIDIEndpointRef) -> String {
        var value: Unmanaged<CFString>?
        if MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &value) == noErr,
            let name = value?.takeRetainedValue() as String?, !name.isEmpty
        {
            return name
        }
        return String(localized: "Bàn MIDI")
    }

    // MARK: - Nhận

    /// Chạy trên luồng của CoreMIDI: chỉ đọc, không chặn.
    private func receive(_ list: UnsafePointer<MIDIEventList>, tag: Int) {
        var words: [UInt32] = []
        for packet in list.unsafeSequence() {
            var copy = packet.pointee
            let count = min(Int(copy.wordCount), 64)
            withUnsafeBytes(of: &copy.words) { raw in
                words.append(contentsOf: raw.bindMemory(to: UInt32.self).prefix(count))
            }
        }
        let events = MIDIParser.events(fromUMP: words)
        guard !events.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let (presses, device) = state.withLockUnchecked { state -> ([MIDITrigger], String?) in
            guard let device = state.names[tag] else { return ([], nil) }
            return (events.compactMap { state.detector.press(for: $0, device: device, at: now) }, device)
        }
        if let onControl, let device {
            // Cần gạt gửi dày: mỗi cần chỉ giữ giá trị cuối của gói.
            var latest: [MIDIControlChange] = []
            for case .controlChange(let channel, let controller, let value) in events {
                let change = MIDIControlChange(device: device, channel: channel, controller: controller, value: value)
                if let index = latest.firstIndex(where: { $0.sameControl(as: change) }) {
                    latest[index] = change
                } else {
                    latest.append(change)
                }
            }
            if !latest.isEmpty {
                let changes = latest
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { onControl(changes) }
                }
            }
        }
        guard !presses.isEmpty else { return }
        let handler = self.handler
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                for press in presses { handler(press) }
            }
        }
    }
}

/// Một cần gạt (CC) đổi giá trị trên một bàn MIDI (TL.13).
struct MIDIControlChange: Sendable, Hashable {
    var device: String
    var channel: UInt8
    var controller: UInt8
    var value: UInt8

    func sameControl(as other: MIDIControlChange) -> Bool {
        device == other.device && channel == other.channel && controller == other.controller
    }

    /// Tin dạng nút để so với cần đã gán (``MIDIFaderBinding/matches(_:)``).
    var trigger: MIDITrigger {
        MIDITrigger(.controlChange, number: controller, channel: channel, device: device)
    }
}
