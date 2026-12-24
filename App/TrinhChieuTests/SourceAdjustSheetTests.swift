import CoreGraphics
import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// Hộp Chỉnh hình nguồn (N3a.3): lưu phép chỉnh, chép phần màu, điểm bấm Lấy trắng, số trên thanh trượt.
@MainActor @Suite("Chỉnh hình nguồn")
struct SourceAdjustSheetTests {
    static let camera = InputSource(
        name: "Camera bục giảng",
        kind: .camera(CameraIdentity(uniqueID: "cam-a", modelID: "FX30", name: "Sony FX30")))
    static let hall = InputSource(
        name: "Camera toàn cảnh",
        kind: .camera(CameraIdentity(uniqueID: "cam-b", modelID: "UVC", name: "USB Camera")))

    private func controller() -> CaptureSourcesController {
        let controller = CaptureSourcesController()
        var list = InputSourceList()
        list.upsert(Self.camera)
        list.upsert(Self.hall)
        controller.replaceListForTesting(list)
        return controller
    }

    @Test("Lưu phép chỉnh vào nguồn; về mặc định thì bỏ trường, không ghi vào cài đặt")
    func commit() {
        let controller = controller()
        let warm = SourceAdjust(brightness: 0.12, temperature: 0.3)
        controller.commitAdjust(warm, for: Self.camera.id)
        #expect(controller.list[Self.camera.id]?.adjust == warm)
        controller.commitAdjust(.none, for: Self.camera.id)
        #expect(controller.list[Self.camera.id]?.adjust == nil)
        // Nguồn đã bị xoá: không làm gì, không sập.
        controller.commitAdjust(warm, for: InputSourceID("khong-co"))
        #expect(controller.list.sources.count == 2)
    }

    @Test("Chép chỉ phần màu, giữ Xoay 180° của nguồn đích")
    func copyColorOnly() {
        let controller = controller()
        var target = Self.hall
        target.adjust = SourceAdjust(rotate180: true)
        controller.replaceListForTesting(InputSourceList(sources: [Self.camera, target]))
        let source = SourceAdjust(rotate180: false, saturation: 0.9, temperature: -0.2)
        controller.copyAdjust(source, to: [Self.hall.id])
        let copied = controller.list[Self.hall.id]?.adjust
        #expect(copied?.rotate180 == true)
        #expect(copied?.saturation == 0.9)
        #expect(copied?.temperature == -0.2)
        #expect(SourceAdjustRequest.copyingColor(of: .none, onto: nil) == nil)
    }

    @Test("Điểm bấm trên ô xem đổi sang khung thô, kể cả khi ảnh có viền và đang xoay 180°")
    func pickPoint() {
        let view = CGSize(width: 400, height: 225)
        let image = CGSize(width: 1920, height: 1080)
        let center = SourceAdjustImaging.normalizedPoint(
            at: CGPoint(x: 200, y: 112.5), viewSize: view, imageSize: image, rotated: false)
        #expect(center.map { abs($0.x - 0.5) < 0.001 && abs($0.y - 0.5) < 0.001 } == true)
        let corner = SourceAdjustImaging.normalizedPoint(
            at: CGPoint(x: 40, y: 22.5), viewSize: view, imageSize: image, rotated: true)
        #expect(corner.map { abs($0.x - 0.9) < 0.001 && abs($0.y - 0.9) < 0.001 } == true)
        // Ảnh 4:3 trong ô 16:9: bấm vào viền đen hai bên thì không lấy.
        #expect(
            SourceAdjustImaging.normalizedPoint(
                at: CGPoint(x: 10, y: 100), viewSize: view, imageSize: CGSize(width: 640, height: 480),
                rotated: false) == nil)
        #expect(
            SourceAdjustImaging.normalizedPoint(
                at: .zero, viewSize: .zero, imageSize: image, rotated: false) == nil)
    }

    @Test("Đọc màu trung bình đúng vùng của ảnh; Lấy trắng trên mẫu ám vàng ra nhiệt màu lạnh hơn")
    func sampleColor() throws {
        let image = try #require(Self.twoTone())
        let left = try #require(SourceAdjustImaging.averageColor(of: image, at: CGPoint(x: 0.2, y: 0.5)))
        let right = try #require(SourceAdjustImaging.averageColor(of: image, at: CGPoint(x: 0.8, y: 0.5)))
        #expect(abs(Int(left.red) - 233) <= 1 && abs(Int(left.blue) - 212) <= 1)
        #expect(right.red < 30 && right.blue < 30)
        let balanced = SourceAdjust.whiteBalance(sample: left, keeping: .none)
        #expect(balanced.temperature < 0)
    }

    @Test("Số trên thanh trượt kiểu Việt")
    func labels() {
        #expect(SourceAdjustImaging.label(0.12, signed: true) == "+0,12")
        #expect(SourceAdjustImaging.label(-0.16, signed: true) == "−0,16")
        #expect(SourceAdjustImaging.label(0.001, signed: true) == "0")
        #expect(SourceAdjustImaging.label(1.08, signed: false) == "1,08")
    }

    @Test("Không chỉnh gì thì vẽ y nguyên khung thô")
    func identityImage() throws {
        let image = try #require(Self.twoTone())
        let context = SourceAdjustImaging.makeContext()
        #expect(SourceAdjustImaging.adjusted(image, adjust: nil, context: context) === image)
        let rotated = SourceAdjustImaging.adjusted(image, adjust: SourceAdjust(rotate180: true), context: context)
        #expect(rotated?.width == image.width)
    }

    @Test("Khoá màu: lưu nấc và giữ tham số khi đổi nấc; nguồn cửa sổ không có Tách người; chưa đụng thì không ghi")
    func commitMatte() {
        let controller = controller()
        var key = ChromaKey(similarity: 0.5)
        controller.commitMatte(.none, chroma: ChromaKey(), for: Self.camera.id)
        #expect(controller.list[Self.camera.id]?.chromaKey == nil)
        controller.commitMatte(.chroma, chroma: key, for: Self.camera.id)
        #expect(controller.list[Self.camera.id]?.matteMode == .chroma)
        controller.commitMatte(.person, chroma: key, for: Self.camera.id)
        #expect(controller.list[Self.camera.id]?.matteMode == .person)
        key.enabled = false
        #expect(controller.list[Self.camera.id]?.chromaKey == key)
        controller.commitMatte(.none, chroma: key, for: Self.camera.id)
        #expect(controller.list[Self.camera.id]?.matteMode == MatteMode.none)
        #expect(controller.list[Self.camera.id]?.allowsCutout == false)
    }

    @Test("Ô xem Khoá màu: phông xanh trong suốt, phần khác giữ; mặt nạ trắng là giữ")
    func chromaPreview() throws {
        let image = try #require(Self.greenAndRed())
        let keyed = try #require(SourceAdjustImaging.chromaKeyed(image, key: ChromaKey(), mask: false))
        let mask = try #require(SourceAdjustImaging.chromaKeyed(image, key: ChromaKey(), mask: true))
        let keyedLeft = try #require(Self.pixel(keyed, x: 4, y: 4))
        let keyedRight = try #require(Self.pixel(keyed, x: keyed.width - 4, y: 4))
        #expect(keyedLeft.alpha < 10)
        #expect(keyedRight.alpha > 245 && keyedRight.red > 200)
        let maskLeft = try #require(Self.pixel(mask, x: 4, y: 4))
        let maskRight = try #require(Self.pixel(mask, x: mask.width - 4, y: 4))
        #expect(maskLeft.red < 10 && maskRight.red > 245 && maskRight.alpha == 255)
        // Khung lớn được thu nhỏ cho nhẹ.
        #expect(keyed.width <= 480)
    }

    /// Ảnh 64×36: nửa trái xanh phông chuẩn, nửa phải đỏ.
    static func greenAndRed() -> CGImage? {
        let width = 64
        let height = 36
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(red: 0, green: 0xB1 / 255, blue: 0x40 / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        return context.makeImage()
    }

    /// Điểm ảnh (x, y) của `image` đọc ra RGBA 8 bit (alpha nhân sẵn).
    static func pixel(_ image: CGImage, x: Int, y: Int) -> (red: UInt8, alpha: UInt8)? {
        var bytes = [UInt8](repeating: 0, count: 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        return (bytes[0], bytes[3])
    }

    /// Ảnh 64×36: nửa trái màu giấy ám vàng (233, 226, 212), nửa phải đen.
    static func twoTone() -> CGImage? {
        let width = 64
        let height = 36
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(red: 233 / 255, green: 226 / 255, blue: 212 / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        return context.makeImage()
    }
}
