import Foundation
import Testing

@testable import CoreModel

/// Hình thu nhỏ của Cảnh cho ô Cảnh ở dải màn hình (T1.20 PR 4).
@Suite("LookThumbnail: hình thu nhỏ của Cảnh")
struct LookThumbnailTests {
    @Test("Mọi bố cục dựng sẵn có hình nền và ít nhất một vùng chữ hoặc hình, khung trong 0...1")
    func builtIns() {
        for look in OutputLook.builtIns(canvas: .fullHD) {
            let shapes = LookThumbnail.shapes(for: look)
            #expect(shapes.first?.kind == .backdrop, "\(look.name)")
            #expect(shapes.contains { $0.kind == .text || $0.kind == .picture }, "\(look.name)")
            for shape in shapes {
                #expect(shape.frame.x >= 0 && shape.frame.y >= 0, "\(look.name)")
                #expect(shape.frame.x + shape.frame.width <= 1.000_001, "\(look.name)")
                #expect(shape.frame.y + shape.frame.height <= 1.000_001, "\(look.name)")
                #expect((0...1).contains(shape.opacity), "\(look.name)")
            }
        }
    }

    @Test("Loại hình theo thành phần, giữ thứ tự vẽ, nền mờ 35%")
    func kinds() {
        let look = OutputLook(
            name: "Thử", canvasSize: .fullHD,
            regions: [
                LookRegion(component: .background),
                LookRegion(component: .input(.zoomWindow), frame: UnitRect(x: 0, y: 0, width: 0.5, height: 1)),
                LookRegion(component: .color(RGBA(red: 0, green: 0, blue: 0, alpha: 51))),
                LookRegion(component: .slide, frame: UnitRect(x: 0.5, y: 0, width: 0.5, height: 1)),
                LookRegion(component: .captions),
                LookRegion(component: .clip),
                LookRegion(component: .foreground),
            ])
        let shapes = LookThumbnail.shapes(for: look)
        #expect(shapes.map(\.kind) == [.backdrop, .picture, .fill, .text, .text, .picture, .picture])
        #expect(shapes[0].opacity == LookThumbnail.backdropOpacity)
        #expect(abs(shapes[2].opacity - 0.2) < 0.0001)
        #expect(shapes[1].frame == UnitRect(x: 0, y: 0, width: 0.5, height: 1))
        #expect(shapes.map(\.tint) == [.background, .zoom, .fill, .slide, .caption, .clip, .overlay])
    }

    @Test("Màu theo loại nguồn vào: camera, Zoom, nguồn khác; ảnh cố định là lớp phủ")
    func inputTints() {
        let look = OutputLook(
            name: "Màu", canvasSize: .fullHD,
            regions: [
                LookRegion(component: .input(.mainCamera)),
                LookRegion(component: .input(InputSourceID("camera-abc"))),
                LookRegion(component: .input(InputSourceID("zoom-feed-1"))),
                LookRegion(component: .input(InputSourceID("window-42"))),
                LookRegion(component: .image(MediaID("logo"))),
            ])
        let tints = LookThumbnail.shapes(for: look).map(\.tint)
        #expect(tints == [.background, .camera, .camera, .zoom, .input, .overlay])
    }

    @Test("Vùng ẩn, khung không phải số, khung rỗng bị bỏ; khung tràn bị kẹp; không có nền thì thêm nền kín")
    func damagedRegions() {
        let look = OutputLook(
            name: "Hỏng", canvasSize: .fullHD,
            regions: [
                LookRegion(component: .slide, visible: false),
                LookRegion(component: .image(MediaID("a")), frame: UnitRect(x: .nan, y: 0, width: 1, height: 1)),
                LookRegion(component: .image(MediaID("b")), frame: UnitRect(x: 2, y: 0, width: 1, height: 1)),
                LookRegion(component: .captions, frame: UnitRect(x: -0.5, y: 0.5, width: 1, height: 1), opacity: 7),
            ])
        let shapes = LookThumbnail.shapes(for: look)
        #expect(shapes.count == 2)
        #expect(shapes[0] == LookThumbnail.Shape(kind: .backdrop, frame: .full, opacity: 0.35))
        #expect(shapes[1].kind == .text)
        #expect(shapes[1].frame == UnitRect(x: 0, y: 0.5, width: 0.5, height: 0.5))
        #expect(shapes[1].opacity == 1)
    }
}
