import ControlLink
import CoreModel
import Foundation
import os

/// Nối nút MIDI và OSC vào hành động của Hệ thống (N11.3). Tạm bật bằng tham số khởi động `-controlLink YES` (cổng OSC
/// đổi bằng `-controlLink.oscPort <số>`); gán nút bằng bảng phím trong cài đặt (`ControlTrigger.midi`, `.osc`). Giao
/// diện Cài đặt › Thiết bị điều khiển và nút "Gán nút" là N11.4 (chờ mẫu M-N).
///
/// MIDI là nút cứng cắm vào máy nên được mọi việc của phím; OSC không xác thực nên chỉ được việc an toàn cho remote
/// (``AppEnvironment/perform(_:origin:)`` kiểm lại). Mọi lỗi của dịch vụ này chỉ ghi nhật ký `remote.*`.
@MainActor
final class ControlLinkService {
    static let enabledKey = "controlLink"
    static let oscPortKey = "controlLink.oscPort"

    private let logger = Logger(.remote, "ControlLink")
    private weak var environment: AppEnvironment?
    private var midi: MIDIInputService?
    private var osc: OSCServer?

    /// Đang bật (tham số khởi động).
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    func startIfRequested(_ environment: AppEnvironment) {
        guard Self.isRequested, midi == nil, osc == nil else { return }
        self.environment = environment
        let midi = MIDIInputService { [weak self] press in self?.handle(press) }
        midi.start()
        self.midi = midi
        var settings = OSCInboundSettings(enabled: true)
        let port = UserDefaults.standard.integer(forKey: Self.oscPortKey)
        if (1024...65535).contains(port) { settings.port = UInt16(port) }
        let logger = self.logger
        let onStatus: @Sendable (OSCServer.Status) -> Void = { status in
            logger.notice("OSC: \(String(describing: status), privacy: .public)")
        }
        let osc = OSCServer(
            settings: settings, handler: { [weak self] message, host in self?.handle(message, host) },
            onStatus: onStatus)
        osc.start()
        self.osc = osc
        logger.notice("Đã bật nút MIDI và OSC (tham số -controlLink)")
    }

    func stop() {
        midi?.stop()
        midi = nil
        osc?.stop()
        osc = nil
    }

    // MARK: - Nhận

    private func handle(_ press: MIDITrigger) {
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
