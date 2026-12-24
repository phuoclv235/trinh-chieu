# ViscaSim: công cụ visca-sim (camera PTZ giả)

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống (in ra stdout).

## Việc

Camera PTZ giả cho TV.4 (`plans/giai-doan-3/TV.4-dieu-khien-camera-ptz.md` mục 4): nghe VISCA qua UDP hoặc TCP, trả lời theo kiểu hãng (`--profile sony|obsbot|ptzoptics`), in từng lệnh nhận được. Dùng khi thử tay trên Mac lúc chưa có camera: `swift run --package-path Packages/TrinhChieuCore visca-sim --profile ptzoptics --tcp 5678`. Phần trả lời thuần nằm ở `ControlLink/VISCASimulator.swift`.

## Kiểu chính

`State`

## Tệp nguy hiểm

Không.

## Test

Phần thuần: `Tests/ControlLinkTests/VISCACodecTests.swift`. Tệp này chỉ là vòng socket, thử tay.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `main.swift` | `State`: visca-sim: camera PTZ giả cho TV.4. |

<!-- /ban-do:tep -->
