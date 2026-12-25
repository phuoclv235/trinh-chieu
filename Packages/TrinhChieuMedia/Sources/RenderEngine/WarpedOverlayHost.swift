import AppKit
import CoreModel
import QuartzCore

/// Lớp chứa lớp phủ Core Animation (phụ đề hiệu ứng) trên một cửa sổ đầu ra màn hình, biến đổi theo Kéo góc và mặt nạ
/// của màn đó (G1, `plans/CHECKLIST.md` mục 4.10): hình Metal bị kéo góc trong `RenderLoop`, lớp phủ do macOS ghép nên
/// phải chịu cùng phép chiếu phẳng và cùng mặt nạ, để chữ nằm đúng chỗ trên hình như ở ô xem trước.
///
/// Phép chiếu là `transform` của lớp (Core Animation tự chia phối cảnh), mặt nạ là ảnh xám nhỏ dựng một lần mỗi khi
/// kéo góc đổi, theo đúng `warp_mask` của shader (``OutputWarp/maskCoverage(x:y:)``). Không chạy mỗi khung. Lỗi nào
/// (cỡ hỏng, không dựng được ảnh mặt nạ) chỉ làm lớp phủ không bị che, không ảnh hưởng hình Metal.
@MainActor
final class WarpedOverlayHost {
    static let layerName = "trinhchieu.overlay-host"
    /// Bề rộng lớn nhất của ảnh mặt nạ (điểm ảnh). Mép mềm tối đa 5% khung nên 512 đủ mịn; ảnh được phóng tuyến tính.
    static let maskWidth = 512

    let layer = CALayer()
    private weak var host: CALayer?
    private var warp: OutputWarp?
    private var appliedSize: CGSize = .zero
    private var appliedWarp: OutputWarp?

    init(on host: CALayer) {
        self.host = host
        layer.name = Self.layerName
        layer.anchorPoint = .zero
        layer.position = .zero
        layer.zPosition = 100
        layer.masksToBounds = false
        host.addSublayer(layer)
        sync()
    }

    /// Đặt kéo góc của màn (`nil` hay bốn góc mặc định: lớp phủ đứng yên, không che).
    func setWarp(_ value: OutputWarp?) {
        warp = value.flatMap { $0.isIdentity ? nil : $0.repaired() }
        sync()
    }

    /// Khớp cỡ với lớp Metal (gọi mỗi lần lấy lớp chứa, và khi kéo góc đổi). Không đổi gì thì không làm gì.
    func sync() {
        guard let host else { return }
        let size = host.bounds.size
        guard size != appliedSize || warp != appliedWarp else { return }
        appliedSize = size
        appliedWarp = warp
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.contentsScale = host.contentsScale
        guard let warp, size.width > 1, size.height > 1 else {
            layer.transform = CATransform3DIdentity
            layer.mask = nil
            return
        }
        layer.transform = Self.transform(warp.layerProjection(width: size.width, height: size.height))
        layer.mask = Self.maskLayer(for: warp, size: size)
    }

    func remove() {
        layer.removeFromSuperlayer()
    }

    /// Ma trận chiếu 3x3 (vectơ cột) thành `CATransform3D` (vectơ hàng); z giữ nguyên, w theo hàng cuối.
    static func transform(_ matrix: Matrix3x3) -> CATransform3D {
        let p = matrix.values
        var t = CATransform3DIdentity
        t.m11 = p[0]
        t.m21 = p[1]
        t.m41 = p[2]
        t.m12 = p[3]
        t.m22 = p[4]
        t.m42 = p[5]
        t.m14 = p[6]
        t.m24 = p[7]
        t.m44 = p[8]
        return t
    }

    /// Ảnh mặt nạ (gốc trên trái, như khung), hoặc `nil` khi không che gì.
    static func maskLayer(for warp: OutputWarp, size: CGSize) -> CALayer? {
        guard warp.hasMask else { return nil }
        let width = maskWidth
        let height = max(1, Int((Double(width) * size.height / size.width).rounded()))
        // RGBA nhân sẵn alpha: mặt nạ Core Animation đọc kênh alpha.
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let coverage = warp.maskSampler()
        for row in 0..<height {
            let y = (Double(row) + 0.5) / Double(height)
            for column in 0..<width {
                let x = (Double(column) + 0.5) / Double(width)
                let value = UInt8((min(max(coverage(x, y), 0), 1) * 255).rounded())
                let index = (row * width + column) * 4
                pixels[index] = value
                pixels[index + 1] = value
                pixels[index + 2] = value
                pixels[index + 3] = value
            }
        }
        let image: CGImage? = pixels.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            return context.makeImage()
        }
        guard let image else { return nil }
        let mask = CALayer()
        mask.frame = CGRect(origin: .zero, size: size)
        mask.contents = image
        mask.contentsGravity = .resize
        mask.minificationFilter = .linear
        mask.magnificationFilter = .linear
        return mask
    }
}
