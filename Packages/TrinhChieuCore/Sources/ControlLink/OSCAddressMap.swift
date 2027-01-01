import CoreModel
import Foundation
import VietText

/// Bảng địa chỉ OSC cố định `/trinhchieu/…` thành Hành động điều khiển (N11.1). Hợp đồng công khai, tài liệu ở
/// `docs/giao-thuc-osc.md`: chỉ thêm, không đổi tên.
public enum OSCAddressMap {
    public static let prefix = "/trinhchieu"

    /// Kết quả tra một thông điệp.
    public enum Resolution: Sendable, Hashable {
        /// Chạy hành động này.
        case action(ControlAction)
        /// Lần nhả của nút nhấn, nhả (tham số 0, `F`): bỏ qua, không đếm là lỗi.
        case release
        /// Địa chỉ trong bảng nhưng tham số sai kiểu, thiếu hay ngoài khoảng.
        case invalidArgument
        /// Thao tác nhanh không tìm thấy theo tên hay mã.
        case unknownMacro(String)
        /// Địa chỉ ngoài bảng: xét bảng gán (`ControlTrigger.osc`).
        case unmapped(String)
    }

    /// Thao tác nhanh có thể gọi qua `/trinhchieu/macro`.
    public struct MacroEntry: Sendable, Hashable {
        public var id: UUID
        public var name: String

        public init(id: UUID, name: String) {
            self.id = id
            self.name = name
        }
    }

    static let layerNames: [String: LayerKind] = [
        "background": .background, "slide": .slide, "zoom": .zoom, "clip": .clip, "overlay": .overlay,
    ]

    static let simple: [String: ControlAction] = [
        "/trinhchieu/next": .next, "/trinhchieu/previous": .previous, "/trinhchieu/first": .firstSlide,
        "/trinhchieu/clear/all": .clearAll, "/trinhchieu/freeze": .toggleFreeze,
        "/trinhchieu/audio/pause": .toggleAudioPause, "/trinhchieu/record": .toggleRecording,
    ]

    /// Tra `message`. `macros` là danh sách Thao tác nhanh hiện có (tên không phân biệt hoa thường, dấu; trùng tên
    /// lấy mục đầu).
    public static func resolve(_ message: OSCMessage, macros: [MacroEntry] = []) -> Resolution {
        let address = message.address.lowercased()
        guard address == prefix || address.hasPrefix(prefix + "/") else { return .unmapped(message.address) }
        let first = message.arguments.first

        if let action = simple[address] {
            return isRelease(first) ? .release : .action(action)
        }
        switch address {
        case "/trinhchieu/slide":
            return indexed(first) { .goToSlide(index: $0) }
        case "/trinhchieu/look":
            return indexed(first) { .look($0) }
        case "/trinhchieu/quick":
            return indexed(first) { .quickSlot($0) }
        case "/trinhchieu/quick/page":
            return indexed(first) { .quickPage($0) }
        case "/trinhchieu/message":
            guard let first else { return .action(.setStageMessage(nil)) }
            guard let text = first.string else { return isRelease(first) ? .release : .invalidArgument }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count <= ControlAction.maximumMessageLength else { return .invalidArgument }
            return .action(.setStageMessage(trimmed.isEmpty ? nil : trimmed))
        case "/trinhchieu/macro":
            guard let name = first?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return .invalidArgument
            }
            guard let id = macroID(named: name, in: macros) else { return .unknownMacro(name) }
            return .action(.runMacro(id))
        default:
            break
        }
        let parts = address.split(separator: "/").map(String.init)  // ["trinhchieu", ...]
        if parts.count == 3, parts[1] == "clear", let layer = layerNames[parts[2]] {
            return isRelease(first) ? .release : .action(.clearLayer(layer))
        }
        if parts.count == 4, parts[1] == "timer", parts[3] == "toggle", let slot = Int(parts[2]), (1...4).contains(slot)
        {
            return isRelease(first) ? .release : .action(.toggleTimer(slot: slot - 1))
        }
        return .unmapped(message.address)
    }

    /// Tham số đầu là số 0 hay `F`: lần nhả của nút TouchOSC.
    static func isRelease(_ argument: OSCArgument?) -> Bool {
        guard let value = argument?.number else { return false }
        return value == 0
    }

    /// Tham số chỉ số đếm từ 1 (số nguyên hoặc số thực tròn); 0 là lần nhả.
    static func indexed(_ argument: OSCArgument?, _ make: (Int) -> ControlAction) -> Resolution {
        guard let value = argument?.number else { return .invalidArgument }
        if value == 0 { return .release }
        guard value >= 1, value <= 10_000, value == value.rounded() else { return .invalidArgument }
        return .action(make(Int(value) - 1))
    }

    /// Thao tác nhanh theo mã (UUID) hoặc theo tên (gộp dấu, không phân biệt hoa thường).
    public static func macroID(named name: String, in macros: [MacroEntry]) -> UUID? {
        if let id = UUID(uuidString: name), macros.contains(where: { $0.id == id }) { return id }
        let needle = VietText.fold(name)
        return macros.first { VietText.fold($0.name) == needle }?.id
    }

    /// Tên trùng nhau (để cảnh báo "trùng tên Thao tác nhanh, dùng mục đầu").
    public static func isAmbiguous(_ name: String, in macros: [MacroEntry]) -> Bool {
        let needle = VietText.fold(name)
        return macros.filter { VietText.fold($0.name) == needle }.count > 1
    }

    /// Đường đầy đủ: bảng cố định trước, rồi địa chỉ đã gán trong bảng phím (`ControlTrigger.osc`).
    public static func action(
        for message: OSCMessage, macros: [MacroEntry] = [], stageBoardOpen: Bool = false,
        bindings: [ControlBinding]
    ) -> Resolution {
        let resolution = resolve(message, macros: macros)
        guard case .unmapped(let address) = resolution else { return resolution }
        if isRelease(message.arguments.first) { return .release }
        if let action = KeyBindingResolver.action(
            forOSCAddress: address, stageBoardOpen: stageBoardOpen, in: bindings)
        {
            return .action(action)
        }
        return resolution
    }
}
