# App/Web: máy chủ web nội bộ, remote web, trang phụ đề trên điện thoại

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `remote` (máy chủ, remote), `caption` (trang phụ đề); máy con ghi ở `node` (`Nodes/`).

## Việc

Tầng mạng của trang web trong mạng nội bộ (giai đoạn 5, X3; kế hoạch `plans/giai-doan-5/remote-web-va-phim-gan.md`): `NWListener` cổng 8717 tới 8726, mỗi kết nối giao cho `RemoteConnection` (lõi `ControlWeb`, test trên Linux); nghe lại khi mạng có lại; nạp, lưu thiết bị đã ghép trong Keychain (mục riêng `TrinhChieu.remote`, không ra `.tccfg`); chép trạng thái cho remote mỗi 100 ms khi đổi; lệnh remote chạy qua `AppEnvironment.perform(_:origin:)` (`Environment/AppEnvironment+ControlActions.swift`), cùng đường với phím. Trang phụ đề trên điện thoại (TP.7 PR 2, `CaptionWebBridge`) gắn vào cùng máy chủ qua `RemoteConnection.OtherRoutes`; `LocalWebHost` giữ máy chủ chạy khi có ít nhất một trang bật (remote hoặc phụ đề), đổi trang đang mở bằng `LocalWebServer.setRoutes` không rớt kết nối của trang kia. Trang phụ đề bật bằng nút "Điện thoại" ở khối Phiên dịch (`AppSettings.captionPage`); khung phụ đề đầy đủ tới từ `InterpretationEngine` (`onCaptionFrame`); thẻ mã QR là ảnh PNG đưa lên Lớp phủ như mọi media (`QRCardImage`). Máy con (TM.5, `Nodes/NodeBridge.swift`) gắn `/node/…` vào cùng máy chủ qua `LocalWebHost.setNodes`: `RemoteConnection.Takeover` giữ trọn kết nối (thân yêu cầu tới 64 KB, `/remote/` và trang phụ đề giữ 4 KB; luồng SSE; tệp media `200`/`206` có `Content-Length`, đọc ở hàng đợi riêng) vì `OtherRoutes` chỉ trả `LocalWebReply` (thân 4 KB, luồng luôn `200`; có `RemotePeer` của máy gọi từ TI.1 PR 4); quảng bá Bonjour (`LocalWebServer.Advertisement`) chỉ khi máy con bật, gán vào listener đang nghe, không đổi cổng. Trang hội chúng (TI.1 PR 3, `AudienceBridge`) gắn `/live/…` qua `LocalWebHost.setAudience`, ghép chung `OtherRoutes` với trang phụ đề theo đường; cài đặt lưu theo máy (`audience.settings`), bật ở Cài đặt › Tương tác. Lời nhắn hội chúng (TI.1 PR 4): `AudienceBridge` giữ `AudienceInbox` (chỉ bộ nhớ), mở, đóng nhận bằng công tắc ở `AudienceMessagesBlock` (dưới Phiên dịch trong dải màn hình); mở là mã buổi mới đưa vào `url` (`?c=`) và thẻ mã QR; tắt trang là đóng và xoá hết.

TM.14 PR 2: `LocalWebHost.access` (`RemoteAccessBox`, mặc định tắt) giữ dải VPN đang mở, dùng chung với OSC. `LocalWebServer.accept` phân loại bằng `PeerPolicy.origin`: `local` đi đường cũ không đổi; `remote` vào `acceptRemote` (chỉ khi máy con bật, trần 12 của `RemoteConnectionLimiter`, chỉ `/node/…`); `outside` đóng ngay. `setRemoteAccess` đổi hộp rồi `accessChanged` đóng các kết nối đường xa không còn được mở. Từ chối ghi gộp ở mã `node`, tối đa một dòng mỗi phút mỗi lý do, không bao giờ kèm địa chỉ.

Remote mặc định tắt; bật ở Cài đặt > Từ xa (`AppSettings.remoteWeb`, thẻ `Settings/RemoteSettingsTab.swift`). Mã ghép chỉ mở khi hộp Ghép đang mở, tự đổi khi hết hạn, không ghi nhật ký. Không mở được cổng hay mất danh sách thiết bị thì báo ở `WarningCenter` (`remoteProblem`); có điện thoại đang nối thì thanh công cụ hiện chấm `RemoteIndicator`.

Độ bền: luồng chính chỉ chép trạng thái và chạy lệnh; đọc, ghi mạng, mã hoá JSON, Keychain chạy ở nền. Cổng bận thì thử cổng kế; hết cổng hay lỗi chỉ đổi `RemoteBridge.status`, đầu ra không đổi.

## Kiểu chính

`LocalWebHost`, `LocalWebServer`, `NWTransport`, `RemoteBridge`, `RemoteDeviceStore`, `CaptionWebBridge`, `QRCardImage`

## Tệp nguy hiểm

Không. Hợp đồng với trang remote nằm ở `ControlWeb` (`ControlWebRouter.swift`, `RemoteStateBuilder.swift`).

## Test

`App/TrinhChieuTests/RemoteBridgeTests.swift`, `App/TrinhChieuTests/CaptionWebBridgeTests.swift`; lõi trang phụ đề ở `Packages/TrinhChieuCore/Tests/CaptionWebTests/CaptionWebServiceTests.swift`; phần lõi ở `Packages/TrinhChieuCore/Tests/ControlWebTests/RemoteConnectionTests.swift`, `RemoteStateMapperTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AudienceBridge.swift` | `AudienceBridge`: Trang hội chúng (TI.1 PR 3, mẫu `design/audience-web.html` và `audience-control.html`): người dự mở bằng điện thoại trong Wi-Fi của Hội Thánh để theo dõi lời bài hát, câu Kinh Thánh đang chiếu. |
| `AudienceMessagesBlock.swift` | `AudienceMessagesBlock`: Khối "Lời nhắn hội chúng" ngay dưới khối Phiên dịch ở dải màn hình màn Trực tiếp (TI.1 PR 4, mẫu M3 `design/audience-control.html`, Phuoc duyệt 2026-12-17). |
| `CaptionWebBridge.swift` | `CaptionWebBridge`, `QRCardImage`: Trang phụ đề trên điện thoại (TP.7 PR 2): người dự quét mã QR, mở trang trong Wi-Fi của Hội Thánh, chọn Tiếng Việt, English hay Lời gốc. |
| `LocalWebHost.swift` | `LocalWebHost`: Chủ của máy chủ web nội bộ (TP.7 PR 2): remote web (``RemoteBridge``), trang phụ đề trên điện thoại (``CaptionWebBridge``) và máy con (``NodeBridge``, TM.5, đường `/node/…` kèm quảng bá Bonjour) dùng chung một ``LocalWebServer``, một cổng, một địa chỉ. |
| `LocalWebServer.swift` | `LocalWebServer`, `NWTransport`, `TransportOnce`: Máy chủ web nội bộ (giai đoạn 5, X3): một `NWListener` trên cổng 8717 (bận thì 8718 tới 8726), mỗi kết nối giao cho ``RemoteConnection`` (lõi, đã test trên Linux). |
| `RemoteBridge.swift` | `RemoteBridge`: Nối remote web với ứng dụng (giai đoạn 5, X3): tạo `ControlWebRouter`, máy chủ `LocalWebServer`, nạp và lưu thiết bị đã ghép, chép trạng thái cho remote (gộp 100 ms), chạy lệnh remote trên luồng chính |
| `RemoteDeviceStore.swift` | `RemoteDeviceStore`: Danh sách thiết bị đã ghép trong Keychain (giai đoạn 5, X3), mục riêng ``service`` để không lẫn với khoá API (Xuất cấu hình `.tccfg` chỉ đọc mục của khoá API, nên mã thiết bị không bao giờ ra tệp). |

<!-- /ban-do:tep -->
