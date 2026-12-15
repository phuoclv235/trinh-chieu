# VietText: chữ tiếng Việt

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký.

## Việc

Gộp dấu, chuẩn hoá Unicode, so khớp không dấu, đọc bảng mã Windows-1258.

## Kiểu chính

`VietText`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuCore/Tests/VietTextTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `StringTrimming.swift` | `StringProtocol` (mở rộng), `String` (mở rộng) |
| `VietText.swift` | `VietText`: Xử lý chữ tiếng Việt: gộp dấu để so khớp, chuẩn hoá để lưu trữ, tách từ truy vấn. |
| `Windows1258.swift` | `VietText` (mở rộng) |

<!-- /ban-do:tep -->
