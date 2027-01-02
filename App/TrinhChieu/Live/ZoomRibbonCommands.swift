import CoreModel
import Foundation

/// Dải Zoom dưới màn LED (TB.6 PR 2, `plans/giai-doan-2/TB.6-dai-zoom-duoi-led.md`): bật tắt dải (`⌃⌘U`, nút ở ô Zoom,
/// ⌘K, Bảng bấm nhanh, remote web), sửa kiểu dải. Kiểu lưu ở cài đặt máy (``AppSettings/zoomRibbon``, đi theo
/// `.tccfg`) và chép vào thiết lập của lõi mỗi lần đổi, nên chữ trên LED, ô xem trước và dải đổi cùng lúc.
extension AppEnvironment {
    /// Lớp Zoom đang ở kiểu Dải dưới LED.
    var isZoomRibbonLive: Bool { show?.state.zoomRibbon == true }

    /// Bật được dải: đã vào phòng Zoom bằng Cầu nối (dải dùng hình nhận riêng qua Cầu nối, không dùng chụp cửa sổ).
    /// Bản Debug có ``RibbonSample`` thì bật được cả ngoài phòng (hình mẫu).
    var canShowZoomRibbon: Bool { zoomMeeting.isInMeeting || RibbonSample.enabled }

    /// Bật hoặc gỡ dải. Lõi bỏ qua khi chưa vào phòng bằng Cầu nối (`.ignored(.notFound)`).
    ///
    /// Một lần bấm là dải lên, kể cả khi lớp Zoom chưa lên màn (LED F4 tắt; Phuoc chọn 2027-01-01): nguồn Sân khấu
    /// chỉ có trong danh sách nguồn sau lần bấm F4 đầu, nên đăng ký nó trước khi gửi lệnh. Đang Tập dượt thì lõi vẫn
    /// giữ LED thật như mọi lệnh khác.
    @discardableResult
    func setZoomRibbon(_ on: Bool) -> Bool {
        if on, canShowZoomRibbon, content?.inputs[.zoomFeed(.stage)] == nil {
            content?.inputs[.zoomFeed(.stage)] = InputRef(id: .zoomFeed(.stage))
        }
        let applied = send(.setZoomRibbon(on)) == .applied
        if applied, on {
            applyRibbonSampleFrameIfNeeded()
            publishRibbonSampleIfNeeded()
        }
        syncZoomRibbon()
        return applied
    }

    /// `⌃⌘U`: dải đang lên thì gỡ, chưa thì đưa lên.
    @discardableResult
    func toggleZoomRibbon() -> Bool {
        setZoomRibbon(!isZoomRibbonLive)
    }

    /// Kiểu dải đang dùng.
    var zoomRibbonStyle: ZoomRibbonStyle { settings.value.zoomRibbon }

    /// Sửa kiểu dải: có hiệu lực ngay trên LED, xem trước và bộ dựng dải.
    func updateZoomRibbonStyle(_ style: ZoomRibbonStyle) {
        guard style != settings.value.zoomRibbon else { return }
        settings.value.zoomRibbon = style
        show?.updateSettings(showSettings)
        show?.tick()
        syncZoomRibbon()
    }

    /// Chỗ của dải trên Màn LED theo khung vẽ, phần khuất và kiểu hiện tại (kể cả khi dải chưa lên, để bộ dựng sẵn cỡ).
    var zoomRibbonPlacement: ZoomRibbonPlacement {
        let canvas = outputCanvas(for: .program) ?? PixelSize(width: 3840, height: 2160)
        return ZoomRibbonPlacement.make(
            canvas: canvas, area: viewingArea(for: .program), style: settings.value.zoomRibbon)
    }

    /// Đưa trạng thái, kiểu và cỡ dải cho phòng Zoom và bộ dựng. Gọi sau mỗi lệnh, khi đổi kiểu, khung vẽ, phần khuất;
    /// nhịp chọn luồng của phòng Zoom cũng tự hỏi ``isZoomRibbonLive`` (lệnh đi đường khác như khôi phục sau crash).
    func syncZoomRibbon() {
        let band = zoomRibbonPlacement.band
        zoomRibbon.setSize(PixelSize(width: band.width, height: band.height))
        zoomRibbon.setStyle(settings.value.zoomRibbon)
        // Chưa dựng lõi (đang mở, chạy test): chưa tạo phòng Zoom (tạo là đọc Keychain).
        guard engine != nil else { return }
        zoomMeeting.setRibbonStyle(settings.value.zoomRibbon)
        zoomMeeting.setRibbonActive(isZoomRibbonLive)
    }
}
