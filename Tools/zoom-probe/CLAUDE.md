# Tools/zoom-probe: công cụ đo luồng Zoom

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống.

## Việc

Đo số luồng hình nhận được từ ZoomSDK (TZ.6).

## Kiểu chính

Không có kiểu dùng chung.

## Tệp nguy hiểm

Không.

## Test

Chạy tay: `Tools/zoom-probe/build.sh`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Sources/ProbeSupport.h` | `PStats`: Bộ đếm theo từng luồng, an toàn với nhiều luồng gọi lại của SDK. |
| `Sources/ProbeSupport.m` | `PEntry`, `PStats` |
| `Sources/main.m` | `PSubscription`, `Probe`: Bản thử Zoom Meeting SDK (TZ.5): vào phòng như người dự phụ, nhận hoặc gửi hình, tiếng thô và ghi số đo. |

<!-- /ban-do:tep -->
