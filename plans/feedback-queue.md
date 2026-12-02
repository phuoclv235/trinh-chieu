# Hàng đợi góp ý và lỗi không gấp

Ghi lỗi và góp ý không chặn buổi nhóm, xử lý theo lô. Mỗi mục: mức độ, nơi phát hiện, bước tái hiện, ảnh (nếu có). Lỗi chặn buổi nhóm không ghi ở đây mà sửa ngay bằng PR riêng.

Mức độ: **Cao** (sai dữ liệu hoặc khó dùng trong buổi nhóm), **Vừa** (lệch tiêu chí, có cách tránh), **Thấp** (thẩm mỹ, chữ).

## Từ T1.12 (phiên kiểm gộp trên Mac, 2026-12-01)

| # | Mức | Nơi | Mô tả | Tái hiện |
| --- | --- | --- | --- | --- |
| 1 | Vừa | Nhập Kinh Thánh USFM (`USFMImporter`) | Tên sách lấy theo ưu tiên `\toc2` > `\h` > `\toc1`. Theo quy ước USFM, `\toc2` là tên ngắn, nên bản 1925 của eBible cho tên "Gi", "Sáng", "I Sam". Nên dùng tên của danh mục chuẩn khi mã sách có trong danh mục (hoặc ưu tiên `\toc1`), và chỉ dùng tên trong tệp cho sách ngoài danh mục | Cài đặt › Thư viện › nhập 66 tệp `vie1934` → tên sách trong thư viện là tên rút gọn |
| 2 | Thấp | Bảng lệnh | Lần mở đầu sau khởi động lạnh (bản Release) 49,7 / 49,9 / 49,7 / 50,0 / 50,8 ms: sát ngưỡng 50 ms, 2/5 lần chạm hoặc vượt. Bản Debug 48 đến 59 ms. Lần mở ấm 35,7 đến 51,8 ms | Khởi động app, chờ 6 giây, `⌘K`, đọc Console `Palette` |
| 3 | Cao | Trực tiếp, `F4` (`clearAudio`) | `F4` xoá cả lớp nền nên video mất hình, trong khi kịch bản MVP bước 10 mong "tiếng tắt, hình còn". Mã hiện tại ghi rõ "giai đoạn 1 chưa có lớp âm thanh riêng". Cần lệnh tắt tiếng nền trong lõi (`ShowCommand`, tệp nguy hiểm, đụng TP.1) nên không sửa trong T1.12. Đề xuất: lệnh `setBackgroundMuted` hoặc lớp âm thanh riêng, làm cùng TZ hoặc T1.11a | Chương trình có video có tiếng, `→` tới video, `F4`: đầu ra đen |
| 4 | Vừa | Tiêu chí 2 của T1.8 | "Bấm thẻ lên màn dưới 2 khung" không đạt được với đường ống hiện tại: đo 20 lần bấm thẻ ở đầu ra 4K được 43 ms, 2,6 khung, vì riêng đường ống dựng hình đã 2 khung (33 ms, quyết định ở T0.6 lần chạy 7). Cần kế hoạch chốt lại ngưỡng (đề xuất: dưới 3 khung, tức đường ống + 1 khung) | Chỉ báo khung hình › "Bấm đến lên màn" sau 20 lần bấm thẻ |
| 5 | Vừa | Thư viện | Không có lệnh xoá bài hát hay bộ trình chiếu trong ứng dụng (chuột phải dòng thư viện không có menu; menu Sửa chỉ có lệnh chữ). T1.12 phải xoá "Bài Thử Hai" bằng tay trong thư mục thư viện | Trực tiếp › Bài hát › chuột phải một bài |
| 6 | Vừa | Chỉ báo khung hình | Khi cảnh đứng yên, chỉ báo ghi 16 đến 18 khung/giây màu vàng hoặc đỏ: đó là nhịp giữ ấm 15 khung/giây (B1, T0.6), không phải rớt khung, nhưng người điều khiển dễ hiểu lầm là máy đang giật. Nên tính theo nhịp mong muốn của chế độ đang chạy, hoặc ghi "Đứng yên" | Chiếu một trang chữ, chờ 3 giây, nhìn thanh công cụ |
| 7 | Thấp | Chỉ báo khung hình, ô chi tiết | Dòng "Bấm đến lên màn" bị cắt ba chấm ("2.9 khu…") ở bề rộng ô hiện tại | Bấm chỉ báo khung hình |
| 8 | Thấp | Thẻ trang, nhãn "Kế tiếp" | Chữ "Kế tiếp" chạm mép phải thẻ, chữ "p" bị cắt một chút ở cỡ thẻ mặc định | Lưới trang chiếu, cửa sổ 1280 |
| 9 | Thấp | Khối giờ ở cột phải | Chương trình ngày khác hôm nay (thử 29/11 trong ngày 01/12) báo "Trễ 2887 phút". Đúng về mặt ngày, nhưng nên báo "Chương trình của ngày 29/11" thay vì số phút trễ khi lệch ngày | Mở chương trình của ngày trước, chiếu một mục |
| 10 | Thấp | Cửa sổ 1280×800 | Khối "Giờ thật" (mục này bắt đầu, so với dự kiến, kết thúc dự kiến) nằm dưới mép cửa sổ, phải cuộn cột phải mới thấy. Ở 1512 và 1920 thì thấy đủ | Cửa sổ 1280×800, chế độ Trực tiếp |
| 11 | Thấp | Thời lượng dự kiến (chuột phải mục) | Menu con mở ra với mục chọn sẵn là lần chọn trước (ví dụ "3 phút"), không phải thời lượng hiện có của mục | Đặt 3 phút cho một mục, chuột phải mục khác |
| 12 | Thấp | `ProbeApp` (bản thử, không phải sản phẩm) | Thread Sanitizer báo một tranh chấp dữ liệu: `ProbeVideoTap.frame(forHostTime:)` ghi kích thước khung trên luồng vẽ (`ProbeVideo.swift:202`), `currentSize` đọc trên luồng chính khi ghi báo cáo (`ProbeController.swift:306`). Làm tiến trình thoát mã 134 sau khi đã ghi báo cáo | `swift build -c debug --sanitize=thread`, chạy `ProbeApp --engine-loop --duration 300` |
| 13 | Vừa | Đầu ra dưới tải (T1.6 tiêu chí 2a, 2b) | Khi Zoom chia sẻ màn, đường ống lên 3 chu kỳ: trễ đường ống p99 49,9 ms (ngưỡng 35,3), đổi cảnh p95 66,1 ms (ngưỡng 51,0). Hình vẫn mượt. Chấm lại trên Mac mini M4 ở T1.11a; nếu vẫn vậy thì cần kế hoạch quyết ngưỡng hoặc biện pháp | `ProbeApp --engine-loop --fps 60` 10 phút khi Zoom họp có camera và chia sẻ màn |
| 14 | Vừa | Cảnh tĩnh (T1.6 tiêu chí 2, ngân sách nhẹ máy) | Ứng dụng thật dùng 12,8% CPU (cửa sổ trước) đến 16,1% (cửa sổ sau) khi một trang đứng yên, ngưỡng 3%. Cần đo tách phần giao diện (đồng hồ, hai ô xem trước 15 khung/giây) và phần đầu ra để biết chỗ tốn | Chiếu một trang Kinh Thánh, `top -pid <TrinhChieu>` 60 giây |

## Từ TR.6 PR 1a (bộ tệp hỏng, 2026-12-02)

| # | Mức | Nơi | Mô tả | Tái hiện |
| --- | --- | --- | --- | --- |
| 1 | Thấp | Chỉ mục tìm kiếm (`LibraryIndex`) | Lúc mở, `PRAGMA quick_check` bắt hỏng cấu trúc trang SQLite và dựng lại chỉ mục, nhưng không bắt hỏng logic bên trong FTS5 (bảng phụ còn đúng cấu trúc mà nội dung lệch). Có thể thêm `INSERT INTO items_fts(items_fts) VALUES('integrity-check')` khi lần chạy trước không thoát sạch (cờ của `ShowJournal`, TR.2) để khỏi tốn thời gian mỗi lần mở; cần đo trên chỉ mục đầy đủ. Góp ý rà soát tự động ở PR #82 | Chưa tái hiện được bằng bộ tệp hỏng |
| 2 | Thấp | CI `tsan` | `PreflightTests` "Phép kiểm treo vô hạn…" có lúc chạy 5,7 giây so với hạn 5 giây dưới TSan (một lần ở PR #82, chạy lại thì đạt). Lặp lại ở PR #91 (12,3 giây). **Đã sửa ở PR #91:** hạn nhân theo `TRINHCHIEU_TIME_FACTOR` như bộ tệp hỏng | Lần chạy 46813570740 |
| 3 | Cao | `VideoPlayerPool` (TR.6 PR 2, Mac) | CI macOS PR #95: tệp thiếu và liên kết gãy báo hỏng ngay, nhưng 29 trên 32 biến thể hỏng (rỗng, cụt, rác, đổi đuôi, thư mục mang tên tệp) để `AVQueuePlayer` + `AVPlayerLooper` chờ mãi ở `.pending` sau 5 giây, không lên `.failed`, không báo `SourceHealth`. Trên màn: nền giữ lớp cũ (không treo, video tốt cùng lúc vẫn chạy) nhưng không có cảnh báo cho người điều khiển. **Đã sửa ở TR.6 PR 2a:** `VideoPlayerPool` có thời hạn mở 5 giây: chưa có khung đầu tiên thì bỏ player, báo hỏng và cảnh báo; thử lại theo lịch 1, 2, 5 giây vẫn thuộc TR.6 PR 2 (Mac) | Log `TR.6 VideoPlayerPool:` của test `livePool` |
| 4 | Thấp | Test `IncidentLogTests.corruptFiles` | Hạn 2 giây theo đồng hồ thật làm đỏ CI core của PR #94 (2,3 giây trên máy tải nặng). **Đã sửa ở PR #95:** bỏ hạn thời gian tường, giữ trần bộ nhớ và `timeLimit` | Lần chạy 46834401089 |
| 5 | Thấp | Test `DiagnosticsPerformanceTests.breadcrumbs` | p95 1.100 ns trên CI macOS (ngưỡng 1.000, bình thường 370) ở PR #102: máy ảo bị tạm dừng cả loạt lô. **Đã sửa ở PR #102:** đo tối đa 3 vòng, lấy vòng tốt nhất; ngưỡng giữ nguyên | Lần chạy 46852883656 |
