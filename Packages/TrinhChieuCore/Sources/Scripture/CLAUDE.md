# Scripture: Kinh Thánh

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `scripture`.

## Việc

Danh mục 66 sách, đọc địa chỉ câu ("Giăng 3:16"), kho bản dịch SQLite, chia câu thành trang chiếu.

## Kiểu chính

`BibleStore`, `BookCatalog`, `ReferenceParser`, `ScriptureReference`, `ScriptureSlideBuilder`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuCore/Tests/ScriptureTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `BibleStore.swift` | `TranslationInfo`, `BookInfo`, `Verse`, `ScriptureError`, `BibleStore`, `BibleTranslation`: Kho bản dịch Kinh Thánh: thư mục `bibles/`, mỗi bản dịch một tệp SQLite chỉ đọc (`docs/dinh-dang-tep.md` mục 5). |
| `BookCatalog.swift` | `Book`, `BookCatalog`: Danh mục sách: tra theo mã OSIS và theo khoá gõ đã gộp dấu. |
| `ReferenceParser.swift` | `ParseResult`, `ReferenceParser`, `NumberParseFailure`, `NumberParser`, `Messages`: Phân tích địa chỉ câu: "gi 3 16", "I Cô-rinh-tô 13:4-7", "ro 8:28 |
| `RowLenient.swift` | `Row` (mở rộng) |
| `ScriptureReference.swift` | `VerseRange`, `ScriptureReference`, `ReferenceFormatter`: Địa chỉ câu Kinh Thánh đã phân tích: "Giăng 3:16-18", "Rô-ma 8:28 |
| `ScriptureSlideBuilder.swift` | `ScriptureLayoutOptions`, `ScriptureSlideBuilder`, `TextSplitter`: Chia các câu Kinh Thánh thành trang chiếu. |

<!-- /ban-do:tep -->
