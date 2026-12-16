# Extensions/Curtain: tiến trình phụ Màn chắn

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** riêng `app.trinhchieu.TrinhChieu.Curtain` (`Server`, `App`).

## Việc

`TrinhChieuCurtain.app` trong `Contents/Helpers` của Hệ thống (TR.3, đặc tả `plans/do-ben/TR.3-man-chan-va-tu-mo-lai.md`): nghe ổ cắm Unix, ánh xạ vùng nhớ chung của từng đầu ra, giữ một cửa sổ ngay dưới mỗi cửa sổ đầu ra; Hệ thống chết mà không gửi `bye` thì hình giữ hiện ra và Màn chắn mở lại Hệ thống (tối đa 3 lần liền theo `CurtainRelaunchPolicy`), quá thì hộp thoại. Phía Hệ thống: `App/TrinhChieu/Outputs/CurtainClient.swift`.

## Kiểu chính

`CurtainAppDelegate`, `CurtainServer`, `HoldWindow`

## Tệp nguy hiểm

`CurtainServer.swift` (dữ liệu từ tiến trình khác: kiểm biên trước khi dùng).

## Test

Lõi ở `Packages/TrinhChieuCore/Tests/CurtainKitTests/`; phần này thử tay theo danh sách trong đặc tả mục 3.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `CurtainAppDelegate.swift` | `CurtainAppDelegate`: Luồng chính của Màn chắn: cửa sổ giữ hình theo UUID màn, chính sách mở lại (`CurtainRelaunchPolicy`), hộp thoại khi thôi không mở nữa (TR.3 mục 1.4 đến 1.6). |
| `CurtainServer.swift` | `CurtainServer`: Ổ cắm, vùng nhớ chung và bản chụp hình của Màn chắn, chạy trên một hàng đợi nền riêng (TR.3 mục 1.2). |
| `HoldWindow.swift` | `HoldWindow`: Cửa sổ Màn chắn của một màn đầu ra: không viền, phủ kín màn, luôn nằm ngay dưới cửa sổ đầu ra của Hệ thống (mức `.screenSaver` trừ 1). |
| `main.swift` | Màn chắn (TR.3): ứng dụng phụ không hiện ở Dock, giữ khung cuối trên màn đầu ra khi Hệ thống sập và mở lại nó. |

<!-- /ban-do:tep -->
