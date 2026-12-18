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
/// ngoài màn hình cho mỗi `MediaID`, vẽ lại tối đa 30 lần mỗi giây bằng `generated_fragment`. Mọi đầu ra và ô xem
/// trước dùng chung texture đó. Tệp mô tả đọc ở nền có thời hạn; trong lúc chờ vẽ bằng thông số mặc định (không đen).
/// Tệp hỏng: lớp đó trống, `SourceHealth` báo, phần còn lại chạy tiếp.
final class GeneratedBackgroundPool: @unchecked Sendable {
    /// Cỡ texture lớn nhất: nội dung mềm, không cần 4K.
    static let maxSize = (width: 1280, height: 720)
    /// Nhịp vẽ lại tối đa.
    static let redrawInterval: CFTimeInterval = 1.0 / 30.0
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
        var texture: (any MTLTexture)?
        var drawnKey: DrawKey?
        var lastDraw: CFTimeInterval = 0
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

    /// Nền đã sẵn chưa. Đang đọc tệp vẫn tính là sẵn (vẽ bằng thông số mặc định), để lớp không chờ.
    func availability(of media: MediaID) -> VideoAvailability {
        guard pipeline != nil else { return .failed }
        let now = CACurrentMediaTime()
        let (spec, isNew): (Spec, Bool) = entries.withLockUnchecked { entries in
            if let entry = entries[media] {
                entry.lastUse = now
                return (entry.spec, false)
            }
            entries[media] = Entry(now: now)
            return (.loading, true)
        }
        if isNew { load(media) }
        if case .failed = spec { return .failed }
        return .ready
    }

    /// Khung hiện tại của nền trong `video`, vẽ lại khi đã quá nhịp hoặc thông số đổi.
    func frame(of video: VideoRef, at hostTime: Double) -> VideoFrame? {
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
        let key = DrawKey(background: background, time: Self.shaderTime(background, video: video))
        let (texture, needsDraw): ((any MTLTexture)?, Bool) = entries.withLockUnchecked { _ in
            if entry.texture == nil { entry.texture = makeTexture() }
            let due = now - entry.lastDraw >= Self.redrawInterval
            let changed = entry.drawnKey?.background != key.background
            let moved = entry.drawnKey?.time != key.time
            let draw = entry.drawnKey == nil || changed || (moved && due)
            if draw {
                entry.drawnKey = key
                entry.lastDraw = now
            }
            return (entry.texture, draw)
        }
        guard let texture else { return nil }
        if needsDraw { draw(key, into: texture, pipeline: pipeline) }
        sweep(now: now)
        return VideoFrame(texture: texture, retain: nil)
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

    /// Thời gian đưa vào shader: tạm dừng thì đứng ở vị trí tạm dừng; tốc độ 0 thì đứng ở `stillTime`.
    static func shaderTime(_ background: GeneratedBackground, video: VideoRef, now: Date = Date()) -> Double {
        if background.isStill { return stillTime }
        let elapsed = video.pausedAt ?? now.timeIntervalSince(video.startedAt)
        let time = background.shaderTime(elapsed: elapsed)
        // Lượng tử hoá theo nhịp vẽ để so sánh "đã đổi chưa" không vẽ thừa.
        return (time * 30).rounded() / 30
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

    private func draw(_ key: DrawKey, into texture: any MTLTexture, pipeline: any MTLRenderPipelineState) {
        guard let buffer = gpu.commandQueue.makeCommandBuffer() else { return }
        buffer.label = "Nền chuyển động"
        Self.encode(key.background, time: key.time, into: texture, pipeline: pipeline, buffer: buffer)
        // Cùng hàng lệnh với vòng vẽ: lệnh vẽ đầu ra gửi sau sẽ chạy sau lệnh này.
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
            fail(media, reason: "Không tìm thấy tệp Nền chuyển động")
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
                    self.fail(media, reason: "Tệp Nền chuyển động hỏng")
                }
            case .failure:
                self.fail(media, reason: "Không đọc được tệp Nền chuyển động")
            }
        }
    }

    private func fail(_ media: MediaID, reason: String) {
        entries.withLockUnchecked { $0[media]?.spec = .failed(reason) }
        logger.error("\(reason, privacy: .public): \(media.rawValue, privacy: .private)")
        health?.report(.videoFailed(media), message: reason)
    }
}
