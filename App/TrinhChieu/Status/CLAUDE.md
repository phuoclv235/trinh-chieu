# App/Status: chỉ báo và cảnh báo

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `app`.

## Việc

Chỉ báo khung hình, thanh cảnh báo gom từ thư viện, đầu ra, thiết bị, dải báo sau khôi phục.

## Kiểu chính

`FrameHealth`, `WarningCenter`, `AppWarning`, `RecoveryBanner`, `StatusCheckButton`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/FrameHealthTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AutoRecordingStrip.swift` | `AutoRecordingStrip`: Dải báo của tự ghi theo mục (TG.2): còn ít phút tới trần (Ghi thêm 30 phút), đã tự dừng vì chạm trần, vẫn ghi sau khi đóng chương trình. |
| `FrameHealth.swift` | `FrameHealth`: Chỉ báo khung hình trên thanh công cụ, tính từ `RenderStatistics` mỗi giây. |
| `RecordingRecoveryStrip.swift` | `RecordingRecoveryStrip`, `StartupBanners`: Dải báo sau khi sập lúc đang ghi (TG.1 PR 3, mẫu `design/recording.html` trạng thái "crash"): tệp ghi dở vẫn xem được tới lúc sập. |
| `RecoveryBanner.swift` | `RecoveryNotice`, `RecoveryBanner`: Dải báo sau khi khôi phục (TR.2 mục 3), cùng kiểu thanh cảnh báo. |
| `StatusCheckButton.swift` | `StatusLevel`, `AppWarning` (mở rộng), `StatusSymbol`, `StatusCheckButton`, `StatusPanel`: Nút Kiểm tra trên thanh công cụ, ngay trước nút LIVE (30/12): biểu tượng mức trước chữ, tự kiểm lúc mở app, bấm mở bảng nổi Kiểm tra ngay dưới nút (`StatusPopoverAnchor`, `PreflightController.isPanelShown` mở đóng bảng) gom thành một danh sách: nhóm "Cần xử lý ngay" (cảnh báo đang xảy ra, dải "Live đang tắt" cũ) rồi kết quả Kiểm tra đã bỏ dòng trùng (`AppWarning.duplicatedFindingKinds`), cao theo nội dung tới 640 mới cuộn; sự cố nặng (`AppWarning.isCritical`) chỉ làm nút đỏ đặc, không có thẻ nổi (Phuoc bỏ 30/12). |
| `StatusPopover.swift` | `StatusPopoverAnchor`: bảng nổi Kiểm tra neo dưới nút (Phuoc chọn A 30/12, mẫu `design/status-popover.html`): NSPopover `.applicationDefined`, bấm cửa sổ chính không đóng bảng và không mất cú bấm; neo là NSView không nhận chuột. |
| `WarningCenter.swift` | `AppWarning`, `WarningCenter`, `OutputRole` (mở rộng): Gom cảnh báo từ thư viện (`loadProblems`), lõi dựng hình (nguồn lỗi, phông thiếu, chữ tràn) và đầu ra (màn bị rút, màn đang chứa cửa sổ chính). |

<!-- /ban-do:tep -->
