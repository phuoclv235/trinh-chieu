import CoreModel
import Foundation
import ZIPFoundation

/// Đọc tệp PowerPoint `.pptx`, `.ppsx`, `.potx` (ZIP + XML Office Open) thành ``PPTXDeck`` (TN.1 mục 3). Thuần
/// Swift, chạy được trên Linux. Lỗi luôn là ``ImportError`` có tên tệp; không đọc quá các trần dưới đây.
public struct PPTXReader: Sendable {
    /// Đuôi tệp nhận.
    public static let fileExtensions: Set<String> = ["pptx", "ppsx", "potx", "pptm", "ppsm"]
    /// Trần một tệp XML sau giải nén.
    public static let maxPartBytes: UInt64 = 20 * 1_048_576
    /// Trần một ảnh sau giải nén.
    public static let maxMediaBytes: UInt64 = 200 * 1_048_576
    /// Trần tổng số byte XML đọc cho một tệp.
    public static let maxTotalBytes: UInt64 = 1_024 * 1_048_576
    /// Số trang tối đa.
    public static let maxSlides = 2_000

    public init() {}

    public static func isPPTX(_ url: URL) -> Bool {
        fileExtensions.contains(url.pathExtension.lowercased())
    }

    /// Đọc cả tệp. Chạy ngoài luồng chính: tệp lớn mất vài trăm mili giây.
    public func read(at url: URL) throws -> PPTXDeck {
        let filename = url.lastPathComponent
        try Self.checkSignature(of: url, filename: filename)
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw ImportError.invalidContent(
                filename: filename, reason: UIText.t("không đọc được gói ZIP của tệp PowerPoint."))
        }
        var session = Session(archive: archive, filename: filename)
        return try session.readDeck()
    }

    /// Đọc một ảnh trong gói (đường dẫn như ``PPTXPicture/mediaPath``), tối đa ``maxMediaBytes``.
    public static func mediaData(at path: String, in url: URL) throws -> Data {
        let filename = url.lastPathComponent
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw ImportError.invalidContent(
                filename: filename, reason: UIText.t("không đọc được gói ZIP của tệp PowerPoint."))
        }
        var session = Session(archive: archive, filename: filename)
        return try session.entryData(path, limit: maxMediaBytes)
    }

    /// Đầu tệp: `PK` là ZIP; `D0 CF 11 E0` là tệp PowerPoint 97–2003 hoặc tệp có mật khẩu.
    static func checkSignature(of url: URL, filename: String) throws {
        let head: Data
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            head = try handle.read(upToCount: 8) ?? Data()
        } catch {
            throw ImportError.unreadable(filename: filename, reason: (error as NSError).localizedDescription)
        }
        guard !head.isEmpty else { throw ImportError.empty(filename: filename) }
        if head.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) {
            let reason =
                UIText.t(
                    "đây là tệp PowerPoint đời cũ (.ppt) hoặc tệp có mật khẩu. Bạn mở bằng PowerPoint hoặc Keynote, ")
                + UIText.t("lưu lại dạng .pptx không mật khẩu rồi nhập lại.")
            throw ImportError.invalidContent(filename: filename, reason: reason)
        }
        guard head.starts(with: [0x50, 0x4B]) else {
            throw ImportError.invalidContent(filename: filename, reason: UIText.t("không phải tệp PowerPoint .pptx."))
        }
    }
}

/// Quan hệ của một phần trong gói (`_rels/*.rels`).
struct PPTXRelationship: Sendable, Hashable {
    var id: String
    var type: String
    /// Đường dẫn đích đã chuẩn hoá trong gói; `nil` khi đích ở ngoài gói hoặc trỏ ra ngoài.
    var path: String?

    func hasType(_ suffix: String) -> Bool {
        type.hasSuffix("/" + suffix)
    }
}

extension PPTXReader {
    /// Một lần đọc: giữ gói mở và đếm tổng byte đã đọc.
    struct Session {
        let archive: Archive
        let filename: String
        var totalBytes: UInt64 = 0

        init(archive: Archive, filename: String) {
            self.archive = archive
            self.filename = filename
        }

        func fail(_ reason: String) -> ImportError {
            ImportError.invalidContent(filename: filename, reason: reason)
        }

        mutating func readDeck() throws -> PPTXDeck {
            let presentationPath = "ppt/presentation.xml"
            guard archive[presentationPath] != nil else {
                throw fail(UIText.t("thiếu phần ppt/presentation.xml, không phải bài trình chiếu PowerPoint."))
            }
            let root = try xml(presentationPath)
            let relationships = try relationships(of: presentationPath)
            var width: Int64 = 12_192_000
            var height: Int64 = 6_858_000
            if let size = root.first("sldSz"), let cx = size.attributes["cx"].flatMap({ Int64($0) }),
                let cy = size.attributes["cy"].flatMap({ Int64($0) }), cx > 0, cy > 0
            {
                width = cx
                height = cy
            }
            let ids = root.first("sldIdLst")?.elements("sldId") ?? []
            guard !ids.isEmpty else { throw ImportError.empty(filename: filename) }
            guard ids.count <= PPTXReader.maxSlides else {
                throw fail(UIText.s("có hơn %@ trang, Hệ thống không nhận.", "\(PPTXReader.maxSlides)"))
            }
            var slides: [PPTXSlide] = []
            for (offset, node) in ids.enumerated() {
                guard let relationID = Self.relationID(node.attributes),
                    let relation = relationships[relationID], let path = relation.path, archive[path] != nil
                else { continue }
                slides.append(try readSlide(path, number: offset + 1, width: width, height: height))
            }
            guard !slides.isEmpty else { throw ImportError.empty(filename: filename) }
            return PPTXDeck(filename: filename, slideWidth: width, slideHeight: height, slides: slides)
        }

        mutating func readSlide(_ path: String, number: Int, width: Int64, height: Int64) throws -> PPTXSlide {
            let root = try xml(path)
            let relationships = try relationships(of: path)
            var slide = PPTXSlide(number: number, path: path, isHidden: root.attributes["show"] == "0")
            var walker = PPTXShapeWalker(
                relationships: relationships, slideWidth: Double(width), slideHeight: Double(height))
            if let tree = root.first("cSld")?.first("spTree") {
                walker.walk(tree, inGroup: false)
            }
            slide.textBoxes = walker.textBoxes
            slide.pictures = walker.pictures
            slide.hasVideo = walker.hasVideo || relationships.values.contains { $0.hasType("video") }
            slide.hasAudio = walker.hasAudio || relationships.values.contains { $0.hasType("audio") }
            slide.hasChart = walker.hasChart
            slide.hasTable = walker.hasTable
            slide.hasSmartArt = walker.hasSmartArt
            let notesPath = relationships.values.first(where: { $0.hasType("notesSlide") })?.path
            if let notes = notesPath, archive[notes] != nil {
                // Ghi chú hỏng không làm hỏng cả trang.
                slide.notes = (try? readNotes(notes)) ?? ""
            }
            return slide
        }

        mutating func readNotes(_ path: String) throws -> String {
            let root = try xml(path)
            guard let tree = root.first("cSld")?.first("spTree") else { return "" }
            var walker = PPTXShapeWalker(relationships: [:], slideWidth: 1, slideHeight: 1)
            walker.walk(tree, inGroup: false)
            return walker.notesText
        }

        /// Quan hệ của phần `path`, theo mã.
        mutating func relationships(of path: String) throws -> [String: PPTXRelationship] {
            let relsPath = Self.relationshipsPath(for: path)
            guard archive[relsPath] != nil else { return [:] }
            let root = try xml(relsPath)
            let base = Self.directory(of: path)
            var result: [String: PPTXRelationship] = [:]
            for node in root.elements("Relationship") {
                guard let id = node.attributes["Id"], let target = node.attributes["Target"] else { continue }
                let external = node.attributes["TargetMode"] == "External"
                let resolved = external ? nil : Self.resolve(target, from: base)
                result[id] = PPTXRelationship(id: id, type: node.attributes["Type"] ?? "", path: resolved)
            }
            return result
        }

        mutating func xml(_ path: String) throws -> XMLTreeNode {
            let data = try entryData(path, limit: PPTXReader.maxPartBytes)
            do {
                return try XMLTreeNode.parse(data, filename: filename)
            } catch let error as ImportError {
                throw error
            } catch {
                throw fail(UIText.s("phần %@ bị hỏng.", "\(path)"))
            }
        }

        /// Đọc một phần trong gói, dừng khi vượt `limit` hoặc tổng trần, không tin cỡ ghi trong đầu ZIP.
        mutating func entryData(_ path: String, limit: UInt64) throws -> Data {
            guard let entry = archive[path], entry.type == .file else {
                throw fail(UIText.s("thiếu phần %@.", "\(path)"))
            }
            guard entry.uncompressedSize <= limit else { throw fail(UIText.s("phần %@ quá lớn.", "\(path)")) }
            var data = Data()
            let budget = PPTXReader.maxTotalBytes &- totalBytes
            do {
                _ = try archive.extract(entry) { chunk in
                    data.append(chunk)
                    if UInt64(data.count) > limit || UInt64(data.count) > budget {
                        throw PPTXReadAbort.tooLarge
                    }
                }
            } catch PPTXReadAbort.tooLarge {
                throw fail(UIText.s("phần %@ quá lớn.", "\(path)"))
            } catch {
                throw fail(UIText.s("phần %@ bị hỏng.", "\(path)"))
            }
            totalBytes &+= UInt64(data.count)
            return data
        }

        /// Mã quan hệ của `sldId`: thuộc tính tên `id` có tiền tố (`r:id`), không phải `id` số.
        static func relationID(_ attributes: [String: String]) -> String? {
            for (key, value) in attributes where key != "id" && XMLText.localName(key) == "id" {
                return value
            }
            return nil
        }

        /// `ppt/slides/slide1.xml` → `ppt/slides/_rels/slide1.xml.rels`.
        static func relationshipsPath(for path: String) -> String {
            let directory = directory(of: path)
            let name = path.split(separator: "/").last.map(String.init) ?? path
            return (directory.isEmpty ? "" : directory + "/") + "_rels/" + name + ".rels"
        }

        static func directory(of path: String) -> String {
            guard let slash = path.lastIndex(of: "/") else { return "" }
            return String(path[..<slash])
        }

        /// Ghép đích quan hệ với thư mục gốc, xử lý `.` và `..`; `nil` khi trỏ ra ngoài gói.
        static func resolve(_ target: String, from base: String) -> String? {
            let decoded = target.removingPercentEncoding ?? target
            var parts: [Substring]
            if decoded.hasPrefix("/") {
                parts = []
            } else {
                parts = base.split(separator: "/")
            }
            for piece in decoded.split(separator: "/") {
                switch piece {
                case ".", "":
                    continue
                case "..":
                    guard !parts.isEmpty else { return nil }
                    parts.removeLast()
                default:
                    parts.append(piece)
                }
            }
            guard !parts.isEmpty else { return nil }
            return parts.joined(separator: "/")
        }
    }
}

private enum PPTXReadAbort: Error {
    case tooLarge
}

/// Duyệt cây hình của một trang (`spTree`): ô chữ, ảnh, khung đồ hoạ, nhóm hình.
struct PPTXShapeWalker {
    let relationships: [String: PPTXRelationship]
    let slideWidth: Double
    let slideHeight: Double
    var textBoxes: [PPTXTextBox] = []
    var pictures: [PPTXPicture] = []
    var hasVideo = false
    var hasAudio = false
    var hasChart = false
    var hasTable = false
    var hasSmartArt = false
    /// Chữ ô ghi chú (ô giữ chỗ `body`) khi duyệt trang ghi chú.
    var notesParts: [String] = []
    /// Số phần tử đã duyệt, chặn tệp có hàng triệu hình.
    private var visited = 0
    static let maxShapes = 20_000

    init(relationships: [String: PPTXRelationship], slideWidth: Double, slideHeight: Double) {
        self.relationships = relationships
        self.slideWidth = slideWidth
        self.slideHeight = slideHeight
    }

    var notesText: String {
        notesParts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    mutating func walk(_ tree: XMLTreeNode, inGroup: Bool) {
        for case .element(let node) in tree.children {
            visited += 1
            guard visited <= Self.maxShapes else { return }
            switch node.name {
            case "sp":
                shape(node, inGroup: inGroup)
            case "pic":
                picture(node, inGroup: inGroup)
            case "graphicFrame":
                graphicFrame(node)
            case "grpSp":
                walk(node, inGroup: true)
            case "AlternateContent":
                // Chọn nhánh dự phòng (nội dung chuẩn) để không lấy trùng; không có thì nhánh lựa chọn đầu tiên.
                if let branch = node.first("Fallback") ?? node.first("Choice") {
                    walk(branch, inGroup: inGroup)
                }
            default:
                continue
            }
        }
    }

    private mutating func shape(_ node: XMLTreeNode, inGroup: Bool) {
        let placeholder = node.first("nvSpPr")?.first("nvPr")?.first("ph")
        let role: PPTXTextRole
        if let placeholder {
            switch placeholder.attributes["type"] ?? "body" {
            case "title", "ctrTitle":
                role = .title
            case "subTitle":
                role = .subtitle
            case "dt", "ftr", "sldNum", "hdr", "sldImg":
                return
            default:
                role = .body
            }
        } else {
            role = .other
        }
        let paragraphs = (node.first("txBody")?.elements("p") ?? []).compactMap(Self.paragraphText)
        guard !paragraphs.isEmpty else { return }
        if placeholder != nil, role == .body {
            notesParts.append(contentsOf: paragraphs)
        }
        let frame = inGroup ? nil : self.frame(of: node.first("spPr"))
        textBoxes.append(PPTXTextBox(role: role, frame: frame, paragraphs: paragraphs))
    }

    private mutating func picture(_ node: XMLTreeNode, inGroup: Bool) {
        if let properties = node.first("nvPicPr")?.first("nvPr") {
            scanMedia(properties, depth: 0)
        }
        guard let blip = node.first("blipFill")?.first("blip"),
            let id = blip.attributes.first(where: { XMLText.localName($0.key) == "embed" })?.value,
            let path = relationships[id]?.path
        else { return }
        let frame = inGroup ? nil : self.frame(of: node.first("spPr"))
        pictures.append(PPTXPicture(frame: frame, mediaPath: path))
    }

    private mutating func scanMedia(_ node: XMLTreeNode, depth: Int) {
        guard depth < 8 else { return }
        for case .element(let child) in node.children {
            switch child.name {
            case "videoFile", "quickTimeFile":
                hasVideo = true
            case "audioFile", "wavAudioFile", "audioCd":
                hasAudio = true
            default:
                scanMedia(child, depth: depth + 1)
            }
        }
    }

    private mutating func graphicFrame(_ node: XMLTreeNode) {
        let uri = node.first("graphic")?.first("graphicData")?.attributes["uri"] ?? ""
        if uri.hasSuffix("/chart") || uri.contains("chart") {
            hasChart = true
        } else if uri.hasSuffix("/table") {
            hasTable = true
        } else if uri.hasSuffix("/diagram") {
            hasSmartArt = true
        }
    }

    /// Khung từ `a:xfrm` (`off`, `ext`), đổi ra tỉ lệ khổ trang.
    private func frame(of properties: XMLTreeNode?) -> PPTXRect? {
        guard let transform = properties?.first("xfrm"), let offset = transform.first("off"),
            let extent = transform.first("ext"),
            let x = offset.attributes["x"].flatMap(Double.init), let y = offset.attributes["y"].flatMap(Double.init),
            let cx = extent.attributes["cx"].flatMap(Double.init),
            let cy = extent.attributes["cy"].flatMap(Double.init),
            slideWidth > 0, slideHeight > 0
        else { return nil }
        return PPTXRect(x: x / slideWidth, y: y / slideHeight, width: cx / slideWidth, height: cy / slideHeight)
    }

    /// Chữ một đoạn `a:p`: nối `a:r`, `a:fld` (chữ trong `a:t`), `a:br` thành `\n`. Đoạn chỉ có khoảng trắng → `nil`.
    static func paragraphText(_ paragraph: XMLTreeNode) -> String? {
        var text = ""
        for case .element(let child) in paragraph.children {
            switch child.name {
            case "r", "fld":
                if let t = child.first("t") {
                    text += rawText(t)
                }
            case "br":
                text += "\n"
            default:
                continue
            }
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let cleaned = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Chữ nguyên văn (không gộp khoảng trắng) bên trong `a:t`, thay tab và khoảng trắng không ngắt bằng dấu cách.
    static func rawText(_ node: XMLTreeNode) -> String {
        var result = ""
        for child in node.children {
            if case .text(let piece) = child {
                result += piece
            }
        }
        return result.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }
}
