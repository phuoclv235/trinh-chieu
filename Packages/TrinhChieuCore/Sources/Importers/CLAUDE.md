# Importers: nhập lời bài hát và Kinh Thánh

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `import`.

## Việc

Nhập lời bài hát văn bản thô và OpenLyrics, nhập bản dịch Kinh Thánh OSIS, USFM, Zefania; đoán bảng mã văn bản.

## Kiểu chính

`PlainLyricsImporter`, `OpenLyricsImporter`, `LyricsParser`, `BibleImporter`, `OSISImporter`, `USFMImporter`, `ZefaniaImporter`, `TextDecoding`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuCore/Tests/ImportersTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Bible/BibleImport.swift` | `BibleImporter`, `BibleLicense`, `BibleImportOutcome`, `BookNameDifference`, `BibleImportRegistry`, `BibleBookCodes`, ...: Bộ nhập một định dạng tệp Kinh Thánh (OSIS, USFM, Zefania) thành dữ liệu cho `BibleStore.write`. |
| `Bible/OSISImporter.swift` | `OSISImporter`, `OSISHandler`: Bộ nhập Kinh Thánh dạng OSIS (XML). |
| `Bible/USFMImporter.swift` | `USFMImporter`, `USFMParser`: Bộ nhập Kinh Thánh dạng USFM (Paratext). |
| `Bible/ZefaniaImporter.swift` | `ZefaniaImporter`, `ZefaniaHandler`: Bộ nhập Kinh Thánh dạng Zefania XML (`XMLBIBLE`). |
| `ChordPro.swift` | `ChordProImporter`, `ChordProParser`: Bộ nhập tệp ChordPro (`.cho`, `.crd`, `.chopro`, `.chordpro`, `.pro`, TN.2): lời có hợp âm trong ngoặc vuông và chỉ thị `{title: …}`. |
| `ContentText.swift` | `ContentText`, `Slide` (mở rộng): Chữ của ô Soạn nhanh cho bộ ở kệ Nội dung (T1.26 mục 4.2b), cùng cách với ô soạn lời của bài hát. |
| `DocumentImporter.swift` | `DocumentImporter`, `ImportOutcome`, `ImportWarning`, `ImportError`, `ImportRegistry`, `ImportFileResult`, ...: Bộ nhập một định dạng tài liệu (lời bài hát, OpenLyrics) thành bộ trình chiếu. |
| `Export/ExportFileNamer.swift` | `ExportFileNamer`, `SlideImagePlan`: Tên tệp xuất an toàn trên macOS, Windows, ổ FAT (TN.4). |
| `Export/SheetRenderer.swift` | `SheetRenderer`: Kết xuất tờ lời và tờ chương trình ra văn bản, Markdown, HTML in được (TN.4). |
| `Export/Sheets.swift` | `SheetOptions`, `LyricsSheet`, `PlanSheet`: Tuỳ chọn tờ lời và tờ chương trình (TN.4). |
| `ImageBatch.swift` | `NaturalFileOrder`, `ImageBatch`: Một loạt ảnh kéo thả hoặc chọn để thành trang chiếu (TN.1 mục 2). |
| `LyricsMerge.swift` | `LyricsMerge`, `LyricsSplit`: Hợp nhất lời bài hát dạng văn bản vào bộ trình chiếu đang soạn (ô soạn lời, đặc tả T1.9 mục 4). |
| `LyricsText.swift` | `ParsedLyrics`, `LyricsText`, `LyricsParser`: Phân tích và dựng lại lời bài hát dạng văn bản. |
| `OpenLyrics.swift` | `OpenLyricsImporter`, `OpenLyricsExporter`: Bộ nhập bài hát OpenLyrics 0.9 (XML). |
| `PPTX/PPTXDeck.swift` | `PPTXRect`, `PPTXTextRole`, `PPTXTextBox`, `PPTXPicture`, `PPTXSlide`, `PPTXDeck`: Nội dung đọc được từ một tệp PPTX (TN.1). |
| `PPTX/PPTXLyrics.swift` | `PPTXLyrics`, `PPTXPageMatch`: Chế độ "Lấy lời thành bài hát" (TN.1 mục 3): chữ của tệp PPTX thành một bài hát của thư viện, sửa được, đổi mẫu được, tìm được theo lời. |
| `PPTX/PPTXReader.swift` | `PPTXReader`, `PPTXRelationship`, `PPTXReadAbort`, `PPTXShapeWalker`: Đọc tệp PowerPoint `.pptx`, `.ppsx`, `.potx` (ZIP + XML Office Open) thành ``PPTXDeck`` (TN.1 mục 3). |
| `PlainLyricsImporter.swift` | `PlainLyricsImporter`: Bộ nhập tệp văn bản lời bài hát (`.txt`). |
| `ProPresenter/ProPresenter6Importer.swift` | `ProPresenter6Importer`: Bộ nhập bài hát ProPresenter 6 (`.pro6`, XML, TN.3): đoạn `RVSlideGrouping`, trang `RVDisplaySlide`, chữ RTF qua `RTFPlainText`, thứ tự hát `RVSongArrangement`. |
| `RTFPlainText.swift` | `RTFPlainText`: Chữ thuần của một tài liệu RTF (TN.3): lời bài hát trong ProPresenter và EasyWorship lưu dạng RTF. |
| `SlideTextMap.swift` | `PageTrace`, `SlideTextMap`: Nối ô soạn dạng văn bản với các trang chiếu (T1.32 mục 3.3): con trỏ ở khối nào thì ra trang nào, chọn trang nào thì ra khối chữ nào. |
| `SongSelectText.swift` | `SongSelectTextImporter`, `SongSelectParser`: Bộ nhập tệp lời tải từ CCLI SongSelect (`.txt`, TN.2): tên bài ở dòng đầu, các khối có nhãn "Verse 1", "Chorus", chân trang có "CCLI Song # …". |
| `TextDecoding.swift` | `TextDecoding`, `PastedText`: Đoán bảng mã và giải mã tệp văn bản |
| `XMLTree.swift` | `XMLTreeNode`, `XMLText`, `XMLTreeBuilder`: Cây XML nhỏ cho tệp vừa phải (OpenLyrics). |

<!-- /ban-do:tep -->
