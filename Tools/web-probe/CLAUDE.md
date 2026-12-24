# Tools/web-probe: bản thử Nguồn trang web (TH.1 PR 0)

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống.

## Việc

Đo năm câu của `plans/giai-doan-8/TH.1-nguon-trang-web.md` mục 3: chụp `WKWebView` trong cửa sổ bị che (cách A, có và không có lệnh nội bộ tắt phát hiện che), `takeSnapshot` (cách B), alpha của nền trong suốt, tiếng của trang (tiến trình nào phát, tắt tiếng, process tap, ScreenCaptureKit), bộ nhớ và CPU. Kết quả ghi ở mục 13 của đặc tả. Không vào sản phẩm.

## Kiểu chính

Không có kiểu dùng chung.

## Tệp nguy hiểm

Không.

## Test

Chạy tay trên Mac: `Tools/web-probe/build.sh && Tools/web-probe/web-probe` (khoảng 6 phút). Cần quyền Ghi màn hình và Thu âm thanh hệ thống cho ứng dụng chạy lệnh. `--only a,b,alpha,audio,mem,park` chạy riêng từng câu (`park` là câu 6: đỗ trang ngoài màn `--park 600` giây, không chạy mặc định); `--watch 60` để thử tay chuyển Space, khoá màn.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Sources/main.swift` | `Once`, `ProcessSample`, `CaptureStats`, `Probe`, `Scene`, `AudioProcess`, ...: TH.1 PR 0: bản thử Nguồn trang web. |

<!-- /ban-do:tep -->
