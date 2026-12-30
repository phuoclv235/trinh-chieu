# App/Design: màu, chữ, thành phần chung

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký.

## Việc

Màu, cỡ chữ, bo góc chép từ `design/tokens.css`; nút, đèn trạng thái dùng chung.

## Kiểu chính

`Palette`, `Metrics`, `Typography`, `Lamp`, `ControlButtonStyle`

## Tệp nguy hiểm

`Palette.swift` (phải khớp `design/tokens.css`).

## Test

Không có test riêng.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Components.swift` | `ControlButtonStyle`, `ControlButtonBody`, `IconButton`, `KeyCap`, `SectionHeader`, `where` (mở rộng), ...: Nút, nút biểu tượng, phím, nhóm phân đoạn kiểu "không viền" (mẫu `design/khong-vien/`): nền xám `--bg-raised`, bo 3 px, phiến chọn trượt kéo giãn; vạch tab trượt `slidingTabIndicator`. |
| `Lamp.swift` | `Lamp`, `LampRepresentable`, `LampView`: Đèn trạng thái 7 px. |
| `LayerTag.swift` | `LayerTagKind`, `LayerTag`: Biểu tượng riêng của từng lớp, mang màu lớp (mẫu `design/live-glance.html`, nhãn `.ly`). |
| `LiveBreath.swift` | `View` (mở rộng), `LiveBreathModifier`, `LiveBreathRepresentable`, `LiveBreathView`: Hình thu nhỏ đang lên màn ở khung Media "thở" như nút trang Slides: `.liveBreathing(isLive, still:)` (phủ cam + quầng, Core Animation). |
| `Palette.swift` | `Palette`, `Metrics`, `Typography`, `Motion`: Màu của hướng "Bàn trộn" (tầng màu không viền: mặt bàn `bgDesk`, khay, giếng `bgStage`, nút `bgRaised`), chép đúng từ `design/tokens.css`. |

<!-- /ban-do:tep -->
