# App/Palette: Bảng lệnh ⌘K

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `app`.

## Việc

Ô gõ và danh sách của Bảng lệnh; xếp hạng ở `LibraryStore/Palette`.

## Kiểu chính

`CommandPalette`, `PaletteHost`, `PaletteTextField`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/CommandPaletteTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `CommandPalette.swift` | `CommandPalette`, `PaletteRowView`: Bảng lệnh `⌘K` (mẫu `design/live.html`, `.palette`): một ô tìm cho Kinh Thánh, bài hát, bộ trình chiếu, media, mục chương trình và lệnh. |
| `PaletteActions.swift` | `PaletteHost`, `PaletteOutcome`, `AppEnvironment` (mở rộng): Việc chỉ khung cửa sổ làm được (đổi chế độ, mở cửa sổ Cài đặt), Bảng lệnh gọi qua đây. |
| `PaletteTextField.swift` | `PaletteTextField`, `PaletteNSTextField`: Ô gõ của Bảng lệnh, viết bằng AppKit để chắc chắn nhận con trỏ ngay khi bảng hiện. |

<!-- /ban-do:tep -->
