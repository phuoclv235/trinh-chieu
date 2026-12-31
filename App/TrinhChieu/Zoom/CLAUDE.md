# App/Zoom: Cầu nối Zoom phía ứng dụng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `zoom`.

## Việc

Mở dịch vụ XPC Cầu nối, vào phòng (ZAK, JWT), người dự, khung hình Zoom thành texture, Sân khấu Zoom, gửi hình và tiếng lên Zoom, tiếng Zoom ra hội trường, cài gói Cầu nối.

## Kiểu chính

`ZoomBridgeClient`, `ZoomMeetingController`, `ZoomFeedHub`, `ZoomStageSource`, `ZoomSendController`, `ZoomAudioCapture`, `ZoomAudioOutput`, `ZoomAccount`, `ZoomBridgeKitInstaller`

## Tệp nguy hiểm

`ZoomJWT.swift`, `ZoomAccount.swift` (khoá, token: không ghi vào log).

## Test

`App/TrinhChieuTests/ZoomBridgeClientTests.swift`, `App/TrinhChieuTests/ZoomMeetingControllerTests.swift`, `App/TrinhChieuTests/ZoomFeedHubTests.swift`, `App/TrinhChieuTests/ZoomBridgeKitInstallerTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ZoomAccount.swift` | `ZoomAccount`, `ZoomLoopbackServer`, `ZoomLoopbackOnce`: Tài khoản Zoom đã đăng nhập trên máy này (TZ.17), để Cầu nối "Oneway Studio" tự vào phòng như người trong tài khoản: đi thẳng qua phòng chờ và được tự duyệt quyền ghi cục bộ (theo cài đặt phòng), khôn |
| `ZoomAudioCapture.swift` | `ZoomAudioCapture`: Tiếng hội trường gửi lên Zoom (TZ.13b): thu một cặp kênh của thiết bị chọn ở Cài đặt › Âm thanh › Tiếng gửi lên Zoom (ví dụ Wing USB 7–8, bus mix-minus không có tiếng Zoom về), trộn về một kênh, đổi s |
| `ZoomAudioOutput.swift` | `ZoomAudioMode`, `ZoomAudioOutput`: Tiếng Zoom ra hội trường (TZ.13a, bản tối thiểu): nhận tiếng trộn của cả phòng từ Cầu nối (PCM 16 bit, 48 kHz, mỗi tin khoảng 10 ms) và phát ra thiết bị, cặp kênh chọn ở Cài đặt › Âm thanh › Tiếng Zoo |
| `ZoomBridgeClient.swift` | `ZoomBridgeClient`, `EventSink`, `OnceFlag`: Một Cầu nối Zoom nhìn từ Hệ thống (TZ.7): mở dịch vụ XPC, vào phòng, theo dõi trạng thái và danh sách người dự, giám sát treo và crash theo bảng chịu lỗi 5.4 của `TZ.5-tach-luong-zoom-meeting-sdk.md`. |
| `ZoomBridgeDebug.swift` | `ZoomBridgeDebug`: Thử tay Cầu nối Zoom trước khi có giao diện (TZ.8): mở Hệ thống với `-zoomBridgeJoin "<số phòng>:<mật khẩu>"` thì Cầu nối chính vào phòng và ghi trạng thái ra nhật ký hệ thống (danh mục `ZoomBridgeDeb |
| `ZoomBridgeKitInstaller.swift` | `ZoomBridgeKitInstaller`, `where` (mở rộng), `ProcessBox`, `OnceFlag`, `KitDownloader`, `DownloadDelegate`: Cài, cập nhật gói Cầu nối Zoom ngay trong ứng dụng (TZ.16, `plans/giai-doan-1b/TZ.16-cai-cau-noi-trong-app.md`). |
| `ZoomBridgeKitPanel.swift` | `ZoomBridgeKitPanel`: Dòng Cầu nối Zoom (TZ.16): trạng thái gói trên máy, nút "Cài Cầu nối Zoom" (tải từ kho riêng tư), "Chọn tệp gói…" (ổ USB, NAS), tiến độ, Huỷ, ô mã truy cập kho. |
| `ZoomFeedHub.swift` | `ZoomFeedHub`, `ZoomFeedSource`, `Duration` (mở rộng): Khung hình Zoom nhận từ các Cầu nối (TZ.7 PR 2), đưa vào ``InputFrameHub`` như các Nguồn vào `zoom-speaker`, `zoom-share`, `zoom-slot-N`. |
| `ZoomJWT.swift` | `ZoomJWT`: Mã JWT (HS256) cho Zoom Meeting SDK, ký tại chỗ bằng Client ID và Client Secret (TZ.5 mục 5.3). |
| `ZoomMeetingController.swift` | `ZoomMeetingController`, `StageBoardSnapshot`: Phòng Zoom trong Hệ thống (TZ.8 đợt 1a, `plans/giai-doan-1b/TZ.8-TZ.12-giao-som.md`): danh sách phòng đã lưu, vào và rời phòng bằng Cầu nối Chính, chọn luồng người đang nói và màn chia sẻ đưa vào Nguồ |
| `ZoomRibbonSource.swift` | `ZoomRibbonSource`, `RibbonBox`: Nguồn vào `zoom-ribbon` (TB.6 PR 2, `plans/giai-doan-2/TB.6-dai-zoom-duoi-led.md` mục 4): hàng khung người dự Zoom dưới màn LED, dựng đúng cỡ khung dải trên Màn LED (``ZoomRibbonPlacement/band``) để k |
| `ZoomRoomSpotlightViews.swift` | `ZoomRoomSpotlight.Failure` (mở rộng, câu báo), `RoomSpotlightGlyph`, `RoomSpotlightButton`, `RoomSpotlightBand`, `RoomSpotlightClearButton`: Tiêu điểm phòng Zoom (TZ.20): nút hồng mỗi dòng Người dự, dải đầu cột, nút "Gỡ tiêu điểm" ở ô Zoom. |
| `ZoomSendController.swift` | `ZoomSendState`, `ZoomSendController`: Gửi "hình gửi Zoom" (đầu ra `broadcast`, bố cục chọn ở ô Zoom tab Gửi đi) lên phòng qua Cầu nối Chính, thay camera ảo và ứng dụng Zoom (TZ.14, Phuoc 2026-12-10). |
| `ZoomStageSource.swift` | `ZoomStageSource`, `UncheckedBox`: Nguồn vào `zoom-stage` (TZ.8 + TZ.12 đợt 1b) |

<!-- /ban-do:tep -->
