import CoreGraphics
import CoreModel
import Foundation
import Metal
import QuartzCore
import os

/// Nguồn của một lớp kèm tỉ lệ đầu ra: cùng lớp nhưng đầu ra khác cỡ thì phải dựng lại chữ và ảnh.
struct LayerTarget: LayerSource {
    let layer: RenderLayer
    let scale: Double

    var contentID: UUID { layer.contentID }
    var motion: LayerMotion? { layer.motion }
    var textMotion: TextMotion? { layer.textMotion }
    var morphBounds: PixelRect? { LayerMotionPose.bounds(of: layer.items) }

    func morphs(from previous: LayerTarget) -> Bool {
        LayerMorph.isMorphable(from: previous.layer, to: layer)
    }

    /// Thời lượng hoà tan khi lớp chỉ bật hoặc tắt làm mờ (phông Zoom, Phuoc 2026-12-16), nội dung giữ nguyên.
    static let blurFade: Double = 0.4

    /// Lớp chỉ bật hoặc tắt làm mờ, phần tử giữ nguyên: hoà tan ``blurFade`` giây thay vì đổi tức thì. Kéo thanh
    /// làm mờ (mờ vẫn lớn hơn 0) vẫn thay tại chỗ để bảng chỉnh Cảnh phản hồi ngay.
    func inPlaceFade(from previous: LayerTarget) -> Double {
        let wasBlurred = (previous.layer.effects?.blurRadius ?? 0) > 0
        let isBlurred = (layer.effects?.blurRadius ?? 0) > 0
        guard wasBlurred != isBlurred, previous.layer.items == layer.items else {
            return 0
        }
        return Self.blurFade
    }
}

/// Một lệnh vẽ. `rect` tính theo điểm ảnh, gốc ở góc trên trái của khung vẽ (chưa cộng lề).
struct DrawCommand {
    enum Source {
        /// Texture đã sẵn (màu, ảnh, chữ).
        case texture(any MTLTexture)
        /// Video: lấy khung mới mỗi lần vẽ; `rect` là khung của phần tử, cách đặt tính theo cỡ khung video.
        case video(VideoRef, fit: ContentFit)
        /// Nguồn vào (TZ.3): lấy khung mới nhất mỗi lần vẽ, cắt theo `crop` rồi đặt theo `fit`.
        case input(InputRef, fit: ContentFit)
    }

    let source: Source
    let rect: CGRect
    let fit: QuadFit
    /// Dải hàng của từng dòng chữ trong texture (TE.1); rỗng khi không phải chữ.
    var lineBands: [ClosedRange<Int>] = []

    init(texture: any MTLTexture, rect: CGRect, fit: QuadFit) {
        source = .texture(texture)
        self.rect = rect
        self.fit = fit
    }

    init(video: VideoRef, rect: CGRect, fit: ContentFit) {
        source = .video(video, fit: fit)
        self.rect = rect
        self.fit = .stretch
    }

    init(input: InputRef, rect: CGRect, fit: ContentFit) {
        source = .input(input, fit: fit)
        self.rect = rect
        self.fit = .stretch
    }

    /// Nội dung động (video, nguồn vào): phải vẽ lại mỗi khung.
    var hasVideo: Bool {
        switch source {
        case .video, .input: return true
        case .texture: return false
        }
    }
}

/// Một video của lớp cần hỏi lại (``ResolvedLayer/reopening``): đủ tham số để gọi lại `availability`.
struct ReopenProbe {
    let video: VideoRef
    let size: CGSize
    let fit: ContentFit
}

/// Lớp đã dựng xong: giữ texture của chính nó, nên đệm có bỏ bớt cũng không mất hình trên màn.
struct ResolvedLayer {
    var commands: [DrawCommand]
    /// Màu phủ kín khung vẽ của lớp (chỉ lớp nền dùng để tô phần thừa ngoài khung vẽ).
    var letterbox: RGBA?
    /// Bo góc, độ mờ, viền, bóng của lớp (TB.3), theo điểm ảnh của khung vẽ logic; nhân `scale` khi vẽ.
    var effects: LayerEffects?
    var scale: CGFloat = 1
    /// Vùng bao các mục của lớp theo điểm ảnh của khung vẽ logic (chưa nhân `scale`): tâm phóng và khung cắt của
    /// chuyển động riêng (TB.5). `nil` khi lớp không có mục.
    var bounds: PixelRect?
    /// Vùng bao các mục của lớp (khung vẽ logic), mọi lớp đều có: điểm gốc khi morph (Phuoc chọn A 2026-12-28).
    var itemBounds: PixelRect?

    /// Video của lớp đang báo hỏng lúc dựng (thường là mở muộn: player còn giữ, khung đầu có thể tới sau). Bộ trộn hỏi
    /// lại mỗi nhịp trong ``LayerCompositor/reopenWindow`` giây: vừa giữ player khỏi bị dọn (M4), vừa dựng lại lớp khi
    /// khung tới. Video hỏng hẳn thì hết hạn là thôi hỏi, lớp vẫn hiện phần còn lại.
    var reopening: [ReopenProbe] = []
    /// Lần đầu bộ trộn hỏi lại video của lớp (giây của vòng vẽ); `nil` khi chưa hỏi.
    var reopenSince: Double?

    var hasVideo: Bool { commands.contains { $0.hasVideo } }

    /// Số dòng chữ nhiều nhất trong một ô chữ của lớp (TE.1): thời lượng hiệu ứng chữ tính theo số này.
    var textLineCount: Int { commands.map(\.lineBands.count).max() ?? 0 }
}

/// Khe của bộ trộn: theo `key` (mã vùng của Cảnh đầu ra, TB.3) khi có, để một cảnh có nhiều lớp cùng loại (hai
/// vùng nền, hai vùng nguồn vào, ảnh và mảng màu); không có `key` thì theo loại lớp như trước.
enum SlotKey: Hashable {
    case kind(LayerKind)
    case region(UUID)

    init(_ layer: RenderLayer) {
        self = layer.key.map(SlotKey.region) ?? .kind(layer.kind)
    }
}

/// Lớp đã làm mờ: texture nhỏ và vùng của lớp trên đích (điểm ảnh).
struct BlurredContent {
    let texture: any MTLTexture
    let rect: CGRect
}

/// Bộ trộn lớp của một đầu ra: mỗi khe (``SlotKey``) một `LayerSlot`, vẽ dưới lên trên, hoà tan theo khe.
///
/// Lớp không có `key` theo đặc tả T1.6: tối đa một lớp cho mỗi `LayerKind`. Lớp có `key` (vùng của Cảnh đầu ra)
/// có khe riêng. Cảnh lỡ có hai lớp cùng khe thì lớp sau thay lớp trước và có cảnh báo trong nhật ký.
///
/// Chỉ dùng trên một luồng (luồng vẽ của đầu ra, hoặc luồng gọi `renderOffscreen`).
final class LayerCompositor {
    private let gpu: GPUContext
    private let pipelines: Compositor
    private let cache: TextureCache
    /// Dựng ngoài màn hình: chờ dựng xong mọi texture thay vì giữ lớp cũ.
    private let blocking: Bool
    private let video: any VideoFrameProvider
    private let consumer: VideoConsumer
    private let inputs: any InputFrameProvider
    /// Xoá khung bằng màu trong suốt (alpha 0) thay vì đen (TX.1, Hình chia sẻ có Kiểu nền trong suốt): phần không
    /// có lớp nào và phần thừa ngoài khung vẽ đều trong suốt. Tắt (mặc định): không đổi một lệnh vẽ nào.
    var transparentClear = false
    /// Tài nguyên khung video của lần `encode` đang ghi, giữ tới khi GPU dựng xong.
    private var retainedFrames: [AnyObject] = []
    /// Vùng cắt đang đặt trên bộ mã hoá đang vẽ (khung vẽ, hay vùng của lớp có cắt mép). Vẽ nguồn vào đặt vùng cắt
    /// riêng rồi trả lại đúng vùng này, không mở ra cả đích (dò lỗi 25/12, M15).
    private var activeScissor: MTLScissorRect?
    /// Tài nguyên khung mà GPU đã dựng xong, chờ luồng vẽ nhả ở lần `encode` sau (lần văng 24/12, `ban-do-ma.md`): không
    /// để lần nhả cuối và lần huỷ đối tượng chạy trên hàng đợi hoàn tất của Metal, nơi app đã văng.
    private let finishedFrames = FinishedFrames()
    /// Các loại tài nguyên khung của lần `encode` trước, để chỉ ghi nhật ký khi bộ loại đổi (dấu vết cho lần văng sau).
    private var retainedKinds: Set<ObjectIdentifier> = []

    private var slots: [SlotKey: LayerSlot<LayerTarget, ResolvedLayer>] = [:]
    /// Loại lớp của từng khe, để xếp khe đang biến mất vào đúng tầng.
    private var slotKinds: [SlotKey: LayerKind] = [:]
    /// Khe trùng đã cảnh báo, giữ tới khi cảnh hết trùng khe đó.
    private var warnedDuplicates: Set<SlotKey> = []
    private var scene: RenderScene?
    private var intermediates: [any MTLTexture] = []
    /// Làm mờ lớp ở độ phân giải giảm; chỉ tạo khi có lớp mờ.
    private var blurrer: LayerBlurrer?
    /// Ô làm mờ kế tiếp trong lần `encode` đang ghi.
    private var blurIndex = 0
    /// Phông camera đã làm mờ của khung đang vẽ (TV.6), cùng khung camera đã dùng để làm mờ: mục camera vẽ đúng khung
    /// đó, phông và người không lệch nhau một khung. Xoá đầu mỗi khung.
    private var backdrops: [InputSourceID: Backdrop] = [:]

    private struct Backdrop {
        let frame: InputFrame
        let blurred: any MTLTexture
    }
    private let logger = Logger(.render, "LayerCompositor")

    init(
        gpu: GPUContext,
        pipelines: Compositor,
        cache: TextureCache,
        blocking: Bool,
        video: any VideoFrameProvider = StillVideoProvider.empty,
        consumer: VideoConsumer = VideoConsumer(role: .program),
        inputs: any InputFrameProvider = NoInputFrames()
    ) {
        self.inputs = inputs
        self.gpu = gpu
        self.pipelines = pipelines
        self.cache = cache
        self.blocking = blocking
        self.video = video
        self.consumer = consumer
    }

    /// Cảnh đang vẽ có video hoặc đang chuyển cảnh: phải vẽ lại mỗi khung.
    var isAnimating: Bool {
        isTransitioning
            || slots.values.contains { slot in
                (slot.shown.content?.hasVideo ?? false) || (slot.target.content?.hasVideo ?? false)
            }
    }

    /// Cảnh mới nhất đã nhận.
    var currentScene: RenderScene? { scene }

    /// Có lớp nào đang hoà tan không.
    var isTransitioning: Bool { slots.values.contains { $0.transition != nil || $0.morph != nil } }

    /// Thời gian hỏi lại video báo hỏng của một lớp (``ResolvedLayer/reopening``): dài hơn hạn mở cứng của bể player
    /// (`VideoPlayerPool.defaultHardOpenTimeout`, 30 giây), sau đó video hoặc đã lên, hoặc đã hỏng hẳn.
    static let reopenWindow: Double = 35

    private var cutTracker = CutSerialTracker()
    /// Số cảnh đã ghép khe cho morph (``adoptMovedSlots(_:scale:time:)``).
    private var adoptedRevision: UInt64?

    /// Sau lần `update` gần nhất còn lớp chưa dựng xong (chữ, ảnh, khung video đầu): phải thử lại ở nhịp sau.
    private(set) var hasPendingLayers = false

    /// Nhận cảnh mới nhất cho khung ở thời điểm `time`, cho đầu ra có kích thước `targetSize` (điểm ảnh).
    func update(scene: RenderScene, targetSize: CGSize, time: Double) {
        self.scene = scene
        // Bấm F1 hay phím xoá lần nữa khi đang mờ: lớp đích đã trống sẵn nên `LayerSlot.update` không thấy gì đổi, phải
        // bỏ dở lượt mờ ở đây.
        if cutTracker.isNewCut(scene.cutSerial) {
            for key in Array(slots.keys) { slots[key]?.finishNow() }
        }
        let layout = CanvasLayout(canvasSize: scene.canvasSize.cgSize, targetSize: targetSize)
        var present: Set<SlotKey> = []
        var duplicates: Set<SlotKey> = []
        var pending = false
        // Hai lớp cùng khe: chỉ lớp sau vào khe. Trước đây cả hai lần lượt cập nhật khe mỗi khung, nên khe hoà tan qua
        // lại mãi và LED hiện lớp trước (dò lỗi 25/12, M14).
        var lastIndex: [SlotKey: Int] = [:]
        for (index, layer) in scene.layers.enumerated() {
            lastIndex[SlotKey(layer)] = index
        }
        if scene.morph != nil, scene.revision == 0 || scene.revision != adoptedRevision {
            adoptedRevision = scene.revision
            adoptMovedSlots(scene, scale: Double(layout.scale), time: time)
        }
        for (index, layer) in scene.layers.enumerated() {
            let key = SlotKey(layer)
            if !present.insert(key).inserted, duplicates.insert(key).inserted, !warnedDuplicates.contains(key) {
                logger.warning("Cảnh có hai lớp \(layer.kind.rawValue, privacy: .public) cùng khe: chỉ vẽ lớp sau")
            }
            guard lastIndex[key] == index else { continue }
            slotKinds[key] = layer.kind
            let source = LayerTarget(layer: layer, scale: Double(layout.scale))
            slots[key, default: LayerSlot()].update(
                source: source,
                spec: scene.transition,
                time: time,
                morphSpec: scene.morph,
                lineCount: { $0.textLineCount },
                resolve: { resolve($0, canvas: scene.canvasSize, layout: layout) })
            if slots[key]?.target.source != source { pending = true }
            if reopen(key, time: time, resolve: { resolve($0, canvas: scene.canvasSize, layout: layout) }) {
                pending = true
            }
        }
        hasPendingLayers = pending
        // `update` chạy mỗi khung: chỉ cảnh báo khi khe trùng mới xuất hiện, không ghi lại mỗi khung (trận nhật ký
        // 75 dòng mỗi giây trên Mac mini 15/12).
        warnedDuplicates = duplicates
        for key in slots.keys where !present.contains(key) {
            slots[key]?.update(source: nil, spec: scene.transition, time: time) { _ in nil }
            if slots[key]?.isIdle == true {
                slots[key] = nil
                slotKinds[key] = nil
            }
        }
    }

    /// Đổi Cảnh mà lớp sang vùng khác (khe theo mã vùng đổi): khe cũ đang rời cảnh có nguồn chỉ khác chỗ, cỡ với lớp
    /// mới thì chuyển sang khe mới, để lớp morph từ chỗ cũ thay vì mờ ra chỗ cũ và mờ vào chỗ mới (ghép theo mã vùng,
    /// rồi theo loại). Chỉ chạy khi cảnh mới tới, không mỗi khung.
    private func adoptMovedSlots(_ scene: RenderScene, scale: Double, time: Double) {
        var incoming: Set<SlotKey> = []
        for layer in scene.layers { incoming.insert(SlotKey(layer)) }
        var leaving = slots.keys.filter { !incoming.contains($0) && slots[$0]?.target.source != nil }
        guard !leaving.isEmpty else { return }
        for layer in scene.layers {
            let key = SlotKey(layer)
            guard slots[key] == nil else { continue }
            let target = LayerTarget(layer: layer, scale: scale)
            guard
                let index = leaving.firstIndex(where: { old in
                    slots[old]?.target.source.map { target.morphs(from: $0) } == true
                })
            else { continue }
            let old = leaving.remove(at: index)
            slots[key] = slots.removeValue(forKey: old)
            slotKinds[key] = slotKinds.removeValue(forKey: old)
            if leaving.isEmpty { return }
        }
    }

    /// Hỏi lại video báo hỏng của lớp ở khe `key` (``ResolvedLayer/reopening``); có video đã lên thì dựng lại lớp tại
    /// chỗ. Trả `true` khi còn phải hỏi ở nhịp sau (vòng vẽ phải chạy tiếp).
    private func reopen(_ key: SlotKey, time: Double, resolve: (LayerTarget) -> ResolvedLayer?) -> Bool {
        guard var content = slots[key]?.target.content, !content.reopening.isEmpty else { return false }
        let since = content.reopenSince ?? time
        if content.reopenSince == nil {
            content.reopenSince = since
            slots[key]?.reresolve { _ in content }
        }
        guard time - since < Self.reopenWindow else { return false }
        let consumer = self.consumer
        let back = content.reopening.contains {
            video.availability(of: $0.video, for: consumer, frame: $0.size, fit: $0.fit) == .ready
        }
        if back {
            slots[key]?.reresolve { source in
                guard var layer = resolve(source) else { return nil }
                layer.reopenSince = since
                return layer
            }
        }
        return slots[key]?.target.content?.reopening.isEmpty == false
    }

    /// Ghi lệnh vẽ khung ở thời điểm `time` vào `commandBuffer`, đích là `target`.
    func encode(into commandBuffer: any MTLCommandBuffer, target: any MTLTexture, time: Double) {
        let targetSize = CGSize(width: target.width, height: target.height)
        guard let scene else {
            clear(commandBuffer, target: target, color: transparentClear ? Self.transparent : .black)
            return
        }
        let layout = CanvasLayout(canvasSize: scene.canvasSize.cgSize, targetSize: targetSize)
        let canvasPixels = CGSize(
            width: max(1, (scene.canvasSize.width * Double(layout.scale)).rounded()),
            height: max(1, (scene.canvasSize.height * Double(layout.scale)).rounded())
        )

        blurIndex = 0
        finishedFrames.release()
        prepareBackdrops(scene, commandBuffer: commandBuffer)
        let canvasBounds = CGRect(origin: layout.offset, size: canvasPixels)
        enum Step {
            case steady(ResolvedLayer, BlurredContent?)
            case dissolve(from: any MTLTexture, to: any MTLTexture, t: Double)
            /// Chuyển động riêng (TB.5): vẽ thẳng lên đích với dáng đã tính, không qua texture trung gian.
            case motion(ResolvedLayer, LayerMotionPose)
            /// Hiệu ứng chữ (TE.1): dòng trang cũ ra, dòng trang mới vào nối sau; vẽ thẳng lên đích.
            case text(TextMotionRun, from: ResolvedLayer?, to: ResolvedLayer?, elapsed: Double)
            /// Morph (Phuoc chọn A 2026-12-28): lớp dời, co giãn vào vùng bao `rect` (khung vẽ logic).
            case morph(ResolvedLayer, rect: PixelRect, BlurredContent?)
        }
        var steps: [Step] = []
        var used = 0
        for key in drawOrder(scene) {
            guard let slot = slots[key] else { continue }
            switch slot.plan(at: time) {
            case .nothing:
                continue
            case .steady(let layer):
                let blurred = prepareBlur(
                    layer, commandBuffer: commandBuffer, origin: layout.offset, bounds: canvasBounds, time: time)
                steps.append(.steady(layer, blurred))
            case .dissolve(let from, let to, let t):
                guard
                    let fromTexture = intermediate(index: used, size: canvasPixels),
                    let toTexture = intermediate(index: used + 1, size: canvasPixels)
                else {
                    // Không cấp được texture trung gian: vẽ đích ngay, không để màn trống.
                    if let to { steps.append(.steady(to, nil)) }
                    continue
                }
                used += 2
                drawLayerOffscreen(commandBuffer, layer: from, into: fromTexture, time: time)
                drawLayerOffscreen(commandBuffer, layer: to, into: toTexture, time: time)
                steps.append(.dissolve(from: fromTexture, to: toTexture, t: t))
            case .motion(let kind, let from, let to, let progress):
                if let from {
                    steps.append(.motion(from, Self.pose(kind, role: .outgoing, progress: progress, layer: from)))
                }
                if let to {
                    steps.append(.motion(to, Self.pose(kind, role: .incoming, progress: progress, layer: to)))
                }
            case .text(let run, let from, let to, let elapsed):
                steps.append(.text(run, from: from, to: to, elapsed: elapsed))
            case .morph(let layer, let rect):
                let blurred = prepareBlur(
                    layer, commandBuffer: commandBuffer, origin: layout.offset, bounds: canvasBounds, time: time)
                steps.append(.morph(layer, rect: rect, blurred))
            }
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = letterboxColor(at: time).clearColor
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "Compose"
        let canvasRect = CGRect(origin: layout.offset, size: canvasPixels)
        // Khung vẽ nằm ngoài đích (không xảy ra với kích thước hợp lệ): chỉ tô màu phần thừa.
        if let scissor = Self.scissor(canvasRect, targetSize: targetSize) {
            encoder.setScissorRect(scissor)
            activeScissor = scissor
        } else {
            activeScissor = nil
            steps.removeAll()
        }
        for step in steps {
            switch step {
            case .steady(let layer, let blurred):
                draw(
                    layer, encoder: encoder, origin: layout.offset, targetSize: targetSize, time: time,
                    blurred: blurred)
            case .dissolve(let from, let to, let t):
                pipelines.drawDissolve(
                    encoder,
                    from: from,
                    to: to,
                    t: Float(t),
                    rect: canvasRect,
                    targetSize: targetSize
                )
            case .motion(let layer, let pose):
                drawPosed(
                    layer, pose: pose, encoder: encoder, origin: layout.offset, targetSize: targetSize,
                    canvasRect: canvasRect, time: time)
            case .text(let run, let from, let to, let elapsed):
                if let from {
                    drawTextLines(
                        from, encoder: encoder, origin: layout.offset, targetSize: targetSize, canvasRect: canvasRect,
                        time: time
                    ) { line, lines in run.outgoing(line: line, lines: lines, elapsed: elapsed) }
                }
                if let to {
                    drawTextLines(
                        to, encoder: encoder, origin: layout.offset, targetSize: targetSize, canvasRect: canvasRect,
                        time: time
                    ) { line, _ in run.incoming(line: line, elapsed: elapsed) }
                }
            case .morph(let layer, let rect, let blurred):
                drawMorphed(
                    layer, rect: rect, encoder: encoder, origin: layout.offset, targetSize: targetSize, time: time,
                    blurred: blurred)
            }
        }
        encoder.endEncoding()
        noteRetainedKinds()
        if !retainedFrames.isEmpty {
            let frames = FinishedFrames.Frames(retainedFrames)
            retainedFrames.removeAll()
            // GPU xong thì chỉ chuyển danh sách sang hộp chờ (giữ thêm một tham chiếu); luồng vẽ nhả ở lần `encode` sau.
            commandBuffer.addCompletedHandler { [finishedFrames] _ in
                finishedFrames.add(frames)
            }
        }
    }

    /// Ghi nhật ký (mức notice, chỉ khi đổi) các loại tài nguyên khung đang giữ cho GPU: lần văng sau đọc được nguồn nào
    /// (IOSurface Zoom, CVMetalTexture video, camera) đang có mặt ngay trước lúc văng.
    private func noteRetainedKinds() {
        let kinds = Set(retainedFrames.map { ObjectIdentifier(type(of: $0)) })
        guard kinds != retainedKinds else { return }
        retainedKinds = kinds
        let names = retainedFrames.reduce(into: [String: Int]()) {
            $0[String(describing: type(of: $1)), default: 0] += 1
        }
        .sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: ", ")
        logger.notice("Tài nguyên khung giữ cho GPU đổi: \(names.isEmpty ? "không có" : names, privacy: .public)")
    }

    // MARK: - Dựng lớp

    private func resolve(_ target: LayerTarget, canvas: PixelSize, layout: CanvasLayout) -> ResolvedLayer? {
        var commands: [DrawCommand] = []
        var reopening: [ReopenProbe] = []
        commands.reserveCapacity(target.layer.items.count)
        let scale = layout.scale
        for item in target.layer.items {
            switch item {
            case .color(let color, let frame):
                guard color.alpha > 0 else { continue }
                switch cache.lookup(.color(color), blocking: blocking) {
                case .ready(let cached):
                    let rect = Self.scaled(frame, scale)
                    commands.append(DrawCommand(texture: cached.texture, rect: rect, fit: .stretch))
                case .pending:
                    return nil
                case .failed:
                    continue
                }
            case .image(let media, let frame, let fit):
                let rect = Self.scaled(frame, scale)
                let size = layout.pixelSize(frame.cgRect.size)
                let key = ImageKey(media: media.id, pixelWidth: size.width, pixelHeight: size.height, fit: fit)
                switch cache.lookup(.image(key), blocking: blocking) {
                case .ready(let cached):
                    commands.append(Self.imageCommand(cached.texture, rect: rect, fit: fit))
                case .pending:
                    return nil
                case .failed:
                    // Ảnh mất hoặc hỏng: không vẽ gì thay thế lên đầu ra (lỗi chỉ báo trên màn điều khiển).
                    continue
                }
            case .text(let block, let frame):
                guard !block.string.isEmpty else { continue }
                let size = layout.pixelSize(frame.cgRect.size)
                let key = TextBlockKey(
                    block,
                    pixelWidth: size.width,
                    pixelHeight: size.height,
                    scale: Double(scale),
                    // Phụ đề đi ở lớp `message` (`SceneResolver.captionLayer`); thông báo màn nhắc cũng ở lớp này, ít
                    // và hiếm đổi nên chung ngăn có trần với phụ đề.
                    caption: target.layer.kind == .message
                )
                switch cache.lookup(.text(key), blocking: blocking) {
                case .ready(let cached):
                    let origin = CGPoint(
                        x: (frame.x * Double(scale)).rounded() - Double(cached.padding),
                        y: (frame.y * Double(scale)).rounded() - Double(cached.padding)
                    )
                    let rect = CGRect(
                        origin: origin,
                        size: CGSize(width: cached.texture.width, height: cached.texture.height)
                    )
                    var command = DrawCommand(texture: cached.texture, rect: rect, fit: .stretch)
                    command.lineBands = target.layer.textMotion == nil ? [] : cached.lineBands
                    commands.append(command)
                case .pending:
                    return nil
                case .failed:
                    continue
                }
            case .video(let ref, let frame, let fit):
                let rect = Self.scaled(frame, scale)
                switch video.availability(of: ref, for: consumer, frame: rect.size, fit: fit) {
                case .ready:
                    commands.append(DrawCommand(video: ref, rect: rect, fit: fit))
                case .pending:
                    // Chưa có khung đầu tiên: giữ lớp cũ. Dựng ngoài màn hình thì bỏ qua thay vì chờ mãi.
                    if blocking { continue }
                    return nil
                case .failed:
                    if !blocking { reopening.append(ReopenProbe(video: ref, size: rect.size, fit: fit)) }
                    continue
                }
            case .input(let ref, let frame, let fit):
                // Luôn giữ mục: khung lấy lúc vẽ (`drawInput`), chưa có khung thì không vẽ gì, lớp dưới lộ ra. Không
                // quyết lúc dựng lớp: lớp đã dựng được giữ tới khi cảnh đổi, nên một lần nguồn chưa có khung (Sân khấu
                // Zoom vừa thức dậy sau khi bị trang chiếu che) làm nền đen mãi (Phuoc báo 2026-12-10).
                commands.append(DrawCommand(input: ref, rect: Self.scaled(frame, scale), fit: fit))
            }
        }
        return ResolvedLayer(
            commands: commands, letterbox: Self.coveringColor(target.layer, canvas: canvas),
            effects: target.layer.effects, scale: scale,
            bounds: target.layer.motion == nil && target.layer.textMotion == nil
                ? nil : LayerMotionPose.bounds(of: target.layer.items),
            itemBounds: LayerMotionPose.bounds(of: target.layer.items),
            reopening: reopening)
    }

    static func imageCommand(_ texture: any MTLTexture, rect: CGRect, fit: ContentFit) -> DrawCommand {
        switch fit {
        case .fit:
            let size = CGSize(width: texture.width, height: texture.height)
            return DrawCommand(texture: texture, rect: aspectFitRect(contentSize: size, in: rect), fit: .stretch)
        case .fill:
            return DrawCommand(texture: texture, rect: rect, fit: .fill)
        case .stretch:
            return DrawCommand(texture: texture, rect: rect, fit: .stretch)
        }
    }

    static func scaled(_ frame: PixelRect, _ scale: CGFloat) -> CGRect {
        CGRect(
            x: frame.x * Double(scale),
            y: frame.y * Double(scale),
            width: frame.width * Double(scale),
            height: frame.height * Double(scale)
        )
    }

    // MARK: - Vẽ

    private func draw(
        _ layer: ResolvedLayer,
        encoder: any MTLRenderCommandEncoder,
        origin: CGPoint,
        targetSize: CGSize,
        time: Double,
        blurred: BlurredContent? = nil,
        pose: ItemGeometry? = nil
    ) {
        // Lớp không còn gì để vẽ (ảnh hỏng, video chưa có khung): không vẽ viền, bóng trơ trọi.
        let effects = layer.commands.isEmpty ? nil : layer.effects
        var mask: MaskParams?
        if let effects {
            mask = drawUnderlay(effects, scale: layer.scale, encoder: encoder, origin: origin, targetSize: targetSize)
        }
        defer {
            if let effects {
                drawBorder(effects, scale: layer.scale, encoder: encoder, origin: origin, targetSize: targetSize)
            }
        }
        if let blurred {
            // Lớp mờ: texture đã làm mờ ở độ phân giải giảm, phóng lên vùng của lớp qua mặt nạ (bo góc, chỉnh màu).
            pipelines.drawQuad(
                encoder, texture: blurred.texture, rect: blurred.rect, targetSize: targetSize, fit: .stretch,
                mask: mask)
            return
        }
        for command in layer.commands {
            let resolved: DrawCommand
            var lift = false
            switch command.source {
            case .texture:
                resolved = command
            case .video(let ref, let fit):
                guard let frame = video.frame(of: ref, for: consumer, at: time) else {
                    // Lớp đã dựng mà không còn khung: mọi vòng vẽ ngừng quá `idleTimeout` (màn ngủ rồi thức, macOS sắp
                    // lại màn) nên bể đã dọn player. Hỏi lại để bể mở lại player; trước đây nền video trống và mất
                    // tiếng tới khi đổi trang (dò lỗi 25/12, M1). Bể còn giữ player thì lời hỏi chỉ đánh dấu đang dùng.
                    if !blocking { _ = video.availability(of: ref, for: consumer, frame: command.rect.size, fit: fit) }
                    continue
                }
                if let retain = frame.retain { retainedFrames.append(retain) }
                resolved = Self.imageCommand(frame.texture, rect: command.rect, fit: fit)
                lift = frame.lift
            case .input(let ref, let fit):
                drawInput(
                    ref, fit: fit, rect: Self.posed(command.rect, pose), encoder: encoder, origin: origin,
                    targetSize: targetSize, mask: mask)
                continue
            }
            guard case .texture(let texture) = resolved.source else { continue }
            pipelines.drawQuad(
                encoder,
                texture: texture,
                rect: Self.posed(resolved.rect, pose).offsetBy(dx: origin.x, dy: origin.y),
                targetSize: targetSize,
                fit: resolved.fit,
                mask: lift ? Self.lifted(mask) : mask
            )
        }
    }

    /// Mặt nạ của lớp kèm cờ nâng tông HLG; lớp không có mặt nạ thì mặt nạ phủ khắp nơi.
    static func lifted(_ mask: MaskParams?) -> MaskParams {
        var lifted = mask ?? MaskParams(rect: CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6), radius: 0, opacity: 1)
        lifted.lift = 1
        return lifted
    }

    // MARK: - Chuyển động riêng (TB.5)

    /// Dáng của lớp `layer` trong chuyển động `kind`; dời tính theo chiều cao vùng bao của lớp.
    static func pose(
        _ kind: LayerMotion.Kind, role: LayerMotionPose.Role, progress: Double, layer: ResolvedLayer
    ) -> LayerMotionPose {
        LayerMotionPose.pose(kind, role: role, progress: progress, height: layer.bounds?.height ?? 0)
    }

    /// Dáng hình học áp lên từng lệnh vẽ của một lớp, theo điểm ảnh của khung vẽ (chưa cộng lề).
    enum ItemGeometry {
        /// Chuyển động riêng (TB.5): phóng quanh tâm `bounds` rồi dời.
        case motion(LayerMotionPose, bounds: PixelRect)
        /// Morph: vùng bao `content` của nội dung đặt vào vùng `current`, co giãn hai chiều riêng.
        case morph(content: PixelRect, current: PixelRect)
    }

    /// Lệnh vẽ `rect` (điểm ảnh của khung vẽ, chưa cộng lề) sau khi áp dáng; `pose` đã đổi sang điểm ảnh.
    static func posed(_ rect: CGRect, _ pose: ItemGeometry?) -> CGRect {
        guard let pose else { return rect }
        let item = PixelRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
        switch pose {
        case .motion(let motion, let bounds):
            return motion.apply(to: item, in: bounds).cgRect
        case .morph(let content, let current):
            return LayerMorph.map(item, from: content, to: current).cgRect
        }
    }

    // MARK: - Morph (Phuoc chọn A 2026-12-28)

    /// Vẽ một lớp đang morph: mọi lệnh vẽ, vùng cắt (bo góc, viền, bóng) và bản làm mờ dời, co giãn từ vùng bao của
    /// nội dung sang vùng `rect` lúc này. Chữ là ảnh đã dựng ở cỡ đích nên co giãn rồi nét lại khi tới nơi; video,
    /// nguồn vào đặt lại theo khung mỗi khung. Không cấp phát: chỉ chép cấu trúc nhỏ.
    private func drawMorphed(
        _ layer: ResolvedLayer, rect: PixelRect, encoder: any MTLRenderCommandEncoder, origin: CGPoint,
        targetSize: CGSize, time: Double, blurred: BlurredContent?
    ) {
        guard let bounds = layer.itemBounds, bounds.width > 0, bounds.height > 0 else {
            draw(layer, encoder: encoder, origin: origin, targetSize: targetSize, time: time, blurred: blurred)
            return
        }
        var morphed = layer
        if var effects = layer.effects, let clip = effects.clip {
            effects.clip = LayerMorph.map(clip, from: bounds, to: rect)
            morphed.effects = effects
        }
        let scale = Double(layer.scale)
        let geometry = ItemGeometry.morph(
            content: PixelRect(
                x: bounds.x * scale, y: bounds.y * scale, width: bounds.width * scale, height: bounds.height * scale),
            current: PixelRect(
                x: rect.x * scale, y: rect.y * scale, width: rect.width * scale, height: rect.height * scale))
        let movedBlur = blurred.map { blurred in
            BlurredContent(
                texture: blurred.texture,
                rect: Self.posed(blurred.rect.offsetBy(dx: -origin.x, dy: -origin.y), geometry)
                    .offsetBy(dx: origin.x, dy: origin.y))
        }
        draw(
            morphed, encoder: encoder, origin: origin, targetSize: targetSize, time: time, blurred: movedBlur,
            pose: geometry)
    }

    /// Vẽ một lớp đang chuyển động riêng: dời, phóng các lệnh vẽ quanh tâm vùng bao, nhân độ đục vào hiệu ứng của
    /// lớp, cắt trong vùng bao khi dáng yêu cầu (Cuộn). Không cấp phát: chỉ chép cấu trúc nhỏ.
    private func drawPosed(
        _ layer: ResolvedLayer, pose: LayerMotionPose, encoder: any MTLRenderCommandEncoder, origin: CGPoint,
        targetSize: CGSize, canvasRect: CGRect, time: Double
    ) {
        guard pose.opacity > 0.001, pose.scale > 0.001 else { return }
        var posed = layer
        var effects = layer.effects ?? LayerEffects()
        effects.opacity = min(max(effects.opacity, 0), 1) * pose.opacity
        guard let bounds = layer.bounds else {
            // Lớp không có khung chuyển động (trang cũ không có hiệu ứng chữ, dò lỗi 25/12 M3): chỉ mờ theo dáng, không
            // dời, không co. Trước đây vẽ nguyên 100% chồng dưới chữ mới rồi bật mất khi hết hiệu ứng.
            posed.effects = effects
            draw(posed, encoder: encoder, origin: origin, targetSize: targetSize, time: time)
            return
        }
        if let clip = effects.clip {
            effects.clip = pose.apply(to: clip, in: bounds)
            effects.cornerRadius *= pose.scale
        }
        posed.effects = effects
        let scale = Double(layer.scale)
        var pixelPose = pose
        pixelPose.offsetY *= scale
        let pixelBounds = PixelRect(
            x: bounds.x * scale, y: bounds.y * scale, width: bounds.width * scale, height: bounds.height * scale)
        let clipped = pose.clipsToBounds
        if clipped {
            let window = pixelBounds.cgRect.offsetBy(dx: origin.x, dy: origin.y).intersection(canvasRect)
            guard let scissor = Self.scissor(window, targetSize: targetSize) else { return }
            encoder.setScissorRect(scissor)
            activeScissor = scissor
        }
        draw(
            posed, encoder: encoder, origin: origin, targetSize: targetSize, time: time,
            pose: .motion(pixelPose, bounds: pixelBounds))
        if clipped, let scissor = Self.scissor(canvasRect, targetSize: targetSize) {
            encoder.setScissorRect(scissor)
            activeScissor = scissor
        }
    }

    // MARK: - Hiệu ứng chữ (TE.1)

    /// Số lát dọc của Quét sáng: mép mềm 25% bề ngang phủ khoảng 12 lát.
    static let sweepSlices = 48
    /// Số bản sao lệch của Nhoè rõ quanh tâm (cộng một bản ở tâm).
    static let focusTaps = 8

    /// Vẽ một trang đang vào hoặc đang ra theo hiệu ứng chữ: mỗi dòng của mỗi ô chữ là một dải của texture, vẽ với dáng
    /// riêng `pose(dòng, số dòng của ô)`. Phần không phải chữ (ảnh, video, mảng màu của trang), trang cũ không có hiệu
    /// ứng chữ và lớp có hiệu ứng lớp (bo góc, viền) mờ cả khối theo dòng đầu. Không cấp phát texture nào: chỉ thêm
    /// lượt vẽ dải.
    private func drawTextLines(
        _ layer: ResolvedLayer, encoder: any MTLRenderCommandEncoder, origin: CGPoint, targetSize: CGSize,
        canvasRect: CGRect, time: Double, pose linePose: (_ line: Int, _ lines: Int) -> TextLinePose
    ) {
        let leadOpacity = linePose(0, 1).blockOpacity
        guard layer.effects == nil else {
            drawPosed(
                layer, pose: LayerMotionPose(opacity: leadOpacity), encoder: encoder, origin: origin,
                targetSize: targetSize, canvasRect: canvasRect, time: time)
            return
        }
        var rest = layer
        rest.commands = layer.commands.filter { $0.lineBands.isEmpty }
        if !rest.commands.isEmpty, leadOpacity > 0.001 {
            drawPosed(
                rest, pose: LayerMotionPose(opacity: leadOpacity), encoder: encoder, origin: origin,
                targetSize: targetSize, canvasRect: canvasRect, time: time)
        }
        for command in layer.commands where !command.lineBands.isEmpty {
            guard case .texture(let texture) = command.source else { continue }
            let rect = command.rect.offsetBy(dx: origin.x, dy: origin.y)
            let rows = Double(max(1, texture.height))
            let bands = command.lineBands
            for (index, band) in bands.enumerated() {
                let pose = linePose(index, bands.count)
                guard pose.opacity > 0.001 else { continue }
                // Dải vẽ trải tới giữa khe với dòng kề, để phần mờ viền chữ không bị cắt.
                let top = index == 0 ? 0 : Double(bands[index - 1].upperBound + band.lowerBound + 1) / 2
                let bottom =
                    index == bands.count - 1 ? rows : Double(band.upperBound + bands[index + 1].lowerBound + 1) / 2
                guard bottom > top else { continue }
                let rowScale = rect.height / rows
                let bandHeight = Double(band.count) * rowScale
                let strip = CGRect(
                    x: rect.minX, y: rect.minY + top * rowScale + pose.offsetY * bandHeight, width: rect.width,
                    height: (bottom - top) * rowScale)
                let uv = CGRect(x: 0, y: top / rows, width: 1, height: (bottom - top) / rows)
                drawStrip(
                    texture, uv: uv, rect: strip, pose: pose, blurRadius: pose.blur * bandHeight, encoder: encoder,
                    targetSize: targetSize)
            }
        }
    }

    /// Một dải dòng chữ: Quét sáng chia lát dọc theo mép mềm; Nhoè rõ vẽ thêm bản sao lệch quanh tâm (nhoè rẻ, không
    /// cần lượt làm mờ riêng); còn lại vẽ một lần.
    private func drawStrip(
        _ texture: any MTLTexture, uv: CGRect, rect: CGRect, pose: TextLinePose, blurRadius: Double,
        encoder: any MTLRenderCommandEncoder, targetSize: CGSize
    ) {
        if let edge = pose.wipeEdge {
            drawWipe(
                texture, uv: uv, rect: rect, edge: edge, opacity: pose.opacity, encoder: encoder, targetSize: targetSize
            )
            return
        }
        if let edge = pose.sweepEdge {
            let soft = TextLinePose.sweepSoftness
            // Phần đã hiện đủ: một lượt.
            let solid = min(1, max(0, edge))
            if solid > 0 {
                pipelines.drawQuad(
                    encoder, texture: texture,
                    uv: CGRect(x: uv.minX, y: uv.minY, width: uv.width * solid, height: uv.height),
                    rect: CGRect(x: rect.minX, y: rect.minY, width: rect.width * solid, height: rect.height),
                    targetSize: targetSize, opacity: Float(pose.opacity))
            }
            let count = Self.sweepSlices
            for slice in 0..<count {
                let start = Double(slice) / Double(count)
                let end = Double(slice + 1) / Double(count)
                guard end > solid else { continue }
                let from = max(start, solid)
                let center = (from + end) / 2
                let alpha = min(1, max(0, 1 - (center - edge) / soft))
                guard alpha > 0.001 else { break }
                pipelines.drawQuad(
                    encoder, texture: texture,
                    uv: CGRect(
                        x: uv.minX + uv.width * from, y: uv.minY, width: uv.width * (end - from), height: uv.height),
                    rect: CGRect(
                        x: rect.minX + rect.width * from, y: rect.minY, width: rect.width * (end - from),
                        height: rect.height),
                    targetSize: targetSize, opacity: Float(alpha * pose.opacity))
            }
            return
        }
        guard blurRadius > 0.5, blurRadius.isFinite else {
            pipelines.drawQuad(
                encoder, texture: texture, uv: uv, rect: rect, targetSize: targetSize, opacity: Float(pose.opacity))
            return
        }
        // Mỗi bản đục sao cho chồng đủ ``focusTaps`` + 1 bản thì đạt độ đục của dáng.
        let taps = Self.focusTaps + 1
        let each = 1 - pow(1 - min(0.999, pose.opacity), 1 / Double(taps))
        pipelines.drawQuad(
            encoder, texture: texture, uv: uv, rect: rect, targetSize: targetSize, opacity: Float(each))
        for tap in 0..<Self.focusTaps {
            let angle = Double(tap) / Double(Self.focusTaps) * 2 * Double.pi
            let moved = rect.offsetBy(dx: cos(angle) * blurRadius, dy: sin(angle) * blurRadius)
            pipelines.drawQuad(
                encoder, texture: texture, uv: uv, rect: moved, targetSize: targetSize, opacity: Float(each))
        }
    }

    /// Quét sáng lượt ra: phần bên trái `edge` đã mất, mép mềm chia lát, phần bên phải còn đủ vẽ một lượt.
    private func drawWipe(
        _ texture: any MTLTexture, uv: CGRect, rect: CGRect, edge: Double, opacity: Double,
        encoder: any MTLRenderCommandEncoder, targetSize: CGSize
    ) {
        let soft = TextLinePose.sweepSoftness
        func part(from: Double, to: Double, alpha: Double) {
            guard to > from, alpha > 0.001 else { return }
            pipelines.drawQuad(
                encoder, texture: texture,
                uv: CGRect(x: uv.minX + uv.width * from, y: uv.minY, width: uv.width * (to - from), height: uv.height),
                rect: CGRect(
                    x: rect.minX + rect.width * from, y: rect.minY, width: rect.width * (to - from),
                    height: rect.height),
                targetSize: targetSize, opacity: Float(alpha * opacity))
        }
        let solid = min(1, max(0, edge + soft))
        let count = Self.sweepSlices
        for slice in 0..<count {
            let start = Double(slice) / Double(count)
            guard start < solid else { break }
            let end = min(Double(slice + 1) / Double(count), solid)
            part(from: start, to: end, alpha: min(1, max(0, ((start + end) / 2 - edge) / soft)))
        }
        part(from: solid, to: 1, alpha: 1)
    }

    /// Vùng của lớp theo điểm ảnh của drawable; lớp không có vùng thì như không cắt.
    static func layerRect(_ effects: LayerEffects, scale: CGFloat, origin: CGPoint) -> CGRect {
        guard let clip = effects.clip else {
            return CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6)
        }
        return scaled(clip, scale).offsetBy(dx: origin.x, dy: origin.y)
    }

    /// Vẽ bóng đổ (nếu có) dưới lớp, trả mặt nạ bo góc cho nội dung của lớp.
    private func drawUnderlay(
        _ effects: LayerEffects, scale: CGFloat, encoder: any MTLRenderCommandEncoder, origin: CGPoint,
        targetSize: CGSize
    ) -> MaskParams {
        let rect = Self.layerRect(effects, scale: scale, origin: origin)
        let radius = effects.cornerRadius * Double(scale)
        let opacity = min(max(effects.opacity, 0), 1)
        if let shadow = effects.shadow, effects.clip != nil {
            let softness = max(1, shadow.radius * Double(scale))
            let shape = rect.offsetBy(dx: 0, dy: shadow.offset * Double(scale))
            let alpha = Float(min(max(shadow.opacity, 0), 1) * opacity)
            pipelines.drawShape(
                encoder,
                shape: ShapeParams(
                    rect: Self.vector(shape), color: SIMD4(0, 0, 0, alpha), radius: Float(radius), stroke: 0,
                    softness: Float(softness)),
                bounds: shape.insetBy(dx: -softness - 1, dy: -softness - 1),
                targetSize: targetSize)
        }
        return MaskParams(rect: rect, radius: radius, opacity: opacity, adjust: Self.adjust(effects.colorAdjust))
    }

    /// Chỉnh màu cho shader, kẹp trong khoảng của ``LookFilters``; số không hữu hạn thì về mặc định.
    static func adjust(_ color: ColorAdjust?) -> SIMD3<Float>? {
        guard let color else { return nil }
        func clamp(_ value: Double, _ fallback: Double, _ range: ClosedRange<Double>) -> Float {
            Float(value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback)
        }
        return SIMD3(
            clamp(color.brightness, 0, LookFilters.brightnessRange),
            clamp(color.contrast, 1, LookFilters.contrastRange),
            clamp(color.saturation, 1, LookFilters.saturationRange)
        )
    }

    /// Vẽ viền (nếu có) trên lớp, nằm trong mép vùng.
    private func drawBorder(
        _ effects: LayerEffects, scale: CGFloat, encoder: any MTLRenderCommandEncoder, origin: CGPoint,
        targetSize: CGSize
    ) {
        guard let border = effects.border, effects.clip != nil else { return }
        let rect = Self.layerRect(effects, scale: scale, origin: origin)
        let alpha = Float(border.color.alpha) / 255 * Float(min(max(effects.opacity, 0), 1))
        let color = SIMD4<Float>(
            Float(border.color.red) / 255 * alpha, Float(border.color.green) / 255 * alpha,
            Float(border.color.blue) / 255 * alpha, alpha)
        pipelines.drawShape(
            encoder,
            shape: ShapeParams(
                rect: Self.vector(rect), color: color, radius: Float(effects.cornerRadius * Double(scale)),
                stroke: Float(max(1, border.width * Double(scale))), softness: 0),
            bounds: rect.insetBy(dx: -1, dy: -1),
            targetSize: targetSize)
    }

    static func vector(_ rect: CGRect) -> SIMD4<Float> {
        SIMD4(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
    }

    /// Vẽ khung nguồn vào có vùng cắt: kéo giãn cả texture rồi giới hạn vùng vẽ bằng scissor đúng phần cắt.
    private func drawInput(
        _ ref: InputRef, fit: ContentFit, rect: CGRect, encoder: any MTLRenderCommandEncoder, origin: CGPoint,
        targetSize: CGSize, mask: MaskParams?
    ) {
        let backdrop = ref.effectiveBackdropBlur == nil ? nil : backdrops[ref.id]
        guard let frame = backdrop?.frame ?? inputs.latestTexture(for: ref.id, consumer: consumer.role) else { return }
        if backdrop == nil, let retain = frame.retain { retainedFrames.append(retain) }
        let size = CGSize(width: frame.texture.width, height: frame.texture.height)
        guard
            let placement = CroppedPlacement.make(
                textureSize: size, crop: ref.crop, rect: rect.offsetBy(dx: origin.x, dy: origin.y), fit: fit)
        else { return }
        let bounds = CGRect(origin: .zero, size: targetSize)
        var clip = placement.visibleRect.intersection(bounds).integral.intersection(bounds)
        if let active = activeScissor {
            clip = clip.intersection(
                CGRect(x: active.x, y: active.y, width: active.width, height: active.height))
        }
        guard !clip.isNull, clip.width >= 1, clip.height >= 1 else { return }
        encoder.setScissorRect(
            MTLScissorRect(x: Int(clip.minX), y: Int(clip.minY), width: Int(clip.width), height: Int(clip.height)))
        // Tách nền (TV.5): có mặt nạ và đang trộn thì nhân mặt nạ; không thì nguyên khung. Không bao giờ chờ mặt nạ.
        // Mờ phông (TV.6): vẽ phông đã mờ (tối đi một chút) phủ cả khung, rồi người nét nhân mặt nạ đè lên; mặt nạ
        // đang mờ dần (mới bật, máy bận) thì người nét trộn dần với phông mờ, không lộ nền đen.
        let matte: InputMatte?
        if ref.cutout == .person || backdrop != nil {
            matte = inputs.latestMatte(for: ref.id, at: CACurrentMediaTime())
        } else {
            matte = nil
        }
        if let backdrop {
            let adjust = frame.adjust ?? SourceAdjust()
            let darken = BackdropBlur.darken
            let matrix = ColorMatrix3x4(values: adjust.colorMatrix.values.map { $0 * darken })
            pipelines.drawSource(
                encoder, texture: backdrop.blurred, matrix: matrix, rotate180: adjust.rotate180, matte: nil,
                rect: placement.textureRect, targetSize: targetSize, mask: mask)
        }
        if let chroma = frame.chroma, backdrop == nil {
            // Khoá màu (TV.7): một lượt vẽ, khoá rồi chỉnh hình. Khoá màu thắng tách người (lõi đã tắt tách người).
            let adjust = frame.adjust ?? SourceAdjust()
            if !pipelines.drawChroma(
                encoder, texture: frame.texture, matrix: adjust.colorMatrix, rotate180: adjust.rotate180,
                chroma: chroma, rect: placement.textureRect, targetSize: targetSize, mask: mask)
            {
                pipelines.drawSource(
                    encoder, texture: frame.texture, adjust: adjust, matte: nil, rect: placement.textureRect,
                    targetSize: targetSize, mask: mask)
            }
        } else if let adjust = frame.adjust, !adjust.isNone {
            // Chỉnh hình nguồn (N3a.2): cùng một lượt vẽ, thêm ma trận màu và xoay.
            pipelines.drawSource(
                encoder, texture: frame.texture, adjust: adjust, matte: matte.flatMap { $0.strength > 0 ? $0 : nil },
                rect: placement.textureRect, targetSize: targetSize, mask: mask)
        } else if let matte, matte.strength > 0 {
            pipelines.drawMatted(
                encoder, texture: frame.texture, matte: matte, rect: placement.textureRect, targetSize: targetSize,
                mask: mask)
        } else {
            pipelines.drawQuad(
                encoder, texture: frame.texture, rect: placement.textureRect, targetSize: targetSize, fit: .stretch,
                mask: mask)
        }
        encoder.setScissorRect(
            activeScissor
                ?? MTLScissorRect(x: 0, y: 0, width: Int(targetSize.width), height: Int(targetSize.height)))
    }

    private func drawLayerOffscreen(
        _ commandBuffer: any MTLCommandBuffer,
        layer: ResolvedLayer?,
        into texture: any MTLTexture,
        time: Double
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let size = CGSize(width: texture.width, height: texture.height)
        let blurred = layer.flatMap {
            prepareBlur(
                $0, commandBuffer: commandBuffer, origin: .zero, bounds: CGRect(origin: .zero, size: size), time: time)
        }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "Layer"
        // Bộ mã hoá mới chưa có vùng cắt nào: vẽ nguồn vào không cắt theo vùng của lượt vẽ khác.
        let savedScissor = activeScissor
        activeScissor = nil
        defer { activeScissor = savedScissor }
        if let layer {
            draw(layer, encoder: encoder, origin: .zero, targetSize: size, time: time, blurred: blurred)
        }
        encoder.endEncoding()
    }

    /// Lớp có làm mờ: dựng nội dung (không hiệu ứng) trong vùng của lớp ở cỡ thật, rồi thu nhỏ và làm mờ
    /// (``LayerBlurrer``). Phải gọi trước khi mở bộ mã hoá vẽ của đích. `nil`: vẽ lớp như thường (không mờ, không có
    /// gì để vẽ, máy không hỗ trợ MPS, hết ô).
    /// Mờ phông camera (TV.6): mỗi camera xin mờ phông **và** đang có mặt nạ được làm mờ một lần mỗi khung, trước
    /// lượt vẽ chính (MPS không ghi được giữa một lượt vẽ). Chưa có mặt nạ (máy bận, bộ tách đang nhường) thì không làm
    /// mờ: camera vẽ nguyên khung, không tốn thêm GPU. Lỗi cấp texture cũng chỉ lùi về nguyên khung.
    private func prepareBackdrops(_ scene: RenderScene, commandBuffer: any MTLCommandBuffer) {
        backdrops.removeAll(keepingCapacity: true)
        var slot = 0
        let now = CACurrentMediaTime()
        for layer in scene.layers {
            for case .input(let ref, _, _) in layer.items {
                guard let level = ref.effectiveBackdropBlur, backdrops[ref.id] == nil,
                    slot < LayerBlurrer.maximumBackdrops,
                    let matte = inputs.latestMatte(for: ref.id, at: now), matte.strength > 0,
                    let frame = inputs.latestTexture(for: ref.id, consumer: consumer.role)
                else { continue }
                let blurrer = self.blurrer ?? LayerBlurrer(device: gpu.device)
                self.blurrer = blurrer
                let radius = level.radius(forHeight: Double(frame.texture.height))
                guard
                    let blurred = blurrer.blurBackdrop(
                        commandBuffer, texture: frame.texture, slot: slot, radius: radius)
                else { continue }
                slot += 1
                if let retain = frame.retain { retainedFrames.append(retain) }
                backdrops[ref.id] = Backdrop(frame: frame, blurred: blurred)
            }
        }
    }

    private func prepareBlur(
        _ layer: ResolvedLayer, commandBuffer: any MTLCommandBuffer, origin: CGPoint, bounds: CGRect, time: Double
    ) -> BlurredContent? {
        guard let effects = layer.effects, effects.blurRadius > 0, effects.blurRadius.isFinite,
            !layer.commands.isEmpty
        else { return nil }
        let region = Self.layerRect(effects, scale: layer.scale, origin: origin).intersection(bounds).integral
        guard !region.isNull, region.width >= 4, region.height >= 4 else { return nil }
        let blurrer = self.blurrer ?? LayerBlurrer(device: gpu.device)
        self.blurrer = blurrer
        let index = blurIndex
        guard let source = blurrer.source(index: index, width: Int(region.width), height: Int(region.height)) else {
            return nil
        }
        blurIndex += 1
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = source
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.label = "BlurSource"
        let savedScissor = activeScissor
        activeScissor = nil
        defer { activeScissor = savedScissor }
        var plain = layer
        plain.effects = nil
        draw(
            plain, encoder: encoder, origin: CGPoint(x: origin.x - region.minX, y: origin.y - region.minY),
            targetSize: region.size, time: time)
        encoder.endEncoding()
        guard
            let texture = blurrer.blur(
                commandBuffer, index: index, radius: effects.blurRadius * Double(layer.scale))
        else { return nil }
        return BlurredContent(texture: texture, rect: region)
    }

    private func clear(_ commandBuffer: any MTLCommandBuffer, target: any MTLTexture, color: RGBA) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = color.clearColor
        commandBuffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
    }

    /// Texture trung gian cỡ khung vẽ để hoà tan; dùng lại giữa các khung.
    private func intermediate(index: Int, size: CGSize) -> (any MTLTexture)? {
        let width = Int(size.width)
        let height = Int(size.height)
        if index < intermediates.count {
            let existing = intermediates[index]
            if existing.width == width, existing.height == height { return existing }
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let texture = gpu.device.makeTexture(descriptor: descriptor) else {
            logger.error("Không tạo được texture trung gian \(width)x\(height)")
            return nil
        }
        texture.label = "Dissolve.\(index)"
        if index < intermediates.count {
            intermediates[index] = texture
        } else {
            intermediates.append(texture)
        }
        return texture
    }

    /// Tầng của từng loại lớp, dựng một lần (trước đây dựng lại mỗi khung, dò lỗi 25/12, M27).
    private static let layerRank: [LayerKind: Int] = Dictionary(
        LayerKind.allCases.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })

    /// Thứ tự vẽ: theo thứ tự lớp trong cảnh; lớp đang biến mất chen vào theo thứ tự của `LayerKind`.
    private func drawOrder(_ scene: RenderScene) -> [SlotKey] {
        var order = scene.layers.map(SlotKey.init)
        let rank = Self.layerRank
        func level(_ key: SlotKey) -> Int {
            slotKinds[key].flatMap { rank[$0] } ?? 0
        }
        // Khe đang biến mất (không còn trong cảnh): chen vào theo tầng của loại lớp, thứ tự ổn định.
        let leaving = slots.keys.filter { !order.contains($0) }.sorted { level($0) < level($1) }
        for key in leaving {
            let position = order.firstIndex { level($0) > level(key) } ?? order.count
            order.insert(key, at: position)
        }
        var seen: Set<SlotKey> = []
        return order.filter { seen.insert($0).inserted }
    }

    /// Màu phần thừa khi tỉ lệ khung vẽ khác tỉ lệ màn: màu nền của lớp `background` đang hiện nếu là màu
    /// phủ kín, không thì đen. Lớp nền đang hoà tan thì phần thừa cũng chuyển màu theo cùng nhịp.
    func letterboxColor(at time: Double) -> RGBA {
        if transparentClear { return Self.transparent }
        let background = scene.flatMap { $0.layers.first { $0.kind == .background } }
        let key = background.map(SlotKey.init) ?? .kind(.background)
        guard let slot = slots[key] else { return .black }
        switch slot.plan(at: time) {
        case .nothing:
            return .black
        case .steady(let layer), .morph(let layer, _):
            return layer.letterbox ?? .black
        case .dissolve(let from, let to, let t):
            return (from?.letterbox ?? .black).mixed(with: to?.letterbox ?? .black, t: t)
        case .motion(_, _, let to, _), .text(_, _, let to, _):
            return to?.letterbox ?? .black
        }
    }

    /// Màu xoá của chế độ ``transparentClear``.
    static let transparent = RGBA(red: 0, green: 0, blue: 0, alpha: 0)

    /// Màu của phần tử đầu tiên nếu là màu phủ kín khung vẽ (luôn đục).
    static func coveringColor(_ layer: RenderLayer, canvas: PixelSize) -> RGBA? {
        guard layer.kind == .background,
            case .color(let color, let frame)? = layer.items.first,
            frame.x <= 0, frame.y <= 0,
            frame.x + frame.width >= canvas.width,
            frame.y + frame.height >= canvas.height
        else { return nil }
        var opaque = color
        opaque.alpha = 255
        return opaque
    }

    static func scissor(_ rect: CGRect, targetSize: CGSize) -> MTLScissorRect? {
        let bounds = CGRect(origin: .zero, size: targetSize)
        let clipped = rect.integral.intersection(bounds)
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else {
            return nil
        }
        return MTLScissorRect(
            x: Int(clipped.minX),
            y: Int(clipped.minY),
            width: Int(clipped.width),
            height: Int(clipped.height)
        )
    }
}

/// Hộp chờ tài nguyên khung đã dựng xong (lần văng 24/12): hàng đợi hoàn tất của Metal chỉ thêm vào, luồng vẽ lấy ra và
/// nhả ngoài khoá. Quá ``limit`` danh sách (luồng vẽ ngừng gọi `encode`) thì bỏ danh sách cũ nhất ngay trong lúc thêm,
/// để không giữ khung video, IOSurface lâu.
///
/// Là `struct` bọc khoá: trình xử lý hoàn tất nhận bản sao chụp trên luồng vẽ, không đọc trường của một đối tượng tạo ở
/// luồng khác (TSan không thấy thứ tự qua hàng đợi của Metal và báo tranh luồng nhầm, CI macOS 24/12).
///
/// Dò lỗi 25/12, P24: hộp chuyển tay là lớp, luồng vẽ lấy hẳn danh sách ra khỏi hộp. Trước đây trình xử lý hoàn tất giữ
/// một bản sao danh sách tới lúc chính nó bị huỷ trên hàng đợi của Metal, nên lần nhả cuối của khung vẫn có thể rơi vào
/// đó; danh sách cũ bị bỏ khi quá ``limit`` cũng nhả ngay trên hàng đợi đó.
struct FinishedFrames: Sendable {
    /// Danh sách tài nguyên của một khung, lấy ra được đúng một lần.
    final class Frames: @unchecked Sendable {
        private let lock = NSLock()
        private var frames: [AnyObject]?

        init(_ frames: [AnyObject]) {
            self.frames = frames
        }

        /// Lấy danh sách ra (lần sau trả `nil`); bên gọi nhả trên luồng của mình.
        func take() -> [AnyObject]? {
            lock.lock()
            defer { lock.unlock() }
            let taken = frames
            frames = nil
            return taken
        }
    }

    static let limit = 16
    private let state = OSAllocatedUnfairLock<[Frames]>(initialState: [])
    /// Nơi nhả danh sách cũ khi luồng vẽ ngừng gọi `encode`: không bao giờ nhả trên hàng đợi hoàn tất của Metal.
    private static let overflowQueue = DispatchQueue(label: "TrinhChieu.FinishedFrames.overflow", qos: .utility)

    func add(_ frames: Frames) {
        let dropped: Frames? = state.withLock { pending in
            pending.append(frames)
            return pending.count > Self.limit ? pending.removeFirst() : nil
        }
        if let dropped {
            Self.overflowQueue.async { withExtendedLifetime(dropped.take()) {} }
        }
    }

    /// Nhả mọi danh sách đang chờ trên luồng gọi, ngoài khoá.
    func release() {
        let taken: [Frames] = state.withLock { pending in
            let taken = pending
            pending = []
            return taken
        }
        let frames = taken.map { $0.take() }
        withExtendedLifetime(frames) {}
    }

    var count: Int { state.withLock { $0.count } }
}
