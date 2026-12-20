import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Về đang chiếu: nối với ứng dụng (⌃⌘L)")
@MainActor
struct LiveRevealUITests {
    @Test("Lớp media ứng với ngăn của khung Media; lớp không phải media thì không có ngăn")
    func tabs() {
        #expect(MediaRoleTab(revealing: .background) == .background)
        #expect(MediaRoleTab(revealing: .clip) == .clip)
        #expect(MediaRoleTab(revealing: .overlay) == .overlay)
        #expect(MediaRoleTab(revealing: .slide) == nil)
        #expect(MediaRoleTab(revealing: .zoom) == nil)
    }

    @Test("Chưa có gì đang chiếu: nút ẩn, phím không làm gì, không đổi khung nào")
    func nothingLive() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        #expect(!environment.canRevealLive)
        #expect(!environment.isAwayFromLive)
        #expect(!environment.revealLive())
        #expect(environment.liveReveal == nil)
        #expect(environment.pendingMediaReveal == nil)
        #expect(environment.perform(.revealLive, origin: .remote(deviceID: "x")) == .ignored("unavailable"))
    }

    @Test("Phím ⌃⌘L thành hành động Về đang chiếu")
    func key() {
        #expect(LiveKey(.revealLive) == .action(.revealLive))
    }
}
