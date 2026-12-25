import Foundation

// Cảnh "camera + lời" (TV.2): vùng camera luôn bật và "Chữ dàn theo vùng".

extension SceneResolver {
    /// Camera theo vùng của bố cục: mã trong vùng (kể cả bí danh `camera-main`) tới tham chiếu thật, chỉ vùng đang hiện
    /// và camera có trên máy (`inputRef(for:)` trả được). Vùng camera vẽ ở mọi đầu ra dùng bố cục, không cần ghim, kể
    /// cả cửa sổ phát (hình gửi Zoom); nguồn Zoom thì vẫn chỉ hiện khi ghim. Vùng do Chỉnh vị trí thêm cho camera đang
    /// ghim không tính (``OutputLook/isZoomPlacementRegion(_:)``).
    func regionCameras(in look: OutputLook, provider: any ShowContentProvider) -> [InputSourceID: InputRef] {
        var result: [InputSourceID: InputRef] = [:]
        for region in look.regions where region.visible && !OutputLook.isZoomPlacementRegion(region) {
            guard case .input(let id) = region.component, id.isCamera, result[id] == nil,
                let ref = provider.inputRef(for: id)
            else {
                continue
            }
            result[id] = ref
        }
        return result
    }

    /// Lớp của một vùng camera: tầng `zoom` (phím bật tắt lớp Zoom giữ nghĩa), `contentID` theo mã **thật** của camera
    /// nên đổi Camera chính có chuyển cảnh, đổi trang thì không nháy. Vùng thứ hai trở đi của cùng thành phần có mã
    /// riêng theo vùng.
    ///
    /// Tách nền (TV.5), mờ phông (TV.6): vùng xin **và** camera của máy cho phép (`allowsCutout`) thì tham chiếu mang
    /// `cutout` (và mức mờ), `contentID` đổi theo để bật tắt công tắc có chuyển cảnh mềm; ngược lại vẽ nguyên khung.
    static func cameraLayer(
        _ ref: InputRef, region: LookRegion, frame: PixelRect, in look: OutputLook, allowsCutout: Bool = false
    ) -> RenderLayer {
        var ref = ref
        ref.cutout = allowsCutout && region.isCameraCutout ? region.cutout : nil
        // Mờ phông (TV.6): mức đi theo vùng; đổi mức cũng có chuyển cảnh mềm như bật tắt.
        ref.backdropBlur = ref.cutout == .blur ? (region.backdropBlur ?? .medium) : nil
        var origin = inputContentID(ref.id)
        if look.region(for: region.component)?.id != region.id {
            origin = UUID(hashing: "input:\(ref.id.rawValue):region:\(region.id.uuidString)")
        }
        if let cutout = ref.cutout {
            origin = UUID(hashing: "\(origin.uuidString):cutout:\(cutout.rawValue)")
        }
        if let level = ref.backdropBlur {
            origin = UUID(hashing: "\(origin.uuidString):blur:\(level.rawValue)")
        }
        let item = RenderItem.input(ref, frame: frame, fit: region.fit)
        return RenderLayer(kind: .zoom, contentID: contentID(origin, in: look), items: [item])
    }

    /// Lớp chỉ mang hình camera: giữ đúng thứ tự vùng, không bị ``liftZoom(_:)`` đưa lên trên chữ.
    nonisolated static func isCameraLayer(_ layer: RenderLayer) -> Bool {
        !layer.items.isEmpty
            && layer.items.allSatisfy { item in
                if case .input(let ref, _, _) = item {
                    return ref.id.isCamera
                }
                return false
            }
    }

    // MARK: - Chữ dàn theo vùng

    /// Lề trong của dải chữ, theo tỉ lệ bề rộng và chiều cao vùng.
    nonisolated static let bandInset = (horizontal: 0.04, vertical: 0.08)
    /// Cỡ chữ gốc trước khi co, theo chiều cao vùng.
    nonisolated static let bandFontShare = 0.26
    /// Hộp nền thêm khi kiểu chữ chưa có hộp: đen, đục 55%, bo góc 2% chiều cao vùng.
    nonisolated static let bandBoxAlpha: UInt8 = 140
    nonisolated static let bandCornerShare = 0.02
    /// Co nhỏ nhất của dải chữ: chữ dài vẫn nằm gọn trong dải thay vì tràn.
    nonisolated static let bandMinScale = 0.15

    /// "Chữ dàn theo vùng" (TV.2): chỉ lấy chữ của trang theo thứ tự, gộp thành một khối (cách nhau một dòng trống),
    /// căn giữa, co cho vừa vùng `region` trừ lề trong. Lời song ngữ giữ hai khối: lời chính trên, lời dịch dưới. Bỏ ảnh,
    /// video, mảng màu. Không có chữ thì không có mục nào (kể cả hộp nền).
    func bandItems(_ slide: Slide, theme: Theme, region: PixelRect) -> [RenderItem] {
        var mains: [String] = []
        var translations: [String] = []
        var first: TextStyle?
        var tabular = false
        for case .text(let element) in slide.elements {
            let base = element.slot.map { theme.slots[$0] } ?? theme.slots.body
            let style = element.style.map { base.style.applying($0) } ?? base.style
            let text = dynamic(element.text)
            guard !text.allSatisfy(\.isWhitespace) else {
                continue
            }
            if first == nil {
                first = style
            }
            tabular = tabular || DynamicText.hasTimeTags(element.text)
            if let parts = BilingualLyrics.split(text) {
                mains.append(Self.transformed(parts.main, style.transform))
                translations.append(Self.transformed(parts.translation, style.transform))
            } else {
                mains.append(Self.transformed(text, style.transform))
            }
        }
        guard let first, region.width > 0, region.height > 0, region.width.isFinite, region.height.isFinite else {
            return []
        }
        let inner = PixelRect(
            x: region.x + region.width * Self.bandInset.horizontal,
            y: region.y + region.height * Self.bandInset.vertical,
            width: region.width * (1 - 2 * Self.bandInset.horizontal),
            height: region.height * (1 - 2 * Self.bandInset.vertical))
        var resolved = ResolvedTextStyle(first)
        resolved.tabularDigits = tabular
        resolved.alignment = .center
        resolved.verticalAlignment = .middle
        resolved.fontSize = region.height * Self.bandFontShare
        if resolved.box.color.alpha == 0 {
            let pad = region.height * Self.bandInset.vertical / 2
            resolved.box = TextBox(
                color: RGBA(red: 0, green: 0, blue: 0, alpha: Self.bandBoxAlpha),
                padding: EdgeInsets(top: pad, right: pad * 2, bottom: pad, left: pad * 2),
                cornerRadius: region.height * Self.bandCornerShare)
        }
        let fit = AutoFit(mode: .shrink, minScale: Self.bandMinScale)
        let main = mains.joined(separator: "\n\n")
        let translation = translations.joined(separator: "\n\n")
        guard !translation.isEmpty else {
            return [.text(TextBlock(string: main, style: resolved, autoFit: fit, maxLines: nil), frame: inner)]
        }
        let frames = BilingualLyrics.frames(in: inner, mainFontSize: resolved.fontSize)
        let styles = BilingualLyrics.styles(resolved)
        return [
            .text(TextBlock(string: main, style: styles.main, autoFit: fit, maxLines: nil), frame: frames.main),
            .text(
                TextBlock(string: translation, style: styles.translation, autoFit: fit, maxLines: nil),
                frame: frames.translation),
        ]
    }
}
