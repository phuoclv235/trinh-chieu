import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import Importers

/// TN.2: ChordPro. Bài tự đặt, không chép bài có bản quyền.
@Suite("Nhập ChordPro")
struct ChordProTests {
    let importer = ChordProImporter(now: { fixedDate })

    func texts(_ presentation: Presentation) -> [[String]] {
        presentation.groups.map { $0.slides.map { LyricsText.slideText($0) } }
    }

    @Test("Đủ chỉ thị: tên, tác giả, khoá, tempo, CCLI, ba đoạn có nhãn, số trang đúng")
    func fullFile() throws {
        let outcome = try importer.importDocuments(
            from: try fixtureData("ChordPro/bai-thu.cho"), filename: "bai-thu.cho")
        let song = try #require(outcome.presentations.first)
        #expect(outcome.presentations.count == 1)
        #expect(song.title == "Bài Ca Thử Nghiệm")
        #expect(song.song?.authors == ["Tác Giả Bịa", "Nhạc Sĩ Giả"])
        #expect(song.song?.key == "G")
        #expect(song.song?.tempo == 72)
        #expect(song.song?.ccli == "0000001")
        #expect(song.song?.copyright == "© 2026 Không có thật")
        #expect(
            song.groups.map(\.label) == [
                GroupLabel(kind: .verse, number: 1), GroupLabel(kind: .chorus), GroupLabel(kind: .bridge),
            ])
        // Câu 1 có 5 dòng: chia hai trang theo mẫu mặc định 4 dòng.
        #expect(song.groups[0].slides.count == 2)
        #expect(texts(song)[1] == ["A-men, Ha-lê-lu-gia\nVinh hiển thuộc về Ngài"])
        // {chorus} lặp điệp khúc trong thứ tự hát, không nhân đôi nhóm.
        let order = song.orderedGroups().map(\.label.kind)
        #expect(order == [.verse, .chorus, .bridge, .chorus])
        #expect(song.groups.count == 3)
        #expect(outcome.warnings.contains { $0.message.contains("bỏ hợp âm") })
    }

    @Test("stripChords: hai mươi dòng mẫu")
    func stripChords() {
        let cases: [(String, String)] = [
            ("[G]Amazing grace", "Amazing grace"),
            ("Amazing [G]grace", "Amazing grace"),
            ("Amazing grace[D]", "Amazing grace"),
            ("[G][D]Hai hợp âm liền", "Hai hợp âm liền"),
            ("A-[G]men", "A-men"),
            ("Ha-[C]lê-[G]lu-gia", "Ha-lê-lu-gia"),
            ("[N.C.]Hát không đàn", "Hát không đàn"),
            ("Lặp lại [x2]", "Lặp lại x2"),
            ("[]Rỗng", "Rỗng"),
            ("Ngoặc [không đóng", "Ngoặc [không đóng"),
            ("[Am7]Hợp âm bảy", "Hợp âm bảy"),
            ("[G/B]Hợp âm đảo", "Hợp âm đảo"),
            ("[C#m]Thăng thứ", "Thăng thứ"),
            ("[Bb]Giáng", "Giáng"),
            ("[Dsus4]Treo [D]bốn", "Treo bốn"),
            ("[Chorus]", "Chorus"),
            ("Chữ  [G]   thừa   cách", "Chữ thừa cách"),
            ("[G] - [D]", ""),
            ("[Cadd9]Thêm chín", "Thêm chín"),
            ("Không hợp âm nào", "Không hợp âm nào"),
        ]
        for (input, expected) in cases {
            #expect(ChordProParser.stripChords(input) == expected, "\(input)")
        }
    }

    @Test("Dòng chỉ có hợp âm bị bỏ, không sinh trang rỗng; tệp chỉ có hợp âm báo lỗi")
    func chordOnlyLines() throws {
        let text = "{title: Thử}\n[G] [D] [Em]\nLời thật\n[C]\n"
        let parsed = ChordProParser.parse(text)
        #expect(parsed.lyrics.sections.map(\.slides) == [["Lời thật"]])
        let onlyChords = Data("{title: Thử}\n[G] [D]\n[Em] [C]\n".utf8)
        #expect(throws: ImportError.invalidContent(filename: "a.cho", reason: "Tệp chỉ có hợp âm, không có lời.")) {
            try importer.importDocuments(from: onlyChords, filename: "a.cho")
        }
    }

    @Test("{comment: Câu 2} và {c: Chorus} mở đoạn; {comment: chơi nhẹ} bị bỏ")
    func commentLabels() {
        let text = """
            {title: Thử}
            {comment: Câu 2}
            Lời câu hai
            {comment: chơi nhẹ}
            vẫn câu hai

            {c: Chorus}
            Lời điệp khúc
            """
        let parsed = ChordProParser.parse(text)
        #expect(
            parsed.lyrics.sections.map(\.label) == [GroupLabel(kind: .verse, number: 2), GroupLabel(kind: .chorus)])
        #expect(parsed.lyrics.sections[0].slides == ["Lời câu hai\nvẫn câu hai"])
    }

    @Test("new_song: hai bộ trình chiếu, mỗi bộ đúng tên")
    func twoSongs() throws {
        let text = "{title: Bài Một}\nLời một\n{new_song}\n{title: Bài Hai}\nLời hai\n"
        let outcome = try importer.importDocuments(from: Data(text.utf8), filename: "hai.cho")
        #expect(outcome.presentations.map(\.title) == ["Bài Một", "Bài Hai"])
    }

    @Test("Khối tab bị bỏ kèm một cảnh báo; khối không đóng tự đóng có cảnh báo; chỉ thị thiếu } thành lời")
    func tabsAndUnclosed() {
        let text = """
            {title: Thử}
            {start_of_tab}
            e|---0---|
            {end_of_tab}
            {start_of_chorus}
            Điệp khúc không đóng
            {start_of_verse}
            Câu sau
            {title thiếu ngoặc
            """
        let parsed = ChordProParser.parse(text)
        #expect(parsed.warnings.filter { $0.message.contains("tab") }.count == 1)
        #expect(parsed.warnings.contains { $0.message.contains("chưa được đóng") })
        #expect(parsed.warnings.contains { $0.message.contains("thiếu dấu") })
        #expect(parsed.lyrics.sections.map(\.slides) == [["Điệp khúc không đóng"], ["Câu sau\n{title thiếu ngoặc"]])
    }

    @Test("canImport: nhị phân đuôi .pro sai; .txt có {title:} đúng; .txt thường sai")
    func detection() throws {
        var binary = Data([0x0A, 0x05, 0x00, 0x01, 0x02])
        binary.append(Data("{title: x}".utf8))
        #expect(!ChordProImporter.canImport(binary, filename: "bai.pro"))
        #expect(ChordProImporter.canImport(Data("{title: Thử}\nLời".utf8), filename: "bai.txt"))
        #expect(!ChordProImporter.canImport(try fixtureData("Lyrics/01-nhan-ngoac-vuong.txt"), filename: "bai.txt"))
        #expect(
            ImportRegistry.standard.importer(for: Data("{title: Thử}\nLời".utf8), filename: "a.txt") is ChordProImporter
        )
        #expect(ImportRegistry.standard.importer(for: binary, filename: "a.pro") == nil)
    }

    @Test("Bảng mã: UTF-8 có BOM, UTF-16, Windows-1258 đúng dấu")
    func encodings() throws {
        let text = "{title: Ngợi khen Chúa}\nHội Thánh hát mừng\n"
        var bom = Data([0xEF, 0xBB, 0xBF])
        bom.append(Data(text.utf8))
        var utf16 = Data([0xFF, 0xFE])
        utf16.append(try #require(text.data(using: .utf16LittleEndian)))
        for data in [bom, utf16] {
            let song = try #require(try importer.importDocuments(from: data, filename: "a.cho").presentations.first)
            #expect(song.title == "Ngợi khen Chúa")
            #expect(texts(song) == [["Hội Thánh hát mừng"]])
        }
        // Windows-1258: "Chúa" = C h 0xFA a.
        let legacy = Data("{title: Ch".utf8) + Data([0xFA]) + Data("a}\nLoi\n".utf8)
        let song = try #require(try importer.importDocuments(from: legacy, filename: "a.cho").presentations.first)
        #expect(song.title == "Chúa")
    }

    @Test("Tệp hỏng: 200 biến thể có hạt giống, không sập, kết quả hoặc ImportError")
    func corrupt() throws {
        let sample = try fixtureData("ChordPro/bai-thu.cho")
        var count = 0
        for seed in UInt64(1)...4 {
            for variant in CorruptCorpus.all(for: sample, kind: .plainText, seed: seed) {
                count += 1
                do {
                    _ = try ImportRegistry.standard.importDocuments(from: variant.data, filename: "a.cho")
                } catch is ImportError {
                } catch {
                    Issue.record("Lỗi lạ: \(error)")
                }
            }
        }
        #expect(count > 0)
    }
}

/// TN.2: tệp ChordPro lớn. Chạy riêng (tên có "PerformanceTests").
@Suite("Nhập ChordPro: hiệu năng", .serialized)
struct ChordProPerformanceTests {
    @Test("Tệp ChordPro 5 000 dòng dưới 300 ms (bản debug; đặc tả 100 ms)")
    func fiveThousandLines() throws {
        var text = "{title: Dài}\n"
        for index in 0..<5_000 {
            text += index % 6 == 5 ? "\n" : "[G]Dòng [D]lời số \(index) của [Em]bài\n"
        }
        let clock = ContinuousClock()
        let start = clock.now
        let outcome = try ChordProImporter().importDocuments(from: Data(text.utf8), filename: "dai.cho")
        let elapsed = start.duration(to: clock.now)
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: ChordPro 5000 dòng \(elapsed)\n".utf8))
        #expect(!outcome.presentations.isEmpty)
        #expect(elapsed < .milliseconds(300))
    }
}
