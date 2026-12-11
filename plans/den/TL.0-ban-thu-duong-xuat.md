# TL.0 Bản thử đường xuất DMX

**Model:** Opus 5.5 · **Phụ thuộc:** kế hoạch [mảng TL](README.md) được duyệt; phần thử tay cần bộ chuyển DMX (README mục 12 câu 3) · **Ước lượng:** 1,5 ngày · **Chạy:** mã và test trên Linux; thử tay trên Mac của Phuoc · **Chia PR:** một PR.

Mục đích: trước khi dựng cả module, chứng minh bằng đèn thật rằng Mac đưa được DMX ra đúng, và biết thiết bị của Phuoc cư xử thế nào khi mất tín hiệu. Đây là **cổng**: kết quả ghi vào `docs/ket-qua-ban-thu-dmx.md` và quyết định TL.12 có cần hay không.

## 1. Phạm vi

Target mới trong `Packages/TrinhChieuCore`:

- `LightingIO` (thư viện): **chỉ phần tối thiểu của TL.0**, TL.2 mở rộng tiếp.
  - `SACNPacket.data(universe:sequence:priority:cid:sourceName:slots:) -> [UInt8]`
  - `ArtNetPacket.dmx(universe:sequence:slots:) -> [UInt8]`, `ArtNetPacket.poll() -> [UInt8]`, `ArtNetPacket.parsePollReply(_:) -> ArtNetNodeInfo?`
  - `EnttecProPacket.sendDMX(slots:) -> [UInt8]`
  - `UDPSender` (ổ cắm POSIX không chờ; unicast, multicast, broadcast; chọn giao diện mạng theo địa chỉ IP nguồn), `UDPReceiver` (cho test và cho lệnh `listen`), `SerialPort` (mở `/dev/cu.*` bằng `open` + `termios`, không chờ, 8N1; ENTTEC Pro không quan tâm tốc độ baud nhưng vẫn đặt 57600).
- `DMXProbe` (công cụ dòng lệnh `dmx-probe`), chỉ dùng Foundation và `LightingIO`:

```
swift run --package-path Packages/TrinhChieuCore dmx-probe <lệnh>

  scan [--interface <ip>]                         gửi ArtPoll, in các bộ chuyển trả lời (IP, tên, số cổng, đường DMX)
  ports                                           liệt kê /dev/cu.usbserial-* (ứng viên ENTTEC)
  set  --via sacn|artnet|enttec --universe N [--to <ip>|--port <đường dẫn>]
       --channel A[-B] --value 0..255 [--hold giây]     gửi đều 40 khung/giây, kênh khác bằng 0
  ramp --via … --universe N --channel A --seconds S     lên 0→255→0, để nhìn độ mịn và nghe quạt, mô-tơ
  chase --via … --universe N --from A --to B --step ms  từng kênh sáng lần lượt: dò đèn nào ở địa chỉ nào
  listen --via sacn|artnet [--universe N]               in nguồn nào đang gửi vào (dò PC grandMA2 còn phát)
  jitter --via … --universe N --seconds S               gửi 40 khung/giây, in phân vị 50, 99, lớn nhất của độ lệch nhịp
```

Mọi lệnh gửi dừng bằng `Ctrl-C` và **không gửi khung 0 khi dừng** (để quan sát thiết bị làm gì khi mất tín hiệu).

## 2. Quy tắc

- Không đụng target nào đang có. Không thêm thư viện ngoài.
- Không `try!`, `fatalError`, ép mở (qua `scripts/lint-do-ben.sh`). Lỗi mở cổng, lỗi gửi in ra stderr kèm mã lỗi và gợi ý (ví dụ `EHOSTUNREACH` hoặc `EPERM` khi gửi ra mạng cục bộ trên macOS 15: "Bật quyền Mạng cục bộ cho Terminal trong Cài đặt hệ thống › Quyền riêng tư và bảo mật"; lưu ý công cụ chạy từ Terminal thường được macOS tự cho phép).
- Đối chiếu từng trường của ba loại gói với tài liệu gốc trước khi viết (README mục 13, đoạn cuối); ghi số mục của tài liệu vào chú thích cạnh từng hằng.

## 3. Test (Linux, trong CI `core`)

1. Byte chuẩn: mỗi loại gói so với mảng byte viết tay theo tài liệu (ArtDmx đường 0 và đường 300 để kiểm tách `SubUni`, `Net`; sACN đường 1 và 513, độ dài các tầng, vectơ; ENTTEC với 24 kênh tối thiểu và đủ 512).
2. Vòng lặp: `UDPSender` gửi tới `127.0.0.1`, `UDPReceiver` nhận, giải mã lại bằng bộ đọc viết riêng trong test (không dùng lại bộ mã hoá), so từng kênh.
3. `parsePollReply` với gói cụt, gói 0 byte, gói có độ dài khai sai, chuỗi tên không kết thúc bằng 0: trả `nil`, không sập (dùng `CorruptCorpus`).
4. Số thứ tự gói: sACN quay vòng 0…255; Art-Net quay vòng 1…255 (0 nghĩa là tắt sắp thứ tự, không dùng).
5. `SerialPort` với đường dẫn không tồn tại, với tệp thường: trả lỗi có nghĩa, không treo (thời hạn mở 2 giây).

## 4. Thử tay trên Mac (ghi kết quả vào `docs/ket-qua-ban-thu-dmx.md`)

Cần: bộ chuyển DMX nối mạng với Mac (cùng dải IP), một sợi DMX tới ít nhất một đèn biết địa chỉ.

1. `dmx-probe scan`: thấy bộ chuyển. Ghi hãng, tên, phiên bản.
2. `dmx-probe set --via sacn --universe 1 --channel <kênh độ sáng> --value 255`: đèn sáng. Lặp lại với `--via artnet`.
3. `ramp` 10 giây trên kênh độ sáng: không giật bậc, không nháy.
4. Đang `set`, bấm `Ctrl-C`: ghi đèn làm gì sau 3 giây và sau 30 giây (**giữ**, tắt, hay nháy). Vào trang cấu hình bộ chuyển tìm thiết lập khi mất tín hiệu, đặt "giữ cảnh cuối", thử lại.
5. Đang `set`, rút dây mạng 10 giây rồi cắm lại: đèn giữ rồi tiếp tục, không phải chạy lại lệnh.
6. `jitter` 60 giây khi Zoom đang họp và Hệ thống đang chiếu video 4K: phân vị 99 dưới 5 ms.
7. Bật PC grandMA2 cùng mạng (nếu nó phát Art-Net hoặc sACN): `dmx-probe listen` thấy nguồn đó.
8. Nếu có ENTTEC DMX USB Pro: `ports`, `set --via enttec`; rút USB khi đang gửi, công cụ báo lỗi và không treo; cắm lại, chạy lại lệnh là được.
9. `chase` qua 32 kênh đầu: đối chiếu với bảng địa chỉ đèn đang dùng trên grandMA2.

## 5. Tiêu chí xong

- CI `core` xanh, lint độ bền sạch, độ phủ của `LightingIO` từ 85%.
- Bước 1 đến 6 của mục 4 có kết quả ghi lại. Bước 4 trả lời được: **bộ chuyển có giữ cảnh cuối không**. Không giữ được thì TL.12 chuyển từ "nếu cần" thành bắt buộc trước buổi nhóm đầu tiên dùng đèn.
- Tệp `.changes/TL.0-ban-thu-dmx.md` (`patch`), cập nhật `plans/CHECKLIST.md`.
