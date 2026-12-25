# App/Inputs: Nguồn vào bắt cửa sổ

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `input`.

## Việc

Nguồn bắt cửa sổ (TZ.4) và Nguồn Zoom từ cửa sổ ứng dụng Zoom: chọn, cắt, nhận lại cửa sổ.

## Kiểu chính

`CaptureSourcesController`, `ZoomSourceController`, `ZoomSourceSheet`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/CaptureSourcesTests.swift`, `App/TrinhChieuTests/SourceAdjustSheetTests.swift`, `App/TrinhChieuTests/ZoomSourceTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `CameraChooser.swift` | `AppEnvironment` (mở rộng) |
| `CaptureSourcesController.swift` | `CaptureSourcesController`, `InputDemand` (mở rộng), `PickerObserver`: Nguồn bắt hình của máy này (TZ.4 PR 2b): danh sách lưu trong cài đặt, chạy chụp theo cảnh đang lên qua ``ScreenCaptureSupervisor``, thêm nguồn bằng bảng chọn của macOS, hình thu nhỏ cho thẻ trong khun; TM.12: nhu cầu camera máy con chuyển cho `NodeBridge` (`onNodeCameraDemand`, `setNodeCameraPreview`), không tính vào trần camera cắm máy này |
| `SourceAdjustImaging.swift` | `SourceAdjustImaging`: Phần ảnh của hộp Chỉnh hình nguồn (N3a.3): vẽ khung thô với phép chỉnh giống bộ trộn, đổi điểm bấm trên ô xem sang điểm trên khung thô, đọc màu trung bình quanh điểm đó cho "Lấy trắng". |
| `WebPageAudio.swift` | `WebPageAudio`, `WebAudioBackend` (hàng đợi riêng cho mọi lời gọi Core Audio), `TapSession`, `TapMixer`, `WebKitAudioProcesses`: tiếng trang web lên hội trường và Zoom: process tap các tiến trình WebKit của Hệ thống, thiết bị gộp riêng tư với thiết bị ra của tiếng clip, chép vào cặp kênh tiếng clip, mờ tắt 0,3 s; tắt tiếng trong trang khi không lên màn |
| `WebPageControlWindow.swift` | `WebPageControlWindow`, `WebPageControlBar`: cửa sổ điều khiển trang: kéo cửa sổ trang vào màn điều khiển, thanh trên (lùi, tới, tải lại, địa chỉ, thu phóng, Giữ hình ⌘.) và viền (cam khi lên màn, xanh băng khi Giữ hình) là cửa sổ con, không lọt vào khung chụp |
| `WebPageHost.swift` | `WebPageWindow`, `WebPageHost`: một trang đang chạy: `WKWebView` trong cửa sổ không bị kéo về màn, tắt phát hiện che, luật điều hướng, tải có hạn 15 s, từ chối quyền, hộp thoại không chặn |
| `WebPageSources.swift` | `WebPageSources`: tạo, đỗ, giải phóng trang của Nguồn trang web theo nhu cầu (TH.1 PR 2); đỗ lại khi đổi, rút màn; theo dõi khoá màn hình; báo số cửa sổ cho bộ chụp |
| `ZoomSourceController.swift` | `ZoomWindowCandidate`, `ZoomSourceSettings`, `ZoomSourceController`: Tìm cửa sổ Zoom, xin quyền, chụp cửa sổ làm nguồn vào `zoom-window` (TZ.3). |
| `ZoomSourceSheet.swift` | `ZoomSourceSheet`, `WindowCard`, `ZoomCropEditor`, `CropCanvas`: Hộp thiết lập Nguồn Zoom (TZ.3), theo mẫu `design/zoom-source.html`: xin quyền, quyền bị từ chối, Zoom chưa mở, chọn cửa sổ, khung cắt. |

<!-- /ban-do:tep -->
