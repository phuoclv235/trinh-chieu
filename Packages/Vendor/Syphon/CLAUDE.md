# Packages/Vendor/Syphon: máy chủ Syphon (mã chép)

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`.

**Mã nhật ký:** `output` (lớp bọc không ghi nhật ký; `SharedOutputController` ở App ghi).

## Việc

Mã nguồn phần máy chủ Metal của Syphon-Framework (BSD-3) và lớp bọc `TCSyphonPublisherShim`. Đọc `README.md` trước khi đụng. Không sửa tay tệp trong `Sources/Syphon/Syphon/`: chạy `scripts/cap-nhat-syphon.sh`.

## Kiểu chính

`TCSyphonPublisherShim`

## Test

`Tests/SyphonTests/SyphonShimTests.swift`.

## Tệp

Mã chép ở `Sources/Syphon/Syphon/` không liệt kê (xem `README.md`).

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Sources/Syphon/TCSyphonPublisherShim.m` | `TCSyphonPublisherShim`: bọc `SyphonMetalServer`, bắt mọi ngoại lệ Objective-C, dừng nhiều lần không lỗi. |
| `Sources/Syphon/include/TCSyphonPublisherShim.h` | Giao diện Swift thấy của lớp bọc: tạo máy chủ theo tên, `hasClients`, chép một khung lên bộ lệnh, `stop`. |

<!-- /ban-do:tep -->
