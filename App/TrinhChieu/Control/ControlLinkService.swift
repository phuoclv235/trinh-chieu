import ControlLink
import ControlWeb
import CoreModel
import Foundation
import Observation
import os

/// Nối nút MIDI và OSC vào hành động của Hệ thống (N11.3, N11.4). Bàn MIDI luôn nghe từ khi app mở (cắm vào là có,
/// rẻ); OSC theo Cài đặt › Thiết bị (`AppSettings.oscInbound`, mặc định tắt). Gán nút ở tab Phím tắt bằng "Gán nút":
/// ``beginCapture(_:)`` lấy lần nhấn MIDI kế tiếp trong 10 giây và lần nhấn đó không chạy việc nào.
///
/// MIDI là nút cứng cắm vào máy nên được mọi việc của phím; OSC không xác thực nên chỉ được việc an toàn cho remote
/// (``AppEnvironment/perform(_:origin:)`` kiểm lại). Mọi lỗi của dịch vụ này chỉ ghi nhật ký `remote.*` và một dòng
/// báo nhẹ (`WarningCenter.controlProblem`), không chặn việc trình chiếu.
@MainActor
@Observable
final class ControlLinkService {
    /// Một bàn MIDI trong danh sách ở Cài đặt: đang cắm, hay vắng mà còn nút gán.
    struct MIDIDevice: Identifiable, Equatable {
        var name: String
        var connected: Bool
        /// Lúc rút (chỉ khi rút trong lần chạy này).
        var goneAt: Date?
        var id: String { name }
    }

    /// Đang chờ nhấn một nút MIDI để gán.
    struct Capture: Equatable {
        let id = UUID()
        let deadline: Date
    }

    static let captureTimeout: TimeInterval = 10

    /// Bàn đang cắm, theo tên.
    private(set) var connectedMIDI: [String] = []
    /// Bàn đã rút trong lần chạy này, kèm lúc rút.
    private(set) var goneMIDI: [String: Date] = [:]
    /// Lần nhấn gần nhất theo bàn (đèn hoạt động ở Cài đặt).
    private(set) var lastPress: [String: Date] = [:]
    private(set) var oscStatus: OSCServer.Status = .stopped
    private(set) var capture: Capture?

    @ObservationIgnored private let logger = Logger(.remote, "ControlLink")
    @ObservationIgnored private weak var environment: AppEnvironment?
    @ObservationIgnored private var midi: MIDIInputService?
    /// Cần gạt và đèn nút bàn MIDI (TL.13).
    @ObservationIgnored let surface = MIDISurfaceService()
    @ObservationIgnored private var osc: OSCServer?
    @ObservationIgnored private var oscSettings: OSCInboundSettings?
    @ObservationIgnored private var captureHandler: ((MIDITrigger) -> Void)?
    @ObservationIgnored private var captureTimer: Task<Void, Never>?

    /// Mở MIDI và (nếu bật) OSC. Gọi một lần khi app mở; gọi lại thì không làm gì.
    func start(_ environment: AppEnvironment) {
        self.environment = environment
        if midi == nil {
            let midi = MIDIInputService(
                handler: { [weak self] press in self?.handle(press) },
                onDevices: { [weak self] names in self?.updateDevices(names) },
                onControl: { [weak self] changes in self?.surface.receive(changes) })
            midi.start()
            self.midi = midi
            surface.start(environment)
        }
        apply(environment.settings.value.oscInbound)
    }

    func stop() {
        cancelCapture()
        midi?.stop()
        midi = nil
        surface.stop()
        stopOSC()
    }

    /// Áp cài đặt OSC mới: tắt, đổi cổng hay danh sách máy thì mở lại máy nghe.
    func apply(_ settings: OSCInboundSettings) {
        // Chưa gắn ứng dụng thì chưa biết dải VPN nào bị chặn (TM.14): chưa nghe, ``start(_:)`` gọi lại.
        guard let environment, settings != oscSettings else { return }
        stopOSC()
        oscSettings = settings
        guard settings.enabled else {
            refreshProblem()
            return
        }
        let onStatus: @Sendable (OSCServer.Status) -> Void = { [weak self] status in
            Task { @MainActor in self?.update(status) }
        }
        let osc = OSCServer(
            settings: settings, access: environment.webHost.access,
            handler: { [weak self] message, host in self?.handle(message, host) },
            onStatus: onStatus)
        osc.start()
        self.osc = osc
    }

    private func stopOSC() {
        osc?.stop()
        osc = nil
        oscSettings = nil
        oscStatus = .stopped
    }

    private func update(_ status: OSCServer.Status) {
        guard osc != nil else { return }
        oscStatus = status
        logger.notice("OSC: \(String(describing: status), privacy: .public)")
        refreshProblem()
    }

    // MARK: - Bàn MIDI

    /// Bàn trong Cài đặt: đang cắm, cộng bàn vắng mà còn nút gán (cắm lại là chạy tiếp).
    func midiDevices(bindings: [ControlBinding]) -> [MIDIDevice] {
        var rows = connectedMIDI.map { MIDIDevice(name: $0, connected: true, goneAt: nil) }
        let assigned = Set(bindings.compactMap { $0.trigger.midi?.device })
        for name in assigned.union(goneMIDI.keys).sorted()
        where !connectedMIDI.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            guard assigned.contains(name) else { continue }
            rows.append(MIDIDevice(name: name, connected: false, goneAt: goneMIDI[name]))
        }
        return rows
    }

    /// Bàn của một nút gán đang vắng (ô nút ở tab Phím tắt hiện mờ). Nút "bàn nào cũng nhận" không bao giờ vắng.
    func isAway(_ trigger: MIDITrigger) -> Bool {
        guard let device = trigger.device else { return false }
        return !connectedMIDI.contains { $0.caseInsensitiveCompare(device) == .orderedSame }
    }

    private func updateDevices(_ names: [String]) {
        let now = Date()
        // TR.9 PR 6: bàn MIDI rớt, có lại vào sổ sự kiện (tên chỉ dùng trong bộ nhớ, sổ chỉ ghi vai).
        if let diagnostics = environment?.diagnostics {
            for name in connectedMIDI where !names.contains(name) {
                diagnostics.linkLost(.controlSurface, device: name)
            }
            for name in names where !connectedMIDI.contains(name) {
                diagnostics.linkBack(.controlSurface, device: name)
            }
        }
        for name in connectedMIDI where !names.contains(name) {
            goneMIDI[name] = now
        }
        for name in names {
            goneMIDI[name] = nil
        }
        connectedMIDI = names
        surface.devicesChanged(names)
        refreshProblem()
    }

    /// Dòng báo nhẹ: bàn có nút gán bị rút, cổng OSC hỏng. Không báo bàn chưa gán nút nào.
    private func refreshProblem() {
        guard let environment else { return }
        var problems: [String] = []
        let assigned = Set(environment.settings.value.effectiveKeyBindings.compactMap { $0.trigger.midi?.device })
        for name in goneMIDI.keys.sorted() where assigned.contains(name) {
            problems.append(UIText.s("Mất bàn MIDI “%@”. Nút của bàn này ngừng cho tới khi cắm lại.", "\(name)"))
        }
        if case .failed(let reason) = oscStatus {
            problems.append(ControlLinkText.oscFailure(reason, port: oscSettings?.port))
        }
        environment.warnings.controlProblem = problems.isEmpty ? nil : problems.joined(separator: " ")
    }

    // MARK: - Gán nút

    /// Chờ lần nhấn MIDI kế tiếp (tối đa 10 giây) để gán; lần nhấn đó không chạy việc nào. Gọi lại thì thay lần chờ cũ.
    func beginCapture(_ handler: @escaping (MIDITrigger) -> Void) {
        cancelCapture()
        let capture = Capture(deadline: Date().addingTimeInterval(Self.captureTimeout))
        self.capture = capture
        captureHandler = handler
        captureTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.captureTimeout))
            guard !Task.isCancelled, self?.capture?.id == capture.id else { return }
            self?.cancelCapture()
        }
    }

    func cancelCapture() {
        captureTimer?.cancel()
        captureTimer = nil
        capture = nil
        captureHandler = nil
    }

    // MARK: - Nhận

    private func handle(_ press: MIDITrigger) {
        if let device = press.device { lastPress[device] = Date() }
        if let handler = captureHandler {
            cancelCapture()
            handler(press)
            return
        }
        guard let environment else { return }
        let bindings = environment.settings.value.effectiveKeyBindings
        guard let action = KeyBindingResolver.action(forMIDI: press, in: bindings) else { return }
        let outcome = environment.perform(action, origin: .midi(device: press.device ?? "MIDI"))
        if case .ignored(let reason) = outcome {
            logger.info("Nút MIDI không chạy: \(reason, privacy: .public)")
        }
    }

    private func handle(_ message: OSCMessage, _ host: String) {
        guard let environment else { return }
        let macros =
            (environment.library?.macros.values.map { OSCAddressMap.MacroEntry(id: $0.id, name: $0.name) } ?? [])
            .sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
        let resolution = OSCAddressMap.action(
            for: message, macros: macros, bindings: environment.settings.value.effectiveKeyBindings)
        switch resolution {
        case .action(let action):
            guard OSCInboundPolicy.permits(action) == .accept else {
                logger.notice("OSC từ \(host, privacy: .private) xin việc không an toàn cho remote: bỏ")
                return
            }
            let outcome = environment.perform(action, origin: .osc(host: host))
            if case .ignored(let reason) = outcome {
                logger.info("OSC không chạy: \(reason, privacy: .public)")
            }
        case .release:
            break
        case .invalidArgument:
            logger.notice("OSC sai tham số: \(message.address, privacy: .public)")
        case .unknownMacro(let name):
            logger.notice("OSC: không có Thao tác nhanh \(name, privacy: .private)")
        case .unmapped(let address):
            logger.info("OSC ngoài bảng: \(address, privacy: .public)")
        }
    }
}

/// Chữ của Cài đặt › Thiết bị và lời báo (N11.4), tách ra để test.
enum ControlLinkText {
    static func oscFailure(_ reason: String, port: UInt16?) -> String {
        let portText = port.map { " \($0)" } ?? ""
        return UIText.s(
            """
            Cổng OSC%@ không mở được (%@). Có thể ứng dụng khác đang dùng cổng này. Đổi sang cổng khác \
            ở Cài đặt › Thiết bị. Trình chiếu vẫn chạy bình thường.
            """, "\(portText)",
            "\(reason)")
    }

    /// Ô cổng: 1024...65535.
    static func port(_ text: String) -> UInt16? {
        guard let value = Int(text.trimmingCharacters(in: .whitespaces)), (1024...65535).contains(value) else {
            return nil
        }
        return UInt16(value)
    }

    /// Ô "Chỉ nhận từ": tách theo dấu phẩy, khoảng trắng; bỏ mục rỗng, trùng.
    static func hosts(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" }).map(String.init).filter {
            seen.insert($0).inserted
        }
    }

    /// Chữ dưới tên bàn MIDI: "USB · 6 nút đã gán".
    static func midiDetail(_ device: String, bindings: [ControlBinding]) -> String {
        let count = bindings.filter { $0.trigger.midi?.device?.caseInsensitiveCompare(device) == .orderedSame }.count
        return count == 0 ? String(localized: "Chưa gán nút") : UIText.s("%@ nút đã gán", "\(count)")
    }
}
