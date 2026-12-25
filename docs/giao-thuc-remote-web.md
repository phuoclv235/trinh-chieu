# Giao thức remote web (giai đoạn 5)

Điện thoại hay máy tính bảng trong mạng nội bộ mở trang `/remote/` để sang trang và điều khiển buổi nhóm. Máy chủ chạy trong Hệ thống (tầng mạng ở PR X3), cùng cổng với trang phụ đề (8717 đến 8726). Phần lõi nằm ở target `ControlWeb` (`Packages/TrinhChieuCore`), dùng chung bộ đọc HTTP và luồng SSE của `LocalWeb`. Kế hoạch: `plans/giai-doan-5/remote-web-va-phim-gan.md`.

Tên đường, tên sự kiện và tên trường dưới đây là hợp đồng với `app.js` của trang remote. Đổi tên là thay đổi phá vỡ; thêm trường mới thì được. Tên `type` của hành động là hợp đồng của `ControlAction` (`docs/kien-truc.md`).

## Đường

| Đường | Cần mã thiết bị | Trả |
| --- | --- | --- |
| `GET /remote` | Không | `301` sang `/remote/` |
| `GET /remote/`, `/remote/app.js`, `/remote/app.css` | Không | Trang tĩnh, không chứa dữ liệu buổi nhóm. Trang chưa có trong gói: `503` |
| `POST /remote/pair` thân `{"code":"482913","name":"iPhone"}` | Không | `200 {"deviceID","name","role","token"}`; sai mã `403 {"error":"wrong-code"}`; không có mã đang mở, mã hết hạn hay đã dùng `403 {"error":"no-code"}`; địa chỉ bị chặn `429` kèm `Retry-After`; đủ 8 thiết bị `409` |
| `GET /remote/events?t=<mã thiết bị>` | Có (trong `t`) | `text/event-stream`; mã sai `401`; đủ người nghe `503` kèm `Retry-After: 5`; danh sách đã ghép chưa nạp được (Keychain chưa trả lời) thì mọi đường cần mã trả `503 {"error":"credentials-pending"}` thay vì `401` (D10); thiết bị đổi quyền đúng lúc nối thì `503 {"error":"role-changed"}`, `Retry-After: 1` (D14); tắt remote thì luồng nhận `closed` rồi đóng (D4) |
| `GET /remote/state` | Có (`Authorization: Bearer <mã>`) | Thân của `resync` (dự phòng khi SSE bị chặn) |
| `POST /remote/do` thân `{"seq":41,"action":{"type":"next"}}` | Có (`Bearer`) | `200 {"result":"applied"}` hoặc `200 {"result":"ignored","reason":"locked"}`; quyền không đủ hay hành động không cho remote `403 {"error":"forbidden"}`; thân sai, hành động lạ, `seq` nhỏ hơn 1 `400`; quá 20 lệnh mỗi giây `429` kèm `Retry-After: 1`; hộp thư sang luồng chính đầy (32) `429` |
| `POST /remote/unpair` | Có (`Bearer`) | Thiết bị tự gỡ; luồng của nó nhận `revoked` lý do `unpaired` |
| Đường khác dưới `/remote/` | | `404`; đúng đường sai phương thức `405` |

`EventSource` không đặt được tiêu đề nên luồng nhận mã qua `?t=`; máy chủ không ghi đường dẫn yêu cầu vào nhật ký. Mã ghép nằm sau `#` trong địa chỉ của mã QR (`http://<ip>:<cổng>/remote/#c=<mã>`) nên không đi qua mạng khi tải trang.

Mọi trả lời mang `Content-Security-Policy: default-src 'self'`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `Cache-Control: no-store`. Không cookie, không tiêu đề CORS. Thân JSON một dòng, khoá xếp theo chữ cái. Lỗi trả `{"error":"<mã>"}`.

Giới hạn yêu cầu như trang phụ đề (dòng 2 KB, phần đầu 8 KB, 64 tiêu đề), thân tối đa 4 KB chỉ theo `Content-Length` (quá trần `413`, `Transfer-Encoding` `400`).

## Giữ trong mạng nội bộ

Kiểm theo thứ tự, trước mọi đường:

1. Địa chỉ máy gọi phải thuộc 10/8, 172.16/12, 192.168/16, 169.254/16, 127/8, `::1`, fe80::/10, fc00::/7 (kể cả IPv4 ánh xạ `::ffff:a.b.c.d`); không thì `403 {"error":"not-local"}` và tầng mạng đóng kết nối.
2. Tiêu đề `Host` phải là một địa chỉ của chính máy hoặc `<tên máy>.local` (chống DNS rebinding); không thì `421`.
3. `POST` phải có `Origin` đúng bằng `http://` + `Host`; không thì `403 {"error":"origin"}`.

Không UPnP, không NAT-PMP, không dịch vụ trung chuyển. HTTP không mã hoá như trang phụ đề: ai nghe lén được Wi-Fi có thể lấy mã thiết bị, nên nên dùng Wi-Fi riêng của ban kỹ thuật. Remote không xoá, không sửa được dữ liệu; Khoá áp như bấm tay.

## Ghép và quyền

- Mã ghép 6 chữ số, dùng một lần, sống 2 phút, chỉ hiện trên màn điều khiển. Sai 5 lần từ một địa chỉ: chặn địa chỉ đó 5 phút. Sai 20 lần tổng cộng: huỷ mã đang mở. So mã bằng phép so thời gian hằng.
- Ghép xong máy chủ cấp mã thiết bị 64 chữ số hex (32 byte ngẫu nhiên); trang lưu ở `localStorage`. Tên thiết bị bị bỏ ký tự điều khiển, cắt 40 ký tự.
- Quyền (`role`): `advance` "Chỉ sang trang" (chỉ `next`, `previous`; mặc định khi ghép), `operator` "Điều khiển đầy đủ" (mọi hành động có `ControlAction.isRemoteSafe`). Cấm với mọi quyền: Khoá và mở Khoá, Tập dượt, cắt ngay không mờ, tua, mọi việc sửa thư viện, chương trình, cài đặt, phiên dịch.
- Đổi quyền ở Cài đặt: luồng đang mở nhận `revoked` lý do `role`; trang nối lại ngay bằng mã cũ để nhận quyền mới. Gỡ thiết bị: `revoked` lý do `revoked`, mã chết, trang về màn ghép.

## Lệnh

`POST /remote/do` mang `seq` tăng dần theo thiết bị (trang giữ trong `localStorage`). Máy chủ nhớ 64 `seq` cuối của mỗi thiết bị:

- Gặp lại một `seq` còn nhớ: trả lại đúng kết quả cũ, không chạy lần hai (trang gửi lại khi mất mạng không làm nhảy hai trang). Lệnh cùng `seq` còn đang chạy: `{"result":"ignored","reason":"pending"}`.
- `seq` không lớn hơn số lớn nhất đã nhận mà không còn nhớ: `{"result":"ignored","reason":"stale","lastSeq":N}`; trang đặt bộ đếm thành `N` rồi gửi lại với `N + 1` nếu người dùng bấm lại.
- Kết quả `ignored` mang lý do do Hệ thống đặt: `locked` (đang Khoá), `unavailable` (đích không còn), `stale`, `pending`.

Trang mất kết nối thì làm mờ nút, không xếp hàng lệnh để bắn dồn khi có mạng lại.

## Luồng sự kiện

Mỗi quyền có một luồng riêng; số thứ tự `id` tăng dần trong luồng đó. Trình duyệt tự gửi `Last-Event-ID` khi nối lại: còn trong bộ đệm (64 sự kiện) thì nhận tiếp không lặp, không sót; quá cũ thì nhận `resync`. Người mới vào luôn bắt đầu bằng `resync`. Người nghe chậm (hàng đợi quá 32) bị bỏ hàng và nhận một `resync`. Im lặng 15 giây thì máy chủ gửi dòng chú thích giữ kết nối (`: giữ kết nối`).

| Sự kiện | `data` |
| --- | --- |
| `resync` | `{"role","state","content"}`; `content` chỉ có với `operator` |
| `state` | Gói trạng thái (dưới); chỉ phát khi gói của quyền đó thật sự đổi |
| `content` | Gói nội dung (dưới); chỉ `operator` |
| `revoked` | `{"reason":"revoked"|"role"|"unpaired"}`; luồng đóng ngay sau đó |

### Gói `state`

| Trường | Quyền | Nghĩa |
| --- | --- | --- |
| `rev` | cả hai | Số bản, tăng mỗi lần Hệ thống gửi trạng thái |
| `serverTime` | cả hai | Giờ máy chủ, mili giây kể từ 1970; trang bù lệch giờ khi đếm đồng hồ |
| `itemTitle`, `slideIndex` (từ 0), `slideCount` | cả hai | Mục và trang đang lên |
| `slideText`, `nextText` | cả hai | Chữ trang đang lên và trang kế, tối đa 300 ký tự |
| `frozen`, `locked`, `rehearsal` | cả hai | Đóng băng, Khoá, Tập dượt |
| `itemID` | `operator` | Mục đang lên (để tô trong danh sách) |
| `layers` | `operator` | Lớp đang có gì: `{"background":"Nền xanh","slide":"Thánh ca 1"}` |
| `audio` | `operator` | `{"name","paused"}` |
| `timers` | `operator` | `[{"slot","label","dueAt","running","remaining"}]`: đồng hồ đếm ngược đang chạy có `dueAt` (mili giây; trang tự đếm, máy chủ không đẩy mỗi giây), đang dừng có `remaining` (giây còn lại, không có `dueAt`) |
| `autoAdvancePaused`, `activeQuickSlots`, `look`, `warnings` | `operator` | Tự chạy, ô Bảng bấm nhanh đang sáng, Cảnh đang dùng, số cảnh báo |
| `ledCountdown` | `operator` | Khe Đồng hồ (1–4) của khối đếm ngược đang hiện trên LED (TB.5); nút ở ngăn Lớp gửi `toggleLedCountdown` |
| `zoomRibbon` | `operator` | `true` khi Dải Zoom đang dưới LED (TB.6), không có khi tắt; nút ở ngăn Lớp gửi `toggleZoomRibbon` |

Trường không có giá trị thì không có trong JSON.

### Gói `content`

`{"contentRev","planTitle","items":[{"id","title","kind"}],"slides":[{"label","preview"}],"quickSlots":[{"index","title","kind","available"}],"looks":[...],"macros":[{"id","name"}]}`. `slides` là trang của mục đang lên theo thứ tự hát, `preview` tối đa 80 ký tự. Mỗi danh sách tối đa 400 phần tử.

Không gửi đường dẫn tệp, tên người dự Zoom, chữ phiên dịch hay khoá: các kiểu đầu vào (`RemoteStateInput`, `RemoteContentInput`) không có chỗ cho chúng.

## Bộ điều khiển: `/api/v1/…` (N11.2b)

Cho phần mềm gọi HTTP như Bitfocus Companion (Stream Deck), kịch bản `curl`. Mã lấy ở Cài đặt › Thiết bị › Bộ điều khiển › "Tạo mã cho bộ điều khiển" (N11.4; hướng dẫn Companion: `docs/huong-dan-stream-deck.md`): không qua mã ghép 6 số, quyền Điều khiển đầy đủ, tính vào trần 8 thiết bị, gỡ được như điện thoại. Mọi luật mạng nội bộ, `Host`, danh sách hành động cho phép, Khoá giữ nguyên.

| Đường | Thân, tiêu đề | Trả |
| --- | --- | --- |
| `POST /api/v1/do` | `Authorization: Bearer <mã>`; thân `{"action":{"type":"next"}}` (cùng dạng `ControlAction` như `/remote/do`, **không** cần `seq`) | Như `/remote/do`; cùng hành động từ cùng thiết bị trong 150 ms trả `{"result":"ignored","reason":"debounced"}`; quá 30 lần mỗi giây `429` |
| `GET /api/v1/state` | `Authorization: Bearer <mã>` | Gói `resync` như `/remote/state` |
| `GET /api/v1/events` | `Authorization: Bearer <mã>` (hoặc `?t=<mã>`) | Luồng SSE như `/remote/events`, thêm sự kiện `show` (Sự kiện phát ra, JSON phẳng: `{"type":"slide","index":2,"count":5,"item":"Thánh ca 1"}`; danh sách loại ở `docs/giao-thuc-osc.md` mục 5) |

`Origin` chỉ kiểm khi có (trình duyệt luôn gửi khi POST khác nguồn; Companion, `curl` không gửi). Ví dụ:

```sh
curl -X POST http://192.168.1.20:8717/api/v1/do -H "Authorization: Bearer <mã>" -d '{"action":{"type":"next"}}'
```

## Thử không cần mạng

`swift run --package-path Packages/TrinhChieuCore remote-replay <kịch bản.jsonl>` phát lại một kịch bản lệnh qua bảng đường với đồng hồ và nguồn ngẫu nhiên giả, in mỗi yêu cầu và các sự kiện SSE mới. Kịch bản mẫu `Packages/TrinhChieuCore/Tests/ControlWebTests/Fixtures/kich-ban-mau.jsonl`; `scripts/check.sh` so kết quả với `kich-ban-mau.txt` cùng thư mục.
