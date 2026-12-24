# SettingsTransfer: xuất nhập cấu hình

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `settings`.

## Việc

Gói cấu hình `.tccfg` (TC.1): chọn nhóm cài đặt, mã hoá bằng mật khẩu, xem trước khi nhập. TM.11: gói đã lọc gửi máy dự phòng (`StandbySettings`), đi qua đường chưa mã hoá nên thêm nhóm mới vào `SettingsGroup` phải quyết định có gửi không.

## Kiểu chính

`SettingsBundle`, `SettingsArchive`, `ImportPreview`, `SystemSettingsCrypto`, `StandbySettings`

## Tệp nguy hiểm

`SettingsArchive.swift` (định dạng tệp `.tccfg`).

## Test

`Packages/TrinhChieuCore/Tests/SettingsTransferTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ImportPreview.swift` | `ImportChange`, `ImportPreview`: So sánh tệp với máy và áp phần bạn chọn. |
| `SettingsArchive.swift` | `SettingsTransferError`, `SettingsCrypto`, `SettingsArchive`: Định dạng tệp `.tccfg`: phần đầu JSON đọc được (định dạng, tham số dẫn khoá, nonce) và phần thân là ``SettingsBundle`` mã hoá AES-256-GCM bằng khoá dẫn từ mật khẩu. |
| `SettingsBundle.swift` | `SettingsGroup`, `SettingsValue`, `SettingsEntry`, `SettingsBundle`: Toàn bộ nội dung đã giải mã của một tệp cấu hình. |
| `SettingsTransferUIText.swift` | `SettingsTransferUIText`: Chữ giao diện sinh ở `SettingsTransfer` theo ngôn ngữ giao diện (TQ.1). |
| `StandbySettings.swift` | `StandbySettings`: gói cài đặt gửi máy dự phòng (TM.11 mục 4.3): nhóm nào được gửi, bỏ mọi khoá bí mật, lọc cả lúc gửi lẫn lúc đọc, trần 1 MB. |
| `SystemSettingsCrypto.swift` | `SystemSettingsCrypto`: Mã hoá thật trên macOS |

<!-- /ban-do:tep -->
