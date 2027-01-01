import Testing

@testable import CoreModel

/// T1.32: hai chế độ Lời / Thiết kế của cửa sổ Soạn thảo.
@Suite("Bố cục cửa sổ Soạn thảo")
struct EditorLayoutTests {
    @Test("Bài hát mở ở Lời, Nội dung mở ở Thiết kế")
    func defaultModes() {
        #expect(EditorLayout.defaultMode(kind: .song) == .lyrics)
        #expect(EditorLayout.defaultMode(kind: .generic) == .design)
        #expect(EditorMode.lyrics.toggled == .design)
        #expect(EditorMode.design.toggled == .lyrics)
    }

    @Test("Nhớ theo loại; giá trị lạ bỏ qua; Phóng to ô soạn cũ thành Lời")
    func storedModes() {
        #expect(EditorLayout.mode(stored: "design", kind: .song) == .design)
        #expect(EditorLayout.mode(stored: "design", kind: .song, migratingQuickWide: true) == .design)
        #expect(EditorLayout.mode(stored: nil, kind: .generic, migratingQuickWide: true) == .lyrics)
        #expect(EditorLayout.mode(stored: "", kind: .song) == .lyrics)
        #expect(EditorLayout.mode(stored: "lạ", kind: .generic) == .design)
    }

    @Test("Khung mặc định và ngăn trượt ở cửa sổ hẹp")
    func panes() {
        #expect(EditorLayout.PaneVisibility.standard(for: .lyrics) == .init(library: true, inspector: false))
        #expect(EditorLayout.PaneVisibility.standard(for: .design) == .init(library: false, inspector: true))
        #expect(EditorLayout.showsLibraryOnEntry(mode: .lyrics, isDrawer: false, hasDocument: true))
        #expect(!EditorLayout.showsLibraryOnEntry(mode: .lyrics, isDrawer: true, hasDocument: true))
        #expect(!EditorLayout.showsLibraryOnEntry(mode: .design, isDrawer: false, hasDocument: true))
        #expect(EditorLayout.showsLibraryOnEntry(mode: .design, isDrawer: true, hasDocument: false))
    }

    @Test(
        "Cột lời 38%, kẹp 380…640",
        arguments: [
            // Cửa sổ 1512 trừ Thư viện 236.
            (1276.0, 0.0, 485.0), (1920.0, 0.0, 640.0), (900.0, 0.0, 380.0), (1276.0, 520.0, 520.0),
            (1276.0, 100.0, 380.0), (1276.0, 2_000.0, 640.0), (760.0, 640.0, 552.0), (300.0, 0.0, 380.0),
            (1276.0, .nan, 485.0), (1276.0, -5.0, 485.0),
        ])
    func lyricsColumn(available: Double, stored: Double, expected: Double) {
        #expect(EditorLayout.lyricsColumnWidth(available: available, stored: stored) == expected)
    }

    @Test(
        "Số cột lưới",
        arguments: [
            (0.0, 1), (207.0, 1), (208.0, 1), (393.0, 1), (394.0, 2), (580.0, 3), (791.0, 4), (1_280.0, 6),
            (.nan, 1), (.infinity, 1),
        ])
    func grid(width: Double, expected: Int) {
        #expect(EditorLayout.gridColumns(width: width) == expected)
    }

    /// Hai đoạn 5 và 2 trang, lưới 3 cột: hàng [0 1 2] [3 4] [5 6].
    @Test(
        "Mũi tên lên xuống trên lưới trang",
        arguments: [
            (0, 1, 3), (2, 1, 4), (4, 1, 6), (3, 1, 5), (5, -1, 3), (6, -1, 4), (4, -1, 1), (1, -1, 1), (6, 1, 6),
            (0, 9, 5), (6, -9, 1),
        ])
    func gridRows(from: Int, rows: Int, expected: Int) {
        #expect(EditorLayout.gridIndex(from: from, movingRows: rows, groupSizes: [5, 0, 2], columns: 3) == expected)
    }

    @Test("Lưới trống hay chỉ số lạ thì đứng yên")
    func gridRowsInvalid() {
        #expect(EditorLayout.gridIndex(from: 0, movingRows: 1, groupSizes: [], columns: 3) == 0)
        #expect(EditorLayout.gridIndex(from: 9, movingRows: 1, groupSizes: [2], columns: 3) == 9)
        #expect(EditorLayout.gridIndex(from: 0, movingRows: 1, groupSizes: [2], columns: 0) == 1)
    }

    @Test("Cột Trang: mặc định 148, kẹp 132…320")
    func pageColumn() {
        #expect(EditorLayout.pageColumnWidth() == 148)
        #expect(EditorLayout.pageColumnWidth(stored: 50) == 132)
        #expect(EditorLayout.pageColumnWidth(stored: 900) == 320)
        #expect(EditorLayout.pageColumnWidth(stored: .infinity) == 148)
    }

    @Test("Cỡ slide: mọi nấc ở mọi bề rộng đổi đúng một cột, nhớ rồi tính lại ra đúng số cột")
    func cardSizeRoundTrip() {
        for width in stride(from: 120.0, through: 1500, by: 7) {
            let range = EditorLayout.gridColumnRange(width: width)
            #expect(range.lowerBound >= 1)
            for columns in range {
                let card = EditorLayout.gridCard(columns: columns, width: width)
                #expect(EditorLayout.gridColumns(width: width, card: card) == columns, "rộng \(width), \(columns) cột")
            }
        }
    }

    @Test("Cỡ slide: kéo rộng cửa sổ thì thêm cột, slide giữ cỡ; giá trị lạ về mặc định")
    func cardSizeKeptOnResize() {
        #expect(EditorLayout.gridColumnRange(width: 740) == 2...5)
        #expect(EditorLayout.gridColumnRange(width: 380) == 1...2)
        let card = EditorLayout.gridCard(columns: 2, width: 740)
        #expect(EditorLayout.gridColumns(width: 740, card: card) == 2)
        #expect(EditorLayout.gridColumns(width: 1200, card: card) == 3)
        for odd in [0, -5, Double.nan, .infinity] {
            #expect(EditorLayout.gridColumns(width: 740, card: odd) == EditorLayout.gridColumns(width: 740))
        }
        #expect(EditorLayout.gridColumns(width: 740, card: 5000) == 2)
        #expect(EditorLayout.gridColumns(width: 740, card: 1) == 5)
        #expect(EditorLayout.gridColumns(width: .nan, card: 200) == 1)
    }
}
