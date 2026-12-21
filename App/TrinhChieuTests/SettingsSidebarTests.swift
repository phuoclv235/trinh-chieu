import Testing

@testable import TrinhChieu

/// Thanh bên của cửa sổ Cài đặt (mẫu `design/settings-window.html`, phương án A): đủ mục, ô Tìm gõ không dấu.
@Suite("Cài đặt > Thanh bên")
@MainActor
struct SettingsSidebarTests {
    @Test("Mỗi mục nằm đúng một nhóm, không sót mục nào")
    func everyTabListedOnce() {
        let listed = SettingsSidebarSection.allCases.flatMap(\.tabs)
        #expect(listed.count == SettingsTab.allCases.count)
        #expect(Set(listed) == Set(SettingsTab.allCases))
    }

    @Test("Ô Tìm khớp không dấu, không phân biệt hoa thường, theo cả từ khoá")
    func searchFolds() {
        #expect(SettingsTab.lighting.matches("den"))
        #expect(SettingsTab.lighting.matches("ĐÈN"))
        #expect(SettingsTab.stage.matches("man hinh nhac"))
        #expect(SettingsTab.zoom.matches("zoom"))
        #expect(SettingsTab.zoom.matches("camera ao"))
        #expect(SettingsTab.audio.matches("wing"))
        #expect(SettingsTab.shortcuts.matches("  "))
        #expect(!SettingsTab.backup.matches("zoom"))
    }
}
