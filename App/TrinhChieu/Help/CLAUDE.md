# App/Help: cửa sổ Hướng dẫn sử dụng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `app`.

## Việc

Cửa sổ Hướng dẫn sử dụng (T1.11b, Phuoc chọn A 2026-12-22, mẫu `design/help-window.html`): thanh bên tìm và chọn bài, khung đọc. Bài là tệp Markdown ở `App/Resources/Help/` (quy tắc viết: `docs/guide-rules.md`), đọc ở nền, không mạng. Mở bằng menu Trợ giúp › Hướng dẫn sử dụng (⌘?) hoặc ô Tìm của menu Trợ giúp macOS (`HelpMenuSearch`). Thêm bài mới thì thêm mã bài vào `HelpBook.groups`.

## Kiểu chính

`HelpBook`, `HelpArticle`, `HelpBlock`, `HelpCenter`, `HelpWindow`, `HelpCommands`, `HelpMenuSearch`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/HelpBookTests.swift` (đọc bài, tìm không dấu, Xem thêm trỏ đúng bài).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `HelpBook.swift` | `HelpBlock`, `HelpArticle`, `HelpBook`, `HelpText`: Bộ bài đi kèm app: thứ tự, nhóm ở thanh bên và tìm toàn văn. |
| `HelpWindow.swift` | `HelpCenter`, `HelpWindow`, `HelpArticleView`, `HelpInline`, `HelpWindowOpener`, `HelpCommands`, ...: Cửa sổ Hướng dẫn sử dụng: thanh bên (tìm, bài theo nhóm) và khung đọc. |

<!-- /ban-do:tep -->
