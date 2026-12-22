import CoreModel
import Metal
import MetalPerformanceShaders
import os

/// Làm mờ một lớp (TB.3): lớp đã dựng ở cỡ thật trong texture phụ được thu nhỏ còn 1/``downsample`` mỗi chiều, làm
/// mờ Gaussian bằng MPS, rồi bộ trộn phóng lên khi vẽ (lấy mẫu tuyến tính). Chỉ chạy cho lớp có `blurRadius > 0`.
/// Texture dùng lại giữa các khung theo ô (`index`); máy không hỗ trợ MPS thì lớp vẽ không mờ, không lỗi.
///
/// Chỉ dùng trên một luồng (luồng vẽ của bộ trộn sở hữu nó).
final class LayerBlurrer {
    /// Thu nhỏ mỗi chiều trước khi làm mờ: ít điểm ảnh hơn 16 lần, mờ lớn vẫn mịn khi phóng lên.
    static let downsample = 4
    /// Số ô tối đa trong một khung: hai vùng mờ của một cảnh, nhân đôi khi hoà tan, cộng dự phòng.
    static let maximumSlots = 6

    private let device: any MTLDevice
    let isSupported: Bool
    private var sources: [Int: any MTLTexture] = [:]
    private var smalls: [Int: any MTLTexture] = [:]
    private var outputs: [Int: any MTLTexture] = [:]
    private var kernels: [Int: MPSImageGaussianBlur] = [:]
    private var scaler: MPSImageBilinearScale?
    private let logger = Logger(.render, "LayerBlurrer")

    init(device: any MTLDevice) {
        self.device = device
        isSupported = MPSSupportsMTLDevice(device)
    }

    /// Texture để dựng lớp ở cỡ thật cho ô `index`; `nil` khi vượt số ô hay không cấp được.
    func source(index: Int, width: Int, height: Int) -> (any MTLTexture)? {
        guard isSupported, index < Self.maximumSlots else { return nil }
        return texture(in: &sources, index: index, width: width, height: height, usage: [.renderTarget, .shaderRead])
    }

    /// Ghi lệnh thu nhỏ và làm mờ texture của ô `index`. `radius` là bán kính mờ theo điểm ảnh của đích.
    func blur(_ commandBuffer: any MTLCommandBuffer, index: Int, radius: Double) -> (any MTLTexture)? {
        guard isSupported, let source = sources[index] else { return nil }
        return blur(commandBuffer, texture: source, index: index, radius: radius)
    }

    /// Ô dành cho phông camera mờ (TV.6), sau các ô của lớp.
    static let maximumBackdrops = 2

    /// Làm mờ phông camera (TV.6): thu nhỏ thẳng khung camera `texture` (BGRA) vào ô phông `slot`, không cần lượt dựng
    /// lớp. `radius` theo điểm ảnh của `texture`.
    func blurBackdrop(
        _ commandBuffer: any MTLCommandBuffer, texture: any MTLTexture, slot: Int, radius: Double
    ) -> (any MTLTexture)? {
        guard isSupported, slot >= 0, slot < Self.maximumBackdrops else { return nil }
        return blur(commandBuffer, texture: texture, index: Self.maximumSlots + slot, radius: radius)
    }

    private func blur(
        _ commandBuffer: any MTLCommandBuffer, texture source: any MTLTexture, index: Int, radius: Double
    ) -> (any MTLTexture)? {
        let width = max(1, (source.width + Self.downsample - 1) / Self.downsample)
        let height = max(1, (source.height + Self.downsample - 1) / Self.downsample)
        let usage: MTLTextureUsage = [.shaderRead, .shaderWrite]
        guard
            let small = texture(in: &smalls, index: index, width: width, height: height, usage: usage),
            let output = texture(in: &outputs, index: index, width: width, height: height, usage: usage)
        else { return nil }
        let scaler = self.scaler ?? MPSImageBilinearScale(device: device)
        self.scaler = scaler
        scaler.encode(commandBuffer: commandBuffer, sourceTexture: source, destinationTexture: small)
        let sigma = radius.isFinite ? min(max(radius / Double(Self.downsample), 0.5), 64) : 0.5
        kernel(sigma: sigma).encode(commandBuffer: commandBuffer, sourceTexture: small, destinationTexture: output)
        return output
    }

    /// Nhân Gaussian theo sigma làm tròn 0,5; giữ tối đa 8 nhân.
    private func kernel(sigma: Double) -> MPSImageGaussianBlur {
        let key = Int((sigma * 2).rounded())
        if let existing = kernels[key] { return existing }
        if kernels.count >= 8 { kernels.removeAll() }
        let kernel = MPSImageGaussianBlur(device: device, sigma: Float(key) / 2)
        kernel.edgeMode = .clamp
        kernels[key] = kernel
        return kernel
    }

    private func texture(
        in pool: inout [Int: any MTLTexture], index: Int, width: Int, height: Int, usage: MTLTextureUsage
    ) -> (any MTLTexture)? {
        if let existing = pool[index], existing.width == width, existing.height == height { return existing }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = usage
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            logger.error("Không tạo được texture làm mờ \(width)x\(height)")
            return nil
        }
        texture.label = "Blur.\(index)"
        pool[index] = texture
        return texture
    }
}
