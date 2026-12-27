import CoreGraphics
import CoreModel
import Foundation
import Metal
import simd

/// Tham số gửi cho shader `Compose.metal`. Bố cục phải khớp struct `QuadParams` trong shader.
struct QuadParams {
    var rect: SIMD4<Float>
    var uvRect: SIMD4<Float>
    var target: SIMD2<Float>
    var opacity: Float
    var mixT: Float
}

/// Mặt nạ bo góc của một lớp. Bố cục phải khớp struct `MaskParams` trong shader (32 byte).
/// Nâng tông khung video HLG sau khi AVFoundation chuyển về Rec.709 (dò lỗi 25/12, M10). Bản Swift của `hlg_lift`
/// trong shader, để test đối chiếu số; hằng số phải khớp. Chỉ áp cho video HLG (``VideoPlayerPool/isHLG(_:)``).
enum HLGLift {
    static let gain = 2.2
    static let knee = 0.5

    /// `value`: giá trị kênh đã mã hoá 0...1 (như BGRA đọc từ AVFoundation).
    static func apply(_ value: Double) -> Double {
        let a = (gain - 1) / (1 - knee)
        let x = pow(max(value, 0), 2.4) * gain
        let y: Double
        if x > knee {
            let t = (x - knee) / (gain - knee)
            y = knee + (1 - knee) * t * (a + 1) / (t * a + 1)
        } else {
            y = x
        }
        return pow(min(max(y, 0), 1), 1 / 2.4)
    }
}

public struct MaskParams: Sendable {
    var rect: SIMD4<Float>
    var radius: Float
    var opacity: Float
    /// 1: khung video HLG, shader nâng tông theo ``HLGLift`` (dò lỗi 25/12, M10). 0: không đổi điểm ảnh nào.
    var lift: Float = 0
    var pad: Float = 0
    /// Độ sáng, tương phản, bão hoà, cờ bật (1) của chỉnh màu.
    var adjust = SIMD4<Float>(0, 1, 1, 0)

    /// `rect`: vùng của lớp theo điểm ảnh của drawable. `adjust` (độ sáng -1...1, tương phản, bão hoà) khác `nil`
    /// thì shader chỉnh màu từng điểm ảnh: vài phép tính, không thêm lượt vẽ.
    public init(rect: CGRect, radius: Double, opacity: Double, adjust: SIMD3<Float>? = nil) {
        self.rect = SIMD4(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
        self.radius = Float(radius)
        self.opacity = Float(opacity)
        if let adjust {
            self.adjust = SIMD4(adjust, 1)
        }
    }
}

/// Tách nền người (TV.5). Bố cục phải khớp struct `MatteParams` trong shader (16 byte).
struct MatteParams {
    var strength: Float
    var lo: Float
    var hi: Float
    var pad: Float = 0
}

/// Khoá màu (TV.7). Bố cục phải khớp struct `ChromaParams` trong shader (32 byte).
struct ChromaParams {
    var keyCb: Float
    var keyCr: Float
    var lower: Float
    var upper: Float
    var spill: Float
    var dominant: Int32
    var pad = SIMD2<Float>.zero

    init(_ parameters: ChromaKey.Parameters) {
        keyCb = parameters.keyCb
        keyCr = parameters.keyCr
        lower = parameters.lower
        // Viền mềm không bao giờ bằng 0 (shader chia cho `upper - lower`).
        upper = max(parameters.upper, parameters.lower + Float(ChromaKey.minimumSoftness))
        spill = parameters.spill
        dominant = min(max(parameters.dominantChannel, 0), 2)
    }
}

/// Chỉnh hình nguồn vào (N3a.2): ba hàng của ma trận màu 3x4. Bố cục phải khớp struct `SourceParams` trong shader
/// (48 byte).
struct SourceParams: Equatable {
    var r0: SIMD4<Float>
    var r1: SIMD4<Float>
    var r2: SIMD4<Float>

    init(_ matrix: ColorMatrix3x4) {
        // Dựng lại để chắc đủ 12 số (mảng `values` sửa được từ ngoài).
        let v = ColorMatrix3x4(values: matrix.values).values.map { Float($0) }
        r0 = SIMD4(v[0], v[1], v[2], v[3])
        r1 = SIMD4(v[4], v[5], v[6], v[7])
        r2 = SIMD4(v[8], v[9], v[10], v[11])
    }
}

/// Kéo góc và mặt nạ của một màn đầu ra (N8.2). Bố cục phải khớp struct `WarpParams` trong shader (208 byte).
struct WarpParams {
    typealias Blocks = (
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>
    )
    var h0: SIMD4<Float>
    var h1: SIMD4<Float>
    var h2: SIMD4<Float>
    var edges: SIMD4<Float>
    var feather: Float
    var blockCount: Int32
    var pad: SIMD2<Float> = .zero
    var blocks: Blocks

    /// Tham số cho `warp`, hoặc `nil` khi không cần lượt vẽ thêm (tắt, bốn góc mặc định, không che) hay ma trận suy
    /// biến (không bao giờ xảy ra sau `repaired()`, nhưng nếu có thì vẽ thẳng thay vì màn đen).
    init?(_ warp: OutputWarp) {
        guard !warp.isIdentity else { return nil }
        let fixed = warp.repaired()
        guard let inverse = fixed.homography.inverted else { return nil }
        let v = inverse.values.map { Float($0) }
        h0 = SIMD4(v[0], v[1], v[2], 0)
        h1 = SIMD4(v[3], v[4], v[5], 0)
        h2 = SIMD4(v[6], v[7], v[8], 0)
        let e = fixed.edgeMask
        edges = SIMD4(Float(e.top), Float(e.right), Float(e.bottom), Float(e.left))
        feather = Float(fixed.feather)
        var list = fixed.blocks.prefix(8).map { SIMD4(Float($0.x), Float($0.y), Float($0.width), Float($0.height)) }
        blockCount = Int32(list.count)
        while list.count < 8 { list.append(.zero) }
        blocks = (list[0], list[1], list[2], list[3], list[4], list[5], list[6], list[7])
    }
}

/// Hình bo góc cho viền, bóng. Bố cục phải khớp struct `ShapeParams` trong shader (48 byte).
struct ShapeParams {
    var rect: SIMD4<Float>
    var color: SIMD4<Float>
    var radius: Float
    var stroke: Float
    var softness: Float
    var pad: Float = 0
}

/// Cách đặt nội dung vào khung.
public enum QuadFit: Sendable, Equatable {
    /// Giãn cho vừa khung, có thể méo.
    case stretch
    /// Phủ kín khung, cắt phần thừa, giữ tỉ lệ.
    case fill
}

/// Ánh xạ khung vẽ logic (ví dụ 1920x1080) vào kích thước drawable thật, vừa khít, căn giữa.
public struct CanvasLayout: Sendable, Equatable {
    public let canvasSize: CGSize
    public let targetSize: CGSize
    public let scale: CGFloat
    public let offset: CGPoint

    /// Cạnh lớn nhất (điểm ảnh) của một texture dựng ra: giới hạn của Metal trên Apple Silicon.
    public static let maxPixels = 16_384

    public init(canvasSize: CGSize, targetSize: CGSize) {
        // Tệp hỏng có khung vẽ 0 hay số lạ: coi khung vẽ bằng đích thay vì chia cho 0 rồi văng trên luồng vẽ khi đổi
        // vô cực sang `Int` (dò lỗi 25/12, M9).
        let usable =
            canvasSize.width.isFinite && canvasSize.height.isFinite && canvasSize.width > 0 && canvasSize.height > 0
        let canvasSize = usable ? canvasSize : targetSize
        self.canvasSize = canvasSize
        self.targetSize = targetSize
        let raw = min(targetSize.width / canvasSize.width, targetSize.height / canvasSize.height)
        let scale = raw.isFinite && raw > 0 ? raw : 1
        self.scale = scale
        self.offset = CGPoint(
            x: (targetSize.width - canvasSize.width * scale) / 2,
            y: (targetSize.height - canvasSize.height * scale) / 2
        )
    }

    /// Đổi một hình chữ nhật trên khung vẽ logic thành điểm ảnh của drawable.
    public func pixelRect(_ rect: CGRect) -> CGRect {
        CGRect(
            x: offset.x + rect.origin.x * scale,
            y: offset.y + rect.origin.y * scale,
            width: rect.width * scale,
            height: rect.height * scale
        )
    }

    /// Kích thước điểm ảnh (làm tròn) của một hình chữ nhật trên khung vẽ, dùng để dựng chữ đúng độ nét.
    public func pixelSize(_ size: CGSize) -> (width: Int, height: Int) {
        (Self.pixels(size.width * scale), Self.pixels(size.height * scale))
    }

    /// Số điểm ảnh của một cạnh: kẹp trong 1 đến ``maxPixels``, số lạ (NaN, vô cực) không làm văng.
    public static func pixels(_ value: CGFloat) -> Int {
        max(1, min(maxPixels, Int(saturating: Double(value.rounded()))))
    }
}

/// Vùng cần lấy trong texture để `fill` một khung mà vẫn giữ tỉ lệ.
public func fillUVRect(textureSize: CGSize, frameSize: CGSize) -> CGRect {
    guard textureSize.width > 0, textureSize.height > 0, frameSize.width > 0, frameSize.height > 0 else {
        return CGRect(x: 0, y: 0, width: 1, height: 1)
    }
    let scale = max(frameSize.width / textureSize.width, frameSize.height / textureSize.height)
    let width = frameSize.width / (textureSize.width * scale)
    let height = frameSize.height / (textureSize.height * scale)
    return CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
}

/// Các pipeline của `Compose.metal`: vẽ một texture, hoà tan hai texture, vẽ có mặt nạ bo góc, vẽ viền và bóng.
public final class Compositor: @unchecked Sendable {
    let quadPipeline: any MTLRenderPipelineState
    let dissolvePipeline: any MTLRenderPipelineState
    let maskedPipeline: any MTLRenderPipelineState
    let shapePipeline: any MTLRenderPipelineState
    let mattePipeline: any MTLRenderPipelineState
    let sourcePipeline: any MTLRenderPipelineState
    let sourceMattePipeline: any MTLRenderPipelineState
    /// Khoá màu (TV.7). `nil` khi shader không dựng được trên máy này: nguồn vẽ nguyên khung, không sập.
    let sourceChromaPipeline: (any MTLRenderPipelineState)?
    let warpPipeline: any MTLRenderPipelineState

    public init(gpu: GPUContext, pixelFormat: MTLPixelFormat = .bgra8Unorm) throws {
        quadPipeline = try Self.makePipeline(
            gpu: gpu,
            fragment: "quad_fragment",
            pixelFormat: pixelFormat
        )
        dissolvePipeline = try Self.makePipeline(
            gpu: gpu,
            fragment: "dissolve_fragment",
            pixelFormat: pixelFormat
        )
        maskedPipeline = try Self.makePipeline(gpu: gpu, fragment: "masked_fragment", pixelFormat: pixelFormat)
        shapePipeline = try Self.makePipeline(gpu: gpu, fragment: "shape_fragment", pixelFormat: pixelFormat)
        mattePipeline = try Self.makePipeline(gpu: gpu, fragment: "matte_fragment", pixelFormat: pixelFormat)
        sourcePipeline = try Self.makePipeline(gpu: gpu, fragment: "source_fragment", pixelFormat: pixelFormat)
        sourceMattePipeline = try Self.makePipeline(
            gpu: gpu, fragment: "source_matte_fragment", pixelFormat: pixelFormat)
        sourceChromaPipeline = try? Self.makePipeline(
            gpu: gpu, fragment: "source_chroma_fragment", pixelFormat: pixelFormat)
        warpPipeline = try Self.makePipeline(gpu: gpu, fragment: "warp_fragment", pixelFormat: pixelFormat)
    }

    private static func makePipeline(
        gpu: GPUContext,
        fragment: String,
        pixelFormat: MTLPixelFormat
    ) throws -> any MTLRenderPipelineState {
        guard let vertexFunction = gpu.library.makeFunction(name: "quad_vertex"),
            let fragmentFunction = gpu.library.makeFunction(name: fragment)
        else {
            throw RenderEngineError.pipelineUnavailable(fragment)
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = fragment
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        let attachment = descriptor.colorAttachments[0]
        attachment?.pixelFormat = pixelFormat
        // Màu đã nhân sẵn alpha: nguồn * 1 + đích * (1 - alpha nguồn).
        attachment?.isBlendingEnabled = true
        attachment?.rgbBlendOperation = .add
        attachment?.alphaBlendOperation = .add
        attachment?.sourceRGBBlendFactor = .one
        attachment?.sourceAlphaBlendFactor = .one
        attachment?.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        do {
            return try gpu.device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            throw RenderEngineError.pipelineUnavailable("\(fragment): \(error)")
        }
    }

    /// Vẽ một texture vào `rect` (điểm ảnh của drawable).
    public func drawQuad(
        _ encoder: any MTLRenderCommandEncoder,
        texture: any MTLTexture,
        rect: CGRect,
        targetSize: CGSize,
        fit: QuadFit = .stretch,
        opacity: Float = 1,
        mask: MaskParams? = nil
    ) {
        var params = Self.params(
            textureSize: CGSize(width: texture.width, height: texture.height),
            rect: rect,
            targetSize: targetSize,
            fit: fit,
            opacity: opacity,
            mixT: 0
        )
        if var mask {
            encoder.setRenderPipelineState(maskedPipeline)
            encoder.setFragmentBytes(&mask, length: MemoryLayout<MaskParams>.stride, index: 1)
        } else {
            encoder.setRenderPipelineState(quadPipeline)
        }
        encoder.setVertexBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// Vẽ phần `uv` (toạ độ 0...1 của texture) vào `rect` (TE.1: dải dòng chữ, lát Quét sáng). Không mặt nạ.
    func drawQuad(
        _ encoder: any MTLRenderCommandEncoder, texture: any MTLTexture, uv: CGRect, rect: CGRect, targetSize: CGSize,
        opacity: Float
    ) {
        var params = Self.params(
            textureSize: CGSize(width: texture.width, height: texture.height), rect: rect, targetSize: targetSize,
            fit: .stretch, opacity: opacity, mixT: 0)
        params.uvRect = SIMD4(Float(uv.minX), Float(uv.minY), Float(uv.width), Float(uv.height))
        encoder.setRenderPipelineState(quadPipeline)
        encoder.setVertexBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// Vẽ khung camera `texture` nhân với mặt nạ người `matte` (TV.5): như ``drawQuad(_:texture:rect:targetSize:fit:opacity:mask:)``
    /// kiểu `.stretch`; mặt nạ phủ đúng cả texture nên dùng chung toạ độ uv. `mask` (bo góc, chỉnh màu của lớp) vẫn áp.
    func drawMatted(
        _ encoder: any MTLRenderCommandEncoder, texture: any MTLTexture, matte: InputMatte, rect: CGRect,
        targetSize: CGSize, mask: MaskParams?
    ) {
        var params = Self.params(
            textureSize: CGSize(width: texture.width, height: texture.height), rect: rect, targetSize: targetSize,
            fit: .stretch, opacity: 1, mixT: 0)
        let everywhere = CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6)
        var layerMask = mask ?? MaskParams(rect: everywhere, radius: 0, opacity: 1)
        var matteParams = MatteParams(strength: matte.strength, lo: matte.edge.lo, hi: matte.edge.hi)
        encoder.setRenderPipelineState(mattePipeline)
        encoder.setVertexBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&layerMask, length: MemoryLayout<MaskParams>.stride, index: 1)
        encoder.setFragmentBytes(&matteParams, length: MemoryLayout<MatteParams>.stride, index: 2)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentTexture(matte.texture, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// Vẽ khung nguồn vào có Chỉnh hình nguồn (N3a.2): như ``drawMatted(_:texture:matte:rect:targetSize:mask:)`` hoặc
    /// vẽ thường kiểu `.stretch`, thêm ma trận màu và xoay 180 độ (đảo toạ độ uv, mặt nạ người xoay theo). Không thêm
    /// lượt vẽ nào.
    func drawSource(
        _ encoder: any MTLRenderCommandEncoder, texture: any MTLTexture, adjust: SourceAdjust, matte: InputMatte?,
        rect: CGRect, targetSize: CGSize, mask: MaskParams?
    ) {
        drawSource(
            encoder, texture: texture, matrix: adjust.colorMatrix, rotate180: adjust.rotate180, matte: matte,
            rect: rect, targetSize: targetSize, mask: mask)
    }

    /// Như trên với ma trận màu cho sẵn: phông camera mờ (TV.6) dùng ma trận đã nhân hệ số làm tối.
    func drawSource(
        _ encoder: any MTLRenderCommandEncoder, texture: any MTLTexture, matrix: ColorMatrix3x4, rotate180: Bool,
        matte: InputMatte?, rect: CGRect, targetSize: CGSize, mask: MaskParams?
    ) {
        var params = Self.params(
            textureSize: CGSize(width: texture.width, height: texture.height), rect: rect, targetSize: targetSize,
            fit: .stretch, opacity: 1, mixT: 0)
        if rotate180 { params.uvRect = Self.rotated180(params.uvRect) }
        let everywhere = CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6)
        var layerMask = mask ?? MaskParams(rect: everywhere, radius: 0, opacity: 1)
        var source = SourceParams(matrix)
        encoder.setVertexBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&layerMask, length: MemoryLayout<MaskParams>.stride, index: 1)
        encoder.setFragmentBytes(&source, length: MemoryLayout<SourceParams>.stride, index: 3)
        encoder.setFragmentTexture(texture, index: 0)
        if let matte {
            var matteParams = MatteParams(strength: matte.strength, lo: matte.edge.lo, hi: matte.edge.hi)
            encoder.setRenderPipelineState(sourceMattePipeline)
            encoder.setFragmentBytes(&matteParams, length: MemoryLayout<MatteParams>.stride, index: 2)
            encoder.setFragmentTexture(matte.texture, index: 1)
        } else {
            encoder.setRenderPipelineState(sourcePipeline)
        }
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// Vẽ khung nguồn vào có Khoá màu (TV.7): như ``drawSource(_:texture:matrix:rotate180:matte:rect:targetSize:mask:)``
    /// không mặt nạ người, tính độ trong suốt từ màu gốc của khung ngay trong shader. Trả `false` khi máy không có
    /// shader khoá màu (người gọi vẽ nguyên khung).
    @discardableResult
    func drawChroma(
        _ encoder: any MTLRenderCommandEncoder, texture: any MTLTexture, matrix: ColorMatrix3x4, rotate180: Bool,
        chroma: ChromaKey.Parameters, rect: CGRect, targetSize: CGSize, mask: MaskParams?
    ) -> Bool {
        guard let pipeline = sourceChromaPipeline else { return false }
        var params = Self.params(
            textureSize: CGSize(width: texture.width, height: texture.height), rect: rect, targetSize: targetSize,
            fit: .stretch, opacity: 1, mixT: 0)
        if rotate180 { params.uvRect = Self.rotated180(params.uvRect) }
        let everywhere = CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6)
        var layerMask = mask ?? MaskParams(rect: everywhere, radius: 0, opacity: 1)
        var source = SourceParams(matrix)
        var key = ChromaParams(chroma)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&layerMask, length: MemoryLayout<MaskParams>.stride, index: 1)
        encoder.setFragmentBytes(&source, length: MemoryLayout<SourceParams>.stride, index: 3)
        encoder.setFragmentBytes(&key, length: MemoryLayout<ChromaParams>.stride, index: 4)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        return true
    }

    /// Lượt kéo góc (N8.2): vẽ `texture` (cảnh đã trộn, cỡ màn) phủ cả `target` qua ma trận chiếu và mặt nạ. Xoá
    /// đích thành đen trước; phần ngoài tứ giác là đen.
    func encodeWarp(
        into commandBuffer: any MTLCommandBuffer, from texture: any MTLTexture, to target: any MTLTexture,
        params: WarpParams
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "Warp"
        let size = CGSize(width: target.width, height: target.height)
        var quad = Self.params(
            textureSize: size, rect: CGRect(origin: .zero, size: size), targetSize: size, fit: .stretch, opacity: 1,
            mixT: 0)
        var warp = params
        encoder.setRenderPipelineState(warpPipeline)
        encoder.setVertexBytes(&quad, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&warp, length: MemoryLayout<WarpParams>.stride, index: 1)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    /// Vùng uv lấy ngược cả hai chiều: góc trên trái của ô lấy góc dưới phải của texture.
    static func rotated180(_ uv: SIMD4<Float>) -> SIMD4<Float> {
        SIMD4(uv.x + uv.z, uv.y + uv.w, -uv.z, -uv.w)
    }

    /// Vẽ hình bo góc `shape` (viền hoặc bóng); quad phủ `bounds` (điểm ảnh của drawable), đủ chứa mép nhoè.
    func drawShape(
        _ encoder: any MTLRenderCommandEncoder, shape: ShapeParams, bounds: CGRect, targetSize: CGSize
    ) {
        var params = QuadParams(
            rect: SIMD4(Float(bounds.minX), Float(bounds.minY), Float(bounds.width), Float(bounds.height)),
            uvRect: SIMD4(0, 0, 1, 1),
            target: SIMD2(Float(targetSize.width), Float(targetSize.height)),
            opacity: 1,
            mixT: 0
        )
        var shape = shape
        encoder.setRenderPipelineState(shapePipeline)
        encoder.setVertexBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&shape, length: MemoryLayout<ShapeParams>.stride, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// Hoà tan từ `from` sang `to` theo `t` (0 là toàn cảnh cũ, 1 là toàn cảnh mới).
    /// Hai texture phải cùng kích thước khung.
    public func drawDissolve(
        _ encoder: any MTLRenderCommandEncoder,
        from: any MTLTexture,
        to: any MTLTexture,
        t: Float,
        rect: CGRect,
        targetSize: CGSize,
        opacity: Float = 1
    ) {
        var params = Self.params(
            textureSize: CGSize(width: to.width, height: to.height),
            rect: rect,
            targetSize: targetSize,
            fit: .stretch,
            opacity: opacity,
            mixT: t
        )
        encoder.setRenderPipelineState(dissolvePipeline)
        encoder.setVertexBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
        encoder.setFragmentTexture(from, index: 0)
        encoder.setFragmentTexture(to, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    static func params(
        textureSize: CGSize,
        rect: CGRect,
        targetSize: CGSize,
        fit: QuadFit,
        opacity: Float,
        mixT: Float
    ) -> QuadParams {
        let uv: CGRect
        switch fit {
        case .stretch:
            uv = CGRect(x: 0, y: 0, width: 1, height: 1)
        case .fill:
            uv = fillUVRect(textureSize: textureSize, frameSize: rect.size)
        }
        return QuadParams(
            rect: SIMD4(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height)),
            uvRect: SIMD4(Float(uv.minX), Float(uv.minY), Float(uv.width), Float(uv.height)),
            target: SIMD2(Float(targetSize.width), Float(targetSize.height)),
            opacity: opacity,
            mixT: mixT
        )
    }
}
