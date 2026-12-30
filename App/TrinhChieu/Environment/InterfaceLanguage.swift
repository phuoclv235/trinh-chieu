import AgentLink
import CoreModel
import Foundation
import Lighting
import SettingsTransfer

/// Ngôn ngữ giao diện của máy này (TQ.1, `plans/giai-doan-8/TQ.1-giao-dien-anh-viet.md` mục 2, 3.1): Tiếng Việt,
/// English hay theo máy Mac. Lưu ở khoá `AppleLanguages` của riêng ứng dụng nên macOS áp từ lần mở sau; không vào
/// `AppSettings`, không đi theo Xuất cấu hình (mỗi máy một người vận hành).
enum InterfaceLanguage: String, CaseIterable, Identifiable, Sendable {
    case vietnamese = "vi"
    case english = "en"
    case system

    var id: String { rawValue }

    /// Tên trên ô chọn: mỗi tiếng viết bằng chính tiếng đó để ai cũng tìm được đường về.
    var title: String {
        switch self {
        case .vietnamese: String(localized: "Tiếng Việt")
        case .english: "English"
        case .system: String(localized: "Theo máy Mac")
        }
    }

    static let languagesKey = "AppleLanguages"
    /// Đã ghi mặc định một lần (lần mở đầu tiên sau bản có tiếng Anh).
    static let chosenKey = "ui.language.chosen"

    /// Lựa chọn đang lưu (áp từ lần mở kế, có thể khác ngôn ngữ đang hiện).
    static func stored(in defaults: UserDefaults = .standard, domain: String = appDomain) -> InterfaceLanguage {
        guard let first = (defaults.persistentDomain(forName: domain)?[languagesKey] as? [String])?.first
        else { return .system }
        return first.hasPrefix("en") ? .english : first.hasPrefix("vi") ? .vietnamese : .system
    }

    /// Ghi lựa chọn. `system` xoá khoá riêng để macOS theo danh sách ngôn ngữ của máy.
    static func store(_ language: InterfaceLanguage, in defaults: UserDefaults = .standard) {
        switch language {
        case .system: defaults.removeObject(forKey: languagesKey)
        case .vietnamese, .english: defaults.set([language.rawValue], forKey: languagesKey)
        }
        defaults.set(true, forKey: chosenKey)
    }

    /// Lần mở đầu tiên sau bản có tiếng Anh: chưa có lựa chọn riêng thì ghi Tiếng Việt, để máy Mac để tiếng Anh không
    /// tự đổi giao diện trước buổi nhóm. Có lựa chọn rồi thì không đụng. Trả `true` khi vừa ghi.
    @discardableResult
    static func applyDefaultIfNeeded(in defaults: UserDefaults = .standard, domain: String = appDomain) -> Bool {
        guard !defaults.bool(forKey: chosenKey) else { return false }
        defaults.set(true, forKey: chosenKey)
        guard defaults.persistentDomain(forName: domain)?[languagesKey] == nil else { return false }
        defaults.set([vietnamese.rawValue], forKey: languagesKey)
        return true
    }

    /// Ngôn ngữ app sẽ hiện khi "Theo máy Mac": đọc danh sách ngôn ngữ chung của máy. `Locale.preferredLanguages` của
    /// lần chạy này còn mang lựa chọn riêng cũ của app, nên chọn "Theo máy Mac" trước đây không hiện dòng nhắc mở lại
    /// (dò lỗi 25/12, P23).
    static func systemPreferred(in defaults: UserDefaults = .standard) -> InterfaceLanguage {
        let global = defaults.persistentDomain(forName: UserDefaults.globalDomain)?[languagesKey] as? [String]
        let first = global?.first ?? Locale.preferredLanguages.first
        return first?.hasPrefix("en") == true ? .english : .vietnamese
    }

    /// Ngôn ngữ đang hiện ở lần chạy này.
    static var current: InterfaceLanguage {
        Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true ? .english : .vietnamese
    }

    /// Gắn bộ tra bảng chuỗi cho chữ sinh ở lõi (``UIText``), gọi một lần lúc mở app.
    static func installCoreLookup() {
        UIText.setLookup { key in
            Bundle.main.localizedString(forKey: key, value: key, table: nil)
        }
        UIText.setEnglish(current == .english)
        // Lighting, AgentLink không phụ thuộc CoreModel nên có bộ tra riêng; dùng chung cách điền của UIText.
        LightingUIText.setLookup { key, arguments in UIText.s(key, arguments: arguments) }
        AgentLinkUIText.setLookup { key, arguments in UIText.s(key, arguments: arguments) }
        SettingsTransferUIText.setLookup { key, arguments in UIText.s(key, arguments: arguments) }
    }

    /// Miền cài đặt riêng của ứng dụng (khác miền chung của macOS, nơi cũng có `AppleLanguages`).
    static var appDomain: String { Bundle.main.bundleIdentifier ?? "" }
}
