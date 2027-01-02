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
        if on, !isZoomRibbonLive { zoomRibbon.markRequested() }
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

    /// Chỗ của dải trên Màn LED theo khung vẽ, phần khuất, kiểu và vị trí đã chỉnh ở Cảnh đang dùng (kể cả khi dải chưa
    /// lên, để bộ dựng sẵn cỡ).
    var zoomRibbonPlacement: ZoomRibbonPlacement {
        if let show, let content {
            return ZoomRibbonPlacement(band: SceneResolver().zoomRibbonBand(state: show.state, provider: content))
        }
        let canvas = outputCanvas(for: .program) ?? PixelSize(width: 3840, height: 2160)
        return ZoomRibbonPlacement.make(
            canvas: canvas, area: viewingArea(for: .program), style: settings.value.zoomRibbon)
    }

    /// Vị trí đã chỉnh của dải ở Cảnh đang dùng (Chỉnh vị trí ⌃⌘K); `nil` là dải ở chỗ mặc định của kiểu.
    private var ribbonLookPlacement: (look: UUID, placement: LivePlacement)? {
        let look = currentLookID(for: .program)
        return settings.value.livePlacements.placement(look: look, layer: .ribbon).map { (look, $0) }
    }

    /// Cỡ khung ở bảng kiểu Dải: chiều cao dải theo chiều cao màn. Cảnh đã chỉnh vị trí dải thì đổi cao khối đó (giữ mép
    /// dưới), chưa chỉnh thì đổi cỡ mặc định của kiểu.
    var ribbonTileHeight: Double {
        get {
            guard ribbonLookPlacement != nil else { return zoomRibbonStyle.tileHeight }
            let canvas = outputCanvas(for: .program) ?? PixelSize(width: 3840, height: 2160)
            return zoomRibbonPlacement.band.height / max(canvas.height, 1)
        }
        set {
            guard let (look, placement) = ribbonLookPlacement else {
                var style = zoomRibbonStyle
                style.tileHeight = newValue
                updateZoomRibbonStyle(style)
                return
            }
            let canvas = outputCanvas(for: .program) ?? PixelSize(width: 3840, height: 2160)
            let area = viewingArea(for: .program).rect(in: canvas)
            guard area.height > 0 else { return }
            var frame = placement.frame
            let bottom = frame.y + frame.height
            frame.height = newValue * canvas.height / area.height
            frame.y = bottom - frame.height
            setLivePlacement(LivePlacement(frame: frame, bleed: placement.bleed), layer: .ribbon, lookID: look)
        }
    }

    /// "Tràn xuống phần khuất" ở bảng kiểu Dải: theo khối dải của Cảnh đang dùng nếu đã chỉnh, không thì theo kiểu.
    var ribbonBleeds: Bool {
        get { ribbonLookPlacement?.placement.bleed ?? zoomRibbonStyle.entersBlindZone }
        set {
            guard let (look, placement) = ribbonLookPlacement else {
                var style = zoomRibbonStyle
                style.entersBlindZone = newValue
                updateZoomRibbonStyle(style)
                return
            }
            setLivePlacement(LivePlacement(frame: placement.frame, bleed: newValue), layer: .ribbon, lookID: look)
        }
    }

    /// Cỡ bộ dựng dải theo Cảnh đang dùng: mỗi Cảnh nhớ chỗ và cỡ dải riêng, lệnh nào đổi Cảnh (kể cả lõi tự đổi khi
    /// bật Zoom) thì dải dựng lại đúng cỡ, không bị kéo giãn.
    func syncZoomRibbonSize() {
        guard isZoomRibbonLive else { return }
        let band = zoomRibbonPlacement.band
        zoomRibbon.setSize(PixelSize(width: band.width, height: band.height))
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
