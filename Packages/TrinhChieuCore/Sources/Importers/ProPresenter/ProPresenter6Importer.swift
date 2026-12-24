import CoreModel
import Foundation

/// Bộ nhập bài hát ProPresenter 6 (`.pro6`, XML; TN.3).
///
/// Ánh xạ: gốc `RVPresentationDocument`; `CCLISongTitle` → tiêu đề (trống thì tên tệp), `CCLIAuthor` và
/// `CCLIArtistCredits` → tác giả, `CCLISongNumber` → CCLI, `CCLICopyrightYear` + `CCLIPublisher` → bản quyền. Mỗi
/// `RVSlideGrouping` một đoạn (tên qua ``LyricsText/knownLabel(_:)``, không nhận thì nhãn tuỳ ý, rỗng thì "Câu n"); mỗi
/// `RVDisplaySlide` có `enabled` khác `false` một trang, chữ lấy từ `RTFData` (base64 của RTF) hoặc `PlainText`
/// (base64 UTF-8) của mọi `RVTextElement`, nối bằng xuống dòng. Trang không có chữ bị bỏ, đếm vào một cảnh báo.
/// `RVSongArrangement` → thứ tự hát theo mã `uuid` của đoạn.
public struct ProPresenter6Importer: DocumentImporter {
    public static let displayName = "ProPresenter 6"
    public static let fileExtensions = ["pro6"]
    /// Cỡ tệp tối đa nhận nhập.
    public static let maxBytes = 64 * 1_024 * 1_024

    /// Ngày giờ gán cho bộ trình chiếu mới; test đặt cố định.
    public var now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    /// XML có phần tử gốc `RVPresentationDocument`.
    public static func canImport(_ data: Data, filename: String) -> Bool {
        guard !data.isEmpty, !TextDecoding.looksBinary(data), TextDecoding.looksLikeXML(data) else { return false }
        let head = TextDecoding.decode(data.prefix(4096)).text
        return head.contains("<RVPresentationDocument")
    }

    public func importDocuments(from data: Data, filename: String) throws -> ImportOutcome {
        guard data.count <= Self.maxBytes else {
            throw ImportError.unreadable(filename: filename, reason: UIText.t("tệp lớn hơn 64 MB."))
        }
        let root = try XMLTreeNode.parse(data, filename: filename)
        guard root.name == "RVPresentationDocument" else {
            let reason = UIText.t("phần tử gốc không phải RVPresentationDocument của ProPresenter 6.")
            throw ImportError.invalidContent(filename: filename, reason: reason)
        }
        var warnings: [ImportWarning] = []
        var groups: [SlideGroup] = []
        var groupByUUID: [String: UUID] = [:]
        var skippedSlides = 0
        for grouping in Self.descendants(of: root, named: "RVSlideGrouping") {
            var slides: [Slide] = []
            for slide in Self.descendants(of: grouping, named: "RVDisplaySlide") {
                guard slide.attributes["enabled"]?.lowercased() != "false" else { continue }
                let text = Self.slideText(slide)
                guard !text.isEmpty else {
                    skippedSlides += 1
                    continue
                }
                slides.append(Slide(elements: [.text(TextElement(slot: .body, text: text))]))
            }
            guard !slides.isEmpty else { continue }
            let name = XMLText.collapseWhitespace(grouping.attributes["name"] ?? "")
            let label: GroupLabel
            if name.isEmpty {
                label = GroupLabel(kind: .verse, number: groups.count + 1)
            } else {
                label = LyricsText.knownLabel(name) ?? GroupLabel(kind: .custom, custom: name)
            }
            let group = SlideGroup(label: label, slides: slides)
            groups.append(group)
            if let uuid = grouping.attributes["uuid"], !uuid.isEmpty {
                groupByUUID[uuid.uppercased()] = group.id
            }
        }
        guard !groups.isEmpty else { throw ImportError.empty(filename: filename) }
        if skippedSlides > 0 {
            warnings.append(
                ImportWarning(filename: filename, message: UIText.s("Đã bỏ %@ trang không có chữ.", "\(skippedSlides)"))
            )
        }

        var arrangements: [Arrangement] = []
        for (index, node) in Self.descendants(of: root, named: "RVSongArrangement").enumerated() {
            let ids = Self.descendantTexts(of: node).compactMap { groupByUUID[$0.uppercased()] }
            guard !ids.isEmpty else { continue }
            let rawName = XMLText.collapseWhitespace(node.attributes["name"] ?? "")
            arrangements.append(
                Arrangement(name: rawName.isEmpty ? UIText.s("Thứ tự %@", "\(index + 1)") : rawName, groupIDs: ids))
        }
        if arrangements.isEmpty {
            arrangements = [Arrangement(name: UIText.t("Mặc định"), groupIDs: groups.map(\.id))]
        }

        let title = XMLText.collapseWhitespace(root.attributes["CCLISongTitle"] ?? "")
        let date = now()
        let presentation = Presentation(
            kind: .song, title: title.isEmpty ? filename.deletingFileExtension : title, createdAt: date,
            modifiedAt: date, song: Self.songInfo(root), groups: groups, arrangements: arrangements,
            activeArrangementID: arrangements.first?.id
        )
        return ImportOutcome(presentations: [presentation], warnings: warnings)
    }

    // MARK: - Nội bộ

    static func songInfo(_ root: XMLTreeNode) -> SongInfo {
        var info = SongInfo()
        func value(_ key: String) -> String? {
            let text = XMLText.collapseWhitespace(root.attributes[key] ?? "")
            return text.isEmpty ? nil : text
        }
        for key in ["CCLIAuthor", "CCLIArtistCredits"] {
            if let name = value(key), !info.authors.contains(name) { info.authors.append(name) }
        }
        info.ccli = value("CCLISongNumber")
        let copyright = [value("CCLICopyrightYear"), value("CCLIPublisher")].compactMap { $0 }
        info.copyright = copyright.isEmpty ? nil : copyright.joined(separator: " ")
        return info
    }

    /// Chữ của một trang: mọi `RVTextElement` theo thứ tự trong tệp, khối rỗng bị bỏ.
    static func slideText(_ slide: XMLTreeNode) -> String {
        var blocks: [String] = []
        for element in descendants(of: slide, named: "RVTextElement") {
            let strings = descendants(of: element, named: "NSString")
            func payload(_ ivar: String) -> Data? {
                guard let node = strings.first(where: { $0.attributes["rvXMLIvarName"] == ivar }) else { return nil }
                return Data(base64Encoded: node.text, options: .ignoreUnknownCharacters)
            }
            var text = ""
            if let rtf = payload("RTFData"), let plain = RTFPlainText.text(from: rtf) {
                text = plain
            }
            if text.isEmpty, let plain = payload("PlainText") {
                let raw = String(decoding: plain, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                text = RTFPlainText.clean(raw)
            }
            if !text.isEmpty { blocks.append(text) }
        }
        return blocks.joined(separator: "\n")
    }

    /// Các phần tử con cháu tên `name` theo thứ tự tài liệu; không đi vào bên trong phần tử đã khớp.
    static func descendants(of node: XMLTreeNode, named name: String) -> [XMLTreeNode] {
        var found: [XMLTreeNode] = []
        var stack: [XMLTreeNode] = [node]
        var visited = 0
        // Ngăn xếp nhận con theo thứ tự ngược nên các nút được thăm đúng thứ tự tài liệu.
        while let current = stack.popLast(), visited < 1_000_000 {
            visited += 1
            if current !== node, current.name == name {
                found.append(current)
                continue
            }
            for child in current.children.reversed() {
                if case .element(let element) = child { stack.append(element) }
            }
        }
        return found
    }

    /// Chữ của mọi phần tử lá bên dưới `node` (mã nhóm trong `groupIDs`).
    static func descendantTexts(of node: XMLTreeNode) -> [String] {
        var texts: [String] = []
        var stack: [XMLTreeNode] = [node]
        while let current = stack.popLast(), texts.count < 10_000 {
            let elements = current.children.compactMap { child -> XMLTreeNode? in
                if case .element(let element) = child { return element }
                return nil
            }
            if elements.isEmpty {
                let text = XMLText.collapseWhitespace(current.text)
                if !text.isEmpty, current !== node { texts.append(text) }
            }
            stack.append(contentsOf: elements.reversed())
        }
        return texts
    }
}
