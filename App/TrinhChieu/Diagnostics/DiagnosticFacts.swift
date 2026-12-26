import AppKit
import CoreGraphics
import CoreModel
import Foundation
import SystemConfiguration

/// Thông tin máy cho gói chẩn đoán (TR.9 mục 2.3), theo danh sách cho phép: kiểu máy, bộ nhớ, màn (độ phân giải, tần
/// số quét), vài cài đặt dạng bật tắt hay số. Không tên máy, không tên màn, không số máy, không đường dẫn.
enum DiagnosticFacts {
    /// Cài đặt được vào `cau-hinh.json`: chỉ khoá trong danh sách này, và chỉ khi giá trị là bật tắt hay số.
    static let allowedSettings: Set<String> = [
        "interpretation.overlay", "interpretation.paragraphCaptions", "interpretation.restDuringSongs",
        "interpretation.suggestScripture", "interpretation.suggestQuotes", "interpretation.suggestParaphrase",
        "live.clearFade", "live.followPageTiming", "live.showsBlindZoneGuide", "live.cardSize",
        "search.meaning", "TCNodePlayoutMs", "TCNodeFarMaxMbps", "TCNodeStandbyAfter",
    ]

    static func machine(appVersion: String, osVersion: String) -> DiagnosticSummary.Machine {
        let info = ProcessInfo.processInfo
        return DiagnosticSummary.Machine(
            appVersion: appVersion, osVersion: osVersion, model: sysctlString("hw.model"),
            memoryGB: Double(info.physicalMemory) / 1_073_741_824, cores: info.processorCount)
    }

    /// `thiet-bi.json`: các màn đang cắm (cỡ điểm ảnh, tỉ lệ, tần số quét, màn liền máy hay màn ngoài).
    @MainActor static func devicesJSON() -> Data? {
        let screens = NSScreen.screens.map { screen -> [String: Any] in
            let scale = screen.backingScaleFactor
            var entry: [String: Any] = [
                "width": Int(saturating: screen.frame.width * scale),
                "height": Int(saturating: screen.frame.height * scale),
                "scale": scale,
                "refresh": screen.maximumFramesPerSecond,
            ]
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                entry["builtIn"] = CGDisplayIsBuiltin(number.uint32Value) != 0
            }
            return entry
        }
        let object: [String: Any] = ["displays": screens, "displayCount": screens.count]
        return try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
    }

    /// `cau-hinh.json`: các cài đặt trong ``allowedSettings`` đang có giá trị bật tắt hay số.
    static func settingsJSON(defaults: UserDefaults = .standard) -> Data? {
        var object: [String: Any] = [:]
        for key in allowedSettings.sorted() {
            guard let value = defaults.object(forKey: key) else { continue }
            if let number = value as? NSNumber { object[key] = number }
        }
        return try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
    }

    /// Tên máy này, để bộ che đổi thành `máy-N` (cả tên có và không có `.local`).
    static func hostNames() -> [String] {
        var names: [String] = []
        // Không dùng `Host.current()`: có thể chờ tra tên trên mạng.
        if let computer = SCDynamicStoreCopyComputerName(nil, nil) as String? { names.append(computer) }
        let host = ProcessInfo.processInfo.hostName
        names.append(host)
        if host.hasSuffix(".local") { names.append(String(host.dropLast(".local".count))) }
        return Array(Set(names.filter { $0.count >= 3 })).sorted { $0.count > $1.count }
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
