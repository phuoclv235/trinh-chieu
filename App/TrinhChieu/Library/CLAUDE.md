# App/Library: cửa sổ Thư viện

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `lib`.

## Việc

Cửa sổ Thư viện của giai đoạn 7 (mẫu `design/service-log.html`, `design/library-care.html`, Phuoc duyệt 2026-12-17): thanh bên các mục quản lý thư viện. Có mục Nhật ký buổi nhóm (TS.1 PR 2); Dọn media, Xử lý xung đột, Sao lưu thêm ở X3. Đọc và dựng báo cáo ở nền, không đổi gì trên màn.

## Kiểu chính

`LibraryWindow`, `LibraryWindowCommands`, `ServiceLogBrowser`, `ServiceLogPane`, `ServiceLogReportView`, `MediaCleanupPane`

## Tệp nguy hiểm

Không.

## Test

Lõi: `Packages/TrinhChieuCore/Tests/LibraryStoreTests` (nhật ký cũ), `CoreModelTests` (báo cáo, xuất). Giao diện: thử tay trên Mac.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `LibraryWindow.swift` | `LibraryWindow`, `LibraryWindowCommands`: Cửa sổ Thư viện: thanh bên các mục (Nhật ký buổi nhóm, Dọn media), mục menu Cửa sổ › "Nhật ký buổi nhóm…". |
| `MediaCleanupPane.swift` | `MediaCleanupPane`, `BannerStyle`: Mục Dọn media: quét media không còn dùng, chọn, chuyển vào thùng rác, Hoàn tác, khôi phục lần dọn trước; khoá khi đang Khoá, Tập dượt, có nội dung trên màn. |
| `ServiceLogBrowser.swift` | `ServiceLogBrowser`, `ServiceLogFormat`: Quét nhật ký buổi nhóm ở nền, dựng báo cáo buổi đang chọn, xoá có hoàn tác, xuất tóm tắt, CSV, mốc chương, Bản chép buổi nhóm (đọc `.jsonl` cùng ngày ở Tài liệu › TrinhChieu › Phiên dịch). |
| `ServiceLogPane.swift` | `ServiceLogPane`: Mục Nhật ký buổi nhóm: danh sách buổi theo tháng, đầu chi tiết, hộp xác nhận xoá, dải Hoàn tác. |
| `ServiceLogReportView.swift` | `ServiceLogReportView`, `ServiceLogExportSheet`: Bốn ô số, dòng thời gian dự kiến và thực tế, bài hát đã dùng, sự cố; hộp Xuất. |
<!-- /ban-do:tep -->
