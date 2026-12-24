# App/Control: nút MIDI và OSC vào

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `remote`.

## Việc

Tầng Mac của N11 (`plans/giai-doan-5/N11-midi-osc-stream-deck.md`): nhận nút từ bàn MIDI (CoreMIDI) và thông điệp OSC qua UDP trong mạng nội bộ, đổi thành `ControlAction` bằng lõi `ControlLink` (`MIDIPressDetector`, `OSCCodec`, `OSCAddressMap`, `OSCInboundPolicy`) rồi chạy qua `AppEnvironment.perform(_:origin:)` với nguồn gốc `.midi(device:)` hay `.osc(host:)`. MIDI được mọi việc của phím; OSC chỉ việc an toàn cho remote.

TM.14 PR 2: OSC chỉ nhận máy `local`. `OSCServer` hỏi `RemoteAccessBox.allowsControl` (hộp của `LocalWebHost`) lúc nhận kết nối và ở từng gói, nên máy ở dải VPN đang bật không gửi lệnh được, kể cả dải nội bộ như `10.8.0.0/24`; tắt thì như cũ.

Bàn MIDI luôn nghe từ khi app mở; OSC bật ở Cài đặt › Thiết bị (`AppSettings.oscInbound`, mặc định tắt, cổng 9300; thẻ `Settings/DevicesSettingsTab.swift`). "Gán nút" ở tab Phím tắt gọi `ControlLinkService.beginCapture` (chờ 10 giây, lần nhấn đó không chạy việc nào). Mất bàn MIDI có nút gán hay cổng OSC bận: `WarningCenter.controlProblem`. Gửi lệnh ra thiết bị (N11.5): `DeviceCommandDispatcher` là `DeviceCommandSink` của `ShowController`, mỗi thiết bị một hàng đợi (`DeviceQueue`, tối đa 16 lệnh, hạn 2 giây), gửi bằng `DeviceTransport` (OSC UDP, PJLink TCP có MD5, MIDI ra CoreMIDI); lỗi thành `WarningCenter.deviceProblem`, kèm loại lỗi `DeviceSendFault` (lõi). `deliver` gửi và chờ kết quả cho chuỗi "Lệnh thiết bị khi nhận quyền" (`Nodes/StandbyTakeover`). Danh sách thiết bị ở `AppSettings.externalDevices`, mật khẩu PJLink ở Keychain (`PJLinkPasswordStore`). Sự kiện phát ra: `ShowEventBroadcaster` (OSC tới thiết bị có "Nhận sự kiện", SSE `/api/v1/events`).

TL.13: đích grandMA2 gửi qua `GrandMA2Link` (Telnet cổng 30000, mật khẩu cũng ở `PJLinkPasswordStore`); cần gạt và đèn nút ở `MIDISurfaceService` (`ControlLinkService.surface`), CC vào qua `MIDIInputService` `onControl`.

Độ bền: hàm gọi lại CoreMIDI và mạng chỉ đọc, lọc, rồi chuyển sang luồng chính; rút cắm bàn MIDI thì nối lại mọi nguồn; cổng OSC bận thì thử lại 1, 2, 5 giây; gói hỏng bị bỏ và đếm.

## Kiểu chính

`ControlLinkService`, `MIDIInputService`, `OSCServer`, `DeviceCommandDispatcher`, `DeviceTransport`, `ShowEventBroadcaster`, `GrandMA2Link`, `MIDISurfaceService`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/ControlLinkTests.swift` (vòng lặp OSC nội bộ), `GrandMA2LinkTests.swift` (PC MA2 giả nghe TCP); lõi ở `Packages/TrinhChieuCore/Tests/ControlLinkTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ControlLinkService.swift` | `ControlLinkService`: Nối nút MIDI và OSC vào hành động của Hệ thống (N11.3). |
| `DeviceCommandDispatcher.swift` | `DeviceCommandDispatcher`, `DeviceQueue`, `PJLinkPasswordStore`, `ShowEventBroadcaster`, `AppEnvironment` (mở rộng): Giao lệnh ra thiết bị ngoài (N11.5, đặc tả `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.7): nơi nhận `DeviceCommandSink` của `ShowController`. |
| `DeviceTransport.swift` | `DeviceSendResult`, `DeviceTransport`, `UDPRequest`, `PJLinkRequest`, `MIDIOutput`: Gửi một lệnh tới một thiết bị ngoài (N11.5) |
| `GrandMA2Link.swift` | `GrandMA2Link`, `GrandMA2Links`: kết nối Telnet giữ lâu tới grandMA2 onPC (TL.13 PR 2): đăng nhập bằng `GrandMA2Session` (lõi), hạn 2 giây mỗi lần gửi, quá hạn thì bỏ lệnh chờ (không chạy muộn), tự nối lại 1, 2, 5 giây khi vừa có lệnh, sai mật khẩu thì không tự nối. |
| `MIDIInputService.swift` | `MIDIInputService`, `MIDIControlChange`: Nhận nút từ bàn MIDI (N11.3, đặc tả `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.2): một `MIDIClient`, một cổng vào giao thức MIDI 1.0 nối với mọi nguồn đang cắm. |
| `MIDISurfaceService.swift` | `MIDISurfaceService`: cần gạt MIDI (bắt kịp mềm, cần tổng Đèn hay fader executor grandMA2 tối đa 20 lệnh mỗi giây) và đèn nút theo Cảnh đèn (TL.13 mục 5, 6); cài đặt `AppSettings.midiFaders`, `midiPadFeedback`. |
| `OSCServer.swift` | `OSCServer`: Nhận OSC qua UDP trong mạng nội bộ (N11.3, đặc tả `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.3). |
| `PTZController.swift` | `PTZState`, `PTZControlRequest`, `AppEnvironment` (mở rộng): Trạng thái camera PTZ trên màn điều khiển (TV.4 mục 7): vị trí nhớ vừa gọi (viền cam đất), camera đang mở bảng Điều khiển camera, hình thu nhỏ đã đọc từ đĩa. |
| `VISCALink.swift` | `VISCALink`, `VISCALinks`, `VISCARequest`: Bộ gửi VISCA tới một camera PTZ (TV.4 mục 5). |

<!-- /ban-do:tep -->
