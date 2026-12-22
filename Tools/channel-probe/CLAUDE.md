# Tools/channel-probe: bản thử cặp kênh tiếng clip (TK.1 PR 0)

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống.

## Việc

Thử xem `AVPlayer` phát ra thiết bị gộp riêng tư có theo "kênh stereo ưa dùng" không (đường A của TK.1). Đo bằng BlackHole 2ch, không cần nghe. Kết quả ghi ở `plans/giai-doan-3/TK.1-cap-kenh-tieng-clip.md` mục 6.

## Kiểu chính

Không có kiểu dùng chung.

## Tệp nguy hiểm

Không.

## Test

Chạy tay trên Mac có BlackHole: `Tools/channel-probe/build.sh && Tools/channel-probe/channel-probe --other "LCD"`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Sources/main.swift` | `Meter`: TK.1 PR 0: bản thử chọn đường cho tiếng clip theo cặp kênh. |

<!-- /ban-do:tep -->
