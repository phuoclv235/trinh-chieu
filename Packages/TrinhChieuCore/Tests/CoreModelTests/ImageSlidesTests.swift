import Foundation
import Testing

@testable import CoreModel

@Suite("Trang ảnh (TN.1)")
struct ImageSlidesTests {
    private func sources(_ count: Int) -> [ImageSlideSource] {
        (0..<count).map {
            ImageSlideSource(mediaID: MediaID(String(repeating: "\($0 % 10)", count: 64)), label: "a\($0)")
        }
    }

    @Test("Bộ từ ảnh: một đoạn, mỗi ảnh một trang, ảnh fit phủ khung vẽ, nền đen, tên trang")
    func fromImages() throws {
        let canvas = PixelSize(width: 3840, height: 2160)
        let presentation = Presentation.fromImages(sources(3), title: "Ảnh (3)", canvasSize: canvas)
        #expect(presentation.kind == .generic)
        #expect(presentation.groups.count == 1)
        let slides = presentation.groups[0].slides
        #expect(slides.map(\.label) == ["a0", "a1", "a2"])
        #expect(slides[0].background == .color(.black))
        guard case .image(let image) = slides[0].elements.first else {
            Issue.record("không có phần tử ảnh")
            return
        }
        #expect(image.fit == .fit)
        #expect(image.frame == PixelRect(x: 0, y: 0, width: 3840, height: 2160))
    }

    @Test("Chèn loạt ảnh sau một trang, tại vị trí, vào bộ rỗng")
    func insert() throws {
        var presentation = Presentation.fromImages(sources(2), title: "t")
        let first = presentation.groups[0].slides[0].id
        let added = presentation.insertImageSlides(sources(3), after: first, canvasSize: .fullHD)
        #expect(added.count == 3)
        #expect(presentation.groups[0].slides.map(\.label) == ["a0", "a0", "a1", "a2", "a1"])

        let far = SlideLocation(group: 7, slide: 99)
        let atEnd = presentation.insertImageSlides(sources(1), at: far, canvasSize: .fullHD)
        #expect(presentation.groups[0].slides.last?.id == atEnd.first)

        var empty = Presentation(kind: .generic, title: "rỗng", createdAt: Date(), modifiedAt: Date(), groups: [])
        let ids = empty.insertImageSlides(sources(2), after: nil, canvasSize: .fullHD)
        #expect(empty.groups.count == 1)
        #expect(empty.groups[0].slides.map(\.id) == ids)
        #expect(empty.insertImageSlides([], after: nil, canvasSize: .fullHD).isEmpty)
    }
}
