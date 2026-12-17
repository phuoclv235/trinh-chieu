# CaptionWeb: trang phụ đề trên điện thoại

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `caption`.

## Việc

Phần không đụng mạng của trang phụ đề trên điện thoại (TP.7): hub SSE, bảng đường, trang. Bộ đọc HTTP, hằng số tầng mạng và chọn địa chỉ QR nằm ở `LocalWeb` (xuất lại qua `LocalWebExports.swift`). Giao thức: `docs/giao-thuc-phu-de-web.md`.

## Kiểu chính

`CaptionBroadcastHub`, `CaptionWebRouter`, `WebEvent`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuCore/Tests/CaptionWebTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `CaptionBroadcastHub.swift` | `CaptionBroadcastHub`: Phát phụ đề tới các trang điện thoại (TP.7): so ảnh chụp khung phụ đề mới với cái trước theo `CaptionLine.id`, sinh sự kiện `line`, `revise`, `status`, giữ lịch sử có trần cho người vào sau và nối lại |
| `CaptionWebRouter.swift` | `WebResponse`, `CaptionWebRouter`, `PhoneAssets`: Bảng đường cố định của trang phụ đề (TP.7 mục 2.2). |
| `CaptionWebService.swift` | `CaptionWebRouter` (mở rộng), `CaptionWebStatus`, `SourceLineBuffer`: Trạng thái trang điện thoại theo phiên dịch trên máy (TP.7 PR 2, mục 3a). |
| `LocalWebExports.swift` | Xuất lại `LocalWeb` (bộ đọc HTTP, hằng số tầng mạng, chọn địa chỉ QR đã chuyển sang đó ở giai đoạn 5, X1) để mã `import CaptionWeb` không đổi |
| `WebEvent.swift` | `WebLanguage`, `WebStatus`, `WebLine`, `WebEvent`, `WebJSON`, `RevisePayload`, ...: Một sự kiện trên luồng SSE của một ngôn ngữ. |

<!-- /ban-do:tep -->
