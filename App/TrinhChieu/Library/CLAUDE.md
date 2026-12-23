# App/Library: cửa sổ Thư viện

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `lib`.

## Việc

Cửa sổ Thư viện của giai đoạn 7 (mẫu `design/service-log.html`, `design/library-care.html`, Phuoc duyệt 2026-12-17): thanh bên các mục quản lý thư viện. Có mục Nhật ký buổi nhóm (TS.1 PR 2); Dọn media, Xử lý xung đột (TS.3, TS.2 PR 2); bộ tự sao lưu `BackupScheduler` (TS.4 PR 2) do `AppEnvironment.backup` giữ, khởi động lúc mở app. Đọc và dựng báo cáo ở nền, không đổi gì trên màn.

## Kiểu chính

`LibraryWindow`, `LibraryWindowCommands`, `ServiceLogBrowser`, `ServiceLogPane`, `ServiceLogReportView`, `MediaCleanupPane`, `ConflictPane`, `BackupScheduler`, `SheetExportWindow`, `SlideImageExporter` (cài đặt ở `Settings/BackupSettingsTab.swift`)

## Tệp nguy hiểm

Không.

## Test

Lõi: `Packages/TrinhChieuCore/Tests/LibraryStoreTests` (nhật ký cũ), `CoreModelTests` (báo cáo, xuất). Giao diện: thử tay trên Mac.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `BackupScheduler.swift` | `BackupScheduler`: Tự xuất gói mang đi của chương trình sắp tới (TS.4 PR 2): xét mỗi phút, khi ổ gắn vào và khi bấm "Sao lưu ngay" |
| `BundleOpenSheet.swift` | `BundleOpenRequest`, `BundleOpenCommands`, `BundleOpenSheet`: Tệp › Mở gói mang đi… (⌘O, G2 mẫu A): hộp xem trước ba ô số, mục trùng chọn từng dòng (bài đang lên màn không Thay), tiến độ chép media, đã nhập, gói hỏng. |
| `ConflictPane.swift` | `ConflictPane`: Mục Xử lý xung đột: danh sách tệp `.conflict-`, so bộ trình chiếu hai cột theo đoạn và trường, chọn từng phần rồi Áp dụng; loại khác chọn cả bản; bài đang lên màn chỉ giữ bản của bạn. |
| `LibraryWindow.swift` | `LibraryWindow`, `LibraryWindowCommands`: Cửa sổ Thư viện: thanh bên các mục (Nhật ký buổi nhóm, Dọn media, Xử lý xung đột), mục menu Cửa sổ › "Nhật ký buổi nhóm…". |
| `MediaCleanupPane.swift` | `MediaCleanupPane`, `BannerStyle`: Mục Dọn media: quét media không còn dùng, chọn, chuyển vào thùng rác, Hoàn tác, khôi phục lần dọn trước; khoá khi đang Khoá, Tập dượt, có nội dung trên màn. |
| `ServiceLogBrowser.swift` | `ServiceLogBrowser`, `ServiceLogFormat`: Quét nhật ký buổi nhóm ở nền, dựng báo cáo buổi đang chọn, xoá có hoàn tác, xuất tóm tắt, CSV, mốc chương, Bản chép buổi nhóm (đọc `.jsonl` cùng ngày ở Tài liệu › TrinhChieu › Phiên dịch). |
| `ServiceLogPane.swift` | `ServiceLogPane`: Mục Nhật ký buổi nhóm: danh sách buổi theo tháng, đầu chi tiết, hộp xác nhận xoá, dải Hoàn tác. |
| `ServiceLogReportView.swift` | `ServiceLogReportView`, `ServiceLogExportSheet`: Bốn ô số, dòng thời gian dự kiến và thực tế, bài hát đã dùng, sự cố; hộp Xuất. |
| `SheetExportWindow.swift` | `SheetExportWindow`, `SheetPreview`, `SheetPDFPrinter`, `SheetExportCommands`: Cửa sổ Xuất tờ (TN.4 PR 2): tờ lời một bài, lời cả chương trình, tờ chương trình; xem trước WKWebView tắt JS; xuất PDF qua `NSPrintOperation` lưu tệp, HTML, Markdown, văn bản. |
| `SlideImageExport.swift` | `SlideImageExportPane`, `ImageBox`, `SlideImageExporter`: Hộp "Ảnh các trang" (TN.4 PR 2): dựng từng trang thành PNG, JPEG hay một PDF ở nền, có Dừng, ghi vào thư mục tạm rồi đổi tên; trang lỗi để nền đen. |

<!-- /ban-do:tep -->
