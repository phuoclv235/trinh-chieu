import CoreGraphics
import CoreText
import CoreVideo
import Foundation

/// Khung chờ của camera ảo: nền than chì, một dòng "Hệ thống chưa phát hình" ở giữa. Vẽ một lần cho mỗi cỡ rồi
/// dùng lại, nên phần mềm họp không bao giờ thấy khung rác hay đen nhấp nháy khi ứng dụng tắt.
enum PlaceholderFrame {
    static func make(width: Int32, height: Int32) -> CVPixelBuffer? {
        guard let buffer = CameraDeviceSource.makeBuffer(width: width, height: height) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
            let context = CGContext(
                data: base, width: Int(width), height: Int(height),
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return buffer }
        let background = VirtualCameraIdentity.placeholderBackground
        context.setFillColor(red: background.red, green: background.green, blue: background.blue, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: Int(width), height: Int(height)))

        let fontSize = CGFloat(height) * 0.04
        let font =
            CTFontCreateUIFontForLanguage(.system, fontSize, "vi" as CFString)
            ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                CGColor(srgbRed: 0x8F / 255, green: 0x8E / 255, blue: 0x94 / 255, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: VirtualCameraIdentity.placeholderText, attributes: attributes))
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        context.textPosition = CGPoint(
            x: (CGFloat(width) - bounds.width) / 2 - bounds.minX,
            y: (CGFloat(height) - bounds.height) / 2 - bounds.minY)
        CTLineDraw(line, context)
        return buffer
    }
}
