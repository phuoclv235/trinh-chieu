import Foundation

/// Cảnh một dòng gửi lên phòng Zoom (TZ.18 mục 3.3), dựng từ cảnh đã xuất bản. Không bao giờ chứa hình nhận về từ
/// Zoom. Chỉ đọc cảnh và `provider`, không đọc `ShowState`.
public enum ZoomSendScene {
    /// Khung vẽ mặc định của luồng camera.
    public static let defaultCanvas = PixelSize(width: 1280, height: 720)

    @MainActor
    public static func scene(
        for line: ZoomSendLine, name: String, publication: ScenePublication, canvas: PixelSize = defaultCanvas,
        provider: any ShowContentProvider
    ) -> RenderScene {
        switch line.source {
        case .output(.program):
            return withoutZoomFeeds(publication.program)
        case .output:
            // "Hình gửi Zoom" vốn đã bỏ nguồn Zoom.
            return publication.broadcast
        case .camera(let id):
            return camera(
                id: id, ref: provider.inputRef(for: id), name: name, canvas: canvas,
                revision: publication.program.revision)
        }
    }

    /// Cảnh Màn LED đã bỏ mọi lớp hình Zoom không phải lớp camera, và mọi hình Zoom ghim ở lớp khác, để Sân khấu Zoom trên LED không quay vòng lên phòng.
    /// Bỏ xong không còn lớp nào thì nền đen.
    static func withoutZoomFeeds(_ scene: RenderScene) -> RenderScene {
        var result = scene
        result.layers = scene.layers.compactMap { layer in
            if layer.kind == .zoom {
                return SceneResolver.isCameraLayer(layer) ? layer : nil
            }
            // L9: Sân khấu, cửa sổ Zoom ghim ở Nền hay Lớp phủ cũng là hình nhận về từ phòng: bỏ mục đó.
            var kept = layer
            kept.items = layer.items.filter { item in
                if case .input(let ref, _, _) = item, ref.id.isZoom { return false }
                return true
            }
            return kept.items.isEmpty && !layer.items.isEmpty ? nil : kept
        }
        if result.layers.isEmpty {
            result.layers = [blackLayer(canvas: scene.canvasSize)]
        }
        return result
    }

    /// Camera phủ kín khung trên nền đen; máy không có camera đó thì thẻ tên giữa khung (cắm lại là có hình ở lần xuất
    /// bản sau).
    static func camera(id: InputSourceID, ref: InputRef?, name: String, canvas: PixelSize, revision: UInt64)
        -> RenderScene
    {
        let full = PixelRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
        var layers = [blackLayer(canvas: canvas)]
        if let ref {
            // Hình sạch: không mang vùng cắt nguồn hay tách nền của bố cục.
            let clean = InputRef(id: ref.id, crop: ref.crop)
            layers.append(
                RenderLayer(
                    kind: .zoom, contentID: UUID(hashing: "zoom-send:camera:\(ref.id.rawValue)"),
                    items: [.input(clean, frame: full, fit: .fill)]))
        } else {
            let style = TextStyle(fontWeight: 500, fontSize: (canvas.height * 0.05).rounded(), color: RGBA.white)
            let band = PixelRect(
                x: canvas.width * 0.1, y: canvas.height * 0.4, width: canvas.width * 0.8,
                height: canvas.height * 0.2)
            layers.append(
                RenderLayer(
                    kind: .slide, contentID: UUID(hashing: "zoom-send:name:\(id.rawValue)"),
                    items: [
                        .text(
                            TextBlock(string: name, style: ResolvedTextStyle(style), autoFit: .none, maxLines: 1),
                            frame: band)
                    ]))
        }
        return RenderScene(revision: revision, canvasSize: canvas, layers: layers)
    }

    static func blackLayer(canvas: PixelSize) -> RenderLayer {
        RenderLayer(
            kind: .background, contentID: UUID(hashing: "zoom-send:black"),
            items: [.color(.black, frame: PixelRect(x: 0, y: 0, width: canvas.width, height: canvas.height))])
    }
}
