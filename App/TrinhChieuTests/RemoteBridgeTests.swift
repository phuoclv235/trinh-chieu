import ControlWeb
import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// Giai đoạn 5 X3: hành động từ remote đi cùng đường với phím, có kiểm danh sách cho phép.
@Suite("Remote web: chạy hành động")
@MainActor
struct RemoteBridgeTests {
    private func makeEnvironment() throws -> (AppEnvironment, UserDefaults, String) {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (AppEnvironment(settings: SettingsStore(defaults: defaults)), defaults, suite)
    }

    @Test("Chưa mở thư viện: mọi hành động trả unavailable, không sập")
    func noShow() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        for action in [ControlAction.next, .clearAll, .toggleLock, .goToSlide(index: 99), .toggleTimer(slot: 1)] {
            #expect(environment.perform(action, origin: .remote(deviceID: "GIA")) == .ignored("unavailable"))
            #expect(environment.perform(action, origin: .keyboard) == .ignored("unavailable"))
        }
    }

    @Test("Kết quả đổi sang giao thức remote")
    func outcomeMapping() {
        #expect(RemoteBridge.result(.applied) == .applied)
        #expect(RemoteBridge.result(.ignored("locked")) == .ignored("locked"))
    }

    @Test("Remote mặc định tắt: không có tham số khởi động thì không nghe cổng nào")
    func offByDefault() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(!environment.remoteWeb.isRunning)
        #expect(environment.remoteWeb.status == .stopped)
    }
}
