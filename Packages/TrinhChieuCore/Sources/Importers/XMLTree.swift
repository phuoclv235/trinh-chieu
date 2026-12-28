import CoreModel
import Foundation

#if canImport(FoundationXML)
    import FoundationXML
#endif

/// Cây XML nhỏ cho tệp vừa phải (OpenLyrics). Tệp lớn như cả bộ Kinh Thánh dùng bộ phân tích theo luồng riêng.
final class XMLTreeNode {
    /// Tên phần tử bỏ tiền tố không gian tên: `song`, `lines`.
    let name: String
    let attributes: [String: String]
    private(set) var children: [Child] = []

    enum Child {
        case element(XMLTreeNode)
        case text(String)
    }

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    func append(_ child: Child) {
        children.append(child)
    }

    /// Phần tử con trực tiếp có tên `name`.
    func elements(_ name: String) -> [XMLTreeNode] {
        children.compactMap { child in
            if case .element(let node) = child, node.name == name { return node }
            return nil
        }
    }

    /// Phần tử con trực tiếp đầu tiên có tên `name`.
    func first(_ name: String) -> XMLTreeNode? {
        for child in children {
            if case .element(let node) = child, node.name == name { return node }
        }
        return nil
    }

    /// Toàn bộ chữ bên trong, khoảng trắng liên tiếp gộp làm một, bỏ khoảng trắng đầu cuối.
    var text: String {
        var parts: [String] = []
        collectText(into: &parts)
        return XMLText.collapseWhitespace(parts.joined())
    }

    private func collectText(into parts: inout [String]) {
        for child in children {
            switch child {
            case .text(let text):
                parts.append(text)
            case .element(let node):
                node.collectText(into: &parts)
            }
        }
    }

    /// Đọc dữ liệu XML thành cây. Lỗi cú pháp thành ``ImportError/invalidXML(filename:line:reason:)``.
    static func parse(_ data: Data, filename: String) throws -> XMLTreeNode {
        try XMLText.preflight(data, filename: filename)
        let builder = XMLTreeBuilder()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else {
            if builder.isTooDeep {
                let reason = "XML lồng quá sâu (hơn \(XMLTreeBuilder.maxDepth) tầng), không phải lời bài hát thật."
                throw ImportError.invalidContent(filename: filename, reason: reason)
            }
            throw XMLText.parseError(parser, filename: filename)
        }
        guard builder.isComplete else { throw XMLText.truncatedError(parser, filename: filename) }
        return root
    }
}

/// Tiện ích chung cho các bộ phân tích XML.
enum XMLText {
    /// Số tầng lồng tối đa của mọi tệp XML được nhập (TR.6). Lời bài hát và Kinh Thánh thật chỉ sâu dưới 10 tầng.
    static let maxDepth = 512
    /// Độ dài tối đa của một thẻ (tên cộng thuộc tính), byte.
    static let maxTagBytes = 64 * 1_024
    /// Khối bỏ qua trọn khi rà: chú thích và CDATA (mở sau `<!`, đóng).
    private static let skippedBlocks = [("--", "-->"), ("[CDATA[", "]]>")]

    /// Rà nhanh trước khi giao cho `XMLParser` (TR.6): từ chối khai báo thực thể (`<!ENTITY`: nổ thực thể, đọc tệp hệ
    /// thống), lồng quá ``maxDepth`` tầng, thẻ dài quá ``maxTagBytes``. Bộ phân tích libxml2 của Foundation trên Linux
    /// đã sập (SIGSEGV) với tệp bệnh lý trong bộ tệp hỏng chuẩn, nên không giao cho nó những tệp này. Lời bài hát,
    /// OSIS, Zefania thật không cần khai báo thực thể.
    ///
    /// Đếm theo byte, gần đúng (chú thích và CDATA chứa `<` có thể làm lệch), chỉ để chặn tệp bệnh lý.
    static func preflight(_ data: Data, filename: String) throws {
        let reject = { (reason: String) in ImportError.invalidContent(filename: filename, reason: reason) }
        // libxml2 2.9 ở chế độ phục hồi chép nguyên byte của tên thẻ khi gặp UTF-8 hỏng, rồi Foundation trên Linux
        // ép mở chuỗi UTF-8 của tên đó và sập (SIGILL). Tệp khai báo bảng mã khác hoặc UTF-16 được libxml2 chuyển mã
        // đúng nên không cần kiểm.
        if !isUTF16(data), declaresUTF8(data), String(bytes: data, encoding: .utf8) == nil {
            throw reject(UIText.t("tệp không phải UTF-8 hợp lệ."))
        }
        // Tệp UTF-16: rà trên bản chuyển sang UTF-8, không đếm byte thô. Chữ có một byte là `<` (như "ἰ", "Ἰ") từng
        // bị tính là thẻ, tệp hợp lệ bị từ chối "lồng quá sâu" (T29); byte UTF-16 hỏng làm tiến trình văng trên Linux
        // (T28). Dò lỗi 25/12.
        var scanned = data
        if isUTF16(data) {
            guard let text = utf16Text(data) else { throw reject(UIText.t("tệp UTF-16 có byte hỏng.")) }
            scanned = Data(text.utf8)
        }
        try scanned.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            let bytes = buffer.bindMemory(to: UInt8.self)
            let count = bytes.count
            let open = UInt8(ascii: "<")
            let close = UInt8(ascii: ">")
            let slash = UInt8(ascii: "/")
            var depth = 0
            var index = 0
            scan: while index < count {
                guard bytes[index] == open else {
                    index += 1
                    continue
                }
                // Byte khác 0 kế tiếp (tệp UTF-16 xen byte 0 giữa các chữ ASCII).
                var cursor = index + 1
                while cursor < count, bytes[cursor] == 0 {
                    cursor += 1
                }
                let next = cursor < count ? bytes[cursor] : 0
                if next == UInt8(ascii: "!") {
                    // Chú thích và CDATA: bỏ qua trọn khối (chữ `<!ENTITY` trong chú thích không phải khai báo).
                    for (opening, closing) in Self.skippedBlocks {
                        guard Self.matches(bytes, at: cursor + 1, opening) else { continue }
                        // Không có chỗ đóng: tệp cụt, để bộ phân tích báo.
                        guard let end = Self.find(closing, in: bytes, from: cursor + 1) else { return }
                        index = end
                        continue scan
                    }
                    // DOCTYPE và khai báo khác: không đếm tầng, chỉ chặn khai báo thực thể.
                    if Self.matches(bytes, at: cursor + 1, "ENTITY") {
                        throw reject(UIText.t("tệp khai báo thực thể XML (<!ENTITY>), Hệ thống không nhận để an toàn."))
                    }
                    index = cursor + 1
                    continue
                }
                if next == UInt8(ascii: "?") {
                    // Chỉ thị xử lý kết thúc ở `?>`, không ở `>` đầu tiên: `<?a > <!-- ?> <!ENTITY …> -->` từng lách
                    // được bước rà (T28).
                    guard let end = Self.find("?>", in: bytes, from: cursor + 1) else { return }
                    index = end
                    continue
                }
                // Tìm `>` đóng thẻ trong giới hạn độ dài thẻ (không quét quá xa: tránh chậm bậc hai).
                let limit = min(count, index + maxTagBytes)
                var end = cursor
                while end < limit, bytes[end] != close {
                    end += 1
                }
                guard end < count, bytes[end] == close else {
                    if end >= count { return }  // Thẻ cụt ở cuối tệp: để bộ phân tích báo tệp cụt.
                    throw reject("thẻ XML dài bất thường (hơn \(maxTagBytes / 1_024) KB).")
                }
                if next == slash {
                    depth = max(0, depth - 1)
                } else if next != UInt8(ascii: "?") {
                    var before = end - 1
                    while before > index, bytes[before] == 0 {
                        before -= 1
                    }
                    if bytes[before] != slash {
                        depth += 1
                        if depth > maxDepth {
                            throw reject("XML lồng quá sâu (hơn \(maxDepth) tầng).")
                        }
                    }
                }
                index = end + 1
            }
        }
    }

    /// Chữ của tệp UTF-16 (theo BOM, không BOM thì theo vị trí byte 0); `nil` khi có byte hỏng.
    static func utf16Text(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count >= 2, bytes.count % 2 == 0 else { return nil }
        var littleEndian = bytes[1] == 0
        var start = 0
        if bytes[0] == 0xFF, bytes[1] == 0xFE {
            littleEndian = true
            start = 2
        } else if bytes[0] == 0xFE, bytes[1] == 0xFF {
            littleEndian = false
            start = 2
        }
        var units: [UInt16] = []
        units.reserveCapacity((bytes.count - start) / 2)
        var index = start
        while index + 1 < bytes.count {
            let low = UInt16(bytes[index])
            let high = UInt16(bytes[index + 1])
            units.append(littleEndian ? (high << 8 | low) : (low << 8 | high))
            index += 2
        }
        var text = ""
        var iterator = units.makeIterator()
        var decoder = UTF16()
        while true {
            switch decoder.decode(&iterator) {
            case .scalarValue(let scalar): text.unicodeScalars.append(scalar)
            case .emptyInput: return text
            case .error: return nil
            }
        }
    }

    /// Tệp UTF-16: có BOM, hoặc bắt đầu bằng `<` kèm byte 0 (UTF-16 không BOM).
    static func isUTF16(_ data: Data) -> Bool {
        guard data.count >= 2 else { return false }
        let first = data[data.startIndex]
        let second = data[data.startIndex + 1]
        let angle = UInt8(ascii: "<")
        return (first == 0xFF && second == 0xFE) || (first == 0xFE && second == 0xFF)
            || (first == 0 && second == angle) || (first == angle && second == 0)
    }

    /// Tệp dùng UTF-8: không khai báo bảng mã, hoặc khai báo UTF-8 trong phần mở đầu `<?xml ... ?>`.
    static func declaresUTF8(_ data: Data) -> Bool {
        let head = data.prefix(256)
        guard head.starts(with: Array("<?xml".utf8)) || head.starts(with: [0xEF, 0xBB, 0xBF] + Array("<?xml".utf8))
        else { return true }
        guard let end = head.firstIndex(of: UInt8(ascii: ">")) else { return true }
        let declaration = String(decoding: head[head.startIndex..<end], as: UTF8.self).lowercased()
        guard let range = declaration.range(of: "encoding") else { return true }
        let value = declaration[range.upperBound...]
            .drop(while: { $0 == " " || $0 == "=" || $0 == "\"" || $0 == "'" })
            .prefix(while: { $0 != "\"" && $0 != "'" && $0 != " " && $0 != "?" })
        return value == "utf-8" || value == "utf8"
    }

    /// Vị trí ngay sau lần xuất hiện đầu tiên của chữ ASCII `word` từ `offset` (bỏ qua byte 0 của UTF-16).
    private static func find(_ word: String, in bytes: UnsafeBufferPointer<UInt8>, from offset: Int) -> Int? {
        guard let first = word.utf8.first else { return offset }
        var position = offset
        while position < bytes.count {
            if bytes[position] == first, let end = matchEnd(bytes, at: position, word) {
                return end
            }
            position += 1
        }
        return nil
    }

    /// Như ``matches(_:at:_:)`` nhưng trả vị trí ngay sau chữ khớp.
    private static func matchEnd(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int, _ word: String) -> Int? {
        var position = offset
        for expected in word.utf8 {
            while position < bytes.count, bytes[position] == 0 {
                position += 1
            }
            guard position < bytes.count, bytes[position] == expected else { return nil }
            position += 1
        }
        return position
    }

    /// Các byte bắt đầu từ `offset` là chữ ASCII `word` (bỏ qua byte 0 xen giữa của UTF-16).
    private static func matches(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int, _ word: String) -> Bool {
        var position = offset
        for expected in word.utf8 {
            while position < bytes.count, bytes[position] == 0 {
                position += 1
            }
            guard position < bytes.count, bytes[position] == expected else { return false }
            position += 1
        }
        return true
    }

    /// Gộp mọi chuỗi khoảng trắng (kể cả xuống dòng) thành một dấu cách, bỏ khoảng trắng đầu cuối.
    static func collapseWhitespace(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Bỏ tiền tố không gian tên: `osis:verse` → `verse`.
    static func localName(_ name: String) -> String {
        guard let colon = name.lastIndex(of: ":") else { return name }
        return String(name[name.index(after: colon)...])
    }

    /// Lỗi tiếng Việt cho lần phân tích thất bại.
    static func parseError(_ parser: XMLParser, filename: String) -> ImportError {
        let line = parser.lineNumber > 0 ? parser.lineNumber : nil
        if let error = parser.parserError {
            let code = (error as NSError).code
            return .invalidXML(filename: filename, line: line, reason: "cấu trúc XML không hợp lệ (mã lỗi \(code)).")
        }
        return .invalidXML(filename: filename, line: line, reason: UIText.t("tệp không có phần tử gốc."))
    }

    /// Lỗi cho tệp bị cắt dở: bộ phân tích tới cuối tệp mà còn phần tử chưa đóng (Foundation trên Linux không tự
    /// báo lỗi này).
    static func truncatedError(_ parser: XMLParser, filename: String) -> ImportError {
        let line = parser.lineNumber > 0 ? parser.lineNumber : nil
        return .invalidXML(filename: filename, line: line, reason: UIText.t("tệp bị cắt dở, còn phần tử chưa đóng."))
    }

    /// Thoát ký tự đặc biệt cho chữ và giá trị thuộc tính XML.
    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&":
                out += "&amp;"
            case "<":
                out += "&lt;"
            case ">":
                out += "&gt;"
            case "\"":
                out += "&quot;"
            default:
                out.append(character)
            }
        }
        return out
    }
}

/// Dựng ``XMLTreeNode`` từ sự kiện của `XMLParser`.
private final class XMLTreeBuilder: NSObject, XMLParserDelegate {
    /// Số tầng lồng tối đa (TR.6). Cây sâu hơn làm các hàm đệ quy trên cây (lấy chữ, giải phóng) tràn ngăn xếp;
    /// lời bài hát thật chỉ sâu khoảng 6 tầng.
    static let maxDepth = 512

    private(set) var root: XMLTreeNode?
    private var stack: [XMLTreeNode] = []
    /// Đã dừng vì cây sâu quá ``maxDepth``.
    private(set) var isTooDeep = false

    /// Mọi phần tử đã mở đều đã đóng.
    var isComplete: Bool { stack.isEmpty }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard stack.count < Self.maxDepth else {
            isTooDeep = true
            parser.abortParsing()
            return
        }
        let node = XMLTreeNode(name: XMLText.localName(elementName), attributes: attributeDict)
        if let parent = stack.last {
            parent.append(.element(node))
        } else if root == nil {
            root = node
        }
        stack.append(node)
    }

    func parser(
        _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?
    ) {
        _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.append(.text(string))
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        if let string = String(data: block, encoding: .utf8) {
            stack.last?.append(.text(string))
        }
    }
}
