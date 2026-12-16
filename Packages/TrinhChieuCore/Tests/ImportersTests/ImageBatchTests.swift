import CoreModel
import Foundation
import Testing

@testable import Importers

@Suite("NaturalFileOrder và ImageBatch (TN.1)")
struct ImageBatchTests {
    @Test("Xếp tên kiểu Finder: số theo giá trị, không phân biệt hoa thường và dấu")
    func naturalOrder() {
        let names = [
            "IMG_10.jpg", "img_2.jpg", "IMG_1.jpg", "Ảnh b.png", "anh a.png", "IMG_02.jpg",
            "x9999999999999999999999.png", "x1.png",
        ]
        let sorted = names.sorted(by: NaturalFileOrder.precedes)
        #expect(
            sorted == [
                "anh a.png", "Ảnh b.png", "IMG_1.jpg", "IMG_02.jpg", "img_2.jpg", "IMG_10.jpg", "x1.png",
                "x9999999999999999999999.png",
            ])
        #expect(NaturalFileOrder.compare("a.png", "a.png") == .orderedSame)
        #expect(NaturalFileOrder.compare("a2", "a10") == .orderedAscending)
    }

    @Test("Gom loạt thả: ảnh rời xếp theo tên, thư mục lấy ảnh bên trong, tệp khác tách riêng, trần 300")
    func collect() throws {
        let dir = try PPTXTempDirectory()
        let folder = dir.file("Thông báo")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["3.jpg", "10.jpg", "1.png", ".an.png", "ghi-chu.txt"] {
            try Data([1]).write(to: folder.appendingPathComponent(name))
        }
        let fromFolder = ImageBatch.collect([folder])
        #expect(fromFolder.images.map(\.lastPathComponent) == ["1.png", "3.jpg", "10.jpg"])
        #expect(fromFolder.folderName == "Thông báo")
        #expect(fromFolder.presentationTitle == "Thông báo (3 ảnh)")

        let loose = [dir.file("b10.HEIC"), dir.file("b2.jpeg"), dir.file("bai.pptx")]
        let batch = ImageBatch.collect(loose)
        #expect(batch.images.map(\.lastPathComponent) == ["b2.jpeg", "b10.HEIC"])
        #expect(batch.others.map(\.lastPathComponent) == ["bai.pptx"])
        #expect(batch.folderName == nil)
        #expect(batch.presentationTitle == "Ảnh (2)")
        #expect(ImageBatch.collect([dir.file("Logo.png")]).presentationTitle == "Logo")
        #expect(ImageBatch.slideLabel(for: dir.file("Bìa.jpg")) == "Bìa")

        let many = (1...305).map { dir.file("p\($0).png") }
        let capped = ImageBatch.collect(many)
        #expect(capped.images.count == ImageBatch.maxImages)
        #expect(capped.droppedCount == 5)
        #expect(capped.images.last?.lastPathComponent == "p300.png")
    }
}
