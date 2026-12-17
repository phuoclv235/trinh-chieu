import CoreModel
import Foundation

/// Sự kiện phát ra thành thông điệp OSC `/trinhchieu/event/…` gửi tới thiết bị ngoài bật "Nhận sự kiện" (N11.2,
/// `docs/giao-thuc-osc.md` mục 5). Số đếm từ 1 như địa chỉ vào.
public enum ShowEventOSC {
    public static func message(for event: ShowEvent) -> OSCMessage {
        let address = OSCAddressMap.prefix + "/event/" + event.name.lowercased()
        switch event {
        case .slideChanged(let index, let count, let title):
            return OSCMessage(
                address,
                [.int(Int32(clamping: index + 1)), .int(Int32(clamping: count ?? 0)), .string(trimmed(title))])
        case .itemChanged(_, let title):
            return OSCMessage(address, [.string(trimmed(title))])
        case .layerCleared(let layer), .layerSet(let layer), .mediaEnded(let layer):
            return OSCMessage(address, [.string(layer.rawValue)])
        case .lookChanged(let target, let name):
            return OSCMessage(address, [.string(target.rawValue), .string(trimmed(name))])
        case .freezeChanged(let on), .lockChanged(let on), .recordingChanged(let on):
            return OSCMessage(address, [.int(on ? 1 : 0)])
        case .timerChanged(let slot, let running):
            return OSCMessage(address, [.int(Int32(clamping: slot + 1)), .int(running ? 1 : 0)])
        }
    }

    /// Tên mục, Cảnh cắt còn 100 ký tự, bỏ byte 0 (OSC không chứa được).
    static func trimmed(_ text: String?) -> String {
        String((text ?? "").replacingOccurrences(of: "\0", with: "").prefix(100))
    }
}
