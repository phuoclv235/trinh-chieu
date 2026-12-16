# CaptionWeb: trang phụ đề trên điện thoại

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `caption`.

## Việc

Phần không đụng mạng của trang phụ đề trên điện thoại (TP.7): hub SSE, bộ đọc HTTP, bảng đường, mã QR. Giao thức: `docs/giao-thuc-phu-de-web.md`.

## Kiểu chính

`CaptionBroadcastHub`, `CaptionWebRouter`, `HTTPRequestParser`, `ConnectionPolicy`, `WebEvent`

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
| `ConnectionPolicy.swift` | `ConnectionPolicy`, `JoinInfo`: Các hằng số tầng mạng (PR 2, `NWListener`) áp cho máy chủ phụ đề. |
| `HTTPRequestParser.swift` | `HTTPRequest`, `HTTPRequestParser`: Bộ đọc yêu cầu HTTP/1.1 kiểu nạp dần, thuần Swift, không đụng mạng (TP.7 mục 2.3). |
| `WebEvent.swift` | `WebLanguage`, `WebStatus`, `WebLine`, `WebEvent`, `WebJSON`, `RevisePayload`, ...: Một sự kiện trên luồng SSE của một ngôn ngữ. |

<!-- /ban-do:tep -->
