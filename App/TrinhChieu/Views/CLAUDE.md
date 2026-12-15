# App/Views: cửa sổ chính

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `app`.

## Việc

Gốc cửa sổ chính, thanh công cụ, chuyển chế độ, bản xem trước đầu ra, thanh cảnh báo, màn chào.

## Kiểu chính

`RootView`, `MainWindowView`, `MainToolbar`, `OutputPreview`, `WarningBanner`, `LiveWorkspace`

## Tệp nguy hiểm

`OutputPreview.swift` (xem trước phải giống hệt đầu ra).

## Test

`App/TrinhChieuTests/PreviewHostTests.swift`, `App/TrinhChieuTests/FloatingPreviewTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `MainToolbar.swift` | `MainToolbar`, `ModeSwitcher`, `ToolbarClock`, `PaletteLauncher`, `StateToggleLabel`, `RehearsalToggle`, ...: Thanh công cụ tự vẽ của cửa sổ chính (mẫu `design/live.html`): chế độ, ô mở Bảng lệnh, giờ thật, chỉ báo khung hình, Tập dượt, Đóng băng, ẩn hiện dải màn hình. |
| `MainWindow.swift` | `RootView`, `LibraryProblemView`, `MainWindowView`: Gốc của cửa sổ chính: khởi động, các trạng thái lỗi khi mở, rồi cửa sổ làm việc. |
| `OutputPreview.swift` | `OutputPreview`, `PreviewHostView`, `OutputPreviewCard`, `MiniOutputPreview`, `BlindZoneGuide`, `FloatingPreviewCorner`, ...: Gắn lớp xem trước của lõi dựng hình (`RenderEngine.previewLayer`) vào cây lớp của giao diện. |
| `WarningBanner.swift` | `WarningBanner`, `WarningList`: Thanh cảnh báo dưới thanh công cụ: cảnh báo khẩn nhất, cách khắc phục, và danh sách đầy đủ khi có nhiều cảnh báo. |
| `WelcomeView.swift` | `WelcomeView`: Màn chào ba bước khi thư viện còn trống, nằm trong cửa sổ chính. |
| `WindowChrome.swift` | `WindowConfigurator`, `WindowDragArea`, `FilePicker`: Đặt kiểu cửa sổ chính: thanh tiêu đề trong suốt, nội dung tràn lên vùng tiêu đề, thanh công cụ rỗng kiểu unified để ba nút đỏ vàng xanh nằm giữa thanh công cụ tự vẽ cao 52 điểm (mẫu `design/live.html` |
| `Workspaces.swift` | `LiveWorkspace`, `FocusReporter`: Chế độ Trực tiếp (T1.20 phương án B): dải màn hình trên cùng (``LiveMonitorBand``: khung LED, Lớp, Cảnh, Màn hình nhắc, Zoom, Phiên dịch), mép dưới kéo được |

<!-- /ban-do:tep -->
