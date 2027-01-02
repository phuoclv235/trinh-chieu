# App/Diagnostics: chẩn đoán treo và sự cố

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `diag`.

## Việc

Bộ canh luồng chính, chụp stack khi đứng (`treo-*.txt`), MetricKit, ghi nhật ký sự cố, Sổ sự kiện có mã (`AppDiagnostics.record`), bộ đo sức khoẻ 10 giây (`HealthSampler`), hộp Xuất gói chẩn đoán có xem trước và che dữ liệu (`DiagnosticExportWindow`, TR.9), Bảng Tình trạng `⌥⌘I` và "Đánh dấu lúc này" `⌥⌘J` (`HealthBoardWindow`, TR.9), menu Trợ giúp > Mở thư mục chẩn đoán. Thiết bị chỉ quan sát (TR.9 PR 6): camera (`CaptureSourcesController.onCameraLink`), micrô phiên dịch và tiếng gửi Zoom (`onPresenceChange`), bàn MIDI (`ControlLinkService.updateDevices`), dây USB-DMX (`LightingModule.reportCable`), Cầu nối Zoom (`ZoomBridgeClient.onLinkChange`) báo `linkLost`/`linkBack`; sổ vắng ở lõi `LinkPresenceBook`, chập chờn qua `LinkObserver`. PR 7: mạng (`startNetworkWatch`), ổ thư viện, máy con. PR 8: tiếng gửi Zoom đứng yên `zoom-010` (`ZoomBridgeClient.onSendAudioStall`), nhật ký hệ thống của lần chạy này trong gói (`SystemLogReader`, `nhat-ky-he-thong.txt`), menu ẩn "Thử: giả rớt thiết bị" (`simulateLinkDrops`, chỉ bản Debug với `TRINHCHIEU_DIAGNOSTICS_TEST=1`). Bài Hướng dẫn "Đọc Bảng Tình trạng": `App/Resources/Help/doc-bang-tinh-trang.md`.

## Kiểu chính

`AppDiagnostics`, `MainThreadWatchdog`, `HangSampler`, `MetricKitReceiver`, `HealthSampler`, `DiagnosticExportWindow`, `HealthBoardWindow`, `SystemLogReader`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/DiagnosticsTests.swift`, `App/TrinhChieuTests/HangSamplerTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AppDiagnostics.swift` | `DiagnosticsContext`, `AppDiagnostics`: Chẩn đoán cục bộ của ứng dụng (TR.4 PR 2): bộ canh luồng chính, báo cáo MetricKit, thoát không sạch, lời báo ở màn điều khiển. |
| `DiagnosticExportWindow.swift` | `DiagnosticExportModel`, `DiagnosticExportWindow`, `DiagnosticExportView`: Hộp Xuất gói chẩn đoán (TR.9 mục 2.3, mẫu `design/diagnostics.html` mục 3): chọn khoảng thời gian, xem gói có gì và Hệ thống đã che gì, xem tóm tắt, rồi mới chọn nơi lưu. |
| `DiagnosticFacts.swift` | `DiagnosticFacts`: Thông tin máy cho gói chẩn đoán (TR.9 mục 2.3), theo danh sách cho phép: kiểu máy, bộ nhớ, màn (độ phân giải, tần số quét), vài cài đặt dạng bật tắt hay số. |
| `DiagnosticSwitches.swift` | `DiagnosticSwitches`: Công tắc chẩn đoán để tách phần CPU lúc đứng yên (T1.16 PR 1). |
| `DiagnosticsCommands.swift` | `DiagnosticsCommands`: Trình đơn Trợ giúp: "Mở thư mục chẩn đoán", "Xuất gói chẩn đoán…" (TR.4). |
| `FrameStatsCSV.swift` | `FrameStatsCSV`: Ghi số đo khung hình mỗi giây ra tệp CSV để đo dưới tải họp (TR.7 PR 1) và lúc đứng yên (T1.16). |
| `HangSampler.swift` | `HangSampler`: Chụp stack khi luồng chính đứng (vụ 0.9.4 đứng 39,6 giây giữa buổi nhóm 2026-12-11, macOS không ghi lại stack). |
| `HealthBoardWindow.swift` | `HealthBoardModel`, `HealthBoardWindow`, `HealthBoardView`, `DeviceRowView`, `TraceView`, `MetricRowView`, ...: Bảng Tình trạng (TR.9 mục 2.2, mẫu `design/diagnostics.html` mục 1): thiết bị và kết nối có dải nhịp 10 phút, sức khoẻ máy, dòng thời gian của buổi. |
| `HealthSampler.swift` | `HealthSampler`: Bộ đo sức khoẻ (TR.9 mục 3.4): mỗi 10 giây, ở hàng đợi nền, đo bộ nhớ (`phys_footprint`), CPU, nhiệt, đĩa trống của ổ thư viện và khung rớt từng đầu ra |
| `KeychainGate.swift` | `KeychainGate`: mọi lệnh Keychain của app đi qua đây; bản Debug có `TC_DIAG_NO_KEYCHAIN=1` thì coi Keychain trống, không đọc ghi Keychain thật |
| `MainThreadWatchdog.swift` | `MainThreadBeacon` (cũng là `uiAge` của nhịp tim máy dự phòng), `MainThreadWatchdog`: Bộ canh luồng chính (TR.4 PR 2, phương án 1.1 B). |
| `MetricKitReceiver.swift` | `MetricKitReceiver`: Nhận báo cáo chẩn đoán của macOS qua MetricKit (TR.4 PR 2): crash, treo, CPU, ghi đĩa. |
| `RibbonSample.swift` | `RibbonSample`, `AppEnvironment` (mở rộng): Dải Zoom bằng thẻ tên mẫu ngoài phòng Zoom và đặt sẵn khối dải lúc mở app (`TC_DIAG_FAKE_ZOOM_RIBBON`, `TC_DIAG_RIBBON_FRAME`), chỉ bản Debug |
| `SystemLogReader.swift` | `SystemLogReader`: Nhật ký hệ thống của chính app cho gói chẩn đoán (`nhat-ky-he-thong.txt`, TR.9 mục 3.1 phương án B, PR 8). |
| `ZoomRoomsSample.swift` | `ZoomRoomsSample`: phòng Zoom mẫu trong bộ nhớ, coi như có Client ID (`TC_DIAG_FAKE_ZOOM_ROOMS=N`), không đọc ghi `zoom.rooms` hay Keychain; chỉ bản Debug |

<!-- /ban-do:tep -->
