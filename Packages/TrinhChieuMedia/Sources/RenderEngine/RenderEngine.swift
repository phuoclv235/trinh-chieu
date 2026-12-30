import AppKit
import CoreGraphics
import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Metal
import QuartzCore
import VideoToolbox

/// Lõi dựng hình: nhận cảnh cho từng vai, vẽ ra các đầu ra trên màn và các bản xem trước.
///
/// Mỗi đầu ra có cửa sổ, vòng vẽ (display link tối đa 60 khung/giây) và command queue riêng; mọi đầu ra
/// dùng chung thiết bị Metal, đệm texture và bể video. Nguồn lỗi không bao giờ hiện lên đầu ra: lớp giữ hình
/// cuối, cảnh báo đi qua `statistics`.
@MainActor
public final class RenderEngine {
    /// Cỡ bản xem trước (điểm ảnh, tỉ lệ 16:9) và tần số cập nhật.
    public static let previewSize = PixelSize(width: 640, height: 360)
    public static let previewFrameRate: Float = 15
    /// Tần số tối đa của đầu ra: 60 khung/giây khớp HDMI tới LED và máy chiếu, nửa tải so với màn 120 Hz (T0.6).
    public static let outputFrameRate: Float = 60

    let gpu: GPUContext
    let pipelines: Compositor
    let cache: TextureCache
    let health: SourceHealth
    let videoPool: VideoPlayerPool
    /// Nguồn vào (cửa sổ chụp, TZ.3).
    let inputs: any InputFrameProvider
    private let mailboxes: [OutputRole: SceneMailbox<RenderScene>]
    /// Hộp thư riêng của bản xem trước: khi tập dượt, xem trước đổi còn đầu ra chính giữ nguyên (T1.8).
    private let previewMailboxes: [OutputRole: SceneMailbox<RenderScene>]

    private struct DisplayOutput {
        let window: any OutputSurface
        let loop: RenderLoop
        /// Màn chứa đầu ra; `nil` với cửa sổ phát (không gỡ khi rút màn).
        let screenNumber: UInt32?
        let role: OutputRole
        /// Lớp chứa lớp phủ Core Animation, biến đổi theo kéo góc của màn (G1); `nil` với cửa sổ phát.
        let overlay: WarpedOverlayHost?
    }

    /// Tần số của cửa sổ phát: phần mềm họp gửi tối đa 30 khung/giây.
    public static let broadcastFrameRate: Float = 30

    private var displays: [OutputID: DisplayOutput] = [:]
    /// Bộ nhận khung của Màn chắn theo đầu ra (TR.3); giữ qua các lần gắn lại (đổi độ phân giải, rút cắm màn).
    private var frameTaps: [OutputID: any OutputFrameTap] = [:]
    /// Kéo góc theo đầu ra màn hình (N8.2), giữ qua các lần gắn lại.
    private var warps: [OutputID: OutputWarp] = [:]
    /// Ảnh thử theo vai (N6 PR 2): khi có thì đầu ra và ô xem trước của vai đó vẽ ảnh thử thay cảnh thường.
    private var testPatterns: [OutputRole: TestPatternRequest] = [:]
    /// Cảnh thường gửi gần nhất theo vai, để tắt ảnh thử là giao lại ngay (cắt, không hoà tan).
    private var lastScenes: [OutputRole: RenderScene] = [:]
    private var lastPreviewScenes: [OutputRole: RenderScene] = [:]
    /// Canh đứng hình của các đầu ra màn hình và cửa sổ phát (TR.4 mục 3). Ứng dụng đặt `onEvent` để ghi nhật ký.
    nonisolated public let renderStalls = RenderStallMonitor()
    /// Đầu ra bề mặt (camera ảo).
    private var surfaces: [OutputID: SurfaceLoop] = [:]
    private var previews: [OutputRole: (layer: CAMetalLayer, loop: RenderLoop)] = [:]
    private var identifyWindows: [NSWindow] = []
    private var screenObserver: (any NSObjectProtocol)?
    private var statisticsTimer: Timer?
    private let statisticsStream = AsyncStream.makeStream(
        of: RenderStatistics.self,
        bufferingPolicy: .bufferingNewest(10)
    )

    /// Tạo thiết bị Metal dùng chung. Lỗi khi máy không có Metal. Tìm tệp media chỉ qua `mediaLocator`.
    public init(mediaLocator: any MediaLocator, inputs: any InputFrameProvider = NoInputFrames()) throws {
        self.inputs = inputs
        let gpu = try GPUContext()
        self.gpu = gpu
        pipelines = try Compositor(gpu: gpu)
        let health = SourceHealth()
        self.health = health
        cache = TextureCache(device: gpu.device, mediaLocator: mediaLocator, health: health)
        videoPool = VideoPlayerPool(gpu: gpu, mediaLocator: mediaLocator, health: health)
        var mailboxes: [OutputRole: SceneMailbox<RenderScene>] = [:]
        var previewMailboxes: [OutputRole: SceneMailbox<RenderScene>] = [:]
        for role in OutputRole.allCases {
            mailboxes[role] = SceneMailbox()
            previewMailboxes[role] = SceneMailbox()
        }
        self.mailboxes = mailboxes
        self.previewMailboxes = previewMailboxes
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.detachMissingScreens() }
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.publishStatistics() }
        }
        RunLoop.main.add(timer, forMode: .common)
        statisticsTimer = timer
        let endContinuation = playbackEndStream.continuation
        videoPool.setEndHandler { playbackID, failed in
            endContinuation.yield(PlaybackEnd(playbackID: playbackID, failed: failed))
        }
    }

    /// Thống kê mỗi giây: khung rớt, thời gian GPU, trễ đường ống của từng đầu ra, cảnh báo nguồn lỗi.
    public var statistics: AsyncStream<RenderStatistics> { statisticsStream.stream }

    /// Một video trên đầu ra đã phát hết (`failed == false`) hoặc hỏng hẳn (`failed == true`), T1.19.
    public struct PlaybackEnd: Sendable, Equatable {
        public let playbackID: UUID
        public let failed: Bool
    }

    private let playbackEndStream = AsyncStream.makeStream(
        of: PlaybackEnd.self,
        bufferingPolicy: .bufferingNewest(32)
    )

    /// Báo video phát hết hoặc hỏng hẳn, mỗi `playbackID` một lần. Ứng dụng gửi `ShowCommand.mediaDidEnd`; lõi bỏ qua
    /// `playbackID` không còn trên màn (bản xem trước, clip đã bị thay).
    public var playbackEnds: AsyncStream<PlaybackEnd> { playbackEndStream.stream }

    /// Các đầu ra đang gắn.
    public func outputs() -> [OutputID] {
        displays.keys.sorted { $0.rawValue < $1.rawValue }
    }

    /// Gắn một đầu ra phủ kín `screen`. Mã đã gắn thì gỡ bản cũ trước.
    ///
    /// - Parameter revealWhenSettled: chỉ hiện hình khi khung đứng yên đầu tiên đã lên (tối đa
    ///   ``revealTimeout`` giây): lần mở lại sau khi sập, để hình Màn chắn đang giữ không bị một khung đen thay
    ///   (TR.3 mục 1.7). Cửa sổ vẫn nằm trên màn (trong suốt) để display link chạy.
    public func attachDisplayOutput(
        id: OutputID, screen: NSScreen, role: OutputRole, revealWhenSettled: Bool = false
    ) throws {
        detachOutput(id)
        guard let mailbox = mailboxes[role] else { return }
        let window = OutputWindow(screen: screen, device: gpu.device)
        let loop = try RenderLoop(
            label: "\(role.rawValue).\(id.rawValue)",
            role: role,
            layer: window.metalLayer,
            gpu: gpu,
            pipelines: pipelines,
            cache: cache,
            video: videoPool,
            inputs: inputs,
            mailbox: mailbox,
            frameRate: min(Self.outputFrameRate, Float(max(1, screen.maximumFramesPerSecond))),
            audible: true,
            onDemand: true
        )
        let overlay = WarpedOverlayHost(on: window.metalLayer)
        overlay.setWarp(warps[id])
        displays[id] = DisplayOutput(
            window: window, loop: loop, screenNumber: Self.screenNumber(screen), role: role, overlay: overlay)
        loop.setFrameTap(frameTaps[id])
        loop.setWarp(warps[id])
        if revealWhenSettled {
            window.showTransparent()
            revealAfterSettled(window, loop: loop)
        } else {
            window.show()
        }
        loop.start()
        renderStalls.watch(
            id, role: role, busySince: { [weak loop] in loop?.callbackStartedAt },
            lastTickAt: { [weak loop] in loop?.lastTickAt })
    }

    /// Dời đầu ra theo màn vừa đổi chỗ trong sắp xếp màn (cùng màn, cùng cỡ): vòng vẽ và hình đang lên giữ nguyên,
    /// không chớp đen. `false` khi không có đầu ra màn hình mang mã này trên đúng màn đó: bên gọi gắn lại như thường.
    public func moveDisplayOutput(_ id: OutputID, to screen: NSScreen) -> Bool {
        guard let output = displays[id], let window = output.window as? OutputWindow,
            let number = Self.screenNumber(screen), output.screenNumber == number
        else { return false }
        window.move(to: screen)
        return true
    }

    /// Vòng vẽ của đầu ra không được macOS gọi nhịp nào trong `seconds` giây vừa qua.
    public func hasStoppedTicking(_ id: OutputID, for seconds: TimeInterval) -> Bool {
        guard let output = displays[id] else { return false }
        guard let last = output.loop.lastTickAt else { return true }
        return CACurrentMediaTime() - last >= seconds
    }

    /// Hiện lại con trỏ mà các cửa sổ đầu ra đang ẩn.
    public func showCursorOverOutputs() {
        for output in displays.values {
            (output.window as? OutputWindow)?.showCursor()
        }
    }

    /// Hạn chờ khung đứng yên đầu tiên trước khi hiện đầu ra dù thế nào (TR.3 mục 1.7).
    public static let revealTimeout: TimeInterval = 2

    /// Gắn, gỡ bộ nhận khung của Màn chắn cho đầu ra màn hình `id` (TR.3). Giữ qua các lần gắn lại đầu ra.
    public func setFrameTap(_ tap: (any OutputFrameTap)?, for id: OutputID) {
        frameTaps[id] = tap
        displays[id]?.loop.setFrameTap(tap)
    }

    /// Đặt kéo góc và mặt nạ cho đầu ra màn hình `id` (N8.2). `nil`, tắt hay bốn góc mặc định: vẽ thẳng, không thêm
    /// lượt nào. Chỉ đầu ra màn hình thật; Cửa sổ phát, camera ảo, hình gửi Zoom, bản ghi không bao giờ bị kéo góc.
    public func setOutputWarp(_ warp: OutputWarp?, for id: OutputID) {
        let effective = warp.flatMap { $0.isIdentity ? nil : $0 }
        guard warps[id] != effective else { return }
        warps[id] = effective
        displays[id]?.loop.setWarp(effective)
        displays[id]?.overlay?.setWarp(effective)
    }

    private func revealAfterSettled(_ window: OutputWindow, loop: RenderLoop) {
        Task { @MainActor [weak window, weak loop] in
            let deadline = Date().addingTimeInterval(Self.revealTimeout)
            while Date() < deadline, let loop, !loop.isSettled {
                try? await Task.sleep(for: .milliseconds(50))
            }
            window?.reveal()
        }
    }

    /// Gắn một cửa sổ phát (TZ.1): cửa sổ 16:9 có thanh tiêu đề, drawable cố định `pixelSize`, 30 khung/giây,
    /// không phát tiếng (tiếng media chỉ phát một lần, từ đầu ra thật). Mã đã gắn thì gỡ bản cũ trước.
    ///
    /// - Parameters:
    ///   - frame: khung đã lưu; `nil` thì đặt góc dưới phải của `screen`.
    ///   - screen: màn điều khiển (để tính cỡ mặc định theo `backingScaleFactor`).
    @discardableResult
    public func attachWindowOutput(
        id: OutputID, role: OutputRole, title: String, pixelSize: PixelSize, frame: CGRect?, screen: NSScreen?
    ) throws -> BroadcastWindow {
        detachOutput(id)
        let window = BroadcastWindow(
            title: title, pixelSize: pixelSize, frame: frame, screen: screen, device: gpu.device)
        guard let mailbox = mailboxes[role] else { return window }
        let loop = try RenderLoop(
            label: "\(role.rawValue).\(id.rawValue)",
            role: role,
            layer: window.metalLayer,
            gpu: gpu,
            pipelines: pipelines,
            cache: cache,
            video: videoPool,
            inputs: inputs,
            mailbox: mailbox,
            frameRate: Self.broadcastFrameRate,
            audible: false,
            onDemand: true
        )
        displays[id] = DisplayOutput(window: window, loop: loop, screenNumber: nil, role: role, overlay: nil)
        window.show()
        loop.start()
        renderStalls.watch(
            id, role: role, busySince: { [weak loop] in loop?.callbackStartedAt },
            lastTickAt: { [weak loop] in loop?.lastTickAt })
        return window
    }

    /// Gắn một đầu ra bề mặt (TZ.2, camera ảo): vẽ cảnh của `role` vào đệm `CVPixelBuffer` cỡ `pixelSize` (BGRA,
    /// IOSurface) `frameRate` lần mỗi giây và giao cho `onFrame` trên hàng đợi riêng, kèm mốc giờ đồng hồ máy chủ.
    /// Không phát tiếng. Gắn xong ở trạng thái dừng: gọi ``setSurfaceOutputActive(_:_:)`` khi có người dùng.
    /// `fill` (TX.1, Hình chia sẻ): khác ``SharedOutputFill/asOutput`` thì chỉ vẽ các lớp kiểu nền giữ lại, khung
    /// xoá trong suốt; đệm là BGRA alpha nhân sẵn.
    public func attachSurfaceOutput(
        id: OutputID, role: OutputRole, pixelSize: PixelSize, frameRate: Float, fill: SharedOutputFill = .asOutput,
        onFrame: @escaping @Sendable (CVPixelBuffer, CMTime) -> Void
    ) throws {
        detachOutput(id)
        guard let mailbox = mailboxes[role] else { return }
        var onDropChange: (@Sendable (SurfaceDropWatch.Change) -> Void)?
        if let report = onSurfaceDrops {
            onDropChange = { @Sendable change in report(id, change) }
        }
        surfaces[id] = try SurfaceLoop(
            label: "\(role.rawValue).\(id.rawValue)", role: role, pixelSize: pixelSize, frameRate: frameRate,
            gpu: gpu, pipelines: pipelines, cache: cache, video: videoPool, inputs: inputs, mailbox: mailbox,
            fill: fill, onDropChange: onDropChange, onFrame: onFrame)
    }

    /// Báo một đầu ra bề mặt bắt đầu bỏ nhịp lâu vì bên nhận chậm, hay chạy lại (``SurfaceDropWatch``). Gọi trên
    /// hàng đợi của vòng vẽ, không phải luồng chính. Đặt trước khi gắn đầu ra bề mặt.
    public var onSurfaceDrops: (@Sendable (OutputID, SurfaceDropWatch.Change) -> Void)?

    /// Bật, dừng nhịp vẽ của đầu ra bề mặt. Không ai dùng camera thì dừng hẳn (CPU, GPU về 0).
    public func setSurfaceOutputActive(_ id: OutputID, _ active: Bool) {
        surfaces[id]?.setActive(active)
    }

    /// Gỡ một đầu ra: dừng vòng vẽ, đóng cửa sổ.
    public func detachOutput(_ id: OutputID) {
        if let surface = surfaces.removeValue(forKey: id) {
            surface.stop()
        }
        guard let output = displays.removeValue(forKey: id) else { return }
        renderStalls.unwatch(id)
        output.overlay?.remove()
        output.loop.stop()
        output.window.close()
    }

    /// Lớp gốc của các cửa sổ đầu ra màn hình (không gồm cửa sổ phát) đang mang vai `role`, để ứng dụng gắn lớp phủ
    /// Core Animation lên trên hình (lớp hiệu ứng phụ đề). Lớp phủ do macOS ghép, không qua vòng vẽ Metal. Đầu ra
    /// gắn lại (rút, cắm màn) là lớp mới: người gọi kiểm lại mỗi lần cập nhật. Gồm cả lớp xem trước của vai trên màn
    /// điều khiển, để người trực thấy đúng phụ đề đang lên đầu ra (thử trên Mac 2026-12-03).
    ///
    /// Lớp trả về của đầu ra màn hình là lớp chứa đã biến đổi theo kéo góc và mặt nạ của màn (G1): lớp phủ đặt vào đó
    /// nằm đúng chỗ trên hình đã kéo góc. Ô xem trước không bị kéo góc (nó cho thấy hình người xem thấy sau khi máy
    /// chiếu đã được chỉnh), nên lớp phủ trên ô xem trước cũng thẳng.
    public func overlayHosts(for role: OutputRole) -> [CALayer] {
        var hosts: [CALayer] = displays.values.compactMap { output in
            guard output.role == role, output.screenNumber != nil, let overlay = output.overlay else { return nil }
            overlay.sync()
            return overlay.layer
        }
        if let preview = previews[role]?.layer { hosts.append(preview) }
        return hosts
    }

    /// Gửi cảnh mới cho một vai. Không chặn: vòng vẽ lấy cảnh mới nhất ở khung kế tiếp.
    public func setScene(_ scene: RenderScene, for role: OutputRole) {
        let previousCanvas = lastScenes[role]?.canvasSize
        lastScenes[role] = scene
        // Ảnh thử đang bật: giữ cảnh để tắt là giao lại; tiếng và video bên dưới vẫn chạy như thường (N6). Chỉ dựng
        // lại ảnh thử khi khung vẽ đổi (đổi bố cục), đổi trang thì ảnh thử giữ nguyên.
        if let pattern = testPatterns[role] {
            if pattern.canvas == nil, previousCanvas != scene.canvasSize { postTestPattern(for: role) }
        } else {
            mailboxes[role]?.post(scene)
        }
        // Video rời đầu ra chính thì tiếng mờ dần, không cắt ngang (Phuoc báo 2026-12-11).
        if role == .program {
            videoPool.programSceneDidChange(
                present: VideoAudioFade.playbackIDs(in: scene), transition: scene.transition)
        }
    }

    /// Gửi cảnh cho bản xem trước của một vai. Không chặn. Thường giống cảnh của đầu ra; khác khi tập dượt hoặc
    /// đóng băng (đầu ra giữ hình cũ, xem trước theo thao tác mới).
    public func setPreviewScene(_ scene: RenderScene, for role: OutputRole) {
        lastPreviewScenes[role] = scene
        guard testPatterns[role] == nil else { return }
        previewMailboxes[role]?.post(scene)
    }

    /// Bật (khác `nil`) hay tắt ảnh thử cho một vai (N6 PR 2). Không phải lệnh trình chiếu: không vào `ShowState`,
    /// sổ khôi phục hay nhật ký buổi nhóm. Đầu ra và ô xem trước của vai hiện ảnh thử, cỡ theo khung của cảnh đang
    /// chiếu; các vai khác chạy tiếp. Tắt thì giao lại cảnh mới nhất, cắt thẳng (không hoà tan, không nháy đen).
    public func setTestPattern(_ request: TestPatternRequest?, for role: OutputRole) {
        testPatterns[role] = request
        if request != nil {
            postTestPattern(for: role)
            return
        }
        if var scene = lastScenes[role] {
            scene.transition = .cut
            mailboxes[role]?.post(scene)
        }
        if var preview = lastPreviewScenes[role] ?? lastScenes[role] {
            preview.transition = .cut
            previewMailboxes[role]?.post(preview)
        }
    }

    /// Ảnh thử đang bật của một vai.
    public func testPattern(for role: OutputRole) -> TestPatternRequest? {
        testPatterns[role]
    }

    private func postTestPattern(for role: OutputRole) {
        guard let request = testPatterns[role] else { return }
        let canvas = request.canvas ?? lastScenes[role]?.canvasSize ?? Self.defaultTestPatternCanvas
        let scene = request.pattern.scene(canvas: canvas, label: request.label, viewingArea: request.viewingArea)
        mailboxes[role]?.post(scene)
        previewMailboxes[role]?.post(scene)
    }

    /// Khung ảnh thử khi vai chưa nhận cảnh nào.
    static let defaultTestPatternCanvas = PixelSize(width: 1920, height: 1080)

    /// Lớp xem trước của một vai (640 điểm ảnh, 15 khung/giây), để giao diện gắn vào cây lớp của mình.
    /// Vẽ cảnh gửi qua ``setPreviewScene(_:for:)``.
    ///
    /// Cập nhật liên tục kể cả khi cảnh tĩnh, theo display link của màn đang chứa lớp: lớp này kiêm "lớp giữ nhịp"
    /// cho màn điều khiển (bản thử T0.4, lần chạy 6).
    public func previewLayer(for role: OutputRole) -> CALayer {
        if let existing = previews[role] { return existing.layer }
        let layer = CAMetalLayer()
        layer.device = gpu.device
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = true
        layer.isOpaque = true
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        layer.contentsGravity = .resizeAspect
        layer.drawableSize = Self.previewSize.cgSize
        // `TC_DIAG_NO_PREVIEW=1` (đo CPU lúc đứng yên, T1.16 PR 1): ô xem trước đen, không vòng vẽ.
        if ProcessInfo.processInfo.environment["TC_DIAG_NO_PREVIEW"] != "1", let mailbox = previewMailboxes[role],
            let loop = try? RenderLoop(
                label: "preview.\(role.rawValue)",
                role: role,
                layer: layer,
                gpu: gpu,
                pipelines: pipelines,
                cache: cache,
                video: videoPool,
                inputs: inputs,
                mailbox: mailbox,
                frameRate: Self.previewFrameRate,
                audible: false,
                onDemand: false
            )
        {
            previews[role] = (layer, loop)
            loop.start()
        }
        return layer
    }

    /// Thiết bị ra âm thanh của video; `nil` theo hệ thống.
    public func setAudioOutputDevice(_ uniqueID: String?) {
        videoPool.setAudioOutputDevice(uniqueID)
    }

    /// Tắt tiếng mọi video khi thiết bị phát đã chọn đang vắng (TR.6 PR 2): không để tiếng rơi về loa máy.
    /// Bỏ ảnh các dòng phụ đề đã dựng (tắt phiên dịch, TP.5 PR 2): trả bộ nhớ, buổi sau bắt đầu sạch.
    public func purgeCaptionTextures() {
        cache.purgeCaptions()
    }

    public func setAudioSilenced(_ silenced: Bool) {
        videoPool.setAudioSilenced(silenced)
    }

    /// Lệch tiếng của media vừa đổi: clip đang mở dựng lại tại chỗ đang chạy với lệch mới. Gọi trên luồng chính.
    @MainActor
    public func audioOffsetsDidChange() {
        videoPool.audioOffsetsDidChange()
    }

    // MARK: - Khớp video trên máy con (TM.7)

    /// Vị trí, tốc độ của các video đang chạy (không gồm video đang dừng, đã hết, hỏng). Chỉ đọc; gọi ngoài vòng vẽ.
    public func videoPlaybackStates() -> [VideoPlaybackState] {
        videoPool.playbackStates()
    }

    /// Số thứ tự khung gần nhất của bản xem trước video `playbackID` (rẻ, không dựng ảnh), để bên đọc biết khung đã đổi
    /// chưa trước khi gọi ``previewThumbnail(for:)``. `nil` như ``previewThumbnail(for:)``.
    nonisolated public func previewFrameNumber(for playbackID: UUID) -> Int? {
        videoPool.previewBuffer(for: playbackID)?.count
    }

    /// Khung gần nhất của bản xem trước video `playbackID` (640 điểm ảnh, lấy lại từ nguồn khung chung 15 khung/giây
    /// của các bản xem trước), cho hình nhỏ chạy theo clip ở dòng lớp. Không gắn output vào item đang phát (từng làm
    /// clip trên LED khựng), không giải mã thêm. `nil` khi không bản xem trước nào đang vẽ video này hoặc video hỏng.
    /// Gọi được từ mọi luồng; chỉ đọc dưới khoá vài micro giây rồi dựng `CGImage` (không chạm đĩa).
    nonisolated public func previewThumbnail(for playbackID: UUID) -> PreviewThumbnail? {
        guard let latest = videoPool.previewBuffer(for: playbackID) else { return nil }
        var image: CGImage?
        guard VTCreateCGImageFromCVPixelBuffer(latest.buffer, options: nil, imageOut: &image) == noErr, let image
        else { return nil }
        return PreviewThumbnail(image: image, frame: latest.count)
    }

    /// Chỉnh tốc độ một video đang chạy (máy con khớp vị trí với máy chủ). Chế độ đầy đủ không gọi.
    @discardableResult
    public func setVideoRate(_ rate: Double, for playbackID: UUID) -> Bool {
        videoPool.setSyncRate(rate, for: playbackID)
    }

    /// Tua một video đang chạy tới `position` giây (máy con lệch quá xa). Chế độ đầy đủ không gọi.
    @discardableResult
    public func seekVideo(_ playbackID: UUID, to position: Double) -> Bool {
        videoPool.syncSeek(playbackID, to: position)
    }

    /// Vẽ số thứ tự lớn lên giữa từng màn trong `duration` giây (cho Cài đặt chọn màn).
    public func identifyScreens(_ screens: [NSScreen], duration: TimeInterval) {
        for window in identifyWindows {
            window.close()
        }
        identifyWindows = screens.enumerated().map { index, screen in
            Self.makeIdentifyWindow(number: index + 1, screen: screen)
        }
        for window in identifyWindows {
            window.orderFrontRegardless()
        }
        let windows = identifyWindows
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(max(0.1, duration)))
            for window in windows {
                window.close()
            }
            self?.identifyWindows.removeAll { window in windows.contains { $0 === window } }
        }
    }

    /// Dừng mọi đầu ra, bản xem trước và video. Gọi trước khi bỏ lõi dựng hình.
    public func shutdown() {
        for id in outputs() {
            detachOutput(id)
        }
        for id in Array(surfaces.keys) {
            detachOutput(id)
        }
        for preview in previews.values {
            preview.loop.stop()
        }
        previews.removeAll()
        for window in identifyWindows {
            window.close()
        }
        identifyWindows.removeAll()
        videoPool.invalidate()
        statisticsTimer?.invalidate()
        statisticsTimer = nil
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        screenObserver = nil
        statisticsStream.continuation.finish()
        playbackEndStream.continuation.finish()
    }

    /// Cảnh mới nhất của một vai (vòng vẽ đọc mỗi khung, từ luồng vẽ).
    nonisolated func latestScene(for role: OutputRole) -> MailboxEntry<RenderScene>? {
        mailboxes[role]?.latest()
    }

    // MARK: - Bên trong

    /// Màn bị rút: tự gỡ đầu ra của màn đó và báo qua `statistics`. Cắm lại thì giao diện tự gắn lại (T1.7).
    private func detachMissingScreens() {
        let present = Set(NSScreen.screens.compactMap(Self.screenNumber))
        for (id, output) in displays {
            guard let number = output.screenNumber, !present.contains(number) else { continue }
            detachOutput(id)
            health.report(.outputDetached(id), message: UIText.s("Màn của đầu ra %@ đã bị rút ra", "\(id.rawValue)"))
        }
    }

    private func publishStatistics() {
        let now = CACurrentMediaTime()
        let sorted = displays.sorted { $0.key.rawValue < $1.key.rawValue }
        let outputs = sorted.map { id, output in output.loop.takeStatistics(id: id, now: now) }
        for preview in previews.values {
            preview.loop.discardStatistics(now: now)
        }
        let statistics = RenderStatistics(outputs: outputs, warnings: health.drain())
        statisticsStream.continuation.yield(statistics)
    }

    private static func screenNumber(_ screen: NSScreen) -> UInt32? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value
    }

    private static func makeIdentifyWindow(number: Int, screen: NSScreen) -> NSWindow {
        let size = NSSize(width: 360, height: 360)
        let frame = NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = NSColor(white: 0, alpha: 0.75)
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let label = NSTextField(labelWithString: "\(number)")
        label.font = NSFont.systemFont(ofSize: 240, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.frame = NSRect(x: 0, y: (size.height - 290) / 2, width: size.width, height: 290)
        window.contentView?.addSubview(label)
        return window
    }

    /// Dựng một cảnh ra ảnh, không cần màn hình. Dùng cho test ảnh và ảnh thu nhỏ.
    ///
    /// - Parameters:
    ///   - scene: cảnh cần dựng.
    ///   - previous: cảnh đang hiện trước đó. Có thì `scene` được gửi lúc 0 giây và chuyển cảnh theo
    ///     `scene.transition`; không có thì `scene` hiện ngay, không chuyển cảnh.
    ///   - size: kích thước ảnh ra (điểm ảnh). Khác tỉ lệ khung vẽ thì khung vẽ nằm giữa, phần thừa tô màu nền.
    ///   - time: thời điểm dựng, tính bằng giây kể từ lúc gửi `scene`.
    ///   - mediaLocator: tìm tệp ảnh.
    nonisolated public static func renderOffscreen(
        _ scene: RenderScene,
        after previous: RenderScene? = nil,
        size: PixelSize,
        at time: Double,
        mediaLocator: any MediaLocator = NoMediaLocator()
    ) async throws -> CGImage {
        let shared = try OffscreenRenderer.shared.get()
        let video = await StillVideoProvider.prepare(
            scenes: [scene] + (previous.map { [$0] } ?? []),
            at: time,
            mediaLocator: mediaLocator,
            device: shared.gpu.device
        )
        let box: UncheckedSendableBox<CGImage> = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(
                    with: Result<UncheckedSendableBox<CGImage>, any Error> {
                        let image = try OffscreenRenderer.render(
                            scene,
                            after: previous,
                            size: size,
                            at: time,
                            mediaLocator: mediaLocator,
                            video: video
                        )
                        return UncheckedSendableBox(image)
                    }
                )
            }
        }
        return box.value
    }
}

/// Dựng ngoài màn hình. Thiết bị Metal và pipeline dùng chung cho mọi lần gọi; đệm texture riêng từng lần.
enum OffscreenRenderer {
    final class Shared: @unchecked Sendable {
        let gpu: GPUContext
        let pipelines: Compositor

        init() throws {
            gpu = try GPUContext()
            pipelines = try Compositor(gpu: gpu)
        }
    }

    static let shared: Result<Shared, any Error> = Result { try Shared() }

    static func render(
        _ scene: RenderScene,
        after previous: RenderScene?,
        size: PixelSize,
        at time: Double,
        mediaLocator: any MediaLocator,
        video: StillVideoProvider = .empty
    ) throws -> CGImage {
        let shared = try shared.get()
        let gpu = shared.gpu
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        let targetSize = CGSize(width: width, height: height)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        // Hàng của bộ đệm đọc về căn 256 byte: an toàn cho mọi bề rộng khi chép texture sang bộ đệm.
        let bytesPerRow = (width * 4 + 255) / 256 * 256
        guard let target = gpu.device.makeTexture(descriptor: descriptor),
            let readback = gpu.device.makeBuffer(length: bytesPerRow * height, options: .storageModeShared),
            let commandBuffer = gpu.commandQueue.makeCommandBuffer()
        else {
            throw RenderEngineError.textureUnavailable
        }
        commandBuffer.label = "Offscreen"

        let cache = TextureCache(device: gpu.device, mediaLocator: mediaLocator)
        let compositor = LayerCompositor(
            gpu: gpu,
            pipelines: shared.pipelines,
            cache: cache,
            blocking: true,
            video: video
        )
        if let previous {
            var settled = previous
            settled.transition = .cut
            compositor.update(scene: settled, targetSize: targetSize, time: 0)
            compositor.update(scene: scene, targetSize: targetSize, time: 0)
        } else {
            var settled = scene
            settled.transition = .cut
            compositor.update(scene: settled, targetSize: targetSize, time: 0)
        }
        compositor.encode(into: commandBuffer, target: target, time: time)

        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            throw RenderEngineError.textureUnavailable
        }
        do {
            blit.copy(
                from: target,
                sourceSlice: 0,
                sourceLevel: 0,
                sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: width, height: height, depth: 1),
                to: readback,
                destinationOffset: 0,
                destinationBytesPerRow: bytesPerRow,
                destinationBytesPerImage: bytesPerRow * height
            )
            blit.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        if let error = commandBuffer.error {
            throw RenderEngineError.gpuFailed(String(describing: error))
        }

        let data = Data(bytes: readback.contents(), count: bytesPerRow * height)
        let bitmapInfo = CGBitmapInfo(
            rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
        guard let provider = CGDataProvider(data: data as CFData),
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: space,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        else {
            throw RenderEngineError.textureUnavailable
        }
        return image
    }
}
