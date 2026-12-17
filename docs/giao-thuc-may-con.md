# Giao thức máy con (giai đoạn 2b)

Máy con là một máy Mac khác trong mạng nội bộ chạy Hệ thống ở chế độ máy con: nó nhận cảnh từ máy chủ rồi tự dựng hình ra các màn cắm vào nó. Máy con gọi sang máy chủ qua HTTP và một luồng SSE, dưới tiền tố `/node/` trên chính máy chủ web nội bộ của trang phụ đề và remote web (cổng 8717 đến 8726). Phần lõi nằm ở target `NodeSync` (`Packages/TrinhChieuCore`): bảng đường `NodeRouter`, ghép máy `NodeRegistry`, phát cảnh `NodeHub`, phía máy con `NodeSceneGate` và `ClockEstimator`; dùng chung bộ đọc HTTP, `SSEFanout` và `SSEParser` của `LocalWeb`. Kế hoạch: `plans/giai-doan-2b/README.md`.

Tên đường, mã trạng thái, tên sự kiện và tên trường dưới đây là hợp đồng giữa hai máy, mà hai máy có thể khác bản. Đổi tên hay đổi nghĩa là thay đổi phá vỡ: tăng `NodeProtocolVersion.current` và sửa tệp này. Thêm trường mới (bên nhận bỏ qua trường lạ) thì không cần tăng.

## Phiên bản

- Phiên bản giao thức hiện tại: **1** (`NodeProtocolVersion.current`). Mọi tin có phiên bản mang trường `proto`.
- Đợt đầu chỉ nhận đúng cùng phiên bản. Khác phiên bản thì ghép bị từ chối (`409 {"error":"version","proto":1}`); máy đã ghép mà khác bản (một máy vừa cập nhật) thì máy con giữ hình, báo `incompatibleScenes` và máy chủ hiện cảnh báo "khác phiên bản".

## Đường

| Đường | Cần mã thiết bị | Trả |
| --- | --- | --- |
| `POST /node/pair` thân `NodePairBody` | Không | `202 {"requestID","status":"pending"}`; mã không đúng 6 chữ số `400 {"error":"code"}`; khác phiên bản `409 {"error":"version","proto":1}`; đủ 8 máy con `409 {"error":"too-many-nodes"}`; đủ 8 yêu cầu đang chờ `429 {"error":"busy"}` kèm `Retry-After: 30`; quá 6 lần mỗi phút từ một địa chỉ `429 {"error":"rate"}` kèm `Retry-After: 60` |
| `GET /node/pair/<requestID>` | Không (máy con chưa có mã) | `202` còn chờ; `200 {"masterID","masterName","proto","token"}` đúng một lần; `410 {"error":"gone"}` khi bị từ chối, hết 5 phút, sai mã 3 lần, đã lấy mã rồi hay không có; `requestID` không phải UUID `400` |
| `GET /node/events` | Có | `text/event-stream` (mục "Luồng sự kiện"); đủ 8 máy con có luồng `503` kèm `Retry-After: 5` |
| `GET /node/scene` | Có | `200 {"epoch","scenes":[...]}`: cảnh hiện tại của các Đầu ra đích được gán, mỗi phần tử y như `data` của một sự kiện `scene` |
| `POST /node/clock` thân `{"t1":<số>}` | Có | `200 {"t1","t2","t3"}`; `t1` không phải số hữu hạn `400` |
| `POST /node/report` thân `NodeReport` | Có | `200 {"result":"ok"}`; `nodeID` khác máy con của mã thiết bị `403 {"error":"node-id"}` |
| `GET /node/manifest` | Có | Danh sách cần có (TM.3). Chưa có `404 {"error":"no-manifest"}` |
| `GET /node/media/<MediaID>` | Có | Tệp media, có `Range` (TM.3 và tầng ứng dụng). Mã media được giải mã phần trăm; rỗng, có `/`, `\`, là `.` hay `..`, có ký tự điều khiển, quá 256 ký tự `400 {"error":"media-id"}` |

Mã thiết bị đi trong tiêu đề `Authorization: Bearer <mã>`. Máy con là ứng dụng (`URLSession`), không phải trình duyệt, nên không có đường nào nhận mã qua truy vấn.

### Mã trạng thái chung

Kiểm theo thứ tự, trước việc của từng đường:

1. Máy gọi ngoài mạng nội bộ: `403 {"error":"not-local"}`. Tầng ứng dụng lọc bằng `PeerPolicy` và kiểm `Host` (như remote web) rồi đưa kết quả vào `NodePeer.isLocal`; `NodeSync` không dùng `ControlWeb`.
2. Đường lạ dưới `/node/` (kể cả `/node/media/a/b`): `404 {"error":"not-found"}`. Đúng đường sai phương thức: `405 {"error":"method"}`.
3. `POST /node/pair` quá giới hạn tốc độ: `429`.
4. Thiếu mã thiết bị, mã sai, mã của máy con đã gỡ: `401 {"error":"token"}`.
5. Thân quá trần: `413 {"error":"too-large"}`. Trần: `POST /node/pair` 4 KB, `POST /node/clock` 1 KB, `POST /node/report` 256 KB.
6. Thân không đọc được: `400 {"error":"body"}`.

Mọi trả lời mang `X-Content-Type-Options: nosniff`, `Cache-Control: no-store`; thân JSON một dòng, khoá xếp theo chữ cái, ngày là số mili giây từ 1970 (có phần lẻ). Lỗi trả `{"error":"<mã>"}`. Bảng đường không ném lỗi: mọi thân rác thành mã HTTP.

Lưu ý cho TM.5: bộ đọc yêu cầu của `LocalWeb` hiện có trần cứng 64 KB cho thân (`HTTPRequestParser.maxBodyLimit`). Một báo cáo đủ 4 x 200 mục vẫn dưới 64 KB nên đợt đầu dùng được; muốn nhận tới 256 KB thì TM.5 nâng trần đó cho riêng `/node/report`.

## Ví dụ tin (lấy từ đầu ra của test `NodeRouterTests`)

```text
POST /node/pair   {"app":{"build":"100","proto":1,"version":"1.0"},"code":"123456","name":"Máy sảnh","nodeID":"0000000A-0000-0000-0000-00000000000A"}
202               {"requestID":"00000000-0000-0000-0000-000000000001","status":"pending"}
409               {"error":"version","proto":1}
200 (pair/<id>)   {"masterID":"DDDDDDDD-0000-0000-0000-000000000004","masterName":"Máy chủ","proto":1,"token":"<mã>"}
POST /node/clock  {"t1":1234.5678}
200               {"t1":1234.5678,"t2":1800000000000,"t3":1800000000001.9998}
POST /node/report {"app":{"build":"100","proto":1,"version":"1.0"},"applied":{"program":5},"clock":{"offset":0.25,"roundTrip":0.002,"samples":8,"uncertainty":0.001},"displays":[{"id":"D1","name":"Màn D1","pixelSize":[1920,1080],"refreshRate":60}],"epoch":"AAAAAAAA-0000-0000-0000-000000000001","incompatibleScenes":0,"missingFonts":[],"missingMedia":["nen.mp4"],"nodeID":"0000000A-0000-0000-0000-00000000000A","truncated":false,"unsupportedInputs":[]}
```

Mã thiết bị thật là 43 ký tự base64url (32 byte ngẫu nhiên), ở ví dụ thay bằng `<mã>`.

## Luồng sự kiện

`GET /node/events` mở luồng `text/event-stream` riêng cho máy con đó (`SSEFanout` riêng mỗi máy con, tối đa 8). Mỗi sự kiện có `id` tăng dần trong luồng của máy con đó, `event` và một dòng `data` JSON. Im lặng 15 giây thì máy chủ gửi dòng chú thích giữ kết nối.

| Sự kiện | `data` (ví dụ thật) |
| --- | --- |
| `hello` | `{"epoch":"AAAAAAAA-0000-0000-0000-000000000001","masterID":"DDDDDDDD-0000-0000-0000-000000000004","masterName":"Máy chủ","now":1800000000000,"proto":1}` |
| `assign` | `{"displays":{"D1":"program"}}`: vai từng màn theo UUID màn; màn không có khoá là Không dùng. Đầu ra đích lạ chỉ bỏ mục đó |
| `scene` | `{"epoch":"AAAAAAAA-…","scene":{"canvasSize":[1920,1080],"layers":[…],"revision":5,"transition":{"duration":0,"kind":"cut"}},"sentAt":1800000000000,"target":"program"}`; `applyAt` (mili giây) chỉ có khi bật "Đổi đồng khung" (TM.7) |
| `manifest` | Danh sách cần có vừa đổi (TM.3) |
| `resync` | `{"epoch":"AAAAAAAA-0000-0000-0000-000000000001","scene":"/node/scene"}`: hàng đợi bị cắt, lấy lại cảnh bằng `GET /node/scene` |
| `revoked` | `{"reason":"revoked"}`: máy con bị gỡ ở máy chủ; luồng đóng ngay sau đó, máy con về màn ghép |
| `bye` | `{"reason":"shutdown"}`: máy chủ thoát có chủ ý; luồng đóng; máy con làm theo cài đặt "Khi máy chủ thoát" |

Ví dụ một sự kiện trên dây:

```text
id: 3
event: assign
data: {"displays":{"D1":"program"}}

```

### Thứ tự lúc nối

- **Nối mới** (không gửi `Last-Event-ID`, gửi số không còn trong bộ đệm, hoặc `epoch` không khớp): `hello`, `assign`, rồi một `scene` cho mỗi Đầu ra đích được gán đã có cảnh (thứ tự `program`, `broadcast`, `stage`), rồi các sự kiện mới.
- **Nối lại:** gửi `Last-Event-ID: <id cuối đã nhận>` **và** `X-Node-Epoch: <epoch của hello đã nhận>`. Cùng `epoch` và số còn trong bộ đệm (64 sự kiện) thì nhận tiếp từ sau số đó, không lặp, không sót, không có `hello`. Thiếu `X-Node-Epoch` hay khác `epoch` thì coi như nối mới: số `id` đếm lại từ đầu mỗi lần máy chủ mở, nên số cũ của lần mở trước không được dùng.
- **Máy con chậm:** hàng đợi của nó quá 32 sự kiện thì bị bỏ cả hàng, thay bằng một `resync`; máy con khác không bị ảnh hưởng. Máy chủ không bao giờ chờ máy con.
- Một máy con có tối đa 2 kết nối luồng cùng lúc (kết nối cũ chưa kịp đóng khi nối lại); kết nối thứ ba làm kết nối cũ nhất đóng.

## `epoch` và `revision`

- `epoch` là UUID mới mỗi lần máy chủ khởi động, có trong `hello`, mọi `scene` và `resync`.
- `revision` là `RenderScene.revision` của Đầu ra đích đó, tăng khi cảnh đổi. Máy chủ chỉ gửi `scene` khi cảnh của đích khác cảnh đã gửi lần trước; cảnh luôn đầy đủ, không gửi phần chênh.
- Máy con (`NodeSceneGate`): `epoch` khác thì nhận và đếm `revision` lại; cùng `epoch` mà `revision` không lớn hơn cảnh đã nhận thì bỏ; không giải mã được thì giữ cảnh đang chiếu và đếm `incompatibleScenes`.
- Báo cáo mang `epoch` của các cảnh đã áp và `applied` (`revision` đang vẽ theo Đầu ra đích). Máy chủ tính `behind` = `revision` đã phát trừ `revision` đã áp, chỉ khi cùng `epoch`; khác `epoch` thì báo `epochMismatch`.

## Đồng hồ

Máy con gửi `POST /node/clock` với `t1` là đồng hồ đơn điệu của nó (giây). Máy chủ trả `t1` nguyên vẹn, `t2` giờ máy chủ lúc nhận xong yêu cầu và `t3` giờ máy chủ lúc trả (mili giây từ 1970, có phần lẻ). Máy con ghi `t4` lúc nhận trả lời rồi đưa `ClockSample(t1, t2, t3, t4)` vào `ClockEstimator`. Nhịp đo: 8 mẫu cách nhau 50 ms lúc mới nối, sau đó 2 giây một mẫu.

## Ghép máy con

1. Máy con hiện tên máy và mã 6 số lên chính màn đầu ra của nó, rồi gửi `POST /node/pair` kèm mã. Cùng `nodeID` gửi lại thì thay yêu cầu cũ.
2. Máy chủ hiện "Máy muốn ghép" ở Cài đặt › Máy con (tên, phiên bản, số giây còn lại; không hiện mã). Tối đa 8 yêu cầu chờ; đầy thì bỏ yêu cầu cũ nhất đã quá 30 giây, không có thì từ chối.
3. Người trực gõ mã thấy trên màn của máy con. So mã trong thời gian cố định. Sai 3 lần hoặc quá 5 phút thì yêu cầu bị huỷ, máy con nhận `410` và hiện mã mới. Người trực bấm Từ chối cũng thành `410`.
4. Đúng mã: máy chủ cấp mã thiết bị 32 byte ngẫu nhiên, mã hoá base64url không đệm (43 ký tự). Máy con hỏi `GET /node/pair/<requestID>` khoảng mỗi giây và nhận mã đúng một lần, kèm `masterID` để tìm lại máy chủ bằng Bonjour khi địa chỉ đổi. Máy con đã ghép mà mất mã (cài lại) ghép lại thì nhận mã mới, giữ vai cũ.
5. Tối đa 8 máy con. Gỡ máy con: mã chết ngay, luồng nhận `revoked`.

Tên máy con bị bỏ ký tự điều khiển, cắt 64 ký tự; rỗng thì là "Máy con". Danh sách máy con đã ghép (kèm mã thiết bị) cất ở Keychain hai bên dạng `NodeRegistryArchive` (mục `node.paired`), không vào `.tccfg`, không ghi nhật ký; đọc khoan dung (hỏng là danh sách rỗng, mục hỏng bị bỏ).

## Mức bảo vệ

Bằng remote web hiện nay: HTTP không mã hoá trong mạng nội bộ, **chưa có TLS**. Mã thiết bị đi trong tiêu đề `Authorization` dạng văn bản; ai nghe lén được mạng có thể lấy mã và nhận cảnh (chính thứ đang chiếu công khai) hay gửi báo cáo giả, nhưng không điều khiển được buổi nhóm. Giữ trong mạng nội bộ bằng `PeerPolicy` ở tầng ứng dụng; nên nối máy con bằng dây hoặc Wi-Fi riêng của ban kỹ thuật. Mã 6 số chỉ hiện trên màn của máy con và chỉ dùng được một lần trong 5 phút, sai 3 lần là huỷ; `POST /node/pair` bị giới hạn 6 lần mỗi phút mỗi địa chỉ. Kênh TLS là việc để sau (kế hoạch giai đoạn 2b mục 4.4 và 7), chưa ghi vào `docs/de-xuat.md`.

## Để ngỏ cho TM.3

- `GET /node/manifest`: `NodeRouter` nhận hàm `manifest` (mặc định trả `nil`, tức `404`). TM.3 định nghĩa `MediaManifest` và nối hàm này; sự kiện `manifest` báo danh sách đổi.
- `GET /node/media/<MediaID>`: bảng đường chỉ trả mô tả `NodeResponse.media(nodeID, mediaID, range)` với tiêu đề `Range` thô. TM.3 đọc `Range`, `ETag`; tầng ứng dụng (TM.5) kiểm mã media có trong Danh sách cần có của máy con đó và đọc byte ở nền.
