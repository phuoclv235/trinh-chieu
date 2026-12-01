import CoreGraphics
import CoreModel
import Foundation
import RenderEngine
import Testing

@testable import TrinhChieu

/// Cửa sổ phát (TZ.1): cỡ mặc định theo `backingScaleFactor`, tình trạng cho đèn "Phát", cài đặt đọc khoan dung.
@Suite("Cửa sổ phát")
struct BroadcastWindowTests {
    private let fullHD = PixelSize(width: 1920, height: 1080)

    @Test("Màn 2x: 1920×1080 điểm ảnh là 960×540 điểm")
    func contentSizeOnRetina() {
        #expect(
            BroadcastWindow.defaultContentSize(pixelSize: fullHD, backingScale: 2) == CGSize(width: 960, height: 540))
    }

    @Test("Màn 1x: đúng bằng số điểm ảnh")
    func contentSizeOnStandard() {
        #expect(
            BroadcastWindow.defaultContentSize(pixelSize: fullHD, backingScale: 1) == CGSize(width: 1920, height: 1080))
    }

    @Test("Hệ số màn lỗi (0) coi như 1x")
    func contentSizeWithZeroScale() {
        let size = BroadcastWindow.defaultContentSize(pixelSize: PixelSize(width: 1280, height: 720), backingScale: 0)
        #expect(size == CGSize(width: 1280, height: 720))
    }

    @Test("Khung mặc định ở góc dưới phải, cách mép 24 điểm, giữ 16:9 khi màn nhỏ")
    func defaultFrameBottomRight() {
        let visible = CGRect(x: 0, y: 40, width: 1728, height: 1077)
        let frame = BroadcastWindow.defaultFrame(contentSize: CGSize(width: 960, height: 540), in: visible)
        #expect(frame == CGRect(x: 1728 - 960 - 24, y: 64, width: 960, height: 540))
        let narrow = BroadcastWindow.defaultFrame(
            contentSize: CGSize(width: 1920, height: 1080), in: CGRect(x: 0, y: 0, width: 1000, height: 800))
        #expect(narrow.width == 952)
        #expect(abs(narrow.height - 952 * 9 / 16) < 0.001)
    }

    @Test("Đủ 1280×720 điểm ảnh thật thì đang phát")
    func healthLive() {
        #expect(BroadcastWindow.health(contentPixels: PixelSize(width: 1280, height: 720), isVisible: true) == .live)
        #expect(BroadcastWindow.health(contentPixels: fullHD, isVisible: true) == .live)
    }

    @Test("Hẹp hoặc thấp hơn 1280×720 thì báo quá nhỏ")
    func healthTooSmall() {
        let narrow = PixelSize(width: 1279, height: 720)
        let short = PixelSize(width: 1280, height: 719)
        #expect(BroadcastWindow.health(contentPixels: narrow, isVisible: true) == .tooSmall(narrow))
        #expect(BroadcastWindow.health(contentPixels: short, isVisible: true) == .tooSmall(short))
    }

    @Test("Ứng dụng bị ẩn thì báo ẩn, kể cả khi cửa sổ đủ lớn")
    func healthHidden() {
        #expect(BroadcastWindow.health(contentPixels: fullHD, isVisible: false) == .hidden)
    }

    @Test("Tình trạng cho đèn: tắt thì ẩn đèn; đang phát không có vấn đề; còn lại có vấn đề")
    func statusLamp() {
        #expect(!BroadcastStatus.off.isVisible)
        #expect(BroadcastStatus.live.isVisible && !BroadcastStatus.live.hasProblem)
        #expect(BroadcastStatus(.tooSmall(PixelSize(width: 960, height: 540))).hasProblem)
        #expect(BroadcastStatus(.hidden) == .hidden)
        #expect(BroadcastStatus.failed("x").hasProblem)
    }

    @Test("Cỡ hình: 1080 và 720 hợp lệ; giá trị khác về 1920×1080")
    func pixelSizeFromHeight() {
        #expect(BroadcastWindowSettings(pixelHeight: 1080).pixelSize == fullHD)
        #expect(BroadcastWindowSettings(pixelHeight: 720).pixelSize == PixelSize(width: 1280, height: 720))
        #expect(BroadcastWindowSettings(pixelHeight: 900).pixelSize == fullHD)
    }

    @Test("Cài đặt cũ không có trường cửa sổ phát: tắt, 1080, chưa có khung; các trường khác giữ nguyên")
    func decodesOldSettings() throws {
        let json = #"{"advanceToNextItem":false,"defaultTranslation":"vi1925"}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.broadcastWindow == BroadcastWindowSettings())
        #expect(settings.advanceToNextItem == false)
        #expect(settings.defaultTranslation == "vi1925")
    }

    @Test("Trường cửa sổ phát hỏng một phần: phần hỏng về mặc định, phần đúng giữ")
    func decodesPartialBroadcastSettings() throws {
        let json = #"{"broadcastWindow":{"enabled":true,"pixelHeight":"lớn"}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.broadcastWindow.enabled)
        #expect(settings.broadcastWindow.pixelHeight == 1080)
        #expect(settings.broadcastWindow.frame == nil)
    }

    @Test("Lưu rồi đọc lại giữ đủ khung cửa sổ")
    func roundTrip() throws {
        var settings = AppSettings()
        settings.broadcastWindow = BroadcastWindowSettings(
            enabled: true, pixelHeight: 720, frame: CGRect(x: 100, y: 80, width: 640, height: 360))
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data).broadcastWindow == settings.broadcastWindow)
    }
}
