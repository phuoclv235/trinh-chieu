# ControlWeb: điều khiển từ xa bằng trang web, phần không đụng mạng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** chưa ghi nhật ký (thuần; tầng mạng ở ứng dụng, PR X3).

## Việc

Lõi remote web (giai đoạn 5, X2): ghép thiết bị bằng mã 6 số, mã thiết bị, quyền "Chỉ sang trang" và "Điều khiển đầy đủ", giữ trong mạng nội bộ (địa chỉ, `Host`, `Origin`), chống bấm đúp theo `seq`, giới hạn tốc độ, dựng trạng thái đẩy về theo quyền, bảng đường `/remote/…`, trang remote ở `Resources/remote` (X4, chuyển từ `design/remote-web.html`). Giao thức: `docs/giao-thuc-remote-web.md`. Kế hoạch: `plans/giai-doan-5/remote-web-va-phim-gan.md`.

Remote chỉ gửi `ControlAction` đã qua `RemoteRole.allows` (danh sách cho phép `ControlAction.isRemoteSafe`); ứng dụng chạy nó cùng đường với phím bấm nên Khoá, Đóng băng, Tập dượt áp y như bấm tay. Mã thiết bị là bí mật: không ghi nhật ký, ứng dụng lưu trong Keychain.

## Kiểu chính

`ControlWebRouter`, `RemoteHub`, `PairingRegistry`, `RemoteDevice`, `PairingCode`, `RemoteRole`, `PeerPolicy`, `RemoteCommandLedger`, `RemoteActionResult`, `RemoteStateBuilder`, `RemoteStateInput`, `RemoteContentInput`

## Tệp nguy hiểm

`ControlWebRouter.swift`, `RemoteStateBuilder.swift`: tên đường, sự kiện, trường JSON là hợp đồng với trang remote; đổi thì sửa cả `docs/giao-thuc-remote-web.md` và tệp mẫu `kich-ban-mau.txt`.

## Test

`Packages/TrinhChieuCore/Tests/ControlWebTests/`; kịch bản `Packages/TrinhChieuCore/Tests/ControlWebTests/Fixtures/kich-ban-mau.jsonl` chạy qua công cụ `remote-replay` trong `scripts/check.sh`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ConstantTime.swift` | `ConstantTime`: So chuỗi bí mật (mã ghép, mã thiết bị) trong thời gian không phụ thuộc vị trí byte khác đầu tiên. |
| `ControlWebRouter.swift` | `RemoteResponse`, `RemotePeer`, `RemoteAssets`, `ControlWebRouter`: Bảng đường của remote web (giai đoạn 5, mục 2.2) và `/api/v1/…` cho Bộ điều khiển (N11.2b: không cần `seq`, chống dội 150 ms), phần không đụng mạng. |
| `PairingRegistry.swift` | `PairingRegistry`: Ghép thiết bị và xác thực mã thiết bị (giai đoạn 5, mục 2.3); tạo mã cho Bộ điều khiển. |
| `PeerPolicy.swift` | `PeerPolicy`: Giữ remote trong mạng nội bộ (giai đoạn 5, mục 2.3 bước 5). |
| `RemoteCommandLedger.swift` | `RemoteActionResult`, `RemoteCommandLedger`: Chống bấm đúp và giới hạn tốc độ lệnh remote theo từng thiết bị (giai đoạn 5, mục 2.4). |
| `RemoteConnection.swift` | `WebTransport`, `RemoteConnection`: Phục vụ một kết nối của máy chủ web nội bộ (giai đoạn 5, X3), phần không đụng mạng: đọc một yêu cầu có trần và hạn giờ, chuyển đường `/remote/…` cho ``ControlWebRouter``, ghi trả lời hay giữ luồng SSE |
| `RemoteDevice.swift` | `RemoteDevice`, `PairingCode`: Một thiết bị đã ghép (giai đoạn 5, mục 2.3): trang remote hay Bộ điều khiển (`kind`). |
| `RemoteDeviceArchive.swift` | `RemoteDeviceArchive`: Danh sách thiết bị đã ghép dạng lưu được (giai đoạn 5, X3): ứng dụng cất chuỗi này trong Keychain (mục `remote.devices`), không vào `AppSettings`, không ra `.tccfg`, không ghi nhật ký. |
| `RemoteHub.swift` | `RemoteHub`: Phát trạng thái tới các remote đang nối (giai đoạn 5, mục 2.5) và Sự kiện phát ra (`show`, N11). |
| `RemoteRole.swift` | `RemoteRole`: Quyền của một thiết bị đã ghép (giai đoạn 5, mục 2.3). |
| `RemoteSettingsText.swift` | `RemoteSettingsText`: Chữ và địa chỉ cho Cài đặt > Từ xa (giai đoạn 5, X5): địa chỉ, đường dẫn mã QR `#c=`, mã tách nhóm, đếm ngược, lần cuối thấy, lời báo chuyển cổng. |
| `RemoteState.swift` | `RemoteStateInput`, `RemoteAudio`, `RemoteTimer`, `RemoteContentInput`, `RemotePlanItem`, `RemoteSlidePreview`, ...: Trạng thái đẩy về remote (giai đoạn 5, mục 2.5), phần nhỏ đổi thường xuyên. |
| `RemoteStateBuilder.swift` | `RemoteStateBuilder`: Dựng JSON trạng thái và nội dung cho remote theo quyền (giai đoạn 5, mục 2.5). |
| `RemoteStateMapper.swift` | `RemoteStateMapper`: Chép `ShowState` và chuỗi trang đang lên thành đầu vào của remote (giai đoạn 5, X3). |

<!-- /ban-do:tep -->
