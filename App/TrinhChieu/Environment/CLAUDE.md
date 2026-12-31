# App/Environment: khởi tạo và cầu nối

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `app` (khởi tạo), `audio` (thiết bị âm thanh).

## Việc

`AppEnvironment` tạo mọi thành phần theo thứ tự và giữ suốt phiên; `AppSettings`; nối lõi với dựng hình (`AppSceneSink`), với nhật ký hệ thống (`OSLogSink`); theo dõi thư viện (FSEvents), cắm rút thiết bị âm thanh.

## Kiểu chính

`AppEnvironment`, `AppSettings`, `OSLogSink`, `AppSceneSink`, `LibraryMediaLocator`, `DeviceWatcher`, `AudioOutputGuard`, `AudioDevices`, `FSEventsWatcher`

## Tệp nguy hiểm

`AppEnvironment.swift` (thứ tự khởi tạo), `AppSettings.swift` (khoá `app.settings.v1`).

## Test

`App/TrinhChieuTests/AppSettingsTests.swift`, `App/TrinhChieuTests/AudioOutputGuardTests.swift`, `App/TrinhChieuTests/InputNodeFormatTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AppEnvironment+ControlActions.swift` | `ControlOrigin`, `ControlOutcome`, `AppEnvironment` (mở rộng): Chạy một ``ControlAction`` (giai đoạn 5, mục 3.1): cùng đường với phím bấm nên Khoá, Đóng băng, Tập dượt áp y như bấm tay (lõi điều phối từ chối lệnh). |
| `AppEnvironment.swift` | `WorkspaceMode`, `AppEnvironment`: Mọi thành phần sống suốt phiên chạy, tạo đúng thứ tự ở ``start()`` và truyền qua `environment`. |
| `AppSettings.swift` | `OutputAssignment`, `AppSettings`, `OutputRole` (mở rộng), `BlindZoneSettings`, `BroadcastWindowSettings`, `SettingsStore`, ...: Toàn bộ cài đặt của ứng dụng, lưu một khoá `app.settings.v1` trong `UserDefaults`. |
| `AudioDevices.swift` | `AudioOutputDevice`, `AudioInputDevice`, `AudioDevices`: Một thiết bị Core Audio có đầu ra (loa, giao diện âm thanh, HDMI). |
| `ClipAudioRoute.swift` | `ClipAudioRoute`: Đưa tiếng clip, video nền, video trong trang và lớp Âm thanh ra một cặp kênh của thiết bị nhiều kênh (TK.1 PR 2, đường A của `plans/giai-doan-3/TK.1-cap-kenh-tieng-clip.md`). |
| `CoreBridges.swift` | `OSLogSink`, `LibraryMediaLocator`, `AppSceneSink`: Ghi log của lõi (`LogSink`) vào nhật ký hệ thống (`Logger`); `AppSceneSink` đưa cảnh vào lõi dựng hình, hoãn đầu ra tới mốc `applyAt` khi "Đổi đồng khung" bật (TM.7b, `outputDelay`, bộ đếm thế hệ). |
| `DebugCaptionCommands.swift` | `DebugCaptionCommands`, `DebugCaptionFeeder`: Menu "Gỡ lỗi" (chỉ bản Debug, TP.1 PR 2): đẩy phụ đề mẫu vào lõi để thử lớp phụ đề trên đầu ra trước khi có dịch vụ phiên dịch (TP.2). |
| `DeviceWatcher.swift` | `DeviceWatcher`, `AudioOutputGuard`: Chỗ duy nhất nghe cắm, rút thiết bị âm thanh (TR.6 PR 2, `plans/do-ben/README.md` quy tắc 0b); loa có lại chờ đứng yên 1 giây (chập chờn 5, 15 giây) mới mở tiếng (`LinkSupervisor`, TR.9). |
| `FSEventsWatcher.swift` | `FSEventsWatcher`, `EventSink`, `StreamHandle`: Theo dõi thư mục thư viện bằng FSEvents, để thay đổi do chương trình khác gây ra (iCloud Drive, Dropbox, sửa tay) được `LibraryStore` nạp lại. |
| `InputNodeFormat.swift` | `InputNodeFormat`: Khớp định dạng phía app của nút vào với thiết bị vừa gắn. |
| `InterfaceLanguage.swift` | `InterfaceLanguage`: Ngôn ngữ giao diện của máy này (TQ.1, `plans/giai-doan-8/TQ.1-giao-dien-anh-viet.md` mục 2, 3.1) |
| `MeetingLoadProbe.swift` | `MeetingLoadProbe`: Hỏi "đang dưới tải họp" (TR.7, biện pháp B6) đúng lúc cần, không chạy đồng hồ nền (giữ CPU lúc đứng yên thấp, T1.16). |
| `ModuleLogger.swift` | `Logger` (mở rộng): `Logger(.zoom, "Tên")` ghi subsystem `app.trinhchieu`, mục `<mã>.<tên>` (`docs/ban-do-ma.md` mục 3). |
| `ZoomClipAudioDelay.swift` | `AppEnvironment` (mở rộng): clip có tiếng đang phát thì tiếng gửi Zoom bỏ Trễ tiếng của camera (`refreshClipAudioForZoom`, gọi sau mỗi lệnh, tự hẹn lúc clip hết). |

<!-- /ban-do:tep -->
