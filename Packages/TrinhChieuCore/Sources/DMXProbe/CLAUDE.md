# DMXProbe: công cụ dmx-probe

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống (in ra stdout, stderr).

## Việc

Thử tay đường xuất DMX từ dòng lệnh (TL.0): `swift run --package-path Packages/TrinhChieuCore dmx-probe scan|ports|set|ramp|chase|listen|jitter|fade`. `fade` dựng giàn một đèn theo loại dựng sẵn (`--fixture-profile`) rồi chạy một nguồn mờ vào qua `LightingRunner` thật. Dừng bằng Ctrl-C, không gửi khung 0 khi dừng. Kết quả thử trên Mac ghi vào `docs/ket-qua-ban-thu-dmx.md`.

## Kiểu chính

`Options`, `Output`, `runFade`

## Tệp nguy hiểm

Không.

## Test

Chưa có test tự động (phần mã hoá và gửi đã có ở `LightingIOTests`); thử tay theo TL.0 mục 4.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `main.swift` | `Options`, `Output`, `runFade`: các lệnh của `dmx-probe`, đọc tuỳ chọn, mở đường gửi theo `--via`, nhịp 40 khung/giây theo mốc tuyệt đối. |

<!-- /ban-do:tep -->
