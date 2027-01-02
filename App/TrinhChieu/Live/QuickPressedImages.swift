import CoreGraphics
import CoreImage
import CoreModel
import Foundation
import Observation
import SwiftUI
import os

/// Ảnh "Ép tối" của ô Bảng bấm nhanh (Phuoc chọn hướng 1 ngày 2027-01-02, mẫu `so-dap-moi`): ảnh thu nhỏ của media
/// được làm dịu hoa văn (mờ nhẹ) rồi ép về dải tối giữ sắc bằng bảng màu 3D của ``QuickPressedTone``; số phím lấy màu
/// sáng ngả theo sắc chủ đạo của hình.
///
/// Làm một lần cho mỗi ảnh thu nhỏ, ở nền, có thời hạn như ảnh thu nhỏ; lúc chiếu không tốn gì. Ảnh nào hỏng hay quá
/// hạn thì ô giữ ảnh gốc phủ tối (``fallbackDim``), không ảnh hưởng ô khác hay đầu ra. Giữ tối đa ``capacity`` ảnh.
@MainActor @Observable final class QuickPressedImages {
    static let shared = QuickPressedImages()
    static let capacity = 120
    /// Chưa có ảnh ép tối thì phủ đen chừng này lên ảnh gốc, để số vẫn đọc được và không chớp sáng.
    static let fallbackDim = 0.6
    /// Độ mờ (điểm ảnh của ảnh thu nhỏ 320 px) làm dịu hoa văn trước khi ép.
    nonisolated static let blurSigma: Double = 2
    nonisolated static let cubeSize = 32

    /// Kết quả ép một ảnh: ảnh đã ép, sắc chủ đạo, điểm sáng nhất. Một tên cho cả `press` và `finish`, để đổi hình dạng
    /// thì trình biên dịch bắt cả hai (CI-85).
    typealias Made = (image: CGImage, dominant: QuickPressedTone.RGB, brightest: QuickPressedTone.RGB)

    struct Pressed {
        let source: CGImage
        let image: CGImage
        /// Sắc chủ đạo và điểm sáng nhất (màu gốc) của hình, để dựng mặt số (``QuickPressedTone/face``).
        let dominant: QuickPressedTone.RGB
        let brightest: QuickPressedTone.RGB
    }

    /// Tăng mỗi khi có ảnh mới, để ô vẽ lại.
    private(set) var revision = 0
    @ObservationIgnored private var entries: [MediaID: Pressed] = [:]
    @ObservationIgnored private var order: [MediaID] = []
    @ObservationIgnored private var working: [MediaID: CGImage] = [:]
    @ObservationIgnored private let logger = Logger(.media, "QuickPressed")

    /// Ảnh ép tối của `source` (ảnh thu nhỏ hiện có của `id`). Chưa có thì xếp việc tạo và trả `nil`.
    func pressed(_ id: MediaID, source: CGImage) -> Pressed? {
        let _ = revision
        if let entry = entries[id], entry.source === source { return entry }
        start(id, source: source)
        return nil
    }

    private func start(_ id: MediaID, source: CGImage) {
        guard working[id] !== source else { return }
        working[id] = source
        Task { [weak self] in
            let made = await MediaThumbnails.withDeadline { Self.press(source) }
            self?.finish(id, source: source, made: made ?? nil)
        }
    }

    private func finish(_ id: MediaID, source: CGImage, made: Made?) {
        guard working[id] === source else { return }
        working[id] = nil
        guard let made else {
            logger.info("Không ép tối được ảnh ô bấm nhanh \(id.rawValue, privacy: .public)")
            return
        }
        if entries[id] == nil { order.append(id) }
        entries[id] = Pressed(source: source, image: made.image, dominant: made.dominant, brightest: made.brightest)
        if order.count > Self.capacity {
            entries[order.removeFirst()] = nil
        }
        revision &+= 1
    }

    // MARK: - Màu phẳng

    /// Nền ép tối của một màu phẳng (ô có màu riêng, ô biểu tượng).
    static func tone(_ rgb: QuickPressedTone.RGB) -> Color {
        color(QuickPressedTone.tone(rgb))
    }

    /// Mặt số phím (đỉnh, đáy) trên hình có sắc chủ đạo `dominant` và điểm sáng nhất `brightest`; màu phẳng thì hai
    /// giá trị là một.
    static func face(
        dominant: QuickPressedTone.RGB, brightest: QuickPressedTone.RGB, maxDarkening: Double
    ) -> (top: Color, bottom: Color) {
        let face = QuickPressedTone.face(dominant: dominant, brightest: brightest, maxDarkening: maxDarkening)
        return (color(face.top), color(face.bottom))
    }

    /// Mặt số khi chưa biết hình (ảnh đang ép): tính như hình trắng, an toàn cho mọi hình.
    static func neutralFace(maxDarkening: Double) -> (top: Color, bottom: Color) {
        face(dominant: (0.5, 0.5, 0.5), brightest: (1, 1, 1), maxDarkening: maxDarkening)
    }

    static func color(_ rgb: QuickPressedTone.RGB) -> Color {
        Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
    }

    // MARK: - Core Image (ngoài luồng chính)

    /// `nonisolated(unsafe)`: `CIContext` không đánh dấu Sendable nhưng Apple ghi là an toàn dùng từ nhiều luồng; ép tối
    /// chạy ngoài luồng chính (CI-87).
    nonisolated(unsafe) private static let context = CIContext(options: [
        .workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false,
    ])
    nonisolated private static let cube: Data = {
        QuickPressedTone.cube(size: cubeSize).withUnsafeBufferPointer { Data(buffer: $0) }
    }()

    /// Ảnh ép tối, sắc chủ đạo và điểm sáng nhất. Ảnh có vùng trong suốt được đặt lên nền tối trước (PNG lớp phủ).
    nonisolated static func press(
        _ source: CGImage
    ) -> Made? {
        guard source.width > 0, source.height > 0, !Task.isCancelled else { return nil }
        let input = CIImage(cgImage: source, options: [.colorSpace: NSNull()])
        let extent = input.extent
        let desk = CIImage(color: CIColor(red: 0.04, green: 0.043, blue: 0.05)).cropped(to: extent)
        let flat = input.composited(over: desk)
        let softened = flat.clampedToExtent().applyingGaussianBlur(sigma: blurSigma).cropped(to: extent)
        guard let filter = CIFilter(name: "CIColorCube") else { return nil }
        filter.setValue(softened, forKey: kCIInputImageKey)
        filter.setValue(cubeSize, forKey: "inputCubeDimension")
        filter.setValue(cube, forKey: "inputCubeData")
        guard let output = filter.outputImage, let pressed = context.createCGImage(output, from: extent) else {
            return nil
        }
        let points = samples(source)
        return (pressed, QuickPressedTone.dominant(points), QuickPressedTone.brightest(points))
    }

    /// Điểm ảnh của ảnh thu về 16 × 16 (trên nền tối). Không vẽ được: một điểm trắng, để số tính theo ca khó nhất.
    nonisolated static func samples(_ source: CGImage) -> [QuickPressedTone.RGB] {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let ctx = CGContext(
                    data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            ctx.setFillColor(red: 0.04, green: 0.043, blue: 0.05, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            ctx.interpolationQuality = .medium
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [(1, 1, 1)] }
        // Tách từng kênh: biểu thức bộ ba trong closure làm trình biên dịch CI GitHub quá thời hạn suy kiểu (CI-88).
        var samples: [QuickPressedTone.RGB] = []
        samples.reserveCapacity(side * side)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let red: Double = Double(pixels[index]) / 255
            let green: Double = Double(pixels[index + 1]) / 255
            let blue: Double = Double(pixels[index + 2]) / 255
            samples.append((red: red, green: green, blue: blue))
        }
        return samples
    }
}

/// Hình của ô media đã ép tối; chưa có thì ảnh gốc phủ tối (không chớp sáng khi mới mở).
struct QuickPressedThumbnail: View {
    let info: MediaAssetInfo
    var isMissing = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let thumbs = environment.mediaThumbnails
        let _ = thumbs.revision
        if !isMissing, !info.isGeneratedBackground, let source = thumbs.image(for: info.id),
            let pressed = QuickPressedImages.shared.pressed(info.id, source: source)
        {
            Image(decorative: pressed.image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: (thumbs.hasAlpha(info.id) ?? false) ? .fit : .fill)
                .background(Palette.bgStage)
        } else {
            MediaThumbnailView(info: info, isMissing: isMissing, bare: true)
                .overlay(Color.black.opacity(QuickPressedImages.fallbackDim))
        }
    }
}
