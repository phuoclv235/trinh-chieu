# Kết quả bản thử đường xuất DMX (TL.0)

**Trạng thái:** chờ dây USB-DMX (Phuoc 2026-12-16: "Chưa mua dây"). Mã và công cụ `dmx-probe` đã có; điền bảng dưới khi thử trên Mac. Các bước theo `plans/den/TL.0-ban-thu-duong-xuat.md` mục 4. Với bản gọn (một Đường DMX, dây ENTTEC DMX USB Pro hoặc tương thích cắm vào đầu vào bộ chia), các bước 1, 2, 5, 7 về mạng chỉ làm nếu về sau dùng bộ chuyển mạng.

Chạy trên Mac (thư mục dự án):

```
swift run --package-path Packages/TrinhChieuCore dmx-probe ports
swift run --package-path Packages/TrinhChieuCore dmx-probe set --via enttec --universe 1 --channel 1 --value 255
swift run --package-path Packages/TrinhChieuCore dmx-probe ramp --via enttec --universe 1 --channel 1 --seconds 10
swift run --package-path Packages/TrinhChieuCore dmx-probe chase --via enttec --universe 1 --from 1 --to 32 --step 500
swift run --package-path Packages/TrinhChieuCore dmx-probe jitter --via enttec --universe 1 --seconds 60
```

| Bước | Việc | Kết quả | Ngày |
| --- | --- | --- | --- |
| Thiết bị | Hãng, model dây USB-DMX; `ports` thấy tên cổng gì | Chưa thử | |
| 2 | `set` kênh độ sáng 255: đèn sáng | Chưa thử | |
| 3 | `ramp` 10 giây: không giật bậc, không nháy | Chưa thử | |
| 4 | Đang `set`, Ctrl-C: đèn làm gì sau 3 giây, 30 giây (giữ, tắt, nháy) | Chưa thử | |
| 6 | `jitter` 60 giây khi Zoom họp và chiếu video 4K: p99 dưới 5 ms | Chưa thử | |
| 8 | Rút USB khi đang gửi: công cụ báo lỗi, không treo; cắm lại chạy lại được | Chưa thử | |
| 9 | `chase` 32 kênh: đối chiếu địa chỉ 6 đèn RGB và 12 đèn hai màu với bảng Patch của grandMA2 | Chưa thử | |

Kết luận cần có: dây có **giữ cảnh cuối** khi Hệ thống ngừng gửi không (ENTTEC Pro theo hãng là có). Không giữ thì TL.12 (tiến trình Giữ đèn) thành bắt buộc trước buổi nhóm đầu tiên dùng đèn.

Kiểm trên Linux (container, 2026-12-16): `listen --via artnet` nhận 40 gói từ `set --via artnet --to 127.0.0.1 --hold 1`; `jitter --via sacn --to 127.0.0.1` 2 giây: p50 0,20 ms, p99 1,28 ms.
