import CoreGraphics
import Foundation

/// Giữ màn điều khiển dùng được khi một màn khác vừa tắt. Phần tính thuần, test được không cần màn thật.
///
/// Đo ở máy chiếu 28/12: macOS coi màn điều khiển là TV và lưu nó ở trạng thái "đầu ra riêng" trong kiểu xếp hai màn.
/// Tắt màn LED thì kiểu xếp đó được áp lại: màn điều khiển còn tín hiệu nhưng bị ngắt khỏi màn làm việc, giữ hình cũ như
/// máy đơ, còn cửa sổ điều khiển và con trỏ bị dời sang màn nhắc, nằm dưới cửa sổ đầu ra.
enum ControlDisplayRescue {
    /// Dấu nhận dạng phần cứng của một màn, nhớ lúc màn còn dùng được.
    struct Identity: Equatable, Sendable {
        let displayID: UInt32
        let uuid: String
        let vendor: UInt32
        let model: UInt32
        let serial: UInt32
    }

    /// Điều đọc được từ macOS về một mã màn ngay lúc này.
    struct Probe: Equatable, Sendable {
        /// `nil` khi màn đã rút thật.
        var uuid: String?
        var vendor: UInt32
        var model: UInt32
        var serial: UInt32
        var bounds: CGRect
        var isOnline: Bool
        var supportsIndependentOutput: Bool
    }

    /// Màn bị macOS ngắt nhưng vẫn cắm: không còn trong danh sách màn, mà vẫn đúng UUID, đúng phần cứng và còn đủ kích
    /// thước. Màn rút thật thì UUID mất và khung chỉ còn 1×1, không được đụng tới.
    static func isCutButConnected(_ home: Identity, probe: Probe) -> Bool {
        !probe.isOnline && probe.supportsIndependentOutput && probe.uuid == home.uuid && probe.vendor == home.vendor
            && probe.model == home.model && probe.serial == home.serial && probe.bounds.width > 1
            && probe.bounds.height > 1
    }

    /// Khung mới cho một cửa sổ đang nằm dưới đầu ra: giữ vị trí tương đối, thu lại nếu màn đích nhỏ hơn, không tràn mép.
    /// - Parameters:
    ///   - outputs: khung các màn đang bị cửa sổ đầu ra phủ kín (toạ độ chung của macOS).
    ///   - destination: vùng dùng được của màn đích.
    /// - Returns: `nil` khi cửa sổ không bị che, hoặc màn đích cũng là đầu ra.
    static func frame(moving window: CGRect, outputs: [CGRect], to destination: CGRect) -> CGRect? {
        let center = CGPoint(x: window.midX, y: window.midY)
        guard !window.isEmpty, !destination.isEmpty, let source = outputs.first(where: { $0.contains(center) }),
            !outputs.contains(where: { $0.contains(CGPoint(x: destination.midX, y: destination.midY)) })
        else { return nil }
        let width = min(window.width, destination.width)
        let height = min(window.height, destination.height)
        let x = destination.minX + (window.minX - source.minX)
        let y = destination.minY + (window.minY - source.minY)
        return CGRect(
            x: min(max(x, destination.minX), destination.maxX - width),
            y: min(max(y, destination.minY), destination.maxY - height), width: width, height: height)
    }

    /// Màn để đưa cửa sổ điều khiển về: màn cũ nếu còn, không thì màn đầu tiên không phải đầu ra.
    static func destination(home: String?, displays: [String], outputs: Set<String>) -> String? {
        let free = displays.filter { !outputs.contains($0) }
        return free.first { $0 == home } ?? free.first
    }
}

/// Lệnh gọi macOS cho ``ControlDisplayRescue``. macOS không có lệnh công khai để đưa một màn ra khỏi trạng thái "đầu ra
/// riêng", nên tra hàm của SkyLight lúc chạy; bản macOS nào không có hàm thì bỏ qua, app chạy như thường.
enum DisplayReconnector {
    static func identity(of id: CGDirectDisplayID, uuid: String) -> ControlDisplayRescue.Identity {
        ControlDisplayRescue.Identity(
            displayID: id, uuid: uuid, vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
            serial: CGDisplaySerialNumber(id))
    }

    /// Bật lại màn nếu nó bị ngắt mà vẫn cắm. Mất khoảng 0,3 giây nên gọi ở nền.
    /// - Returns: `nil` khi không cần hoặc không làm được; ngược lại là macOS có nhận lệnh không.
    static func reconnect(_ home: ControlDisplayRescue.Identity) -> Bool? {
        guard let library = dlopen(path, RTLD_LAZY),
            let supportsSymbol = dlsym(library, "SLSDisplaySupportsIndependentOutput"),
            let configureSymbol = dlsym(library, "SLSConfigureDisplayIndependentOutput")
        else { return nil }
        let supports = unsafeBitCast(supportsSymbol, to: Supports.self)
        let configure = unsafeBitCast(configureSymbol, to: Configure.self)
        let id = home.displayID
        let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
        let probe = ControlDisplayRescue.Probe(
            uuid: uuid.flatMap { CFUUIDCreateString(nil, $0) as String? }, vendor: CGDisplayVendorNumber(id),
            model: CGDisplayModelNumber(id), serial: CGDisplaySerialNumber(id), bounds: CGDisplayBounds(id),
            isOnline: CGDisplayIsOnline(id) != 0, supportsIndependentOutput: supports(id))
        guard ControlDisplayRescue.isCutButConnected(home, probe: probe) else { return nil }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard configure(config, id, 0) == 0 else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        // Lưu lâu dài: lần tắt màn sau macOS không ngắt màn điều khiển nữa.
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    private typealias Supports = @convention(c) (UInt32) -> Bool
    private typealias Configure = @convention(c) (CGDisplayConfigRef, UInt32, Int32) -> Int32
    private static let path = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
}
