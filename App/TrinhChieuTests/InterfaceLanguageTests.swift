import Foundation
import Testing

@testable import TrinhChieu

@Suite("Ngôn ngữ giao diện")
struct InterfaceLanguageTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let name = "tq1.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (defaults, name)
    }

    @Test("Lần mở đầu chưa có lựa chọn riêng thì ghi Tiếng Việt, lần sau không đụng")
    func defaultsToVietnamese() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(InterfaceLanguage.applyDefaultIfNeeded(in: defaults, domain: name))
        #expect(InterfaceLanguage.stored(in: defaults, domain: name) == .vietnamese)
        InterfaceLanguage.store(.english, in: defaults)
        #expect(!InterfaceLanguage.applyDefaultIfNeeded(in: defaults, domain: name))
        #expect(InterfaceLanguage.stored(in: defaults, domain: name) == .english)
    }

    @Test("Đã có lựa chọn riêng từ trước thì không ghi đè")
    func keepsExistingChoice() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(["en"], forKey: InterfaceLanguage.languagesKey)
        #expect(!InterfaceLanguage.applyDefaultIfNeeded(in: defaults, domain: name))
        #expect(InterfaceLanguage.stored(in: defaults, domain: name) == .english)
    }

    @Test("Theo máy Mac xoá khoá riêng")
    func systemRemovesKey() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        InterfaceLanguage.store(.english, in: defaults)
        InterfaceLanguage.store(.system, in: defaults)
        #expect(defaults.persistentDomain(forName: name)?[InterfaceLanguage.languagesKey] == nil)
        #expect(InterfaceLanguage.stored(in: defaults, domain: name) == .system)
    }
}
