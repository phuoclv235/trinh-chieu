# App/Design: màu, chữ, thành phần chung

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký.

## Việc

Màu, cỡ chữ, bo góc chép từ `design/tokens.css`; nút, đèn trạng thái dùng chung.

## Kiểu chính

`Palette`, `Metrics`, `Typography`, `Lamp`, `ControlButtonStyle`, `FloatingPanelAnchor`

## Tệp nguy hiểm

`Palette.swift` (phải khớp `design/tokens.css`).

## Test

Không có test riêng.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Components.swift` | `ControlButtonStyle`, `ControlButtonBody`, `IconButton`, `KeyCap`, `SectionHeader`, `where` (mở rộng), ...: Nút, nút biểu tượng, phím, nhóm phân đoạn kiểu "không viền" (mẫu `design/khong-vien/`): nền xám `--bg-raised`, bo 3 px, phiến chọn trượt kéo giãn; vạch tab trượt `slidingTabIndicator`. |
| `FloatingPanelAnchor.swift` | `FloatingPanelChrome`, `FloatingPanelAnchor`, `FloatingPanelPolicy`, `FloatingPanelRegistry`, `FloatingPanelWindow`, `FloatingPanelCoordinator`, `FloatingPanelFrame`, `CalloutShape`, `FloatingPanelDragArea`: Bảng nổi dưới nút thanh công cụ, dùng chung cho Đồng hồ (kéo ra được, 30/12) và Kiểm tra (`detachable: false`, `takesKeyOnClick: true`, 31/12): NSPanel không viền con của cửa sổ chính, đặt dưới nút và ép gọn trong cửa sổ (`FloatingPanelCoordinator.frame`), nền liền mũi nhọn (`CalloutShape`) chỉ tâm nút; tách ra thì đặt lại mức `.floating`; `FloatingPanelWindow.beginTyping` lấy phím khi đổi tên; Esc bắt ở `FloatingPanelWindow.sendEvent`; cửa sổ có tiêu đề khác nhận phím thì bảng neo đóng (`FloatingPanelPolicy`); chỉ một bảng neo mở một lúc (`FloatingPanelRegistry`); kéo đầu bảng (`FloatingPanelDragArea`, tự theo chuột) quá 3 điểm thì rời cửa sổ chính thành cửa sổ nổi; `becomesKeyOnlyIfNeeded` giữ phím trình chiếu ở cửa sổ chính. |
| `Lamp.swift` | `Lamp`, `LampRepresentable`, `LampView`: Đèn trạng thái 7 px. |
| `LayerTag.swift` | `LayerTagKind`, `LayerTag`: Biểu tượng riêng của từng lớp, mang màu lớp (mẫu `design/live-glance.html`, nhãn `.ly`). |
| `LiveBreath.swift` | `View` (mở rộng), `LiveBreathModifier`, `LiveBreathRepresentable`, `LiveBreathView`: Hình thu nhỏ đang lên màn ở khung Media "thở" như nút trang Slides: `.liveBreathing(isLive, still:)` (phủ cam + quầng, Core Animation). |
| `Palette.swift` | `Palette`, `Metrics`, `Typography`, `Motion`: Màu của hướng "Bàn trộn" (tầng màu không viền: mặt bàn `bgDesk`, khay, giếng `bgStage`, nút `bgRaised`), chép đúng từ `design/tokens.css`. |

<!-- /ban-do:tep -->
