import Foundation
import Testing

@testable import TrinhChieu

/// Nút LIVE gắn hoặc gỡ màn LED (T1.25 mục 0 điểm 10).
@Suite("Nút LIVE")
@MainActor
struct LiveOutputToggleTests {
    private func makeEnvironment() throws -> (AppEnvironment, UserDefaults, String) {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (AppEnvironment(settings: SettingsStore(defaults: defaults)), defaults, suite)
    }

    @Test("Cài đặt cũ thiếu khoá hay còn khoá cũ blackWhenLiveOff: Live bật, tắt Live là nhả màn")
    func oldSettingsReleaseByDefault() throws {
        let old = Data(#"{"advanceToNextItem": false, "blackWhenLiveOff": true}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: old)
        #expect(settings.mainOutputAttached)
        #expect(!settings.holdBlackWhenLiveOff)
        #expect(!settings.advanceToNextItem)
        let broken = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"mainOutputAttached": "x", "holdBlackWhenLiveOff": true}"#.utf8))
        #expect(broken.mainOutputAttached)
        #expect(broken.holdBlackWhenLiveOff)
    }

    @Test("Nút LIVE đổi qua lại; ô màn đen quyết định cách giữ màn; lưu vào cài đặt máy")
    func toggleAndHold() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(environment.isMainOutputLive)
        #expect(environment.mainOutputHold == .attached)
        environment.toggleMainOutput()
        #expect(!environment.isMainOutputLive)
        #expect(environment.mainOutputHold == .released)
        environment.setBlackWhenLiveOff(true)
        #expect(environment.mainOutputHold == .black)
        let reopened = AppEnvironment(settings: SettingsStore(defaults: defaults))
        #expect(!reopened.isMainOutputLive)
        environment.toggleMainOutput()
        #expect(environment.mainOutputHold == .attached)
    }

    @Test("Bảng lệnh có Gắn màn LED, Gỡ màn LED")
    func paletteCommands() {
        let titles = AppEnvironment.paletteCommands().map(\.title)
        #expect(titles.contains("Gắn màn LED"))
        #expect(titles.contains("Gỡ màn LED"))
    }
}
