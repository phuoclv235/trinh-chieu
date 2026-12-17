# App/Web: máy chủ web nội bộ, remote web

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `remote`.

## Việc

Tầng mạng của trang web trong mạng nội bộ (giai đoạn 5, X3; kế hoạch `plans/giai-doan-5/remote-web-va-phim-gan.md`): `NWListener` cổng 8717 tới 8726, mỗi kết nối giao cho `RemoteConnection` (lõi `ControlWeb`, test trên Linux); nghe lại khi mạng có lại; nạp, lưu thiết bị đã ghép trong Keychain (mục riêng `TrinhChieu.remote`, không ra `.tccfg`); chép trạng thái cho remote mỗi 100 ms khi đổi; lệnh remote chạy qua `AppEnvironment.perform(_:origin:)` (`Environment/AppEnvironment+ControlActions.swift`), cùng đường với phím. Trang phụ đề TP.7 PR 2 sẽ gắn vào cùng máy chủ (`RemoteConnection.OtherRoutes`). Máy con (TM.5) dùng chung máy chủ qua `LocalWebHost`: remote gắn `/remote/…`, máy con gắn `/node/…` (`RemoteConnection.Takeover`) và quảng bá Bonjour; máy chủ chạy khi ít nhất một bên bật.

Remote mặc định tắt; bật ở Cài đặt > Từ xa (`AppSettings.remoteWeb`, thẻ `Settings/RemoteSettingsTab.swift`). Mã ghép chỉ mở khi hộp Ghép đang mở, tự đổi khi hết hạn, không ghi nhật ký. Không mở được cổng hay mất danh sách thiết bị thì báo ở `WarningCenter` (`remoteProblem`); có điện thoại đang nối thì thanh công cụ hiện chấm `RemoteIndicator`.

Độ bền: luồng chính chỉ chép trạng thái và chạy lệnh; đọc, ghi mạng, mã hoá JSON, Keychain chạy ở nền. Cổng bận thì thử cổng kế; hết cổng hay lỗi chỉ đổi `RemoteBridge.status`, đầu ra không đổi.

## Kiểu chính

`LocalWebServer`, `LocalWebHost`, `NWTransport`, `RemoteBridge`, `RemoteDeviceStore`

## Tệp nguy hiểm

Không. Hợp đồng với trang remote nằm ở `ControlWeb` (`ControlWebRouter.swift`, `RemoteStateBuilder.swift`).

## Test

`App/TrinhChieuTests/RemoteBridgeTests.swift`; phần lõi ở `Packages/TrinhChieuCore/Tests/ControlWebTests/RemoteConnectionTests.swift`, `RemoteStateMapperTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `LocalWebHost.swift` | `LocalWebHost`: Giữ một ``LocalWebServer`` dùng chung cho remote web (``RemoteBridge``) và máy con (``NodeBridge``, TM.5): cùng cổng 8717, máy chủ chạy khi ít nhất một bên bật, dừng khi cả hai tắt. |
| `LocalWebServer.swift` | `LocalWebServer`, `NWTransport`, `TransportOnce`: Máy chủ web nội bộ (giai đoạn 5, X3): một `NWListener` trên cổng 8717 (bận thì 8718 tới 8726), mỗi kết nối giao cho ``RemoteConnection`` (lõi, đã test trên Linux). |
| `RemoteBridge.swift` | `RemoteBridge`: Nối remote web với ứng dụng (giai đoạn 5, X3): tạo `ControlWebRouter`, máy chủ `LocalWebServer`, nạp và lưu thiết bị đã ghép, chép trạng thái cho remote (gộp 100 ms), chạy lệnh remote trên luồng chính |
| `RemoteDeviceStore.swift` | `RemoteDeviceStore`: Danh sách thiết bị đã ghép trong Keychain (giai đoạn 5, X3), mục riêng ``service`` để không lẫn với khoá API (Xuất cấu hình `.tccfg` chỉ đọc mục của khoá API, nên mã thiết bị không bao giờ ra tệp). |

<!-- /ban-do:tep -->
