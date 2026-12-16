# Extensions/ZoomBridge: Cầu nối Zoom

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** riêng `app.trinhchieu.ZoomBridgeHost` (tiến trình Kit).

## Việc

Dịch vụ XPC `TrinhChieuZoomBridge` (`Service/`) chuyển sang gói tải riêng `ZoomBridgeHost.app` (`Kit/`, Objective-C, mang ZoomSDK). Giao thức JSON ở `Shared/`; khung hình qua bể IOSurface.

## Kiểu chính

`ZBEngine`, `ZBStream`, `KitLoader`, `ZoomBridgeWire`, `ZoomBridgeServiceXPC`, `ZoomBridgeKitVersion`

## Tệp nguy hiểm

Mọi tệp `Kit/`: đổi thì chạy `scripts/zoom-kit-version.sh` và đóng gói lại Kit (`scripts/dong-goi-zoom-bridge-kit.sh`).

## Test

`App/TrinhChieuTests/ZoomBridgeClientTests.swift`; Kit thử tay bằng `Tools/zoom-probe`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Kit/ZBEngine.h` | `ZBEngine`, `TCZoomBridgeService`, `TCZoomBridgeEvents`: Trùng bộ chọn với `ZoomBridgeServiceXPC` (Shared/ZoomBridgeXPC.swift), phía ứng dụng. |
| `Kit/ZBEngine.m` | `ZBEngine`: Bộ máy Cầu nối Zoom (TZ.7): phần duy nhất dùng ZoomSDK. |
| `Kit/ZBHost.m` | `ZBHost`: Tệp chạy của ZoomBridgeHost.app (TZ.7). |
| `Kit/ZBStream.h` | `ZBStream`: Một luồng hình nhận từ Zoom (TZ.7 PR 2): một ZoomSDKRenderer, khung YUV420p đổi sang BGRA vào bể 3 IOSurface. |
| `Kit/ZBStream.m` | `ZBStream` |
| `Service/ZoomBridgeService.swift` | `ZoomBridgeFallbackService`: Dịch vụ dự phòng khi không chuyển được sang thành phần Cầu nối (thiếu, chữ ký hỏng): trả lỗi cho lệnh mở để Hệ thống báo "Thiếu thành phần Cầu nối Zoom", vẫn trả lời ping, bỏ qua mọi lệnh khác. |
| `Service/main.swift` | Dịch vụ XPC Cầu nối Zoom (TZ.7): kiểm chữ ký thành phần ZoomBridgeHost.app rồi chuyển hẳn tiến trình sang tệp chạy của nó. |
| `Shared/KitLoader.swift` | `KitLoader`: Kiểm `ZoomBridgeHost.app` (thành phần tải riêng mang ZoomSDK) trước khi chuyển tiến trình sang nó. |
| `Shared/ZoomBridgeKitVersion.swift` | `ZoomBridgeKitVersion`: Phiên bản gói Cầu nối Zoom (`ZoomBridgeHost.app`, TZ.16) mà bản Hệ thống này cần. |
| `Shared/ZoomBridgeWire.swift` | `ZoomBridgeWire`: Lệnh và sự kiện JSON giữa Hệ thống và bộ máy Cầu nối (`ZoomBridgeKit`, Objective-C đọc cùng định dạng). |
| `Shared/ZoomBridgeXPC.swift` | `ZoomBridgeServiceXPC`, `ZoomBridgeEventsXPC`, `ZoomBridgeIdentity`: Giao thức XPC giữa Hệ thống và Cầu nối Zoom (TZ.7), biên dịch vào cả ứng dụng lẫn dịch vụ `TrinhChieuZoomBridge`. |

<!-- /ban-do:tep -->
