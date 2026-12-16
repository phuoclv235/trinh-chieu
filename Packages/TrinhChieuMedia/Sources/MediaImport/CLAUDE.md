# MediaImport: nhập PDF, ảnh, video

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `media`.

## Việc

Nhập PDF thành trang chiếu (PDFKit), ảnh thành trang, đọc thông tin video, tạo ảnh thu nhỏ.

## Kiểu chính

`PDFImporter`, `MediaSlides`, `MediaProbe`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuMedia/Tests/MediaImportTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `MediaProbe.swift` | `MediaProbeResult`, `MediaProbe`: Đọc thông tin media và tạo ảnh thu nhỏ. |
| `MediaSlides.swift` | `ImageImportMode`, `MediaSlides`: Dựng bộ trình chiếu từ các media đã nhập (trang PDF, ảnh). |
| `PDFImporter.swift` | `PDFImportError`, `PDFImportResult`, `PDFImporter`: Nhập PDF: mỗi trang dựng thành ảnh PNG vừa khung vẽ (giữ tỉ lệ, nền trắng), nhập ảnh vào thư viện, tạo một bộ trình chiếu mỗi trang một trang chiếu. |
| `PPTXConverter.swift` | `PPTXConvertError`, `PPTXConverter`, `ProcessHandle`, `ResumeOnce`: Chuyển PPTX thành PDF nhờ app có trên máy (TN.1 mục 4, chế độ "Giữ nguyên hình"). |

<!-- /ban-do:tep -->
