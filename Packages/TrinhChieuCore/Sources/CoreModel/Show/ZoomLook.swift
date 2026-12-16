import Foundation

/// Bản ghi trả lại Cảnh Màn LED khi tắt Zoom (Phuoc 2026-12-16: "Có cue khi bấm nguồn zoom với scene chưa", chọn A).
/// Bật Zoom thì Màn LED đổi sang ``ShowSettings/zoomLookID`` và ghi lại Cảnh cũ; tắt Zoom thì trả về Cảnh cũ, chỉ khi
/// Màn LED vẫn còn ở Cảnh Zoom (bạn hay mục đã tự đổi Cảnh trong lúc Zoom bật thì giữ nguyên).
public struct ZoomLookRestore: Sendable, Equatable, Codable {
    /// Cảnh Màn LED trước khi bật Zoom; `nil` là Cảnh mặc định của đầu ra.
    public var previousLookID: UUID?
    /// Cảnh đã đổi sang khi bật Zoom.
    public var lookID: UUID

    public init(previousLookID: UUID?, lookID: UUID) {
        self.previousLookID = previousLookID
        self.lookID = lookID
    }
}

extension InputSourceID {
    /// Nguồn Zoom: chụp cửa sổ Zoom hoặc hình nhận qua Cầu nối (Sân khấu, người đang nói, chia sẻ, từng người).
    public var isZoom: Bool {
        self == .zoomWindow || zoomFeed != nil
    }
}

/// Phông Zoom (Phuoc 2026-12-16, chọn theo khuyến nghị): khi nguồn Zoom đang trên Màn LED, Nền và Trang chiếu bên dưới
/// khung Zoom mờ và tối đi để làm phông cho hình Zoom; Cảnh có nền riêng vẫn giữ nền đó, chỉ mờ và tối. Tắt Zoom (lớp
/// Zoom rời cảnh) là rõ lại. Chỉ áp cho đầu ra chính (và bản xem trước của nó); cửa sổ phát không mang hình Zoom.
public enum ZoomBackdrop {
    /// Bán kính làm mờ trên khung vẽ cao 1080 điểm ảnh; khung khác nhân theo chiều cao.
    public static let blurRadius1080: Double = 28
    /// Phần sáng giữ lại (0...1): 0,55 là tối đi 45%.
    public static let brightness: Double = 0.55
    /// Trang chiếu chỉ mờ, tối khi khung Zoom chiếm từ phần này của khung vẽ trở lên (Sân khấu, toàn màn). Cảnh chia
    /// đôi (nguồn một bên, chữ một bên) giữ chữ rõ để đọc; Nền vẫn mờ, tối.
    public static let slideCoverage: Double = 0.85
}

extension SceneResolver {
    /// Áp phông Zoom lên `scene` khi trong cảnh có lớp Zoom mang hình nguồn và thiết lập đang bật. Lớp đã có bộ lọc
    /// (Cảnh đầu ra soạn sẵn) giữ bộ lọc của nó: mờ lấy mức lớn hơn, độ đục nhân thêm.
    nonisolated static func applyZoomBackdrop(to scene: inout RenderScene, settings: ShowSettings) {
        guard settings.zoomBackdrop, scene.canvasSize.width > 0, scene.canvasSize.height > 0 else {
            return
        }
        var coveredArea = 0.0
        var hasZoom = false
        // Lớp camera (TV.2) cũng mang kiểu `.zoom` nhưng không phải hình Zoom: không làm mờ chữ dải dưới camera.
        for layer in scene.layers where layer.kind == .zoom && !isCameraLayer(layer) {
            for item in layer.items {
                guard case .input(_, let frame, _) = item else {
                    continue
                }
                hasZoom = true
                let width = min(frame.x + frame.width, scene.canvasSize.width) - max(frame.x, 0)
                let height = min(frame.y + frame.height, scene.canvasSize.height) - max(frame.y, 0)
                coveredArea += max(width, 0) * max(height, 0)
            }
        }
        guard hasZoom else {
            return
        }
        let coverage = coveredArea / (scene.canvasSize.width * scene.canvasSize.height)
        let blur = ZoomBackdrop.blurRadius1080 * scene.canvasSize.height / 1080
        for index in scene.layers.indices {
            switch scene.layers[index].kind {
            case .background:
                break
            case .slide where coverage >= ZoomBackdrop.slideCoverage:
                break
            default:
                continue
            }
            var effects = scene.layers[index].effects ?? LayerEffects()
            effects.blurRadius = max(effects.blurRadius, blur)
            effects.opacity = min(max(effects.opacity, 0), 1) * ZoomBackdrop.brightness
            scene.layers[index].effects = effects
        }
    }
}
