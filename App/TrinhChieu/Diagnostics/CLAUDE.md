# App/Diagnostics: chẩn đoán treo và sự cố

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `diag`.

## Việc

Bộ canh luồng chính, chụp stack khi đứng (`treo-*.txt`), MetricKit, ghi nhật ký sự cố, menu Trợ giúp > Mở thư mục chẩn đoán.

## Kiểu chính

`AppDiagnostics`, `MainThreadWatchdog`, `HangSampler`, `MetricKitReceiver`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/DiagnosticsTests.swift`, `App/TrinhChieuTests/HangSamplerTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AppDiagnostics.swift` | `DiagnosticsContext`, `AppDiagnostics`: Chẩn đoán cục bộ của ứng dụng (TR.4 PR 2): bộ canh luồng chính, báo cáo MetricKit, thoát không sạch, lời báo ở màn điều khiển. |
| `DiagnosticSwitches.swift` | `DiagnosticSwitches`: Công tắc chẩn đoán để tách phần CPU lúc đứng yên (T1.16 PR 1). |
| `DiagnosticsCommands.swift` | `DiagnosticsCommands`: Trình đơn Trợ giúp: "Mở thư mục chẩn đoán", "Xuất gói chẩn đoán…" (TR.4). |
| `FrameStatsCSV.swift` | `FrameStatsCSV`: Ghi số đo khung hình mỗi giây ra tệp CSV để đo dưới tải họp (TR.7 PR 1) và lúc đứng yên (T1.16). |
| `HangSampler.swift` | `HangSampler`: Chụp stack khi luồng chính đứng (vụ 0.9.4 đứng 39,6 giây giữa buổi nhóm 2026-12-11, macOS không ghi lại stack). |
| `MainThreadWatchdog.swift` | `MainThreadBeacon` (cũng là `uiAge` của nhịp tim máy dự phòng), `MainThreadWatchdog`: Bộ canh luồng chính (TR.4 PR 2, phương án 1.1 B). |
| `MetricKitReceiver.swift` | `MetricKitReceiver`: Nhận báo cáo chẩn đoán của macOS qua MetricKit (TR.4 PR 2): crash, treo, CPU, ghi đĩa. |

<!-- /ban-do:tep -->
