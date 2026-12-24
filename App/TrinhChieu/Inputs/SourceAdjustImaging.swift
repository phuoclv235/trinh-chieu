import CoreGraphics
import CoreImage
import CoreModel
import Foundation

/// Phần ảnh của hộp Chỉnh hình nguồn (N3a.3): vẽ khung thô với phép chỉnh giống bộ trộn, đổi điểm bấm trên ô xem
/// sang điểm trên khung thô, đọc màu trung bình quanh điểm đó cho "Lấy trắng".
///
/// Ô xem trong hộp không đi qua bộ trộn Metal: hộp áp đúng ``SourceAdjust/colorMatrix`` bằng Core Image trên giá trị
/// màu đã mã hoá sRGB (không đổi sang tuyến tính, như shader `source_fragment` đọc texture BGRA thường) nên màu khớp
/// với LED; LED và ô xem trước đầu ra vẫn đổi theo ngay vì hộp đẩy phép chỉnh vào bộ trộn mỗi lần kéo.
enum SourceAdjustImaging {
    /// Bối cảnh vẽ không đổi màu sang không gian tuyến tính (giống shader làm trên giá trị đã mã hoá).
    static func makeContext() -> CIContext {
        CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])
    }

    /// Khung thô `image` sau phép chỉnh `adjust` (màu rồi xoay 180°). `nil` khi Core Image không vẽ được.
    static func adjusted(_ image: CGImage, adjust: SourceAdjust?, context: CIContext) -> CGImage? {
        let value = adjust?.clamped() ?? .none
        guard !value.isNone else { return image }
        var output = CIImage(cgImage: image, options: [.colorSpace: NSNull()])
        if value.changesColor {
            let rows = value.colorMatrix.rows
            let filter = CIFilter(name: "CIColorMatrix")
            filter?.setValue(output, forKey: kCIInputImageKey)
            filter?.setValue(
                CIVector(x: CGFloat(rows[0][0]), y: CGFloat(rows[0][1]), z: CGFloat(rows[0][2]), w: 0),
                forKey: "inputRVector")
            filter?.setValue(
                CIVector(x: CGFloat(rows[1][0]), y: CGFloat(rows[1][1]), z: CGFloat(rows[1][2]), w: 0),
                forKey: "inputGVector")
            filter?.setValue(
                CIVector(x: CGFloat(rows[2][0]), y: CGFloat(rows[2][1]), z: CGFloat(rows[2][2]), w: 0),
                forKey: "inputBVector")
            filter?.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
            filter?.setValue(
                CIVector(x: CGFloat(rows[0][3]), y: CGFloat(rows[1][3]), z: CGFloat(rows[2][3]), w: 0),
                forKey: "inputBiasVector")
            guard let matrixed = filter?.outputImage else { return nil }
            output = matrixed.applyingFilter("CIColorClamp")
        }
        if value.rotate180 {
            output = output.oriented(.down)
        }
        let extent = output.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        return context.createCGImage(
            output, from: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// Điểm bấm `location` trên ô xem cỡ `viewSize` (ảnh cỡ `imageSize` vừa khít giữa ô) đổi sang toạ độ chuẩn hoá
    /// 0...1 trên khung **thô** (gốc trên trái). Ô đang hiện hình đã xoay 180° thì đảo lại. Bấm ra ngoài ảnh: `nil`.
    static func normalizedPoint(
        at location: CGPoint, viewSize: CGSize, imageSize: CGSize, rotated: Bool
    ) -> CGPoint? {
        guard viewSize.width > 0, viewSize.height > 0, imageSize.width > 0, imageSize.height > 0 else { return nil }
        let scale = min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let shown = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let origin = CGPoint(x: (viewSize.width - shown.width) / 2, y: (viewSize.height - shown.height) / 2)
        let u = (location.x - origin.x) / shown.width
        let v = (location.y - origin.y) / shown.height
        guard (0...1).contains(u), (0...1).contains(v) else { return nil }
        return rotated ? CGPoint(x: 1 - u, y: 1 - v) : CGPoint(x: u, y: v)
    }

    /// Màu trung bình ô vuông cạnh `2·radius + 1` điểm ảnh quanh điểm chuẩn hoá `point` của `image` (gốc trên trái).
    /// Đọc trung bình cho đỡ nhiễu hạt của camera. `nil` khi ảnh rỗng.
    static func averageColor(of image: CGImage, at point: CGPoint, radius: Int = 4) -> RGBA? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        let cx = min(max(Int(point.x * CGFloat(width)), 0), width - 1)
        let cy = min(max(Int(point.y * CGFloat(height)), 0), height - 1)
        let x0 = max(cx - radius, 0)
        let y0 = max(cy - radius, 0)
        let x1 = min(cx + radius, width - 1)
        let y1 = min(cy + radius, height - 1)
        let rect = CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
        guard let patch = image.cropping(to: rect) else { return nil }
        let w = patch.width
        let h = patch.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(patch, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        var sums = (0, 0, 0)
        let count = w * h
        for index in 0..<count {
            sums.0 += Int(bytes[index * 4])
            sums.1 += Int(bytes[index * 4 + 1])
            sums.2 += Int(bytes[index * 4 + 2])
        }
        return RGBA(
            red: UInt8(sums.0 / count), green: UInt8(sums.1 / count), blue: UInt8(sums.2 / count))
    }

    /// Khung thô `image` sau Khoá màu `key` (TV.7), tính trên CPU bằng đúng ``ChromaKey/apply(red:green:blue:)`` mà
    /// shader của bộ trộn làm theo, ở cỡ thu nhỏ (rộng tối đa `maxWidth`) cho nhẹ: 5 lần mỗi giây khi hộp mở. `mask`:
    /// trả mặt nạ đen trắng (trắng là giữ). Ảnh ra có alpha nhân sẵn, ô xem vẽ trên nền ca rô. `nil` khi ảnh rỗng.
    static func chromaKeyed(_ image: CGImage, key: ChromaKey, mask: Bool, maxWidth: Int = 480) -> CGImage? {
        let scale = min(1, Double(maxWidth) / Double(max(image.width, 1)))
        let width = max(Int((Double(image.width) * scale).rounded()), 1)
        let height = max(Int((Double(image.height) * scale).rounded()), 1)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let made = bytes.withUnsafeMutableBytes { buffer -> CGImage? in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let pixels = buffer.bindMemory(to: UInt8.self)
            for index in 0..<(width * height) {
                let base = index * 4
                let result = key.apply(
                    red: Double(pixels[base]) / 255, green: Double(pixels[base + 1]) / 255,
                    blue: Double(pixels[base + 2]) / 255)
                let alpha = result.alpha
                if mask {
                    let value = UInt8((alpha * 255).rounded())
                    pixels[base] = value
                    pixels[base + 1] = value
                    pixels[base + 2] = value
                    pixels[base + 3] = 255
                } else {
                    pixels[base] = UInt8((result.rgb[0] * alpha * 255).rounded())
                    pixels[base + 1] = UInt8((result.rgb[1] * alpha * 255).rounded())
                    pixels[base + 2] = UInt8((result.rgb[2] * alpha * 255).rounded())
                    pixels[base + 3] = UInt8((alpha * 255).rounded())
                }
            }
            return context.makeImage()
        }
        return made
    }

    /// Số trên thanh trượt kiểu Việt: dấu phẩy, dấu trừ thật; thang quanh 0 có dấu cộng, quanh 1 thì không.
    static func label(_ value: Double, signed: Bool) -> String {
        let rounded = (value * 100).rounded() / 100
        if signed, rounded == 0 { return "0" }
        let magnitude = String(format: "%.2f", abs(rounded)).replacingOccurrences(of: ".", with: ",")
        if signed { return (rounded > 0 ? "+" : "−") + magnitude }
        return (rounded < 0 ? "−" : "") + magnitude
    }
}
