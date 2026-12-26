import CoreModel
import CorruptCorpus
import Foundation
import Testing
import ZIPFoundation

@testable import Importers

/// Dựng tệp PPTX tối giản trong thư mục tạm cho test (TN.1).
struct PPTXFixture {
    /// Một trang: XML của `spTree`, ẩn hay không, ghi chú, quan hệ thêm (mã → (loại, đích)).
    struct Page {
        var shapes: String
        var hidden = false
        var notes: String?
        var relations: [(id: String, type: String, target: String)] = []
    }

    var pages: [Page]
    var extraEntries: [String: Data] = [:]
    var omitPresentation = false

    static let nsP = "http://schemas.openxmlformats.org/presentationml/2006/main"
    static let nsA = "http://schemas.openxmlformats.org/drawingml/2006/main"
    static let nsR = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    static let relBase = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"

    func write(to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let archive = try Archive(url: url, accessMode: .create)
        var entries: [String: Data] = extraEntries
        var ids = ""
        var presentationRels = ""
        for (index, page) in pages.enumerated() {
            let number = index + 1
            ids += "<p:sldId id=\"\(255 + number)\" r:id=\"rId\(number)\"/>"
            presentationRels +=
                "<Relationship Id=\"rId\(number)\" Type=\"\(Self.relBase)slide\" Target=\"slides/slide\(number).xml\"/>"
            let show = page.hidden ? " show=\"0\"" : ""
            entries["ppt/slides/slide\(number).xml"] = Data(
                """
                <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
                <p:sld xmlns:p="\(Self.nsP)" xmlns:a="\(Self.nsA)" xmlns:r="\(Self.nsR)"\(show)>\
                <p:cSld><p:spTree>\(page.shapes)</p:spTree></p:cSld></p:sld>
                """.utf8)
            var rels = page.relations.map {
                "<Relationship Id=\"\($0.id)\" Type=\"\(Self.relBase)\($0.type)\" Target=\"\($0.target)\"/>"
            }
            if let notes = page.notes {
                rels.append(
                    "<Relationship Id=\"rNotes\" Type=\"\(Self.relBase)notesSlide\" "
                        + "Target=\"../notesSlides/notesSlide\(number).xml\"/>")
                entries["ppt/notesSlides/notesSlide\(number).xml"] = Data(
                    """
                    <p:notes xmlns:p="\(Self.nsP)" xmlns:a="\(Self.nsA)"><p:cSld><p:spTree>\
                    \(Self.placeholder("sldImg", ""))\(Self.placeholder("body", notes))\
                    </p:spTree></p:cSld></p:notes>
                    """.utf8)
            }
            entries["ppt/slides/_rels/slide\(number).xml.rels"] = Self.relationships(rels.joined())
        }
        if !omitPresentation {
            entries["ppt/presentation.xml"] = Data(
                """
                <p:presentation xmlns:p="\(Self.nsP)" xmlns:r="\(Self.nsR)"><p:sldIdLst>\(ids)</p:sldIdLst>\
                <p:sldSz cx="12192000" cy="6858000"/></p:presentation>
                """.utf8)
        }
        entries["ppt/_rels/presentation.xml.rels"] = Self.relationships(presentationRels)
        entries["[Content_Types].xml"] = Data("<Types/>".utf8)
        for path in entries.keys.sorted() {
            guard let data = entries[path] else { continue }
            try archive.addEntry(
                with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate
            ) { position, size in
                let start = Int(position)
                return data.subdata(in: start..<min(start + size, data.count))
            }
        }
    }

    static func relationships(_ body: String) -> Data {
        let namespace = "http://schemas.openxmlformats.org/package/2006/relationships"
        return Data("<Relationships xmlns=\"\(namespace)\">\(body)</Relationships>".utf8)
    }

    /// Ô giữ chỗ có chữ; mỗi dòng của `text` là một đoạn.
    static func placeholder(_ type: String?, _ text: String, frame: (Int, Int, Int, Int)? = nil) -> String {
        let ph = type.map { "<p:ph type=\"\($0)\"/>" } ?? "<p:ph idx=\"1\"/>"
        return shape(nvPr: ph, text: text, frame: frame)
    }

    /// Hộp chữ tự vẽ.
    static func textBox(_ text: String, frame: (Int, Int, Int, Int)? = nil) -> String {
        shape(nvPr: "", text: text, frame: frame)
    }

    private static func shape(nvPr: String, text: String, frame: (Int, Int, Int, Int)?) -> String {
        var xfrm = ""
        if let frame {
            let offset = "<a:off x=\"\(frame.0)\" y=\"\(frame.1)\"/>"
            xfrm = "<a:xfrm>\(offset)<a:ext cx=\"\(frame.2)\" cy=\"\(frame.3)\"/></a:xfrm>"
        }
        let paragraphs = text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            "<a:p><a:r><a:rPr lang=\"vi-VN\"/><a:t>\(line)</a:t></a:r></a:p>"
        }
        return "<p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"x\"/><p:cNvSpPr/><p:nvPr>\(nvPr)</p:nvPr></p:nvSpPr>"
            + "<p:spPr>\(xfrm)</p:spPr><p:txBody><a:bodyPr/>\(paragraphs.joined())</p:txBody></p:sp>"
    }

    static func picture(embed: String) -> String {
        "<p:pic><p:nvPicPr><p:cNvPr id=\"5\" name=\"p\"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>"
            + "<p:blipFill><a:blip r:embed=\"\(embed)\"/></p:blipFill><p:spPr/></p:pic>"
    }
}

/// Thư mục tạm tự xoá.
final class PPTXTempDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("pptx-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func file(_ name: String) -> URL { url.appendingPathComponent(name) }
}

@Suite("PPTXReader (TN.1)")
struct PPTXReaderTests {
    @Test("Đọc thứ tự, trang ẩn, tiêu đề, ô chữ, ảnh, ghi chú, cờ video và biểu đồ")
    func readsDeck() throws {
        let dir = try PPTXTempDirectory()
        let url = dir.file("Bài giảng.pptx")
        let chart =
            "<p:graphicFrame><a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/chart\"/>"
            + "</a:graphic></p:graphicFrame>"
        let fixture = PPTXFixture(pages: [
            .init(
                shapes: PPTXFixture.placeholder("ctrTitle", "Ân Điển Của Chúa")
                    + PPTXFixture.placeholder("subTitle", "Mục sư khách")
                    + PPTXFixture.placeholder("sldNum", "1"),
                notes: "Chào Hội Thánh\nGiới thiệu diễn giả"),
            .init(
                shapes: PPTXFixture.placeholder("title", "Giăng 3:16")
                    + PPTXFixture.placeholder(nil, "Vì Đức Chúa Trời yêu thương thế gian\nđến nỗi đã ban Con một")
                    + PPTXFixture.picture(embed: "rImg") + chart,
                hidden: true,
                relations: [("rImg", "image", "../media/image1.png"), ("rVid", "video", "../media/clip.mp4")]),
        ])
        try fixture.write(to: url)
        let deck = try PPTXReader().read(at: url)
        #expect(deck.filename == "Bài giảng.pptx")
        #expect(deck.slides.count == 2)
        let first = deck.slides[0]
        #expect(first.number == 1)
        #expect(first.title == "Ân Điển Của Chúa")
        #expect(first.textBoxes.map(\.role) == [.title, .subtitle])
        #expect(first.notes == "Chào Hội Thánh\nGiới thiệu diễn giả")
        #expect(!first.isHidden)
        let second = deck.slides[1]
        #expect(second.isHidden)
        #expect(second.title == "Giăng 3:16")
        #expect(second.contentBoxes.map(\.text) == ["Vì Đức Chúa Trời yêu thương thế gian\nđến nỗi đã ban Con một"])
        #expect(second.pictures.map(\.mediaPath) == ["ppt/media/image1.png"])
        #expect(second.hasVideo)
        #expect(second.hasChart)
        #expect(second.unsupportedParts == ["video", "biểu đồ"])
        #expect(deck.visibleSlides.map(\.number) == [1])
    }

    @Test("Ngắt dòng mềm, nhóm hình, nhánh dự phòng không lấy trùng, xếp ô theo vị trí")
    func shapesAndOrder() throws {
        let dir = try PPTXTempDirectory()
        let url = dir.file("a.pptx")
        let softBreak =
            "<p:sp><p:nvSpPr><p:cNvPr id=\"3\" name=\"b\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr/>"
            + "<p:txBody><a:p><a:r><a:t>dòng một</a:t></a:r><a:br/><a:r><a:t>dòng hai</a:t></a:r></a:p>"
            + "<a:p/></p:txBody></p:sp>"
        let alternate =
            "<mc:AlternateContent xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\">"
            + "<mc:Choice Requires=\"p14\">\(PPTXFixture.textBox("bản mới"))</mc:Choice>"
            + "<mc:Fallback>\(PPTXFixture.textBox("bản dự phòng"))</mc:Fallback></mc:AlternateContent>"
        let group = "<p:grpSp>\(PPTXFixture.textBox("trong nhóm", frame: (0, 0, 10, 10)))</p:grpSp>"
        let fixture = PPTXFixture(pages: [
            .init(
                shapes: PPTXFixture.textBox("dưới", frame: (0, 5_000_000, 100, 100))
                    + PPTXFixture.textBox("trên phải", frame: (6_000_000, 1_000_000, 100, 100))
                    + PPTXFixture.textBox("trên trái", frame: (0, 1_050_000, 100, 100))
                    + softBreak + alternate + group)
        ])
        try fixture.write(to: url)
        let slide = try #require(try PPTXReader().read(at: url).slides.first)
        #expect(
            slide.contentBoxes.map(\.text) == [
                "trên trái", "trên phải", "dưới", "dòng một\ndòng hai", "bản dự phòng", "trong nhóm",
            ])
        #expect(slide.textBoxes.last?.frame == nil)
        let top = try #require(slide.textBoxes[1].frame)
        #expect(abs(top.x - 6_000_000.0 / 12_192_000.0) < 1e-9)
    }

    @Test("Đọc ảnh trong gói; đường dẫn trỏ ra ngoài gói bị bỏ")
    func mediaAndEscape() throws {
        let dir = try PPTXTempDirectory()
        let url = dir.file("anh.pptx")
        var fixture = PPTXFixture(pages: [
            .init(
                shapes: PPTXFixture.picture(embed: "rImg") + PPTXFixture.picture(embed: "rBad"),
                relations: [("rImg", "image", "../media/image1.png"), ("rBad", "image", "../../../../etc/passwd")])
        ])
        fixture.extraEntries["ppt/media/image1.png"] = SyntheticHeaders.tinyPNG()
        try fixture.write(to: url)
        let slide = try #require(try PPTXReader().read(at: url).slides.first)
        #expect(slide.pictures.map(\.mediaPath) == ["ppt/media/image1.png"])
        #expect(try PPTXReader.mediaData(at: "ppt/media/image1.png", in: url) == SyntheticHeaders.tinyPNG())
        #expect(PPTXReader.Session.resolve("../x.png", from: "") == nil)
        #expect(PPTXReader.Session.resolve("/ppt/media/a.png", from: "ppt/slides") == "ppt/media/a.png")
        #expect(PPTXReader.Session.resolve("../media/a%20b.png", from: "ppt/slides") == "ppt/media/a b.png")
    }

    @Test("Tệp .ppt đời cũ, có mật khẩu, không phải ZIP, thiếu presentation.xml, không trang: lỗi có tên tệp")
    func errors() throws {
        let dir = try PPTXTempDirectory()
        let ole = dir.file("cu.pptx")
        try Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1] + [UInt8](repeating: 0, count: 64)).write(to: ole)
        let text = dir.file("gia.pptx")
        try Data("không phải pptx".utf8).write(to: text)
        let empty = dir.file("rong.pptx")
        try Data().write(to: empty)
        let noPresentation = dir.file("thieu.pptx")
        var fixture = PPTXFixture(pages: [.init(shapes: PPTXFixture.textBox("x"))])
        fixture.omitPresentation = true
        try fixture.write(to: noPresentation)
        let noSlides = dir.file("khong-trang.pptx")
        try PPTXFixture(pages: []).write(to: noSlides)

        for url in [ole, text, empty, noPresentation, noSlides] {
            #expect(throws: ImportError.self) { try PPTXReader().read(at: url) }
            do {
                _ = try PPTXReader().read(at: url)
            } catch let error as ImportError {
                #expect(error.message.contains(url.lastPathComponent))
            }
        }
        do {
            _ = try PPTXReader().read(at: ole)
        } catch let error as ImportError {
            #expect(error.message.contains("lưu lại dạng .pptx"))
        }
    }

    @Test("Bom nén: một trang khai 64 MB số 0 bị từ chối, không cấp phát theo đầu ZIP")
    func zipBomb() throws {
        let dir = try PPTXTempDirectory()
        let url = dir.file("bom.pptx")
        let fixture = PPTXFixture(pages: [.init(shapes: PPTXFixture.textBox("x"))])
        try fixture.write(to: url)
        let archive = try Archive(url: url, accessMode: .update)
        if let entry = archive["ppt/slides/slide1.xml"] {
            try archive.remove(entry)
        }
        let size: Int64 = 64 * 1_048_576
        let chunk = Data(count: 1_048_576)
        try archive.addEntry(
            with: "ppt/slides/slide1.xml", type: .file, uncompressedSize: size, compressionMethod: .deflate,
            provider: { position, length in chunk.prefix(min(length, Int(size - position))) })
        #expect(throws: ImportError.self) { try PPTXReader().read(at: url) }
    }

    @Test("Biến thể hỏng của một tệp hợp lệ: không sập, chỉ lỗi ImportError hoặc đọc được")
    func corruptVariants() throws {
        let dir = try PPTXTempDirectory()
        let source = dir.file("goc.pptx")
        try PPTXFixture(pages: [
            .init(shapes: PPTXFixture.placeholder("title", "Thánh ca") + PPTXFixture.textBox("Lời 1"), notes: "n"),
            .init(shapes: PPTXFixture.textBox("Lời 2")),
        ]).write(to: source)
        let data = try Data(contentsOf: source)
        for variant in CorruptCorpus.variants(of: data) {
            let url = dir.file("bien-the.pptx")
            try variant.data.write(to: url)
            do {
                _ = try PPTXReader().read(at: url)
            } catch is ImportError {
                // Đúng: lỗi có thông báo.
            } catch {
                Issue.record("\(variant.name): lỗi không phải ImportError: \(error)")
            }
        }
    }
}

@Suite("PPTXLyrics và PPTXPageMatch (TN.1)")
struct PPTXLyricsTests {
    @Test("Thánh ca PPTX thành bài hát: trang đầu là tên bài, mỗi trang một trang lời, ĐK lặp lại")
    func hymn() throws {
        let dir = try PPTXTempDirectory()
        let url = dir.file("thanh-ca-1.pptx")
        let chorus = "Hát lên ngợi khen Chúa\nDanh Ngài đáng tôn cao"
        try PPTXFixture(pages: [
            .init(shapes: PPTXFixture.placeholder("ctrTitle", "Ngợi Khen Chúa")),
            .init(shapes: PPTXFixture.placeholder(nil, "Câu một dòng một\nCâu một dòng hai")),
            .init(shapes: PPTXFixture.placeholder(nil, chorus)),
            .init(shapes: PPTXFixture.placeholder(nil, "Câu hai dòng một\nCâu hai dòng hai")),
            .init(shapes: PPTXFixture.placeholder(nil, chorus)),
            .init(shapes: PPTXFixture.placeholder(nil, "trang ẩn"), hidden: true),
            .init(shapes: PPTXFixture.picture(embed: "rX")),
        ]).write(to: url)
        let result = PPTXLyrics.importFile(at: url, now: fixedDate)
        let outcome = try result.result.get()
        let song = try #require(outcome.presentations.first)
        #expect(song.kind == .song)
        #expect(song.title == "Ngợi Khen Chúa")
        #expect(song.slideCount == 3)
        let order = try #require(song.arrangements.first).groupIDs
        #expect(order.count == 4)
        #expect(order[1] == order[3])
        #expect(outcome.warnings.map(\.message).contains("Bỏ 1 trang ẩn."))
        #expect(outcome.warnings.map(\.message).contains("Bỏ 1 trang không có chữ."))
    }

    @Test("Lời gõ trong ô tiêu đề vẫn lấy được; tệp không chữ báo lỗi gợi ý Giữ nguyên hình")
    func titleOnlyAndEmpty() throws {
        let dir = try PPTXTempDirectory()
        let url = dir.file("tieu-de.pptx")
        try PPTXFixture(pages: [
            .init(shapes: PPTXFixture.textBox("Bài một")),
            .init(shapes: PPTXFixture.placeholder("title", "Lời trong ô tiêu đề")),
        ]).write(to: url)
        let song = try #require(try PPTXLyrics.importFile(at: url, now: fixedDate).result.get().presentations.first)
        #expect(song.title == "tieu-de")
        #expect(song.slideCount == 2)

        let blank = dir.file("anh.pptx")
        try PPTXFixture(pages: [.init(shapes: PPTXFixture.picture(embed: "r1"))]).write(to: blank)
        let failure = PPTXLyrics.importFile(at: blank)
        #expect(!failure.isSuccess)
        if case .failure(let error) = failure.result {
            #expect(error.message.contains("Giữ nguyên hình"))
        }
    }

    @Test("Dò lỗi T39: mọi trang chỉ có ô tiêu đề chứa lời thì trang đầu vẫn là lời, không thành tên bài")
    func allTitleOnlyKeepsFirstLyrics() throws {
        let dir = try PPTXTempDirectory()
        let url = dir.file("chi-tieu-de.pptx")
        try PPTXFixture(pages: [
            .init(shapes: PPTXFixture.placeholder("title", "Lời trang một")),
            .init(shapes: PPTXFixture.placeholder("title", "Lời trang hai")),
        ]).write(to: url)
        let song = try #require(try PPTXLyrics.importFile(at: url, now: fixedDate).result.get().presentations.first)
        #expect(song.title == "chi-tieu-de")
        let lyrics = song.groups.flatMap(\.slides).map { LyricsText.slideText($0) }.joined(separator: "\n")
        #expect(lyrics.contains("Lời trang một"))
        #expect(lyrics.contains("Lời trang hai"))
    }

    @Test("Ghép tên trang, ghi chú, trang ẩn vào bộ ảnh; lệch số trang thì cảnh báo")
    func pageMatch() {
        let deck = PPTXDeck(
            filename: "b.pptx",
            slides: [
                PPTXSlide(number: 1, path: "s1", textBoxes: [.init(role: .title, paragraphs: ["Mở đầu"])], notes: "n1"),
                PPTXSlide(number: 2, path: "s2", isHidden: true),
                PPTXSlide(number: 3, path: "s3", notes: "n3", hasVideo: true),
            ])
        let ids = (0..<3).map { _ in MediaID("a" + String(repeating: "0", count: 63)) }
        var all = Presentation.fromImages(ids.map { ImageSlideSource(mediaID: $0) }, title: "b", now: fixedDate)
        let warnings = PPTXPageMatch.apply(deck, to: &all)
        let slides = all.groups[0].slides
        #expect(slides.map(\.label) == ["Mở đầu", nil, nil])
        #expect(slides.map(\.notes) == ["n1", "", "n3"])
        #expect(slides.map(\.enabled) == [true, false, true])
        #expect(warnings.map(\.location) == ["trang 3"])

        var visible = Presentation.fromImages(
            ids.prefix(2).map { ImageSlideSource(mediaID: $0) }, title: "b", now: fixedDate)
        _ = PPTXPageMatch.apply(deck, to: &visible)
        #expect(visible.groups[0].slides.map(\.notes) == ["n1", "n3"])

        var odd = Presentation.fromImages([ImageSlideSource(mediaID: ids[0])], title: "b", now: fixedDate)
        let mismatch = PPTXPageMatch.apply(deck, to: &odd)
        #expect(mismatch.count == 2)
        #expect(odd.groups[0].slides[0].label == nil)
    }
}
