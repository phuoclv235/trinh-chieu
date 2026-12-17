import AppKit
import CoreModel
import Foundation
import LiveCaption
import Testing

@testable import TrinhChieu

/// TP.7 PR 2 và TP.6: trang phụ đề trên điện thoại, nút CC Zoom phía ứng dụng.
@Suite("Phụ đề lên điện thoại và CC Zoom")
@MainActor
struct CaptionWebBridgeTests {
    private func makeEnvironment() throws -> (AppEnvironment, UserDefaults, String) {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (AppEnvironment(settings: SettingsStore(defaults: defaults)), defaults, suite)
    }

    @Test("Mặc định tắt: không mở cổng; tắt khi chưa bật không sập")
    func offByDefault() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(!environment.settings.value.captionPage.enabled)
        environment.captionWeb.startIfEnabled(environment)
        #expect(!environment.captionWeb.isEnabled)
        #expect(environment.webHost.status == .stopped)
        environment.captionWeb.stop(environment)
        environment.captionWeb.feed(.init())
        environment.captionWeb.source(id: UUID(), text: "Lời gốc")
        environment.captionWeb.interpretation(running: true, resting: false)
        #expect(environment.captionWeb.url == nil)
    }

    @Test("Cài đặt đọc khoan dung: trường hỏng về mặc định, số người xem kẹp 50 đến 1.000")
    func settingsDecoding() throws {
        let broken = Data(#"{"captionPage":{"enabled":"có","maxViewers":5}}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: broken)
        #expect(!decoded.captionPage.enabled)
        #expect(decoded.captionPage.maxViewers == 50)
        let good = Data(#"{"captionPage":{"enabled":true,"maxViewers":5000}}"#.utf8)
        let value = try JSONDecoder().decode(AppSettings.self, from: good)
        #expect(value.captionPage.enabled)
        #expect(value.captionPage.maxViewers == 1_000)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).captionPage == CaptionPageSettings())
    }

    @Test("Cảnh báo chỉ khi không mở được cổng")
    func problemText() {
        #expect(CaptionWebBridge.problem(.stopped) == nil)
        #expect(CaptionWebBridge.problem(.listening(port: 8_717)) == nil)
        #expect(CaptionWebBridge.problem(.failed("Cổng bận.")) != nil)
    }

    @Test("CC Zoom: địa chỉ lạ bị từ chối kèm lời báo, không bật; tắt không sập")
    func zoomEndpoint() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        let bridge = environment.zoomCaptions
        #expect(bridge.setEndpoint(pasted: "https://example.com/closedcaption?id=1", environment: environment) != nil)
        #expect(!bridge.isOn)
        #expect(bridge.setEndpoint(pasted: "", environment: environment) != nil)
        let accepted = bridge.setEndpoint(
            pasted: "https://wmcc.zoom.us/closedcaption?id=123&ns=abc&expire=1", environment: environment)
        #expect(accepted == nil)
        #expect(bridge.isOn)
        #expect(bridge.host == "wmcc.zoom.us")
        #expect(!bridge.statusText.contains("ns=abc"))
        bridge.clear()
        #expect(!bridge.isOn)
    }

    @Test("Thẻ mã QR: ảnh PNG 3840 × 2160 trong suốt ngoài thẻ")
    func qrCard() throws {
        let file = try #require(QRCardImage.write(url: "http://192.168.1.20:8717/"))
        let image = try #require(NSImage(contentsOf: file))
        let rep = try #require(image.representations.first)
        #expect(rep.pixelsWide == 3_840)
        #expect(rep.pixelsHigh == 2_160)
        #expect(rep.hasAlpha)
    }
}
