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
| `DocumentImporter.swift` | `DocumentImporter`, `ImportOutcome`, `ImportWarning`, `ImportError`, `ImportRegistry`, `ImportFileResult`, ...: Bộ nhập một định dạng tài liệu (lời bài hát, OpenLyrics) thành bộ trình chiếu. |
| `LyricsMerge.swift` | `LyricsMerge`, `LyricsSplit`: Hợp nhất lời bài hát dạng văn bản vào bộ trình chiếu đang soạn (ô soạn lời, đặc tả T1.9 mục 4). |
| `LyricsText.swift` | `ParsedLyrics`, `LyricsText`, `LyricsParser`: Phân tích và dựng lại lời bài hát dạng văn bản. |
| `OpenLyrics.swift` | `OpenLyricsImporter`, `OpenLyricsExporter`: Bộ nhập bài hát OpenLyrics 0.9 (XML). |
| `PlainLyricsImporter.swift` | `PlainLyricsImporter`: Bộ nhập tệp văn bản lời bài hát (`.txt`). |
| `TextDecoding.swift` | `TextDecoding`, `PastedText`: Đoán bảng mã và giải mã tệp văn bản |
| `XMLTree.swift` | `XMLTreeNode`, `XMLText`, `XMLTreeBuilder`: Cây XML nhỏ cho tệp vừa phải (OpenLyrics). |

<!-- /ban-do:tep -->
