import CoreModel
import Foundation
import Metal
import QuartzCore
import os

/// Tham số của `generated_fragment`. Bố cục phải khớp struct `GeneratedParams` trong Compose.metal (96 byte).
struct GeneratedParams {
    var c0: SIMD4<Float>
    var c1: SIMD4<Float>
    var c2: SIMD4<Float>
    var c3: SIMD4<Float>
    var phase: Float
    var depth: Float
    var dim: Float
    var grain: Float
    var style: Int32
    var seed: UInt32
    var size: SIMD2<Float>
}

/// Bể Nền chuyển động (N7.2, đặc tả `plans/giai-doan-2/N7-nen-shader.md` mục 2.4).
///
/// Media có tệp `.tcbg` đi qua `VideoPlayerPool` như video nền, nhưng không mở `AVPlayer`: bể này giữ một texture
/// ngoài màn hình xoay vòng cho mỗi `MediaID`, vẽ lại mỗi nhịp màn bằng `generated_fragment` theo thời điểm khung lên
/// màn (`GeneratedBackgroundCadence`, sửa lỗi giật 23/12). Mọi đầu ra và ô xem trước dùng chung các texture đó, và chỉ
/// đọc texture đã vẽ xong. Tệp mô tả đọc ở nền có thời hạn; trong lúc chờ vẽ bằng thông số mặc định (không đen).
/// Tệp hỏng: lớp đó trống, `SourceHealth` báo, phần còn lại chạy tiếp.
final class GeneratedBackgroundPool: @unchecked Sendable {
    /// Cỡ texture lớn nhất: nội dung mềm, không cần 4K.
    static let maxSize = (width: 1280, height: 720)
    /// Nền không ai dùng quá lâu thì nhả texture.
    static let idleRelease: CFTimeInterval = 10
    /// Vị trí đứng yên (giây thời gian shader) khi nền có tốc độ 0.
    static let stillTime: Double = 12

    private enum Spec {
        case loading
        case ready(GeneratedBackground)
        case failed(String)
    }

    private final class Entry {
        var spec: Spec = .loading
        /// Texture xoay vòng (`GeneratedBackgroundCadence.slotCount`), tạo dần khi cần.
        var slots: [(any MTLTexture)?] = Array(repeating: nil, count: GeneratedBackgroundCadence.slotCount)
        /// Texture đã vẽ xong mới nhất: đầu ra chỉ đọc texture này.
        var published: Int?
        var publishedGeneration = 0
        var lastWritten: Int?
        var generation = 0
        var drawnKey: DrawKey?
        var lastDraw: CFTimeInterval?
        /// Bên dùng đang giữ nhịp vẽ (`GeneratedBackgroundCadence.holdsClock`).
        var leader: UUID?
        var leaderIsMain = false
        var leaderSeen: CFTimeInterval = 0
        var lastUse: CFTimeInterval
        init(now: CFTimeInterval) { lastUse = now }
    }

    private struct DrawKey: Equatable {
        var background: GeneratedBackground
        var time: Double
    }

    private let gpu: GPUContext
    private let mediaLocator: any MediaLocator
    private let health: SourceHealth?
    /// Pipeline của `generated_fragment` (đích `rgba16Float`); ô xem sống của trình sửa dùng chung.
    let pipeline: (any MTLRenderPipelineState)?
    private let reader = BoundedFileReader(maxBytes: 64 * 1_024)
    /// Mọi trường của `Entry` chỉ đọc ghi dưới khoá này.
    private let entries = OSAllocatedUnfairLock<[MediaID: Entry]>(uncheckedState: [:])
    private let sweepScheduled = OSAllocatedUnfairLock(initialState: false)
    /// `MediaID` nào là Nền chuyển động (theo đuôi tệp), để khỏi hỏi `MediaLocator` mỗi khung.
    private let kinds = OSAllocatedUnfairLock<[MediaID: Bool]>(initialState: [:])
    private let logger = Logger(.media, "GeneratedBackground")

    init(gpu: GPUContext, mediaLocator: any MediaLocator, health: SourceHealth? = nil) {
        self.gpu = gpu
        self.mediaLocator = mediaLocator
        self.health = health
        pipeline = Self.makePipeline(gpu: gpu)
        if pipeline == nil {
            Logger(.media, "GeneratedBackground").error("Không dựng được pipeline Nền chuyển động: lớp sẽ trống")
        }
    }

    private static func makePipeline(gpu: GPUContext) -> (any MTLRenderPipelineState)? {
        guard let vertex = gpu.library.makeFunction(name: "quad_vertex"),
            let fragment = gpu.library.makeFunction(name: "generated_fragment")
        else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "generated_fragment"
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0]?.pixelFormat = .rgba16Float
        return try? gpu.device.makeRenderPipelineState(descriptor: descriptor)
    }

    // MARK: - Nhận diện

    /// Media này là Nền chuyển động không (đuôi `.tcbg`). Lưu kết quả để lần sau không hỏi lại.
    func handles(_ media: MediaID) -> Bool {
        if let known = kinds.withLockUnchecked({ $0[media] }) { return known }
        // Chưa có đường dẫn (thư viện chưa nạp xong): không nhớ, lần sau hỏi lại.
        guard let url = mediaLocator.url(for: media) else { return false }
        let isGenerated = GeneratedBackground.isGeneratedBackground(fileExtension: url.pathExtension)
        kinds.withLockUnchecked { $0[media] = isGenerated }
        return isGenerated
    }

    /// Quên kết quả nhận diện (thư viện đổi tệp của một media).
    func forget(_ media: MediaID) {
        kinds.withLockUnchecked { _ = $0.removeValue(forKey: media) }
        entries.withLockUnchecked { _ = $0.removeValue(forKey: media) }
    }

    // MARK: - Vòng vẽ

    /// Nền đã sẵn chưa. Đang đọc tệp vẫn vẽ được (thông số mặc định), để lớp không chờ đọc tệp; chỉ chờ khung đầu tiên
    /// vẽ xong trên GPU (`.pending` giữ lớp cũ, không chớp đen). `video` có thì vẽ sẵn khung đầu ngay.
    func availability(of media: MediaID, video: VideoRef? = nil) -> VideoAvailability {
        guard pipeline != nil else { return .failed }
        let now = CACurrentMediaTime()
        let (spec, isNew, hasFrame): (Spec, Bool, Bool) = entries.withLockUnchecked { entries in
            if let entry = entries[media] {
                entry.lastUse = now
                return (entry.spec, false, entry.published != nil)
            }
            entries[media] = Entry(now: now)
            return (.loading, true, false)
        }
        if isNew { load(media) }
        if case .failed = spec { return .failed }
        if hasFrame { return .ready }
        if let video { _ = frame(of: video, at: now, consumer: nil) }
        return .pending
    }

    /// Khung mới nhất đã vẽ xong của nền trong `video`; vẽ khung cho thời điểm lên màn `hostTime`
    /// (`CACurrentMediaTime`) khi thời gian shader hay thông số đổi và `consumer` đang giữ nhịp (`nil`: vẽ khung đầu).
    /// Chưa có khung nào vẽ xong thì trả `nil`.
    func frame(of video: VideoRef, at hostTime: Double, consumer: VideoConsumer?) -> VideoFrame? {
        guard let pipeline else { return nil }
        let media = video.media.id
        let now = CACurrentMediaTime()
        let state: (Entry, GeneratedBackground)? = entries.withLockUnchecked { entries in
            guard let entry = entries[media] else { return nil }
            entry.lastUse = now
            switch entry.spec {
            case .failed: return nil
            case .loading: return (entry, GeneratedBackground())
            case .ready(let background): return (entry, background)
            }
        }
        guard let (entry, background) = state else { return nil }
        let key = DrawKey(
            background: background,
            time: Self.shaderTime(background, video: video, targetHostTime: hostTime, nowHostTime: now))
        typealias Job = (texture: any MTLTexture, slot: Int, generation: Int)
        let (published, job): ((any MTLTexture)?, Job?) = entries.withLockUnchecked { _ in
            let holdsClock: Bool
            if let consumer {
                let isMain = consumer.role == .program && !consumer.isPreview
                holdsClock = GeneratedBackgroundCadence.holdsClock(
                    callerIsLeader: entry.leader == consumer.id, callerIsMain: isMain,
                    leaderIsMain: entry.leaderIsMain, leaderAge: entry.leader == nil ? nil : now - entry.leaderSeen)
                if holdsClock {
                    entry.leader = consumer.id
                    entry.leaderIsMain = isMain
                    entry.leaderSeen = now
                }
            } else {
                // Vẽ sẵn khung đầu khi lớp hỏi `availability`; lần vẽ đó hỏng thì thử lại sau 0,1 giây.
                holdsClock = entry.lastDraw.map { now - $0 > GeneratedBackgroundCadence.leaderTimeout } ?? true
            }
            let draw =
                holdsClock
                && GeneratedBackgroundCadence.shouldDraw(
                    lastDrawHostTime: entry.lastDraw, nowHostTime: now,
                    specChanged: entry.drawnKey?.background != key.background,
                    timeChanged: entry.drawnKey?.time != key.time)
            var job: Job?
            if draw {
                let slot = GeneratedBackgroundCadence.nextSlot(
                    lastWritten: entry.lastWritten, published: entry.published)
                if entry.slots[slot] == nil { entry.slots[slot] = makeTexture() }
                if let texture = entry.slots[slot] {
                    entry.generation += 1
                    entry.lastWritten = slot
                    entry.drawnKey = key
                    entry.lastDraw = now
                    job = (texture, slot, entry.generation)
                }
            }
            return (entry.published.flatMap { entry.slots[$0] }, job)
        }
        if let job {
            draw(key, into: job.texture, pipeline: pipeline, entry: entry, slot: job.slot, generation: job.generation)
        }
        sweep(now: now)
        scheduleIdleSweep()
        return published.map { VideoFrame(texture: $0, retain: nil) }
    }

    /// Trình sửa đổi thông số: vẽ ngay theo thông số mới, không chờ đọc lại tệp.
    func update(_ media: MediaID, background: GeneratedBackground) {
        let normalized = background.normalized
        kinds.withLockUnchecked { $0[media] = true }
        entries.withLockUnchecked { entries in
            let entry = entries[media] ?? Entry(now: CACurrentMediaTime())
            entry.spec = .ready(normalized)
            entries[media] = entry
        }
    }

    /// Thời gian đưa vào shader tại thời điểm khung lên màn: tạm dừng thì đứng ở vị trí tạm dừng; tốc độ 0 thì đứng
    /// ở `stillTime`. `targetHostTime` 0 hoặc lệch quá xa thì dùng giờ hiện tại.
    static func shaderTime(
        _ background: GeneratedBackground, video: VideoRef, targetHostTime: Double = 0,
        nowHostTime: Double = CACurrentMediaTime(), now: Date = Date()
    ) -> Double {
        if background.isStill { return stillTime }
        let elapsed = GeneratedBackgroundCadence.elapsed(
            startedAt: video.startedAt, pausedAt: video.pausedAt, targetHostTime: targetHostTime,
            nowHostTime: nowHostTime, now: now)
        return GeneratedBackgroundCadence.quantized(background.shaderTime(elapsed: elapsed))
    }

    static func params(_ background: GeneratedBackground, time: Double, size: CGSize) -> GeneratedParams {
        let palette = background.palette.isEmpty ? GeneratedBackground.defaultPalette : background.palette
        func color(_ index: Int) -> SIMD4<Float> {
            let value = palette[min(index, palette.count - 1)]
            return SIMD4(Float(value.red) / 255, Float(value.green) / 255, Float(value.blue) / 255, 1)
        }
        let phase = time / GeneratedBackground.basePeriod * 2 * Double.pi
        return GeneratedParams(
            c0: color(0), c1: color(1), c2: color(2), c3: color(3),
            phase: Float(phase), depth: Float(background.depth), dim: Float(background.dim),
            grain: Float(background.grain), style: background.style.shaderIndex, seed: background.seed,
            size: SIMD2(Float(size.width), Float(size.height)))
    }

    private func makeTexture() -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: Self.maxSize.width, height: Self.maxSize.height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        let texture = gpu.device.makeTexture(descriptor: descriptor)
        if texture == nil { logger.error("Không tạo được texture Nền chuyển động (bộ nhớ GPU?)") }
        return texture
    }

    /// Vẽ một khung vào texture `slot`. Bể ghi trên hàng lệnh chung của `GPUContext`, còn mỗi vòng vẽ đầu ra có hàng
    /// lệnh riêng: không có thứ tự giữa hai hàng, nên texture chỉ được xuất bản cho đầu ra đọc khi GPU đã vẽ xong.
    private func draw(
        _ key: DrawKey, into texture: any MTLTexture, pipeline: any MTLRenderPipelineState, entry: Entry, slot: Int,
        generation: Int
    ) {
        guard let buffer = gpu.commandQueue.makeCommandBuffer() else { return }
        buffer.label = "Nền chuyển động"
        Self.encode(key.background, time: key.time, into: texture, pipeline: pipeline, buffer: buffer)
        let box = UncheckedSendableBox(entry)
        buffer.addCompletedHandler { [entries] buffer in
            guard buffer.status == .completed else { return }
            entries.withLockUnchecked { _ in
                let entry = box.value
                guard generation > entry.publishedGeneration else { return }
                entry.publishedGeneration = generation
                entry.published = slot
            }
        }
        buffer.commit()
    }

    /// Ghi lệnh vẽ một khung Nền chuyển động phủ kín `texture` (định dạng `rgba16Float`).
    static func encode(
        _ background: GeneratedBackground, time: Double, into texture: any MTLTexture,
        pipeline: any MTLRenderPipelineState, buffer: any MTLCommandBuffer
    ) {
        let size = CGSize(width: texture.width, height: texture.height)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var quad = Compositor.params(
            textureSize: size, rect: CGRect(origin: .zero, size: size), targetSize: size, fit: .stretch,
            opacity: 1, mixT: 0)
        var params = Self.params(background, time: time, size: size)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&quad, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&quad, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&params, length: MemoryLayout<GeneratedParams>.stride, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    /// Hẹn một lần dọn sau thời gian rảnh: không còn nền nào được vẽ thì `frame` không được gọi nữa, nên texture của
    /// nền cũ (khoảng 7 MB mỗi ô) phải được dọn bằng hẹn giờ, không chờ lần vẽ kế (dò lỗi 25/12, M20). Mỗi lúc chỉ có
    /// một lần hẹn; còn nền thì hẹn tiếp.
    private func scheduleIdleSweep() {
        let already = sweepScheduled.withLock { scheduled in
            defer { scheduled = true }
            return scheduled
        }
        guard !already else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.idleRelease + 1) { [weak self] in
            guard let self else { return }
            self.sweepScheduled.withLock { $0 = false }
            self.sweep(now: CACurrentMediaTime())
            if !self.entries.withLockUnchecked({ $0.isEmpty }) {
                self.scheduleIdleSweep()
            }
        }
    }

    private func sweep(now: CFTimeInterval) {
        entries.withLockUnchecked { entries in
            for (media, entry) in entries where now - entry.lastUse > Self.idleRelease {
                entries[media] = nil
            }
        }
    }

    // MARK: - Đọc tệp

    private func load(_ media: MediaID) {
        guard let url = mediaLocator.url(for: media) else {
            fail(media, reason: UIText.t("Không tìm thấy tệp Nền chuyển động"))
            return
        }
        let reader = self.reader
        Task.detached(priority: .utility) { [weak self] in
            let result = await reader.read(url)
            guard let self else { return }
            switch result {
            case .success(let data):
                do {
                    let background = try GeneratedBackground.decode(data)
                    self.entries.withLockUnchecked { $0[media]?.spec = .ready(background.normalized) }
                } catch {
                    self.fail(media, reason: UIText.t("Tệp Nền chuyển động hỏng"))
                }
            case .failure:
                self.fail(media, reason: UIText.t("Không đọc được tệp Nền chuyển động"))
            }
        }
    }

    private func fail(_ media: MediaID, reason: String) {
        entries.withLockUnchecked { $0[media]?.spec = .failed(reason) }
        logger.error("\(reason, privacy: .public): \(media.rawValue, privacy: .private)")
        health?.report(.videoFailed(media), message: reason)
    }
}
