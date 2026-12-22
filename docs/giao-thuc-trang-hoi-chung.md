# Giao thức trang hội chúng (TI.1)

Trang người dự mở bằng điện thoại (cùng Wi-Fi với máy chiếu) để theo dõi lời bài hát, câu Kinh Thánh đang chiếu. Đặc tả: `plans/giai-doan-4/TI.1-trang-tuong-tac-hoi-chung.md`. Mã: `Packages/TrinhChieuCore/Sources/AudienceWeb/`.

## 1. Đường

Mọi đường nằm dưới `/live/` trên cùng máy chủ web nội bộ với remote web (cổng 8717 đến 8726). Trang tắt thì mọi đường trả 404.

| Đường | Trả |
| --- | --- |
| `GET /live` | 301 về `/live/` |
| `GET /live/` | `index.html` |
| `GET /live/app.js`, `/live/app.css` | Tài nguyên, có `ETag`, `Cache-Control: no-cache`; `If-None-Match` trùng thì 304 |
| `GET /live/state` | JSON `AudienceState`, `ETag: "r<revision>"`; `If-None-Match` trùng thì 304 |
| `GET /live/events` | Luồng SSE (mục 3); đầy chỗ thì 503 kèm `Retry-After: 5` |
| `HEAD /live/events` | 200, không mở luồng, không giữ chỗ |
| `POST /live/messages` | Lời nhắn hội chúng (mục 5); phương thức khác trên đường này là 405 kèm `Allow: POST` |
| Đường khác dưới `/live/` | 404; phương thức khác `GET`, `HEAD` là 405 kèm `Allow: GET, HEAD` |

Mọi trả lời có `Content-Security-Policy: default-src 'self'; frame-ancestors 'none'`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `X-Frame-Options: DENY`.

## 2. Trạng thái `AudienceState`

```json
{"captionsPath":"/?lang=vi","itemTitle":"Thờ phượng","kind":"song","lines":["Dòng một","Dòng hai"],
 "messagesOpen":false,"program":["Mở đầu","Thờ phượng"],"programIndex":1,"revision":12,
 "secondary":["Line one"],"title":"Tên bài"}
```

| Trường | Ý nghĩa |
| --- | --- |
| `revision` | Tăng mỗi khi nội dung đổi |
| `kind` | `song`, `scripture`, `text` (trang thường, chỉ khi cài đặt cho hiện), `blank` |
| `title` | Tên bài hát hoặc địa chỉ Kinh Thánh; không có khi `blank` |
| `lines`, `secondary` | Chữ trang đang chiếu; `secondary` là phần sau dòng `//` của lời song ngữ. Tổng tối đa 1 200 ký tự |
| `itemTitle` | Mục chương trình đang diễn ra |
| `program`, `programIndex` | Tên các mục (tối đa 60), chỉ khi cài đặt "Hiện chương trình" bật |
| `captionsPath` | Đường dẫn trang phụ đề dịch (TP.7) khi trang đó bật; chỉ nhận đường dẫn tương đối cùng máy chủ |
| `messagesOpen` | Đang nhận lời nhắn (PR 2) |

Quy tắc riêng tư: chỉ có thứ đang hiện trên Màn LED. Ghi chú trang, chữ Màn hình nhắc, trang kế, lớp phủ, phụ đề không bao giờ vào trạng thái. Đóng băng hoặc lớp Trang chiếu trống thì `blank`. Tập dượt thì cả trạng thái rỗng (không tên mục, không chương trình).

## 3. Luồng SSE

- `event: state`, `data:` JSON `AudienceState` một dòng. Các lần đổi cách nhau dưới 150 ms gộp thành một sự kiện mang trạng thái cuối.
- `event: resync`: người mới vào, nối lại quá cũ, người xem chậm (hàng đợi quá 8). `data:` là trạng thái hiện tại; trang xử lý như `state`.
- `event: closed`: trang vừa tắt; luồng đóng ngay sau đó. Trang hiện "Trang đã tắt".
- Dòng giữ kết nối `: giữ kết nối` khi im lặng 20 giây.
- Nối lại bằng `Last-Event-ID` (bộ đệm 4 sự kiện); cũ hơn thì nhận `resync`.

Trần 300 người xem (cài đặt 10 đến 1 000). Người xem thứ 301 nhận 503 và trang tự chuyển sang hỏi `/live/state` mỗi 4 giây, thử lại luồng sau 30 giây.

## 4. Trang

`index.html`, `app.js`, `app.css` thuần, không thư viện, không tải gì ngoài máy chủ này, không mã nội tuyến. Mọi chữ từ máy chủ đưa vào bằng `textContent`. Cỡ chữ lưu ở `localStorage` (`au-size`). Bản PR 1 là bản tạm; PR 3 chỉnh theo mẫu M3.

## 5. Lời nhắn hội chúng (`POST /live/messages`)

Thân JSON, `Content-Type: application/json`, tối đa 4 KB (bộ đọc của tầng nối trả 413 khi vượt):

```json
{"kind":"prayer","text":"Xin cầu thay cho…","name":"Tên (không bắt buộc)","code":"ABC123"}
```

Mã QR mở `/live/?c=<mã buổi>` khi đang nhận lời nhắn; trang giữ mã trong `sessionStorage` của thẻ và xoá `?c=` khỏi thanh địa chỉ (chụp màn hình gửi người khác không lộ mã). Khoá người gửi băm từ địa chỉ máy gọi do tầng nối đưa vào (`RemoteConnection.OtherRoutes` mang `RemotePeer`), gộp dạng `::ffff:a.b.c.d` và vùng `%en0` về một.

`kind` là `question` (câu hỏi), `thanks` (điều cảm tạ) hoặc `prayer` (nan đề cầu nguyện). `code` là mã buổi 6 ký tự trong mã QR, đổi mỗi lần mở nhận lời nhắn. `Origin` phải là `http://` + `Host` của chính máy chủ.

| Trả | Khi |
| --- | --- |
| 202 `{"status":"accepted"}` | Đã nhận (kể cả lời nhắn trùng lời nhắn đang chờ của cùng người gửi, và người gửi đã bị chặn: không lưu) |
| 400 `{"error":…,"field":…}` | Sai `Content-Type`, JSON hỏng, loại lạ, chữ rỗng sau khi làm sạch |
| 403 | Sai mã buổi, đang đóng nhận, cài đặt tắt lời nhắn, `Origin` lạ hoặc thiếu |
| 413 | Thân quá 4 KB |
| 429 kèm `Retry-After` | Gửi lần hai trong 10 giây, quá 3 lần trong 5 phút; không có `Retry-After` khi đã gửi đủ 15 lần của buổi |
| 503 kèm `Retry-After: 60` | Hộp đầy (200 lời nhắn chờ) |

Làm sạch: NFC; bỏ ký tự điều khiển và ký tự định dạng (đổi hướng chữ, ký tự ẩn); gộp khoảng trắng; tối đa 6 dòng (dòng thừa nối vào dòng cuối), 500 ký tự; tên một dòng, 40 ký tự. Không lọc từ ngữ: người trực là người duyệt. Lời nhắn chỉ ở bộ nhớ, không ghi đĩa, không vào nhật ký; khoá người gửi là băm của địa chỉ, mã buổi và muối riêng mỗi lần mở, không giữ địa chỉ thô.
