import CoreModel
import Foundation
import IOSurface
import Metal
import QuartzCore
import RenderEngine
import os

/// Nguồn vào `zoom-stage` (TZ.8 + TZ.12 đợt 1b): Sân khấu Zoom dựng sẵn thành một khung 1920 × 1080. Chỗ xếp người
/// theo dáng khối Zoom trên LED (``ZoomStageCanvas``, ``setArea(_:)``); mặc định 900 điểm ảnh phía trên như trước.
///
/// ``ZoomMeetingController`` (luồng chính) giữ ``StageDirector`` và gửi lần chuyển mới cùng tên người dự qua
/// ``publish(_:names:)``. Bộ dựng chạy trên hàng đợi riêng ~30 lần mỗi giây, lấy mẫu chuyển động theo cùng đồng hồ
/// ``now()``, vẽ vào bể 3 IOSurface rồi trả khung xong gần nhất. Không ai hỏi khung quá ``idleAfter`` thì dừng hẳn
/// (không dựng khi không dùng). GPU hỏng hay chưa có phòng thì trả `nil`: lớp dưới lộ ra, Hệ thống không bị kéo theo;
/// một khung dựng lỗi thì giữ khung cuối.
final class ZoomStageSource: InputFrameSource, @unchecked Sendable {
    static let width = 1920
    static let height = 1080
    /// Chỗ xếp người mặc định trên mặt dựng (5/6 phía trên), trước khi biết dáng khối Zoom trên LED.
    static let area = ZoomStageCanvas.standard.area
    static let frameInterval: Double = 1.0 / 30
    /// Không ai hỏi khung chừng này giây thì dừng dựng.
    static let idleAfter: CFTimeInterval = 2
    static let ringSize = 3

    let id: InputSourceID = ZoomFeed.stage.inputID ?? InputSourceID("zoom-stage")

    /// Bề mặt dựng; IOSurface và texture Metal không khai Sendable, chỉ đọc ghi dưới khoá.
    private struct Slot: @unchecked Sendable {
        let surface: IOSurface
        let texture: any MTLTexture
    }

    private struct State: @unchecked Sendable {
        var transition: StageTransition?
        var names: [StageTileID: String] = [:]
        /// Người dự đã tắt camera: vẽ thẻ tên dù Cầu nối còn giữ khung cuối (``StageVideoLevels``).
        var cameraOff: Set<StageTileID> = []
        /// Bo góc ô (Bảng Sân khấu › Chuyển động).
        var cornerFraction = StageRenderer.Style.standard.cornerFraction
        /// Chỗ xếp người (``setArea(_:)``): ngoài vùng này không vẽ.
        var area = ZoomStageSource.area
        var lastDemand: CFTimeInterval = 0
        var running = false
        var slots: [Slot] = []
        var inFlight: Set<Int> = []
        var latest: Int?
        var latestTime: CFTimeInterval = 0
        /// Bề mặt vừa bắt đầu vẽ: lần sau vẽ vào bề mặt kế tiếp, xoay đủ cả vòng.
        var lastStarted: Int?
        /// Không dựng được (không có GPU, thiếu shader): thôi thử.
        var unavailable = false
        /// Giữ khung khi Cầu nối đổi phòng (``ZoomSwitchHold``, đề xuất A 2/1/2027).
        var hold = ZoomSwitchHold()
        /// Cầu nối đang ở phòng phụ hay đang nối lại sau khi đổi phòng (``setSwitching(_:)``).
        var switching = false
        /// Lúc hết đổi phòng: chỉ khung mới hơn mốc này mới là hình thật của phòng chính (Hub còn giữ khung cũ 5 giây).
        var switchEndedAt: CFTimeInterval = 0
        /// Bề mặt giữ khung đóng băng: không vẽ đè trong lúc giữ và chuyển mờ.
        var pinned: Int?
        /// Pha giữ khung ghi nhật ký lần cuối (kiểm quãng đổi phòng bằng nhật ký, 2/1/2027).
        var loggedPhase = "live"
    }

    private let feeds: ZoomFeedHub
    private let origin = ContinuousClock.now
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let queue = DispatchQueue(label: "TrinhChieu.ZoomStage", qos: .userInteractive)
    private let logger = Logger(.zoom, "ZoomStage")
    // Chỉ dùng trên `queue`.
    private var gpu: GPUContext?
    private var renderer: StageRenderer?
    private var timer: (any DispatchSourceTimer)?
    private var videoLevels = StageVideoLevels()

    init(feeds: ZoomFeedHub) {
        self.feeds = feeds
    }

    /// Đồng hồ chung của người điều Sân khấu và bộ dựng.
    func now() -> Duration {
        ContinuousClock.now - origin
    }

    /// Lần chuyển mới, tên hiện và người đã tắt camera (luồng chính gọi). `nil`: rời phòng, thôi dựng, bỏ khung cuối.
    func publish(
        _ transition: StageTransition?, names: [StageTileID: String], cameraOff: Set<StageTileID> = []
    ) {
        state.withLock { state in
            state.transition = transition
            state.names = names
            state.cameraOff = cameraOff
            if transition == nil {
                state.latest = nil
            }
        }
    }

    /// Cầu nối bắt đầu hay hết đổi phòng (``ZoomBreakoutPresence`` khác `.none`, hay đang nối lại sau khi đổi phòng).
    func setSwitching(_ on: Bool) {
        state.withLock { state in
            if state.switching, !on { state.switchEndedAt = CACurrentMediaTime() }
            state.switching = on
        }
    }

    /// Bo góc ô theo cạnh ngắn (Bảng Sân khấu › Chuyển động); áp từ khung dựng sau.
    func setCornerFraction(_ fraction: Double) {
        state.withLock { $0.cornerFraction = fraction }
    }

    /// Chỗ xếp người theo dáng khối Zoom trên LED (``ZoomStageCanvas/area``); áp từ khung dựng sau.
    func setArea(_ area: PixelRect) {
        state.withLock { $0.area = area }
    }

    /// Dựng được không (GPU, shader). `false` thì nút Lên LED dùng `zoom-speaker`.
    var isAvailable: Bool {
        state.withLock { !$0.unavailable }
    }

    func latestFrame() -> InputFrame? {
        let time = CACurrentMediaTime()
        let (frame, shouldStart) = state.withLock { state -> (InputFrame?, Bool) in
            state.lastDemand = time
            let start = !state.running && !state.unavailable && state.transition != nil
            if start {
                state.running = true
            }
            guard let index = state.latest, state.slots.indices.contains(index) else { return (nil, start) }
            let slot = state.slots[index]
            return (InputFrame(texture: slot.texture, timestamp: state.latestTime, retain: slot.surface), start)
        }
        if shouldStart {
            queue.async { [weak self] in self?.startTimer() }
        }
        return frame
    }

    /// Bề mặt khung mới nhất cho ô Zoom thu nhỏ.
    func latestSurface() -> IOSurface? {
        latestFrame()?.retain as? IOSurface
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
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: Self.frameInterval, leeway: .milliseconds(2))
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.resume()
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    /// Tạo GPU, bộ vẽ và bể bề mặt một lần.
    private func prepare() -> Bool {
        if renderer != nil { return true }
        do {
            let gpu = try GPUContext()
            let renderer = try StageRenderer(gpu: gpu)
            var slots: [Slot] = []
            for _ in 0..<Self.ringSize {
                guard let slot = Self.makeSlot(device: gpu.device) else {
                    logger.error("Không tạo được bề mặt dựng Sân khấu Zoom")
                    return false
                }
                slots.append(slot)
            }
            self.gpu = gpu
            self.renderer = renderer
            let ready = slots
            state.withLock { $0.slots = ready }
            return true
        } catch {
            logger.error("Không dựng được Sân khấu Zoom: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    private func tick() {
        let time = CACurrentMediaTime()
        let job = state.withLock {
            state -> (StageTransition, [StageTileID: String], Set<StageTileID>, Int, Double, PixelRect)? in
            guard let transition = state.transition, time - state.lastDemand <= Self.idleAfter else {
                state.running = false
                return nil
            }
            // Xoay vòng cả 3 bề mặt, bắt đầu sau bề mặt vừa vẽ: bề mặt cũ nhất là bề mặt bên đọc (LED, màn điều khiển)
            // ít có khả năng còn đang dùng. Trước đây luôn lấy chỉ số nhỏ nhất còn rảnh nên chỉ xoay 2 trên 3 bề mặt, vẽ
            // đè bề mặt vừa thay khung và có thể xé hình (dò lỗi 25/12, P36).
            let count = state.slots.count
            let start = state.lastStarted.map { $0 + 1 } ?? 0
            let free = (0..<count).lazy.map { (start + $0) % count }.first {
                !state.inFlight.contains($0) && $0 != state.latest && $0 != state.pinned
            }
            guard let index = free else { return nil }
            state.inFlight.insert(index)
            state.lastStarted = index
            return (transition, state.names, state.cameraOff, index, state.cornerFraction, state.area)
        }
        guard let job else {
            if !state.withLock({ $0.running }) {
                stopTimer()
            }
            return
        }
        let (transition, names, cameraOff, index, corner, area) = job
        guard let gpu, let renderer, let buffer = gpu.commandQueue.makeCommandBuffer() else {
            state.withLock { _ = $0.inFlight.remove(index) }
            return
        }
        var visuals = transition.sample(at: now())
        var frames = visuals.map { feeds.latestFrame(forTarget: $0.id) }
        // Đổi phòng: giữ khung đóng băng, chuyển mờ khi có hình thật lại, quá hạn thì thả cho nền lộ ra.
        // Chỉ đưa mốc giờ (Sendable) vào khoá, không đưa khung (MTLTexture) hay biến `frames`.
        let newest = frames.compactMap { $0?.timestamp }.max() ?? 0
        let (phase, changed) = state.withLock { state -> (ZoomSwitchHold.Phase, Bool) in
            let hasLive = !state.switching && newest > state.switchEndedAt
            let phase = state.hold.update(
                switching: state.switching, hasLive: hasLive, now: .milliseconds(Int64(time * 1000)))
            switch phase {
            case .holding:
                if state.pinned == nil { state.pinned = state.latest }
            case .live:
                state.pinned = nil
            case .released:
                state.pinned = nil
                state.latest = nil
            case .fadingIn, .fadingOut:
                break
            }
            let changed = phase.logName != state.loggedPhase
            state.loggedPhase = phase.logName
            return (phase, changed)
        }
        if changed {
            // giữ tiếng Việt: nhật ký
            logger.info("Sân khấu Zoom giữ khung khi đổi phòng: \(phase.logName, privacy: .public)")
        }
        var snapshot: (any MTLTexture)?
        var snapshotOpacity: Float = 0
        switch phase {
        case .holding, .released:
            state.withLock { _ = $0.inFlight.remove(index) }
            return
        case .live:
            break
        case .fadingIn(let opacity), .fadingOut(let opacity):
            if let pinned = state.withLock({ $0.pinned }) {
                snapshot = state.withLock { $0.slots[pinned] }.texture
            }
            snapshotOpacity = Float(opacity)
            if case .fadingOut = phase {
                visuals = []
                frames = []
            }
        }
        // Một khung có thể có hai đường (mờ chéo): độ rõ tính theo người, không theo đường.
        var seen = Set<StageTileID>()
        let entries = zip(visuals, frames).compactMap { visual, frame in
            seen.insert(visual.id).inserted
                ? (id: visual.id, wantsVideo: !cameraOff.contains(visual.id), hasFrame: frame != nil) : nil
        }
        let levels = videoLevels.advance(entries, now: time)
        let tiles = zip(visuals, frames).map { visual, frame in
            StageRenderer.Tile(
                visual: visual, frame: frame, name: names[visual.id] ?? "", videoLevel: levels[visual.id] ?? 1)
        }
        let slot = state.withLock { $0.slots[index] }
        if renderer.style.cornerFraction != corner {
            renderer.style.cornerFraction = corner
        }
        renderer.encode(
            tiles, into: slot.texture, clip: area, commandBuffer: buffer, snapshot: snapshot,
            snapshotOpacity: snapshotOpacity)
        // Giữ các khung nguồn tới khi GPU đọc xong.
        let retained = UncheckedBox(tiles.compactMap(\.frame))
        buffer.addCompletedHandler { [weak self] finished in
            _ = retained
            let ok = finished.status == .completed
            self?.state.withLock { state in
                state.inFlight.remove(index)
                if ok, state.transition != nil {
                    state.latest = index
                    state.latestTime = CACurrentMediaTime()
                }
            }
        }
        buffer.commit()
    }

    private static func makeSlot(device: any MTLDevice) -> Slot? {
        let properties: [IOSurfacePropertyKey: Any] = [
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
        texture.label = String(localized: "Sân khấu Zoom")
        return Slot(surface: surface, texture: texture)
    }
}

/// Giữ giá trị không Sendable qua trình xử lý hoàn tất của command buffer.
private struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}
