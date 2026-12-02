# Nghiệm thu MVP

Biên bản các phiên kiểm MVP trên máy thật. Mỗi phiên một mục, không xoá phiên cũ. Phiên trên Mac mini M4 và buổi nhóm thật (T1.11a) ghi tiếp bên dưới.

## Phiên kiểm gộp 2026-12 (T1.12)

Đặc tả: `plans/giai-doan-1b/T1.12-phien-kiem-gop-tren-mac.md`. Chạy ngày 2026-12-01 (giờ Việt Nam) qua Remote Control.

### Môi trường

| Mục | Giá trị |
| --- | --- |
| Máy | MacBook Pro M1 Pro (MacBookPro18,1), 32 GB |
| macOS, Xcode | 27.0.1 (26A434), Xcode 27.2 |
| Mã commit | Bắt đầu ở `0eb5d82`; thử kịch bản MVP bằng bản Release dựng từ `main` cộng hai PR sửa lỗi (#54 `9813ae4`, #55 `937b328`) |
| Màn điều khiển | Màn tích hợp Liquid Retina XDR (120 Hz) |
| Đầu ra chính | Màn SAMSUNG (tấm nền Full HD), đặt "1920 × 1080" kiểu Retina nên macOS vẽ **3840×2160, 60 Hz** như màn LED thật. Một lúc đầu màn đặt "3200 × 1800", ứng dụng vẽ 6400×3600: GPU 4,0 ms mỗi khung, rớt 9 khung/phút, trễ đường ống 67 ms; số đó không dùng để chấm |
| Màn hình nhắc | Không gán (chỉ có một màn ngoài) |
| Cách điều khiển | Lệnh hệ thống (`screencapture` theo cửa sổ, phím và chuột qua CGEvent và AppleScript), chỉ trên cửa sổ TrinhChieu; Phuoc chọn cách này vì thẻ xin quyền điều khiển máy không hiện được |
| Ứng dụng nền | Claude, Finder, Microsoft Teams, Excel, Zalo, WhatsApp, Chrome (không có thẻ hoạt động). Docker và Screen Sharing đã tắt trước khi đo |

### Kết quả từng việc

| # | Việc | Kết quả | Số đo, ghi chú |
| --- | --- | --- | --- |
| 1 | Dựng và chạy `scripts/check.sh --full` | **Đạt** | 8/8 bước ở `0eb5d82`; chạy lại đạt ở hai commit sửa lỗi (9/9 bước sau khi TP.1 thêm bước phát lại phụ đề) |
| 2 | Kinh Thánh 1925 | **Đạt** | Trang bản quyền eBible ghi "Public Domain"; SHA-256 `vie1934_usfm.zip` = `c4f34e28…8908b` (đủ ở `docs/nguon-kinh-thanh.md`). Nhập mã `vi1925`: 66 sách, 31.102 câu, 0 cảnh báo. `bookNameDifferences()`: 55 sách khác tên vì tệp dùng tên ngắn và tên hiện đại; giữ `books-vi.json` (hàng đợi #1). Tệp không vào repo, không đóng gói |
| 3 | Thử PR #33 (⌘Z khi gõ trong khung vẽ) | **Đạt** 3/3 | Gõ " D" rồi ⌘Z: chữ mất, khung đứng yên; ⇧⌘Z: chữ về; Esc rồi ⌘Z: hoàn tác chữ đã lưu. Ô thử là ô mẫu khoá khung nên không có bước dời khung để hoàn tác. Đã bỏ "Bài Thử Hai" khỏi chương trình và chuyển tệp vào Thùng rác của macOS (ứng dụng chưa có lệnh xoá bài, hàng đợi #5) |
| 4a | Lần mở đầu ⌘K sau khởi động lạnh (tiêu chí 4 T1.10: dưới 50 ms) | **Sát ngưỡng** | Bản Release, 5 lần: 50,0 / 49,7 / 50,8 / 49,7 / 49,9 ms (trung vị 49,9). Bản Debug: 48 đến 59 ms. Lần mở ấm: 35,7 đến 51,8 ms (hàng đợi #2) |
| 4b | `Enter` tới lên màn cho "gi 3 16" (tiêu chí 1 T1.10: dưới 100 ms) | **Đạt** | 10 lần: Enter tới lúc gửi lệnh 0,3 đến 3,3 ms; "Bấm đến lên màn" của chỉ báo khung hình 49 ms (2,9 khung) |
| 4c | Xoá mục bằng ⌫, trường hợp a, b, c của PR #32 | **Đạt** | (a) ⌘K tìm "Ba Đoạn": mục hiện ở nhóm "Mục trong chương trình"; (b) chọn bài trong chương trình, ⌫: lưới sang mục kế, không báo lỗi; (c) xoá mục cuối: dòng chọn lùi về mục trước, lưới hiện mục đó. ⌘Z trả mục về đúng chỗ |
| 5 | Kịch bản MVP 16 bước, một màn ngoài | **Đạt sau khi sửa**, trừ bước 10 | Lần đầu lỗi ở bước 3, 6, 15 và ô xem trước đen: sửa ở PR #54, #55, chạy lại đạt. Bước 10 (`F4`) tắt cả hình video, giới hạn đã biết của giai đoạn 1 (hàng đợi #3). Video thử là tệp tự tạo có tiếng 440 Hz; lớp Âm thanh sáng khi phát, chưa nghe bằng tai. Khối giờ ở cột phải đúng (bắt đầu, so với dự kiến, kết thúc dự kiến) |
| 5b | "Bấm đến lên màn" sau 20 lần bấm thẻ (tiêu chí 2 T1.8: dưới 2 khung) | **Không đạt** | 43 ms, 2,6 khung (đầu ra 6400×3600 lúc đo; ở 4K cùng mức vì đường ống cố định 2 khung). Ngưỡng mâu thuẫn với đường ống 2 khung đã chốt ở T0.6; cần kế hoạch chốt lại (hàng đợi #4) |
| 6 | Ảnh cửa sổ 1280, 1512, 1920 (tối) | **Xong** | `docs/anh-nghiem-thu/`: Trực tiếp, Soạn thảo, Bảng lệnh ở 3 cỡ; 4 tab Cài đặt (cửa sổ Cài đặt cố định 760 px). Đặt cạnh `design/screenshots/*-toi.png`: bố cục khớp mẫu; chỗ khác là phần của task sau (nút "Phát" của TZ.1, khối Phiên dịch của TP) và khối giờ nằm dưới mép cửa sổ ở 1280 (hàng đợi #10). Không so được từng điểm ảnh vì dữ liệu thử khác dữ liệu mẫu |
| 7 | Ảnh chuẩn `RenderEngineTests` | **Đạt** | Bộ ảnh chuẩn đã có trong repo từ PR #12 (dựng trên Mac này); `GoldenSceneTests` chạy 3 lần, 24/24 test đạt mỗi lần |
| 8 | Số đo T1.6 tiêu chí 2 đến 6 | Một phần, xem bảng dưới | |
| 9 | Dissolve trên màn ngoài | **Chờ Phuoc xem** | Clip 12 giây quay từ màn SAMSUNG ở 3840×2160 đã gửi Phuoc trong thread (`~/TrinhChieuDo/t112/dissolve-4k.mov` trên Mac) |

### Số đo T1.6 (việc 8)

Bản thử `ProbeApp --engine-loop --fps 60 --interval 1 --queue-per-screen` (FrameLoop của `RenderEngine`, nền video 1080p H.264, khung phụ 4K HEVC, đổi chữ mỗi giây, hoà tan 0,35 giây), 10 phút. Báo cáo đầy đủ ở `~/TrinhChieuDo/t112/` trên Mac.

| Lần | Màn | Rớt/phút | Đường ống p99 | Đổi cảnh p95 / lớn nhất | CPU TB | GPU TB | RAM lớn nhất | Dùng để chấm |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Lặng 1 (10:40) | MacBook / LG 2560×1080 | 230,7 / 210,9 | 33,4 / 38,2 ms | 48,9 / 91,9; 48,9 / 219,0 ms | 14,8% | 1,0 ms | 357 MB | Không: Screen Sharing đang xem máy, Docker chạy, RAM trống 0,4 GB |
| Lặng 2 (12:19) | MacBook / LG 2560×1080 | 0,00 / 0,10 | 32,9 / 32,8 ms | 47,5 / 48,9; 46,7 / 49,0 ms | 17,7% | 1,0 / 0,5 ms | 337 MB | Có |
| Lặng 4K (20:30) | MacBook / **SAMSUNG 3840×2160** | 106,3 (*) / **0,90** | 24,5 (*) / **32,9 ms** | 31,9 / 65,0 (*); **47,9 / 48,9 ms** | **19,0%** | 1,1 / **0,95 ms** | **411 MB** | Có (màn SAMSUNG) |
| Dưới tải 4K (20:58) | MacBook / **SAMSUNG 3840×2160** | 75,1 (*) / **0,20** | 24,9 (*) / **49,9 ms** | 45,4 / 57,8 (*); **66,1 / 66,4 ms** | **17,2%** | 1,9 / **1,61 ms** (p99 4,89) | **491 MB** | Có. Zoom đang họp, bật camera, chia sẻ màn (zoom.us 29 đến 45% CPU, WindowServer 32 đến 40%); Chrome mở ứng dụng web |

(*) Màn tích hợp chạy 120 Hz gốc trong lần này (đích trình chiếu nhảy nửa chu kỳ như ở T0.6 lần chạy 7), không đại diện cho màn ngoài 60 Hz của buổi nhóm.

Chấm theo tiêu chí 2 của T1.6, đầu ra 4K (chu kỳ 16,67 ms):

| Tiêu chí | Kết quả |
| --- | --- |
| Máy lặng: dưới 1 khung rớt/phút mỗi màn | **Đạt, sát** (0,90 trên màn 4K; 0,00 và 0,10 ở lần 1080p) |
| Dưới tải chuẩn: không khựng từ 3 khung, dưới 6 khung/phút | **Đạt** (0,20 khung/phút; cả 10 phút chỉ 2 khung muộn, nên không có lần khựng từ 3 khung) |
| CPU dưới 25% một nhân, GPU dưới 3 ms, RAM dưới 500 MB | **Đạt** ở máy lặng (19,0%, 0,95 ms, 411 MB) và dưới tải (17,2%, 1,61 ms, 491 MB). Dưới tải RAM sát ngưỡng và GPU p99 lên 4,89 ms |
| Cảnh tĩnh CPU dưới 3% | **Không đạt.** Ứng dụng thật, một trang Kinh Thánh đứng yên trên đầu ra 4K, 60 giây: 12,8% CPU khi cửa sổ ở trước, 16,1% khi ở sau; RAM 416 MB. Gồm cả giao diện (đồng hồ, hai ô xem trước 15 khung/giây) và nhịp giữ ấm của đầu ra. Đã biết từ T0.6 (L4k 5,6%); cần một task tối ưu riêng |
| Trễ đường ống p99 không quá 2 chu kỳ + 2 ms (35,3 ms) | Máy lặng **đạt** (32,9 ms). Dưới tải **không đạt** (49,9 ms): display link chuyển sang đường ống 3 chu kỳ khi Zoom chia sẻ màn, giống T0.6 lần chạy 7 (L6 ở 2,5 chu kỳ). Hình vẫn mượt (0,20 khung rớt/phút) nhưng chữ lên màn trễ thêm 1 khung |
| Trễ đổi cảnh p95 không quá 3 chu kỳ + 1 ms (51,0 ms) | Máy lặng **đạt** (47,9 ms). Dưới tải **không đạt** (66,1 ms, cùng nguyên nhân) |
| 3. Xoá tệp video nền khi đang chạy | Chưa làm (cần chạy riêng, xoá một bản sao video) |
| 4. Rút cáp màn hình nhắc khi đang chạy | Chưa làm: cần Phuoc rút cáp tay, và máy chỉ có một màn ngoài. Thay thế đã thấy: màn SAMSUNG rút ra lúc chiều, ứng dụng báo "đã bị rút ra" và tự gắn lại khi cắm, không crash |
| 5. Đổi chữ trên cùng nền video: video không khởi động lại | Chưa kiểm riêng: ở kịch bản MVP chữ đổi trên nền video thử không nháy, nhưng chưa đối chiếu bộ đếm giờ trong video qua các lần đổi |
| 6. Không cảnh báo Thread Sanitizer trong 5 phút | **Đạt cho `RenderEngine`**: `ProbeApp --engine-loop` bản debug có TSan, 300 giây, đầu ra 4K: 1 cảnh báo, nằm trong mã riêng của bản thử (`ProbeVideoTap.currentSize` đọc trên luồng chính lúc ghi báo cáo, trong khi luồng vẽ ghi `ProbeVideo.swift:202`), không có cảnh báo nào trong `RenderEngine` (hàng đợi #12) |

### Lỗi tìm thấy

| Lỗi | Mức | Xử lý |
| --- | --- | --- |
| Ô xem trước Đầu ra chính đen sau khi qua Soạn thảo hoặc ẩn hiện cột phải | Chặn (người điều khiển mất hình xem trước) | Sửa, PR #54 |
| Hết trang tự sang mục kế: lưới giữa và dòng chọn đứng yên, ⌫ bỏ nhầm mục vừa chiếu | Chặn | Sửa, PR #55 |
| `F2` rồi `→` về trang đầu thay vì trang kế | Chặn (bài hát quay lại câu 1) | Sửa, PR #55 |
| `⌘⇧F` bật được nhưng không tắt được Đóng băng | Chặn | Sửa, PR #55 |
| Các lỗi khác | Không chặn | `plans/feedback-queue.md`, mục T1.12 (#1 đến #11) |

### Đối chiếu tiêu chí nghiệm thu của T1.12

| Tiêu chí | Kết quả |
| --- | --- |
| 1. Cả 9 việc có kết quả ghi ở đây; việc không làm được ghi rõ vì sao | Đạt; còn chờ: Phuoc xem clip Dissolve, T1.6 tiêu chí 3, 4, 5 (cần rút cáp tay và màn thứ hai, chuyển T1.11a) |
| 2. Kịch bản MVP 16 bước không lỗi chặn | Đạt sau PR #54, #55 |
| 3. Giăng 3:16 chiếu được từ `vi1925` thật bằng ⌘K | Đạt (ảnh đầu ra: "¹⁶ Vì Đức Chúa Trời yêu thương thế gian…", nhãn "Giăng 3:16 (TT1925)") |
| 4. `scripts/check.sh --full` xanh ở commit cuối | Đạt ở commit của PR #55; chạy lại ở commit của PR tài liệu này |

## Cửa sổ phát với Zoom thật (TZ.1, 2026-12-02 0:00 đến 0:25)

MacBook Pro M1 Pro; đầu ra chính SAMSUNG 3840×2160 60 Hz; bản thử dựng từ nhánh TZ.3 (gồm TZ.1 đã merge), thư viện thử riêng. Zoom họp với một điện thoại, MacBook chia sẻ cửa sổ "Hệ thống: Cửa sổ phát" (1920×1080). Cảnh: video thử 1080p làm nền, chữ bài hát đổi mỗi 1,8 giây (đổi bằng phím qua lệnh hệ thống), 10 phút. Số đọc từ chỉ báo khung hình của ứng dụng (một phút gần nhất), CPU lấy mẫu mỗi khoảng 18 giây.

| Lần | Đầu ra chính: rớt/phút | GPU mỗi khung | Trễ đường ống | Cửa sổ phát | CPU TrinhChieu | CPU Zoom | CPU WindowServer |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Zoom chia sẻ Cửa sổ phát, 10 phút | 94 / 105 / 127 (phút 1, 3, 5) | 2,4 đến 3,2 ms | 50 đến 67 ms | 30 khung/giây, rớt 0 đến 1/phút | 17,3% | 35,5% | 54,1% |
| Tắt Cửa sổ phát, Zoom vẫn họp, 3 phút | 23 | 2,1 ms | 67 ms | (tắt) | 15,1% | 50,0% | 38,9% |

Kết luận: **chưa đạt** tiêu chí 5 của TZ.1 (dưới tải: dưới 6 khung/phút). Zoom chụp cửa sổ làm WindowServer bận thêm khoảng 15 điểm phần trăm và đầu ra LED rớt gấp khoảng 4 lần; ngay cả khi tắt Cửa sổ phát, máy này vẫn rớt 23 khung/phút khi Zoom họp ở 4K. Theo dõi ở CHECKLIST mục TR.7 (thử 1280×720, ưu tiên camera ảo TZ.2, đo lại trên Mac mini M4). Chữ trên Cửa sổ phát đúng nội dung; chưa có ảnh chụp phía người dự.
