import CoreModel
import Foundation
import IOSurface
import Metal
import QuartzCore
import RenderEngine
import os

/// Nguồn vào `zoom-ribbon` (TB.6 PR 2, `plans/giai-doan-2/TB.6-dai-zoom-duoi-led.md` mục 4): hàng khung người dự Zoom
/// dưới màn LED, dựng đúng cỡ khung dải trên Màn LED (``ZoomRibbonPlacement/band``) để không co giãn.
///
/// ``ZoomMeetingController`` (luồng chính) đưa danh sách người, người nói và tên qua ``publish(tiles:speaker:names:)``;
/// ``AppEnvironment`` đưa cỡ dải (``setSize(_:)``) và kiểu (``setStyle(_:)``). ``ZoomRibbonReel`` nằm trong khoá, lấy mẫu
/// theo cùng đồng hồ ``now()``. Bộ dựng chạy trên hàng đợi riêng nhịp 60 Hz nhưng chỉ vẽ khi dải đang chuyển động
/// (trôi, đổi trang, người vào ra) hoặc vừa có gì đổi; đứng yên thì vẽ lại 30 lần mỗi giây cho hình người dự chuyển động
/// (Z5). Không ai hỏi khung quá ``idleAfter`` thì dừng hẳn. GPU hỏng thì trả `nil` (lớp dưới lộ ra), một khung lỗi thì giữ khung cuối.
final class ZoomRibbonSource: InputFrameSource, @unchecked Sendable {
    static let frameInterval: Double = 1.0 / 60
    /// Z5 (Phuoc chốt 26/12): dải đứng yên vẫn hiện hình chuyển động của người dự, vẽ lại 30 lần mỗi giây.
    static let stillInterval: CFTimeInterval = 1.0 / 30
    static let idleAfter: CFTimeInterval = 2
    static let ringSize = 3
    /// Cạnh lớn nhất của mặt dựng (giới hạn texture an toàn trên Apple Silicon là 16384).
    static let maxDimension = 8192
    /// Cỡ dải trước khi biết Màn LED: 4K, cỡ khung mặc định.
    static let fallbackSize = PixelSize(width: 3763, height: 292)

    let id: InputSourceID = ZoomFeed.ribbon.inputID ?? InputSourceID("zoom-ribbon")

    private struct Slot: @unchecked Sendable {
        let surface: IOSurface
        let texture: any MTLTexture
    }

    private struct State: @unchecked Sendable {
        var reel = ZoomRibbonReel(size: ZoomRibbonSource.fallbackSize)
        var names: [StageTileID: String] = [:]
        /// Người đã tắt camera: thẻ tên ngay, không vẽ khung cuối Cầu nối còn giữ.
        var cameraOff: Set<StageTileID> = []
        /// Đang trong phòng và có người để hiện.
        var active = false
        /// Có gì đổi từ khung dựng trước (người, tên, kiểu, cỡ).
        var dirty = true
        var cornerFraction = StageRenderer.Style.standard.cornerFraction
        var lastDemand: CFTimeInterval = 0
        var running = false
        /// Bể bề mặt và cỡ của nó; cỡ dải đổi thì dựng bể mới (``generation`` tăng, khung của bể cũ bỏ đi).
        var slots: [Slot] = []
        var slotSize: PixelSize?
        var generation = 0
        var inFlight: Set<Int> = []
        var latest: Int?
        var latestTime: CFTimeInterval = 0
        var unavailable = false
        /// Z5: lần bắt đầu dựng gần nhất (đồng hồ `CACurrentMediaTime`), để dải đứng yên vẫn vẽ lại theo nhịp hình.
        var lastRenderStart: CFTimeInterval = 0
        /// Lúc bấm đưa dải lên (đo trễ tới khung đầu, thử tay PR 700), và đã ghi mốc lớp LED hỏi khung chưa.
        var requestedAt: CFTimeInterval?
        var demandLogged = false
    }

    private let feeds: ZoomFeedHub
    private let origin = ContinuousClock.now
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let queue = DispatchQueue(label: "TrinhChieu.ZoomRibbon", qos: .userInteractive)
    private let logger = Logger(.zoom, "ZoomRibbon")
    // Chỉ dùng trên `queue`.
    private var gpu: GPUContext?
    private var renderer: StageRenderer?
    private var timer: (any DispatchSourceTimer)?

    init(feeds: ZoomFeedHub) {
        self.feeds = feeds
    }

    func now() -> Duration {
        ContinuousClock.now - origin
    }

    /// Người trong dải theo thứ tự hiện, người đang nói và tên (luồng chính gọi). Danh sách rỗng: thôi dựng, bỏ khung
    /// cuối (lớp dưới lộ ra thay vì khung người đã rời).
    func publish(
        tiles: [StageTileID], speaker: StageTileID?, names: [StageTileID: String],
        cameraOff: Set<StageTileID> = []
    ) {
        let time = now()
        state.withLock { state in
            if tiles != state.reel.tiles || speaker != state.reel.speaker {
                state.reel.update(tiles: tiles, speaker: speaker, at: time)
                state.dirty = true
            }
            if names != state.names {
                state.names = names
                state.dirty = true
            }
            if cameraOff != state.cameraOff {
                state.cameraOff = cameraOff
                state.dirty = true
            }
            state.active = !tiles.isEmpty
            if tiles.isEmpty {
                state.latest = nil
            }
        }
    }

    /// Bấm đưa dải lên: nhật ký ghi trễ từ lúc này tới lúc LED hỏi khung đầu và tới khung đầu dựng xong (`ZoomRibbon`).
    func markRequested() {
        state.withLock { state in
            state.requestedAt = CACurrentMediaTime()
            state.demandLogged = false
        }
    }

    /// Kiểu dải (Trôi/Tĩnh, tốc độ, viền người nói…); áp từ khung dựng sau, trôi không giật.
    func setStyle(_ style: ZoomRibbonStyle) {
        let time = now()
        state.withLock { state in
            guard state.reel.style != style else { return }
            state.reel.setStyle(style, at: time)
            state.dirty = true
        }
    }

    /// Cỡ mặt dựng = cỡ khung dải trên Màn LED (điểm ảnh). Cỡ lạ (0, quá lớn) thì kẹp.
    func setSize(_ size: PixelSize) {
        let clamped = Self.clamped(size)
        let time = now()
        state.withLock { state in
            guard state.reel.size != clamped else { return }
            state.reel.resize(to: clamped, at: time)
            state.dirty = true
        }
    }

    /// Bo góc khung, dùng chung với Sân khấu (Bảng Sân khấu › Chuyển động).
    func setCornerFraction(_ fraction: Double) {
        state.withLock { state in
            guard state.cornerFraction != fraction else { return }
            state.cornerFraction = fraction
            state.dirty = true
        }
    }

    /// Cỡ hiện của dải (cho test và bảng chỉnh).
    var size: PixelSize {
        state.withLock { $0.reel.size }
    }

    static func clamped(_ size: PixelSize) -> PixelSize {
        func side(_ value: Double) -> Double {
            guard value.isFinite else { return 2 }
            return min(max(value.rounded(), 2), Double(maxDimension))
        }
        return PixelSize(width: side(size.width), height: side(size.height))
    }

    func latestFrame() -> InputFrame? {
        let time = CACurrentMediaTime()
        let (frame, shouldStart, demandDelay) = state.withLock {
            state -> (InputFrame?, Bool, CFTimeInterval?) in
            state.lastDemand = time
            var demandDelay: CFTimeInterval?
            if let requested = state.requestedAt, !state.demandLogged {
                state.demandLogged = true
                demandDelay = time - requested
            }
            let start = !state.running && !state.unavailable && state.active
            if start {
                state.running = true
            }
            guard state.active, let index = state.latest, state.slots.indices.contains(index) else {
                return (nil, start, demandDelay)
            }
            let slot = state.slots[index]
            return (
                InputFrame(texture: slot.texture, timestamp: state.latestTime, retain: slot.surface), start, demandDelay
            )
        }
        if let demandDelay {
            logger.notice(
                // giữ tiếng Việt: nhật ký
                "Dải Zoom: LED hỏi khung sau \(Int(demandDelay * 1000), privacy: .public) ms từ lúc bấm, bộ vẽ \(shouldStart ? "khởi động" : "đang chạy", privacy: .public)"
            )
        }
        if shouldStart {
            queue.async { [weak self] in self?.startTimer() }
        }
        return frame
    }

    // MARK: Hàng đợi dựng

    private func startTimer() {
        guard timer == nil else { return }
        guard prepare() else {
            state.withLock { state in
                state.unavailable = true
                state.running = false
            }
            return
        }
        state.withLock { $0.dirty = true }
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: Self.frameInterval, leeway: .milliseconds(1))
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.resume()
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private func prepare() -> Bool {
        if renderer != nil { return true }
        do {
            let started = CACurrentMediaTime()
            let gpu = try GPUContext()
            let renderer = try StageRenderer(gpu: gpu)
            self.gpu = gpu
            self.renderer = renderer
            logger.notice("Dải Zoom: dựng bộ vẽ \(Int((CACurrentMediaTime() - started) * 1000), privacy: .public) ms")
            return true
        } catch {
            logger.error("Không dựng được Dải Zoom: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    private struct Job: Sendable {
        let reel: ZoomRibbonReel
        let names: [StageTileID: String]
        let cameraOff: Set<StageTileID>
        let index: Int
        let generation: Int
        let corner: Double
        let slot: Slot
    }

    /// Bể bề mặt khớp cỡ dải; trả `false` khi không tạo được (giữ bể cũ, lần sau thử lại).
    private func ensureSlots(for size: PixelSize) -> Bool {
        let current = state.withLock { $0.slotSize }
        if current == size { return true }
        guard let gpu else { return false }
        var slots: [Slot] = []
        for _ in 0..<Self.ringSize {
            guard let slot = Self.makeSlot(device: gpu.device, size: size) else {
                logger.error("Không tạo được bề mặt Dải Zoom \(Int(size.width))×\(Int(size.height))")
                return false
            }
            slots.append(slot)
        }
        let ready = slots
        state.withLock { state in
            state.slots = ready
            state.slotSize = size
            state.generation += 1
            state.inFlight = []
            state.latest = nil
            state.dirty = true
        }
        return true
    }

    private func tick() {
        let time = CACurrentMediaTime()
        let stamp = now()
        let wanted = state.withLock { state -> PixelSize? in
            guard state.active, time - state.lastDemand <= Self.idleAfter else {
                state.running = false
                return nil
            }
            return state.reel.size
        }
        guard let wanted else {
            stopTimer()
            return
        }
        guard ensureSlots(for: wanted) else { return }
        let job = state.withLock { state -> Job? in
            let videoDue = !state.reel.tiles.isEmpty && time - state.lastRenderStart >= Self.stillInterval
            guard state.dirty || state.reel.isAnimating(at: stamp) || state.latest == nil || videoDue else {
                return nil
            }
            let free = state.slots.indices.first { !state.inFlight.contains($0) && $0 != state.latest }
            guard let index = free else { return nil }
            state.inFlight.insert(index)
            state.dirty = false
            state.lastRenderStart = time
            return Job(
                reel: state.reel, names: state.names, cameraOff: state.cameraOff, index: index,
                generation: state.generation, corner: state.cornerFraction, slot: state.slots[index])
        }
        guard let job else { return }
        render(job, at: stamp)
    }

    private func render(_ job: Job, at stamp: Duration) {
        guard let gpu, let renderer, let buffer = gpu.commandQueue.makeCommandBuffer() else {
            state.withLock { state in
                if state.generation == job.generation { state.inFlight.remove(job.index) }
                state.dirty = true
            }
            return
        }
        let tiles = job.reel.visuals(at: stamp).map { visual in
            StageRenderer.Tile(
                visual: visual,
                frame: job.cameraOff.contains(visual.id) ? nil : feeds.latestFrame(forTarget: visual.id),
                name: job.names[visual.id] ?? "")
        }
        if renderer.style.cornerFraction != job.corner {
            renderer.style.cornerFraction = job.corner
        }
        let size = job.reel.size
        renderer.encode(
            tiles, into: job.slot.texture, clip: PixelRect(x: 0, y: 0, width: size.width, height: size.height),
            commandBuffer: buffer)
        // Giữ khung nguồn và bề mặt tới khi GPU xong.
        let retained = RibbonBox((tiles.compactMap(\.frame), job.slot))
        let index = job.index
        let generation = job.generation
        buffer.addCompletedHandler { [weak self] finished in
            _ = retained
            let ok = finished.status == .completed
            let firstDelay = self?.state.withLock { state -> CFTimeInterval? in
                guard state.generation == generation else { return nil }
                state.inFlight.remove(index)
                if ok, state.active {
                    state.latest = index
                    state.latestTime = CACurrentMediaTime()
                    if let requested = state.requestedAt {
                        state.requestedAt = nil
                        return state.latestTime - requested
                    }
                } else if !ok {
                    state.dirty = true
                }
                return nil
            }
            if let delay = firstDelay ?? nil {
                self?.logger.notice(
                    // giữ tiếng Việt: nhật ký
                    "Dải Zoom: khung đầu dựng xong sau \(Int(delay * 1000), privacy: .public) ms từ lúc bấm")
            }
        }
        buffer.commit()
    }

    private static func makeSlot(device: any MTLDevice, size: PixelSize) -> Slot? {
        let width = Int(size.width)
        let height = Int(size.height)
        guard width > 0, height > 0 else { return nil }
        let properties: [IOSurfacePropertyKey: any Sendable] = [
            .width: width, .height: height, .bytesPerElement: 4, .pixelFormat: OSType(0x4247_5241),  // 'BGRA'
        ]
        guard let surface = IOSurface(properties: properties) else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0) else {
            return nil
        }
        texture.label = String(localized: "Dải Zoom")
        return Slot(surface: surface, texture: texture)
    }
}

/// Giữ giá trị không Sendable qua trình xử lý hoàn tất của command buffer.
private struct RibbonBox<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}
