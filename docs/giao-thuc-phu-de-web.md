# Giao thức trang phụ đề trên điện thoại (TP.7)

Người dự quét mã QR, mở trang trong mạng Wi-Fi của Hội Thánh và đọc phụ đề trên máy mình. Máy chủ chạy trong Hệ thống (tầng mạng ở TP.7 PR 2), **chỉ đọc**: không có đường nào đổi trạng thái buổi nhóm. Phần lõi nằm ở target `CaptionWeb` (`Packages/TrinhChieuCore`).

Tên đường, tên sự kiện và tên trường dưới đây là hợp đồng với `app.js`. Đổi tên là thay đổi phá vỡ; thêm trường mới thì được.

## Đường

| Đường | Trả |
| --- | --- |
| `GET /` | Trang (`index.html`), kèm `ETag` |
| `GET /app.js`, `GET /app.css` | Tài nguyên, kèm `ETag`; `If-None-Match` khớp thì `304` |
| `GET /events?lang=vi` | `text/event-stream`, `Cache-Control: no-store` |
| `GET /state?lang=vi` | JSON trạng thái và 30 dòng cuối (dự phòng khi SSE bị chặn), `Cache-Control: no-store` |
| `GET /healthz` | `ok` |
| Đường khác | `404` |
| Phương thức khác `GET`, `HEAD` | `405`, kèm `Allow: GET, HEAD` |
| Yêu cầu sai | `400`; phần đầu quá 8 KB hoặc quá 64 tiêu đề: `431`; phiên bản HTTP khác 1.0, 1.1: `505` |
| Đủ người xem (mặc định 300, đặt được 50 đến 1.000) | `503`, `Retry-After: 60`, chữ "Đang đông, thử lại sau ít phút." |

`lang` nhận `vi`, `en`, `src` (lời gốc); thiếu thì là `vi`; giá trị khác: `400`. `HEAD` trả đúng tiêu đề và `Content-Length` của `GET`, không thân.

Tiêu đề trên mọi trả lời: `Content-Security-Policy: default-src 'self'`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`. Không cookie, không ghi địa chỉ người xem. Đường dẫn chỉ khớp đúng bảng trên: không giải mã phần trăm, không đọc tệp theo đường dẫn người dùng gửi.

Giới hạn yêu cầu: dòng yêu cầu 2 KB, toàn bộ phần đầu 8 KB, 64 tiêu đề, không có thân (`Content-Length` khác 0 hay `Transfer-Encoding`: `400`), dòng phải kết thúc bằng `\r\n`.

## Luồng sự kiện

Mỗi sự kiện có số thứ tự `id` tăng dần riêng cho từng ngôn ngữ. Trình duyệt tự gửi lại `Last-Event-ID` khi nối lại: còn trong bộ đệm (256 sự kiện gần nhất) thì máy chủ gửi tiếp từ sau số đó, không lặp, không sót; quá cũ, hoặc lớn hơn số hiện có (máy chủ vừa khởi động lại), thì gửi `resync`. Người mới vào luôn bắt đầu bằng `resync`. Trong ứng dụng (TP.7 PR 2), luồng mở bằng dòng `retry: 2000` để trình duyệt nối lại sau 2 giây.

```
id: 12
event: line
data: {"at":1764612345.2,"id":"…","origin":"scripture","ref":"Giăng 3:16","text":"…"}

id: 13
event: revise
data: {"id":"…","text":"…"}

id: 14
event: status
data: {"state":"live"}

id: 14
event: resync
data: {"church":"…","lines":[…],"service":"…","state":"live"}

: giữ kết nối
```

| Sự kiện | Ý nghĩa |
| --- | --- |
| `line` | Dòng mới. `origin`: `machine` (dịch máy), `scripture` (nguyên văn Kinh Thánh, có `ref`), `passthrough` (lời gốc đã đúng ngôn ngữ). `at`: giây Unix lúc dòng sẵn sàng, làm tròn 0,1 |
| `revise` | Dòng đã gửi đổi chữ (cùng `id`) |
| `status` | `waiting` (chưa bật phiên dịch), `live`, `paused`, `ended` |
| `resync` | Toàn bộ: trạng thái, 30 dòng cuối, và (thêm so với đặc tả) `church`, `service` cho đầu trang. `id` là số của sự kiện mới nhất lúc dựng |
| Dòng chú thích `:` | Giữ kết nối, khi 15 giây không có gì gửi |

`/state` trả đúng thân của `resync` (không có `id`).

JSON một dòng, khoá theo thứ tự chữ cái, không thoát `/`.

## Độ bền

- Người xem chậm có hàng đợi riêng tối đa 64 sự kiện; đầy thì bỏ cả hàng và gửi một `resync`. Một máy chậm không làm phình bộ nhớ hay chậm người khác.
- Lịch sử 200 dòng mỗi ngôn ngữ trong bộ nhớ, không ghi ra đĩa.
- Hub không bao giờ ném lỗi ra ngoài và không giữ tham chiếu tới `CaptionSession`.
- Trạng thái `ended` (PR 2): phiên dịch tắt quá 15 phút sau khi đã chạy (`CaptionWebStatus.endedAfter`); tắt ngắn hơn là `paused`, đang nghỉ dịch khi chiếu bài hát cũng là `paused`. Bật lại sau `ended` thì xoá lịch sử của buổi trước; tắt bật ngắn (đổi chiều dịch) giữ lịch sử. Trang hiện "Buổi nhóm đã kết thúc. Cảm ơn bạn đã tham dự. Phụ đề sẽ có lại ở buổi nhóm sau." dưới các dòng cuối.
- Trong ứng dụng, trang gắn vào máy chủ web nội bộ dùng chung với remote (`LocalWebHost`, cùng cổng): `/remote/…` thuộc remote (404 khi remote tắt), `/node/…` thuộc máy con (TM.5, xem `docs/giao-thuc-may-con.md`), mọi đường khác thuộc trang phụ đề (404 khi trang tắt). `/` là trang phụ đề.
- Tầng mạng (PR 2) áp `ConnectionPolicy`: 10 giây để gửi xong phần đầu, 60 giây không ghi được thì đóng, tối đa 8 kết nối mỗi địa chỉ; cổng 8717, bận thì thử tới 8726.

## Trang

`Resources/phone/{index.html, app.js, app.css}`, chuyển từ mẫu `design/captions-phone.html` (TP.1m). JavaScript thuần, không tải gì từ ngoài, không mã nội tuyến, chữ phụ đề đặt bằng `textContent`. Mất kết nối quá 5 giây thì hỏi `/state` mỗi 2 giây cho tới khi SSE nối lại; chỉ hiện "Mất kết nối" khi cả `/state` cũng không trả lời. Máy chủ từ chối luồng (đông người) thì trang vẫn đọc `/state` và thử mở lại luồng sau 30 giây. Nhớ ngôn ngữ và cỡ chữ (16, 20, 26, 32 px) bằng `localStorage`; giữ màn hình sáng bằng `navigator.wakeLock` khi có.

Kiểm thử luồng: `caption-replay --targets vi,en --sse vi Packages/TrinhChieuCore/Tests/LiveCaptionTests/Fixtures/phien-mau.jsonl` in đúng luồng một người xem nhận; `scripts/check.sh --quick` so với `Tests/CaptionWebTests/Fixtures/sse-vi.txt`.
