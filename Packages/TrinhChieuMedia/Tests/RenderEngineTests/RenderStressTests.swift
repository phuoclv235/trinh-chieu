import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import IOSurface
import Metal
import QuartzCore
import Testing

@testable import RenderEngine

/// Bài thử dồn dập cho lần văng 24/12 (0.9.34, `vang-metal-24-12`): app văng trên hàng đợi hoàn tất của Metal khi nhả
/// tài nguyên khung mà `LayerCompositor.encode` giữ cho GPU, lúc đổi Cảnh liên tục và bật tắt nguồn Zoom.
///
/// Dựng lại điều kiện đó không cần Zoom: hai vòng vẽ bề mặt cùng đọc một bộ nguồn vào mà bể IOSurface xoay vòng, tạo
/// lại bể, có lúc trả `nil` trên luồng khác; cảnh đổi mỗi 15 ms giữa các kiểu (nguồn phủ kín, nguồn cắt + chữ, chỉ
/// chữ, vùng có khoá, trống) kèm hoà tan. Chạy thường thì chỉ cần không văng; chạy với
/// `swift test --sanitize=thread` hoặc `--sanitize=address` để bộ dò chỉ ra đúng chỗ tranh luồng hay nhả sai.
/// `TC_STRESS_SECONDS` đổi thời lượng (mặc định 2 giây cho CI).
@Suite("Vẽ dồn dập: đổi cảnh và nguồn vào liên tục", .enabled(if: hasMetal))
struct RenderStressTests {
    private static let seconds: Double = {
        let value = ProcessInfo.processInfo.environment["TC_STRESS_SECONDS"].flatMap(Double.init) ?? 2
        return min(max(value, 0.5), 600)
    }()

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func add() { lock.withLock { value += 1 } }
        var count: Int { lock.withLock { value } }
    }

    @Test("Hai vòng vẽ, nguồn vào xoay bể, cảnh đổi mỗi 15 ms: không văng, vẫn ra khung")
    func churn() async throws {
        let gpu = try GPUContext()
        let pipelines = try Compositor(gpu: gpu)
        let hub = InputFrameHub()
        let stage = RingSource(id: InputSourceID("zoom-stage"), device: gpu.device, width: 640, height: 360)
        let ribbon = RingSource(id: InputSourceID("zoom-ribbon"), device: gpu.device, width: 960, height: 120)
        hub.register(stage)
        hub.register(ribbon)
        let mailbox = SceneMailbox<RenderScene>()
        _ = mailbox.post(Self.look(0))
        let frames = Counter()
        let loops = try ["led", "broadcast"].map { label in
            try SurfaceLoop(
                label: label, role: label == "led" ? .program : .broadcast,
                pixelSize: PixelSize(width: 960, height: 540), frameRate: 60, gpu: gpu, pipelines: pipelines,
                cache: TextureCache(device: gpu.device, mediaLocator: NoMediaLocator()),
                video: StillVideoProvider.empty,
                inputs: hub, mailbox: mailbox, onFrame: { _, _ in frames.add() })
        }
        for loop in loops { loop.setActive(true) }
        stage.start()
        ribbon.start()

        let deadline = Date().addingTimeInterval(Self.seconds)
        var index = 0
        while Date() < deadline {
            index += 1
            _ = mailbox.post(Self.look(index))
            if index % 40 == 0 {
                // Bật tắt nguồn như bấm Sân khấu / Dải Zoom: gỡ rồi đăng ký lại, có lúc thay bể mới.
                hub.remove(ribbon.id)
                ribbon.rebuild()
                hub.register(ribbon)
            }
            try await Task.sleep(for: .milliseconds(15))
        }
        for loop in loops { loop.stop() }
        stage.stop()
        ribbon.stop()
        // Đợi GPU nhả hết tài nguyên khung của lần vẽ cuối (chỗ app văng).
        try await Task.sleep(for: .milliseconds(200))
        #expect(frames.count > 0)
    }

    /// Các kiểu cảnh xoay vòng, như đổi qua lại "Toàn màn", "Zoom & Slide", "Phụ đề trên, chữ dưới".
    private static func look(_ index: Int) -> RenderScene {
        let canvas = SceneKit.canvas
        let full = PixelRect(size: canvas)
        let dissolve = TransitionSpec(kind: .dissolve, duration: 0.3)
        let transition = index % 3 == 0 ? TransitionSpec.cut : dissolve
        let stage = InputRef(id: InputSourceID("zoom-stage"))
        let ribbon = InputRef(id: InputSourceID("zoom-ribbon"))
        let cropped = InputRef(id: InputSourceID("zoom-stage"), crop: UnitRect(x: 0, y: 0, width: 1, height: 0.83))
        let background = SceneKit.background(SceneKit.navy, id: 1)
        let zoomFull = RenderLayer(
            kind: .zoom, contentID: SceneKit.id(10), items: [.input(stage, frame: full, fit: .fill)])
        let zoomHalf = RenderLayer(
            kind: .zoom, contentID: SceneKit.id(11),
            items: [.input(cropped, frame: PixelRect(x: 0, y: 0, width: 960, height: 900), fit: .fit)])
        let ribbonLayer = RenderLayer(
            kind: .overlay, contentID: SceneKit.id(12),
            items: [.input(ribbon, frame: PixelRect(x: 0, y: 900, width: 1920, height: 180), fit: .fill)],
            key: SceneKit.id(500))
        let text = SceneKit.text("Lời bài hát dòng \(index % 7)", id: 100 + index % 5)
        let caption = SceneKit.text(
            "Phụ đề \(index % 11)", frame: PixelRect(x: 120, y: 40, width: 1680, height: 200), id: 200 + index % 3)
        switch index % 6 {
        case 0: return SceneKit.scene([background, zoomFull, ribbonLayer], transition: transition)
        case 1: return SceneKit.scene([background, zoomHalf, text], transition: transition)
        case 2: return SceneKit.scene([background, caption, text], transition: transition)
        case 3: return SceneKit.scene([background, zoomFull, caption, ribbonLayer], transition: transition)
        case 4: return SceneKit.scene([], transition: transition)
        default: return SceneKit.scene([zoomHalf, ribbonLayer, caption], transition: transition)
        }
    }
}

/// Nguồn vào giống Sân khấu / Dải Zoom: bể 3 IOSurface, luồng riêng đổi khung mới nhất mỗi 5 ms, có lúc trả `nil`,
/// tạo lại bể khi `rebuild()` (như đổi cỡ dải).
private final class RingSource: InputFrameSource, @unchecked Sendable {
    let id: InputSourceID
    private let device: any MTLDevice
    private let width: Int
    private let height: Int
    private struct Slot: @unchecked Sendable {
        let surface: IOSurface
        let texture: any MTLTexture
    }
    private struct State: @unchecked Sendable {
        var slots: [Slot] = []
        var latest: Int?
        var running = false
    }
    private let state = NSLock()
    private var current = State()
    private var thread: Thread?

    init(id: InputSourceID, device: any MTLDevice, width: Int, height: Int) {
        self.id = id
        self.device = device
        self.width = width
        self.height = height
        rebuild()
    }

    func rebuild() {
        let slots = (0..<3).compactMap { _ in makeSlot() }
        state.withLock {
            current.slots = slots
            current.latest = nil
        }
    }

    func start() {
        state.withLock { current.running = true }
        let thread = Thread { [self] in
            var step = 0
            while state.withLock({ current.running }) {
                step += 1
                state.withLock {
                    guard !current.slots.isEmpty else { return }
                    current.latest = step % 17 == 0 ? nil : step % current.slots.count
                }
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
        thread.qualityOfService = .userInitiated
        self.thread = thread
        thread.start()
    }

    func stop() {
        state.withLock { current.running = false }
    }

    func latestFrame() -> InputFrame? {
        state.withLock {
            guard let index = current.latest, current.slots.indices.contains(index) else { return nil }
            let slot = current.slots[index]
            return InputFrame(texture: slot.texture, timestamp: CACurrentMediaTime(), retain: slot.surface)
        }
    }

    private func makeSlot() -> Slot? {
        let properties: [IOSurfacePropertyKey: Any] = [
            .width: width, .height: height, .bytesPerElement: 4, .pixelFormat: OSType(0x4247_5241),
        ]
        guard let surface = IOSurface(properties: properties) else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0) else { return nil }
        return Slot(surface: surface, texture: texture)
    }
}

/// Hộp chờ nhả tài nguyên khung (phòng thủ cho lần văng 24/12): đối tượng được huỷ trên luồng gọi `release`, không
/// trên luồng thêm vào (hàng đợi hoàn tất của Metal); quá giới hạn thì bỏ danh sách cũ nhất.
@Suite("Hộp chờ nhả tài nguyên khung")
struct FinishedFramesTests {
    private final class Tracker {
        let onDeinit: () -> Void
        init(_ onDeinit: @escaping () -> Void) { self.onDeinit = onDeinit }
        deinit { onDeinit() }
    }

    @Test("Thêm từ luồng khác: đối tượng chỉ huỷ khi luồng vẽ gọi release")
    func releasesOnCaller() async {
        let box = FinishedFrames()
        let deinitOnMain = NSLock()
        nonisolated(unsafe) var deinitThreads: [Bool] = []
        do {
            let tracker = Tracker { deinitOnMain.withLock { deinitThreads.append(Thread.isMainThread) } }
            let frames = FinishedFrames.Frames([tracker])
            await withCheckedContinuation { continuation in
                DispatchQueue.global().async {
                    box.add(frames)
                    continuation.resume()
                }
            }
        }
        #expect(box.count == 1)
        #expect(deinitOnMain.withLock { deinitThreads.isEmpty })
        await MainActor.run { box.release() }
        #expect(box.count == 0)
        #expect(deinitOnMain.withLock { deinitThreads } == [true])
    }

    @Test("Dò lỗi P24, P32: trình xử lý hoàn tất còn giữ hộp sau khi luồng vẽ nhả thì đối tượng vẫn huỷ trên luồng vẽ")
    func handlerKeepsEmptyBox() async {
        let box = FinishedFrames()
        let lock = NSLock()
        nonisolated(unsafe) var deinitThreads: [Bool] = []
        // Hộp còn sống tới cuối hàm như trình xử lý hoàn tất của Metal bị huỷ muộn trên hàng đợi của nó.
        let frames = FinishedFrames.Frames([Tracker { lock.withLock { deinitThreads.append(Thread.isMainThread) } }])
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                box.add(frames)
                continuation.resume()
            }
        }
        await MainActor.run { box.release() }
        #expect(lock.withLock { deinitThreads } == [true])
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                withExtendedLifetime(frames) {}
                continuation.resume()
            }
        }
        #expect(lock.withLock { deinitThreads } == [true])
    }

    @Test("Quá giới hạn thì bỏ danh sách cũ nhất, không giữ mãi")
    func boundsPending() {
        let box = FinishedFrames()
        for _ in 0..<(FinishedFrames.limit + 5) {
            box.add(FinishedFrames.Frames([NSObject()]))
        }
        #expect(box.count == FinishedFrames.limit)
        box.release()
        #expect(box.count == 0)
    }
}
