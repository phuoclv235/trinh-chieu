# App/Updates: tự cập nhật

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `update`.

## Việc

Sparkle (TU.1): kiểm (mỗi lần mở app, `scheduleLaunchCheck`, và mỗi 6 giờ), tải, cài bản mới; chặn khi đang chiếu; quay về bản trước. Lượt kiểm khi mở app: mở lúc đang chiếu thì chờ yên 10 phút rồi kiểm; có bản mới thì tự đưa hộp lên ngay (delegate `SPUStandardUserDriverDelegate`), vì Sparkle chỉ coi 3 giây sau khi khởi động là "vừa mở app" và hoãn hộp tới lần bạn quay lại app. Phát hành: `docs/phat-hanh.md`.

## Kiểu chính

`AppUpdater`, `UpdateGate`, `PreviousVersion`

## Tệp nguy hiểm

`AppUpdater.swift` (khoá công khai Sparkle ở Info.plist).

## Test

`App/TrinhChieuTests/AppUpdateTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AppUpdater.swift` | `AppUpdater`, `UncheckedHandler`: Tự cập nhật bằng Sparkle (TU.1): kiểm mỗi lần mở app và mỗi 6 giờ, hỏi trước khi tải và cài, **không bao giờ** kiểm hay khởi động lại để cài khi đang trình chiếu (``UpdateGate``). |
| `PreviousVersion.swift` | `PreviousVersion`: Bản trước của ứng dụng để quay về khi bản mới có lỗi (TU.1). |
| `UpdateCommands.swift` | `UpdateCommands`: Mục cập nhật trong menu ứng dụng, ngay dưới "Giới thiệu" (TU.1). |
| `UpdateGate.swift` | `UpdateGate`: Khi nào Hệ thống được kiểm, tải và cài bản mới (TU.1). |

<!-- /ban-do:tep -->
