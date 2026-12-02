import Foundation

/// Một biến thể tệp hỏng: tên ổn định để báo lỗi trong test, và nội dung.
public struct CorruptVariant: Sendable, CustomStringConvertible {
    /// Tên ngắn, không dấu, ổn định giữa các lần chạy: `cat-cut-50`, `dao-byte-1`, `png-60000`.
    public var name: String
    public var data: Data
    /// Phần mở rộng nên dùng khi ghi ra đĩa (`nil`: giữ phần mở rộng của tệp mẫu).
    public var fileExtension: String?

    public init(name: String, data: Data, fileExtension: String? = nil) {
        self.name = name
        self.data = data
        self.fileExtension = fileExtension
    }

    public var description: String { "\(name) (\(data.count) byte)" }
}

/// Bộ tệp hỏng chuẩn (TR.6 PR 1, `plans/do-ben/TR.6-chiu-loi-tep-va-thiet-bi.md` mục 2).
///
/// Mọi biến thể sinh ra từ tệp mẫu đã có trong kho cộng vài phần đầu tệp tự dựng, có hạt giống: cùng hạt giống cho
/// cùng byte trên mọi máy, nên một lỗi tìm thấy ở CI tái hiện được ở máy khác. Không commit tệp sinh ra; test ghi
/// vào thư mục tạm khi cần đường dẫn thật.
///
/// Dùng cho mọi đường đọc tệp: bộ nhập, bộ giải mã tài liệu, thư viện, gói mang đi, và (ở gói TrinhChieuMedia) ảnh,
/// video, nhạc. Hợp đồng chung cho bên được thử: trả lỗi có kiểu hoặc dữ liệu hợp lệ, trong thời hạn, không sập.
public enum CorruptCorpus {
    /// Hạt giống mặc định ("tr6").
    public static let defaultSeed: UInt64 = 0x7472_36

    /// Các tỉ lệ cắt cụt (phần trăm số byte giữ lại).
    public static let truncationPercents = [10, 50, 99]

    /// Biến thể sinh từ một tệp mẫu hợp lệ:
    ///
    /// - `rong`: 0 byte.
    /// - `cat-cut-10`, `cat-cut-50`, `cat-cut-99`: giữ 10%, 50%, 99% số byte đầu.
    /// - `dao-byte-1`: đổi ngẫu nhiên 1% số byte (ít nhất 1 byte).
    /// - `duoi-rac`: nửa đầu đúng, nửa sau là byte ngẫu nhiên.
    /// - `lap-dau`: phần đầu tệp lặp lại hai lần (tệp ghép nhầm).
    /// - `chi-rac`: toàn byte ngẫu nhiên cùng độ dài.
    ///
    /// Tệp mẫu rỗng chỉ cho biến thể `rong`.
    public static func variants(of sample: Data, seed: UInt64 = defaultSeed) -> [CorruptVariant] {
        var random = SeededRandom(seed: seed)
        var result = [CorruptVariant(name: "rong", data: Data())]
        guard !sample.isEmpty else { return result }
        let bytes = [UInt8](sample)
        for percent in truncationPercents {
            let kept = max(0, min(bytes.count - 1, bytes.count * percent / 100))
            result.append(CorruptVariant(name: "cat-cut-\(percent)", data: Data(bytes[0..<kept])))
        }
        var flipped = bytes
        let flips = max(1, bytes.count / 100)
        for _ in 0..<flips {
            let position = Int(random.next(below: UInt64(flipped.count)))
            // XOR với số khác 0 nên byte chắc chắn đổi.
            flipped[position] ^= UInt8(1 + random.next(below: 255))
        }
        result.append(CorruptVariant(name: "dao-byte-1", data: Data(flipped)))
        let half = bytes.count / 2
        var garbageTail = Array(bytes[0..<half])
        garbageTail.append(contentsOf: random.bytes(count: bytes.count - half))
        result.append(CorruptVariant(name: "duoi-rac", data: Data(garbageTail)))
        let head = Array(bytes[0..<max(1, half)])
        result.append(CorruptVariant(name: "lap-dau", data: Data(head + bytes)))
        result.append(CorruptVariant(name: "chi-rac", data: Data(random.bytes(count: bytes.count))))
        return result
    }

    /// Nội dung đúng của một định dạng khác, dùng làm "định dạng lạ" cho bất kỳ bộ đọc nào (văn bản mang đuôi `.mp4`,
    /// ảnh PNG mang đuôi `.json`...). Mỗi biến thể ghi phần mở rộng thật của nó; test tự đặt đuôi sai khi ghi ra đĩa.
    public static func foreignFormats(seed: UInt64 = defaultSeed) -> [CorruptVariant] {
        var random = SeededRandom(seed: seed ^ 0xF0)
        return [
            CorruptVariant(name: "van-ban", data: Data("Lời bài hát\nCa ngợi Chúa\n".utf8), fileExtension: "txt"),
            CorruptVariant(name: "png-nho", data: SyntheticHeaders.tinyPNG(), fileExtension: "png"),
            CorruptVariant(name: "mp4-dau", data: SyntheticHeaders.mp4Header(durationSeconds: 5), fileExtension: "mp4"),
            CorruptVariant(name: "mp3-dau", data: SyntheticHeaders.mp3Header(), fileExtension: "mp3"),
            CorruptVariant(name: "wav-dau", data: SyntheticHeaders.wavHeader(dataBytes: 64), fileExtension: "wav"),
            CorruptVariant(name: "zip-rong", data: SyntheticHeaders.emptyZIP(), fileExtension: "zip"),
            CorruptVariant(name: "pdf-dau", data: Data("%PDF-1.7\n%âãÏÓ\n".utf8), fileExtension: "pdf"),
            CorruptVariant(name: "sqlite-dau", data: SyntheticHeaders.sqliteHeader(), fileExtension: "sqlite"),
            CorruptVariant(name: "json-mang", data: Data("[1, 2, 3]".utf8), fileExtension: "json"),
            CorruptVariant(name: "json-null", data: Data("null".utf8), fileExtension: "json"),
            CorruptVariant(name: "xml-la", data: Data("<?xml version=\"1.0\"?><a><b/></a>".utf8), fileExtension: "xml"),
            CorruptVariant(name: "utf8-hong", data: Data([0x41, 0xC3, 0x28, 0xE2, 0x82, 0xFF, 0xFE, 0x0A])),
            CorruptVariant(name: "chi-bom", data: Data([0xEF, 0xBB, 0xBF])),
            CorruptVariant(name: "utf16-le-bom", data: Data([0xFF, 0xFE, 0x41, 0x00, 0x0A])),
            CorruptVariant(name: "byte-0", data: Data(repeating: 0, count: 4_096)),
            CorruptVariant(name: "nhi-phan", data: Data(random.bytes(count: 4_096)), fileExtension: "bin"),
        ]
    }

    /// Phần đầu tệp khai báo kích thước cực lớn mà không có dữ liệu: bộ đọc tin phần đầu mà cấp phát theo đó sẽ
    /// hết bộ nhớ hoặc treo.
    public static func oversizedHeaders() -> [CorruptVariant] {
        [
            CorruptVariant(
                name: "png-60000", data: SyntheticHeaders.pngHeader(width: 60_000, height: 60_000),
                fileExtension: "png"),
            CorruptVariant(
                name: "mp4-1e9-giay", data: SyntheticHeaders.mp4Header(durationSeconds: 1_000_000_000),
                fileExtension: "mp4"),
            CorruptVariant(
                name: "wav-4gb", data: SyntheticHeaders.wavHeader(dataBytes: 0xFFFF_FFF0), fileExtension: "wav"),
            CorruptVariant(
                name: "mp3-id3-lon", data: SyntheticHeaders.mp3Header(id3Size: 0x0FFF_FFFF), fileExtension: "mp3"),
        ]
    }

    /// Văn bản JSON bệnh lý: lồng sâu (bộ giải mã đệ quy có thể tràn ngăn xếp), chuỗi rất dài, số rất lớn.
    public static func pathologicalJSON() -> [CorruptVariant] {
        let depth = 100_000
        let deepArray = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
        let deepObject = String(repeating: "{\"a\":", count: depth) + "1" + String(repeating: "}", count: depth)
        let longString = "{\"title\":\"" + String(repeating: "ă", count: 1_000_000) + "\"}"
        return [
            CorruptVariant(name: "json-mang-sau", data: Data(deepArray.utf8), fileExtension: "json"),
            CorruptVariant(name: "json-doi-tuong-sau", data: Data(deepObject.utf8), fileExtension: "json"),
            CorruptVariant(name: "json-chuoi-dai", data: Data(longString.utf8), fileExtension: "json"),
            CorruptVariant(name: "json-so-lon", data: Data("{\"schemaVersion\":1e999999}".utf8), fileExtension: "json"),
            CorruptVariant(
                name: "json-schema-am", data: Data("{\"schemaVersion\":-9223372036854775808}".utf8),
                fileExtension: "json"),
        ]
    }

    /// Văn bản XML bệnh lý: lồng sâu, thực thể mở rộng lồng nhau ("billion laughs"), thực thể ngoài trỏ tới tệp hệ
    /// thống, thuộc tính rất dài.
    public static func pathologicalXML() -> [CorruptVariant] {
        let depth = 50_000
        let deep =
            "<?xml version=\"1.0\"?>" + String(repeating: "<a>", count: depth) + String(repeating: "</a>", count: depth)
        var laughs = "<?xml version=\"1.0\"?>\n<!DOCTYPE song [\n<!ENTITY l0 \"ha\">\n"
        for level in 1...12 {
            let previous = "&l\(level - 1);"
            laughs += "<!ENTITY l\(level) \"\(String(repeating: previous, count: 10))\">\n"
        }
        laughs += "]>\n<song xmlns=\"http://openlyrics.info/namespace/2009/song\"><properties><titles><title>&l12;"
        laughs += "</title></titles></properties><lyrics/></song>"
        let external = """
            <?xml version="1.0"?>
            <!DOCTYPE song [<!ENTITY ngoai SYSTEM "file:///etc/passwd">]>
            <song xmlns="http://openlyrics.info/namespace/2009/song"><properties><titles><title>&ngoai;</title>\
            </titles></properties><lyrics/></song>
            """
        let longAttribute = "<?xml version=\"1.0\"?><a b=\"" + String(repeating: "x", count: 2_000_000) + "\"/>"
        return [
            CorruptVariant(name: "xml-long-sau", data: Data(deep.utf8), fileExtension: "xml"),
            CorruptVariant(name: "xml-thuc-the-no", data: Data(laughs.utf8), fileExtension: "xml"),
            CorruptVariant(name: "xml-thuc-the-ngoai", data: Data(external.utf8), fileExtension: "xml"),
            CorruptVariant(name: "xml-thuoc-tinh-dai", data: Data(longAttribute.utf8), fileExtension: "xml"),
        ]
    }

    /// Văn bản thuần bệnh lý: một dòng dài 2 MB không xuống dòng, 200.000 dòng trống, ký tự điều khiển.
    public static func pathologicalText() -> [CorruptVariant] {
        [
            CorruptVariant(name: "dong-dai", data: Data(String(repeating: "Ha-lê-lu-gia ", count: 160_000).utf8)),
            CorruptVariant(name: "dong-trong", data: Data(String(repeating: "\n", count: 200_000).utf8)),
            CorruptVariant(name: "ky-tu-dieu-khien", data: Data((0..<32).map { UInt8($0) } + Array("Câu\u{0}".utf8))),
        ]
    }

    /// Mọi biến thể dành cho một tệp mẫu: sinh từ mẫu, định dạng lạ, phần đầu cực lớn, và văn bản bệnh lý hợp với
    /// loại tệp (`json`, `xml`, văn bản).
    public static func all(for sample: Data, kind: TextKind, seed: UInt64 = defaultSeed) -> [CorruptVariant] {
        var result = variants(of: sample, seed: seed) + foreignFormats(seed: seed) + oversizedHeaders()
        switch kind {
        case .json:
            result += pathologicalJSON()
        case .xml:
            result += pathologicalXML()
        case .plainText:
            result += pathologicalText()
        case .binary:
            break
        }
        return result
    }

    /// Loại nội dung của tệp mẫu, để chọn văn bản bệnh lý phù hợp.
    public enum TextKind: Sendable {
        case json
        case xml
        case plainText
        case binary
    }
}
