# ControlLink: nút MIDI, OSC vào, sự kiện và lệnh ra thiết bị, phần thuần

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** chưa ghi nhật ký (thuần; tầng CoreMIDI, mạng ở ứng dụng, N11.3 ghi `remote.OSC`, `remote.MIDI`).

## Việc

Lõi điều khiển ngoài (N11, ĐC14; `plans/giai-doan-5/N11-midi-osc-stream-deck.md`): tách tin MIDI thành lần nhấn (`MIDIParser`, `MIDIPressDetector`), mã hoá giải mã OSC 1.0 (`OSCCodec`), bảng địa chỉ OSC cố định `/trinhchieu/…` (`OSCAddressMap`, hợp đồng ở `docs/giao-thuc-osc.md`), luật nhận OSC (`OSCInboundPolicy`: mặc định tắt, chỉ mạng nội bộ, trần 30 thông điệp mỗi giây, chỉ hành động `isRemoteSafe`); ra ngoài: PJLink lớp 1 (`PJLinkCodec`), Telnet grandMA2 (`GrandMA2Session`, TL.13), VISCA qua mạng cho camera PTZ (`VISCACodec`, hai kiểu khung, luật một lượt gửi `VISCAExchange`, bộ giả lập `VISCASimulator`, TV.4), cần gạt bắt kịp mềm (`MIDIFaderPickup`), đèn nút (`MIDIPadFeedbackPlanner`), Sự kiện phát ra thành OSC (`ShowEventOSC`). Kiểu dùng chung với tài liệu nằm ở `CoreModel/Control`: `OSCMessage`, `ExternalDevice`, `DeviceCommand`, `ShowEvent`. Nút MIDI, địa chỉ OSC gán được nằm ở `CoreModel/Control` (`MIDITrigger`, `ControlTrigger.midi`, `.osc`).

Mọi hàm không ném lỗi ra ngoài: gói hỏng, cụt, quá cỡ thì bỏ. Không phụ thuộc `ControlWeb`: ứng dụng đưa `PeerPolicy.isLocal` vào `OSCInboundPolicy`.

## Kiểu chính

`MIDIEvent`, `MIDIParser`, `MIDIPressDetector`, `OSCCodec`, `OSCAddressMap`, `OSCInboundSettings`, `OSCInboundPolicy`, `PJLinkCodec`, `ShowEventOSC`, `GrandMA2Codec`, `GrandMA2Session`, `MIDIFaderPickup`, `MIDIPadFeedbackPlanner`, `VISCACodec`, `VISCAExchange`, `VISCASimulator`

## Tệp nguy hiểm

`OSCAddressMap.swift`: địa chỉ là hợp đồng công khai với phần mềm khác (QLab, Companion, TouchOSC); chỉ thêm, đổi thì sửa `docs/giao-thuc-osc.md`.

## Test

`Tests/ControlLinkTests`: bảng địa chỉ đủ dòng, lần nhả, tham số sai; luật nhận; khứ hồi OSC, gói lồng, gói hỏng, bộ thử ngẫu nhiên 100.000 gói cho `OSCCodec` và `MIDIParser`; cần gạt kéo qua 64, trần tốc độ. PJLink lời đáp chuẩn, xác thực, rác. grandMA2 với máy giả lập, cần gạt, đèn nút: `GrandMA2TelnetTests`, `MIDIFaderFeedbackTests`. VISCA lệnh chuẩn, khung, lời đáp hỏng, 10.000 khung ngẫu nhiên, bộ giả lập ba hãng: `VISCACodecTests`; luật một lượt, chỉ mạng nội bộ: `VISCAExchangeTests`; camera PTZ, Vị trí nhớ: `Tests/CoreModelTests/PTZCameraTests.swift`. Nút MIDI trong bảng gán: `Tests/CoreModelTests/ButtonTriggerTests.swift`; lệnh ra thiết bị, Sự kiện phát ra: `Tests/CoreModelTests/DeviceCommandTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `GrandMA2Telnet.swift` | `GrandMA2Codec`, `GrandMA2Session`, `GrandMA2FaderThrottle`: Telnet tới grandMA2 (TL.13): dựng dòng lệnh, đăng nhập `Login "tên" "mật khẩu"`, phiên thuần (bỏ IAC, ANSI, đọc lời đáp khoan dung, hàng chờ 16, gộp fader), trần 20 lệnh cần gạt mỗi giây. |
| `MIDIFaderPickup.swift` | `MIDIFaderPickup`: Bắt kịp mềm cho một cần gạt MIDI (TL.13 mục 5): cần vật lý chỉ điều khiển mức khi đã đi qua mức hiện tại (sai lệch tối đa ``tolerance``/127), để vừa chạm cần thì đèn không nhảy. |
| `MIDIPadFeedback.swift` | `MIDIPadState`, `MIDIPadProfile`, `MIDIPadFeedbackSettings`, `MIDIPadFeedbackPlanner`: Đèn trên nút bàn MIDI (TL.13): trạng thái nút Cảnh đèn, bảng màu chung và Akai APC mini MK2, chỉ gửi nút đổi. |
| `MIDIParser.swift` | `MIDIEvent`, `MIDIParser`, `MIDIPressDetector`: tách tin MIDI 1.0 (luồng byte, UMP) và đổi thành lần nhấn: nốt bật, CC qua 64, đổi chương trình; trần 30 lần mỗi giây mỗi thiết bị. |
| `OSCAddressMap.swift` | `OSCAddressMap`: bảng địa chỉ OSC cố định `/trinhchieu/…` thành Hành động điều khiển; Thao tác nhanh theo tên; địa chỉ ngoài bảng tra bảng gán. |
| `OSCCodec.swift` | `OSCArgument`, `OSCMessage`, `OSCCodec`: mã hoá, giải mã OSC 1.0 (kiểu `i f s T F N`, gói lồng tối đa 4 tầng, tối đa 4 KB). |
| `OSCInboundPolicy.swift` | `OSCInboundSettings`, `OSCInboundPolicy`: cài đặt và luật nhận OSC: tắt, ngoài mạng, ngoài danh sách, vượt tốc độ, hành động không an toàn. |
| `PJLinkCodec.swift` | `PJLinkCodec`: PJLink lớp 1 cho máy chiếu: dòng lệnh, lời chào có xác thực MD5 (hàm băm truyền vào), lời đáp `OK`, `ERR1` đến `ERR4`. |
| `ShowEventOSC.swift` | `ShowEventOSC`: Sự kiện phát ra thành thông điệp OSC `/trinhchieu/event/…` cho thiết bị ngoài bật "Nhận sự kiện". |
| `VISCACodec.swift` | `VISCAReply`, `VISCASequence`, `VISCACodec`: Bộ mã VISCA qua mạng (TV.4): dựng lệnh, đóng khung, đọc lời đáp. |
| `VISCAExchange.swift` | `VISCAExchange`: Luật một lượt gửi lệnh VISCA (TV.4 mục 5, 6), thuần để test trên Linux |
| `VISCASimulator.swift` | `VISCASimulator`: Camera VISCA giả (TV.4 mục 4), phần thuần của công cụ `visca-sim`: nhận một khung, trả các lời đáp kèm độ trễ, theo kiểu từng hãng. |

<!-- /ban-do:tep -->
