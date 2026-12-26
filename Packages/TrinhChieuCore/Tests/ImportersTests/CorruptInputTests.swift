import CorruptCorpus
import Foundation
import Scripture
import Testing

@testable import Importers

/// TR.6 PR 1: mọi bộ nhập chạy qua bộ tệp hỏng chuẩn. Hợp đồng: trả kết quả hợp lệ hoặc lỗi có kiểu, trong 2 giây mỗi
/// tệp, đỉnh bộ nhớ không tăng quá 200 MB, không sập.
@Suite("Bộ nhập với tệp hỏng (TR.6)", .serialized)
struct CorruptInputTests {
    /// Chạy một biến thể qua bộ nhập lời bài hát; trả mô tả lỗi hợp đồng (`nil` khi đạt).
    private func checkDocument(_ variant: CorruptVariant, filename: String) -> String? {
        let (outcome, measurement) = CorpusBudget.measure { () -> Result<ImportOutcome, any Error> in
            Result { try testRegistry.importDocuments(from: variant.data, filename: filename) }
        }
        return contractViolation(outcome, measurement, variant: variant, filename: filename) { error in
            error is ImportError
        }
    }

    /// Chạy một biến thể qua bộ nhập Kinh Thánh.
    private func checkBible(_ variant: CorruptVariant, filename: String) -> String? {
        let (outcome, measurement) = CorpusBudget.measure { () -> Result<BibleImportOutcome, any Error> in
            Result { try BibleImportRegistry.standard.importBible(files: [(variant.data, filename)]) }
        }
        return contractViolation(outcome, measurement, variant: variant, filename: filename) { error in
            error is ImportError || error is ScriptureError
        }
    }

    private func contractViolation<Value>(
        _ outcome: Result<Value, any Error>, _ measurement: CorpusBudget.Measurement, variant: CorruptVariant,
        filename: String, isTyped: (any Error) -> Bool
    ) -> String? {
        if !measurement.isWithin(limitSeconds: CorpusBudget.coreFileSeconds) {
            return "\(filename) / \(variant): vượt thời hạn hoặc bộ nhớ (\(measurement))"
        }
        if case .failure(let error) = outcome, !isTyped(error) {
            return "\(filename) / \(variant): lỗi không có kiểu \(type(of: error)): \(error)"
        }
        return nil
    }

    @Test("Lời bài hát văn bản: mọi biến thể của mọi tệp mẫu")
    func plainLyrics() throws {
        var violations: [String] = []
        for name in try fixtureNames(in: "Lyrics") {
            let sample = try fixtureData("Lyrics/\(name)")
            for variant in CorruptCorpus.variants(of: sample) {
                if let violation = checkDocument(variant, filename: name) { violations.append(violation) }
            }
        }
        let shared =
            CorruptCorpus.foreignFormats() + CorruptCorpus.oversizedHeaders() + CorruptCorpus.pathologicalText()
        for variant in shared {
            if let violation = checkDocument(variant, filename: "loi-bai-hat.txt") { violations.append(violation) }
        }
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
    }

    @Test("OpenLyrics: mọi biến thể của mọi tệp mẫu, XML bệnh lý")
    func openLyrics() throws {
        var violations: [String] = []
        for name in try fixtureNames(in: "OpenLyrics") {
            let sample = try fixtureData("OpenLyrics/\(name)")
            for variant in CorruptCorpus.variants(of: sample) {
                if let violation = checkDocument(variant, filename: name) { violations.append(violation) }
            }
        }
        let shared =
            CorruptCorpus.foreignFormats() + CorruptCorpus.oversizedHeaders() + CorruptCorpus.pathologicalXML()
            + [Self.deepXML(name: "openlyrics-sau", open: Self.openLyricsOpen, element: "verse", close: "</song>")]
        for variant in shared {
            if let violation = checkDocument(variant, filename: "bai-hat.xml") { violations.append(violation) }
        }
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
    }

    @Test("Kinh Thánh OSIS, Zefania, USFM: mọi biến thể, XML bệnh lý")
    func bibles() throws {
        var violations: [String] = []
        for name in try fixtureNames(in: "Bible") {
            let sample = try fixtureData("Bible/\(name)")
            for variant in CorruptCorpus.variants(of: sample) {
                if let violation = checkBible(variant, filename: name) { violations.append(violation) }
            }
        }
        let shared =
            CorruptCorpus.foreignFormats() + CorruptCorpus.oversizedHeaders() + CorruptCorpus.pathologicalXML()
            + CorruptCorpus.pathologicalText() + [
                Self.deepXML(name: "osis-sau", open: "<osis><osisText>", element: "div", close: "</osisText></osis>"),
                Self.deepXML(name: "zefania-sau", open: "<XMLBIBLE>", element: "BIBLEBOOK", close: "</XMLBIBLE>"),
                CorruptVariant(name: "usfm-chuong-lon", data: Data("\\id GEN\n\\c 99999999999\n\\v 1 Câu\n".utf8)),
                CorruptVariant(name: "usfm-cau-am", data: Data("\\id GEN\n\\c 1\n\\v -5 Câu\n\\v 0 Câu\n".utf8)),
            ]
        for variant in shared {
            if let violation = checkBible(variant, filename: "ban-dich.xml") { violations.append(violation) }
        }
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
    }

    @Test("XML lồng quá sâu bị từ chối bằng lỗi có kiểu, không tràn ngăn xếp")
    func deepXMLRejected() {
        let variant = Self.deepXML(name: "sau", open: Self.openLyricsOpen, element: "verse", close: "</song>")
        #expect(throws: ImportError.self) {
            try testRegistry.importDocuments(from: variant.data, filename: "sau.xml")
        }
    }

    @Test("Rà trước XML: tệp thật (UTF-8 và UTF-16) qua; thực thể, lồng sâu, thẻ quá dài bị chặn trước libxml2")
    func xmlPreflight() throws {
        for name in try fixtureNames(in: "OpenLyrics") {
            let data = try fixtureData("OpenLyrics/\(name)")
            try XMLText.preflight(data, filename: name)
            let text = try #require(String(data: data, encoding: .utf8))
            let utf16 = try #require(text.data(using: .utf16LittleEndian))
            try XMLText.preflight(utf16, filename: name)
        }
        for name in try fixtureNames(in: "Bible") where name.hasSuffix(".xml") {
            try XMLText.preflight(try fixtureData("Bible/\(name)"), filename: name)
        }
        for variant in CorruptCorpus.pathologicalXML() {
            #expect(throws: ImportError.self, "\(variant)") {
                try XMLText.preflight(variant.data, filename: "x.xml")
            }
        }
        // UTF-8 hỏng trong tên thẻ làm Foundation trên Linux sập: bị chặn. Tệp khai báo bảng mã khác thì để libxml2
        // chuyển mã.
        let brokenName = Data("<?xml version=\"1.0\"?><song><ver".utf8) + Data([0xC0, 0xAF]) + Data("se/></song>".utf8)
        #expect(throws: ImportError.self) { try XMLText.preflight(brokenName, filename: "x.xml") }
        #expect(throws: ImportError.self) {
            try testRegistry.importDocuments(from: brokenName, filename: "x.xml")
        }
        let latin1Head = Data("<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?><s a=\"".utf8)
        let latin1 = latin1Head + Data([0xE9]) + Data("\"/>".utf8)
        try XMLText.preflight(latin1, filename: "x.xml")
        #expect(XMLText.declaresUTF8(Data("<?xml version='1.0' encoding='UTF-8'?><a/>".utf8)))
        #expect(XMLText.declaresUTF8(Data("<a/>".utf8)))
        #expect(!XMLText.declaresUTF8(Data("<?xml version=\"1.0\" encoding = \"windows-1258\"?><a/>".utf8)))
        // `<!ENTITY` trong chú thích hay CDATA không phải khai báo; thẻ trong chú thích không tính tầng.
        let comments = String(repeating: "<!-- <b> -->", count: 600)
        let commented = "<a><!-- <!ENTITY x \"y\"> --><![CDATA[<!ENTITY z>]]>" + comments + "</a>"
        try XMLText.preflight(Data(commented.utf8), filename: "x.xml")
        try XMLText.preflight(try #require(commented.data(using: .utf16LittleEndian)), filename: "x.xml")
        #expect(throws: ImportError.self) {
            try XMLText.preflight(Data("<!DOCTYPE a [<!ENTITY x \"y\">]><a/>".utf8), filename: "x.xml")
        }
        // Chuỗi `<` không bao giờ đóng: không chậm bậc hai.
        let stopwatch = CorpusBudget.Stopwatch()
        _ = try? XMLText.preflight(Data(repeating: UInt8(ascii: "<"), count: 2_000_000), filename: "x.xml")
        #expect(stopwatch.stop().isWithin(limitSeconds: CorpusBudget.coreFileSeconds))
    }

    @Test("Dò lỗi T28, T29: UTF-16 có chữ mang byte < vẫn qua; UTF-16 hỏng và chỉ thị xử lý chứa > bị chặn")
    func xmlPreflightUTF16AndInstructions() throws {
        // U+3C3C "㰼" có cả hai byte là `<`: trước đây 300 chữ này bị tính là 600 thẻ mở.
        let many = "<a>" + String(repeating: "\u{3C3C}", count: 300) + "</a>"
        try XMLText.preflight(try #require(many.data(using: .utf16LittleEndian)), filename: "x.xml")
        try XMLText.preflight(try #require(many.data(using: .utf16BigEndian)), filename: "x.xml")
        try XMLText.preflight(
            Data([0xFF, 0xFE]) + (try #require(many.data(using: .utf16LittleEndian))), filename: "x.xml")
        // Nửa cặp thay thế lẻ loi (D800) giữa tệp UTF-16.
        let broken =
            try #require("<a>".data(using: .utf16LittleEndian)) + Data([0x00, 0xD8])
            + (try #require("</a>".data(using: .utf16LittleEndian)))
        #expect(throws: ImportError.self) { try XMLText.preflight(broken, filename: "x.xml") }
        #expect(throws: ImportError.self) { try testRegistry.importDocuments(from: broken, filename: "x.xml") }
        let sneaky = "<?a > <!-- ?><!DOCTYPE a [<!ENTITY x \"y\">]> --><a/>"
        #expect(throws: ImportError.self) { try XMLText.preflight(Data(sneaky.utf8), filename: "x.xml") }
        try XMLText.preflight(Data("<?xml version=\"1.0\"?><?style a>b?><a/>".utf8), filename: "x.xml")
    }

    @Test("Nhập từ đĩa: đường dẫn khó không làm hỏng các tệp còn lại")
    func importFilesWithOddPaths() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CorruptInputTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sample = try fixtureData("Lyrics/01-nhan-ngoac-vuong.txt")
        let oddities = try CorruptCorpus.writeFileSystemOddities(in: directory, fileExtension: "txt", content: sample)
        let report = await testRegistry.importFiles(at: oddities.map(\.url))
        #expect(report.files.count == oddities.count)
        for (oddity, file) in zip(oddities, report.files) {
            switch file.result {
            case .success:
                #expect(oddity.isReadable, "\(oddity) không đọc được mà vẫn nhập thành công")
            case .failure(let error):
                #expect(!oddity.isReadable, "\(oddity) đọc được mà nhập lỗi: \(error)")
            }
        }
    }

    // MARK: - Mẫu XML lồng sâu đúng phần tử gốc, để đi tới tận bộ phân tích của từng định dạng.

    static let openLyricsOpen =
        "<song xmlns=\"http://openlyrics.info/namespace/2009/song\" version=\"0.9\"><properties><titles>"
        + "<title>Sâu</title></titles></properties><lyrics>"

    static func deepXML(name: String, open: String, element: String, close: String) -> CorruptVariant {
        let depth = 20_000
        let body = String(repeating: "<\(element)>", count: depth) + String(repeating: "</\(element)>", count: depth)
        let closing = element == "verse" ? "</lyrics>" + close : close
        return CorruptVariant(
            name: name, data: Data(("<?xml version=\"1.0\"?>" + open + body + closing).utf8), fileExtension: "xml")
    }
}
