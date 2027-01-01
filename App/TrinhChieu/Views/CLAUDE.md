# App/Views: cửa sổ chính

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `app`.

## Việc

Gốc cửa sổ chính, thanh công cụ, chuyển chế độ, bản xem trước đầu ra, thanh cảnh báo, màn chào.

## Kiểu chính

`RootView`, `MainWindowView`, `MainToolbar`, `OutputPreview`, `WarningRows`, `LiveWorkspace`

## Tệp nguy hiểm

`OutputPreview.swift` (xem trước phải giống hệt đầu ra).

## Test

`App/TrinhChieuTests/PreviewHostTests.swift`, `App/TrinhChieuTests/FloatingPreviewTests.swift`, `App/TrinhChieuTests/WindowCornerTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ConfirmDelete.swift` | `confirmingDelete`, `ConfirmDeleteBar`: dải hỏi lại "Xoá … ?" (Giữ lại / Xoá) nằm ngay trong khối, không phải hộp thoại nên phím trình chiếu vẫn chạy; tự tắt sau 10 giây. Dùng khi xoá kiểu đồng hồ, vị trí PTZ, bố cục Sân khấu, phòng Zoom, camera và nguồn vào |
| `MainToolbar.swift` | `MainToolbar`, `ModeSwitcher`, `ToolbarClock`, `PaletteLauncher`, `StateToggleLabel`, `RehearsalToggle`, ...: Thanh công cụ tự vẽ của cửa sổ chính (mẫu `design/live.html`): chế độ, ô mở Bảng lệnh, giờ thật, chỉ báo khung hình, Tập dượt, Đóng băng, ẩn hiện dải màn hình. |
| `MainWindow.swift` | `RootView`, `LibraryProblemView`, `MainWindowView`: Gốc của cửa sổ chính: khởi động, các trạng thái lỗi khi mở, rồi cửa sổ làm việc. |
| `OutputPreview.swift` | `OutputPreview`, `PreviewHostView`, `OutputPreviewCard`, `MiniOutputPreview`, `BlindZoneGuide`, `FloatingPreviewCorner`, ...: Gắn lớp xem trước của lõi dựng hình (`RenderEngine.previewLayer`) vào cây lớp của giao diện. |
| `PlainKeyMonitor.swift` | `PlainKeyMonitor`, `PlainKeyMonitorView`: Nghe một phím trơn (không `⌘ ⌥ ⌃ ⇧`) trong cửa sổ chứa view này, khi cửa sổ đang nhận phím, không có hộp thoại và con trỏ gõ không ở ô chữ: như phím `/` vào ô tìm (T1.26). |
| `RecordButton.swift` | `RecordButton`, `RecordDot`, `ElapsedText`, `RecordingFormat`: Nút Ghi trên thanh công cụ (TG.1 PR 3, mẫu `design/recording.html`): bốn trạng thái Sẵn sàng, Đang ghi, Cảnh báo (vẫn ghi), Lỗi (đã dừng). |
| `RecordingPanel.swift` | `RecordingPanel`: Bảng chi tiết của nút Ghi (mẫu `design/recording.html`): đầu bảng theo trạng thái, các dòng sự thật (ghi gì, lưu vào đâu, còn trống, tiếng, tên tệp), cảnh báo vàng hay lỗi đỏ, hàng nút cuối. |
| `TickingViews.swift` | `TickingCanvas`, `TickingCanvasView`, `TickingText`, `TickingProgressStripe`: ô tự hẹn giờ và tự vẽ bằng AppKit (đồng hồ, thời gian còn lại, vạch tiến độ, thanh tua), nhịp không đụng đồ thị SwiftUI nên cửa sổ chính không dàn lại mỗi nhịp. |
| `WarningBanner.swift` | `performRemedy`, `remedyTitle`, `WarningRows`: Cách sửa của từng cảnh báo và các dòng "Đang xảy ra" trong cửa sổ Kiểm tra (dải cảnh báo dưới thanh công cụ đã bỏ 30/12). |
| `WelcomeView.swift` | `WelcomeView`: Màn chào ba bước khi thư viện còn trống, nằm trong cửa sổ chính. |
| `WindowChrome.swift` | `WindowConfigurator`, `WindowDragArea`, `FilePicker`, `WindowFullScreen`, `FullScreenReader`, `WindowCornerRadius`, `WindowEdgeBorder`, `WindowCornerReader`: Viền trạng thái sát mép (viền hồng Tập dượt) bo theo góc thật của cửa sổ (`_cornerRadius`, dự phòng theo phiên bản macOS), vuông khi toàn màn hình. Toàn màn hình thì ẩn thanh công cụ rỗng (nếu không nó phủ nền đặc lên thanh tự vẽ) và bỏ khoảng chừa ba nút. Đặt kiểu cửa sổ chính: thanh tiêu đề trong suốt, nội dung tràn lên vùng tiêu đề, thanh công cụ rỗng kiểu unified để ba nút đỏ vàng xanh nằm giữa thanh công cụ tự vẽ cao 52 điểm (mẫu `design/live.html` |
| `WindowCloseGuard.swift` | `WindowCloseGuard`, `WindowCloseGuardView`: Chặn đóng cửa sổ chứa view này khi `shouldClose` trả `false` (nút đỏ và `⌘W`), để hỏi bạn trước (T1.14, hộp đóng Cửa sổ Soạn thảo). |
| `Workspaces.swift` | `LiveWorkspace`, `FocusReporter`: Chế độ Trực tiếp (T1.20 phương án B): dải màn hình trên cùng (``LiveMonitorBand``: khung LED, Lớp, Cảnh, Màn hình nhắc, Zoom, Phiên dịch), mép dưới kéo được |

<!-- /ban-do:tep -->
