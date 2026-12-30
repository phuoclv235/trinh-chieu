# Tools/youtube-probe: bản thử trình phát YouTube nhúng (TH.2 PR 0)

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống.

## Việc

Đo mục 3 của `plans/giai-doan-8/TH.2-youtube-chi-video.md`: trang trình phát nạp bằng `loadHTMLString` với ba cách đặt gốc (`none`, `github`, `local`) có bị lỗi 153 không, có lên trạng thái phát không, lệnh tắt phụ đề, ảnh khi dừng (lớp phủ) và gần cuối (thẻ cuối). Kết quả ghi ở mục 12 của đặc tả. Không vào sản phẩm.

## Kiểu chính

Không có kiểu dùng chung.

## Tệp nguy hiểm

Không.

## Test

Chạy tay trên Mac: `Tools/youtube-probe/build.sh && Tools/youtube-probe/youtube-probe` (khoảng 2 phút, cần mạng). `--video MÃ` đổi video (mặc định video mẫu công khai trong tài liệu IFrame API), `--out THƯ_MỤC` (mặc định `/tmp/youtube-probe`), `--only none,github,local`. Mỗi cách ghi `<cách>.json` và ảnh `<cách>-*.png`. Không dùng video riêng tư của Hội Thánh, không đưa ảnh chụp vào repo.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Sources/main.swift` | `Mode`, `Run`, `Driver`: TH.2 PR 0: bản thử trình phát nhúng YouTube trong WKWebView (plans/giai-doan-8/TH.2-youtube-chi-video.md mục 3). |

<!-- /ban-do:tep -->
