import Foundation
import Testing

@testable import CoreModel

/// Phép biến đổi vùng của Cảnh đầu ra (TB.1, nghiệm thu 2).
@Suite("RenderItem.transformed: co và dời vào vùng")
struct RenderItemTransformTests {
    static let frame = PixelRect(x: 120, y: 140, width: 1680, height: 800)
    static let media = MediaRef(id: "aaaaaaaaaaaa")

    static let padding = EdgeInsets(top: 10, right: 20, bottom: 10, left: 20)
    static let shadowOffset = PixelPoint(x: 2, y: 4)

    static func style(
        spacing: Double = 2, stroke: Double = 3, shadowRadius: Double = 8,
        shadowOffset: PixelPoint = RenderItemTransformTests.shadowOffset,
        padding: EdgeInsets = RenderItemTransformTests.padding, corner: Double = 12
    ) -> ResolvedTextStyle {
        ResolvedTextStyle(
            fontFamily: "system", fontWeight: 600, fontSize: 72, color: .white, alignment: .center,
            verticalAlignment: .middle, lineHeight: 1.2, letterSpacing: spacing,
            stroke: TextStroke(color: .black, width: stroke),
            shadow: TextShadow(color: .black, radius: shadowRadius, offset: shadowOffset),
            box: TextBox(color: .black, padding: padding, cornerRadius: corner))
    }

    static func textItem(_ style: ResolvedTextStyle = Self.style()) -> RenderItem {
        .text(TextBlock(string: "Chúa là đá muôn đời", style: style, autoFit: .none, maxLines: 4), frame: frame)
    }

    static let allKinds: [RenderItem] = [
        .color(.white, frame: frame), .image(media, frame: frame, fit: .fit),
        .video(
            VideoRef(
                media: media, loop: true, muted: false, playbackID: fixedID(1),
                startedAt: Date(timeIntervalSince1970: 0)), frame: frame, fit: .fill),
        textItem(),
        .input(
            InputRef(id: .zoomWindow, crop: UnitRect(x: 0, y: 0.08, width: 1, height: 0.82)), frame: frame, fit: .fill),
    ]

    func frame(of item: RenderItem) -> PixelRect {
        switch item {
        case .color(_, let frame), .image(_, let frame, _), .video(_, let frame, _), .text(_, let frame),
            .input(_, let frame, _):
            return frame
        }
    }

    func textStyle(of item: RenderItem) throws -> ResolvedTextStyle {
        guard case .text(let block, _) = item else {
            throw TransformTestError.notText
        }
        return block.style
    }

    // MARK: - Đồng nhất

    @Test("k = 1, không dời: trả đúng mục cũ cho mọi loại mục", arguments: 0..<5)
    func identityKeepsItem(index: Int) {
        let item = Self.allKinds[index]
        #expect(item.transformed(scale: 1, offset: .zero) == item)
    }

    @Test("RegionTransform của vùng phủ kín khung cùng cỡ là đồng nhất")
    func fullRegionIsIdentity() {
        let canvas = PixelSize.fullHD
        let transform = RegionTransform(content: canvas, region: PixelRect(size: canvas), fit: .fit)
        #expect(transform.isIdentity)
        #expect(transform == .identity)
    }

    @Test("Hệ số không hợp lệ thì giữ nguyên mục", arguments: [0.0, -2.0, Double.nan, Double.infinity])
    func invalidScaleKeepsItem(scale: Double) {
        let item = Self.textItem()
        #expect(item.transformed(scale: scale, offset: PixelPoint(x: 5, y: 5)) == item)
    }

    @Test("Độ dời không phải số thì giữ nguyên mục")
    func invalidOffsetKeepsItem() {
        let item = Self.textItem()
        #expect(item.transformed(scale: 2, offset: PixelPoint(x: .nan, y: 0)) == item)
    }

    // MARK: - Khung

    @Test("Co 2 lần (1080p lên LED 4K): khung nhân đôi cho mọi loại mục", arguments: 0..<5)
    func doublesFrame(index: Int) {
        let result = Self.allKinds[index].transformed(scale: 2, offset: .zero)
        #expect(frame(of: result) == PixelRect(x: 240, y: 280, width: 3360, height: 1600))
    }

    @Test("Chỉ dời: khung dời, chữ giữ cỡ")
    func translateOnly() throws {
        let result = Self.textItem().transformed(scale: 1, offset: PixelPoint(x: 30, y: -40))
        #expect(frame(of: result) == PixelRect(x: 150, y: 100, width: 1680, height: 800))
        #expect(try textStyle(of: result) == Self.style())
    }

    @Test("Co rồi dời: nhân trước, dời sau")
    func scaleThenOffset() {
        let item = RenderItem.color(.white, frame: PixelRect(x: 10, y: 20, width: 30, height: 40))
        let result = item.transformed(scale: 0.5, offset: PixelPoint(x: 100, y: 200))
        #expect(frame(of: result) == PixelRect(x: 105, y: 210, width: 15, height: 20))
    }

    @Test("Ảnh và video giữ cách đặt (fit, fill) và tham chiếu")
    func mediaKeepsFitAndReference() {
        let image = Self.allKinds[1].transformed(scale: 0.6, offset: .zero)
        guard case .image(let media, _, let fit) = image else {
            Issue.record("Không còn là ảnh")
            return
        }
        #expect(media == Self.media)
        #expect(fit == .fit)
        let video = Self.allKinds[2].transformed(scale: 0.6, offset: .zero)
        guard case .video(let reference, _, let videoFit) = video, case .video(let original, _, _) = Self.allKinds[2]
        else {
            Issue.record("Không còn là video")
            return
        }
        #expect(reference == original)
        #expect(videoFit == .fill)
    }

    @Test("Màu giữ nguyên khi co")
    func colorKeepsColor() {
        let item = RenderItem.color(RGBA(red: 1, green: 2, blue: 3), frame: Self.frame)
        let result = item.transformed(scale: 3, offset: .zero)
        guard case .color(let color, _) = result else {
            Issue.record("Không còn là khối màu")
            return
        }
        #expect(color == RGBA(red: 1, green: 2, blue: 3))
    }

    // MARK: - Làm tròn

    @Test("Làm tròn tới 1/1000 điểm ảnh, ổn định khi lặp")
    func roundsToThousandth() {
        let rect = PixelRect(x: 1, y: 1, width: 1, height: 1).transformed(scale: 1.0 / 3.0, offset: .zero)
        #expect(rect == PixelRect(x: 0.333, y: 0.333, width: 0.334, height: 0.334))
        let again = PixelRect(x: 1, y: 1, width: 1, height: 1).transformed(scale: 1.0 / 3.0, offset: .zero)
        #expect(again == rect)
    }

    @Test("Cạnh phải tính từ hai cạnh đã làm tròn: hai mục kề nhau vẫn khít")
    func adjacentItemsStayAdjacent() {
        let left = PixelRect(x: 0, y: 0, width: 7, height: 10).transformed(scale: 0.7071, offset: .zero)
        let right = PixelRect(x: 7, y: 0, width: 5, height: 10).transformed(scale: 0.7071, offset: .zero)
        #expect(abs((left.x + left.width) - right.x) < 0.000_001)
    }

    @Test("Không sinh số âm 0 khi làm tròn")
    func noNegativeZero() {
        let source = PixelRect(x: 0.0002, y: 0, width: 10, height: 10)
        let rect = source.transformed(scale: 1, offset: PixelPoint(x: -0.0003, y: 0))
        #expect(rect.x == 0)
        #expect(rect.x.sign == .plus)
    }

    // MARK: - Chữ

    @Test("Chữ co 0,6: cỡ chữ, giãn chữ nhân k; khoảng cách dòng giữ nguyên")
    func textSizeAndSpacing() throws {
        let style = try textStyle(of: Self.textItem().transformed(scale: 0.6, offset: .zero))
        #expect(style.fontSize == 43.2)
        #expect(style.letterSpacing == 1.2)
        #expect(style.lineHeight == 1.2)
    }

    @Test("Viền chữ: độ dày nhân k, màu giữ")
    func strokeScales() throws {
        let style = try textStyle(of: Self.textItem().transformed(scale: 2, offset: .zero))
        #expect(style.stroke.width == 6)
        #expect(style.stroke.color == .black)
    }

    @Test("Bóng chữ: độ nhoè và độ lệch nhân k")
    func shadowScales() throws {
        let style = try textStyle(of: Self.textItem().transformed(scale: 0.5, offset: .zero))
        #expect(style.shadow.radius == 4)
        #expect(style.shadow.offset == PixelPoint(x: 1, y: 2))
    }

    @Test("Nền chữ: lề và bo góc nhân k")
    func boxScales() throws {
        let style = try textStyle(of: Self.textItem().transformed(scale: 1.5, offset: .zero))
        #expect(style.box.padding == EdgeInsets(top: 15, right: 30, bottom: 15, left: 30))
        #expect(style.box.cornerRadius == 18)
    }

    @Test("Chữ giữ chuỗi, phông, độ đậm, màu, căn lề, tự co và số dòng tối đa")
    func textKeepsOtherFields() throws {
        let result = Self.textItem().transformed(scale: 0.37, offset: PixelPoint(x: 3, y: 4))
        guard case .text(let block, _) = result, case .text(let original, _) = Self.textItem() else {
            Issue.record("Không còn là khối chữ")
            return
        }
        #expect(block.string == original.string)
        #expect(block.autoFit == original.autoFit)
        #expect(block.maxLines == 4)
        #expect(block.style.fontFamily == "system")
        #expect(block.style.fontWeight == 600)
        #expect(block.style.color == .white)
        #expect(block.style.alignment == .center)
        #expect(block.style.verticalAlignment == .middle)
    }

    @Test("Viền, bóng, nền bằng 0 vẫn là 0")
    func zeroDecorationsStayZero() throws {
        let plain = Self.style(spacing: 0, stroke: 0, shadowRadius: 0, shadowOffset: .zero, padding: .zero, corner: 0)
        let style = try textStyle(of: Self.textItem(plain).transformed(scale: 2.5, offset: .zero))
        #expect(style.letterSpacing == 0)
        #expect(style.stroke.width == 0)
        #expect(style.shadow.radius == 0)
        #expect(style.shadow.offset == .zero)
        #expect(style.box.padding == .zero)
        #expect(style.box.cornerRadius == 0)
    }

    @Test("Co rồi co ngược về gần như ban đầu (sai số dưới 1/1000 điểm ảnh mỗi bước)")
    func roundTripScale() throws {
        let item = Self.textItem()
        let back = item.transformed(scale: 0.6, offset: .zero).transformed(scale: 1 / 0.6, offset: .zero)
        let rect = frame(of: back)
        #expect(abs(rect.x - Self.frame.x) < 0.01)
        #expect(abs(rect.width - Self.frame.width) < 0.01)
        #expect(abs(try textStyle(of: back).fontSize - 72) < 0.01)
    }

    // MARK: - RegionTransform

    @Test("fit vào cột hẹp: k theo chiều rộng, căn giữa theo chiều cao")
    func fitNarrowColumn() {
        let region = PixelRect(x: 1267.2, y: 32.4, width: 614.4, height: 669.6)
        let transform = RegionTransform(content: .fullHD, region: region, fit: .fit)
        #expect(abs(transform.scale - 0.32) < 0.000_001)
        #expect(abs(transform.offset.x - 1267.2) < 0.000_001)
        #expect(abs(transform.offset.y - (32.4 + (669.6 - 345.6) / 2)) < 0.000_01)
    }

    @Test("fill vào dải: k theo chiều lớn hơn, phần tràn chấp nhận")
    func fillStrip() {
        let region = PixelRect(x: 0, y: 0, width: 3840, height: 1152)
        let transform = RegionTransform(content: .fullHD, region: region, fit: .fill)
        #expect(transform.scale == 2)
        #expect(transform.offset == PixelPoint(x: 0, y: -504))
    }

    @Test("fit vào dải LED dài 3840x1152: chữ nằm giữa, không méo")
    func fitStrip() {
        let region = PixelRect(x: 0, y: 0, width: 3840, height: 1152)
        let transform = RegionTransform(content: .fullHD, region: region, fit: .fit)
        #expect(abs(transform.scale - 1152.0 / 1080.0) < 0.000_001)
        #expect(abs(transform.offset.x - (3840 - 1920 * 1152.0 / 1080.0) / 2) < 0.000_001)
        #expect(abs(transform.offset.y) < 0.000_001)
    }

    @Test("stretch dùng như fit (một hệ số cho cả hai chiều)")
    func stretchActsLikeFit() {
        let region = PixelRect(x: 0, y: 0, width: 960, height: 1080)
        let fit = RegionTransform(content: .fullHD, region: region, fit: .fit)
        #expect(RegionTransform(content: .fullHD, region: region, fit: .stretch) == fit)
    }

    @Test("Khung nội dung không hợp lệ thì đồng nhất")
    func invalidContentIsIdentity() {
        let region = PixelRect(x: 10, y: 10, width: 100, height: 100)
        #expect(RegionTransform(content: PixelSize(width: 0, height: 1080), region: region, fit: .fit) == .identity)
    }
}

enum TransformTestError: Error {
    case notText
}
