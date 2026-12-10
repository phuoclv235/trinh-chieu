import CoreGraphics
import CoreModel
import Metal
import QuartzCore
import os

/// Cách vẽ khung người của Sân khấu Zoom (TZ.11), theo điểm ảnh của mặt dựng.
public struct StageStyle: Sendable, Hashable {
    /// Bán kính bo góc theo phần cạnh ngắn của khung (khung nhỏ bo ít, khung lớn bo nhiều hơn nhưng có trần).
    public var cornerFraction: Double = 0.04
    public var maxCorner: Double = 18
    /// Viền người nói: dày, màu (đã nhân alpha theo độ nhấn lúc vẽ).
    public var emphasisStroke: Double = 4
    public var emphasisColor = SIMD3<Float>(0.98, 0.82, 0.35)
    /// Ô chưa có hình (người tắt camera, đang chờ luồng).
    public var placeholderColor = SIMD3<Float>(0.16, 0.17, 0.2)

    public init() {}

    public static let standard = StageStyle()
}

/// Một khung người đã có hình để vẽ (tách khỏi Metal để test được bố cục vẽ trên Linux, không cần GPU).
struct StageDrawItem: Equatable {
    var id: StageTileID
    var rect: CGRect
    var radius: Double
    var opacity: Double
    var brightness: Double
    var emphasis: Double
    var hasImage: Bool
}

enum StageDrawPlan {
    /// Đổi khung của ``StageTransition/sample(at:)`` thành lệnh vẽ, theo đúng thứ tự vẽ. Khung lỗi số (NaN, vô cực,
    /// cỡ không dương) bỏ qua, không bao giờ làm hỏng cả mặt dựng.
    static func items(
        _ visuals: [StageVisual], style: StageStyle, hasImage: (StageTileID) -> Bool
    ) -> [StageDrawItem] {
        visuals.compactMap { visual in
            let rect = visual.rect
            guard rect.x.isFinite, rect.y.isFinite, rect.width.isFinite, rect.height.isFinite, rect.width > 0.5,
                rect.height > 0.5, visual.opacity.isFinite, visual.opacity > 0
            else { return nil }
            let radius = min(style.maxCorner, min(rect.width, rect.height) * style.cornerFraction)
            return StageDrawItem(
                id: visual.id, rect: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height),
                radius: radius,
                opacity: min(1, visual.opacity), brightness: visual.brightness.isFinite ? visual.brightness : 1,
                emphasis: visual.emphasis.isFinite ? min(max(visual.emphasis, 0), 1) : 0,
                hasImage: hasImage(visual.id))
        }
    }
}

/// Nguồn vào `zoom-stage` (TZ.11): dựng Sân khấu Zoom ngoài màn từ chuyển động thuần của lõi (``StageTransition``) và
/// hình từng người (khung mới nhất của Cầu nối), rồi đưa vào lõi dựng hình như mọi Nguồn vào khác.
///
/// Dựng theo nhu cầu: chỉ khi có đầu ra cần nguồn này (lõi gọi ``latestFrame()``), tối đa một lần mỗi
/// ``minimumInterval`` dù nhiều đầu ra cùng hỏi. Trả khung đã dựng **xong** gần nhất và gửi lệnh dựng khung kế cho mốc
/// sắp chiếu, nên luồng dựng hình không bao giờ chờ GPU; trễ một khung, mắt không thấy. Lỗi GPU chỉ làm giữ khung cuối.
public final class StageSource: InputFrameSource, @unchecked Sendable {
    public let id: InputSourceID
    public let size: (width: Int, height: Int)

    private struct State {
        var transition: StageTransition?
        var completed: Int?
        var completedTime: CFTimeInterval = 0
        var inFlight: Set<Int> = []
        var lastSubmit: CFTimeInterval = -.infinity
        var failures = 0
    }

    private let queue: any MTLCommandQueue
    private let compositor: Compositor
    private let textures: [any MTLTexture]
    private let frames: @Sendable (StageTileID) -> InputFrame?
    private let clock: @Sendable () -> CFTimeInterval
    private let style: StageStyle
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "ZoomStage")

    /// Hai lần dựng cách nhau ít nhất chừng này (120 Hz là đủ cho mọi màn).
    static let minimumInterval: CFTimeInterval = 1.0 / 120
    /// Dựng khung cho mốc sắp chiếu: trễ chừng một khung 60 Hz.
    static let lookAhead: CFTimeInterval = 1.0 / 60

    /// - Parameters:
    ///   - frames: khung mới nhất của từng người (`nil`: chưa có hình, vẽ ô chờ). Gọi trên luồng dựng hình: phải nhanh,
    ///     không chặn.
    public init(
        id: InputSourceID = InputSourceID("zoom-stage"), width: Int = 1920, height: Int = 1080,
        style: StageStyle = .standard, frames: @escaping @Sendable (StageTileID) -> InputFrame?,
        clock: @escaping @Sendable () -> CFTimeInterval = CACurrentMediaTime
    ) throws {
        let gpu = try GPUContext()
        guard let queue = gpu.device.makeCommandQueue() else { throw RenderEngineError.commandQueueUnavailable }
        queue.label = "TrinhChieu.ZoomStage"
        self.queue = queue
        compositor = try Compositor(gpu: gpu)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: max(16, width), height: max(16, height), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        textures = try (0..<3).map { index in
            guard let texture = gpu.device.makeTexture(descriptor: descriptor) else {
                throw RenderEngineError.textureUnavailable
            }
            texture.label = "Sân khấu Zoom \(index)"
            return texture
        }
        self.id = id
        size = (max(16, width), max(16, height))
        self.style = style
        self.frames = frames
        self.clock = clock
        // Lõi dựng hình bỏ qua Nguồn vào chưa từng có khung lúc dựng cảnh và không hỏi lại tới lần đổi cảnh sau: dựng
        // ngay một khung trong suốt để Sân khấu luôn có khung, kể cả khi lên màn trước lúc có người dự.
        _ = latestFrame()
    }

    /// Chuyển động mới (lần giải bố cục mới); `nil` là Sân khấu trống (khung trong suốt, lớp dưới lộ ra).
    public func setTransition(_ transition: StageTransition?) {
        state.withLock { $0.transition = transition }
    }

    public var transition: StageTransition? {
        state.withLock { $0.transition }
    }

    /// Đồng hồ của chuyển động: cùng gốc với ``StageTransition`` do bộ điều khiển lập.
    public func now() -> Duration {
        .seconds(clock())
    }

    public func latestFrame() -> InputFrame? {
        let time = clock()
        let plan = state.withLock { state -> (index: Int, transition: StageTransition?)? in
            let transition = state.transition
            guard time - state.lastSubmit >= Self.minimumInterval, state.inFlight.count < 2 else { return nil }
            guard
                let index = (0..<textures.count).first(where: { $0 != state.completed && !state.inFlight.contains($0) })
            else { return nil }
            state.inFlight.insert(index)
            state.lastSubmit = time
            return (index, transition)
        }
        if let plan {
            submit(index: plan.index, transition: plan.transition, at: time + Self.lookAhead)
        }
        return state.withLock { state -> InputFrame? in
            guard let completed = state.completed else { return nil }
            return InputFrame(texture: textures[completed], timestamp: state.completedTime, retain: nil)
        }
    }

    private func submit(index: Int, transition: StageTransition?, at time: CFTimeInterval) {
        let visuals = transition?.sample(at: .seconds(time)) ?? []
        var images: [StageTileID: InputFrame] = [:]
        for visual in visuals where images[visual.id] == nil {
            if let frame = frames(visual.id) { images[visual.id] = frame }
        }
        let items = StageDrawPlan.items(visuals, style: style) { images[$0] != nil }
        let target = textures[index]
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else {
            state.withLock { _ = $0.inFlight.remove(index) }
            return
        }
        buffer.label = "Sân khấu Zoom"
        let targetSize = CGSize(width: target.width, height: target.height)
        for item in items {
            draw(item, image: images[item.id], encoder: encoder, targetSize: targetSize)
        }
        encoder.endEncoding()
        // Giữ IOSurface của từng người tới khi GPU đọc xong; chỉ giữ cho sống, không đọc hay sửa nên chuyển luồng an toàn.
        nonisolated(unsafe) let retained = images.values.map(\.retain)
        buffer.addCompletedHandler { [weak self] buffer in
            _ = retained
            guard let self else { return }
            let failed = buffer.status != .completed
            let report = self.state.withLock { state -> Bool in
                state.inFlight.remove(index)
                if failed {
                    state.failures += 1
                    return state.failures == 1 || state.failures % 300 == 0
                }
                if time >= state.completedTime {
                    state.completed = index
                    state.completedTime = time
                }
                return false
            }
            if report {
                self.logger.error("Dựng Sân khấu Zoom lỗi GPU: \(String(describing: buffer.error), privacy: .public)")
            }
        }
        buffer.commit()
    }

    private func draw(
        _ item: StageDrawItem, image: InputFrame?, encoder: any MTLRenderCommandEncoder, targetSize: CGSize
    ) {
        if let image {
            let brightness = Float(min(max(item.brightness, 0), 1)) - 1
            let mask = MaskParams(
                rect: item.rect, radius: item.radius, opacity: 1,
                adjust: brightness < -0.001 ? SIMD3(brightness, 1, 1) : nil)
            compositor.drawQuad(
                encoder, texture: image.texture, rect: item.rect, targetSize: targetSize, fit: .fill,
                opacity: Float(item.opacity), mask: mask)
        } else {
            let color = style.placeholderColor
            let shade = Float(min(max(item.brightness, 0), 1) * item.opacity)
            let shape = ShapeParams(
                rect: Self.rect(item.rect),
                color: SIMD4(color * shade, shade),
                radius: Float(item.radius), stroke: 0, softness: 0)
            compositor.drawShape(encoder, shape: shape, bounds: item.rect, targetSize: targetSize)
        }
        if item.emphasis > 0.001 {
            let alpha = Float(item.emphasis * item.opacity)
            let color = style.emphasisColor
            let shape = ShapeParams(
                rect: Self.rect(item.rect),
                color: SIMD4(color * alpha, alpha),
                radius: Float(item.radius), stroke: Float(style.emphasisStroke), softness: 0)
            compositor.drawShape(encoder, shape: shape, bounds: item.rect, targetSize: targetSize)
        }
    }

    private static func rect(_ rect: CGRect) -> SIMD4<Float> {
        SIMD4(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
    }
}
