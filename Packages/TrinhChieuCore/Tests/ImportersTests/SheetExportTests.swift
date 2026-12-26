import CoreModel
import Foundation
import Testing

@testable import Importers

/// TN.4: tờ lời, tờ chương trình, tên tệp xuất. Lời là câu tự đặt.
@Suite("Xuất tờ lời và tờ chương trình")
struct SheetExportTests {
    static func group(_ kind: GroupLabelKind, _ number: Int?, _ texts: [String], enabled: Bool = true) -> SlideGroup {
        SlideGroup(
            label: GroupLabel(kind: kind, number: number),
            slides: texts.map { Slide(enabled: enabled, elements: [.text(TextElement(slot: .body, text: $0))]) })
    }

    /// Ba câu, một điệp khúc, thứ tự hát C1 ĐK C2 ĐK C3 ĐK.
    static func sample() -> Presentation {
        let verse1 = group(.verse, 1, ["Câu một dòng một\nCâu một dòng hai"])
        let chorus = group(.chorus, nil, ["Điệp khúc vang lên\nCa ngợi không thôi"])
        let verse2 = group(.verse, 2, ["Câu hai dòng một", "Câu hai trang hai"])
        let verse3 = group(.verse, 3, ["Câu ba dòng một"])
        var song = SongInfo()
        song.number = "123"
        song.hymnal = "Thánh ca"
        song.authors = ["Tác Giả Bịa"]
        song.key = "G"
        song.ccli = "0000001"
        let order = Arrangement(
            name: "Mặc định", groupIDs: [verse1.id, chorus.id, verse2.id, chorus.id, verse3.id, chorus.id])
        return Presentation(
            kind: .song, title: "Bài Ca Thử", createdAt: fixedDate, modifiedAt: fixedDate, song: song,
            groups: [verse1, chorus, verse2, verse3], arrangements: [order], activeArrangementID: order.id)
    }

    @Test("Theo thứ tự soạn 4 đoạn; theo thứ tự hát 6 đoạn, lần lặp là dấu; tắt gộp lặp thì chép đủ")
    func orders() {
        var options = SheetOptions()
        let written = LyricsSheet.build([Self.sample()], options: options)
        #expect(written.songs[0].sections.map(\.label) == ["Câu 1", "Điệp khúc", "Câu 2", "Câu 3"])
        #expect(written.songs[0].sections[2].lines == ["Câu hai dòng một", "", "Câu hai trang hai"])
        #expect(written.songs[0].info == ["Số 123 · Thánh ca", "Tác giả: Tác Giả Bịa", "Khoá: G", "CCLI 0000001"])
        options.order = .asSung
        let sung = LyricsSheet.build([Self.sample()], options: options)
        #expect(sung.songs[0].sections.count == 6)
        #expect(sung.songs[0].sections.map(\.isRepeatMarker) == [false, false, false, true, false, true])
        options.collapseRepeats = false
        let full = LyricsSheet.build([Self.sample()], options: options)
        #expect(full.songs[0].sections.allSatisfy { !$0.isRepeatMarker && !$0.lines.isEmpty })
    }

    @Test("Trang tắt, trang rỗng, nhóm rỗng bị bỏ; bộ chung mỗi trang một đoạn")
    func skipsEmpty() {
        var song = Self.sample()
        song.groups.append(Self.group(.bridge, nil, ["Cầu nối tắt"], enabled: false))
        song.groups.append(Self.group(.tag, nil, ["   ", ""]))
        let sheet = LyricsSheet.build([song], options: SheetOptions())
        #expect(sheet.songs[0].sections.count == 4)
        var generic = Presentation(kind: .generic, title: "Bài giảng", createdAt: fixedDate, modifiedAt: fixedDate)
        var slide = Slide(elements: [.text(TextElement(slot: .body, text: "Ý chính"))])
        slide.label = "Mở đầu"
        generic.groups = [
            SlideGroup(
                label: GroupLabel(kind: .custom),
                slides: [slide, Slide(elements: [.text(TextElement(slot: .body, text: "Ý hai"))])])
        ]
        let genericSheet = LyricsSheet.build([generic], options: SheetOptions())
        #expect(genericSheet.songs[0].sections.map(\.label) == ["Mở đầu", "Trang 2"])
    }

    @Test("Song ngữ: phần sau dòng // là lời dịch; tắt thì không có")
    func bilingual() {
        var song = Self.sample()
        song.groups[0].slides[0].setPrimaryText("Lời Việt\n//\nEnglish line")
        var options = SheetOptions()
        let sheet = LyricsSheet.build([song], options: options)
        #expect(sheet.songs[0].sections[0].lines == ["Lời Việt"])
        #expect(sheet.songs[0].sections[0].secondary == [["English line"]])
        options.includeSecondaryText = false
        #expect(LyricsSheet.build([song], options: options).songs[0].sections[0].secondary.isEmpty)
    }

    @Test("HTML khớp tệp mẫu vàng: A4 một cột, A5 hai cột")
    func goldenHTML() throws {
        var options = SheetOptions()
        options.title = "Chúa Nhật thử"
        let sheet = LyricsSheet.build([Self.sample()], options: options)
        let a4 = SheetRenderer.html(sheet, options: options)
        options.paper = .a5
        options.columns = 2
        options.fontSize = 10.5
        let a5 = SheetRenderer.html(sheet, options: options)
        #expect(a4.contains("@page { size: A4; margin: 15mm; }"))
        #expect(a5.contains("column-count: 2"))
        #expect(!a4.contains("<script"))
        // Đổi giao diện tờ có chủ ý: chạy với TC_GHI_MAU_VANG=1 để ghi lại tệp mẫu, rồi xem khác biệt trong PR.
        if ProcessInfo.processInfo.environment["TC_GHI_MAU_VANG"] == "1" {
            let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/Sheets")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(a4.utf8).write(to: folder.appendingPathComponent("a4-mot-cot.html"))
            try Data(a5.utf8).write(to: folder.appendingPathComponent("a5-hai-cot.html"))
        }
        for (name, output) in [("a4-mot-cot.html", a4), ("a5-hai-cot.html", a5)] {
            let expected = String(decoding: try fixtureData("Sheets/\(name)"), as: UTF8.self)
            #expect(output == expected, "Khác tệp mẫu \(name); xem lại rồi ghi đè tệp mẫu nếu thay đổi là cố ý")
        }
    }

    @Test("Thoát ký tự: HTML không còn thẻ sống, Markdown giữ đúng chữ")
    func escaping() {
        var song = Self.sample()
        song.title = #"<script>alert(1)</script> & "x""#
        song.groups[0].slides[0].setPrimaryText("Có *sao* | cột\n# không phải tiêu đề\n> không phải trích")
        var options = SheetOptions()
        options.title = "<b>tờ</b>"
        let sheet = LyricsSheet.build([song], options: options)
        let html = SheetRenderer.html(sheet, options: options)
        #expect(!html.contains("<script>"))
        #expect(!html.contains("<b>"))
        #expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt; &amp; &quot;x&quot;"))
        let markdown = SheetRenderer.markdown(sheet)
        #expect(markdown.contains(#"Có \*sao\* \| cột"#))
        #expect(markdown.contains("\\# không phải tiêu đề"))
        #expect(markdown.contains(#"\> không phải trích"#))
        let text = SheetRenderer.text(sheet)
        #expect(text.contains("[Câu 1]"))
    }

    @Test("Dò lỗi T43: dấu > ở đầu mỗi dòng (kể cả sau dấu cách) đều được thoát, giữa dòng thì không")
    func escapeQuoteEachLine() {
        #expect(SheetRenderer.escapeMarkdown("a\n> b\n  > c\nd > e") == "a\n\\> b\n  \\> c\nd > e")
    }

    @Test("Tất định và tờ rỗng hợp lệ")
    func deterministic() {
        let options = SheetOptions()
        let sheet = LyricsSheet.build([Self.sample()], options: options)
        #expect(SheetRenderer.html(sheet, options: options) == SheetRenderer.html(sheet, options: options))
        #expect(SheetRenderer.markdown(sheet) == SheetRenderer.markdown(sheet))
        let empty = LyricsSheet.build([], options: options)
        #expect(SheetRenderer.html(empty, options: options).contains("Không có lời để xuất"))
        #expect(SheetRenderer.text(empty).contains("Không có lời để xuất"))
    }

    @Test("Tờ chương trình: giờ cộng dồn, mục thiếu thời lượng làm trống giờ sau, bộ đã xoá")
    func planSheet() {
        let song = Self.sample()
        let missing = UUID()
        let plan = ServicePlan(
            title: "Buổi nhóm Chúa Nhật", date: "2026-12-20", plannedStart: "08:30",
            items: [
                .header(PlanHeaderItem(title: "Thờ phượng", plannedDuration: 0)),
                .presentation(PlanPresentationItem(presentationID: song.id, plannedDuration: 300)),
                .scripture(PlanScriptureItem(reference: "Giăng 3:16", translation: "vi1925", plannedDuration: 120)),
                .presentation(PlanPresentationItem(presentationID: missing)),
                .note(PlanNoteItem(text: "Dâng hiến", plannedDuration: 60)),
            ])
        let sheet = PlanSheet.build(
            plan, titles: { $0 == song.id ? song.title : nil }, mediaNames: { _ in nil })
        #expect(sheet.rows.map(\.time) == ["08:30", "08:30", "08:35", "08:37", nil])
        #expect(sheet.rows[3].title == "Không tìm thấy")
        #expect(sheet.rows[2].detail == "vi1925")
        #expect(sheet.rows[0].isHeader)
        let html = SheetRenderer.html(sheet, options: SheetOptions())
        #expect(html.contains("Giăng 3:16"))
        #expect(SheetRenderer.text(sheet).contains("08:35  Giăng 3:16 · vi1925"))
    }

    /// Dò lỗi 25/12, T17: `plannedDuration` cực lớn trong tệp chương trình làm văng app khi mở Xuất tờ chương trình.
    @Test("Tờ chương trình: thời lượng cực lớn không làm văng, giờ vẫn trong ngày")
    func planSheetHugeDuration() {
        let plan = ServicePlan(
            title: "Buổi nhóm", date: "2026-12-20", plannedStart: "08:30",
            items: [
                .note(PlanNoteItem(text: "Một", plannedDuration: 1e300)),
                .note(PlanNoteItem(text: "Hai", plannedDuration: 1.7e308)),
                .note(PlanNoteItem(text: "Ba", plannedDuration: 60)),
            ])
        let sheet = PlanSheet.build(plan, titles: { _ in nil }, mediaNames: { _ in nil })
        #expect(sheet.rows.count == 3)
        for time in sheet.rows.compactMap(\.time) {
            #expect(time.count == 5 && time.contains(":"))
        }
    }

    @Test(
        "Tên tệp xuất an toàn",
        arguments: [
            ("Bài hát", "Bài hát"),
            ("a/b\\c:d*e?f\"g<h>i|j", "a b c d e f g h i j"),
            ("  .ẩn.  ", "ẩn"),
            ("...", "Mặc định"),
            ("", "Mặc định"),
            ("\u{0001}Điều\u{0007}khiển", "Điều khiển"),
            ("Tab\there", "Tab here"),
            ("Thánh ca 57", "Thánh ca 57"),
            ("Sáng-thế Ký 1:1", "Sáng-thế Ký 1 1"),
            ("CON:", "CON"),
            ("a  b", "a b"),
            ("Đức Chúa Trời", "Đức Chúa Trời"),
            ("Hội Thánh / Chúa Nhật", "Hội Thánh Chúa Nhật"),
            ("ending.", "ending"),
            (".start", "start"),
            ("100%", "100%"),
            ("A&B", "A&B"),
            ("emoji 🙏", "emoji 🙏"),
            ("new\nline", "new line"),
            ("tiếng Việt có dấu", "tiếng Việt có dấu"),
            ("x?y", "x y"),
            ("[nhãn]", "[nhãn]"),
            ("|", "Mặc định"),
        ])
    func cleanNames(input: String, expected: String) {
        #expect(ExportFileNamer.clean(input, fallback: "Mặc định") == expected)
    }

    @Test("Tên tệp: tổ hợp dấu thành dựng sẵn, cắt 120 byte không vỡ chữ, trùng hoa thường thì thêm số")
    func namesEdge() {
        let decomposed = "Thánh ca".decomposedStringWithCanonicalMapping
        #expect(ExportFileNamer.clean(decomposed, fallback: "x") == "Thánh ca".precomposedStringWithCanonicalMapping)
        let long = ExportFileNamer.clean(String(repeating: "Ữ", count: 300), fallback: "x")
        #expect(long.utf8.count <= ExportFileNamer.maxBytes)
        #expect(long.allSatisfy { $0 == "Ữ" })
        #expect(ExportFileNamer.unique("Bài", extension: "png", taken: ["bài.png", "Bài 2.PNG"]) == "Bài 3.png")
    }

    @Test("Kế hoạch ảnh: số thứ tự ba chữ số, không trùng, đúng thứ tự")
    func imagePlan() {
        let plan = SlideImagePlan.build(Self.sample(), order: .asSung, fileExtension: "png")
        #expect(plan.folderName == "Bài Ca Thử")
        #expect(plan.pages.first?.fileName == "001 Câu 1.png")
        #expect(plan.pages[2].fileName == "003 Câu 2 (1).png")
        #expect(Set(plan.pages.map(\.fileName)).count == plan.pages.count)
        #expect(plan.pages.map(\.index) == Array(1...plan.pages.count))
        #expect(plan.pages.count == 7)
    }
}

@Suite("Xuất tờ lời, hiệu năng")
struct SheetExportPerformanceTests {
    @Test("300 bài dựng HTML")
    func manySongs() {
        let songs = (0..<300).map { _ in SheetExportTests.sample() }
        let start = Date()
        let options = SheetOptions()
        let html = SheetRenderer.html(LyricsSheet.build(songs, options: options), options: options)
        let elapsed = Date().timeIntervalSince(start)
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: TN.4 300 bài HTML: \(Int(elapsed * 1_000)) ms\n".utf8))
        #expect(!html.isEmpty)
        // Ngưỡng đặc tả 300 ms cho bản phát hành; bản debug chậm hơn nên nới.
        #expect(elapsed < 1)
    }
}
