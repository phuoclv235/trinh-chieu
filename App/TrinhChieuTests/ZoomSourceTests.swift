import CoreGraphics
import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// Nguồn Zoom (TZ.3): tự chọn cửa sổ, cài đặt, khung cắt, phím F5.
@Suite("Nguồn Zoom")
struct ZoomSourceTests {
    @Test("Chỉ một cửa sổ: chọn luôn")
    func autoPickSingle() {
        #expect(ZoomSourceController.autoPick([(id: 7, title: "Cuộc họp Zoom")], remembered: nil) == 7)
    }

    @Test("Nhiều cửa sổ, đúng một cửa sổ trùng tiêu đề lần trước: chọn cửa sổ đó")
    func autoPickRemembered() {
        let windows: [(id: CGWindowID, title: String)] = [(1, "Zoom"), (2, "Cuộc họp Zoom")]
        #expect(ZoomSourceController.autoPick(windows, remembered: "Cuộc họp Zoom") == 2)
    }

    @Test("Nhiều cửa sổ không rõ: để bạn chọn")
    func autoPickAmbiguous() {
        let windows: [(id: CGWindowID, title: String)] = [(1, "Zoom"), (2, "Zoom")]
        #expect(ZoomSourceController.autoPick(windows, remembered: "Zoom") == nil)
        #expect(ZoomSourceController.autoPick(windows, remembered: nil) == nil)
        #expect(ZoomSourceController.autoPick([], remembered: nil) == nil)
    }

    @Test("Cài đặt cũ không có Nguồn Zoom: toàn cửa sổ, chưa chọn cửa sổ")
    func decodesOldSettings() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(settings.zoomSource == ZoomSourceSettings())
        #expect(settings.zoomSource.crop == .full)
    }

    @Test("Vùng cắt lưu rồi đọc lại đúng")
    func roundTrip() throws {
        var settings = AppSettings()
        settings.zoomSource = ZoomSourceSettings(crop: ZoomSourceSettings.zoomBarsCrop, windowTitle: "Cuộc họp Zoom")
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.zoomSource == settings.zoomSource)
    }

    @Test("Đặt sẵn bỏ thanh Zoom: 8% trên, 10% dưới")
    func zoomBarsPreset() {
        let crop = ZoomSourceSettings.zoomBarsCrop
        #expect(crop.y == 0.08)
        #expect(abs((1 - crop.y - crop.height) - 0.10) < 1e-9)
    }

    @Test("Khoá 16:9: vùng cắt rộng quá thì thu chiều ngang, giữ tâm, không vượt khung")
    func lockTo16by9() {
        let image = CGSize(width: 1600, height: 1000)
        let locked = ZoomCropEditor.lockTo16by9(.full, imageSize: image)
        let width = locked.width * image.width
        let height = locked.height * image.height
        #expect(abs(width / height - 16.0 / 9.0) < 0.001)
        #expect(locked.x >= 0 && locked.x + locked.width <= 1.000_001)
        #expect(locked.y >= 0 && locked.y + locked.height <= 1.000_001)
    }

    @Test("F5 là bật, tắt Nguồn Zoom; có modifier thì không")
    func f5Key() {
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f5, modifiers: []) == .toggleZoomSource)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f5, modifiers: .command) == nil)
    }
}
