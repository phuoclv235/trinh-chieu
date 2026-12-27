import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import Importers

/// TN.2: tệp lời SongSelect. Mẫu tự dựng theo mô tả (chưa có tệp thật), số CCLI và số giấy phép bịa.
@Suite("Nhập tệp lời SongSelect")
struct SongSelectTextTests {
    let importer = SongSelectTextImporter(now: { fixedDate })

    @Test("Dò lỗi T18: có dòng CCLI Song # nhưng không theo bố cục SongSelect thì đọc như lời thường, không báo rỗng")
    func notSongSelectLayoutFallsBack() throws {
        let text = "Chúa là nguồn sống\nTa hát ca ngợi Ngài\nCCLI Song # 0000002"
        let outcome = try importer.importDocuments(from: Data(text.utf8), filename: "loi-thuong.txt")
        let song = try #require(outcome.presentations.first)
        let lyrics = song.groups.flatMap(\.slides).map { LyricsText.slideText($0) }.joined(separator: "\n")
        #expect(lyrics.contains("Chúa là nguồn sống"))
    }

    @Test("Tên, các khối, tác giả tách theo |, CCLI, bản quyền; số giấy phép không lọt vào đâu")
    func sample() throws {
        let data = try fixtureData("SongSelect/bai-thu.txt")
        #expect(ImportRegistry.standard.importer(for: data, filename: "bai-thu.txt") is SongSelectTextImporter)
        let song = try #require(try importer.importDocuments(from: data, filename: "bai-thu.txt").presentations.first)
        #expect(song.title == "Bài Ca Thử Nghiệm")
        #expect(song.song?.authors == ["Tác Giả Bịa", "Nhạc Sĩ Giả"])
        #expect(song.song?.ccli == "0000001")
        #expect(song.song?.copyright == "© 2026 Không có thật")
        #expect(
            song.groups.map(\.label) == [
                GroupLabel(kind: .verse, number: 1), GroupLabel(kind: .chorus), GroupLabel(kind: .verse, number: 2),
            ])
        #expect(song.orderedGroups().map(\.label.kind) == [.verse, .chorus, .verse, .chorus])
        let lyrics = song.groups.flatMap(\.slides).map { LyricsText.slideText($0) }.joined(separator: "\n")
        #expect(!lyrics.contains("CCLI"))
        #expect(!lyrics.contains("Tác Giả Bịa"))
        let json = String(decoding: try DocumentCoding.encode(song), as: UTF8.self)
        #expect(!json.contains("9999999"))
        #expect(!json.contains("License"))
    }

    @Test("Không có chân trang CCLI: do bộ nhập văn bản thường nhận như trước")
    func noFooter() throws {
        let text = "Bài thường\n\nCâu 1\nLời một\n"
        let data = Data(text.utf8)
        #expect(!SongSelectTextImporter.canImport(data, filename: "a.txt"))
        #expect(ImportRegistry.standard.importer(for: data, filename: "a.txt") is PlainLyricsImporter)
        let before = try PlainLyricsImporter(now: { fixedDate }).importDocuments(from: data, filename: "a.txt")
        let after = try ImportRegistry.standard.importDocuments(from: data, filename: "a.txt")
        #expect(before.presentations.map(\.title) == after.presentations.map(\.title))
        #expect(before.presentations.first?.groups.count == after.presentations.first?.groups.count)
    }

    @Test("Nhận dòng CCLI Song # không phân biệt hoa thường, thiếu dấu cách")
    func songNumber() {
        #expect(SongSelectParser.songNumber("CCLI Song # 1234567") == "1234567")
        #expect(SongSelectParser.songNumber("ccli song #7654321") == "7654321")
        #expect(SongSelectParser.songNumber("CCLI Song #") == nil)
        #expect(SongSelectParser.songNumber("CCLI License # 1") == nil)
    }

    @Test("Tệp hỏng: biến thể có hạt giống, không sập")
    func corrupt() throws {
        let sample = try fixtureData("SongSelect/bai-thu.txt")
        for seed in UInt64(1)...4 {
            for variant in CorruptCorpus.all(for: sample, kind: .plainText, seed: seed) {
                do {
                    _ = try ImportRegistry.standard.importDocuments(from: variant.data, filename: "a.txt")
                } catch is ImportError {
                } catch {
                    Issue.record("Lỗi lạ: \(error)")
                }
            }
        }
    }
}
