import Foundation

/// Hình dáng của Sân khấu Zoom theo khối Zoom trên Màn LED (sửa lỗi "to nhỏ vùng Zoom trên LED chưa được", Phuoc
/// 2026-12-28).
///
/// Sân khấu dựng trên một mặt cố định ``surface`` (1920 × 1080). Trước đây người luôn được xếp trong 1920 × 900 phía
/// trên rồi cả mặt được "lấp đầy" vào khối Zoom: khối hẹp hay gần vuông thì người hai bên bị cắt, khối nào cũng dư một
/// dải trống ở đáy (mặt dựng tự chừa phần khuất, trong khi khối đã nằm trong vùng xem chính). Nay lõi tính phần mặt dựng
/// cùng tỉ lệ với khối (``crop``, gắn vào ``InputRef/crop`` của nguồn Sân khấu) và chỗ xếp người (``area``, phần của
/// khối trong vùng xem chính); Mac giao ``area`` cho ``StageDirector`` nên người được xếp lại vừa đúng khối.
public struct ZoomStageCanvas: Sendable, Hashable {
    /// Mặt dựng Sân khấu, điểm ảnh.
    public static let surface = PixelSize(width: 1920, height: 1080)
    /// Cạnh ngắn nhất của phần mặt dựng được dùng: khối rất dẹt hay rất hẹp vẫn còn đủ điểm ảnh để vẽ người.
    public static let minimumSide: Double = 120
    /// Như trước bản sửa: cả mặt dựng, xếp người ở 5/6 phía trên.
    public static let standard = ZoomStageCanvas(
        crop: .full, area: PixelRect(x: 0, y: 0, width: surface.width, height: (surface.height * 5 / 6).rounded()))

    /// Phần mặt dựng hiện lên khối Zoom, toạ độ chuẩn hoá theo ``surface``. Cùng tỉ lệ với khối nên "lấp đầy" không cắt.
    public var crop: UnitRect
    /// Chỗ xếp người, điểm ảnh của ``surface``: trong ``crop``, trừ phần khối tràn xuống phần khuất.
    public var area: PixelRect

    public init(crop: UnitRect, area: PixelRect) {
        self.crop = crop
        self.area = area
    }

    /// Mặt dựng cho khối Zoom vẽ ở `frame` (điểm ảnh khung vẽ của đầu ra), người phải nằm trọn trong `safeFrame` (phần
    /// trong vùng xem chính, ``RegionPlacement/safeFrame``). Khối không hợp lệ thì ``standard``.
    public static func fitting(frame: PixelRect, safeFrame: PixelRect) -> ZoomStageCanvas {
        let values = [
            frame.x, frame.y, frame.width, frame.height, safeFrame.x, safeFrame.y, safeFrame.width, safeFrame.height,
        ]
        guard values.allSatisfy(\.isFinite), frame.width > 0, frame.height > 0 else {
            return .standard
        }
        let full = surface
        let aspect = frame.width / frame.height
        var width = full.width
        var height = full.width / aspect
        if height > full.height {
            height = full.height
            width = full.height * aspect
        }
        width = min(full.width, max(minimumSide, width.rounded()))
        height = min(full.height, max(minimumSide, height.rounded()))
        // Giữa theo chiều ngang, sát mép trên (phần dư ở đáy mặt dựng, như phần khuất cũ).
        let cropX = ((full.width - width) / 2).rounded(.down)
        let cropRect = PixelRect(x: cropX, y: 0, width: width, height: height)

        // Phần an toàn của khối, theo tỉ lệ của khối, rồi đặt vào phần mặt dựng.
        func unit(_ value: Double, _ origin: Double, _ length: Double) -> Double {
            min(max((value - origin) / length, 0), 1)
        }
        let left = unit(safeFrame.x, frame.x, frame.width)
        let right = unit(safeFrame.x + safeFrame.width, frame.x, frame.width)
        let top = unit(safeFrame.y, frame.y, frame.height)
        let bottom = unit(safeFrame.y + safeFrame.height, frame.y, frame.height)
        var area = PixelRect(
            x: (cropRect.x + left * width).rounded(), y: (top * height).rounded(),
            width: ((right - left) * width).rounded(), height: ((bottom - top) * height).rounded())
        if area.width < 1 || area.height < 1 {
            area = cropRect
        }
        let crop = UnitRect(
            x: cropRect.x / full.width, y: 0, width: width / full.width, height: height / full.height)
        return ZoomStageCanvas(crop: crop, area: area)
    }
}

extension SceneResolver {
    /// Mặt dựng Sân khấu Zoom theo khối Zoom trên Màn LED lúc này: Cảnh đầu ra chính, Vị trí trực tiếp đã chỉnh, vùng
    /// xem chính. Tính cả khi Sân khấu chưa lên LED (chỗ nó sẽ lên), để lần bật đầu tiên đã đúng dáng.
    public func zoomStageCanvas(state: ShowState, provider: any ShowContentProvider) -> ZoomStageCanvas {
        let target = OutputTarget.program
        let id = InputSourceID.zoomFeed(.stage)
        let live = LiveContext(state: state, provider: provider)
        let theme = provider.theme(live.sequence?.themeID)
        let stored = storedLook(for: target, state: state, provider: provider, theme: theme)
        let look = stored.applying(state.settings.livePlacements.placements(look: stored.id), zoomInput: id)
        if look.region(for: .input(id))?.visible == false {
            return .standard
        }
        let placement = look.inputPlacement(for: id, area: provider.viewingArea(for: target))
        return .fitting(frame: placement.frame, safeFrame: placement.safeFrame)
    }

    /// Nguồn Sân khấu Zoom chỉ lấy phần mặt dựng cùng dáng với khối Zoom trên LED (``ZoomStageCanvas/crop``); nguồn khác
    /// giữ nguyên.
    func stageCropped(_ ref: InputRef, state: ShowState, provider: any ShowContentProvider) -> InputRef {
        guard ref.id == .zoomFeed(.stage) else {
            return ref
        }
        var cropped = ref
        cropped.crop = zoomStageCanvas(state: state, provider: provider).crop
        return cropped
    }
}
