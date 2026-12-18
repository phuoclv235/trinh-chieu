# App/TrinhChieu: ứng dụng macOS

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `app`.

## Việc

Gốc ứng dụng SwiftUI: cửa sổ chính, menu, hỏi trước khi thoát khi đang chiếu. Mỗi thư mục con có `CLAUDE.md` riêng; tra triệu chứng ở `docs/ban-do-ma.md`.

## Kiểu chính

`TrinhChieuApp`, `AppDelegate`, `AppLaunch`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/` (chỉ Mac).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AboutCommands.swift` | `AboutCommands`, `AboutPanel`: Mục "Giới thiệu TrinhChieu" trong menu ứng dụng: bảng Giới thiệu chuẩn của macOS, thêm logo và dòng "Sản phẩm của Mục vụ truyền thông Cơ Đốc Oneway" ở phần ghi công. |
| `TrinhChieuApp.swift` | `TrinhChieuApp`, `AppLaunch`, `AppDelegate`: tách chế độ lúc mở (màn chọn, chế độ đầy đủ, Chế độ máy con, TM.6); hỏi trước khi thoát khi đang chiếu, ghi thư viện và nhật ký buổi nhóm rồi mới thoát. |

<!-- /ban-do:tep -->
