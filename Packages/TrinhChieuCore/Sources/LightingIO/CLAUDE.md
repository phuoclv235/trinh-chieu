# LightingIO: đường xuất DMX

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** chưa ghi nhật ký (lỗi trả về dạng `DMXIOError`). Khi nối vào ứng dụng (TL.5) dùng mã `light`.

## Việc

Mã hoá gói sACN (E1.31), Art-Net 4 (ArtDmx, ArtPoll, ArtPollReply), khung ENTTEC DMX USB Pro; gửi UDP không chờ (unicast, multicast, broadcast) và cổng nối tiếp bằng POSIX (`termios`), không thư viện ngoài, chạy trên Linux. Đặc tả `plans/den/TL.0-ban-thu-duong-xuat.md`; TL.2 PR 2 thêm đường gửi hoàn chỉnh và vòng gửi. TL.5 PR 1 (`plans/den/TL.5-noi-den-vao-ung-dung.md`) thêm dò dây USB-DMX (`Cable/`) và phiên đèn (`Session/`) mà ứng dụng chỉ dựng khi công tắc "Dùng điều khiển đèn" bật. Phân loại lỗi tách quyền Mạng cục bộ của macOS khỏi mất cáp.

## Kiểu chính

`SACNPacket`, `ArtNetPacket`, `ArtNetNodeInfo`, `EnttecProPacket`, `UDPSender`, `UDPReceiver`, `SerialPort`, `DMXIOError`; đường gửi `DMXTransport` (`SACNTransport`, `ArtNetTransport`, `EnttecProTransport`, sức khoẻ `TransportHealth`); `LightingRunner` (vòng gửi 40 Hz luồng riêng); `ArtNetDiscovery`, `SourceConflictDetector`; dây `DMXCableCandidate`, `DMXCableResolver`, `CableResolution`, `CableBox`, `DMXCableMonitor`; phiên `LightingSession`, `MachineRouteSink`, `LightingLinkStatus`, `LightingBootstrap`.

## Quy tắc an toàn của vòng gửi

Chưa có ảnh chụp có nguồn thì không gửi gì (đèn giữ như lúc mở). Dừng `.hold` không gửi thêm gì, không bao giờ gửi khung toàn 0. Dừng rồi chạy lại: số thứ tự đếm tiếp, chỉ một luồng (đếm thế hệ). ENTTEC mất dây thì `.down` và tự mở lại mỗi giây. sACN chỉ gửi gói kết thúc khi gọi `close(sendFinal: true)`.

Phiên đèn: `stop` đóng cổng chặn gói của phiên (`OpenTransportCounter.closeGate`) nên nhịp đang dở của vòng gửi không ra dây sau khi `stop` trả về; đường xuất luôn là một đường cố định của máy (`MachineRouteSink`), không đọc `rig.routes`. Bộ dò dây không ghi DMX vào cổng chưa xác nhận và không hỏi số máy cổng đang được đường gửi giữ.

## Tệp nguy hiểm

`LightingRunner.swift` (luồng gửi, khoá; đổi phải chạy lại `LightingRunnerTests`). `Session/LightingSession.swift` (thứ tự dừng: nhả xem thử, ghi sổ, dừng vòng gửi, đóng cổng chặn; đổi phải chạy `LIGHTING_FUZZ_FULL=1` bộ thử ngẫu nhiên của `LightingSessionTests`). `Packets.swift` (byte đúng theo tài liệu gốc; sai một byte là đèn không nhận: mọi thay đổi phải qua test byte viết tay).

## Test

`Packages/TrinhChieuCore/Tests/LightingIOTests/` (vòng lặp qua `127.0.0.1`, cổng nối tiếp giả bằng `openpty`).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Cable/DMXCable.swift` | `DMXCableCandidate`, `CableResolution`, `DMXCableResolver`, `CableBox`: cổng ứng viên, quy tắc chọn dây USB-DMX (tự chọn khi đúng một dây đã xác nhận, dây cố định, dây rút ra), hộp có khoá cho đường gửi đọc. |
| `Cable/DMXCableMonitor.swift` | `DMXCableMonitor`: dò cổng mỗi giây trên hàng đợi nền, hỏi số máy (nhãn 10, hạn 300 ms) cổng mới thấy, không hỏi cổng đang giữ. |
| `LightingRunner.swift` | `LightingRunner`: vòng gửi 40 Hz trên luồng riêng theo mốc tuyệt đối; nhận ảnh chụp, dựng khung bằng `LightingEngine`, gửi mọi đường xuất đang bật; dừng giữ khung hoặc mờ về. |
| `Packets.swift` | `SACNPacket`, `ArtNetPacket`, `ArtNetNodeInfo`, `EnttecProPacket`: mã hoá gói sACN E1.31, Art-Net 4 (ArtDmx, ArtPoll, đọc ArtPollReply), khung ENTTEC Pro; số thứ tự gói. |
| `SerialPort.swift` | `SerialPort`: Cổng nối tiếp mở bằng POSIX (`open` + `termios`), không chờ, 8N1; liệt kê cổng có thể là dây ENTTEC. |
| `Session/LightingBootstrap.swift` | `LightingBootstrap`: gom nhóm và năm cảnh khởi đầu lần đầu, hàm thuần. |
| `Session/LightingLinkStatus.swift` | `LightingLinkStatus`: trạng thái dây cho giao diện (chưa thấy dây, chưa chắc, chọn dây, sẵn sàng, đang gửi, rớt, bị giữ), hàm thuần, lời tiếng Việt. |
| `Session/LightingSession.swift` | `LightingSession`, `LightingSettings` (mở rộng): phiên đèn chỉ có khi công tắc bật; bật, nhịp 250 ms, đổi dây, dừng giữ khung. |
| `Session/MachineRouteSink.swift` | `MachineRouteSink`, `TrackedTransport`, `OpenTransportCounter`: thay `rig.routes` bằng một đường xuất cố định của máy; đếm đường gửi mở, chặn gói sau khi phiên dừng. |
| `Transports.swift` | `TransportHealth`, `DMXTransport`, `HealthHolder`, `SACNTransport`, `ArtNetTransport`, `EnttecProTransport`, ...: đường gửi sACN, Art-Net, ENTTEC (tự mở lại khi cắm lại); dò bộ chuyển Art-Net; dò nguồn lạ trên cùng đường. |
| `UDPSocket.swift` | `DMXIOError`, `UDPSender`, `UDPReceiver`: gửi UDP không chờ, nhận có thời hạn; phân loại lỗi theo `errno` kèm lời gợi ý tiếng Việt. |

<!-- /ban-do:tep -->
