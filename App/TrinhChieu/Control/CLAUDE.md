# App/Control: nút MIDI và OSC vào

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `remote`.

## Việc

Tầng Mac của N11 (`plans/giai-doan-5/N11-midi-osc-stream-deck.md`): nhận nút từ bàn MIDI (CoreMIDI) và thông điệp OSC qua UDP trong mạng nội bộ, đổi thành `ControlAction` bằng lõi `ControlLink` (`MIDIPressDetector`, `OSCCodec`, `OSCAddressMap`, `OSCInboundPolicy`) rồi chạy qua `AppEnvironment.perform(_:origin:)` với nguồn gốc `.midi(device:)` hay `.osc(host:)`. MIDI được mọi việc của phím; OSC chỉ việc an toàn cho remote.

Bàn MIDI luôn nghe từ khi app mở; OSC bật ở Cài đặt › Thiết bị (`AppSettings.oscInbound`, mặc định tắt, cổng 9300; thẻ `Settings/DevicesSettingsTab.swift`). "Gán nút" ở tab Phím tắt gọi `ControlLinkService.beginCapture` (chờ 10 giây, lần nhấn đó không chạy việc nào). Mất bàn MIDI có nút gán hay cổng OSC bận: `WarningCenter.controlProblem`. Gửi lệnh ra thiết bị (PJLink, OSC ra) là N11.5.

Độ bền: hàm gọi lại CoreMIDI và mạng chỉ đọc, lọc, rồi chuyển sang luồng chính; rút cắm bàn MIDI thì nối lại mọi nguồn; cổng OSC bận thì thử lại 1, 2, 5 giây; gói hỏng bị bỏ và đếm.

## Kiểu chính

`ControlLinkService`, `MIDIInputService`, `OSCServer`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/ControlLinkTests.swift` (vòng lặp OSC nội bộ); lõi ở `Packages/TrinhChieuCore/Tests/ControlLinkTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ControlLinkService.swift` | `ControlLinkService`: Nối nút MIDI và OSC vào hành động của Hệ thống (N11.3). |
| `MIDIInputService.swift` | `MIDIInputService`: Nhận nút từ bàn MIDI (N11.3, đặc tả `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.2): một `MIDIClient`, một cổng vào giao thức MIDI 1.0 nối với mọi nguồn đang cắm. |
| `OSCServer.swift` | `OSCServer`: Nhận OSC qua UDP trong mạng nội bộ (N11.3, đặc tả `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.3). |

<!-- /ban-do:tep -->
