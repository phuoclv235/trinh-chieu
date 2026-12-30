import CoreModel
import Foundation
import Testing

@testable import Importers

/// T1.32: nối con trỏ trong ô soạn với trang chiếu, hai chiều.
@Suite("SlideTextMap")
struct SlideTextMapTests {
    func song(_ text: String) -> Presentation {
        LyricsText.parse(text).makePresentation(fallbackTitle: "Bài thử", now: fixedDate)
    }

    func chars(_ text: String, _ range: Range<Int>) -> String {
        (text as NSString).substring(with: NSRange(location: range.lowerBound, length: range.count))
    }

    func offset(of needle: String, in text: String) -> Int {
        (text as NSString).range(of: needle).location
    }

    func primary(_ id: UUID?, in presentation: Presentation) -> String? {
        presentation.groups.flatMap(\.slides).first { $0.id == id }.map(LyricsText.slideText)
    }

    @Test func labelsPagesAndCursor() {
        let text = "Tiêu đề: Bài thử\n\n[Câu 1]\nmột\nhai\n\n\n  ba  \n\n[Điệp khúc]\nbốn\n"
        let presentation = song(text)
        let map = SlideTextMap(text: text, presentation: presentation)
        #expect(map.blocks.map { chars(text, $0.range) } == ["một\nhai", "  ba  ", "bốn"])
        #expect(map.blocks.map(\.slideID) == presentation.groups.flatMap(\.slides).map(\.id))
        #expect(map.block(at: 3) == nil)
        #expect(map.block(at: offset(of: "[Câu 1]", in: text)) == map.blocks[0])
        #expect(map.block(at: offset(of: "hai", in: text)) == map.blocks[0])
        // Dòng trống giữa hai trang: trang phía trên.
        #expect(map.block(at: offset(of: "  ba", in: text) - 1) == map.blocks[0])
        #expect(map.block(at: offset(of: "ba", in: text)) == map.blocks[1])
        #expect(map.block(at: offset(of: "[Điệp", in: text)) == map.blocks[2])
        #expect(map.block(at: (text as NSString).length) == map.blocks[2])
        for block in map.blocks {
            #expect(block.slideID.flatMap { map.block(for: $0) } == block)
        }
    }

    @Test func unlabeledBlocksAndInlineLabels() {
        let plain = "một\n\nhai\nba\n\nmột\n"
        let presentation = song(plain)
        let map = SlideTextMap(text: plain, presentation: presentation)
        #expect(map.blocks.map { chars(plain, $0.range) } == ["một", "hai\nba", "một"])
        // Khối chép lại ra trang của lần đầu; chọn trang thì về lần đầu.
        #expect(map.blocks.map { primary($0.slideID, in: presentation) } == ["một", "hai\nba", "một"])
        #expect(map.blocks[2].slideID == map.blocks[0].slideID)
        #expect(map.blocks[0].slideID.flatMap { map.block(for: $0) } == map.blocks[0])

        let inline = "1. Lời câu một\ntiếp\n\nĐK: Hát lên\n"
        let labeled = song(inline)
        let inlineMap = SlideTextMap(text: inline, presentation: labeled)
        #expect(inlineMap.blocks.map { primary($0.slideID, in: labeled) } == ["Lời câu một\ntiếp", "Hát lên"])
        #expect(inlineMap.blocks.map(\.start) == [0, offset(of: "ĐK", in: inline)])
    }

    @Test func bilingualBlockIsOnePage() {
        let text = "[Câu 1]\nNgài là Đấng chăn giữ tôi\n//\nThe Lord is my shepherd\n\nhai\n"
        let presentation = song(text)
        let map = SlideTextMap(text: text, presentation: presentation)
        #expect(map.blocks.count == 2)
        #expect(map.block(at: offset(of: "shepherd", in: text)) == map.blocks[0])
        #expect(primary(map.blocks[0].slideID, in: presentation)?.contains("//") == true)
    }

    @Test func emptyTextAndEmptySection() {
        let presentation = song("[Câu 1]\nmột")
        #expect(SlideTextMap(text: "", presentation: presentation).blocks.isEmpty)
        #expect(SlideTextMap(text: "\n \n", presentation: presentation).blocks.isEmpty)
        #expect(SlideTextMap(text: "Tiêu đề: A\n", presentation: presentation).block(at: 5) == nil)

        // Bài mới chỉ có nhãn: con trỏ ở nhãn ra trang trống của đoạn.
        let text = "[Câu 1]\n\n[Điệp khúc]\nhát"
        let fresh = song(text)
        let map = SlideTextMap(text: text, presentation: fresh)
        #expect(map.blocks.map(\.slideID) == fresh.groups.flatMap(\.slides).map(\.id))
        #expect(chars(text, map.blocks[0].range) == "[Câu 1]")
    }

    @Test func imageSlidesAreSkippedAndUnmergedTextHasNoSlide() throws {
        var presentation = song("[Câu 1]\nmột\n\nhai")
        let image = Slide(elements: [])
        presentation.groups[0].slides.insert(image, at: 1)
        let text = LyricsText.render(presentation) + "\nba vừa gõ\n"
        let map = SlideTextMap(text: text, presentation: presentation)
        let slides = presentation.groups[0].slides
        #expect(map.blocks.map(\.slideID) == [slides[0].id, slides[2].id, nil])
        #expect(map.block(for: image.id) == nil)
        // Hợp nhất xong thì khối mới có trang.
        let merged = LyricsMerge.merge(text: text, into: presentation)
        let after = SlideTextMap(text: text, presentation: merged)
        #expect(primary(try #require(after.blocks.last).slideID, in: merged) == "ba vừa gõ")
    }

    @Test("Hai đoạn riêng cùng nhãn cùng lời: mỗi lần chép ra đúng đoạn của nó")
    func duplicatedGroups() {
        var presentation = song("[Câu 1]\nmột\n\n[Điệp khúc]\nhát")
        var copy = presentation.groups[1]
        copy.id = UUID()
        copy.slides = copy.slides.map { $0.copyWithNewIDs() }
        presentation.groups.append(copy)
        let map = SlideTextMap(text: LyricsText.render(presentation), presentation: presentation)
        #expect(map.blocks.map(\.slideID) == presentation.groups.flatMap(\.slides).map(\.id))
    }

    @Test("Vị trí tính trên chuỗi gốc: CRLF, dấu tổ hợp, biểu tượng cảm xúc, BOM")
    func originalOffsets() {
        let text = "\u{FEFF}[Câu 1]\r\nmo\u{0323}\u{0302}t 🎵\r\n\r\nhai\r\rba"
        let presentation = song(text)
        let map = SlideTextMap(text: text, presentation: presentation)
        #expect(map.blocks.map { chars(text, $0.range) } == ["mo\u{0323}\u{0302}t 🎵", "hai", "ba"])
        #expect(!map.blocks.contains { $0.slideID == nil })
    }

    @Test func contentPagesAndSections() {
        let text = "# Chào mừng\nmột\n# B\n\n#\n\n[Mục vụ]\n# C\nba\n\n[Trống]\n"
        let blank = Presentation.newContent(category: .announcement, title: "Thông báo", now: fixedDate)
        let presentation = ContentText.merge(text, into: blank)
        let map = SlideTextMap(text: text, presentation: presentation)
        #expect(map.blocks.map { chars(text, $0.range) } == ["# Chào mừng\nmột", "# B", "# C\nba", "[Trống]"])
        #expect(map.blocks.map(\.slideID) == presentation.groups.flatMap(\.slides).map(\.id))
        #expect(map.block(at: offset(of: "[Mục", in: text)) == map.blocks[2])
    }

    @Test("Mọi khối của chữ dựng lại đều ra đúng trang có chữ đó")
    func renderedTextAlwaysMaps() {
        var generator = SystemRandomNumberGenerator()
        let pieces = ["[Câu 1]", "[Câu 2]", "[ĐK]", "[Phần riêng]", "", "", "một", "hai", "//", "ba bốn", "Kết"]
        for _ in 0..<200 {
            let source = (0..<Int.random(in: 0...24, using: &generator))
                .map { _ in pieces.randomElement(using: &generator) ?? "" }.joined(separator: "\n")
            let presentation = song(source)
            let text = LyricsText.render(presentation)
            let map = SlideTextMap(text: text, presentation: presentation)
            for block in map.blocks where !chars(text, block.range).hasPrefix("[") {
                #expect(primary(block.slideID, in: presentation) == chars(text, block.range), "\(source)")
            }
        }
    }
}

/// T1.32: bản đồ dựng lại sau mỗi lần dừng gõ, nên bài rất dài cũng phải nhanh. Chạy riêng (tên có "PerformanceTests").
@Suite("SlideTextMap: hiệu năng", .serialized)
struct SlideTextMapPerformanceTests {
    @Test("Lời 500 trang")
    func fiveHundredPages() {
        let text = (1...50).map { verse in
            "[Câu \(verse)]\n"
                + (1...10).map { "Ngài là Đấng chăn giữ tôi \($0)\nTôi chẳng thiếu thốn gì" }.joined(separator: "\n\n")
        }.joined(separator: "\n\n")
        let presentation = LyricsText.parse(text).makePresentation(fallbackTitle: "Dài", now: fixedDate)
        let clock = ContinuousClock()
        var best = Duration.seconds(10)
        var map = SlideTextMap()
        for _ in 0..<5 {
            let start = clock.now
            map = SlideTextMap(text: text, presentation: presentation)
            best = min(best, start.duration(to: clock.now))
        }
        let milliseconds = Double(best.components.attoseconds) / 1e15 + Double(best.components.seconds) * 1_000
        FileHandle.standardError.write(
            Data(String(format: "ĐO HIỆU NĂNG: SlideTextMap 500 trang %.1f ms\n", milliseconds).utf8))
        #expect(map.blocks.count == 500)
        #if DEBUG
            let budget = Duration.milliseconds(120)
        #else
            let budget = Duration.milliseconds(30)
        #endif
        #expect(best < budget)
    }
}
