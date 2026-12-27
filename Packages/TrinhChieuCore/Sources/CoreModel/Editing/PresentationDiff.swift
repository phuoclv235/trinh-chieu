import Foundation
import VietText

/// So hai bản của một bộ trình chiếu theo đoạn (TS.2): bản trong thư viện ("của bạn") và bản từ máy khác ở tệp
/// `.conflict-`.
public struct PresentationComparison: Sendable, Hashable {
    public enum Side: String, Sendable, Codable { case mine, theirs }
    public enum State: String, Sendable { case same, changed, onlyMine, onlyTheirs }

    public struct Section: Sendable, Hashable, Identifiable {
        /// Mã nhóm (`SlideGroup.id`) của bản mine; nhóm chỉ có ở bản theirs dùng mã của bản đó.
        public var id: UUID
        /// Mã nhóm ở bản theirs (khác `id` khi ghép theo nhãn và chữ).
        public var theirsID: UUID?
        public var label: GroupLabel
        public var state: State
        /// Lời từng trang, các trang cách nhau một dòng trống; rỗng khi bên đó không có đoạn này.
        public var mineLines: [String]
        public var theirsLines: [String]
        /// Nền, vị trí, hành động, nhãn hay màu khác nhau dù chữ giống.
        public var nonTextChanged: Bool
    }

    /// Một trường của bài khác nhau giữa hai bản: tên, số, tác giả, khoá nhạc, mẫu trình bày, thứ tự.
    public struct Field: Sendable, Hashable, Identifiable {
        public var id: String
        /// Tên tiếng Việt để hiện.
        public var name: String
        public var mine: String
        public var theirs: String
    }

    /// Theo thứ tự của bản mine; nhóm chỉ có ở theirs chèn sau nhóm đứng trước nó ở bản theirs.
    public var sections: [Section]
    /// Chỉ các trường khác nhau.
    public var fields: [Field]

    public var isIdentical: Bool {
        fields.isEmpty && sections.allSatisfy { $0.state == .same }
    }
}

/// Lựa chọn của người dùng cho từng đoạn và từng trường.
public struct ConflictChoices: Sendable, Hashable {
    /// Thiếu: giữ mine (đoạn chỉ có ở theirs thì không lấy).
    public var sections: [UUID: PresentationComparison.Side]
    public var fields: [String: PresentationComparison.Side]
    /// Đoạn `changed`: giữ cả hai, bản theirs thành nhóm mới ngay sau.
    public var keepBothForChanged: Bool

    public init(
        sections: [UUID: PresentationComparison.Side] = [:], fields: [String: PresentationComparison.Side] = [:],
        keepBothForChanged: Bool = false
    ) {
        self.sections = sections
        self.fields = fields
        self.keepBothForChanged = keepBothForChanged
    }

    /// Chọn cùng một bên cho mọi đoạn và mọi trường của một lần so.
    public static func all(_ side: PresentationComparison.Side, for comparison: PresentationComparison)
        -> ConflictChoices
    {
        ConflictChoices(
            sections: Dictionary(comparison.sections.map { ($0.id, side) }, uniquingKeysWith: { first, _ in first }),
            fields: Dictionary(PresentationDiff.fieldIDs.map { ($0, side) }, uniquingKeysWith: { first, _ in first }))
    }
}

/// So và gộp hai bản của một bộ trình chiếu (TS.2 mục 4.1). Hàm thuần.
public enum PresentationDiff {
    /// Mọi trường so được, theo thứ tự hiện. Phân loại, giữ lâu dài và tắt song ngữ cũng so (dò lỗi 25/12, T21:
    /// trước đây hai bản chỉ khác ở đó vẫn ra "giống nhau", và "Lấy hết của máy khác" vẫn giữ giá trị máy này).
    public static let fieldIDs = [
        "title", "kind", "category", "number", "hymnal", "authors", "copyright", "ccli", "key", "tempo", "theme",
        "tags", "pinned", "translationHidden", "look", "order",
    ]

    private static let fieldNames: [String: String] = [
        "title": UIText.t("Tên"), "kind": UIText.t("Loại"), "number": UIText.t("Số bài"),
        "hymnal": UIText.t("Sách thánh ca"), "authors": UIText.t("Tác giả"),
        "copyright": UIText.t("Bản quyền"), "ccli": UIText.t("Số CCLI"), "key": UIText.t("Khoá nhạc"),
        "tempo": UIText.t("Nhịp độ"), "theme": UIText.t("Mẫu trình bày"),
        "tags": UIText.t("Thẻ"), "order": UIText.t("Thứ tự đoạn và thứ tự hát"),
        "category": UIText.t("Phân loại"), "pinned": UIText.t("Giữ lâu dài"),
        "translationHidden": UIText.t("Tắt song ngữ"), "look": UIText.t("Cảnh đi kèm"),
    ]

    /// Cặp nhóm đã ghép: chỉ số ở mine và theirs.
    struct Pairing {
        var mineToTheirs: [Int: Int] = [:]
        var theirsToMine: [Int: Int] = [:]
    }

    public static func compare(mine: Presentation, theirs: Presentation) -> PresentationComparison {
        let pairing = pair(mine: mine.groups, theirs: theirs.groups)
        var sections: [PresentationComparison.Section] = []
        for index in sectionOrder(mine: mine.groups, theirs: theirs.groups, pairing: pairing) {
            switch index {
            case .mine(let mineIndex):
                let group = mine.groups[mineIndex]
                if let theirsIndex = pairing.mineToTheirs[mineIndex] {
                    let other = theirs.groups[theirsIndex]
                    let mineLines = lines(of: group)
                    let theirsLines = lines(of: other)
                    let nonText =
                        group.label != other.label || group.color != other.color
                        || shape(of: group) != shape(of: other)
                    let state: PresentationComparison.State = mineLines == theirsLines && !nonText ? .same : .changed
                    sections.append(
                        .init(
                            id: group.id, theirsID: other.id, label: group.label, state: state, mineLines: mineLines,
                            theirsLines: theirsLines, nonTextChanged: nonText))
                } else {
                    sections.append(
                        .init(
                            id: group.id, theirsID: nil, label: group.label, state: .onlyMine,
                            mineLines: lines(of: group), theirsLines: [], nonTextChanged: false))
                }
            case .theirs(let theirsIndex):
                let group = theirs.groups[theirsIndex]
                sections.append(
                    .init(
                        id: group.id, theirsID: group.id, label: group.label, state: .onlyTheirs, mineLines: [],
                        theirsLines: lines(of: group), nonTextChanged: false))
            }
        }
        let mineValues = fieldValues(mine, pairing: pairing, theirsGroups: nil)
        let theirsValues = fieldValues(theirs, pairing: pairing, theirsGroups: mine.groups)
        var fields: [PresentationComparison.Field] = []
        for id in fieldIDs where mineValues[id] != theirsValues[id] {
            fields.append(
                .init(id: id, name: fieldNames[id] ?? id, mine: mineValues[id] ?? "", theirs: theirsValues[id] ?? ""))
        }
        return PresentationComparison(sections: sections, fields: fields)
    }

    /// Bản gộp giữ `mine.id`, `createdAt`; `modifiedAt = now`. Nhóm lấy từ theirs được cấp mã trang mới nếu trùng mã
    /// với trang đang có. Thứ tự đoạn và thứ tự hát lấy theo trường "order"; mã nhóm không còn bị gỡ khỏi mọi thứ tự.
    public static func merge(mine: Presentation, theirs: Presentation, choices: ConflictChoices, now: Date)
        -> Presentation
    {
        let pairing = pair(mine: mine.groups, theirs: theirs.groups)
        func side(_ field: String) -> PresentationComparison.Side { choices.fields[field] ?? .mine }

        var result = mine
        result.modifiedAt = now
        if side("title") == .theirs { result.title = theirs.title }
        if side("kind") == .theirs { result.kind = theirs.kind }
        if side("theme") == .theirs { result.themeID = theirs.themeID }
        if side("tags") == .theirs { result.tags = theirs.tags }
        if side("category") == .theirs { result.category = theirs.category }
        if side("pinned") == .theirs { result.pinned = theirs.pinned }
        if side("translationHidden") == .theirs { result.translationHidden = theirs.translationHidden }
        if side("look") == .theirs { result.lookID = theirs.lookID }
        let songFields = ["number", "hymnal", "authors", "copyright", "ccli", "key", "tempo"]
        if songFields.contains(where: { side($0) == .theirs }) {
            var song = mine.song ?? SongInfo()
            let other = theirs.song ?? SongInfo()
            if side("number") == .theirs { song.number = other.number }
            if side("hymnal") == .theirs { song.hymnal = other.hymnal }
            if side("authors") == .theirs { song.authors = other.authors }
            if side("copyright") == .theirs { song.copyright = other.copyright }
            if side("ccli") == .theirs { song.ccli = other.ccli }
            if side("key") == .theirs { song.key = other.key }
            if side("tempo") == .theirs { song.tempo = other.tempo }
            result.song = mine.song == nil && theirs.song == nil ? nil : song
        }

        // Mã nhóm theirs → mã trong bản gộp (nhóm ghép cặp giữ mã của mine).
        var theirsIDMap: [UUID: UUID] = [:]
        for (mineIndex, theirsIndex) in pairing.mineToTheirs {
            theirsIDMap[theirs.groups[theirsIndex].id] = mine.groups[mineIndex].id
        }
        var usedSlideIDs: Set<UUID> = []
        var usedGroupIDs: Set<UUID> = []
        /// Đưa một nhóm vào bản gộp, cấp mã mới cho trang hay nhóm trùng.
        func admit(_ group: SlideGroup, forceNewIDs: Bool = false) -> SlideGroup {
            var group = group
            if forceNewIDs || usedGroupIDs.contains(group.id) { group.id = UUID() }
            usedGroupIDs.insert(group.id)
            group.slides = group.slides.map { slide in
                var slide = slide
                if forceNewIDs || usedSlideIDs.contains(slide.id) { slide = slide.copyWithNewIDs() }
                usedSlideIDs.insert(slide.id)
                return slide
            }
            return group
        }

        // Mỗi mục: nhóm trong bản gộp và vị trí để xếp khi lấy thứ tự của theirs.
        var entries: [(group: SlideGroup, theirsRank: Double)] = []
        var extraAfter: [UUID: UUID] = [:]  // nhóm theirs "giữ cả hai" → chèn sau nhóm mine này trong thứ tự hát
        var lastTheirsRank = -1.0
        var takenOnlyTheirs: Set<UUID> = []
        for index in sectionOrder(mine: mine.groups, theirs: theirs.groups, pairing: pairing) {
            switch index {
            case .mine(let mineIndex):
                let group = mine.groups[mineIndex]
                guard let theirsIndex = pairing.mineToTheirs[mineIndex] else {
                    // Chỉ có ở mine: giữ trừ khi chọn theirs (bỏ).
                    if choices.sections[group.id] != .theirs {
                        entries.append((admit(group), lastTheirsRank + 0.5))
                    }
                    continue
                }
                lastTheirsRank = Double(theirsIndex)
                let other = theirs.groups[theirsIndex]
                let changed =
                    lines(of: group) != lines(of: other) || group.label != other.label
                    || group.color != other.color || shape(of: group) != shape(of: other)
                if changed, choices.keepBothForChanged {
                    entries.append((admit(group), Double(theirsIndex)))
                    let copy = admit(other, forceNewIDs: true)
                    extraAfter[group.id] = copy.id
                    entries.append((copy, Double(theirsIndex) + 0.25))
                } else if changed, choices.sections[group.id] == .theirs {
                    var taken = other
                    taken.id = group.id
                    entries.append((admit(taken), Double(theirsIndex)))
                } else {
                    entries.append((admit(group), Double(theirsIndex)))
                }
            case .theirs(let theirsIndex):
                lastTheirsRank = Double(theirsIndex)
                let group = theirs.groups[theirsIndex]
                guard choices.sections[group.id] == .theirs else { continue }
                let admitted = admit(group)
                theirsIDMap[group.id] = admitted.id
                takenOnlyTheirs.insert(admitted.id)
                entries.append((admitted, Double(theirsIndex)))
            }
        }

        let useTheirsOrder = side("order") == .theirs
        if useTheirsOrder {
            entries = entries.enumerated().sorted { lhs, rhs in
                lhs.element.theirsRank == rhs.element.theirsRank
                    ? lhs.offset < rhs.offset : lhs.element.theirsRank < rhs.element.theirsRank
            }.map(\.element)
        }
        result.groups = entries.map(\.group)
        let present = Set(result.groups.map(\.id))

        var arrangements: [Arrangement]
        var active: UUID?
        if useTheirsOrder {
            // Mã trỏ tới đoạn không có trong bản theirs bị bỏ trước khi đổi mã, để không trỏ nhầm sang đoạn của mine.
            let theirsPresent = Set(theirs.groups.map(\.id))
            arrangements = theirs.arrangements.map { arrangement in
                var copy = arrangement
                copy.groupIDs = arrangement.groupIDs.filter { theirsPresent.contains($0) }.map { theirsIDMap[$0] ?? $0 }
                return copy
            }
            active = theirs.activeArrangementID
        } else {
            arrangements = mine.arrangements
            active = mine.activeArrangementID
        }
        for index in arrangements.indices {
            var ids: [UUID] = []
            for id in arrangements[index].groupIDs where present.contains(id) {
                ids.append(id)
                if let extra = extraAfter[id] { ids.append(extra) }
            }
            arrangements[index].groupIDs = ids
        }
        if !useTheirsOrder, !takenOnlyTheirs.isEmpty {
            // Đoạn chỉ có ở máy khác được lấy nhưng giữ thứ tự của máy này: chèn vào mỗi thứ tự hát sau đoạn đứng trước
            // nó, không thì đoạn có trong trình soạn mà không bao giờ lên màn (dò lỗi 25/12, T8).
            for index in arrangements.indices where !arrangements[index].groupIDs.isEmpty {
                var ids = arrangements[index].groupIDs
                for (position, group) in result.groups.enumerated()
                where takenOnlyTheirs.contains(group.id) && !ids.contains(group.id) {
                    var insertAt = 0
                    for previous in result.groups[..<position].reversed() {
                        if let found = ids.firstIndex(of: previous.id) {
                            insertAt = found + 1
                            break
                        }
                    }
                    ids.insert(group.id, at: insertAt)
                }
                arrangements[index].groupIDs = ids
            }
        }
        result.arrangements = arrangements
        result.activeArrangementID = arrangements.contains { $0.id == active } ? active : nil
        return result
    }

    // MARK: - Ghép nhóm

    enum SectionIndex: Hashable {
        case mine(Int)
        case theirs(Int)
    }

    /// Ghép: (1) cùng mã nhóm; (2) còn lại, cùng nhãn và chữ đã gộp dấu trùng nhau.
    static func pair(mine: [SlideGroup], theirs: [SlideGroup]) -> Pairing {
        var pairing = Pairing()
        var theirsByID: [UUID: Int] = [:]
        for (index, group) in theirs.enumerated() where theirsByID[group.id] == nil {
            theirsByID[group.id] = index
        }
        for (index, group) in mine.enumerated() {
            if let other = theirsByID[group.id], pairing.theirsToMine[other] == nil {
                pairing.mineToTheirs[index] = other
                pairing.theirsToMine[other] = index
            }
        }
        let theirsKeys = theirs.map {
            "\(labelKey($0.label))|\(VietText.foldLoose(lines(of: $0).joined(separator: "\n")))"
        }
        for (index, group) in mine.enumerated() where pairing.mineToTheirs[index] == nil {
            let key = "\(labelKey(group.label))|\(VietText.foldLoose(lines(of: group).joined(separator: "\n")))"
            if let other = theirsKeys.indices.first(where: { pairing.theirsToMine[$0] == nil && theirsKeys[$0] == key })
            {
                pairing.mineToTheirs[index] = other
                pairing.theirsToMine[other] = index
            }
        }
        return pairing
    }

    /// Thứ tự các đoạn: theo mine; nhóm chỉ có ở theirs chèn sau nhóm đứng trước nó ở theirs (đầu danh sách nếu
    /// không có, hay nhóm đứng trước cũng chỉ có ở theirs thì nối sau nó).
    static func sectionOrder(mine: [SlideGroup], theirs: [SlideGroup], pairing: Pairing) -> [SectionIndex] {
        var order: [SectionIndex] = mine.indices.map { .mine($0) }
        for theirsIndex in theirs.indices where pairing.theirsToMine[theirsIndex] == nil {
            var position = 0
            if theirsIndex > 0 {
                let previous = theirsIndex - 1
                let anchor: SectionIndex =
                    pairing.theirsToMine[previous].map { .mine($0) } ?? .theirs(previous)
                if let found = order.firstIndex(of: anchor) {
                    position = found + 1
                }
            }
            order.insert(.theirs(theirsIndex), at: position)
        }
        return order
    }

    // MARK: - Chữ và hình dạng

    /// Lời của đoạn: từng trang cắt khoảng trắng cuối dòng, gộp dòng trống thừa; các trang cách nhau một dòng trống.
    static func lines(of group: SlideGroup) -> [String] {
        var result: [String] = []
        for (index, slide) in group.slides.enumerated() {
            if index > 0 { result.append("") }
            var previousBlank = true
            var slideLines: [String] = []
            for raw in (slide.primaryText ?? "").split(separator: "\n", omittingEmptySubsequences: false) {
                var line = String(raw)
                while let last = line.last, last.isWhitespace { line.removeLast() }
                if line.isEmpty {
                    if previousBlank { continue }
                    previousBlank = true
                } else {
                    previousBlank = false
                }
                slideLines.append(line)
            }
            while slideLines.last == "" { slideLines.removeLast() }
            result.append(contentsOf: slideLines)
        }
        return result
    }

    /// Đoạn bỏ mã và chữ chính: để biết nền, vị trí, hành động có khác nhau không.
    static func shape(of group: SlideGroup) -> [Slide] {
        let fixed = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        return group.slides.map { slide in
            var copy = slide
            copy.id = fixed
            if let index = copy.primaryTextIndex, case .text(var text) = copy.elements[index] {
                text.text = ""
                copy.elements[index] = .text(text)
            }
            copy.elements = copy.elements.map { element in
                switch element {
                case .text(var value):
                    value.id = fixed
                    return .text(value)
                case .image(var value):
                    value.id = fixed
                    return .image(value)
                case .video(var value):
                    value.id = fixed
                    return .video(value)
                case .shape(var value):
                    value.id = fixed
                    return .shape(value)
                }
            }
            return copy
        }
    }

    private static func categoryName(_ category: PresentationCategory?) -> String {
        switch category {
        case .announcement: UIText.t("Thông báo")
        case .sermon: UIText.t("Bài giảng")
        case .talk: UIText.t("Trình bày")
        case nil: UIText.t("Khác")
        }
    }

    private static func labelKey(_ label: GroupLabel) -> String {
        "\(label.kind.rawValue)|\(label.number.map(String.init) ?? "")|\(label.custom ?? "")"
    }

    /// Giá trị hiện của từng trường. `theirsGroups` khác `nil`: đổi mã nhóm của bản này sang mã của nhóm ghép cặp
    /// bên kia, để thứ tự hát giống nhau thì so ra bằng nhau.
    private static func fieldValues(_ presentation: Presentation, pairing: Pairing, theirsGroups: [SlideGroup]?)
        -> [String: String]
    {
        let song = presentation.song
        var labelOf: [UUID: String] = [:]
        for (index, group) in presentation.groups.enumerated() {
            var name = labelKey(group.label)
            if let theirsGroups, let mineIndex = pairing.theirsToMine[index] {
                name = labelKey(theirsGroups[mineIndex].label) + "#\(mineIndex)"
            } else if theirsGroups == nil {
                name += "#\(index)"
            } else {
                name += "#t\(index)"
            }
            labelOf[group.id] = name
        }
        let groupOrder = presentation.groups.map { labelOf[$0.id] ?? "?" }.joined(separator: ",")
        let arrangements = presentation.arrangements.map { arrangement in
            arrangement.name + ":" + arrangement.groupIDs.map { labelOf[$0] ?? "?" }.joined(separator: ",")
        }
        let activeName = presentation.arrangements.first { $0.id == presentation.activeArrangementID }?.name ?? ""
        return [
            "title": presentation.title,
            "kind": presentation.kind.rawValue,
            "number": song?.number ?? "",
            "hymnal": song?.hymnal ?? "",
            "authors": (song?.authors ?? []).joined(separator: ", "),
            "copyright": song?.copyright ?? "",
            "ccli": song?.ccli ?? "",
            "key": song?.key ?? "",
            "tempo": song?.tempo.map(String.init) ?? "",
            "theme": presentation.themeID?.uuidString ?? UIText.t("Mặc định"),
            "tags": presentation.tags.joined(separator: ", "),
            "category": categoryName(presentation.category),
            "pinned": presentation.pinned ? UIText.t("Bật") : UIText.t("Tắt"),
            "translationHidden": presentation.translationHidden ? UIText.t("Bật") : UIText.t("Tắt"),
            "look": presentation.lookID?.uuidString ?? "",
            "order": ([groupOrder] + arrangements + [activeName]).joined(separator: " | "),
        ]
    }
}
