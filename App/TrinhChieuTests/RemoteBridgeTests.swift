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

    @Test("Remote mặc định tắt: chưa bật ở Cài đặt > Từ xa thì không nghe cổng nào")
    func offByDefault() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(!environment.settings.value.remoteWeb.enabled)
        environment.remoteWeb.startIfEnabled(environment)
        #expect(!environment.remoteWeb.isRunning)
        #expect(environment.remoteWeb.status == .stopped)
    }

    @Test("X5: tắt công tắc thì dừng hẳn, lưu cài đặt, không còn mã ghép")
    func switchOff() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        environment.remoteWeb.setEnabled(false, environment: environment)
        #expect(!environment.settings.value.remoteWeb.enabled)
        #expect(!environment.remoteWeb.isRunning)
        environment.remoteWeb.beginPairing(role: .operator)
        #expect(environment.remoteWeb.pairing == nil)
    }

    @Test("X5: cảnh báo chỉ khi không mở được hay mất danh sách thiết bị")
    func problemText() {
        #expect(RemoteBridge.problem(status: .stopped, devicesUnreadable: true) == nil)
        #expect(RemoteBridge.problem(status: .listening(port: 8_717), devicesUnreadable: false) == nil)
        #expect(RemoteBridge.problem(status: .listening(port: 8_717), devicesUnreadable: true) != nil)
        // D10: Keychain chưa trả lời thì báo đang đọc lại, không bảo ghép lại.
        let waiting = RemoteBridge.problem(
            status: .listening(port: 8_717), devicesUnreadable: false, devicesUnavailable: true)
        #expect(waiting?.contains("đọc lại") == true)
        let failed = RemoteBridge.problem(status: .failed("Cổng 8717 tới 8726 đều bận."), devicesUnreadable: false)
        #expect(failed?.contains("Trình chiếu vẫn chạy bình thường") == true)
    }

    @Test("X5: cài đặt Từ xa đọc khoan dung, mặc định tắt và Chỉ sang trang")
    func settingsDecode() throws {
        let broken = Data(#"{"remoteWeb":{"enabled":"có","defaultRole":"admin"}}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: broken)
        #expect(settings.remoteWeb == RemoteWebSettings())
        let good = Data(#"{"remoteWeb":{"enabled":true,"defaultRole":"operator"}}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: good)
        #expect(decoded.remoteWeb == RemoteWebSettings(enabled: true, defaultRole: .operator))
    }

    @Test("X5: mã QR dựng được, chữ rỗng vẫn không sập")
    func qrCode() {
        #expect(QRCodeRenderer.image(for: "http://192.168.1.20:8717/remote/#c=481072") != nil)
        _ = QRCodeRenderer.image(for: "")
    }
}
