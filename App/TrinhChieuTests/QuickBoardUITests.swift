import CoreGraphics
import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Bảng bấm nhanh trên Mac (TD.7 PR 2)")
struct QuickBoardUITests {
    @Test("Phím ⌃1–⌃9 bấm ô của trang đang mở; số từ 9 là vị trí tuyệt đối (2027-01-01)")
    func keyPosition() {
        #expect(QuickBoardEdit.position(forKeyIndex: 0, page: 0) == 0)
        #expect(QuickBoardEdit.position(forKeyIndex: 2, page: 1) == 11)
        #expect(QuickBoardEdit.position(forKeyIndex: 8, page: 3) == 35)
        #expect(QuickBoardEdit.position(forKeyIndex: 4, page: 9) == 31)
        #expect(QuickBoardEdit.position(forKeyIndex: 4, page: -1) == 4)
        #expect(QuickBoardEdit.position(forKeyIndex: 20, page: 2) == 20)
    }

    @Test("Chuỗi kéo của ô: quick:<mã>; mã media trần không phải ô")
    func dragValue() {
        let id = UUID()
        #expect(QuickBoardEdit.itemID(fromDragValue: QuickBoardEdit.dragValue(for: id)) == id)
        #expect(QuickBoardEdit.itemID(fromDragValue: "0123456789ab") == nil)
        #expect(QuickBoardEdit.itemID(fromDragValue: "quick:không-phải-mã") == nil)
    }

    @Test("Cùng đích: media so theo media ở mọi lớp, đích khác so đúng")
    func sameTarget() {
        let media = MediaID("0123456789ab")
        #expect(QuickBoardEdit.sameTarget(.media(media, layer: .background), .media(media, layer: .overlay)))
        let other = MediaID("x")
        #expect(!QuickBoardEdit.sameTarget(.media(media, layer: .background), .media(other, layer: .background)))
        let document = UUID()
        #expect(QuickBoardEdit.sameTarget(.document(document), .document(document)))
        #expect(!QuickBoardEdit.sameTarget(.document(document), .slide(document: document, slideID: UUID())))
    }

    @Test("Nấc chiều cao ô: 2:1 mặc định, cao cố định, ô co đều khi hàng hẹp (mẫu 2027-01-01)")
    func shapes() {
        #expect(QuickBoardShape.allCases.map(\.height) == [72, 81, 108, 144])
        #expect(QuickBoardShape(rawValue: "wide") == .wide)
        #expect(QuickBoardShape(step: -3) == .wide)
        #expect(QuickBoardShape(step: 9) == .square)
        #expect(QuickBoardShape.wide.shorter == .wide)
        #expect(QuickBoardShape.classic.taller == .square)
        #expect(QuickBoardShape.video.ratioLabel == "16:9")
        // Khung rộng: ô giữ bề rộng tự nhiên; cửa sổ 1180 (hàng ~452) đủ 9 ô thì co còn 44.
        #expect(QuickBoardShape.cellWidth(rowWidth: 1000, count: 4) == 144)
        #expect(QuickBoardShape.cellWidth(rowWidth: 452, count: 9) == 44)
        #expect(QuickBoardShape.cellWidth(rowWidth: 100, count: 9) == QuickBoardShape.minimumWidth)
        #expect(QuickBoardShape.cellWidth(rowWidth: 0, count: 3) == 144)
    }

    @Test("Màu ô riêng: nhãn sáng, số tối theo màu ô; mã màu sai thì bỏ")
    func tones() {
        #expect(QuickTones.rgb("#1F618D") != nil)
        #expect(QuickTones.rgb("xanh") == nil)
        let light = QuickTones.mix((0, 0, 0), toward: 1, by: 0.78)
        #expect(abs(light.0 - 0.78) < 0.0001)
    }

    @Test("Ép tối: ảnh trắng thành xám tối, số sáng; ảnh hỏng không văng")
    func pressedImage() throws {
        let side = 8
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(
            CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let white = try #require(ctx.makeImage())
        let (pressed, dominant, brightest) = try #require(QuickPressedImages.press(white))
        #expect(pressed.width == side && pressed.height == side)
        let data = try #require(pressed.dataProvider?.data as Data?)
        // Trắng ép về trần độ sáng 22% (khoảng 56/255), sai số của bảng màu 3D.
        #expect(abs(Int(data[0]) - 56) <= 4)
        #expect(dominant.red > 0.9)
        #expect(brightest.red > 0.9 && brightest.blue > 0.9)
        let face = QuickPressedTone.face(dominant: dominant, brightest: brightest, maxDarkening: 0.3)
        #expect(QuickPressedTone.contrast(face.top, QuickPressedTone.tone((1, 1, 1))) >= 4.5)
    }

    @Test("Nhãn loại ô ở chú giải: media không có, trang, bài, thao tác có")
    func kindLabel() {
        #expect(QuickBoardEdit.kindLabel(.media(MediaID("a"), layer: .background)) == nil)
        #expect(QuickBoardEdit.kindLabel(.slide(document: UUID(), slideID: UUID())) == "Trang")
        #expect(QuickBoardEdit.kindLabel(.document(UUID())) == "Bài")
        #expect(QuickBoardEdit.kindLabel(.macro(UUID())) == "Thao tác")
    }
}
