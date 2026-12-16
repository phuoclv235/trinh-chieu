# Extensions/VirtualCamera: tiện ích camera ảo

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** riêng `app.trinhchieu.TrinhChieu.Camera`.

## Việc

System extension CoreMediaIO (TZ.2): thiết bị "Hệ thống: Camera ảo", phát đều 30 khung mỗi giây, khung chờ khi ứng dụng không đẩy hình.

## Kiểu chính

`CameraProviderSource`, `CameraStreamSource`, `PlaceholderFrame`, `VirtualCameraIdentity`

## Tệp nguy hiểm

`Shared/VirtualCameraIdentity.swift` (biên dịch vào cả ứng dụng).

## Test

`App/TrinhChieuTests/VirtualCameraTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `CameraProvider.swift` | `CameraProviderSource`, `CameraDeviceSource`, `PixelBox`, `CameraStreamSource`: Nhà cung cấp camera ảo: một thiết bị "Hệ thống |
| `PlaceholderFrame.swift` | `PlaceholderFrame`: Khung chờ của camera ảo: nền than chì, một dòng "Hệ thống chưa phát hình" ở giữa. |
| `Shared/VirtualCameraIdentity.swift` | `VirtualCameraIdentity`, `VirtualCameraFeed`: Hằng chung của camera ảo (TZ.2), biên dịch vào cả ứng dụng lẫn tiện ích `TrinhChieuCamera`. |
| `main.swift` | Tiện ích camera ảo (TZ.2): chạy như dịch vụ CoreMediaIO, hệ thống nạp khi có phần mềm hỏi danh sách camera. |

<!-- /ban-do:tep -->
