import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import Importers

/// TN.3 PR 1: bóc chữ RTF và nhập ProPresenter 6. Mẫu dựng trong mã test, lời là câu bịa.
@Suite("Bóc chữ RTF (TN.3)")
struct RTFPlainTextTests {
    static let cases: [(name: String, rtf: String, expected: String?)] = [
        ("chữ thường", #"{\rtf1\ansi Xin chao}"#, "Xin chao"),
        ("par", #"{\rtf1 Dong mot\par Dong hai}"#, "Dong mot\nDong hai"),
        ("line", #"{\rtf1 A\line B}"#, "A\nB"),
        ("sect", #"{\rtf1 A\sect B}"#, "A\nB"),
        ("tab", #"{\rtf1 A\tab B}"#, "A B"),
        ("\\u tiếng Việt", #"{\rtf1\uc1 Ng\u432?\u7901?i}"#, "Người"),
        ("\\u số âm", #"{\rtf1\uc1 \u-4064?}"#, "\u{F020}"),
        ("\\uc0", #"{\rtf1\uc0 \u7893 n}"#, "ổn"),
        ("\\uc2 với \\'hh", #"{\rtf1\uc2 \u7889\'3f\'3fx}"#, "ốx"),
        ("cặp thay thế", #"{\rtf1\uc1 \u-10179?\u-8704?}"#, "😀"),
        ("\\'hh 1258", #"{\rtf1\ansi\ansicpg1258 \'d0\'e2y}"#, "Đây"),
        ("\\'hh 1258 dấu ghép", #"{\rtf1\ansicpg1258 Vi\'ea\'f2t}"#, "Việt"),
        ("\\'hh 1252", #"{\rtf1\ansi\ansicpg1252 Caf\'e9 \'93x\'94}"#, "Café “x”"),
        ("\\'hh 65001", #"{\rtf1\ansicpg65001 \'c3\'a0}"#, "à"),
        ("bảng mã lạ thành 1252", #"{\rtf1\ansicpg9999 \'e9}"#, "é"),
        ("fonttbl", #"{\rtf1{\fonttbl{\f0 Helvetica;}}\f0 Loi}"#, "Loi"),
        ("colortbl", #"{\rtf1{\colortbl;\red0\green0\blue0;}Loi}"#, "Loi"),
        ("nhóm \\*", #"{\rtf1{\*\expandedcolortbl;;}Loi{\*\bkmk x} tiep}"#, "Loi tiep"),
        ("stylesheet, info", #"{\rtf1{\stylesheet{\s0 Normal;}}{\info{\title T}}Loi}"#, "Loi"),
        ("pict", #"{\rtf1 A{\pict\pngblip 89504e47}B}"#, "AB"),
        ("thoát", #"{\rtf1 \\ \{ \}}"#, "\\ { }"),
        ("ký hiệu", #"{\rtf1 a\~b\-c\_d}"#, "a\u{A0}bc-d"),
        ("ngoặc không đóng", #"{\rtf1 Loi {\b dam"#, "Loi dam"),
        ("ngoặc đóng thừa", #"{\rtf1 A}}} B"#, "A B"),
        ("dòng trống thừa", #"{\rtf1 A\par\par\par\par\par B}"#, "A\n\n\nB"),
        ("khoảng trắng cuối dòng", #"{\rtf1 A   \par B\tab}"#, "A\nB"),
        ("rỗng", #"{\rtf1}"#, ""),
        ("không phải RTF", "Xin chao", nil),
        ("chuỗi rỗng", "", nil),
        (
            "cocoa thật",
            #"{\rtf1\ansi\ansicpg1252\uc0\cocoartf2580{\fonttbl\f0\fswiss Helvetica;}"#
                + #"{\colortbl;\red255\green255\blue255;}\pard\qc\f0\fs120\cf1 Ch\u250 a l\u224  Vua\par N\u7841 i}"#,
            "Chúa là Vua\nNại"
        ),
    ]

    @Test("Bảng mẫu RTF", arguments: 0..<cases.count)
    func table(_ index: Int) {
        let sample = Self.cases[index]
        let result = RTFPlainText.text(from: Data(sample.rtf.utf8))
        #expect(result == sample.expected, "\(sample.name)")
    }

    @Test("Lồng sâu 1 000 tầng dừng ở trần, không sập")
    func deepNesting() {
        let rtf = #"{\rtf1 A"# + String(repeating: "{", count: 1_000) + "B" + String(repeating: "}", count: 1_000)
        let text = RTFPlainText.text(from: Data(rtf.utf8))
        #expect(text == "A")
    }

    @Test("Đầu vào 3 MB bị cắt ở trần, kết quả có trần")
    func oversized() {
        let body = String(repeating: #"Loi bai hat\par "#, count: 250_000)
        let data = Data((#"{\rtf1 "# + body + "}").utf8)
        #expect(data.count > 3_000_000)
        let start = Date()
        let text = RTFPlainText.text(from: data) ?? ""
        #expect(text.count <= RTFPlainText.Limits().maxOutputCharacters)
        #expect(!text.isEmpty)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test("RTF hỏng: 300 biến thể không sập, mỗi mẫu dưới 1 giây")
    func corrupt() {
        let sample = Data(Self.cases[29].rtf.utf8)
        var variants: [CorruptVariant] = []
        var seed: UInt64 = 1
        while variants.count < 300 {
            variants += CorruptCorpus.variants(of: sample, seed: seed)
            seed += 1
        }
        var slow: [String] = []
        for variant in variants.prefix(300) {
            let start = Date()
            _ = RTFPlainText.text(from: variant.data)
            if Date().timeIntervalSince(start) > 1 { slow.append(variant.name) }
        }
        #expect(slow.isEmpty, "\(slow)")
    }
}

@Suite("Nhập ProPresenter 6 (TN.3)")
struct ProPresenter6Tests {
    static let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
    let importer = ProPresenter6Importer(now: { ProPresenter6Tests.fixedDate })

    static func base64(_ text: String) -> String { Data(text.utf8).base64EncodedString() }

    static func textElement(rtf: String?, plain: String?) -> String {
        var strings = ""
        if let plain { strings += #"<NSString rvXMLIvarName="PlainText">\#(base64(plain))</NSString>"# }
        if let rtf { strings += #"<NSString rvXMLIvarName="RTFData">\#(base64(rtf))</NSString>"# }
        return #"<RVTextElement displayName="Default">\#(strings)</RVTextElement>"#
    }

    static func slide(_ elements: String, enabled: Bool = true) -> String {
        #"""
        <RVDisplaySlide enabled="\#(enabled)" uuid="\#(UUID().uuidString)">
        <array rvXMLIvarName="displayElements">\#(elements)</array></RVDisplaySlide>
        """#
    }

    static func group(_ name: String, uuid: String, slides: [String]) -> String {
        #"""
        <RVSlideGrouping name="\#(name)" uuid="\#(uuid)" color="0 0 0 0">
        <array rvXMLIvarName="slides">\#(slides.joined())</array></RVSlideGrouping>
        """#
    }

    static func document(groups: [String], arrangements: String = "", attributes: String = "") -> Data {
        let xml = #"""
            <?xml version="1.0" encoding="utf-8"?>
            <RVPresentationDocument height="1080" width="1920" versionNumber="600" \#(attributes)>
            <array rvXMLIvarName="groups">\#(groups.joined())</array>
            <array rvXMLIvarName="arrangements">\#(arrangements)</array>
            </RVPresentationDocument>
            """#
        return Data(xml.utf8)
    }

    static func rtf(_ text: String) -> String {
        #"{\rtf1\ansi\ansicpg1252{\fonttbl\f0 Helvetica;}\f0 "# + text + "}"
    }

    static let verseID = "AAAA-1"
    static let chorusID = "BBBB-2"
    static let bridgeID = "CCCC-3"

    /// 3 nhóm, 5 trang bật, một trang tắt, một trang chỉ có ảnh.
    static var standard: Data {
        let verse = group(
            "Verse 1", uuid: verseID,
            slides: [
                slide(
                    textElement(rtf: rtf(#"Ng\uc1\u432?\u7901?i th\u7913? nh\u7845?t\par d\u242?ng hai"#), plain: nil)),
                slide(textElement(rtf: rtf("Trang hai"), plain: nil)),
                slide(textElement(rtf: rtf("Trang tat"), plain: nil), enabled: false),
            ])
        let chorus = group(
            "Chorus", uuid: chorusID,
            slides: [
                slide(textElement(rtf: rtf("Diep khuc"), plain: nil) + textElement(rtf: rtf("khoi hai"), plain: nil)),
                slide(#"<RVMediaCue displayName="anh"/>"#),
            ])
        let bridge = group(
            "Kết thúc đặc biệt", uuid: bridgeID,
            slides: [slide(textElement(rtf: nil, plain: "Chi co chu thuong"))])
        let arrangement = #"""
            <RVSongArrangement name="Buổi nhóm" uuid="X"><array rvXMLIvarName="groupIDs">
            <NSMutableString>\#(verseID)</NSMutableString><NSMutableString>\#(chorusID)</NSMutableString>
            <NSMutableString>\#(verseID)</NSMutableString><NSMutableString>MISSING</NSMutableString>
            </array></RVSongArrangement>
            """#
        let attributes =
            #"CCLISongTitle="Bai Hat Thu" CCLIAuthor="Tac Gia" CCLIArtistCredits="Ca Doan" "#
            + #"CCLISongNumber="1234567" CCLICopyrightYear="2001" CCLIPublisher="Nha Xuat Ban""#
        return document(groups: [verse, chorus, bridge], arrangements: arrangement, attributes: attributes)
    }

    @Test("Tệp dựng: đúng nhóm, trang, thông tin bài, thứ tự hát và cảnh báo")
    func standardFile() throws {
        let data = Self.standard
        #expect(ProPresenter6Importer.canImport(data, filename: "bai.pro6"))
        let outcome = try importer.importDocuments(from: data, filename: "bai.pro6")
        let presentation = try #require(outcome.presentations.first)
        #expect(presentation.title == "Bai Hat Thu")
        #expect(presentation.kind == .song)
        #expect(presentation.song?.authors == ["Tac Gia", "Ca Doan"])
        #expect(presentation.song?.ccli == "1234567")
        #expect(presentation.song?.copyright == "2001 Nha Xuat Ban")
        #expect(presentation.groups.count == 3)
        #expect(presentation.groups[0].label == GroupLabel(kind: .verse, number: 1))
        #expect(presentation.groups[1].label == GroupLabel(kind: .chorus))
        #expect(presentation.groups[2].label == GroupLabel(kind: .custom, custom: "Kết thúc đặc biệt"))
        let texts = presentation.groups.map { $0.slides.map(\.plainText) }
        #expect(texts == [["Người thứ nhất\ndòng hai", "Trang hai"], ["Diep khuc\nkhoi hai"], ["Chi co chu thuong"]])
        #expect(outcome.warnings.map(\.message) == ["Đã bỏ 1 trang không có chữ."])
        let arrangement = try #require(presentation.arrangements.first)
        #expect(arrangement.name == "Buổi nhóm")
        let ids = presentation.groups.map(\.id)
        #expect(arrangement.groupIDs == [ids[0], ids[1], ids[0]])
        #expect(presentation.activeArrangementID == arrangement.id)
    }

    @Test("Thiếu RTFData dùng PlainText; thiếu cả hai thì trang bị bỏ")
    func fallbacks() throws {
        let data = Self.document(groups: [
            Self.group(
                "", uuid: "G1",
                slides: [
                    Self.slide(Self.textElement(rtf: nil, plain: "Chu thuong\r\nDong hai")),
                    Self.slide(Self.textElement(rtf: nil, plain: nil)),
                    Self.slide(Self.textElement(rtf: "khong phai rtf", plain: nil)),
                ])
        ])
        let outcome = try importer.importDocuments(from: data, filename: "Ten Tep.pro6")
        let presentation = try #require(outcome.presentations.first)
        #expect(presentation.title == "Ten Tep")
        #expect(presentation.groups.count == 1)
        #expect(presentation.groups[0].label == GroupLabel(kind: .verse, number: 1))
        #expect(presentation.groups[0].slides.map(\.plainText) == ["Chu thuong\nDong hai"])
        #expect(outcome.warnings.map(\.message) == ["Đã bỏ 2 trang không có chữ."])
        #expect(presentation.arrangements.first?.name == "Mặc định")
    }

    @Test("Không có trang chữ nào: lỗi rỗng; gốc khác: không nhận")
    func emptyAndForeign() {
        let empty = Self.document(groups: [Self.group("V", uuid: "1", slides: [Self.slide("")])])
        #expect(throws: ImportError.self) { try importer.importDocuments(from: empty, filename: "a.pro6") }
        let openLyrics = Data(#"<?xml version="1.0"?><song xmlns="http://openlyrics.info"><lyrics/></song>"#.utf8)
        #expect(!ProPresenter6Importer.canImport(openLyrics, filename: "a.xml"))
        #expect(!ProPresenter6Importer.canImport(Data("Câu 1\nLời".utf8), filename: "a.txt"))
        #expect(ImportRegistry.standard.importer(for: Self.standard, filename: "a.pro6") is ProPresenter6Importer)
    }

    @Test("Tệp hỏng: lỗi có kiểu hoặc kết quả hợp lệ, không sập")
    func corrupt() {
        var violations: [String] = []
        for variant in CorruptCorpus.variants(of: Self.standard) {
            let (outcome, measurement) = CorpusBudget.measure { () -> Result<ImportOutcome, any Error> in
                Result { try ImportRegistry.standard.importDocuments(from: variant.data, filename: "bai.pro6") }
            }
            if !measurement.isWithin(limitSeconds: CorpusBudget.coreFileSeconds) {
                violations.append("\(variant): \(measurement)")
            }
            if case .failure(let error) = outcome, !(error is ImportError) {
                violations.append("\(variant): \(error)")
            }
        }
        #expect(violations.isEmpty, "\(violations)")
    }
}
