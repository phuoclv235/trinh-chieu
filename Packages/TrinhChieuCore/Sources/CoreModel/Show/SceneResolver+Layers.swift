import Foundation

// Cảnh đầu ra nhiều lớp và bộ lọc (TB.3 PR 2).
//
// Bố cục có lớp thêm (ảnh, mảng màu, lớp phủ, một nguồn vào ở nhiều vùng) hoặc có vùng lọc, mờ đi theo đường này:
// mỗi vùng đang hiện một lớp, mang `key` là mã vùng và `effects` khi có bộ lọc. Bố cục khác đi đường cũ, nên mọi cảnh
// hiện có không đổi một byte.

extension SceneResolver {
    /// `true` khi bố cục cần đường nhiều lớp: có vùng ảnh, mảng màu, lớp phủ, nền hay một nguồn vào ở hơn một vùng,
    /// hoặc một vùng có bộ lọc hay độ mờ dưới 1.
    nonisolated static func usesLayers(_ look: OutputLook) -> Bool {
        var inputs: Set<InputSourceID> = []
        var backgrounds = 0
        for region in look.regions {
            if !region.filters.isNone || region.opacity < 1 {
                return true
            }
            switch region.component {
            case .foreground, .clip, .image, .color:
                return true
            case .input(let id):
                if !inputs.insert(id).inserted {
                    return true
                }
            case .background:
                // Nền ở hơn một vùng (nhân bản vùng): chỉ đường nhiều lớp vẽ được mọi vùng.
                backgrounds += 1
                if backgrounds > 1 {
                    return true
                }
            case .slide, .captions:
                continue
            }
        }
        return false
    }

    /// Các lớp của bố cục nhiều lớp, theo thứ tự vùng. Phụ đề thêm sau cùng (`addCaptions`), luôn trên mọi lớp để
    /// không bao giờ bị che. Bố cục không có vùng `foreground` thì lớp phủ phủ kín khung vẽ, trên mọi lớp vùng.
    func layeredLayers(
        look: OutputLook, area: ViewingArea, state: ShowState, live: LiveContext, theme: Theme,
        provider: any ShowContentProvider, now: Date, gate: InputGate
    ) -> [RenderLayer] {
        let canvas = look.canvasSize
        let background = state.layers[.background]
        var input: InputRef?
        let cameras = regionCameras(in: look, provider: provider)
        if case .input(let ref)? = state.layers[.zoom] {
            // Nguồn vào ở lớp Zoom riêng (T1.25). Mọi vùng của nguồn đang ẩn thì như không ghim. Camera đã có vùng
            // trong bố cục (TV.2) thì vẽ theo vùng, không vẽ hai lần.
            let regions = look.regions(for: .input(ref.id))
            let hidden = !regions.isEmpty && regions.allSatisfy { !$0.visible }
            let byRegion = cameras.values.contains { $0.id == ref.id }
            let allowed = gate.allows(ref.id, onZoomLayer: true, provider: provider)
            input = allowed && !hidden && !byRegion ? stageCropped(ref, state: state, provider: provider) : nil
        }
        if background == nil {
            backgroundPlayback = nil
        }
        // Bố cục không có vùng cho nguồn: nguồn phủ kín vùng xem chính, ngay trên lớp chữ (T1.25). Nguồn đục phủ kín
        // cả khung vẽ thì khỏi vẽ nền trang.
        let implicitInput = input.flatMap { ref -> PixelRect? in
            guard look.regions(for: .input(ref.id)).isEmpty else { return nil }
            return look.implicitPlacement(for: .input(ref.id), area: area).frame
        }
        // Luồng Zoom luôn giữ nền trang bên dưới (Phuoc 2026-12-10: "Nhớ cho lớp zoom trên lớp nền nha").
        let skipsBackground =
            input.map { !provider.isKeyed($0.id) && Self.inputCoversBackground($0.id, in: look, area: area) } ?? false
            || (implicitInput == PixelRect(size: canvas) && input?.id.keepsBackgroundUnder == false
                && input.map { !provider.isKeyed($0.id) } == true)
            || cameras.keys.contains { !provider.isKeyed($0) && Self.inputCoversBackground($0, in: look, area: area) }
        var layers: [RenderLayer] = []
        var placedOverlay = false
        var placedClip = false
        for region in look.regions where region.visible {
            let frame = look.placement(of: region, area: area).frame
            var layer: RenderLayer?
            switch region.component {
            case .background:
                guard !skipsBackground else {
                    continue
                }
                if Self.backgroundIsInput(state) {
                    // Nguồn vào ở Nền (T1.27).
                    layer = pinnedInputBackground(
                        state: state, look: look, frame: frame, fit: region.fit, cameras: cameras,
                        gate: gate, provider: provider, now: now)
                    break
                }
                guard let source = Self.backgroundSource(background, state: state, provider: provider, now: now)
                else {
                    continue
                }
                let (pageBackground, origin, startedAt) = source
                layer = backgroundLayer(
                    pageBackground, origin: origin, frame: frame, fit: region.fit, startedAt: startedAt,
                    muted: state.mediaMuted, provider: provider)
                layer?.contentID = Self.contentID(origin, in: look)
            case .input(let id) where id.isCamera && !OutputLook.isZoomPlacementRegion(region):
                guard let ref = cameras[id] else {
                    continue
                }
                layer = Self.cameraLayer(
                    ref, region: region, frame: frame, in: look, allowsCutout: provider.allowsCutout(ref.id))
            case .input(let id):
                guard let input, input.id == id else {
                    continue
                }
                var origin = Self.inputContentID(id)
                if look.region(for: region.component)?.id != region.id {
                    origin = UUID(hashing: "input:\(id.rawValue):region:\(region.id.uuidString)")
                }
                let item = RenderItem.input(input, frame: frame, fit: region.fit)
                layer = RenderLayer(kind: .zoom, contentID: Self.contentID(origin, in: look), items: [item])
            case .slide:
                guard case .slide(let slideID)? = state.layers[.slide], let position = state.live,
                    let entry = live.entry, entry.slide.id == slideID
                else {
                    continue
                }
                let placed: [RenderItem]
                if region.textLayout == .band {
                    placed = bandItems(entry.slide, theme: theme, region: frame)
                    guard !placed.isEmpty else { continue }
                } else {
                    let transform = RegionTransform(content: theme.canvasSize, region: frame, fit: region.fit)
                    let items = slideItems(
                        entry.slide, theme: theme, wentLiveAt: position.wentLiveAt, muted: state.mediaMuted,
                        provider: provider)
                    placed = items.map { $0.transformed(by: transform) }
                }
                layer = RenderLayer(
                    kind: .slide, contentID: Self.contentID(slideID, in: look), items: placed,
                    textMotion: provider.textMotionChoice.resolve(theme.textMotion))
            case .captions:
                continue
            case .clip:
                placedClip = true
                layer = clipLayer(
                    state: state, look: look, area: area, provider: provider, region: frame, fit: region.fit)
            case .foreground:
                placedOverlay = true
                layer = overlayLayer(
                    state: state, look: look, area: area, provider: provider, frame: frame, fit: region.fit,
                    cameras: cameras, gate: gate)
            case .image(let media):
                // Ảnh mất: bỏ lớp, không vẽ ô trống lên đầu ra. Video làm lớp riêng chưa có (giai đoạn 3).
                guard let url = locate(media, provider: provider), !Self.isVideo(url) else {
                    continue
                }
                let item = RenderItem.image(MediaRef(id: media), frame: frame, fit: region.fit)
                let origin = UUID(hashing: "look-image:\(region.id.uuidString):\(media.rawValue)")
                layer = RenderLayer(kind: .overlay, contentID: Self.contentID(origin, in: look), items: [item])
            case .color(let color):
                let origin = UUID(hashing: "look-color:\(region.id.uuidString):\(color.hexString)")
                let item = RenderItem.color(color, frame: frame)
                layer = RenderLayer(kind: .overlay, contentID: Self.contentID(origin, in: look), items: [item])
            }
            if let layer {
                layers.append(Self.styled(layer, region: region, frame: frame, canvas: canvas))
            }
        }
        // Zoom luôn trên chữ (T1.25), kể cả khi bố cục đặt vùng nguồn dưới vùng chữ.
        Self.liftZoom(&layers)
        if let input, let frame = implicitInput {
            let item = RenderItem.input(input, frame: frame, fit: .fill)
            let contentID = Self.contentID(Self.inputContentID(input.id), in: look)
            Self.insertZoom(RenderLayer(kind: .zoom, contentID: contentID, items: [item]), into: &layers)
        }
        let overlayKey = look.regions.first { $0.visible && $0.component == .foreground }?.id
        // Bố cục có vùng Clip mà mọi vùng đang ẩn: không hiện clip (không về phủ kín).
        if !placedClip && look.region(for: .clip) == nil {
            Self.insertClip(
                clipLayer(state: state, look: look, area: area, provider: provider), into: &layers,
                overlayKey: placedOverlay ? overlayKey : nil)
        }
        if !placedOverlay,
            let overlay = overlayLayer(
                state: state, look: look, area: area, provider: provider, cameras: cameras, gate: gate)
        {
            layers.append(overlay)
        }
        return layers
    }

    /// `true` khi một vùng đặc của nguồn `id` phủ kín khung vẽ (kể cả phần khuất, TB.4), nằm trên vùng nền: không cần
    /// vẽ nền trang bên dưới.
    nonisolated static func inputCoversBackground(
        _ id: InputSourceID, in look: OutputLook, area: ViewingArea = .full
    ) -> Bool {
        guard !id.keepsBackgroundUnder,
            let backgroundIndex = look.regions.firstIndex(where: { $0.component == .background })
        else {
            return false
        }
        let canvas = PixelRect(size: look.canvasSize)
        return look.regions.enumerated().contains { index, region in
            index > backgroundIndex && region.visible && region.component == .input(id)
                && LookEditing.isFullCanvas(region.frame) && LookEditing.isOpaque(region)
                && region.filters.crop == .zero && look.placement(of: region, area: area).frame == canvas
        }
    }

    // MARK: - Bộ lọc

    /// Gắn `key` (mã vùng), vùng nguồn của mục ảnh, video, nguồn vào (cắt, lật) và `effects` (độ mờ, chỉnh màu, làm
    /// mờ, bo góc, vùng cắt) theo vùng `region` có khung điểm ảnh `frame`. Bộ lọc kẹp lại trước khi dùng; trang chiếu
    /// và phụ đề không bao giờ mờ hay lật. Chỉ thông số bộ lọc đổi thì `contentID` giữ nguyên (không hoà tan lại).
    nonisolated static func styled(
        _ layer: RenderLayer, region: LookRegion, frame: PixelRect, canvas: PixelSize
    ) -> RenderLayer {
        var layer = layer
        layer.key = region.id
        let filters = region.filters.clamped(for: region.component)
        let source = sourceRect(filters)
        var hasPlainItems = false
        layer.items = layer.items.map { item in
            switch item {
            case .image(var media, let itemFrame, let fit):
                media.source = source
                return .image(media, frame: itemFrame, fit: fit)
            case .video(var video, let itemFrame, let fit):
                video.media.source = source
                return .video(video, frame: itemFrame, fit: fit)
            case .input(var input, let itemFrame, let fit):
                input.source = source
                return .input(input, frame: itemFrame, fit: fit)
            case .color, .text:
                hasPlainItems = true
                return item
            }
        }
        // Phụ đề: vùng của lớp là vùng các mục (dải ngang tràn bề rộng khung vẽ), không phải khung vùng.
        let area = region.component == .captions ? bounds(of: layer.items) ?? frame : frame
        var clip = area
        let crop = filters.crop
        if hasPlainItems && crop != .zero {
            // Mảng màu, chữ: cắt bằng vùng cắt của lớp, vì không có vùng nguồn.
            clip = PixelRect(
                x: clip.x + clip.width * crop.left, y: clip.y + clip.height * crop.top,
                width: clip.width * (1 - crop.left - crop.right), height: clip.height * (1 - crop.top - crop.bottom))
        }
        let opacity = region.opacity.isFinite ? min(max(region.opacity, 0), 1) : 1
        let adjust = ColorAdjust(
            brightness: filters.brightness, contrast: filters.contrast, saturation: filters.saturation)
        let colorAdjust = adjust == ColorAdjust() ? nil : adjust
        let blur = filters.blurRadius * canvas.height / 1080
        let corner = filters.cornerRadius * min(clip.width, clip.height)
        let unit = canvas.height / 1080
        let border =
            filters.borderWidth > 0 && filters.borderColor.alpha > 0
            ? LayerBorder(width: filters.borderWidth * unit, color: filters.borderColor) : nil
        let shadow =
            filters.shadowRadius > 0 && filters.shadowOpacity > 0
            ? LayerShadow(
                radius: filters.shadowRadius * unit, offset: filters.shadowOffset * unit,
                opacity: filters.shadowOpacity) : nil
        let outlined = border != nil || shadow != nil
        guard opacity < 1 || colorAdjust != nil || blur > 0 || corner > 0 || clip != area || outlined else {
            return layer
        }
        layer.effects = LayerEffects(
            opacity: opacity, colorAdjust: colorAdjust, blurRadius: blur, cornerRadius: corner, clip: clip,
            border: border, shadow: shadow)
        return layer
    }

    /// Vùng nguồn theo phần cắt bốn cạnh, lật ngang là bề rộng âm (mép trái của vùng nằm ở mép phải). `nil` khi không
    /// cắt, không lật.
    nonisolated static func sourceRect(_ filters: LookFilters) -> UnitRect? {
        let crop = filters.crop
        guard crop != .zero || filters.flipHorizontal else {
            return nil
        }
        let width = 1 - crop.left - crop.right
        let height = 1 - crop.top - crop.bottom
        if filters.flipHorizontal {
            return UnitRect(x: crop.left + width, y: crop.top, width: -width, height: height)
        }
        return UnitRect(x: crop.left, y: crop.top, width: width, height: height)
    }

    /// Hình chữ nhật bao các mục, hoặc `nil` khi không có mục.
    nonisolated static func bounds(of items: [RenderItem]) -> PixelRect? {
        let frames = items.map(\.frame)
        guard let first = frames.first else {
            return nil
        }
        var left = first.x
        var top = first.y
        var right = first.x + first.width
        var bottom = first.y + first.height
        for frame in frames.dropFirst() {
            left = min(left, frame.x)
            top = min(top, frame.y)
            right = max(right, frame.x + frame.width)
            bottom = max(bottom, frame.y + frame.height)
        }
        return PixelRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

extension RenderItem {
    /// Khung điểm ảnh của mục.
    var frame: PixelRect {
        switch self {
        case .color(_, let frame), .image(_, let frame, _), .video(_, let frame, _), .text(_, let frame),
            .input(_, let frame, _):
            return frame
        }
    }
}
