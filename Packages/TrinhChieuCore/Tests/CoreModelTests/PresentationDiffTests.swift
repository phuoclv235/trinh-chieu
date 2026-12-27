import CoreModel
import Foundation
import Testing

/// SplitMix64 có hạt giống cho test so và gộp.
struct DiffRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// TS.2: so và gộp hai bản của một bộ trình chiếu theo đoạn.
@Suite("So và gộp bộ trình chiếu")
struct PresentationDiffTests {
    static let date = Date(timeIntervalSince1970: 1_790_000_000)

    static func group(_ kind: GroupLabelKind, _ number: Int?, _ texts: [String]) -> SlideGroup {
        SlideGroup(
            label: GroupLabel(kind: kind, number: number),
            slides: texts.map { Slide(elements: [.text(TextElement(slot: .body, text: $0))]) })
    }

    static func song(_ groups: [SlideGroup], title: String = "Bài thử") -> Presentation {
        Presentation(
            kind: .song, title: title, createdAt: date, modifiedAt: date, song: SongInfo(), groups: groups,
            arrangements: [Arrangement(name: "Mặc định", groupIDs: groups.map(\.id))],
            activeArrangementID: nil)
    }

    static func setText(_ presentation: inout Presentation, group: Int, _ text: String) {
        presentation.groups[group].slides[0].setPrimaryText(text)
    }

    @Test("Hai bản sửa hai đoạn khác nhau: gộp lấy mỗi bên một đoạn ra đủ hai phần sửa")
    func twoEdits() {
        let mine0 = Self.song([
            Self.group(.verse, 1, ["Câu một"]), Self.group(.chorus, nil, ["Điệp khúc"]),
            Self.group(.verse, 2, ["Câu hai"]),
        ])
        var mine = mine0
        var theirs = mine0
        Self.setText(&mine, group: 0, "Câu một đã sửa ở máy này")
        Self.setText(&theirs, group: 2, "Câu hai đã sửa ở máy kia")
        let comparison = PresentationDiff.compare(mine: mine, theirs: theirs)
        #expect(comparison.sections.map(\.state) == [.changed, .same, .changed])
        #expect(comparison.fields.isEmpty)
        let choices = ConflictChoices(sections: [mine.groups[2].id: .theirs])
        let merged = PresentationDiff.merge(mine: mine, theirs: theirs, choices: choices, now: Self.date)
        #expect(
            merged.groups.map { $0.slides[0].primaryText } == [
                "Câu một đã sửa ở máy này", "Điệp khúc", "Câu hai đã sửa ở máy kia",
            ])
    }

    @Test("Một bên thêm đoạn, bên kia xoá đoạn")
    func addAndRemove() {
        let base = Self.song([
            Self.group(.verse, 1, ["A"]), Self.group(.chorus, nil, ["B"]), Self.group(.verse, 2, ["C"]),
        ])
        var mine = base
        mine.groups.remove(at: 2)
        var theirs = base
        theirs.groups.insert(Self.group(.bridge, nil, ["Cầu nối"]), at: 2)
        let comparison = PresentationDiff.compare(mine: mine, theirs: theirs)
        #expect(comparison.sections.map(\.state) == [.same, .same, .onlyTheirs, .onlyTheirs])
        let bridge = theirs.groups[2].id
        let merged = PresentationDiff.merge(
            mine: mine, theirs: theirs, choices: ConflictChoices(sections: [bridge: .theirs]), now: Self.date)
        #expect(merged.groups.map { $0.slides[0].primaryText } == ["A", "B", "Cầu nối"])

        let reversed = PresentationDiff.compare(mine: theirs, theirs: mine)
        #expect(reversed.sections.map(\.state) == [.same, .same, .onlyMine, .onlyMine])
        let dropped = PresentationDiff.merge(
            mine: theirs, theirs: mine, choices: ConflictChoices(sections: [bridge: .theirs]), now: Self.date)
        #expect(dropped.groups.map { $0.slides[0].primaryText } == ["A", "B", "C"])
    }

    @Test("Ghép theo mã trước, rồi theo nhãn và chữ")
    func pairing() {
        let base = Self.song([Self.group(.verse, 1, ["Lời câu một"]), Self.group(.chorus, nil, ["Điệp khúc"])])
        var theirs = base
        theirs.groups[0].label = GroupLabel(kind: .verse, number: 3)  // đổi nhãn, giữ mã
        theirs.groups[1].id = UUID()  // đổi mã, giữ nhãn và chữ (gõ lại chữ có dấu khác dạng)
        theirs.groups[1].slides[0].setPrimaryText("Điệp khúc   ")
        let comparison = PresentationDiff.compare(mine: base, theirs: theirs)
        #expect(comparison.sections.count == 2)
        #expect(comparison.sections[0].state == .changed)
        #expect(comparison.sections[0].nonTextChanged)
        #expect(comparison.sections[1].state == .same)
        #expect(comparison.sections[1].theirsID == theirs.groups[1].id)
    }

    @Test("Giữ cả hai đoạn đã sửa: nhóm mới có mã mới, nằm ngay sau, có trong thứ tự hát")
    func keepBoth() {
        let base = Self.song([Self.group(.verse, 1, ["A"]), Self.group(.chorus, nil, ["B"])])
        var theirs = base
        Self.setText(&theirs, group: 0, "A sửa")
        let merged = PresentationDiff.merge(
            mine: base, theirs: theirs, choices: ConflictChoices(keepBothForChanged: true), now: Self.date)
        #expect(merged.groups.map { $0.slides[0].primaryText } == ["A", "A sửa", "B"])
        let slideIDs = merged.groups.flatMap { $0.slides.map(\.id) }
        #expect(Set(slideIDs).count == slideIDs.count)
        #expect(Set(merged.groups.map(\.id)).count == 3)
        #expect(merged.arrangements[0].groupIDs == merged.groups.map(\.id))
    }

    @Test("Thứ tự hát trỏ tới đoạn bị bỏ thì được gỡ")
    func arrangementCleanup() {
        let base = Self.song([Self.group(.verse, 1, ["A"]), Self.group(.chorus, nil, ["B"])])
        var mine = base
        mine.arrangements[0].groupIDs = [base.groups[0].id, base.groups[1].id, base.groups[1].id]
        var theirs = base
        theirs.groups.remove(at: 1)
        let choices = ConflictChoices(sections: [base.groups[1].id: .theirs])
        let merged = PresentationDiff.merge(mine: mine, theirs: theirs, choices: choices, now: Self.date)
        #expect(merged.groups.count == 1)
        #expect(merged.arrangements[0].groupIDs == [base.groups[0].id])
    }

    /// Sinh một bộ ngẫu nhiên và một bản sửa của nó.
    static func randomPair(_ random: inout DiffRandom) -> (Presentation, Presentation) {
        let kinds: [GroupLabelKind] = [.verse, .chorus, .bridge, .tag]
        var groups: [SlideGroup] = []
        for index in 0..<Int.random(in: 1...6, using: &random) {
            let texts = (0..<Int.random(in: 1...3, using: &random)).map { "Đoạn \(index) trang \($0)" }
            groups.append(Self.group(kinds[index % kinds.count], index, texts))
        }
        var mine = Self.song(groups)
        mine.arrangements[0].groupIDs += groups.prefix(1).map(\.id)
        var theirs = mine
        for _ in 0..<Int.random(in: 0...4, using: &random) {
            switch Int.random(in: 0..<5, using: &random) {
            case 0 where !theirs.groups.isEmpty:
                let index = Int.random(in: 0..<theirs.groups.count, using: &random)
                theirs.groups[index].slides[0].setPrimaryText("Sửa \(random.next() % 1000)")
            case 1 where theirs.groups.count > 1:
                let removed = theirs.groups.remove(at: Int.random(in: 0..<theirs.groups.count, using: &random))
                theirs.arrangements[0].groupIDs.removeAll { $0 == removed.id }
            case 2:
                let added = Self.group(.custom, nil, ["Mới \(random.next() % 1000)"])
                theirs.groups.insert(added, at: Int.random(in: 0...theirs.groups.count, using: &random))
                theirs.arrangements[0].groupIDs.append(added.id)
            case 3 where theirs.groups.count > 1:
                theirs.groups.swapAt(0, theirs.groups.count - 1)
            default:
                theirs.title = "Tên mới \(random.next() % 100)"
            }
            if Int.random(in: 0..<4, using: &random) == 0 {
                var other = theirs.groups[0]
                other.id = UUID()
                theirs.groups[0] = other
                theirs.arrangements[0].groupIDs = theirs.arrangements[0].groupIDs.map {
                    $0 == mine.groups[0].id ? other.id : $0
                }
            }
        }
        if Int.random(in: 0..<3, using: &random) == 0 {
            mine.groups[0].slides[0].setPrimaryText("Máy này sửa")
        }
        return (mine, theirs)
    }

    /// Nội dung bỏ mã: nhãn, chữ, thứ tự hát theo vị trí đoạn (bỏ mã trỏ tới đoạn không còn, bản gộp gỡ chúng).
    static func content(_ presentation: Presentation) -> String {
        let position = Dictionary(
            presentation.groups.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first }
        )
        let groups = presentation.groups.map { group in
            "\(group.label.kind.rawValue)\(group.label.number ?? -1):"
                + group.slides.map { $0.primaryText ?? "" }.joined(separator: "/")
        }
        let arrangements = presentation.arrangements.map { arrangement in
            arrangement.name + "="
                + arrangement.groupIDs.compactMap { position[$0].map(String.init) }.joined(separator: ",")
        }
        return ([presentation.title] + groups + arrangements).joined(separator: "|")
    }

    @Test("Bất biến trên 200 cặp ngẫu nhiên: giữ hết của bạn ra đúng bản của bạn, lấy hết bản kia ra nội dung bản kia")
    func invariants() throws {
        var random = DiffRandom(state: 0x7473_32)
        for round in 0..<200 {
            let (mine, theirs) = Self.randomPair(&random)
            let comparison = PresentationDiff.compare(mine: mine, theirs: theirs)
            let later = Self.date.addingTimeInterval(60)

            var keptMine = PresentationDiff.merge(
                mine: mine, theirs: theirs, choices: .all(.mine, for: comparison), now: later)
            #expect(keptMine.modifiedAt == later)
            keptMine.modifiedAt = mine.modifiedAt
            #expect(keptMine == mine, "Vòng \(round)")

            let tookTheirs = PresentationDiff.merge(
                mine: mine, theirs: theirs, choices: .all(.theirs, for: comparison), now: later)
            #expect(tookTheirs.id == mine.id)
            #expect(Self.content(tookTheirs) == Self.content(theirs), "Vòng \(round)")

            for merged in [keptMine, tookTheirs] {
                let groupIDs = merged.groups.map(\.id)
                let slideIDs = merged.groups.flatMap { $0.slides.map(\.id) }
                #expect(Set(groupIDs).count == groupIDs.count)
                #expect(Set(slideIDs).count == slideIDs.count)
                let decoded = try DocumentCoding.decode(Presentation.self, from: try DocumentCoding.encode(merged))
                #expect(decoded.groups.count == merged.groups.count)
            }
            if mine == theirs {
                #expect(comparison.isIdentical)
            }
        }
    }

    @Test("Lấy đoạn chỉ có ở máy khác mà giữ thứ tự máy này: đoạn vào thứ tự hát, sau đoạn đứng trước nó (T8)")
    func takenOnlyTheirsJoinsArrangement() {
        let base = Self.song([
            Self.group(.verse, 1, ["A"]), Self.group(.chorus, nil, ["B"]), Self.group(.verse, 2, ["C"]),
        ])
        var theirs = base
        let bridge = Self.group(.bridge, nil, ["Cầu nối"])
        theirs.groups.insert(bridge, at: 2)
        theirs.arrangements[0].groupIDs.insert(bridge.id, at: 2)
        var mine = base
        mine.arrangements[0].groupIDs = [base.groups[0].id, base.groups[1].id, base.groups[2].id, base.groups[1].id]
        let merged = PresentationDiff.merge(
            mine: mine, theirs: theirs, choices: ConflictChoices(sections: [bridge.id: .theirs]), now: Self.date)
        #expect(merged.groups.map { $0.slides[0].primaryText } == ["A", "B", "Cầu nối", "C"])
        #expect(
            merged.arrangements[0].groupIDs == [
                base.groups[0].id, base.groups[1].id, bridge.id, base.groups[2].id, base.groups[1].id,
            ])
    }

    @Test("Phân loại, giữ lâu dài, tắt song ngữ được so và lấy được từ máy khác (T21)")
    func flagFields() {
        var base = Self.song([Self.group(.verse, 1, ["A"])])
        base.kind = .generic
        base.song = nil
        var theirs = base
        theirs.category = .sermon
        theirs.pinned = true
        theirs.translationHidden = true
        let comparison = PresentationDiff.compare(mine: base, theirs: theirs)
        #expect(comparison.fields.map(\.id) == ["category", "pinned", "translationHidden"])
        #expect(!comparison.isIdentical)
        let merged = PresentationDiff.merge(
            mine: base, theirs: theirs, choices: .all(.theirs, for: comparison), now: Self.date)
        #expect(merged.category == .sermon)
        #expect(merged.pinned)
        #expect(merged.translationHidden)
    }

    @Test("Trường khác nhau được liệt kê")
    func fields() {
        let base = Self.song([Self.group(.verse, 1, ["A"])])
        var theirs = base
        theirs.title = "Tên khác"
        theirs.song?.key = "G"
        let comparison = PresentationDiff.compare(mine: base, theirs: theirs)
        #expect(comparison.fields.map(\.id) == ["title", "key"])
        let merged = PresentationDiff.merge(
            mine: base, theirs: theirs, choices: ConflictChoices(fields: ["key": .theirs]), now: Self.date)
        #expect(merged.title == base.title)
        #expect(merged.song?.key == "G")
    }
}

@Suite("So và gộp bộ trình chiếu, hiệu năng")
struct PresentationDiffPerformanceTests {
    @Test("So hai bộ 200 trang")
    func compareLarge() {
        let groups = (0..<50).map { index in
            PresentationDiffTests.group(.verse, index, (0..<4).map { "Đoạn \(index) trang \($0)\nDòng hai" })
        }
        let mine = PresentationDiffTests.song(groups)
        var theirs = mine
        theirs.groups[10].slides[0].setPrimaryText("Sửa")
        let start = Date()
        let comparison = PresentationDiff.compare(mine: mine, theirs: theirs)
        let elapsed = Date().timeIntervalSince(start)
        FileHandle.standardError.write(
            Data("ĐO HIỆU NĂNG: TS.2 so hai bộ 200 trang: \(Int(elapsed * 1_000)) ms\n".utf8))
        #expect(comparison.sections.count == 50)
        // Ngưỡng đặc tả 20 ms cho bản phát hành; bản debug chậm hơn nên nới.
        #expect(elapsed < 0.2)
    }
}
