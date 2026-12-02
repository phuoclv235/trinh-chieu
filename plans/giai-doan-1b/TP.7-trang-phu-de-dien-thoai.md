# TP.7 Trang phụ đề trên điện thoại

**Model:** Opus 5.5 · **Phụ thuộc:** TP.3a (`CaptionSession`, đã merge), mẫu `design/captions-phone.html` (TP.1m) · **Ước lượng:** PR 1 lõi 3 ngày, PR 2 Mac 2 đến 3 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt Mac 4) · **Chia PR:** hai PR. Không đụng tệp nguy hiểm, không thêm thư viện.

Người dự quét mã QR, mở một trang web trong mạng Wi-Fi của Hội Thánh, chọn Tiếng Việt, English hoặc Lời gốc và đọc phụ đề trên máy của mình. PR 1 làm mọi thứ không phụ thuộc nhà cung cấp dịch và không phụ thuộc macOS, nên chạy được ngay, trước khi TP.0 có kết luận.

## 1. Quyết định thiết kế

### 1.1 Đường đẩy chữ tới điện thoại

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Server-Sent Events (SSE) trên HTTP thường, kèm đường hỏi lại `/state` làm dự phòng** | Một chiều đúng nhu cầu; trình duyệt tự nối lại và tự gửi `Last-Event-ID`; viết được bằng Swift thuần, test được trên Linux; chạy trên Safari iOS và Chrome Android | Mỗi người xem giữ một kết nối mở (300 người là 300 kết nối, vẫn nhẹ) |
| B. WebSocket | Hai chiều | Không cần hai chiều; phải tự viết bắt tay và đóng khung, hoặc dùng phần của `Network.framework` thì không test được trên Linux |
| C. Trang tự hỏi lại mỗi giây | Dễ nhất | Trễ thêm tới 1 giây, tốn pin và băng thông, 300 người là 300 yêu cầu mỗi giây |

**Chọn A.**

### 1.2 Các quyết định khác

| Câu hỏi | Chọn | Vì sao |
| --- | --- | --- |
| Trang có điều khiển gì của Hệ thống không | Không. Máy chủ chỉ đọc: chỉ nhận `GET` và `HEAD`, không có đường nào đổi trạng thái | Một điện thoại trong hội trường không bao giờ ảnh hưởng được buổi nhóm |
| Mã hoá (HTTPS) | Không, HTTP trong mạng nội bộ | Chứng chỉ cho địa chỉ nội bộ sẽ làm trình duyệt hiện cảnh báo đáng sợ hơn; nội dung là thứ đang chiếu công khai. Không cookie, không thu thông tin người xem, không ghi địa chỉ máy |
| Số người xem tối đa | 300 (đặt được 50 đến 1.000). Quá số: trang báo "Đang đông, thử lại sau ít phút" | Giữ bộ nhớ và CPU có trần, theo quy tắc độ bền |
| Người xem mạng chậm | Hàng đợi riêng tối đa 64 sự kiện; đầy thì bỏ hàng đợi và gửi một ảnh chụp trạng thái (`resync`) | Một máy chậm không làm phình bộ nhớ hay chậm người khác |
| Ngôn ngữ | `vi`, `en`, `src` (lời gốc, cho người khiếm thính) | Theo mẫu đã có |
| Cỡ chữ | 16, 20, 26, 32 px; mặc định 20 (giả định 8 ở `plans/CHECKLIST.md` mục 6) | Theo `design/README.md` |
| Phông chữ | Phông hệ thống của điện thoại, không tải phông | Không phụ thuộc mạng ngoài; tiếng Việt có dấu hiển thị tốt trên iOS và Android |
| Cổng | 8717; bận thì thử tới 8726 | Tránh 80 (cần quyền) và 8080 (hay bị phần mềm khác dùng) |
| Lịch sử | Giữ 200 dòng gần nhất mỗi ngôn ngữ trong bộ nhớ; người vào sau nhận 30 dòng cuối | Người đến muộn có ngữ cảnh; không ghi ra đĩa |

## 2. PR 1 (Linux): lõi

Target mới `CaptionWeb` trong `Packages/TrinhChieuCore` (phụ thuộc `LiveCaption`), test `CaptionWebTests`. Thêm vào bản đồ module ở `docs/kien-truc.md`.

### 2.1 `CaptionBroadcastHub` (actor)

- Vào: `update(frame: CaptionFrame)`, `update(original: ...)` cho lời gốc, `setStatus(.waiting | .live | .paused | .ended)`.
- So ảnh chụp mới với ảnh chụp trước theo `CaptionLine.id`, phát ra sự kiện: `line` (dòng mới), `revise` (cùng `id`, chữ đổi), `status`, `resync` (toàn bộ 30 dòng cuối). Mỗi sự kiện có số thứ tự tăng dần riêng cho từng ngôn ngữ.
- `subscribe(language:lastEventID:) -> AsyncStream<WebEvent>`: có `lastEventID` còn trong bộ đệm thì gửi tiếp từ đó; không thì gửi `resync`. Áp trần người xem và hàng đợi 64 như bảng trên. `unsubscribe` khi kết nối đóng; đếm người xem theo ngôn ngữ cho màn điều khiển.
- Nhịp giữ kết nối: một dòng chú thích SSE mỗi 15 giây (đồng hồ tiêm vào được để test).
- Không bao giờ ném lỗi ra ngoài; không giữ tham chiếu tới `CaptionSession`.

### 2.2 Giao thức trên dây (ghi vào `docs/giao-thuc-phu-de-web.md`)

```
GET /                   trang (index.html)
GET /app.js, /app.css   tài nguyên, kèm ETag
GET /events?lang=vi     text/event-stream
GET /state?lang=vi      JSON: trạng thái và 30 dòng cuối (dự phòng khi SSE bị chặn)
GET /healthz            "ok"
mọi thứ khác            404; phương thức khác GET, HEAD: 405

event: line     data: {"id":"…","text":"…","ref":"Giăng 3:16","origin":"scripture","at":1764612345.2}
event: revise   data: {"id":"…","text":"…"}
event: status   data: {"state":"live"}
event: resync   data: {"state":"live","lines":[…]}
```

`origin` lấy từ `CaptionOrigin` (dịch máy, nguyên văn Kinh Thánh, giữ nguyên). Tên trường là hợp đồng với trang: đổi tên là thay đổi phá vỡ.

### 2.3 `HTTPRequestParser`, `CaptionWebRouter`

- Bộ đọc yêu cầu HTTP/1.1 kiểu nạp dần (đưa từng mẩu byte, trả `needMore | request | reject(status)`), thuần Swift, không đụng mạng. Giới hạn: dòng yêu cầu 2 KB, toàn bộ tiêu đề 8 KB, không nhận thân; vượt thì `431` hoặc `400`. Đường dẫn chuẩn hoá và chỉ khớp bảng cố định ở 2.2: không có đọc tệp theo đường dẫn người dùng gửi.
- `CaptionWebRouter.respond(to:) -> Response`, với `Response` là `.full(status, headers, body)` hoặc `.eventStream(language, lastEventID)`. Tiêu đề bắt buộc trên mọi trả lời: `Content-Security-Policy: default-src 'self'`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `Cache-Control: no-store` cho `/events` và `/state`.
- `ConnectionPolicy`: các hằng số để tầng mạng (PR 2) áp: 10 giây để gửi xong tiêu đề, 60 giây không ghi được thì đóng, tối đa 8 kết nối mỗi địa chỉ.
- `JoinInfo`: từ danh sách địa chỉ của máy chọn địa chỉ IPv4 nội bộ (ưu tiên 192.168, 10, 172.16 đến 31; bỏ 169.254 và loopback), dựng URL `http://<ip>:<cổng>/`. Hàm thuần, test được.

### 2.4 Trang

- `Sources/CaptionWeb/Resources/phone/{index.html, app.js, app.css}`, chuyển từ mẫu `design/captions-phone.html`: cùng bố cục, cùng lời văn, cùng năm trạng thái (chưa bắt đầu, trực tiếp, tạm dừng, mất kết nối, đã dừng cuộn kèm nút "Về dòng mới nhất"). **Chỉ dùng phần mẫu đã được Phuoc duyệt; chỗ nào mẫu chưa duyệt thì dừng và hỏi coordinator.**
- JavaScript thuần, không khung, không tải gì từ ngoài, không `innerHTML` với chữ phụ đề (dùng `textContent`); không mã nội tuyến (để CSP `'self'` chạy được).
- `EventSource` tới `/events`; mất kết nối quá 5 giây thì hiện trạng thái "Mất kết nối" và chuyển sang hỏi `/state` mỗi 2 giây cho tới khi SSE nối lại. Nhớ ngôn ngữ và cỡ chữ bằng `localStorage`. Giữ màn hình sáng bằng `navigator.wakeLock` khi có.
- Tổng dung lượng ba tệp dưới 60 KB.

### 2.5 Công cụ và test

- `caption-replay` thêm cờ `--sse <ngôn ngữ>`: in ra đúng luồng SSE mà một người xem sẽ nhận từ tệp mẫu. Dùng làm test ảnh chụp văn bản.
- Test: so ảnh chụp ra đúng `line`, `revise`; nối lại bằng `Last-Event-ID` không lặp, không sót; `Last-Event-ID` quá cũ thì `resync`; người xem chậm bị `resync` chứ hàng đợi không vượt 64; người thứ 301 nhận 503; 300 người xem và 2.000 sự kiện: bộ nhớ của hub có trần, thời gian phát một sự kiện dưới 5 ms (test hiệu năng, chạy riêng theo quy ước).
- **Test độ bền (quy tắc mục 5 của `plans/do-ben/README.md`):** bộ đọc yêu cầu với byte ngẫu nhiên có hạt giống, tiêu đề quá dài, yêu cầu cắt cụt, `\r\n` sai, đường dẫn `/../`, phương thức lạ: luôn trả mã lỗi, không sập, không treo. Trang: test kiểm ba tệp không chứa `http://` hay `https://` ngoài, không có `<script>` nội tuyến, không `innerHTML`.
- Sạch dưới Thread Sanitizer (TR.1).

### 2.6 Tiêu chí nghiệm thu PR 1

1. `scripts/check.sh --quick` xanh, gồm các test trên.
2. `caption-replay --sse vi` với tệp mẫu cho ra luồng khớp ảnh chụp.
3. `docs/giao-thuc-phu-de-web.md`, `docs/kien-truc.md` (module mới), `plans/CHECKLIST.md`, `.changes/tp7-loi-trang-phu-de.md` (`minor`).

## 3. PR 2 (Mac): mạng, mã QR, ghép

- Tầng mạng bằng `Network.framework` (`NWListener`) trong `TrinhChieuMedia` hoặc App, áp `ConnectionPolicy`; mọi việc trên hàng đợi riêng, không đụng luồng chính và vòng dựng hình.
- Ghép `CaptionSession` vào `CaptionBroadcastHub`; trạng thái theo `ShowState.captions`.
- Mã QR (Core Image) và URL ở bảng Phiên dịch; nút "Đưa mã QR lên màn" tạo một ảnh đưa lên Lớp phủ như mọi media (dùng lại T1.17), không thêm loại lớp mới.
- Cài đặt, tab Phiên dịch: bật, tắt trang; cổng; số người xem tối đa; số người đang xem.
- **Độ bền:** máy chủ lỗi hoặc cổng bận chỉ hiện cảnh báo, đầu ra không đổi. Đổi mạng, rớt Wi-Fi rồi có lại: tự nghe lại, cập nhật URL và mã QR trong 2 giây, điện thoại tự nối lại (quy tắc 0b).
- Đo: 100 kết nối giả cùng lúc khi đang chiếu video nền, khung rớt đầu ra không xấu hơn tiêu chí hai mức.

### Danh sách thử tay trên Mac

1. Bật trang phụ đề, quét mã QR bằng iPhone và một máy Android cùng Wi-Fi: trang mở, hiện "Buổi nhóm chưa bắt đầu".
2. Bật phiên dịch (bộ máy thử hoặc phát lại tệp mẫu): chữ lên điện thoại trong vòng 1 giây sau khi lên bảng Phiên dịch.
3. Đổi Tiếng Việt, English, Lời gốc và A−, A+: đổi ngay; tải lại trang vẫn nhớ.
4. Cuộn ngược lên: hiện "Về dòng mới nhất"; bấm thì về cuối.
5. Tắt Wi-Fi điện thoại 10 giây rồi bật: hiện "Mất kết nối", tự nối lại, không lặp dòng.
6. Tắt Wi-Fi của Mac rồi bật: Hệ thống không treo, đầu ra không đổi, mã QR cập nhật, điện thoại nối lại.
7. Tạm dừng phiên dịch: điện thoại báo tạm dừng.
8. Mở trang ở 390, 820, 1280 px: bố cục đúng mẫu.
9. Thoát Hệ thống khi điện thoại đang mở trang: trang báo mất kết nối; mở lại Hệ thống thì tự nối lại.

## 3a. Bổ sung sau PR 1 (2026-12-02)

- **Trạng thái `ended`:** PR 1 hiện tạm như "Tạm dừng". PR 2 thêm màn riêng, lời văn đề xuất: tiêu đề "Buổi nhóm đã kết thúc", dòng phụ "Cảm ơn bạn đã tham dự. Phụ đề sẽ có lại ở buổi nhóm sau.", giữ các dòng phụ đề cuối bên dưới để đọc lại. Thêm trạng thái này vào mẫu `design/captions-phone.html` trong PR 2 để Phuoc xem cùng lượt.
- `resync` và `/state` có thêm trường `church`, `service` cho hai dòng đầu trang (thêm trường, không phá giao thức): đồng ý, ghi vào `docs/giao-thuc-phu-de-web.md`.

## 4. Không làm trong task này

Đăng nhập, mã vào phòng, lưu bản ghi phụ đề, dịch thêm ngôn ngữ thứ ba, phát tiếng dịch (TP.6), truy cập từ ngoài mạng nội bộ.
