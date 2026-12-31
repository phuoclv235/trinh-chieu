import Foundation

/// Biến `ShowState` thành ba cảnh: đầu ra chính, cửa sổ phát và màn hình nhắc. Đây là nơi duy nhất quyết định
/// "nội dung trông ra sao"; `RenderEngine` chỉ vẽ. Chỉ đọc dữ liệu qua `ShowContentProvider` (`sequence`, `theme`,
/// `mediaURL`, `plan`).
///
/// Đầu ra chính:
/// - Cảnh đầu ra (`OutputLook`) đang áp quyết định khung vẽ, vùng và thứ tự lớp. Chưa chọn thì là "Toàn màn" trên
///   khung vẽ đặt cho đầu ra, không đặt thì `canvasSize` của mẫu áp cho trang đang chiếu (không có trang thì của mẫu
///   mặc định): cảnh giống hệt trước khi có Cảnh đầu ra.
/// - Lớp trang soạn trên khung vẽ của mẫu được co (`RegionTransform`) và căn giữa vào vùng `slide`.
/// - Lớp nền phủ vùng `background` (theo `fit` của vùng, mặc định `fill`; riêng trang media đơn thì `fit`). Video
///   nền giữ `playbackID` chừng nào lớp nền còn cùng nguồn (`origin`) và cùng media, nên đổi trang chữ cùng nền
///   không làm video chạy lại từ đầu.
/// - Media ghim từ khung Media (T1.17): ghim ở lớp nền thì thay nền theo trang, video chạy từ lúc ghim; ghim ở lớp
///   phủ thì thêm lớp `overlay` trên lớp trang, dưới phụ đề.
/// - Lớp trang: phần tử theo thứ tự; chữ có ô mẫu lấy khung và kiểu của ô rồi áp phần đè; chữ không ô mẫu lấy khung
///   của phần tử và kiểu `body` của mẫu áp phần đè. Media không còn trên đĩa thì bỏ phần tử và ghi log một lần.
/// - Chuyển cảnh là của mẫu.
///
/// Cửa sổ phát: dựng như đầu ra chính với Cảnh đầu ra và khung vẽ của chính nó; cùng bố cục, cùng khung vẽ thì dùng
/// lại cảnh của đầu ra chính.
///
/// Phụ đề (TP.1): mỗi nơi trong `state.captions.visible` có dòng cho ngôn ngữ của nó thì thêm một lớp `message` ở
/// cuối cảnh, trong vùng của ``captionFrame(for:state:provider:theme:)``, theo kiểu của nơi đó (``CaptionStyle``).
///
/// Màn hình nhắc: bố cục cố định 1920x1080 nền đen (xem ``StageLayout``); có phụ đề thì vùng ghi chú nhường chỗ.
///
/// Bộ dựng nhớ lần phát video nền gần nhất để giữ `playbackID`, nên mỗi `ShowController` dùng một bộ dựng riêng.
/// Đóng băng và tập dượt không ảnh hưởng bộ dựng (controller lo).
@MainActor public final class SceneResolver: SceneResolving {
    /// Họ phông của đồng hồ màn hình nhắc: phông hệ thống với chữ số đều (mỗi chữ số rộng bằng nhau), để đồng hồ
    /// không rung khi đổi giây. `RenderEngine` ánh xạ sang `NSFont.monospacedDigitSystemFont`.
    public nonisolated static let monospacedDigitFontFamily = "system-monospaced-digits"

    private let log: any LogSink
    let calendar: Calendar
    /// Lần phát video nền đang dùng.
    var backgroundPlayback: BackgroundPlayback?
    /// Media đã báo mất, để không ghi log lặp lại mỗi giây.
    private var reportedMissingMedia: Set<MediaID> = []
    /// Giây còn lại của video đang phát, do bộ phát báo về (TD.5 PR 2). `nil`: chưa biết, thẻ `{{video}}` rỗng.
    public var videoRemaining: Double?
    /// Giây còn lại của bản nhạc ở lớp Âm thanh, do bộ phát báo về. `nil`: chưa biết, thẻ `{{audio}}` rỗng.
    public var audioRemaining: Double?
    /// Dữ liệu của lần dựng đang chạy, để tính chữ động. Ngữ cảnh đầy đủ chỉ dựng khi gặp ô chữ có thẻ.
    private var dynamicInput: (state: ShowState, live: LiveContext, provider: any ShowContentProvider, now: Date)?
    private var dynamicContext: DynamicContext?

    /// - Parameters:
    ///   - log: nơi ghi media bị mất.
    ///   - timeZone: múi giờ của đồng hồ trên màn hình nhắc.
    public init(log: any LogSink = NullLogSink(), timeZone: TimeZone = .current) {
        self.log = log
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
    }

    public func resolve(state: ShowState, provider: any ShowContentProvider, now: Date) -> ScenePublication {
        let live = LiveContext(state: state, provider: provider)
        dynamicInput = (state, live, provider, now)
        dynamicContext = nil
        defer {
            dynamicInput = nil
            dynamicContext = nil
        }
        let theme = provider.theme(live.sequence?.themeID)
        let programLook = activeLook(for: .program, state: state, provider: provider, theme: theme)
        let programArea = effectiveArea(for: .program, look: programLook, state: state, provider: provider)
        var base = outputScene(
            look: programLook, area: programArea, state: state, live: live, theme: theme,
            provider: provider, now: now, gate: .all)
        let ribbon = Self.ribbonPlacement(
            state: state, canvas: programLook.canvasSize, area: provider.viewingArea(for: .program),
            look: programLook.id)
        if let ribbon {
            Self.placeZoomRibbon(ribbon, in: &base, state: state, look: programLook, provider: provider)
        }
        var broadcast = base
        if !Self.broadcastSharesLook(state: state, provider: provider) {
            // Cửa sổ phát không mang hình Zoom (không quay vòng lại Zoom), mặc định cũng không mang nguồn ở lớp Zoom:
            // dựng riêng, nền theo trang. Bật "Gửi cả nguồn vào lên Zoom" thì giữ nguồn không phải hình họp.
            let look = activeLook(for: .broadcast, state: state, provider: provider, theme: theme)
            broadcast = outputScene(
                look: look, area: provider.viewingArea(for: .broadcast), state: state, live: live, theme: theme,
                provider: provider, now: now, gate: .broadcast(sendInputs: provider.broadcastOverrides.sendInputs))
        }
        var program = base
        if ribbon == nil {
            // Dải Zoom (TB.6) không làm tối nền: nền và chữ giữ rõ.
            Self.applyZoomBackdrop(to: &program, settings: state.settings)
        }
        // TB.5: khối đếm ngược trên Lớp phủ, dưới phụ đề; không lên màn hình nhắc.
        addLedCountdown(to: &program, area: programArea, state: state, now: now)
        addLedCountdown(to: &broadcast, area: provider.viewingArea(for: .broadcast), state: state, now: now)
        addCaptions(to: &program, target: .program, state: state, provider: provider, theme: theme)
        addCaptions(to: &broadcast, target: .broadcast, state: state, provider: provider, theme: theme)
        var stage = stageScene(state: state, live: live, theme: theme, provider: provider, now: now)
        if state.looks[.stage] != nil {
            stage = lookStageScene(
                prompt: stage, state: state, live: live, theme: theme, provider: provider, now: now)
        }
        let paused = Self.pausedVideos(state: state)
        if !paused.isEmpty {
            // Một chỗ cho mọi đầu ra: cảnh của đầu ra và của bản xem trước là một, nên xem trước dừng y như LED.
            program.markPaused(paused)
            broadcast.markPaused(paused)
            stage.markPaused(paused)
        }
        let seeks = Self.seekedVideos(state: state)
        if !seeks.isEmpty {
            // T1.24: cùng một chỗ như tạm dừng, nên xem trước tua y như LED.
            program.markSeeks(seeks)
            broadcast.markSeeks(seeks)
            stage.markSeeks(seeks)
        }
        // N7: Nền chuyển động đứng yên trên Cửa sổ phát (hình gửi Zoom) cho chữ nét, nhẹ bộ mã hoá. Sau tạm dừng và
        // tua để không bị hai bước đó ghi đè; LED và màn hình nhắc vẫn chuyển động.
        broadcast.markGeneratedStill(provider: provider)
        broadcast.applyBroadcastOverrides(provider.broadcastOverrides, provider: provider)
        // Morph lớp (Phuoc chọn A 2026-12-28): Màn LED và hình gửi Zoom; màn hình nhắc nhảy thẳng. Đặt ở đây để cảnh Xem
        // thử và cảnh thật giống nhau.
        let morph = state.settings.sceneMorph
        program.morph = morph
        broadcast.morph = morph
        return ScenePublication(program: program, broadcast: broadcast, stage: stage)
    }

    /// Hình Zoom cho màn hình nhắc: nguồn Zoom đang trên LED nếu có; không thì Sân khấu Zoom (`zoom-stage`, khi đã vào
    /// phòng bằng Cầu nối), người đang nói, rồi hình chụp cửa sổ Zoom.
    static func stageZoomRef(state: ShowState, provider: any ShowContentProvider) -> InputRef? {
        if let pinned = state.pinnedInput, pinned.id == .zoomWindow || pinned.id.zoomFeed != nil {
            return pinned
        }
        let order: [InputSourceID] = [.zoomFeed(.stage), .zoomFeed(.speaker), .zoomWindow]
        for id in order {
            if let ref = provider.inputRef(for: id) {
                return ref
            }
        }
        return nil
    }

    /// Vị trí dừng theo `playbackID` của các video ghim đang tạm dừng (T1.22).
    nonisolated static func pausedVideos(state: ShowState) -> [UUID: Double] {
        var result: [UUID: Double] = [:]
        for layer in LayerKind.pinnable {
            guard let transport = state.transport(of: layer), transport.isPaused else {
                continue
            }
            result[transport.playbackID] = transport.safeOffset
        }
        return result
    }

    /// Lần tua của video ghim còn hiệu lực, theo `playbackID` (T1.24). Mốc đã tạm dừng hay phát tiếp sau lần tua thì
    /// vị trí lấy từ mốc mới nhất, mã tua giữ nguyên.
    nonisolated static func seekedVideos(state: ShowState) -> [UUID: VideoSeek] {
        var result: [UUID: VideoSeek] = [:]
        for layer in LayerKind.pinnable {
            guard let transport = state.transport(of: layer), let id = transport.seekID else {
                continue
            }
            result[transport.playbackID] = VideoSeek(id: id, offset: transport.safeOffset, at: transport.startedAt)
        }
        return result
    }

    // MARK: - Đầu ra chính và cửa sổ phát

    /// Cửa sổ phát cùng Cảnh đầu ra, cùng khung vẽ đặt và cùng vùng xem chính với đầu ra chính, không ghim nguồn vào:
    /// dùng lại cảnh đã dựng.
    static func broadcastSharesLook(state: ShowState, provider: any ShowContentProvider) -> Bool {
        let gate = InputGate.broadcast(sendInputs: provider.broadcastOverrides.sendInputs)
        if case .input(let ref)? = state.layers[.zoom], !gate.allows(ref.id, onZoomLayer: true, provider: provider) {
            return false
        }
        // Nguồn mang hình họp ở Nền hay Lớp phủ (T1.27): hình gửi Zoom dựng riêng để không mang hình Zoom.
        for layer in [LayerKind.background, .overlay] {
            if case .input(let ref)? = state.layers[layer], !gate.allows(ref.id, onZoomLayer: false, provider: provider)
            {
                return false
            }
        }
        guard state.looks[.broadcast] == state.looks[.program] else {
            return false
        }
        guard provider.viewingArea(for: .broadcast) == provider.viewingArea(for: .program) else {
            return false
        }
        return provider.outputCanvas(for: .broadcast) == provider.outputCanvas(for: .program)
    }

    /// Cảnh theo Cảnh đầu ra `look` trên đầu ra có vùng xem chính `area` (TB.4): mọi vị trí đi qua
    /// ``OutputLook/placement(of:area:)`` hoặc ``OutputLook/implicitPlacement(for:area:)``.
    ///
    /// Nguồn vào đang ghim (`gate`, TZ.3): lớp `zoom` riêng (T1.25) gồm mục `.input` ở
    /// ``OutputLook/inputPlacement(for:area:)``, ngay trên lớp chữ, dưới Clip và lớp phủ; nền trang vẫn vẽ bên dưới trừ
    /// khi nguồn đục phủ kín khung vẽ. Bố cục có vùng nguồn đang ẩn thì không vẽ nguồn. `gate` không cho (cửa sổ phát
    /// mặc định, nguồn mang hình họp): bỏ nguồn ghim.
    ///
    /// Vùng camera (TV.2) luôn bật, ở mọi đầu ra kể cả cửa sổ phát: vẽ theo thứ tự vùng khi máy có camera đó
    /// (``regionCameras(in:provider:)``); camera vừa ghim vừa có vùng chỉ vẽ theo vùng.
    private func outputScene(
        look: OutputLook, area: ViewingArea, state: ShowState, live: LiveContext, theme: Theme,
        provider: any ShowContentProvider, now: Date, gate: InputGate
    ) -> RenderScene {
        if Self.usesLayers(look) {
            let layers = layeredLayers(
                look: look, area: area, state: state, live: live, theme: theme, provider: provider, now: now,
                gate: gate)
            guard !layers.isEmpty else {
                var scene = RenderScene.empty(canvas: look.canvasSize)
                scene.transition = theme.transition
                return scene
            }
            return RenderScene(canvasSize: look.canvasSize, layers: layers, transition: theme.transition)
        }
        let canvas = look.canvasSize
        let background = state.layers[.background]
        if background == nil {
            backgroundPlayback = nil
        }
        // Nguồn vào ở lớp Zoom riêng (T1.25): trên chữ, dưới Clip và lớp phủ. Vùng của nguồn đang ẩn thì không vẽ.
        var zoom: RenderLayer?
        let cameras = regionCameras(in: look, provider: provider)
        // P7: nguồn bật Khoá màu không đục.
        var inputCoversCanvas = cameras.keys.contains {
            !provider.isKeyed($0) && Self.inputCoversBackground($0, in: look, area: area)
        }
        if case .input(let input)? = state.layers[.zoom], gate.allows(input.id, onZoomLayer: true, provider: provider),
            look.region(for: .input(input.id))?.visible != false,
            !cameras.values.contains(where: { $0.id == input.id })
        {
            let frame = look.inputPlacement(for: input.id, area: area).frame
            let fit = look.region(for: .input(input.id))?.fit ?? .fill
            let contentID = Self.contentID(Self.inputContentID(input.id), in: look)
            let shaped = stageCropped(input, state: state, provider: provider)
            zoom = RenderLayer(kind: .zoom, contentID: contentID, items: [.input(shaped, frame: frame, fit: fit)])
            // Nguồn đục phủ kín: không cần vẽ nền trang bên dưới. Luồng Zoom thì luôn giữ nền.
            inputCoversCanvas =
                inputCoversCanvas
                || (frame == PixelRect(size: canvas) && !input.id.keepsBackgroundUnder && !provider.isKeyed(input.id))
        }
        var layers: [RenderLayer] = []
        for region in look.regions where region.visible {
            let frame = look.placement(of: region, area: area).frame
            switch region.component {
            case .background:
                guard !inputCoversCanvas else {
                    continue
                }
                if Self.backgroundIsInput(state) {
                    // Nguồn vào ở Nền (T1.27).
                    if let layer = pinnedInputBackground(
                        state: state, look: look, frame: frame, fit: region.fit, cameras: cameras,
                        gate: gate, provider: provider, now: now)
                    {
                        layers.append(layer)
                    }
                    continue
                }
                guard let source = Self.backgroundSource(background, state: state, provider: provider, now: now)
                else {
                    continue
                }
                let (pageBackground, origin, startedAt) = source
                let layer = backgroundLayer(
                    pageBackground, origin: origin, frame: frame, fit: region.fit, startedAt: startedAt,
                    muted: state.mediaMuted, provider: provider)
                guard var layer else {
                    continue
                }
                layer.contentID = Self.contentID(origin, in: look)
                layers.append(layer)
            case .input(let id):
                // Camera theo vùng (TV.2) vẽ tại chỗ; nguồn ghim chèn sau vòng này, đúng tầng (``insertZoom``).
                if let ref = cameras[id], !OutputLook.isZoomPlacementRegion(region) {
                    layers.append(
                        Self.cameraLayer(
                            ref, region: region, frame: frame, in: look,
                            allowsCutout: provider.allowsCutout(ref.id)))
                }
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
                layers.append(
                    RenderLayer(
                        kind: .slide, contentID: Self.contentID(slideID, in: look), items: placed,
                        textMotion: provider.textMotionChoice.resolve(theme.textMotion)))
            case .captions:
                // Phụ đề thêm sau cùng (`addCaptions`).
                continue
            case .foreground, .clip, .image, .color:
                // Lớp phủ theo vùng, lớp ảnh, mảng màu: vẽ từ TB.3 PR 2.
                continue
            }
        }
        Self.insertZoom(zoom, into: &layers)
        Self.insertClip(
            clipLayer(state: state, look: look, area: area, provider: provider), into: &layers, overlayKey: nil)
        if let overlay = overlayLayer(
            state: state, look: look, area: area, provider: provider, cameras: cameras, gate: gate)
        {
            layers.append(overlay)
        }
        guard !layers.isEmpty else {
            var scene = RenderScene.empty(canvas: canvas)
            scene.transition = theme.transition
            return scene
        }
        return RenderScene(canvasSize: canvas, layers: layers, transition: theme.transition)
    }

    /// Nền cần vẽ ở vùng `background`: nền theo trang (video tính từ lúc trang lên màn), hoặc media ghim từ khung Media
    /// (T1.17; mã gốc riêng cho mỗi lần ghim, video tính từ lúc ghim nên đổi trang không phát lại). Video ghim chỉ lặp
    /// khi Khi phát hết đang có hiệu lực là Lặp (T1.19).
    static func backgroundSource(
        _ layer: LayerState?, state: ShowState, provider: any ShowContentProvider, now: Date
    ) -> (SlideBackground, origin: UUID, startedAt: Date)? {
        switch layer {
        case .background(let value, let origin)?:
            return (value, origin, state.live?.wentLiveAt ?? now)
        case .media(let id, let since)?:
            let loop = pinnedEndAction(.background, media: id, state: state, provider: provider) == .loop
            return (.media(id, loop: loop), pinnedOrigin(id, since: since, layer: .background), since)
        default:
            return nil
        }
    }

    /// Mã gốc của một lần ghim media vào lớp: làm `contentID` của lớp và `playbackID` của video.
    nonisolated static func pinnedOrigin(_ id: MediaID, since: Date, layer: LayerKind) -> UUID {
        UUID(hashing: "pin:\(layer.rawValue):\(id.rawValue):\(stamp(since))")
    }

    /// Lớp phủ (T1.17): media ghim nằm trên lớp chữ, dưới phụ đề; không có `frame` (vùng `foreground` của Cảnh đầu
    /// ra, TB.3) thì phủ kín vùng xem chính (TB.4) theo kiểu "vừa khung" (giữ tỉ lệ, giữ trong suốt). Media không còn
    /// trên đĩa thì bỏ lớp và ghi log.
    ///
    /// Nguồn vào ở Lớp phủ (T1.27) dựng cùng chỗ đó (``pinnedLayerInput(_:state:cameras:gate:provider:)``).
    func overlayLayer(
        state: ShowState, look: OutputLook, area: ViewingArea, provider: any ShowContentProvider,
        frame: PixelRect? = nil, fit: ContentFit = .fit, cameras: [InputSourceID: InputRef] = [:],
        gate: InputGate = .all
    ) -> RenderLayer? {
        if case .input? = state.layers[.overlay] {
            guard
                let ref = Self.pinnedLayerInput(
                    .overlay, state: state, cameras: cameras, gate: gate, provider: provider)
            else {
                return nil
            }
            let frame = frame ?? look.implicitPlacement(for: .foreground, area: area).safeFrame
            return Self.inputOverlayLayer(ref, frame: frame, fit: fit, in: look)
        }
        guard case .media(let id, let since)? = state.layers[.overlay], let url = locate(id, provider: provider) else {
            return nil
        }
        let frame = frame ?? look.implicitPlacement(for: .foreground, area: area).safeFrame
        let origin = Self.pinnedOrigin(id, since: since, layer: .overlay)
        let item: RenderItem
        if Self.isVideo(url) {
            let loop = Self.pinnedEndAction(.overlay, media: id, state: state, provider: provider) == .loop
            let video = VideoRef(
                media: MediaRef(id: id), loop: loop, muted: state.mediaMuted, playbackID: origin, startedAt: since)
            item = .video(video, frame: frame, fit: fit)
        } else {
            item = .image(MediaRef(id: id), frame: frame, fit: fit)
        }
        return RenderLayer(kind: .overlay, contentID: Self.contentID(origin, in: look), items: [item])
    }

    /// Lớp Clip: media ghim nằm trên lớp chữ, dưới lớp phủ. Không có `region` thì phủ kín vùng xem chính (TB.4) kiểu
    /// "vừa khung" trên nền đen kín khung vẽ để chữ không lộ ra ở viền. Media không còn trên đĩa thì bỏ lớp.
    func clipLayer(
        state: ShowState, look: OutputLook, area: ViewingArea, provider: any ShowContentProvider,
        region: PixelRect? = nil, fit: ContentFit = .fit
    ) -> RenderLayer? {
        guard case .media(let id, let since)? = state.layers[.clip], let url = locate(id, provider: provider) else {
            return nil
        }
        let frame = region ?? look.implicitPlacement(for: .clip, area: area).safeFrame
        let origin = Self.pinnedOrigin(id, since: since, layer: .clip)
        let item: RenderItem
        if Self.isVideo(url) {
            let loop = Self.pinnedEndAction(.clip, media: id, state: state, provider: provider) == .loop
            let video = VideoRef(
                media: MediaRef(id: id), loop: loop, muted: state.mediaMuted, playbackID: origin, startedAt: since)
            item = .video(video, frame: frame, fit: fit)
        } else {
            item = .image(MediaRef(id: id), frame: frame, fit: fit)
        }
        // Theo vùng của cảnh: chỉ media, bạn tự bố cục. Phủ kín khung: thêm nền đen để chữ không lộ ở viền.
        let backing = PixelRect(size: look.canvasSize)
        let items = region == nil ? [RenderItem.color(.black, frame: backing), item] : [item]
        return RenderLayer(kind: .clip, contentID: Self.contentID(origin, in: look), items: items)
    }

    /// Chèn lớp Clip ngay trên lớp chữ và lớp Zoom; không có hai lớp này thì ngay dưới lớp phủ đặt theo vùng
    /// (`overlayKey`), không có nữa thì trên cùng (lớp phủ phủ kín khung thêm sau, vẫn nằm trên).
    nonisolated static func insertClip(_ clip: RenderLayer?, into layers: inout [RenderLayer], overlayKey: UUID?) {
        guard let clip else {
            return
        }
        if let slide = layers.lastIndex(where: { $0.kind == .slide || $0.kind == .zoom }) {
            layers.insert(clip, at: slide + 1)
        } else if let overlayKey, let overlay = layers.firstIndex(where: { $0.key == overlayKey }) {
            layers.insert(clip, at: overlay)
        } else {
            layers.append(clip)
        }
    }

    /// Chèn lớp Zoom (T1.25) ngay trên lớp chữ cuối cùng; không có lớp chữ thì ngay trên lớp nền cuối cùng, không có
    /// nữa thì dưới cùng. Gọi trước ``insertClip(_:into:overlayKey:)`` và trước khi thêm lớp phủ phủ kín khung.
    nonisolated static func insertZoom(_ zoom: RenderLayer?, into layers: inout [RenderLayer]) {
        guard let zoom else {
            return
        }
        if let anchor = layers.lastIndex(where: { $0.kind == .slide })
            ?? layers.lastIndex(where: { $0.kind == .background })
        {
            layers.insert(zoom, at: anchor + 1)
        } else {
            layers.insert(zoom, at: 0)
        }
    }

    /// Đưa các lớp Zoom nằm dưới lớp chữ cuối cùng lên ngay trên lớp chữ đó, giữ thứ tự giữa chúng (T1.25, Phuoc
    /// 2026-12-15: "cho Zoom lên trên lớp Trang chiếu"). Bố cục vẽ vùng nguồn dưới vùng chữ vẫn ra Zoom trên chữ.
    ///
    /// Camera theo vùng (TV.2) không bị đưa lên: vùng camera nằm dưới dải chữ thì chữ phải đè lên hình camera.
    nonisolated static func liftZoom(_ layers: inout [RenderLayer]) {
        guard let lastSlide = layers.lastIndex(where: { $0.kind == .slide }) else {
            return
        }
        func lifts(_ layer: RenderLayer) -> Bool {
            layer.kind == .zoom && !isCameraLayer(layer)
        }
        let lifted = layers[..<lastSlide].filter(lifts)
        guard !lifted.isEmpty else {
            return
        }
        var rest = layers.enumerated().filter { !($0.offset < lastSlide && lifts($0.element)) }.map(\.element)
        guard let anchor = rest.lastIndex(where: { $0.kind == .slide }) else {
            return
        }
        rest.insert(contentsOf: lifted, at: anchor + 1)
        layers = rest
    }

    /// Cảnh đầu ra đang áp cho `target`. Bố cục dựng sẵn dùng khung vẽ đặt cho đầu ra, không đặt thì khung vẽ của
    /// mẫu trình bày; bố cục tự tạo dùng khung vẽ của chính nó. Mã không còn thì về "Toàn màn".
    func activeLook(
        for target: OutputTarget, state: ShowState, provider: any ShowContentProvider, theme: Theme
    ) -> OutputLook {
        let look = storedLook(for: target, state: state, provider: provider, theme: theme)
        // P10: Vị trí trực tiếp chỉnh trên Màn LED; màn hình nhắc dùng chung Cảnh vẫn theo bố cục gốc (khối không lệch,
        // vùng Zoom kéo ra không tự hiện ở màn nhắc).
        guard target != .stage else { return look }
        return Self.applyingLivePlacements(to: look, state: state)
    }

    /// Cảnh `look` sau khi áp Vị trí trực tiếp đã chỉnh cho nó (``ShowSettings/livePlacements``): khối Zoom theo nguồn
    /// đang ở lớp Zoom, khối phụ đề. Chưa chỉnh thì trả nguyên Cảnh.
    nonisolated static func applyingLivePlacements(to look: OutputLook, state: ShowState) -> OutputLook {
        let placements = state.settings.livePlacements.placements(look: look.id)
        var zoomInput: InputSourceID?
        if case .input(let ref)? = state.layers[.zoom] {
            zoomInput = ref.id
        }
        return look.applying(placements, zoomInput: zoomInput)
    }

    /// Cảnh đầu ra của `target` như đã lưu, chưa áp Vị trí trực tiếp.
    func storedLook(
        for target: OutputTarget, state: ShowState, provider: any ShowContentProvider, theme: Theme
    ) -> OutputLook {
        let canvas = Self.validCanvas(provider.outputCanvas(for: target)) ?? theme.canvasSize
        guard let id = state.looks[target] else {
            return .fullScreen(canvas: canvas)
        }
        if let builtIn = OutputLook.builtIn(id: id, canvas: canvas) {
            return builtIn
        }
        guard let custom = provider.look(id) else {
            return .fullScreen(canvas: canvas)
        }
        return custom
    }

    static func validCanvas(_ size: PixelSize?) -> PixelSize? {
        guard let size, size.width.isFinite, size.height.isFinite,
            size.width >= OutputLook.minimumCanvasSide, size.height >= OutputLook.minimumCanvasSide
        else {
            return nil
        }
        return size
    }

    /// `contentID` của lớp trong một Cảnh đầu ra. "Toàn màn" giữ nguyên mã gốc (cảnh giống hệt trước TB.1); bố cục
    /// khác băm thêm mã bố cục, nên đổi bố cục thì lớp đổi mã và hoà tan theo chuyển cảnh của mẫu.
    static func contentID(_ origin: UUID, in look: OutputLook) -> UUID {
        guard look.id != OutputLook.fullScreenID else {
            return origin
        }
        return UUID(hashing: "look:\(look.id.uuidString):\(origin.uuidString)")
    }

    func backgroundLayer(
        _ background: SlideBackground, origin: UUID, frame: PixelRect, fit regionFit: ContentFit, startedAt: Date,
        muted forceMuted: Bool, provider: any ShowContentProvider
    ) -> RenderLayer? {
        switch background.kind {
        case .none:
            backgroundPlayback = nil
            return nil
        case .color:
            backgroundPlayback = nil
            let item = RenderItem.color(background.color ?? .black, frame: frame)
            return RenderLayer(kind: .background, contentID: origin, items: [item])
        case .media:
            guard let mediaID = background.mediaID, let url = locate(mediaID, provider: provider) else {
                backgroundPlayback = nil
                return nil
            }
            // Trang của nguồn media đơn có id là `contentUUID` của media: giữ nguyên tỉ lệ, không cắt.
            let fit: ContentFit = origin == mediaID.contentUUID ? .fit : regionFit
            let item: RenderItem
            if Self.isVideo(url) {
                let run = playback(origin: origin, mediaID: mediaID, startedAt: startedAt)
                let muted = (background.muted ?? false) || forceMuted
                let video = VideoRef(
                    media: MediaRef(id: mediaID), loop: background.loop ?? true, muted: muted,
                    playbackID: run.playbackID, startedAt: run.startedAt)
                item = .video(video, frame: frame, fit: fit)
            } else {
                backgroundPlayback = nil
                item = .image(MediaRef(id: mediaID), frame: frame, fit: fit)
            }
            return RenderLayer(kind: .background, contentID: origin, items: [item])
        }
    }

    /// Giữ lần phát nếu lớp nền vẫn cùng nguồn và cùng media; không thì mở lần phát mới bắt đầu từ `startedAt`.
    private func playback(origin: UUID, mediaID: MediaID, startedAt: Date) -> BackgroundPlayback {
        if let current = backgroundPlayback, current.origin == origin, current.mediaID == mediaID {
            return current
        }
        let playbackID = Self.backgroundPlaybackID(origin: origin, mediaID: mediaID, startedAt: startedAt)
        let playback = BackgroundPlayback(
            origin: origin, mediaID: mediaID, playbackID: playbackID, startedAt: startedAt)
        backgroundPlayback = playback
        return playback
    }

    func slideItems(
        _ slide: Slide, theme: Theme, wentLiveAt: Date, muted forceMuted: Bool, provider: any ShowContentProvider
    ) -> [RenderItem] {
        var items: [RenderItem] = []
        for element in slide.elements {
            switch element {
            case .text(let text):
                items.append(contentsOf: textItems(text, theme: theme))
            case .image(let image):
                guard locate(image.mediaID, provider: provider) != nil else {
                    continue
                }
                items.append(.image(MediaRef(id: image.mediaID), frame: image.frame, fit: image.fit))
            case .video(let video):
                guard locate(video.mediaID, provider: provider) != nil else {
                    continue
                }
                let playbackID = Self.slideVideoPlaybackID(elementID: video.id, wentLiveAt: wentLiveAt)
                let reference = VideoRef(
                    media: MediaRef(id: video.mediaID), loop: video.loop, muted: video.muted || forceMuted,
                    playbackID: playbackID, startedAt: wentLiveAt)
                items.append(.video(reference, frame: video.frame, fit: video.fit))
            case .shape(let shape):
                items.append(.color(shape.fill, frame: shape.frame))
            }
        }
        return items
    }

    /// Khối chữ của phần tử; chữ rỗng (chỉ có khoảng trắng) thì không vẽ, kể cả hộp nền. Lời song ngữ
    /// (``BilingualLyrics``) thành hai khối liền nhau, lời chính trên, lời dịch dưới, cụm đặt theo căn dọc của Mẫu.
    private func textItems(_ element: TextElement, theme: Theme) -> [RenderItem] {
        Self.textBlocks(element, theme: theme, expand: dynamic).map { .text($0.block, frame: $0.frame) }
    }

    /// Các khối chữ của một ô chữ đúng như lúc lên màn, kèm khung của từng khối. `expand` thay thẻ động
    /// (`{{clock}}`…); kiểm tra trước buổi nhóm (TD.8) truyền hàm giữ nguyên để đo chữ tràn mà không cần trạng thái.
    nonisolated static func textBlocks(
        _ element: TextElement, theme: Theme, expand: (String) -> String
    ) -> [(block: TextBlock, frame: PixelRect)] {
        let base: ThemeSlot
        let frame: PixelRect
        if let slot = element.slot {
            base = theme.slots[slot]
            frame = base.frame
        } else {
            base = theme.slots.body
            frame = element.frame
        }
        let style = element.style.map { base.style.applying($0) } ?? base.style
        let text = expand(element.text)
        guard !text.allSatisfy(\.isWhitespace) else {
            return []
        }
        var resolved = ResolvedTextStyle(style)
        // Ô chữ có thẻ thời gian: chữ số đều để chữ không nhảy ngang mỗi giây.
        resolved.tabularDigits = DynamicText.hasTimeTags(element.text)
        if let parts = BilingualLyrics.split(text) {
            let styles = BilingualLyrics.styles(resolved)
            let main = TextBlock(
                string: transformed(parts.main, style.transform), style: styles.main, autoFit: style.autoFit,
                maxLines: style.maxLines)
            let translation = TextBlock(
                string: transformed(parts.translation, style.transform), style: styles.translation,
                autoFit: style.autoFit, maxLines: style.maxLines)
            // Cụm hai khối theo căn dọc của Mẫu, không cố định giữa khung.
            let frames = BilingualLyrics.frames(
                in: frame, main: main, translation: translation, alignment: resolved.verticalAlignment)
            return [(main, frames.main), (translation, frames.translation)]
        }
        let string = transformed(text, style.transform)
        return [(TextBlock(string: string, style: resolved, autoFit: style.autoFit, maxLines: style.maxLines), frame)]
    }

    /// Đường dẫn của media, hoặc `nil` và ghi log (một lần cho tới khi media có lại).
    func locate(_ id: MediaID, provider: any ShowContentProvider) -> URL? {
        guard let url = provider.mediaURL(id) else {
            if reportedMissingMedia.insert(id).inserted {
                log.log(
                    .warning, "Media \(id.rawValue) không còn trên đĩa, bỏ khỏi cảnh.", category: "SceneResolver",
                    module: .show)
            }
            return nil
        }
        reportedMissingMedia.remove(id)
        return url
    }

    // MARK: - Màn hình nhắc

    /// Màn hình nhắc theo một Cảnh đầu ra (Phuoc 2026-12-10: "màn nhắc cũng có nhiều layout, nhiều lớp"): dựng như
    /// đầu ra chính (nền, trang, phụ đề của màn nhắc; nguồn vào đang ghim chỉ khi bố cục có vùng cho nó), rồi giữ lớp đè của bố cục màn nhắc mặc
    /// định `prompt`: đồng hồ, đếm ngược, clip, thông báo, hình Zoom của ⌃⌘Z. Lớp đè tính trên khung màn nhắc
    /// 1920x1080; bố cục khung vẽ khác (Cảnh đầu ra soạn cho LED 3840x2160…) thì lớp đè co giãn vừa khung đó, căn giữa
    /// (Phuoc 2026-12-11: "trên bố cục cũng hiện được thông tin đếm ngược clip").
    private func lookStageScene(
        prompt: RenderScene, state: ShowState, live: LiveContext, theme: Theme, provider: any ShowContentProvider,
        now: Date
    ) -> RenderScene {
        // Bố cục dựng sẵn dựng trên khung màn nhắc, để lớp đè (tính trên khung đó) luôn khớp.
        let builtIn = state.looks[.stage].flatMap { OutputLook.builtIn(id: $0, canvas: StageLayout.canvas) }
        let look = builtIn ?? activeLook(for: .stage, state: state, provider: provider, theme: theme)
        // Màn nhắc theo bố cục của nó (Phuoc 2026-12-17: "nút bấm Zoom lên màn Led cũng đang cho tự lên màn nhắc"):
        // nguồn ghim lên LED chỉ hiện khi bố cục màn nhắc có vùng hiện cho nguồn đó; muốn xem Zoom thì ⌃⌘Z.
        var gate = InputGate.pinnedOnly
        // Vùng "chỗ lớp Zoom" lưu từ Chỉnh vị trí là chỗ trên LED, không xin hiện Zoom ở màn nhắc.
        if case .input(let ref)? = state.layers[.zoom],
            look.regions(for: .input(ref.id)).contains(where: { $0.visible && !OutputLook.isZoomPlacementRegion($0) })
        {
            gate = .all
        }
        var scene = outputScene(
            look: look, area: provider.viewingArea(for: .stage), state: state, live: live, theme: theme,
            provider: provider, now: now, gate: gate)
        addCaptions(to: &scene, target: .stage, state: state, provider: provider, theme: theme)
        guard var overlay = prompt.layers.first(where: { $0.contentID == StageLayout.clockContentID }) else {
            return scene
        }
        let transform = RegionTransform(
            content: prompt.canvasSize, region: PixelRect(size: scene.canvasSize), fit: .fit)
        overlay.items = overlay.items.map { $0.transformed(by: transform) }
        if !look.stageBlocks.isEmpty {
            // TB.7: Cảnh có khối màn nhắc thì dựng từng khối vào khung của nó thay bố cục mặc định co giãn; lời nhắn
            // màn nhắc luôn ở chỗ mặc định.
            overlay.items =
                stageBlockItems(
                    look.stageBlocks, canvas: scene.canvasSize, state: state, live: live, provider: provider, now: now)
                + StageLayout.messageItems(state, now: now).map { $0.transformed(by: transform) }
        }
        if state.stageInput == .full {
            // Zoom toàn màn của ⌃⌘Z nằm ở lớp nền của bố cục mặc định: đưa lên đầu lớp đè, trên nền đen phủ kín khung.
            let zoomItems = prompt.layers.filter { $0.contentID == StageLayout.backgroundContentID }
                .flatMap(\.items).filter { if case .input = $0 { true } else { false } }
            if !zoomItems.isEmpty {
                let black = RenderItem.color(.black, frame: PixelRect(size: scene.canvasSize))
                overlay.items.insert(contentsOf: [black] + zoomItems.map { $0.transformed(by: transform) }, at: 0)
            }
        }
        // Khe riêng cho lớp đè của màn nhắc: không có `key` thì trùng khe `overlay` với lớp phủ đang ghim của bố cục,
        // bộ trộn chỉ vẽ lớp sau (lớp phủ mất trên màn nhắc) và ghi cảnh báo mỗi khung (nhật ký Mac mini 15/12: 22 629
        // dòng trong 9 phút).
        overlay.key = StageLayout.clockContentID
        scene.layers.append(overlay)
        return scene
    }

    private func stageScene(
        state: ShowState, live: LiveContext, theme: Theme, provider: any ShowContentProvider, now: Date
    ) -> RenderScene {
        let captionLines = state.captions.lines(for: .stage)
        var captionRegion: PixelRect?
        if !captionLines.isEmpty {
            captionRegion = captionFrame(for: .stage, state: state, provider: provider, theme: theme)
        }
        let canvas = StageLayout.canvas
        // Hình Zoom (dùng chung nguồn với F5): toàn màn thay chữ trang, hoặc khung nhỏ ở góc.
        let zoom = state.stageInput == .off ? nil : Self.stageZoomRef(state: state, provider: provider)
        let fullZoom = zoom != nil && state.stageInput == .full
        var corner: PixelRect?
        if zoom != nil {
            switch state.stageInput {
            case .corner: corner = StageLayout.inputCornerFrame
            case .side: corner = StageLayout.inputSideFrame
            case .off, .full: corner = nil
            }
        }
        var backgroundItems: [RenderItem] = [.color(.black, frame: PixelRect(size: canvas))]
        if fullZoom, let zoom {
            backgroundItems.append(.input(zoom, frame: PixelRect(size: canvas), fit: .fit))
        }
        let background = RenderLayer(
            kind: .background, contentID: StageLayout.backgroundContentID, items: backgroundItems)
        let options = state.settings.stage
        let widgets = [
            StageLayout.countdownWidget(state.timers[StageLayout.countdownSlot], now: now),
            StageLayout.clipWidget(state: state, provider: provider, now: now),
        ].compactMap { $0 }.filter { options.isVisible($0.block) }
        let layout = StageLayout.Layout(
            widgetScales: widgets.map { options.scale($0.block) }, scale: state.settings.effectiveStageTextScale,
            options: options)
        // Chữ tránh khung Zoom ở góc và hàng ô lớn khi ô ở dưới.
        var avoid: [PixelRect] = corner.map { [$0] } ?? []
        if !layout.widgetsOnTop, let row = layout.rowFrame {
            avoid.append(row)
        }
        func text(_ string: String, _ region: StageLayout.Region, above: PixelRect? = nil) -> RenderItem? {
            guard layout.isVisible(region) else {
                return nil
            }
            return StageLayout.text(string, region, above: above, layout: layout, avoiding: avoid)
        }
        var items: [RenderItem?] = []
        let contentID: UUID
        if let sequence = live.sequence, let index = live.index, state.live != nil {
            let entry = sequence.slides[index]
            contentID = entry.slide.id
            var title = sequence.title
            if let label = entry.groupLabel {
                title += " · " + label.displayName
            }
            if let input = state.pinnedInput {
                title = Self.inputLabel(input.id) + " · " + title
            }
            items.append(text(title, .title))
            if !fullZoom {
                items.append(text(dynamic(Self.plainText(of: entry.slide)), .current))
                if let upcoming = upcomingText(sequence: sequence, index: index, provider: provider) {
                    items.append(text(upcoming, .next, above: captionRegion))
                }
                if captionRegion == nil {
                    // Có phụ đề trên màn hình nhắc thì vùng ghi chú nhường chỗ.
                    items.append(text(dynamic(entry.slide.notes), .notes))
                }
            }
        } else {
            contentID = StageLayout.idleContentID
            if let input = state.pinnedInput {
                items.append(text(Self.inputLabel(input.id), .title))
            }
            if !fullZoom, let selected = state.selected, let title = provider.sequence(for: selected)?.title {
                items.append(text(Self.upNext(title), .next, above: captionRegion))
            }
        }
        let shown = items.compactMap { $0 }.filter { item in
            guard case .text(let block, _) = item else {
                return true
            }
            return !block.string.allSatisfy(\.isWhitespace)
        }
        let content = RenderLayer(kind: .slide, contentID: contentID, items: shown)
        var overlayItems: [RenderItem] = []
        if let corner, let zoom {
            overlayItems.append(.color(.black, frame: corner))
            overlayItems.append(.input(zoom, frame: corner, fit: .fit))
        }
        if let clockText = text(dynamic(Self.stageClockTag), .clock) {
            overlayItems.append(clockText)
        }
        for (index, widget) in widgets.enumerated() {
            overlayItems += StageLayout.widgetItems(widget, frame: layout.widgetFrame(index))
        }
        overlayItems += StageLayout.messageItems(state, now: now)
        let clock = RenderLayer(kind: .overlay, contentID: StageLayout.clockContentID, items: overlayItems)
        var layers = [background, content, clock]
        if let captionRegion {
            let layer = Self.captionLayer(
                captionLines, style: state.captions.style(for: .stage), frame: captionRegion, canvas: canvas,
                theme: theme, contentID: Self.captionContentID(.stage))
            layers.append(layer)
        }
        return RenderScene(canvasSize: canvas, layers: layers)
    }

    // MARK: - Phụ đề

    /// Dải ngang: than chì (`--bg-panel` của giao diện, `rgb(18 19 24)`) mờ 70%.
    nonisolated static let captionBandColor = RGBA(red: 18, green: 19, blue: 24, alpha: 179)
    /// Khối: cùng than chì, mờ 85%.
    nonisolated static let captionBlockColor = RGBA(red: 18, green: 19, blue: 24, alpha: 217)
    /// Bóng của kiểu Chữ viền: đen 60%.
    nonisolated static let captionShadowColor = RGBA(red: 0, green: 0, blue: 0, alpha: 153)
    /// Cỡ chữ phụ đề so với chiều cao khung vẽ.
    nonisolated static let captionFontRatio = 0.042

    /// Vùng phụ đề của `target`: vùng `captions` của Cảnh đầu ra đang áp, bố cục không có vùng đó thì dải dưới mặc
    /// định (``OutputLook/defaultCaptionFrame``). Màn hình nhắc chưa dùng Cảnh đầu ra nên luôn là dải mặc định trên
    /// khung 1920x1080. `nil` khi bố cục có vùng phụ đề nhưng đang ẩn: nơi đó không hiện phụ đề.
    /// Mọi chỗ cần vùng phụ đề đều đi qua hàm này.
    func captionFrame(
        for target: OutputTarget, state: ShowState, provider: any ShowContentProvider, theme: Theme
    ) -> PixelRect? {
        if target == .stage && state.looks[.stage] == nil {
            return OutputLook.fullScreen(canvas: StageLayout.canvas).captionFrame(area: .full)
        }
        let look = activeLook(for: target, state: state, provider: provider, theme: theme)
        if look.region(for: .captions)?.visible == false {
            return nil
        }
        return look.captionFrame(area: effectiveArea(for: target, look: look, state: state, provider: provider))
    }

    // MARK: - Dải Zoom (TB.6)

    /// Vùng xem chính của `target` để đặt chữ, phụ đề, đếm ngược. Dải Zoom nằm đè nên không thu vùng này (Phuoc
    /// 2026-12-31 "khi bật thì không bóp lớp khác").
    func effectiveArea(
        for target: OutputTarget, look: OutputLook, state: ShowState, provider: any ShowContentProvider
    ) -> ViewingArea {
        provider.viewingArea(for: target)
    }

    /// Chỗ của Dải Zoom trên Màn LED ở Cảnh `look` (Vị trí trực tiếp của khối ``PlacedLayer/ribbon`` nếu đã chỉnh);
    /// `nil` khi lớp Zoom không ở kiểu Dải hay không mang luồng Zoom qua Cầu nối.
    nonisolated static func ribbonPlacement(state: ShowState, canvas: PixelSize, area: ViewingArea, look: UUID)
        -> ZoomRibbonPlacement?
    {
        guard state.zoomRibbon, case .input(let ref)? = state.layers[.zoom], ref.id.zoomFeed != nil else {
            return nil
        }
        return ZoomRibbonPlacement.make(
            canvas: canvas, area: area, style: state.settings.zoomRibbonStyle,
            placement: state.settings.livePlacements.placement(look: look, layer: .ribbon))
    }

    /// Khung Dải Zoom trên Màn LED ở Cảnh đang dùng, kể cả khi dải chưa lên (bộ dựng dải ở App sẵn cỡ trước).
    public func zoomRibbonBand(state: ShowState, provider: any ShowContentProvider) -> PixelRect {
        let live = LiveContext(state: state, provider: provider)
        let theme = provider.theme(live.sequence?.themeID)
        let look = storedLook(for: .program, state: state, provider: provider, theme: theme)
        return ZoomRibbonPlacement.make(
            canvas: look.canvasSize, area: provider.viewingArea(for: .program), style: state.settings.zoomRibbonStyle,
            placement: state.settings.livePlacements.placement(look: look.id, layer: .ribbon)
        ).band
    }

    /// Thay hình Zoom đang ghim bằng nguồn Dải Zoom (`zoom-ribbon`) ở khung dải, ngay trên lớp chữ như lớp Zoom. Bố cục
    /// đặt nguồn ở nhiều vùng thì chỉ còn một dải. Cảnh không có lớp Zoom (vùng nguồn đang ẩn) thì thêm dải vào chỗ của
    /// lớp Zoom.
    static func placeZoomRibbon(
        _ ribbon: ZoomRibbonPlacement, in scene: inout RenderScene, state: ShowState, look: OutputLook,
        provider: any ShowContentProvider
    ) {
        guard let pinned = state.pinnedInput else {
            return
        }
        let id = InputSourceID.zoomFeed(.ribbon)
        let ref = provider.inputRef(for: id) ?? InputRef(id: id)
        let layer = RenderLayer(
            kind: .zoom, contentID: contentID(inputContentID(id), in: look),
            items: [.input(ref, frame: ribbon.band, fit: .fill)])
        let pinnedLayers = scene.layers.indices.filter { index in
            scene.layers[index].kind == .zoom
                && scene.layers[index].items.contains { item in
                    if case .input(let input, _, _) = item { return input.id == pinned.id }
                    return false
                }
        }
        guard let first = pinnedLayers.first else {
            insertZoom(layer, into: &scene.layers)
            return
        }
        scene.layers[first] = layer
        for index in pinnedLayers.dropFirst().reversed() {
            scene.layers.remove(at: index)
        }
    }

    /// Vùng phụ đề của `target` và khung vẽ của nơi đó, cho lớp hiệu ứng phụ đề do ứng dụng vẽ
    /// (``CaptionStyle/overlay``).
    /// Cảnh đang chiếu ẩn vùng phụ đề (cảnh tự dựng chỉ có video): lớp hiệu ứng vẫn hiện ở dải phụ đề mặc định, vì đang
    /// phiên dịch thì người xem cần thấy bản dịch (Mac thử 2026-12-03: cảnh "Chiếu video" mất hẳn phụ đề).
    public func captionPlacement(
        for target: OutputTarget, state: ShowState, provider: any ShowContentProvider
    ) -> (frame: PixelRect, canvas: PixelSize)? {
        let live = LiveContext(state: state, provider: provider)
        let theme = provider.theme(live.sequence?.themeID)
        let look =
            target == .stage
            ? OutputLook.fullScreen(canvas: StageLayout.canvas)
            : activeLook(for: target, state: state, provider: provider, theme: theme)
        let area: ViewingArea =
            target == .stage ? .full : effectiveArea(for: target, look: look, state: state, provider: provider)
        let frame =
            captionFrame(for: target, state: state, provider: provider, theme: theme)
            ?? OutputLook.fullScreen(canvas: look.canvasSize).captionFrame(area: look.effectiveArea(area))
        return (frame, look.canvasSize)
    }

    /// Cảnh đang dùng ở `target` có Vị trí trực tiếp cho `layer` (lớp phụ đề kính mờ trên Mac đổi cỡ chữ theo khối).
    public func hasLivePlacement(
        _ layer: PlacedLayer, for target: OutputTarget, state: ShowState, provider: any ShowContentProvider
    ) -> Bool {
        guard target != .stage else { return false }
        let live = LiveContext(state: state, provider: provider)
        let theme = provider.theme(live.sequence?.themeID)
        let look = storedLook(for: target, state: state, provider: provider, theme: theme)
        return state.settings.livePlacements.placement(look: look.id, layer: layer) != nil
    }

    /// Thêm lớp phụ đề vào cuối cảnh của `target` nếu nơi đó bật phụ đề và có dòng cho ngôn ngữ của nó.
    private func addCaptions(
        to scene: inout RenderScene, target: OutputTarget, state: ShowState, provider: any ShowContentProvider,
        theme: Theme
    ) {
        var style = state.captions.style(for: target)
        // Lớp hiệu ứng do ứng dụng vẽ trên cửa sổ đầu ra: cảnh không vẽ phụ đề. Màn hình nhắc không có lớp đó: vẽ
        // như Khối.
        if style == .overlay {
            guard target == .stage else { return }
            style = .block
        }
        let lines = state.captions.lines(for: target)
        let columns = state.captions.columns(for: target)
        if style == .columns {
            guard !columns.vietnamese.isEmpty || !columns.english.isEmpty else { return }
        } else {
            guard !lines.isEmpty else {
                return
            }
        }
        guard let frame = captionFrame(for: target, state: state, provider: provider, theme: theme) else {
            return
        }
        let look = activeLook(for: target, state: state, provider: provider, theme: theme)
        let followsBlock =
            target != .stage && state.settings.livePlacements.placement(look: look.id, layer: .captions) != nil
        // P9: khối co theo vùng xem chính (phần khuất dưới LED) thì cỡ chữ tính theo khối trước khi co, chữ không nhỏ
        // đi cùng vùng.
        let areaScale =
            target == .stage && state.looks[.stage] == nil
            ? 1 : 1 - effectiveArea(for: target, look: look, state: state, provider: provider).bottomInset
        if style == .columns {
            var layer = Self.captionColumnsLayer(
                vietnamese: columns.vietnamese, english: columns.english, frame: frame, canvas: scene.canvasSize,
                theme: theme, contentID: Self.contentID(Self.captionContentID(target), in: look),
                followsBlock: followsBlock, areaScale: areaScale)
            if target != .stage, Self.usesLayers(look), let region = look.region(for: .captions) {
                layer = Self.styled(layer, region: region, frame: frame, canvas: scene.canvasSize)
            }
            scene.layers.append(layer)
            return
        }
        var layer = Self.captionLayer(
            lines, style: style, frame: frame, canvas: scene.canvasSize, theme: theme,
            contentID: Self.contentID(Self.captionContentID(target), in: look), followsBlock: followsBlock,
            areaScale: areaScale)
        if target != .stage, Self.usesLayers(look), let region = look.region(for: .captions) {
            layer = Self.styled(layer, region: region, frame: frame, canvas: scene.canvasSize)
        }
        scene.layers.append(layer)
    }

    /// Thêm khối đếm ngược trên LED (TB.5) vào cuối cảnh. Khe không còn Đồng hồ: không thêm gì.
    private func addLedCountdown(to scene: inout RenderScene, area: ViewingArea, state: ShowState, now: Date) {
        guard let led = state.ledCountdown, let timer = state.timers[led.slot] else {
            return
        }
        let style = state.settings.resolvedCountdownStyle(led.styleID)
        scene.layers += LedCountdownLayout.layers(
            style: style, timer: timer, finishedText: led.finishedText, canvas: scene.canvasSize, area: area, now: now,
            timeZone: calendar.timeZone)
    }

    /// `contentID` của lớp nền mang nguồn vào: cố định theo mã nguồn, nên đổi vùng cắt hay đổi trang bên dưới thì
    /// lớp dựng lại tại chỗ.
    static func inputContentID(_ id: InputSourceID) -> UUID {
        UUID(hashing: "input:\(id.rawValue)")
    }

    /// Dòng màn hình nhắc báo nguồn vào đang làm nền.
    static func inputLabel(_ id: InputSourceID) -> String {
        let name = id == .zoomWindow ? "Nguồn Zoom" : "Nguồn vào \(id.rawValue)"
        return "Đang chiếu: " + name
    }

    /// `contentID` cố định của lớp phụ đề trên một nơi: chữ đổi thì lớp dựng lại tại chỗ, không hoà tan (cắt), vì
    /// `RenderEngine` chỉ chuyển cảnh một lớp khi `contentID` của lớp đó đổi.
    static func captionContentID(_ target: OutputTarget) -> UUID {
        UUID(hashing: "captions:\(target.rawValue)")
    }

    /// Lớp `message` của phụ đề. `frame` là vùng phụ đề (`r`).
    /// - Dải ngang: dải than chì 70% suốt bề rộng khung vẽ, cao đúng `r`; chữ căn giữa trong `r`.
    /// - Chữ viền: không dải; viền đen 6% cỡ chữ, bóng đen 60% bán kính 8% cỡ chữ.
    /// - Khối: ô than chì 85% phủ đúng `r`, chữ trong `r` trừ lề 4% mỗi cạnh, dòng mới nhất ở đáy, chữ co tới 70%.
    /// Chung: phông, độ đậm, màu, giãn dòng của ô thân trong mẫu; cỡ 4,2% chiều cao khung; căn giữa.
    static func captionLayer(
        _ lines: [String], style: CaptionStyle, frame r: PixelRect, canvas: PixelSize, theme: Theme, contentID: UUID,
        followsBlock: Bool = false, areaScale: Double = 1
    ) -> RenderLayer {
        let body = theme.slots.body.style
        let size = captionFontSize(
            ratio: captionFontRatio, frame: r, canvas: canvas, followsBlock: followsBlock, areaScale: areaScale)
        var text = ResolvedTextStyle(
            fontFamily: body.fontFamily, fontWeight: body.fontWeight, fontSize: size, color: body.color,
            alignment: .center, verticalAlignment: .middle, lineHeight: body.lineHeight,
            letterSpacing: body.letterSpacing, stroke: .none, shadow: .none, box: .none)
        let string = lines.map { $0.precomposedStringWithCanonicalMapping }.joined(separator: "\n")
        var items: [RenderItem] = []
        var textFrame = r
        var autoFit = AutoFit.none
        switch style {
        case .band:
            let band = PixelRect(x: 0, y: r.y, width: canvas.width, height: r.height)
            items.append(.color(captionBandColor, frame: band))
        case .outline:
            text.stroke = TextStroke(color: .black, width: size * 0.06)
            text.shadow = TextShadow(color: captionShadowColor, radius: size * 0.08, offset: .zero)
        case .block, .columns, .overlay:
            items.append(.color(captionBlockColor, frame: r))
            let insetX = r.width * 0.04
            let insetY = r.height * 0.04
            textFrame = PixelRect(
                x: r.x + insetX, y: r.y + insetY, width: r.width - 2 * insetX, height: r.height - 2 * insetY)
            text.verticalAlignment = .bottom
            autoFit = AutoFit(mode: .shrink, minScale: 0.7)
        }
        if style == .block || style == .columns || style == .overlay {
            items.append(.text(TextBlock(string: string, style: text, autoFit: autoFit), frame: textFrame))
        } else {
            items += captionLineItems(lines, style: text, frame: textFrame)
        }
        return RenderLayer(kind: .message, contentID: contentID, items: items)
    }

    /// Cỡ chữ phụ đề: `ratio` của chiều cao khung vẽ. Khối phụ đề đã kéo cỡ bằng Vị trí trực tiếp (`followsBlock`)
    /// thì cỡ theo chiều cao khối (Phuoc chọn 2026-12-24: kéo cao là chữ to, giữ số dòng): khối cao bằng dải mặc định
    /// (``OutputLook/defaultCaptionFrame``, 18% chiều cao) ra đúng cỡ cũ; không nhỏ hơn ``captionMinimumFontRatio``.
    nonisolated static func captionFontSize(
        ratio: Double, frame: PixelRect, canvas: PixelSize, followsBlock: Bool, areaScale: Double = 1
    ) -> Double {
        let fixed = canvas.height * ratio
        guard followsBlock, frame.height.isFinite, frame.height > 0 else {
            return fixed
        }
        let scale = areaScale.isFinite && areaScale > 0.1 ? min(areaScale, 1) : 1
        let scaled = frame.height / scale * ratio / OutputLook.defaultCaptionFrame.height
        return max(scaled, canvas.height * captionMinimumFontRatio)
    }

    /// Cỡ chữ phụ đề nhỏ nhất khi theo khối: 1,2% chiều cao khung vẽ (giao diện chặn kéo thấp hơn mức đọc được).
    nonisolated static let captionMinimumFontRatio = 0.012

    /// Hai cột: khoảng giữa hai cột so với bề ngang vùng; cỡ chữ so với chiều cao khung (nhỏ, mảnh hơn phụ đề thường);
    /// số dòng giữ mỗi cột; khối khói tối 72%.
    nonisolated static let captionColumnGap = 0.012
    nonisolated static let captionColumnFontRatio = 0.026
    nonisolated static let captionColumnLines = 3
    nonisolated static let captionColumnColor = RGBA(red: 16, green: 18, blue: 26, alpha: 184)

    /// Lớp `message` kiểu Hai cột: vùng `r` chia đôi, trái tiếng Việt, phải tiếng Anh. Mỗi cột có chữ là một ô chữ
    /// căn trái, dòng mới nhất ở đáy, nền khối bo góc ôm chữ (nền ô chữ của lõi dựng hình); cột không có chữ thì
    /// trống. Chữ nét thường, co tới 80% khi dài.
    static func captionColumnsLayer(
        vietnamese: [String], english: [String], frame r: PixelRect, canvas: PixelSize, theme: Theme,
        contentID: UUID, followsBlock: Bool = false, areaScale: Double = 1
    ) -> RenderLayer {
        let body = theme.slots.body.style
        let size = captionFontSize(
            ratio: captionColumnFontRatio, frame: r, canvas: canvas, followsBlock: followsBlock, areaScale: areaScale)
        let pad = size * 0.8
        let gap = r.width * captionColumnGap
        let width = max(0, (r.width - gap) / 2)
        let style = ResolvedTextStyle(
            fontFamily: body.fontFamily, fontWeight: 400, fontSize: size, color: .white, alignment: .left,
            verticalAlignment: .bottom, lineHeight: 1.3, letterSpacing: 0, stroke: .none, shadow: .none,
            box: TextBox(
                color: captionColumnColor,
                padding: EdgeInsets(top: pad * 0.7, right: pad, bottom: pad * 0.7, left: pad),
                cornerRadius: size * 0.9))
        var items: [RenderItem] = []
        for (index, lines) in [vietnamese, english].enumerated() {
            let kept = lines.suffix(captionColumnLines).map { $0.precomposedStringWithCanonicalMapping }
            guard !kept.isEmpty else { continue }
            let x = r.x + Double(index) * (width + gap)
            // Chữ lùi vào trong bằng lề của nền, để nền bo góc nằm trọn trong vùng.
            let textFrame = PixelRect(
                x: x + pad, y: r.y + pad * 0.7, width: max(0, width - 2 * pad), height: max(0, r.height - 1.4 * pad))
            guard textFrame.width > 0, textFrame.height > 0 else { continue }
            let fit = AutoFit(mode: .shrink, minScale: 0.8)
            let block = TextBlock(string: kept.joined(separator: "\n"), style: style, autoFit: fit)
            items.append(.text(block, frame: textFrame))
        }
        return RenderLayer(kind: .message, contentID: contentID, items: items)
    }

    /// Dải ngang và Chữ viền: mỗi dòng một mục chữ riêng (TP.5), để lõi dựng hình vẽ và giữ đệm theo từng dòng; dòng
    /// không đổi thì không phải vẽ lại. Ô mỗi dòng cao cỡ chữ nhân giãn dòng, cả nhóm căn giữa dọc trong vùng nên hình
    /// trùng cách nối dòng trước đây; vùng thấp hơn tổng chiều cao thì chia đều; chữ quá dài co tới 70%.
    static func captionLineItems(_ lines: [String], style: ResolvedTextStyle, frame: PixelRect) -> [RenderItem] {
        let texts = lines.map { $0.precomposedStringWithCanonicalMapping }
        guard !texts.isEmpty, frame.width > 0, frame.height > 0 else { return [] }
        let lineHeight = style.lineHeight.isFinite && style.lineHeight > 0 ? style.lineHeight : 1
        let natural = style.fontSize * lineHeight
        let box = natural.isFinite && natural > 0 ? min(natural, frame.height / Double(texts.count)) : 0
        guard box > 0 else { return [] }
        let top = frame.y + (frame.height - box * Double(texts.count)) / 2
        let fit = AutoFit(mode: .shrink, minScale: 0.7)
        return texts.enumerated().map { index, line in
            let lineFrame = PixelRect(x: frame.x, y: top + box * Double(index), width: frame.width, height: box)
            return .text(TextBlock(string: line, style: style, autoFit: fit, maxLines: 1), frame: lineFrame)
        }
    }

    /// Chữ trang kế; ở trang cuối của mục thì "Tiếp theo: <tiêu đề mục kế>" của chương trình.
    func upcomingText(sequence: SlideSequence, index: Int, provider: any ShowContentProvider) -> String? {
        let slides = sequence.slides
        if let next = slides.indices.first(where: { $0 > index && slides[$0].slide.enabled }) {
            let text = Self.plainText(of: slides[next].slide)
            return text.isEmpty ? "Trang kế không có chữ" : text
        }
        guard case .planItem(let planID, let itemID) = sequence.source, let plan = provider.plan(planID),
            let position = plan.items.firstIndex(where: { $0.id == itemID })
        else {
            return nil
        }
        for item in plan.items[(position + 1)...] where item.isLiveable {
            let source = LiveSource.planItem(planID: planID, itemID: item.id)
            guard let upcoming = provider.sequence(for: source), upcoming.slides.contains(where: \.slide.enabled) else {
                continue
            }
            return Self.upNext(upcoming.title)
        }
        return nil
    }

    /// Đồng hồ màn hình nhắc đi qua cùng đường chữ động với mọi ô chữ.
    static let stageClockTag = "{{clock:HH:mm:ss}}"

    // MARK: - Chữ động

    /// Chuỗi đã thay thẻ chữ động (TD.5). Chuỗi không có thẻ trả nguyên, không tốn gì thêm.
    func dynamic(_ text: String) -> String {
        guard DynamicText.mayContainTags(text) else {
            return text
        }
        guard let context = currentDynamicContext() else {
            return text
        }
        return DynamicText.resolve(text, context: context)
    }

    private func currentDynamicContext() -> DynamicContext? {
        if let dynamicContext {
            return dynamicContext
        }
        guard let input = dynamicInput else {
            return nil
        }
        let context = makeDynamicContext(
            state: input.state, live: input.live, provider: input.provider, now: input.now)
        dynamicContext = context
        return context
    }

    private func makeDynamicContext(
        state: ShowState, live: LiveContext, provider: any ShowContentProvider, now: Date
    ) -> DynamicContext {
        var context = DynamicContext(
            now: now, calendar: calendar, timers: state.timers, videoRemaining: videoRemaining,
            audioRemaining: audioRemaining)
        if let planID = state.activePlanID, let plan = provider.plan(planID) {
            context.plannedStart = Self.plannedStart(of: plan, calendar: calendar)
        }
        guard let sequence = live.sequence, let index = live.index, state.live != nil else {
            return context
        }
        context.itemTitle = sequence.title
        context.slidePosition = (index, sequence.slides.count)
        switch sequence.source {
        case .scripture(_, let reference):
            context.reference = reference
        case .planItem(let planID, let itemID):
            let plan = provider.plan(planID)
            if case .scripture(let item)? = plan?.items.first(where: { $0.id == itemID }) {
                context.reference = item.reference
            }
            if let plan, let position = plan.items.firstIndex(where: { $0.id == itemID }) {
                for item in plan.items[(position + 1)...] where item.isLiveable {
                    let source = LiveSource.planItem(planID: planID, itemID: item.id)
                    if let upcoming = provider.sequence(for: source) {
                        context.nextTitle = upcoming.title
                        break
                    }
                }
            }
        case .presentation, .media:
            break
        }
        return context
    }

    /// Giờ bắt đầu của chương trình: ngày `yyyy-MM-dd` cộng giờ `HH:mm`, theo múi giờ của bộ dựng. Sai dạng: `nil`.
    public static func plannedStart(of plan: ServicePlan, calendar: Calendar) -> Date? {
        let day = plan.date.split(separator: "-").compactMap { Int($0) }
        guard day.count == 3, let time = plan.plannedStart?.split(separator: ":").compactMap({ Int($0) }),
            time.count == 2, (0..<24).contains(time[0]), (0..<60).contains(time[1])
        else {
            return nil
        }
        let components = DateComponents(year: day[0], month: day[1], day: day[2], hour: time[0], minute: time[1])
        return calendar.date(from: components)
    }

    // MARK: - Tiện ích

    static func upNext(_ title: String) -> String {
        "Tiếp theo: " + title
    }

    /// Chữ của mọi phần tử chữ trên trang (``Slide/plainText``).
    static func plainText(of slide: Slide) -> String {
        slide.plainText
    }

    nonisolated static func transformed(_ text: String, _ transform: TextTransform) -> String {
        let normalized = text.precomposedStringWithCanonicalMapping
        switch transform {
        case .none:
            return normalized
        case .uppercase:
            return normalized.uppercased(with: Locale(identifier: "vi_VN")).precomposedStringWithCanonicalMapping
        }
    }

    static func isVideo(_ url: URL) -> Bool {
        MediaKind(fileExtension: url.pathExtension) == .video
    }

    /// Dấu thời gian ổn định trên mọi máy để băm thành `playbackID`.
    nonisolated static func stamp(_ date: Date) -> String {
        String(date.timeIntervalSinceReferenceDate.bitPattern, radix: 16)
    }

    static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : String(value)
    }
}

/// Lần phát video nền: giữ nguyên khi lớp nền không đổi nguồn và media.
struct BackgroundPlayback {
    var origin: UUID
    var mediaID: MediaID
    var playbackID: UUID
    var startedAt: Date
}

/// Chuỗi và vị trí của trang đang chiếu, tra một lần cho cả hai cảnh.
@MainActor struct LiveContext {
    var sequence: SlideSequence?
    var index: Int?

    init(state: ShowState, provider: any ShowContentProvider) {
        guard let live = state.live, let sequence = provider.sequence(for: live.source) else {
            return
        }
        self.sequence = sequence
        self.index = sequence.index(of: live)
    }

    var entry: SequencedSlide? {
        guard let sequence, let index else {
            return nil
        }
        return sequence.slides[index]
    }
}

/// Bố cục của màn hình nhắc: khung vẽ 1920x1080, nền đen. Chữ to để đứng xa vẫn đọc được (Phuoc 2026-12-02); cỡ chữ
/// trang nhân với ``ShowSettings/stageTextScale``. Có ô lớn (đếm ngược, clip đang phát) thì hàng trên cao lên, giờ thật
/// xuống dưới tiêu đề.
public enum StageLayout {
    public static let canvas = PixelSize.fullHD

    /// Mã nội dung cố định của các lớp màn hình nhắc.
    static let backgroundContentID = UUID(hashing: "stage:background")
    static let idleContentID = UUID(hashing: "stage:idle")
    static let clockContentID = UUID(hashing: "stage:clock")
    /// Mã "Màn nhắc mặc định" cho `setLook(.stage, …)`: bỏ Cảnh đầu ra, về bố cục chữ trang, trang kế, ghi chú.
    public static let promptLookID = UUID(hashing: "stage:prompt-look")
    static let inputContentID = UUID(hashing: "stage:input")

    /// Các vùng của màn hình nhắc.
    public enum Region: CaseIterable, Sendable {
        /// Tiêu đề chuỗi đang chiếu và nhãn đoạn.
        case title
        /// Giờ thật `HH:mm:ss`.
        case clock
        /// Toàn bộ chữ của trang đang chiếu.
        case current
        /// Chữ trang kế, hoặc "Tiếp theo: ...".
        case next
        /// Ghi chú của trang.
        case notes

        /// Vùng khi không có ô lớn.
        public var frame: PixelRect {
            switch self {
            case .title:
                return PixelRect(x: 48, y: 24, width: 1240, height: 64)
            case .clock:
                return PixelRect(x: 1312, y: 16, width: 560, height: 88)
            case .current:
                return PixelRect(x: 48, y: 120, width: 1824, height: 664)
            case .next:
                return PixelRect(x: 48, y: 800, width: 1824, height: 184)
            case .notes:
                return PixelRect(x: 48, y: 996, width: 1824, height: 72)
            }
        }

        public var style: ResolvedTextStyle {
            switch self {
            case .title:
                return StageLayout.style(size: 44, weight: 600, color: StageLayout.white(alpha: 179))
            case .clock:
                return StageLayout.style(
                    size: 72, weight: 600, color: .white, alignment: .right,
                    fontFamily: SceneResolver.monospacedDigitFontFamily)
            case .current:
                return StageLayout.style(size: 110, weight: 600, color: .white, vertical: .top)
            case .next:
                return StageLayout.style(size: 60, weight: 500, color: StageLayout.white(alpha: 150), vertical: .top)
            case .notes:
                return StageLayout.style(size: 48, weight: 600, color: StageLayout.amber)
            }
        }

        public var autoFit: AutoFit {
            switch self {
            case .title, .clock:
                return AutoFit(mode: .shrink, minScale: 0.6)
            case .current, .next, .notes:
                return AutoFit(mode: .shrink, minScale: 0.35)
            }
        }

        public var maxLines: Int? {
            switch self {
            case .title, .clock:
                return 1
            case .current, .next, .notes:
                return nil
            }
        }

        /// Chữ trang co giãn theo cỡ người trực chỉnh.
        var scales: Bool {
            switch self {
            case .current, .next, .notes: return true
            case .title, .clock: return false
            }
        }
    }

    /// Bố cục một lần dựng: các ô lớn (cỡ từng ô), cỡ chữ trang người trực chỉnh, và tuỳ chỉnh khối
    /// (``StageDisplayOptions``). Mặc định (mọi khối hiện, cỡ 1, ô lớn ở trên) cho đúng khung cũ.
    struct Layout {
        /// Cỡ của từng ô lớn, đếm từ phải sang.
        var widgetScales: [Double] = []
        var scale: Double = 1
        var options = StageDisplayOptions()

        static let widgetWidth: Double = 680
        static let widgetGap: Double = 24
        static let rowHeight: Double = 212
        static let bottomEdge: Double = 1068
        static let gap: Double = 16

        init(widgets: Int = 0, scale: Double = 1) {
            self.widgetScales = Array(repeating: 1, count: widgets)
            self.scale = scale
        }

        init(widgetScales: [Double], scale: Double, options: StageDisplayOptions) {
            self.widgetScales = widgetScales
            self.scale = scale
            self.options = options
        }

        var widgets: Int { widgetScales.count }
        var widgetsOnTop: Bool { widgets > 0 && !options.widgetsAtBottom }
        /// Chiều cao hàng ô lớn: ô cao nhất.
        var rowHeight: Double { (widgetScales.max() ?? 0) * Self.rowHeight }

        /// Khung hàng ô lớn (gộp mọi ô); không có ô thì `nil`.
        var rowFrame: PixelRect? {
            guard widgets > 0 else {
                return nil
            }
            let left = widgetFrame(widgets - 1).x
            let y = widgetsOnTop ? 8 : 1080 - 8 - rowHeight
            return PixelRect(x: left, y: y, width: 1872 - left, height: rowHeight)
        }

        /// Bề rộng còn lại bên trái cho tiêu đề và giờ thật khi ô lớn ở trên.
        var leftWidth: Double {
            guard let row = rowFrame else {
                return 1824
            }
            return max(320, row.x - Self.widgetGap - 48)
        }

        func blockScale(_ region: Region) -> Double {
            switch region {
            case .title: return options.scale(.title)
            case .clock: return options.scale(.clock)
            case .current: return 1
            case .next: return options.scale(.next)
            case .notes: return options.scale(.notes)
            }
        }

        static func block(_ region: Region) -> StageDisplayOptions.Block {
            switch region {
            case .title: return .title
            case .clock: return .clock
            case .current: return .current
            case .next: return .next
            case .notes: return .notes
            }
        }

        func isVisible(_ region: Region) -> Bool {
            options.isVisible(Self.block(region))
        }

        private var titleBottom: Double {
            isVisible(.title) ? 24 + 64 * blockScale(.title) : 24
        }

        /// Khung giờ thật: dưới tiêu đề khi ô lớn ở trên, không thì góc phải trên.
        private var clockFrame: PixelRect {
            let height = 88 * blockScale(.clock)
            if widgetsOnTop {
                let y = isVisible(.title) ? titleBottom + Self.gap : 24
                return PixelRect(x: 48, y: y, width: leftWidth, height: height)
            }
            let width = 560 * max(1, blockScale(.clock))
            return PixelRect(x: 1872 - width, y: 16, width: width, height: height)
        }

        /// Mép trên vùng chữ trang: dưới tiêu đề, giờ và hàng ô lớn ở trên.
        private var currentTop: Double {
            var bottom: Double = 88
            if isVisible(.title) { bottom = max(bottom, titleBottom) }
            if isVisible(.clock) { bottom = max(bottom, clockFrame.y + clockFrame.height) }
            if widgetsOnTop { bottom = max(bottom, rowHeight) }
            return bottom + Self.gap
        }

        private var notesFrame: PixelRect {
            let height = 72 * blockScale(.notes)
            return PixelRect(x: 48, y: Self.bottomEdge - height, width: 1824, height: height)
        }

        private var nextFrame: PixelRect {
            let bottom = isVisible(.notes) ? notesFrame.y - 12 : Self.bottomEdge
            let height = isVisible(.notes) ? 184 * blockScale(.next) : 268 * blockScale(.next)
            return PixelRect(x: 48, y: bottom - height, width: 1824, height: height)
        }

        func frame(_ region: Region) -> PixelRect {
            switch region {
            case .title:
                let width = widgetsOnTop ? leftWidth : (isVisible(.clock) ? clockFrame.x - 24 - 48 : 1824)
                return PixelRect(x: 48, y: 24, width: max(320, width), height: 64 * blockScale(.title))
            case .clock:
                return clockFrame
            case .current:
                let top = currentTop
                let bottom: Double
                if isVisible(.next) {
                    bottom = nextFrame.y - Self.gap
                } else if isVisible(.notes) {
                    bottom = notesFrame.y - Self.gap
                } else {
                    bottom = Self.bottomEdge
                }
                return PixelRect(x: 48, y: top, width: 1824, height: max(0, bottom - top))
            case .next:
                return nextFrame
            case .notes:
                return notesFrame
            }
        }

        func style(_ region: Region) -> ResolvedTextStyle {
            var style = region.style
            if region.scales {
                style.fontSize *= scale
            }
            style.fontSize *= blockScale(region)
            if region == .clock, widgetsOnTop {
                style.alignment = .left
            }
            return style
        }

        /// Ô lớn thứ `index`, đếm từ phải sang. Ô ở trên canh đỉnh, ở dưới canh đáy.
        func widgetFrame(_ index: Int) -> PixelRect {
            var x: Double = 1872
            for position in 0...index {
                x -= Self.widgetWidth * widgetScale(position)
                if position < index {
                    x -= Self.widgetGap
                }
            }
            let height = Self.rowHeight * widgetScale(index)
            let y = widgetsOnTop ? 8 : 1080 - 8 - height
            return PixelRect(x: x, y: y, width: Self.widgetWidth * widgetScale(index), height: height)
        }

        private func widgetScale(_ index: Int) -> Double {
            widgetScales.indices.contains(index) ? widgetScales[index] : 1
        }
    }

    /// Một ô lớn ở hàng trên: nhãn nhỏ và số lớn.
    struct Widget {
        var label: String
        var value: String
        var color: RGBA
        /// Khối tuỳ chỉnh của ô (đếm ngược hay clip).
        var block: StageDisplayOptions.Block = .countdown
    }

    static func widgetItems(_ widget: Widget, frame: PixelRect) -> [RenderItem] {
        // Cỡ ô suy từ chiều cao khung (ô mặc định cao 212).
        let scale = frame.height / Layout.rowHeight
        let labelHeight = 52 * scale
        let label = TextBlock(
            string: widget.label, style: style(size: 40 * scale, weight: 600, color: amber, alignment: .right),
            autoFit: AutoFit(mode: .shrink, minScale: 0.6), maxLines: 1)
        let value = TextBlock(
            string: widget.value,
            style: style(
                size: 160 * scale, weight: 700, color: widget.color, alignment: .right,
                fontFamily: SceneResolver.monospacedDigitFontFamily),
            autoFit: AutoFit(mode: .shrink, minScale: 0.5), maxLines: 1)
        return [
            .text(label, frame: PixelRect(x: frame.x, y: frame.y, width: frame.width, height: labelHeight)),
            .text(
                value,
                frame: PixelRect(
                    x: frame.x, y: frame.y + labelHeight, width: frame.width, height: frame.height - labelHeight)),
        ]
    }

    // MARK: Đếm ngược, clip, thông báo

    /// Khe Đồng hồ hiện lớn trên màn hình nhắc (menu Đồng hồ › Đếm ngược).
    public static let countdownSlot = 1
    /// Còn dưới số giây này thì chữ đếm ngược chuyển vàng.
    public static let countdownWarning: Double = 120
    /// Clip còn dưới số giây này thì chuyển vàng (mặc định của ``StageDisplayOptions/clipWarning``).
    public static let clipWarning: Double = 10
    /// Dải thông báo: ngang đáy màn hình, nổi trên mọi chữ.
    static let messageFrame = PixelRect(x: 0, y: 790, width: 1920, height: 290)
    static let red = RGBA(red: 0xFF, green: 0x45, blue: 0x3A)
    static let yellow = RGBA(red: 0xFF, green: 0xD6, blue: 0x0A)
    static let messageBand = RGBA(red: 0xC0, green: 0x1C, blue: 0x28)
    /// Lời nhắn nhấp nháy (Phuoc 2026-12-30): chớp bấy nhiêu giây rồi đứng yên.
    public static let messageFlashDuration: Double = 10
    /// Nửa chu kỳ chớp: 0,5 giây đảo màu, 0,5 giây thường, tức 1 lần mỗi giây (an toàn cho người nhạy ánh sáng,
    /// dưới 3 lần mỗi giây).
    public static let messageFlashHalfPeriod: Double = 0.5
    /// Dung sai của nhịp: lần gọi đến sớm hay muộn chút so với mốc vẫn rơi đúng pha.
    static let messageFlashSlack: Double = 0.1

    /// Đã hết giờ chớp (hay đồng hồ lùi bất thường).
    public static func messageFlashEnded(start: Date, now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(start)
        return !elapsed.isFinite || elapsed < -1 || elapsed + messageFlashSlack >= messageFlashDuration
    }

    /// Pha đảo màu của dải lời nhắn lúc `now`: `true` nền trắng chữ đỏ. Pha đầu là đảo màu để thấy ngay khi bấm.
    public static func messageFlashInverted(start: Date?, now: Date) -> Bool {
        guard let start, !messageFlashEnded(start: start, now: now) else { return false }
        let beat = Int((max(now.timeIntervalSince(start), 0) + messageFlashSlack) / messageFlashHalfPeriod)
        return beat.isMultiple(of: 2)
    }

    /// Màu chữ đếm ngược theo số giây còn lại (đã làm tròn lên như chữ hiện): trắng, vàng dưới 2 phút, đỏ khi hết.
    public static func countdownColor(_ value: Double) -> RGBA {
        let shown = value.rounded(.up)
        if shown <= 0 {
            return red
        }
        return shown < countdownWarning ? yellow : .white
    }

    /// Đếm ngược. Chỉ khi Đồng hồ là đếm ngược và đã chạy (đang chạy hoặc tạm dừng giữa chừng); Đặt lại là ẩn.
    static func countdownWidget(_ timer: TimerState?, now: Date) -> Widget? {
        guard let timer, timer.countsDown, timer.isRunning || timer.accumulated > 0 else {
            return nil
        }
        let value = timer.value(at: now)
        let string = DynamicText.duration(value, roundingUp: true)
        guard !string.isEmpty else {
            return nil
        }
        let label = timer.isRunning ? "Đếm ngược" : "Đếm ngược · tạm dừng"
        return Widget(label: label, value: string, color: countdownColor(value))
    }

    /// Giây còn lại của clip ghim ở `layer`; clip lặp thì còn lại của vòng này. `nil`: không phải video, chưa biết thời
    /// lượng hoặc đã hết.
    @MainActor static func clipRemaining(
        _ layer: LayerKind, state: ShowState, provider: any ShowContentProvider, now: Date
    ) -> (name: String, remaining: Double)? {
        guard case .media(let id, _)? = state.layers[layer], let info = provider.mediaInfo(id),
            info.kind == .video, let duration = info.duration, duration.isFinite, duration > 0
        else {
            return nil
        }
        // Tạm dừng (T1.22): vị trí đứng yên nên số giây còn lại cũng đứng yên.
        let elapsed = state.pinnedPosition(layer, at: now) ?? 0
        let action = state.layerEndOverride[layer] ?? info.effectiveEndAction
        let remaining =
            action == .loop ? duration - elapsed.truncatingRemainder(dividingBy: duration) : duration - elapsed
        guard remaining > 0 else {
            return nil
        }
        let name = URL(fileURLWithPath: info.originalName).deletingPathExtension().lastPathComponent
        return (name, remaining)
    }

    /// Video đang phát ở lớp Clip: tên, giây còn lại, vàng khi còn dưới giây cảnh báo (mặc định 10, chỉnh ở Cài đặt ›
    /// Màn hình nhắc). Chỉ lớp Clip (Phuoc 2026-12-17: "phải là của video lớp clip, không phải của lớp nền"): nền lặp
    /// hay lớp phủ không cần đếm ngược.
    @MainActor static func clipWidget(state: ShowState, provider: any ShowContentProvider, now: Date) -> Widget? {
        let warning = state.settings.stage.effectiveClipWarning
        for layer in [LayerKind.clip] {
            guard let clip = clipRemaining(layer, state: state, provider: provider, now: now) else {
                continue
            }
            let shown = clip.remaining.rounded(.up)
            var label = "Clip: " + clip.name
            if shown < warning, state.settings.stage.clipEndNotice,
                let notice = clipEndNotice(layer, state: state, provider: provider)
            {
                label += " · " + notice
            }
            return Widget(
                label: label, value: DynamicText.duration(clip.remaining, roundingUp: true),
                color: shown < warning ? yellow : .white, block: .clip)
        }
        return nil
    }

    /// Việc clip ghim ở `layer` sắp làm khi hết, cho người trên bục (T1.19 PR 3b): "rồi giữ khung cuối", "rồi trả lớp",
    /// "rồi → tên media". Clip lặp không báo (không có gì đổi trên màn).
    @MainActor static func clipEndNotice(
        _ layer: LayerKind, state: ShowState, provider: any ShowContentProvider
    ) -> String? {
        guard case .media(let id, _)? = state.layers[layer], let info = provider.mediaInfo(id) else {
            return nil
        }
        switch state.layerEndOverride[layer] ?? info.effectiveEndAction {
        case .loop:
            return nil
        case .hold:
            return "rồi giữ khung cuối"
        case .clear:
            return "rồi trả lớp"
        case .cue(let target):
            guard let name = provider.mediaInfo(target)?.originalName else {
                return "rồi giữ khung cuối"
            }
            return "rồi → " + URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
        }
    }

    /// Dải đỏ và chữ trắng lớn của thông báo; không có thông báo thì rỗng.
    static func messageItems(_ message: String?, inverted: Bool = false) -> [RenderItem] {
        guard let message, !message.allSatisfy(\.isWhitespace) else {
            return []
        }
        let inset = PixelRect(
            x: messageFrame.x + 48, y: messageFrame.y + 16, width: messageFrame.width - 96,
            height: messageFrame.height - 32)
        let block = TextBlock(
            string: message,
            style: style(size: 120, weight: 700, color: inverted ? messageBand : .white, alignment: .center),
            autoFit: AutoFit(mode: .shrink, minScale: 0.4), maxLines: 2)
        return [.color(inverted ? .white : messageBand, frame: messageFrame), .text(block, frame: inset)]
    }

    /// Dải lời nhắn theo trạng thái, kể cả pha nhấp nháy lúc `now`.
    static func messageItems(_ state: ShowState, now: Date) -> [RenderItem] {
        messageItems(state.stageMessage, inverted: messageFlashInverted(start: state.stageMessageFlashStart, now: now))
    }

    // MARK: Hình Zoom

    /// Khung nhỏ ở góc dưới phải.
    static let inputCornerFrame = PixelRect(x: 1232, y: 620, width: 640, height: 360)
    /// Khung Zoom "Cạnh chữ": nửa phải dưới hàng tiêu đề, 16:9; chữ trang thu về nửa trái.
    static let inputSideFrame = PixelRect(x: 960, y: 120, width: 912, height: 513)

    /// Vàng hổ phách của ghi chú.
    static let amber = RGBA(red: 0xFF, green: 0xBF, blue: 0x00)

    static func white(alpha: UInt8) -> RGBA {
        RGBA(red: 255, green: 255, blue: 255, alpha: alpha)
    }

    static func style(
        size: Double, weight: Int, color: RGBA, alignment: TextAlignment = .left, vertical: VerticalAlignment = .middle,
        fontFamily: String = "system"
    ) -> ResolvedTextStyle {
        ResolvedTextStyle(
            fontFamily: fontFamily, fontWeight: weight, fontSize: size, color: color, alignment: alignment,
            verticalAlignment: vertical, lineHeight: 1.15, letterSpacing: 0, stroke: .none, shadow: .none, box: .none)
    }

    /// Khoảng hở giữa vùng chữ trang kế và vùng phụ đề trên màn hình nhắc.
    static let captionGap: Double = 16

    /// Khối chữ của một vùng. `above` là vùng phụ đề: vùng chữ bị cắt đáy để nằm trên nó (nhường chỗ cho phụ đề).
    /// `rightOf` bớt bề rộng để chừa khung hình Zoom ở góc.
    static func text(
        _ string: String, _ region: Region, above caption: PixelRect? = nil, layout: Layout = Layout(),
        avoiding corners: [PixelRect] = []
    ) -> RenderItem {
        let block = TextBlock(
            string: string, style: layout.style(region), autoFit: region.autoFit, maxLines: region.maxLines)
        var frame = layout.frame(region)
        if let caption {
            frame.height = min(frame.height, max(0, caption.y - captionGap - frame.y))
        }
        for corner in corners where frame.y + frame.height > corner.y && frame.x + frame.width > corner.x {
            frame.width = max(0, corner.x - captionGap - frame.x)
        }
        return .text(block, frame: frame)
    }
}

extension RenderScene {
    /// Đặt `seek` cho các video có `playbackID` trong `seeks` (T1.24).
    mutating func markSeeks(_ seeks: [UUID: VideoSeek]) {
        for layerIndex in layers.indices {
            for itemIndex in layers[layerIndex].items.indices {
                guard case .video(var video, let frame, let fit) = layers[layerIndex].items[itemIndex],
                    let seek = seeks[video.playbackID]
                else {
                    continue
                }
                video.seek = seek
                layers[layerIndex].items[itemIndex] = .video(video, frame: frame, fit: fit)
            }
        }
    }

    /// Đặt `pausedAt` cho các video có `playbackID` trong `positions` (T1.22).
    /// Nền chuyển động có ``GeneratedBackground/stillOnBroadcast`` đứng ở ``GeneratedBackground/stillPosition`` (N7).
    /// Chỉ áp cho cảnh của Cửa sổ phát. Video thường và Nền chuyển động đã tạm dừng không đổi.
    @MainActor mutating func markGeneratedStill(provider: any ShowContentProvider) {
        for layerIndex in layers.indices {
            for itemIndex in layers[layerIndex].items.indices {
                guard case .video(var video, let frame, let fit) = layers[layerIndex].items[itemIndex],
                    video.pausedAt == nil,
                    let spec = provider.generatedBackground(video.media.id), spec.stillOnBroadcast
                else {
                    continue
                }
                video.pausedAt = GeneratedBackground.stillPosition
                layers[layerIndex].items[itemIndex] = .video(video, frame: frame, fit: fit)
            }
        }
    }

    mutating func markPaused(_ positions: [UUID: Double]) {
        for layerIndex in layers.indices {
            for itemIndex in layers[layerIndex].items.indices {
                guard case .video(var video, let frame, let fit) = layers[layerIndex].items[itemIndex],
                    let position = positions[video.playbackID]
                else {
                    continue
                }
                video.pausedAt = position
                layers[layerIndex].items[itemIndex] = .video(video, frame: frame, fit: fit)
            }
        }
    }
}
