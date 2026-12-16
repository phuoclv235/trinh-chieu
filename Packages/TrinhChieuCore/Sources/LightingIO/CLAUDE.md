# LightingIO: đường xuất DMX

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** chưa ghi nhật ký (lỗi trả về dạng `DMXIOError`). Khi nối vào ứng dụng (TL.5) dùng mã `light`.

## Việc

Mã hoá gói sACN (E1.31), Art-Net 4 (ArtDmx, ArtPoll, ArtPollReply), khung ENTTEC DMX USB Pro; gửi UDP không chờ (unicast, multicast, broadcast) và cổng nối tiếp bằng POSIX (`termios`), không thư viện ngoài, chạy trên Linux. Đặc tả `plans/den/TL.0-ban-thu-duong-xuat.md`; TL.2 PR 2 thêm đường gửi hoàn chỉnh và vòng gửi. Phân loại lỗi tách quyền Mạng cục bộ của macOS khỏi mất cáp.

## Kiểu chính

`SACNPacket`, `ArtNetPacket`, `ArtNetNodeInfo`, `EnttecProPacket`, `UDPSender`, `UDPReceiver`, `SerialPort`, `DMXIOError`

## Tệp nguy hiểm

`Packets.swift` (byte đúng theo tài liệu gốc; sai một byte là đèn không nhận: mọi thay đổi phải qua test byte viết tay).

## Test

`Packages/TrinhChieuCore/Tests/LightingIOTests/` (vòng lặp qua `127.0.0.1`, cổng nối tiếp giả bằng `openpty`).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Packets.swift` | `SACNPacket`, `ArtNetPacket`, `ArtNetNodeInfo`, `EnttecProPacket`: mã hoá gói sACN E1.31, Art-Net 4 (ArtDmx, ArtPoll, đọc ArtPollReply), khung ENTTEC Pro; số thứ tự gói. |
| `SerialPort.swift` | `SerialPort`: Cổng nối tiếp mở bằng POSIX (`open` + `termios`), không chờ, 8N1; liệt kê cổng có thể là dây ENTTEC. |
| `UDPSocket.swift` | `DMXIOError`, `UDPSender`, `UDPReceiver`: gửi UDP không chờ, nhận có thời hạn; phân loại lỗi theo `errno` kèm lời gợi ý tiếng Việt. |

<!-- /ban-do:tep -->
