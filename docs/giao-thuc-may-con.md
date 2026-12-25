# Giao thức máy con (giai đoạn 2b)

Máy con là một máy Mac khác trong mạng nội bộ chạy Hệ thống ở chế độ máy con: nó nhận cảnh từ máy chủ rồi tự dựng hình ra các màn cắm vào nó. Máy con gọi sang máy chủ qua HTTP và một luồng SSE, dưới tiền tố `/node/` trên chính máy chủ web nội bộ của trang phụ đề và remote web (cổng 8717 đến 8726). Phần lõi nằm ở target `NodeSync` (`Packages/TrinhChieuCore`): bảng đường `NodeRouter`, ghép máy `NodeRegistry`, phát cảnh `NodeHub`, phía máy con `NodeSceneGate` và `ClockEstimator`; dùng chung bộ đọc HTTP, `SSEFanout` và `SSEParser` của `LocalWeb`. Kế hoạch: `plans/giai-doan-2b/README.md`.

Tên đường, mã trạng thái, tên sự kiện và tên trường dưới đây là hợp đồng giữa hai máy, mà hai máy có thể khác bản. Đổi tên hay đổi nghĩa là thay đổi phá vỡ: tăng `NodeProtocolVersion.current` và sửa tệp này. Thêm trường mới (bên nhận bỏ qua trường lạ) thì không cần tăng.

## Phiên bản

- Phiên bản giao thức hiện tại: **1** (`NodeProtocolVersion.current`). Mọi tin có phiên bản mang trường `proto`.
- Đợt đầu chỉ nhận đúng cùng phiên bản. Khác phiên bản thì ghép bị từ chối (`409 {"error":"version","proto":1}`); máy đã ghép mà khác bản (một máy vừa cập nhật) thì máy con giữ hình, báo `incompatibleScenes` và máy chủ hiện cảnh báo "khác phiên bản".

## Đường

| Đường | Cần mã thiết bị | Trả |
| --- | --- | --- |
| `POST /node/pair` thân `NodePairBody` | Không | `202 {"requestID","status":"pending"}`; mã không đúng 6 chữ số `400 {"error":"code"}`; khác phiên bản `409 {"error":"version","proto":1}`; đủ 8 máy con `409 {"error":"too-many-nodes"}`; đủ 8 yêu cầu đang chờ, hay đủ 3 yêu cầu đang chờ từ đường xa (TM.14), `429 {"error":"busy"}` kèm `Retry-After: 30`; quá 6 lần mỗi phút từ một địa chỉ `429 {"error":"rate"}` kèm `Retry-After: 60` |
| `GET /node/pair/<requestID>` | Không (máy con chưa có mã) | `202` còn chờ; `200 {"masterID","masterName","proto","token"}` đúng một lần; `410 {"error":"gone"}` khi bị từ chối, hết 5 phút, sai mã 3 lần, đã lấy mã rồi hay không có; `requestID` không phải UUID `400` |
| `POST /node/prove` thân `{"nodeID","nonce"}` (C1, TM.19) | Không | Máy chủ chứng minh đang giữ mã thiết bị của máy con (mục "Xác minh máy chủ"). `200 {"addr","epoch","masterID","proof","status","term"}`; thân quá 1024 byte `413`; thân hỏng `400 {"error":"body"}`; `nonce` không đúng 43 ký tự base64url `400 {"error":"nonce"}`; máy con lạ `404 {"error":"unknown-node"}`; quá 30 lần mỗi phút mỗi địa chỉ `429` kèm `Retry-After: 60`. Máy chủ bản cũ trả `404 {"error":"not-found"}` |
| `GET /node/events` | Có | `text/event-stream` (mục "Luồng sự kiện"); đủ 8 máy con có luồng `503` kèm `Retry-After: 5` |
| `GET /node/scene` | Có | `200 {"epoch","scenes":[...]}`: cảnh hiện tại của các Đầu ra đích được gán, mỗi phần tử y như `data` của một sự kiện `scene`. Từ TM.10 có thêm khoá `captions` (y như `data` của sự kiện `captions`) khi máy con được gán Đầu ra chính và máy chủ đã từng gửi phụ đề; không có thì không có khoá. Từ TM.8: theo kênh (mục "Kênh riêng"); yêu cầu có tiêu đề `X-Node-Channels: 1` thì trả cả cảnh kênh riêng (khoá `look`) và khoá `lookCaptions` (mảng gói `captions` có `look`). Từ TM.13: khoá `audio` (y như `data` của sự kiện `audio`) khi máy chủ đã từng đặt; từ TM.15: khoá `programAudio` (y như `data` của sự kiện `programAudio`) khi máy chủ đã từng đặt; từ TM.16: khoá `playout` khi máy con này đã từng có độ trễ phát |
| `POST /node/clock` thân `{"t1":<số>}` | Có | `200 {"t1","t2","t3"}`; `t1` không phải số hữu hạn `400` |
| `POST /node/report` thân `NodeReport` | Có | `200 {"result":"ok"}`; `nodeID` khác máy con của mã thiết bị `403 {"error":"node-id"}` |
| `GET /node/manifest` | Có | `200` Danh sách cần có (mục "Danh sách cần có"). Chưa có `404 {"error":"no-manifest"}` |
| `POST /node/leave` (TM.7) | Có | `200 {"result":"ok"}`: máy con rời ("Rời máy chủ này…"), máy chủ gỡ ngay như bấm Gỡ (mã chết, luồng đóng). Máy chủ bản cũ trả `404`; máy con bỏ qua mọi lỗi và vẫn xoá mã của mình |
| `GET /node/media/<MediaID>` | Có | Tệp media, có `Range` (mục "Tải media"). Mã media ngoài Danh sách cần có `404 {"error":"not-in-manifest"}`. Mã media được giải mã phần trăm; rỗng, có `/`, `\`, là `.` hay `..`, có ký tự điều khiển, quá 256 ký tự `400 {"error":"media-id"}` |
| `GET /node/input/<InputSourceID>` (TM.9) | Có | `200`, `Content-Type: application/x-trinhchieu-input`, không `Content-Length`: luồng bản ghi vô hạn của một Nguồn vào (mục "Chuyển tiếp Nguồn vào"). Nguồn không đang chuyển tiếp (hay máy chủ không có bộ nén) `404 {"error":"not-relayed"}`; quá 32 kết nối luồng nguồn `503 {"error":"busy"}` kèm `Retry-After: 5`. Mã nguồn giải mã phần trăm; rỗng, có `/`, `\`, là `.` hay `..`, có ký tự điều khiển, quá 128 ký tự `400 {"error":"input-id"}`. `?profile=far` (TM.17, mục "Hình đường xa"): hồ sơ riêng của máy con đường xa; nguồn không có hồ sơ đó, hay máy gọi từ mạng nội bộ, thì `409 {"error":"no-profile"}`; tham số thiếu hay lạ là `lan`. Máy chủ bản cũ trả `404 {"error":"not-found"}` |
| `POST /node/uplink/<InputSourceID>` (TM.12) | Có | Máy con gửi camera của nó về máy chủ (mục "Camera máy con"). Cần `Connection: Upgrade`, `Upgrade: trinhchieu-input`, `Content-Length: 0`; đúng thì `101 Switching Protocols` rồi máy con ghi luồng bản ghi TM.9 trên chính kết nối đó. Mã nguồn không phải `camera-node-…` `400 {"error":"input-id"}`; thiếu `Upgrade` `400 {"error":"upgrade"}`; có thân `413`; nguồn không thuộc máy con này hay không nằm trong `uplinks` của nó `404 {"error":"not-requested"}`; nguồn đã có kết nối đang gửi `409`; quá ngân sách `503` kèm `Retry-After: 5`. Máy chủ bản cũ trả `404 {"error":"not-found"}` |
| `GET /node/program-audio` (TM.15) | Có | `200`, `Content-Type: application/x-trinhchieu-audio`, luồng bản ghi tiếng không có độ dài (mục "Tiếng chương trình"). Công tắc gửi tắt hay bộ nén chưa chạy `404 {"error":"not-running"}` (xét trước); máy con này không ở chế độ `program` `409 {"error":"not-program"}`; quá 2 kết nối của một máy con (tính cả kết nối cũ chưa đóng xong) hay 16 kết nối cả hệ thống `503` kèm `Retry-After: 5`. Kết nối mới thay kết nối cũ của cùng máy con. Máy chủ bản cũ trả `404 {"error":"not-found"}` |
| `GET /node/term` (TM.11) | Có, mọi máy con | `200 {"masterID","since","term"}`: nhiệm kỳ của máy chủ; `since` vắng khi không biết |
| `GET /node/standby/library` (TM.11) | Có, máy dự phòng | `200` danh sách tệp thư viện `{"items":[{"byteCount","etag","modifiedAt","path"}],"truncated","version"}`; chưa có `404 {"error":"no-library"}` |
| `GET /node/standby/file/<đường dẫn>` (TM.11) | Có, máy dự phòng | Tệp thư viện, `Range`, `If-Range`, `If-None-Match` như "Tải media". Đường dẫn mã hoá phần trăm, giữ dấu `/`. Đường dẫn xấu `400 {"error":"path"}`; ngoài danh sách `404 {"error":"not-in-library"}`; tệp vừa đổi hay mất `503 {"error":"stale"}` |
| `GET /node/standby/settings` (TM.11) | Có, máy dự phòng | `200` gói cài đặt đã lọc (không có khoá API); chưa có `404 {"error":"no-settings"}` |
| `GET /node/standby/registry` (TM.11) | Có, máy dự phòng | `200` danh sách máy con đã ghép kèm mã thiết bị (`NodeRegistryArchive`); chưa có `404 {"error":"no-registry"}` |
| `POST /node/standby/ack` thân `StandbyAck` (TM.11) | Có, máy dự phòng | `200 {"result":"ok"}`; `term` cao hơn của máy chủ là câu nhận bàn giao: không ai mời, quá hạn hay `ready` là `false` thì `409 {"error":"handover"}` |
| `POST /node/standby/request-handover` thân `{"id":"<UUID>","reason":"reclaim"}` (TM.11) | Có, máy dự phòng | Xin máy đang điều khiển giao quyền. `202 {"result":"pending"}` là đang chờ người trực; `409` với `error` là `not-ready` (`ack` cuối chưa đủ bản sao), `handover` (đang có bàn giao khác), `declined` (người trực để sau) hay `expired` (quá 60 giây). Thêm `"cancel":true` là rút yêu cầu: `200` |

Mã thiết bị đi trong tiêu đề `Authorization: Bearer <mã>`. Máy con là ứng dụng (`URLSession`), không phải trình duyệt, nên không có đường nào nhận mã qua truy vấn.

### Mã trạng thái chung

Kiểm theo thứ tự, trước việc của từng đường:

1. Máy gọi ngoài mạng nội bộ: `403 {"error":"not-local"}`. Tầng ứng dụng lọc bằng `PeerPolicy` và kiểm `Host` (như remote web) rồi đưa kết quả vào `NodePeer.isLocal`; `NodeSync` không dùng `ControlWeb`. Máy gọi từ dải VPN đã khai báo (TM.14) chỉ được chuyển vào `/node/…`; đường khác của máy chủ web trả `403` thân rỗng rồi đóng (mục "Đường xa").
2. Đường lạ dưới `/node/` (kể cả `/node/media/a/b`): `404 {"error":"not-found"}`. Đúng đường sai phương thức: `405 {"error":"method"}`.
3. `POST /node/pair` quá giới hạn tốc độ: `429`.
4. Thiếu mã thiết bị, mã sai, mã của máy con đã gỡ: `401 {"error":"token"}`. Máy chủ chưa nạp được danh sách đã ghép (Keychain quá hạn, macOS đang hỏi quyền) thì mã lạ nhận `503 {"error":"credentials-pending"}` kèm `Retry-After: 5`: máy con chờ rồi nối lại, không xoá mã (C4, dò lỗi 25/12). Đường `/node/standby/…` gọi bằng mã của máy con không phải máy dự phòng: `403 {"error":"not-standby"}` (TM.11).
5. Thân quá trần: `413 {"error":"too-large"}`. Trần: `POST /node/pair` 4 KB, `POST /node/clock` 1 KB, `POST /node/report` 256 KB, `POST /node/standby/ack` 4 KB, `POST /node/standby/request-handover` 1 KB.
6. Thân không đọc được: `400 {"error":"body"}`.

Mọi trả lời mang `X-Content-Type-Options: nosniff`, `Cache-Control: no-store`; thân JSON một dòng, khoá xếp theo chữ cái, ngày là số mili giây từ 1970 (có phần lẻ). Lỗi trả `{"error":"<mã>"}`. Bảng đường không ném lỗi: mọi thân rác thành mã HTTP.

Trần thân (TM.5): máy chủ web chung giữ trần 4 KB cho đường `/remote/…` và trang phụ đề; riêng đường `/node/…` (giao qua `RemoteConnection.Takeover`) đọc thân tới 64 KB (`HTTPRequestParser.maxBodyLimit`), quá thì `413`. Một báo cáo đủ 4 x 200 mục vẫn dưới 64 KB; trần 256 KB của `NodeRouter.reportBodyLimit` chưa dùng tới. Máy gọi ngoài mạng nội bộ (`PeerPolicy.isLocal` theo địa chỉ) bị đóng kết nối ngay, không trả gì.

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
| `assign` | `{"displays":{"D1":"program"}}`: vai từng màn theo UUID màn; màn không có khoá là Không dùng. Đầu ra đích lạ chỉ bỏ mục đó. TM.8: khoá tuỳ chọn `looks` (`{"D2":"<UUID Cảnh đầu ra>"}`) là Cảnh riêng của từng màn, chỉ ghi khi có; mục của màn không dùng hay mã hỏng bị bỏ. TM.8 PR 2: khoá tuỳ chọn `lookNames` (`{"<UUID Cảnh>":"Chỉ lời"}`, tên tối đa 120 ký tự) chỉ gửi máy con hiểu kênh riêng, chỉ cho Cảnh đang dùng; không lưu Keychain |
| `scene` | `{"epoch":"AAAAAAAA-…","scene":{"canvasSize":[1920,1080],"layers":[…],"revision":5,"transition":{"duration":0,"kind":"cut"}},"sentAt":1800000000000,"target":"program"}`; `applyAt` (giờ máy chủ, mili giây) chỉ có khi bật "Đổi đồng khung" và có máy con đang nối (TM.7b, mục "Đổi đồng khung" bên dưới); cảnh gửi lại lúc nối mới và `GET /node/scene` không có. TM.8: khoá tuỳ chọn `look` (UUID Cảnh đầu ra) là cảnh của kênh riêng, chỉ gửi cho máy con hiểu kênh riêng; vắng là kênh chung như cũ |
| `manifest` | `{"version":4}`: Danh sách cần có vừa đổi (`version` khác lần trước), lấy lại bằng `GET /node/manifest`. Cũng gửi một lần lúc nối mới (sau các `scene`) khi máy chủ đã có danh sách |
| `resync` | `{"epoch":"AAAAAAAA-0000-0000-0000-000000000001","scene":"/node/scene","state":1}`: hàng đợi bị cắt, lấy lại cảnh bằng `GET /node/scene`. `state` (C6, TM.19): trạng thái ngoài cảnh (`assign`, `config`, `playout`, `testPattern`, `manifest`, `handover` còn hạn) đi kèm ngay sau, cùng số thứ tự với `resync`. Máy chủ bản cũ không có khoá này: máy con lấy cảnh xong thì nối lại không kèm `Last-Event-ID` để nhận lời chào đầy đủ, không quá một lần mỗi 60 giây |
| `revoked` | `{"reason":"revoked"}`: máy con bị gỡ ở máy chủ; luồng đóng ngay sau đó, máy con về màn ghép |
| `bye` | `{"reason":"shutdown"}`: máy chủ thoát có chủ ý; luồng đóng; máy con làm theo cài đặt "Khi máy chủ thoát" (`config`) |
| `config` (TM.7) | `{"audio":true,"onMasterExit":"black"}`: "Tiếng trên máy con" (`audio`, mặc định `false`: tắt tiếng mọi video) và "Khi máy chủ thoát" (`onMasterExit`: `hold` giữ hình, mặc định; `black` về đen, chỉ khi nhận `bye`). Thiếu, hỏng, giá trị lạ thì về mặc định. Gửi lúc nối mới (sau `assign`) khi máy chủ đã đặt, và cho mọi máy con mỗi lần đổi. Từ TM.15: khoá tuỳ chọn `audioSource` (`off`, `local` máy con tự phát, `program` nhận tiếng chương trình), chỉ ghi khi là `program`, lúc đó `audio` là `false` nên máy con bản cũ im thay vì phát chồng; vắng thì suy từ `audio`, giá trị lạ là `off`. Máy chủ đặt được riêng từng máy con (`NodeHub.setOptions(_:for:)`). Từ TM.14: khoá tuỳ chọn `link` là `"far"` khi máy con nối từ dải VPN (mục "Đường xa"), chỉ ghi khi là `far`; vắng hay giá trị lạ là mạng nội bộ. Từ TM.18: khoá tuỳ chọn `holding` (`{"mediaID":"…","afterSeconds":30}`), chỉ gửi máy con đường xa khi máy chủ đã đặt riêng; vắng thì máy đường xa tự hiện ảnh cấp sẵn sau 30 giây, máy nội bộ không bao giờ (mục "Trang chờ và nhật ký phòng phụ") |
| `testPattern` (TM.7) | `{"displays":["D1"],"seconds":30}`: Ảnh thử trên các màn (UUID màn) của máy con này; mảng rỗng là tắt hết. Thay cả trạng thái, không cộng dồn. `seconds` kẹp 0 đến 120 (máy con tự tắt khi hết), tối đa 8 màn, mục rỗng hay dài quá 64 ký tự bị bỏ. Gửi lúc nối mới khi đang bật |
| `videoClock` (TM.7) | `{"at":1800000000000,"items":[{"paused":false,"playbackID":"469B10B0-…","position":12.5,"seekID":"…"}]}`: vị trí thật (giây từ đầu clip) của các video đang lên màn ở máy chủ lúc `at` (giờ máy chủ, mili giây), đọc mỗi giây, chỉ gửi tới máy con đang có luồng mở, không gửi khi rỗng. `seekID` là `VideoRef.seek?.id` lúc đọc (thiếu khi chưa tua). Tối đa 16 mục; mục hỏng chỉ bỏ mục đó, vị trí âm thành 0. Không vào bộ đệm phát lại có nghĩa: mốc cũ quá 10 giây máy con bỏ |

| `captions` (TM.10) | `{"en":["Line 1"],"only":"vi","paragraph":true,"placement":{"canvas":{"height":1080,"width":1920},"frame":{"height":280,"width":1728,"x":96,"y":760}},"vi":["Dòng 1"]}`: phụ đề lớp hiệu ứng (`CaptionStyle.overlay`) của Đầu ra chính, đúng đầu vào `CaptionOverlay.update` của máy chủ; máy con vẽ cùng lớp phủ trên các màn vai Đầu ra chính và ô xem trước. `only` (`vi` hoặc `en`) vắng là hai chiều; `placement` (điểm ảnh của khung vẽ) vắng là ẩn lớp phủ (phụ đề đang ẩn); `{"off":true}` là bỏ hẳn lớp phủ (tắt phiên dịch, đổi kiểu). Chỉ gửi cho máy con có ít nhất một màn vai Đầu ra chính; gói trùng gói trước không gửi; không tính vào `revision`. Tối đa 32 dòng mỗi cột, 4 000 ký tự mỗi dòng; trường hỏng về mặc định, vùng hỏng là ẩn. Gửi lúc nối mới sau các `scene` (và khi vừa được gán Đầu ra chính) nếu máy chủ đã từng gửi, kể cả gói `off` |

| `inputs` (TM.9) | `{"items":[{"fps":30,"height":720,"id":"zoom-1","width":1280}]}`: các Nguồn vào máy chủ đang sẵn sàng chuyển tiếp (mục "Chuyển tiếp Nguồn vào"), thay cả danh sách; rỗng là không còn nguồn nào. `adjust` (tuỳ chọn, như `InputSource.adjust`: sáng, tương phản, bão hoà, cân trắng, xoay 180 độ) là chỉnh hình nguồn của máy chủ, máy con áp lúc vẽ như máy chủ. Gửi mọi máy con khi danh sách đổi; gói trùng không gửi; tối đa 16 mục, mục hỏng (mã rỗng, có `/`, cỡ ngoài 1 đến 8192) bị bỏ riêng mục đó, trùng mã giữ mục đầu. Khoá tuỳ chọn `far` của một mục (TM.17) chỉ có trong bản gửi máy con đường xa. Gửi lúc nối mới sau các `scene` và `captions` (trước `manifest`) khi máy chủ đã từng đặt; `GET /node/scene` trả kèm khoá `inputs` |

| `uplinks` (TM.12) | `{"items":[{"bitrate":6000000,"fps":30,"height":720,"id":"camera-node-cccccccc-3f9a0c","key":"3f9a0c","width":1280}]}`: các camera của **chính máy con này** mà máy chủ đang cần (mục "Camera máy con"), thay cả danh sách; rỗng là thôi gửi hết. Chỉ gửi cho máy con có camera được cần, gói trùng không gửi; tối đa 8 mục, mục hỏng (mã không phải `camera-node-`, `key` lạ, cỡ ngoài 16 đến 4096, `fps` ngoài 1 đến 60, `bitrate` ngoài 100 000 đến 50 000 000) bị bỏ riêng. Gửi lúc nối mới sau `inputs` (trước `manifest`) khi máy chủ đã từng đặt cho máy con này; `GET /node/scene` trả kèm khoá `uplinks` |

| `audio` (TM.13) | `{"crossfade":2,"state":{"isPaused":false,"loop":true,"mediaID":"nhac-1","offset":12.5,"playbackID":"AAAAAAAA-…","startedAt":1800000000000}}`: lớp Âm thanh (nhạc nền) của máy chủ, trạng thái đầy đủ (`NodeAudio`, mục "Nhạc nền"). Vắng `state` là dừng hẳn (cũng gửi khi máy chủ đang Tập dượt). `startedAt`, `fadeOutUntil` (tuỳ chọn) là giờ máy chủ, mili giây; vị trí lúc `t` là `offset + (t − startedAt)` (tạm dừng thì `offset`). `playbackID` đổi là một lần phát mới; `crossfade` (giây, 0 đến 60) là mờ chéo từ bản cũ. Không có `volume`: lớp Âm thanh ở máy chủ không có mức âm lượng riêng. Gửi mọi máy con (không lọc vai) mỗi khi đổi, gói trùng không gửi; gửi lại mỗi 10 giây khi đang phát (không tạm dừng) để máy con sửa trôi. Đọc khoan dung: `offset`, `loop`, `isPaused`, `fadeOutUntil`, `crossfade` hỏng về mặc định; `mediaID` hỏng (luật mã của Danh sách cần có), thiếu `playbackID` hay `startedAt` thì coi như dừng. `GET /node/scene` trả kèm khoá `audio` |

| `programAudio` (TM.15) | `{"bitrate":256000,"channels":2,"codec":"aac","delayMs":200,"on":true,"sampleRate":48000}`: công tắc "Gửi tiếng chương trình" của máy chủ và độ trễ phát (mục "Tiếng chương trình"). Gửi mọi máy con khi đổi, gói trùng không gửi; máy con mở đường `GET /node/program-audio` khi `on`, `codec` là `aac` và `config.audioSource` là `program`. Thiếu, hỏng thì về mặc định (`on` là `false`); `delayMs` kẹp 80 đến 3000 lúc dùng. Gửi lúc nối mới ngay sau `audio` khi máy chủ đã từng đặt; `GET /node/scene` trả kèm khoá `programAudio` |
| `playout` (TM.16) | `{"delayMs":1000,"serial":2}`: độ trễ phát của **chính máy con này** (mục "Mốc phát chung"), chỉ gửi cho máy đường xa đã được đặt độ trễ, và gửi `delayMs` 0 khi máy đó về mạng nội bộ. `serial` tăng mỗi lần đổi, máy con bỏ số nhỏ hơn số đang dùng. Trường thiếu, hỏng là 0; `delayMs` kẹp 0 đến 3000. Đổi thì máy con nhận `playout` rồi `programAudio` có cùng `delayMs`. Gửi lúc nối mới ngay sau `config`; `GET /node/scene` trả kèm khoá `playout` |
| `beat` (TM.11) | `{"at":1800000000000,"frameAge":16,"live":true,"term":7,"uiAge":40}`: nhịp tim mỗi giây, chỉ gửi máy dự phòng. `uiAge`, `frameAge` là mili giây từ lần cuối luồng chính chạy và từ khung hình cuối. Trường hỏng là 0 |
| `standbyState` (TM.11) | `{"seq":12,"snapshot":{…},"term":7}`: ảnh chụp trạng thái buổi nhóm, `snapshot` là đúng JSON của sổ trạng thái, tối đa 2 MB, chỉ bản mới nhất có nghĩa (`term` rồi `seq` lớn hơn) |
| `standby` (TM.11) | `{"autoTakeover":10,"library":5,"registry":2,"settings":3}`: số phiên bản các phần phải kéo; số nào khác số đang giữ thì kéo phần đó. `autoTakeover` là "Tự nhận sau" 5, 10 hay 30 giây, vắng là tắt |
| `handover` (TM.11) | `{"deadline":1800000010000,"term":8}`: máy chính giao quyền; máy dự phòng trả lời bằng `POST /node/standby/ack` trước `deadline` (giờ máy chủ). Thiếu hay hỏng một trường thì bỏ cả tin |

Khoá `link` của `config` và của báo cáo (TM.14) cũng là thêm vào. Sự kiện mới của TM.7, TM.9, TM.10, TM.11, TM.12, TM.13, TM.15, TM.16 là thêm vào, không tăng `proto`: máy con bản cũ bỏ sự kiện lạ (`NodeClient.ignoredEvents`), máy chủ bản cũ không gửi chúng.

Ví dụ một sự kiện trên dây:

```text
id: 3
event: assign
data: {"displays":{"D1":"program"}}

```

### Thứ tự lúc nối

- **Nối mới** (không gửi `Last-Event-ID`, gửi số không còn trong bộ đệm, hoặc `epoch` không khớp): `hello`, `assign`, rồi một `scene` cho mỗi Đầu ra đích được gán đã có cảnh (thứ tự `program`, `broadcast`, `stage`), rồi `manifest` nếu máy chủ đã có Danh sách cần có, rồi các sự kiện mới. Từ TM.7: sau `assign` có thêm `config` (nếu máy chủ đã đặt) và `testPattern` (nếu đang bật cho máy này), trước các `scene`. Từ TM.10: sau các `scene` có `captions` (nếu máy chủ đã từng gửi và máy con có Đầu ra chính), trước `manifest`. Từ TM.9: sau `captions` có `inputs` (nếu máy chủ đã từng đặt), trước `manifest`. Từ TM.12: sau `inputs` có `uplinks` (nếu máy chủ đã từng đặt cho máy con này), trước `manifest`. Từ TM.13: ngay sau `config` có `audio` (nếu máy chủ đã từng đặt; máy chủ bật cho máy con nối vào là đặt ngay, kể cả bản dừng), trước `testPattern`. Từ TM.15: ngay sau `audio` có `programAudio` (nếu máy chủ đã từng đặt). Từ TM.16: ngay sau `config`, trước `audio`, có `playout` (chỉ máy con đã từng có độ trễ phát).
- **Nối lại:** gửi `Last-Event-ID: <id cuối đã nhận>` **và** `X-Node-Epoch: <epoch của hello đã nhận>`. Cùng `epoch` và số còn trong bộ đệm (64 sự kiện) thì nhận tiếp từ sau số đó, không lặp, không sót, không có `hello`. Thiếu `X-Node-Epoch` hay khác `epoch` thì coi như nối mới: số `id` đếm lại từ đầu mỗi lần máy chủ mở, nên số cũ của lần mở trước không được dùng.
- **Máy con chậm:** hàng đợi của nó quá 32 sự kiện thì bị bỏ cả hàng, thay bằng một `resync` và các sự kiện kèm (vai, tuỳ chọn, độ trễ phát, Ảnh thử luôn có, Danh sách cần có, lời mời nhận quyền còn hạn; tối đa 8, thân lấy từ đúng hàm dựng lời chào); máy con khác không bị ảnh hưởng. Máy chủ không bao giờ chờ máy con.
- Một máy con có tối đa 2 kết nối luồng cùng lúc (kết nối cũ chưa kịp đóng khi nối lại); kết nối thứ ba làm kết nối cũ nhất đóng.

## Kênh riêng: màn có Cảnh đầu ra riêng (TM.8)

Đặc tả: `plans/giai-doan-2b/TM.8-bo-cuc-rieng.md`. Thêm vào, không tăng `proto`.

- **Kênh** (`NodeChannel`, JSON `{"look":"<UUID>","target":"program"}`): vai gốc (`target`) cộng Cảnh đầu ra riêng tuỳ chọn (`look`). Không có `look` là **kênh chung**: đúng cảnh máy chủ đang dùng cho vai đó, như trước TM.8. Có `look` là **kênh riêng**: máy chủ dựng thêm cảnh của vai gốc với Cảnh đầu ra đó (`NodeLookScenes`: chép trạng thái chiếu, thay Cảnh đầu ra của vai gốc, dựng bằng cùng bộ dựng cảnh). Nội dung (trang, phụ đề bật tắt, video, nguồn vào) luôn của vai gốc.
- **Gán:** `assign` mang `looks` theo UUID màn. Máy chủ giữ trong cùng bản lưu Keychain (`NodeRegistryArchive`); không có Cảnh riêng thì JSON giống từng byte bản cũ.
- **Máy con báo hiểu kênh riêng** bằng tiêu đề `X-Node-Channels: 1` trên `GET /node/events` và `GET /node/scene`. Có tiêu đề: máy chủ gửi cảnh, phụ đề của đúng kênh từng màn. Không có (máy con bản cũ): máy chủ chỉ gửi kênh chung của mọi vai gốc, nên màn có Cảnh riêng chiếu vai gốc như trước. Máy chủ bản cũ bỏ qua tiêu đề và khoá lạ: máy con mới chiếu vai gốc.
- **`revision` theo kênh:** kênh chung giữ `revision` của vai gốc. Kênh riêng có bộ đếm riêng, chỉ tăng khi cảnh của kênh đó đổi (không tính `revision`); kênh mới (hay gán lại) bắt đầu sau số lớn nhất máy chủ từng cấp cho kênh riêng trong `epoch` đó, nên không bao giờ lùi. Báo cáo `applied` chỉ kể kênh chung (máy chủ so với `revision` của vai gốc).
- **Trần:** tối đa 4 kênh riêng khác nhau trên cả hệ thống (`NodeHub.maxPrivateChannels`). Gán kênh thứ năm bị từ chối (`NodeAssignmentChange.tooManyPrivateChannels`), không đổi gì; giao diện báo. Vai lưu cũ vượt trần thì máy chủ bỏ bớt Cảnh riêng (màn đó theo máy chủ).
- **Thứ tự lúc nối:** sau các `scene` của kênh chung (`program`, `broadcast`, `stage`) là `scene` của từng kênh riêng (theo vai gốc rồi mã Cảnh), rồi `captions` (kênh chung rồi từng kênh riêng của Đầu ra chính).
- **Phụ đề kính mờ trên kênh riêng:** gói `captions` có thêm `look` là của kênh riêng `program`+`look`: cùng chữ với gói chung, `placement` là vùng phụ đề của Cảnh riêng trên khung vẽ của nó; Cảnh riêng không có vùng phụ đề (hay vùng ẩn) thì vắng `placement` (không hiện). Gói chung đang ẩn hay `off` thì gói kênh riêng cũng vậy. Bỏ gói trùng theo kênh. Máy con chỉ áp gói cuối của mỗi kênh trong một khối byte; thu hồi hay máy chủ mở lại thì bỏ lớp phủ của mọi kênh.
- **Tên Cảnh (TM.8 PR 2):** `assign` gửi máy con hiểu kênh riêng kèm `lookNames` để cửa sổ máy con hiện "Cảnh: …". Tên của một Cảnh đang dùng đổi (sửa trong trình soạn) thì máy con đó nhận lại `assign` (vai không đổi). Máy bản cũ nhận `assign` đúng byte như trước.
- **Vai dựng hình trên máy con (TM.8 PR 2):** lõi dựng hình máy con có ba vai; kênh chung dựng ở vai của nó, kênh riêng mượn vai còn trống (`NodeChannelRoles`), nên một máy con có tối đa ba kênh khác nhau.
- **Cảnh đầu ra đã xoá:** máy chủ dựng cảnh của vai gốc cho kênh đó và báo cảnh báo nhẹ; không màn nào đen. Video khớp vị trí, nguồn vào chuyển tiếp đi theo vai gốc (cùng `playbackID`, cùng mã nguồn).

## `epoch` và `revision`

- `epoch` là UUID mới mỗi lần máy chủ khởi động, có trong `hello`, mọi `scene` và `resync`.
- `revision` là `RenderScene.revision` của Đầu ra đích đó, tăng khi cảnh đổi. Máy chủ chỉ gửi `scene` khi cảnh của đích khác cảnh đã gửi lần trước; cảnh luôn đầy đủ, không gửi phần chênh.
- Máy con (`NodeSceneGate`): `epoch` khác thì nhận và đếm `revision` lại; cùng `epoch` mà `revision` không lớn hơn cảnh đã nhận thì bỏ; không giải mã được thì giữ cảnh đang chiếu và đếm `incompatibleScenes`. Trường `incompatibleScenes` của báo cáo là số Đầu ra đích đang kẹt ở cảnh không đọc được lúc gửi báo cáo (về 0 khi đầu ra đó nhận được cảnh đọc được hoặc khi `epoch` đổi), không phải số đếm cộng dồn.
- Báo cáo mang `epoch` của các cảnh đã áp và `applied` (`revision` đang vẽ theo Đầu ra đích). Máy chủ tính `behind` = `revision` đã phát trừ `revision` đã áp, chỉ khi cùng `epoch`; khác `epoch` thì báo `epochMismatch`.

## Đồng hồ

Máy con gửi `POST /node/clock` với `t1` là đồng hồ đơn điệu của nó (giây). Máy chủ trả `t1` nguyên vẹn, `t2` giờ máy chủ lúc nhận xong yêu cầu và `t3` giờ máy chủ lúc trả (mili giây từ 1970, có phần lẻ). Máy con ghi `t4` lúc nhận trả lời rồi đưa `ClockSample(t1, t2, t3, t4)` vào `ClockEstimator`. Nhịp đo: 8 mẫu cách nhau 50 ms lúc mới nối, sau đó 2 giây một mẫu.

## Tìm máy chủ (Bonjour)

Máy chủ bật "Cho máy con nối vào" thì quảng bá dịch vụ `_trinhchieu-node._tcp` trên cổng của máy chủ web chung (8717, bận thì cổng kế), tên dịch vụ là tên máy. Bản ghi TXT (`NodeBonjour.txt`): `masterID` (UUID của máy chủ, giữ mãi theo máy), `name` (tên máy), `proto` (`NodeProtocolVersion.current`), và `term` (nhiệm kỳ, TM.11) khi lớn hơn 0. Máy con đọc bằng `NodeBonjour.parse`; TXT hỏng thì bỏ khoá đó. Tắt công tắc thì thôi quảng bá và đóng `/node/…` (`404`); máy con đang nối nhận `bye` và giữ hình cuối.

## Ghép máy con

1. Máy con hiện tên máy và mã 6 số lên chính màn đầu ra của nó, rồi gửi `POST /node/pair` kèm mã. Cùng `nodeID` gửi lại thì thay yêu cầu cũ.
2. Máy chủ hiện "Máy muốn ghép" ở Cài đặt › Máy con (tên, phiên bản, số giây còn lại; không hiện mã). Tối đa 8 yêu cầu chờ; đầy thì bỏ yêu cầu cũ nhất đã quá 30 giây, không có thì từ chối.
3. Người trực gõ mã thấy trên màn của máy con. So mã trong thời gian cố định. Sai 3 lần hoặc quá 5 phút thì yêu cầu bị huỷ, máy con nhận `410` và hiện mã mới. Người trực bấm Từ chối cũng thành `410`.
4. Đúng mã: máy chủ cấp mã thiết bị 32 byte ngẫu nhiên, mã hoá base64url không đệm (43 ký tự). Máy con hỏi `GET /node/pair/<requestID>` mỗi 2 giây và nhận mã đúng một lần, kèm `masterID` để tìm lại máy chủ bằng Bonjour khi địa chỉ đổi. Máy con đã ghép mà mất mã (cài lại) ghép lại thì nhận mã mới, giữ vai cũ.
5. Tối đa 8 máy con. Gỡ máy con: mã chết ngay, luồng nhận `revoked`.

Trường tuỳ chọn của `NodePairBody` (TM.6, tương thích ngược, không đổi `proto`): `displays` là các màn đang cắm vào máy con (như trong báo cáo, tối đa 8 mục). Máy chủ bản cũ bỏ qua trường lạ; máy con bản cũ không gửi thì máy chủ coi như chưa biết màn. Máy chủ ghi thêm địa chỉ máy gọi (đã lọc, bỏ tiền tố `::ffff:`, tối đa 64 ký tự) để thẻ "Máy muốn ghép" hiện "Hệ thống 1.0 · 192.168.1.34 · 2 màn"; khi duyệt, máy mới nhận ngay các màn đó để gán vai không cần chờ báo cáo đầu tiên.

Tên máy con bị bỏ ký tự điều khiển, cắt 64 ký tự; rỗng thì là "Máy con". Danh sách máy con đã ghép (kèm mã thiết bị) cất ở Keychain hai bên dạng `NodeRegistryArchive` (mục `node.paired`), không vào `.tccfg`, không ghi nhật ký; đọc khoan dung (hỏng là danh sách rỗng, mục hỏng bị bỏ).

## Hành vi phía máy con

Máy trạng thái `NodeClient` (TM.4) làm đúng các nhịp dưới đây; tầng ứng dụng chỉ thực hiện việc nó yêu cầu. Thử trọn vòng với máy chủ thật trong bộ nhớ bằng `node-replay` (`Packages/TrinhChieuCore/Sources/NodeReplay/`).

| Việc | Nhịp, ngưỡng |
| --- | --- |
| Mã ghép | 6 chữ số ngẫu nhiên; mã mới mỗi lần yêu cầu bị huỷ, hết hạn hay sai (`410`, `400`) |
| Hỏi kết quả ghép | `GET /node/pair/<requestID>` mỗi 2 giây |
| `409` khi ghép | `{"error":"version"}`: pha "khác phiên bản", thử lại sau 60 giây; `too-many-nodes`: thử lại sau 30 giây |
| `429`, `503` | Chờ theo `Retry-After` (trần 120 giây; thiếu thì 30 giây với `429`, 5 giây với `503`) |
| `401` ở bất kỳ đường nào có mã thiết bị | Xoá mã thiết bị, về ghép với mã mới |
| Nối lại luồng | 0,5, 1, 2, 4 giây rồi 5 giây mãi; đặt lại khi nhận `hello` (hay khi máy chủ nhận nối tiếp cùng `epoch`); máy chủ hiện lại qua Bonjour thì thử ngay |
| Im lặng | Không nghe gì (kể cả dòng giữ kết nối) quá 35 giây: đóng luồng, nối lại |
| Đồng hồ | `POST /node/clock` theo `ClockEstimator.nextSampleDelay()` (8 mẫu cách 50 ms rồi 2 giây); `epoch` mới thì đo lại từ đầu |
| Báo cáo | `POST /node/report` mỗi 2 giây khi đang nối, và ngay khi cảnh vừa áp, media thiếu, phông thiếu hay màn đổi, nhưng không quá 4 lần mỗi giây |
| `manifest` | `version` khác bản đang có thì lấy `GET /node/manifest` |
| Nhiều cảnh dồn trong một khối byte (vừa nối lại) | Chỉ áp cảnh mới nhất của mỗi Đầu ra đích |
| Nhiều `captions` dồn trong một khối byte (máy con chậm) | Chỉ áp gói cuối (TM.10) |
| Nhiều `audio` dồn trong một khối byte | Chỉ áp bản cuối (TM.13) |
| Nhiều `programAudio` dồn trong một khối byte | Chỉ áp bản cuối (TM.15) |
| `revoked`, `bye`, đứt mạng, máy chủ mở lại | Không bao giờ xoá màn: cảnh đang vẽ giữ nguyên |
| Trần | Thân trả lời và một sự kiện luồng 4 MB; 16 yêu cầu đang chờ (đầy thì bỏ yêu cầu đồng hồ, báo cáo trước) |

Tầng ứng dụng (TM.6, `App/TrinhChieu/NodeMode`): Bonjour bằng `NWBrowser` kèm TXT, hỏi địa chỉ thật bằng một kết nối thử (ưu tiên IPv4); địa chỉ tay nhập ở cửa sổ máy con, khối "Nhập địa chỉ máy chủ…" (`NodeModeSettings.masterAddress`, `host:port`, mặc định cổng 8717; cài đặt cũ lấy khoá `UserDefaults` `TCNodeMasterAddress` làm giá trị đầu) khi mạng chặn Bonjour. Bấm Nối thì máy con thử `GET /node/pair/<UUID ngẫu nhiên>` (`NodeManualAddress.probe`): máy chủ đang cho máy con nối vào trả `410` (không tạo yêu cầu ghép, không tốn lượt `POST /node/pair`); mã khác hay không trả lời là "Không nối được máy chủ ở địa chỉ này." Yêu cầu thường hạn 10 giây, luồng SSE hạn 45 giây giữa hai gói. Mã thiết bị và `masterID` cất ở Keychain mục `TrinhChieu.nodeClient` (khác mục của máy chủ). Tải media: `NodeMediaSyncer` tải từng tệp theo kế hoạch, nối tiếp bằng `Range: bytes=<n>-` và `If-Range: "<etag>"`; nhận `200` khi đang nối tiếp thì bỏ phần dở, tải lại từ 0; `503` chờ `Retry-After` (trần 120 giây); lỗi mạng chờ theo nhịp nối lại. Máy chủ gửi `bye` (thoát có chủ ý): máy con giữ khung cuối như khi đứt mạng, trừ khi `config` đặt `onMasterExit: black` thì mọi đầu ra về đen (cả bản xem trước). Đứt mạng hay máy chủ sập (không có `bye`) thì luôn giữ hình cuối. Máy con rời máy chủ ("Rời máy chủ này…", TM.7) gửi `POST /node/leave` kèm mã thiết bị (không chờ kết quả) rồi xoá mã của mình; máy chủ gỡ máy đó ngay.

Luồng SSE của máy con có trần 16 MB byte đã nhận mà chưa xử lý (`NodeStreamBacklog`, TM.7): vượt thì đóng luồng và nối lại theo `NodeReconnectPolicy` (có `Last-Event-ID`, không mất cảnh).

### Phụ đề lớp hiệu ứng (TM.10)

Máy chủ đưa gói `captions` vào `NodeHub` qua hộp thư giữ bản mới nhất (hub bận thì gói giữa bị gộp), mỗi lần vẽ lại lớp hiệu ứng (`InterpretationController.refreshOverlay`) và mỗi lần bỏ lớp phủ. Máy chủ không cho máy con nối vào thì không làm gì. Máy con giữ một `CaptionOverlay` (cùng mã với máy chủ) và vẽ lên `RenderEngine.overlayHosts(for: .program)`: cửa sổ đầu ra vai Đầu ra chính và ô xem trước trong cửa sổ máy con. Bỏ lớp phủ khi: gói `off`, `bye`, bị thu hồi, rời máy chủ, không còn màn vai Đầu ra chính (màn đổi vai thì lớp của màn đó tự gỡ), máy chủ mở lại (`hello` có `epoch` mới). Mất máy chủ (pha rời `online`, hay luồng im quá 20 giây) thì phụ đề đang hiện bỏ sau 10 giây (`NodeCaptionExpiry`); hình nền vẫn giữ khung cuối. Nhận `resync` thì lấy lại phụ đề trong thân `GET /node/scene`.

### Chuyển tiếp Nguồn vào (TM.9)

Ô Zoom, Sân khấu Zoom, camera, chụp cửa sổ (mục `.input` của cảnh) chỉ có ở máy chủ. Máy chủ nén H.264 từng nguồn đang nằm trong cảnh của ít nhất một máy con đang nối (theo vai được gán), máy con giải nén thành Nguồn vào **cùng mã** rồi vẽ như nguồn tại chỗ (cắt, vùng nguồn, bo góc, Sân khấu y như máy chủ). Đặc tả: `plans/giai-doan-2b/TM.9-chuyen-tiep-nguon-vao.md`.

- **Ngân sách** (`NodeInputBudget`): mỗi nguồn tối đa 1280×720 (giữ tỉ lệ, không phóng to, số chẵn), 30 khung/giây, H.264 High tự chọn mức, thời gian thực, không khung B, khung khoá mỗi 2 giây và ngay khi có kết nối mới hay một máy con vừa bị bỏ khung; 4 Mb/s (Sân khấu Zoom `zoom-stage` 6 Mb/s). Tối đa 4 nguồn (`NodeInputPlanner`: diện tích thấy được lớn nhất trên cảnh trước, nguồn đang chọn được cộng 10% khi so để không đổi qua lại); nguồn bị bỏ thì máy con giữ khung cuối của lớp, máy chủ báo cảnh báo nhẹ. Vòng dựng hình của máy chủ rớt khung thì hạ 15 khung/giây, 5 giây liền không rớt thì về 30 (`NodeInputRateGovernor`). Chỉ bộ nén phần cứng; không có hay lỗi thì tắt chuyển tiếp nguồn đó, không rơi về nén phần mềm. Không máy con nào mở luồng nguồn nào thì không nén gì. Công tắc "Zoom và camera trên máy con" ở Cài đặt › Máy con (`NodeHostSettings.relayInputs`, mặc định bật; cài đặt cũ chưa có trường thì lấy khoá `UserDefaults` `TCNodeRelayInputs` cũ làm giá trị đầu) tắt cả việc chuyển tiếp.
- **Bản ghi** (số nguyên big-endian; `NodeInputRecord`, `NodeInputRecordWriter`, `NodeInputRecordParser`): `type` (1 byte) · `flags` (1 byte, bit 0 = khung khoá) · `pts` (8 byte, mili giây theo đồng hồ máy chủ) · `length` (4 byte) · `payload`.
  - `type 1` cấu hình (`NodeInputConfig`): rộng (2 byte), cao (2 byte), số bộ tham số (1 byte, 1 đến 8), rồi từng bộ (SPS trước, PPS sau) dạng độ dài 2 byte + dữ liệu. Luôn đứng trước khung khoá đầu tiên của kết nối và mỗi khi cỡ hình đổi.
  - `type 2` khung: một đơn vị truy cập AVCC (mỗi NAL có tiền tố độ dài 4 byte; máy chủ đổi tiền tố 1, 2 byte về 4, `NodeH264`).
  - `type 3` nhịp: không thân, mỗi 2 giây khi nguồn đứng hình.
  - `type 5` cấu hình HEVC (TM.17), chỉ trong luồng `?profile=far`: thân như `type 1` với đúng ba bộ VPS, SPS, PPS; cỡ 16 đến 4096. Khung HEVC vẫn là `type 2`.
  - Loại lạ: bỏ qua theo `length`. `length` quá 4 MB (kể cả loại lạ): luồng hỏng, máy con đóng và nối lại.

```text
GET /node/input/zoom-1   Authorization: Bearer <mã>
200  Content-Type: application/x-trinhchieu-input
02 01 00 00 01 8F 0D 2A 3B 10 00 00 00 02 09 08    (khung khoá, pts 1713912822544, 2 byte thân)
```

- **Máy chủ** (`NodeInputFanout`, tầng ứng dụng `NodeInputRelay`): mỗi kết nối một hàng chờ riêng (`NodeInputOutbox`, `NodeInputBacklog`): **chậm thì bỏ khung**, hàng quá 1 giây dữ liệu hay 2 MB thì bỏ hết khung tới khung khoá kế (giữ cấu hình mới nhất) và xin bộ nén ra khung khoá ngay; máy con chậm không làm chậm bộ nén hay máy con khác. Kết nối mới nhận ngay cấu hình đã có rồi chờ khung khoá. Cùng máy con mở lại cùng nguồn thì kết nối cũ đóng. Hãm khi LIVE của tải media không áp cho luồng này. Lỗi bộ nén, nguồn biến mất: đóng phiên nén của nguồn đó, gỡ khỏi `inputs` (kết nối của nó đóng); bộ nén lỗi thì thử lại sau 30 giây, nguồn có lại thì tự mở lại. Tắt hẳn việc chuyển tiếp bằng công tắc "Zoom và camera trên máy con" (mặc định bật). Không ảnh hưởng đầu ra của máy chủ.
- **Máy con** (`NodeInputSubscriptions`, tầng ứng dụng `NodeInputReceiver`): chỉ mở đường cho nguồn vừa có trong cảnh đang chiếu (`NodeSceneGate.sceneInputs`) vừa có trong `inputs`; cảnh hết dùng nguồn thì đóng sau 5 giây; nguồn rời `inputs` thì đóng ngay. Đứt luồng: giữ khung cuối, nối lại theo `NodeReconnectPolicy`; quá 10 giây không có khung và nhịp, hay giải nén lỗi 3 khung liền (`NodeInputStreamHealth`), thì đóng và mở lại (chờ khung khoá mới). Nguồn đang có hình không còn tính trong `unsupportedInputs` của báo cáo. Chưa có khung thì mục `input` bị bỏ qua như trước (lớp dưới lộ ra, không tô đen). Tách nền (`InputRef.cutout`): máy con chưa có mặt nạ, vẽ nguyên khung. Tiếng của Zoom và camera không sang máy con.
- **Máy con bản cũ** bỏ qua sự kiện `inputs`, không mở đường mới: như trước TM.9. **Máy chủ bản cũ** không gửi `inputs` nên máy con không mở đường nào.

### Camera máy con (TM.12)

Camera cắm ở máy con (webcam, máy quay qua USB hay card thu) được nén H.264 ở máy con và gửi về máy chủ, rồi hiện ở máy chủ như một Nguồn vào kiểu Camera máy con (`InputSource.Kind.nodeCamera`, mã `camera-node-<8 ký tự đầu của mã máy con>-<key>`, tiền tố `camera-` nên được coi là camera: Tách nền, chỉnh hình, "Luôn sẵn sàng", Camera chính đi như camera tại chỗ). Trễ thêm ước khoảng 0,1 đến 0,2 giây so với camera cắm thẳng máy chủ. Đặc tả: `plans/giai-doan-2b/TM.12-camera-cua-may-con.md`.

- **Báo cáo** (`NodeReport`, khoá tuỳ chọn): `cameraShare` (`off`, `denied`: macOS chưa cho quyền Camera, `on`) và `cameras` (chỉ khi `on`): `[{"formats":[[1280,720],[1920,1080]],"key":"3f9a0c","name":"FaceTime HD"}]`. `key` là chuỗi `[a-z0-9]` 1 đến 32 ký tự (máy con băm định danh thiết bị, không gửi định danh thật); `name` làm sạch như tên Nguồn vào; `formats` tối đa 16 cỡ trong 16 đến 4096, trùng bị bỏ; tối đa 8 camera, mục hỏng bị bỏ riêng; `cameraShare` lạ thì coi như không có. Máy con bản cũ không gửi hai khoá này: báo cáo giữ nguyên byte cũ.
- **Ngân sách** (`NodeUplinkBudget`): tối đa 2 camera máy con gửi cùng lúc trên cả hệ thống; mỗi camera tối đa 1280×720 (định dạng gần 720p nhất, giữ tỉ lệ, số chẵn), 30 khung/giây, 6 Mb/s, khung khoá mỗi 2 giây. Chọn camera nào (`NodeUplinkPlanner`): đang lên cảnh trước, rồi "Luôn sẵn sàng", rồi xem thử; camera đang gửi không bị một camera ngang hạng mới chiếm chỗ. Camera bị giữ lại có lý do: `overBudget`, `nodeOffline`, `shareOff`, `denied`, `cameraMissing` (máy chủ cảnh báo nhẹ, lớp giữ khung cuối hay chưa có hình).
- **Đường gửi** (máy con mở, máy chủ đọc):

```text
POST /node/uplink/camera-node-cccccccc-3f9a0c   Authorization: Bearer <mã>
Connection: Upgrade   Upgrade: trinhchieu-input   Content-Length: 0
101 Switching Protocols   Connection: Upgrade   Upgrade: trinhchieu-input
(máy con → máy chủ) bản ghi TM.9: cấu hình, khung, nhịp
(máy chủ → máy con) 4B   (lệnh một byte K: xin khung khoá ngay)
```

  Máy chủ ghi `K` ngay sau `101`, sau khi giải nén báo lỗi, và khi cần khung khoá; byte lạ máy con bỏ qua. Phía máy chủ (`NodeUplinkReceiverState`, `NodeUplinkIntake`): bản ghi hỏng, cấu hình hỏng, giải nén lỗi 3 khung liền, im quá 10 giây (`NodeInputStreamHealth`) thì đóng kết nối, giữ khung cuối; máy con nối lại. Một nguồn chỉ một kết nối gửi: kết nối thứ hai bị `409`, trừ khi kết nối cũ đã im quá 3 giây (thì kết nối mới thay). Nguồn rời `uplinks` thì máy chủ đóng kết nối của nó.
- **Máy con** (`NodeUplinkSenderState`): mở camera và kết nối cho mỗi mục `uplinks` có trong danh sách camera tại chỗ; mục rời `uplinks` thì đóng ngay, camera tắt (đèn camera tắt). Đứt kết nối: nối lại theo `NodeReconnectPolicy` (0,5, 1, 2, 4, 5 giây); `503` chờ `Retry-After`; bộ nén lỗi thử lại sau 30 giây. Hàng chờ gửi dùng `NodeInputOutbox` của TM.9 (chậm thì bỏ tới khung khoá). Mất máy chủ quá 10 giây, bị gỡ hay máy chủ mở lại (`epoch` mới) thì `NodeClient` ra `uplinks` rỗng: thôi gửi, tắt camera.
- **Bản cũ:** máy con bản cũ bỏ sự kiện `uplinks`, không báo `cameras`: máy chủ không có Camera máy con nào. Máy chủ bản cũ không gửi `uplinks`, trả `404` cho đường gửi. Không tăng `proto`.

### Nhạc nền (TM.13)

Đặc tả: `plans/giai-doan-2b/TM.13-nhac-nen-tren-may-con.md`. Máy con tự phát tệp nhạc đã chép, khớp vị trí với máy chủ; không truyền tiếng qua mạng.

- **Máy chủ** (`NodeAudioForwarder` ở lõi, `NodeBridge.audioSink(wrapping:)`): `ShowController` giao lớp Âm thanh cho bộ chuyển tiếp; bộ phát thật nhận trước, rồi cùng trạng thái vào hộp thư giữ bản mới nhất tới `NodeHub.setAudio`. Tập dượt: máy con nhận bản dừng, hết Tập dượt nhận lại bản thật (không mờ chéo). Nhịp 1 giây của `NodeBridge` gọi `NodeHub.resendAudio` mỗi 10 giây. Danh sách cần có: nhạc đang phát đứng đầu nhóm `onAir`; nhạc của mục chương trình (tự phát hay không) theo nhóm của mục (`next` cho mục kế tiếp); hàng chờ nhạc vào nhóm `rest`.
- **Máy con** (`NodeModeController`, `AudioLayerPlayer` riêng, loa mặc định): chỉ phát khi `config.audio` bật (`NodeAudioSync.shouldPlay`); tắt là dừng ngay, bật là phát ở đúng vị trí. Mốc đổi sang giờ máy con bằng `ClockEstimator` (`NodeAudioSync.localState`; chưa đo được đồng hồ thì coi hai đồng hồ như nhau). Cùng bản gửi lại thì so vị trí thật với vị trí mong đợi (`NodeAudioSync.correction`): lệch từ 0,15 giây thì tua thẳng, không chỉnh tốc độ; bản mới mở thì so thêm một lần sau 2 giây. Tệp chưa chép xong: lớp Âm thanh im, phát ngay khi tệp về. Tệp hỏng: cách ly như video hỏng (`NodeMediaSyncer.quarantine`, tải lại một lần mỗi `etag`). Hết bản: máy chủ quyết định bản kế; chỉ khi mất máy chủ mà bản đang lặp thì máy con tự lặp lại.
- **Mất máy chủ** (đứt mạng, sập): nhạc chạy tiếp; `NodeClient` không ra việc gì, kể cả khi máy chủ mở lại (`epoch` mới): máy chủ gửi bản thật trong lời chào. `bye`: mờ dần 1 giây rồi dừng. Bị gỡ, `401`: `NodeClient` ra bản dừng; về ghép, rời máy chủ: dừng.
- **Bản cũ:** máy con bản cũ bỏ sự kiện `audio` (không phát nhạc nền như trước); máy chủ bản cũ không gửi. Không tăng `proto`.
- **Giới hạn:** hai máy lệch vài chục mili giây, phòng nghe được nhau sẽ vọng; vì vậy "Tiếng trên máy con" vẫn mặc định tắt.

### Tiếng chương trình (TM.15)

Máy chủ lấy tiếng chung của buổi nhóm (đường ra của bàn trộn hay card tiếng), nén AAC-LC 48 kHz stereo 256 kb/s một lần, phát cho mọi máy con đang chọn nhận. Lõi: `NodeProgramAudio.swift` (gói tin, bản ghi), `NodeProgramAudioFanout.swift` (hàng chờ, phát), `NodeProgramAudioPlayback.swift` (mốc, quyết định phát, máy trạng thái đường). Phần thuần của PR 2: `NodeProgramAudioHost.swift` (vòng đệm thu, giờ của mẫu), `NodeProgramAudioRenderer.swift` (dựng tiếng ở máy con). Thu, nén, giải mã, phát ra loa ở `App/TrinhChieu/Nodes/NodeProgramAudioSender.swift` và `App/TrinhChieu/NodeMode/NodeProgramAudioPlayer.swift`.

- **Bản ghi:** đúng phần đầu 14 byte của TM.9 (loại, cờ, `pts` mili giây giờ máy chủ, độ dài), số big-endian, loại lạ bị bỏ qua, thân quá 64 KB là luồng hỏng (đóng, nối lại).

| Loại | Thân |
| --- | --- |
| `1` cấu hình | `version` (1 byte, = 1) · `sampleRate` (4) · `channels` (1) · `frameSamples` (2) · `codecDelaySamples` (2) · độ dài (2) + AudioSpecificConfig. Đứng đầu luồng và mỗi khi bộ nén mở lại (`sampleIndex` đếm lại từ đầu). Cấu hình hỏng hay phiên bản lạ là luồng hỏng |
| `2` khung | `sampleIndex` (8 byte, mẫu đầu của khung, đếm từ lúc bộ nén mở) + một gói AAC thô. `pts` là giờ máy chủ lúc mẫu đầu được thu |
| `3` nhịp | Không thân, mỗi 2 giây khi không có khung |
| `4` đứt quãng | Không thân: máy chủ vừa bỏ khung hay bộ thu chạy lại; máy con xoá đệm, neo lại mốc |

- **Hàng chờ** mỗi kết nối: quá 1,5 giây tiếng hay 256 KB thì bỏ sạch, giữ cấu hình, chèn `đứt quãng`, gửi tiếp từ khung mới nhất; máy con chậm không làm trễ máy khác.
- **Mốc phát:** giờ thu của mẫu 0 là trung vị 32 khung gần nhất của `pts − sampleIndex / sampleRate`; mẫu ra loa lúc giờ thu + `delayMs` − trễ bộ nén, đổi sang giờ máy con bằng `ClockEstimator`. Dưới 4 mẫu đo đồng hồ thì tạm theo giờ nhận khung đầu + `delayMs`, có đồng hồ thì neo lại một lần.
- **Quyết định phát** (`NodeProgramAudioPlanner`): lệch dưới 5 ms phát thường; 5 đến 80 ms chỉnh tốc độ tối đa ±0,5% tới khi dưới 2 ms; quá 80 ms hay gặp `đứt quãng` thì neo lại, mờ 20 ms; hết đệm thì mờ rồi im, có lại thì phát đúng vị trí. Khung tới muộn bị bỏ và đếm.
- **Đường nối** (`NodeProgramAudioSubscription`): đóng ngay khi công tắc tắt, máy con đổi chế độ hay mất luồng sự kiện; lỗi thì nối lại theo `NodeReconnectPolicy` (tôn trọng `Retry-After`); mở quá 8 giây hay im quá 6 giây là đứt.
- **Thiết bị thu rút ra (PR 2):** `programAudio` giữ `on: true`, đường vẫn mở và chỉ có nhịp mỗi 2 giây; có tiếng lại thì tới bản ghi cấu hình mới (`sampleIndex` về 0). Khối thu bị mất hay giờ máy chủ nhảy quá 50 ms cũng ra cấu hình mới.
- **Chọn một nguồn:** ở chế độ `program` máy con không tự phát tiếng video và nhạc nền (`NodeAudioSync.shouldPlay`), vì tiếng đó đã có trong tiếng chương trình.
- **Báo cáo:** khoá tuỳ chọn `programAudio` của `NodeReport`, ví dụ `{"bufferMs":150,"state":"playing","underruns":0}`; `state` là `playing`, `silent`, `off`, `noDevice`; hỏng thì chỉ bỏ khoá này. Máy con ở chế độ `program` không `playing` 15 giây liền khi máy chủ đang gửi thì máy chủ cảnh báo "không nhận được tiếng chương trình".
- **Mất máy chủ, máy chủ mở lại, bị gỡ:** luồng đứt thì im; `NodeClient` ra việc `.programAudio(nil)` khi `epoch` đổi, `revoked`, `401`.
- **Giới hạn:** trễ mặc định 200 ms so với tiếng thật nên máy con cùng phòng với loa chính sẽ nghe vọng; dùng cho phòng khác.

### Khớp vị trí video (TM.7)

Máy con tự phát video từ tệp đã chép; vị trí đích là vị trí thật của máy chủ (mốc `videoClock` cùng `playbackID`, cùng `seekID`, không quá 10 giây, cộng thời gian trôi theo giờ máy chủ ước bằng `ClockEstimator`). Chưa có mốc thì dùng `VideoRef.seek` rồi `startedAt`. Lặp thì quấn theo độ dài; không lặp mà còn dưới 0,25 giây thì thôi chỉnh. Chưa đo được đồng hồ thì không chỉnh. Tạm dừng thì bộ phát tự đứng ở `pausedAt`.

`VideoSyncController` (thuần, mỗi `playbackID` một bộ, nhịp 250 ms ngoài vòng dựng hình): lệch quá 40 ms thì chỉnh tốc độ tỉ lệ với độ lệch (bước 0,002, trong ±5%) tới khi dưới 10 ms rồi về tốc độ 1; lệch quá 500 ms ở 2 lần đo liên tiếp thì tua tới đích cộng bù trễ tua học được (trần 1 giây); sau tua phải chờ 2 giây mới tua lại, vẫn lệch thì khoảng chờ gấp đôi tới 30 giây (không tua liên tục), trong lúc chờ vẫn chỉnh tốc độ. Máy chủ không đổi hành vi.

Tệp media máy con không giải mã được (bộ phát báo hỏng): máy con cách ly tệp đó (`NodeMediaStore.quarantine`, tải lại một lần mỗi `etag`), lớp đó được thay như thiếu media, đầu ra giữ khung cuối của lớp khác. Báo cáo ghi số tệp hỏng ở `media.brokenCount`.

### Đổi đồng khung (TM.7b)

Cài đặt › Máy con, công tắc chung "Đổi đồng khung" (mặc định tắt; đặc tả `plans/giai-doan-2b/TM.7b-doi-dong-khung.md`). Tắt, hoặc bật mà không có máy con nào đang nối: cảnh không có `applyAt`, mọi máy áp ngay như trước.

- **Máy chủ** (`NodeHostFrameSync`): mỗi cảnh giao cho đầu ra được hẹn `applyAt = bây giờ + 100 ms` (`NodeFrameSync.delay`); mốc không bao giờ lùi so với mốc trước (trừ khi mốc trước xa quá 0,5 giây vì giờ máy bị chỉnh). Cảnh gửi máy con ngay kèm mốc (`NodeHub.publish(_:now:applyAt:)`, `publish(lookScenes:now:applyAt:)`); máy chủ tự hoãn đưa cảnh vào đầu ra của chính nó tới đúng mốc. Bản xem trước, lớp phụ đề kính mờ và mốc vị trí video không hoãn.
- **Máy con** (`NodeApplySchedule`, sau `NodeSceneGate`): đổi `applyAt` sang đồng hồ đơn điệu bằng `ClockEstimator`, giữ cảnh tới mốc rồi mới vẽ. Áp ngay khi: không có `applyAt`, đồng hồ chưa đủ 4 mẫu, mốc đã qua (cảnh tới trễ, nối lại nhận dồn), mốc xa hơn 0,5 giây (`NodeFrameSync.maxLead`). Mỗi kênh giữ nhiều nhất một cảnh; cảnh tới sau luôn thắng (áp ngay thì bỏ cảnh đang giữ; có mốc thì thay cảnh đang giữ và lấy mốc sớm hơn trong hai mốc, nên cảnh đổi liên tục nhanh hơn 100 ms vẫn lên màn ít nhất mỗi 100 ms; máy chủ giữ cùng luật), nên thứ tự không bao giờ đảo. `resync`, `revoked`, mất máy chủ, đổi `epoch`: cảnh đang giữ áp ngay (vứt đi thì `GET /node/scene` trả cùng `revision`, cổng bỏ, màn kẹt trang cũ). Kênh bị gỡ khỏi `assign` thì bỏ cảnh đang giữ của nó. Báo cáo `applied` chỉ tính cảnh đã thật sự vẽ.
- **Tương thích ngược:** không tăng `proto`. Máy con bản cũ bỏ qua `applyAt` và áp ngay khi nhận (sớm hơn màn máy chủ khoảng 100 ms, chấp nhận). Máy chủ bản cũ không gửi `applyAt`.

### Đường xa: máy con nối qua VPN (TM.14)

Đặc tả: `plans/giai-doan-2b/TM.14-noi-qua-vpn.md`. Máy chủ khai tối đa 4 dải địa chỉ VPN (`RemoteAccess`, `RemoteRange` ở `ControlWeb`; IPv4 `/16` đến `/32`, IPv6 `/48` đến `/128`). Mặc định tắt: tắt hay chưa khai dải nào thì mọi thứ như trước. Lõi ở PR 1, ứng dụng ở PR 2; công tắc trên giao diện ở PR 3, trước đó thử bằng khoá `TCNodeRemoteRanges` (`docs/huong-dan-phong-nhom-phu.md`).

- **Ai là đường xa:** `PeerPolicy.origin(_:access:)` trả `local`, `remote` hay `outside`. Dải VPN đang bật thắng luật mạng nội bộ, kể cả dải riêng như `10.8.0.0/24`. Địa chỉ của chính máy (`127.0.0.0/8`, `::1`) và địa chỉ tự cấp (`169.254.0.0/16`, `fe80::/10`) không bao giờ là `remote`.
- **Lối được mở:** máy `remote` chỉ vào được `/node/…`, và vẫn cần mã thiết bị như máy nội bộ (trừ ghép máy). Trang phụ đề, remote web, Bộ điều khiển trả `403` thân rỗng. Máy con chưa bật thì kết nối đóng ngay. Máy `outside` bị đóng ngay, không trả gì. OSC từ dải VPN đang bật bị bỏ.
- **Trần kết nối:** 12 kết nối chưa xác thực mỗi địa chỉ (quá thì đóng ngay), rồi 12 kết nối mỗi máy con sau khi xác thực (quá thì kết nối mới nhận `503 {"error":"busy"}` kèm `Retry-After: 5`). Máy nội bộ giữ trần cũ.
- **Tắt hay đổi dải:** máy chủ đóng ngay mọi kết nối không còn thuộc dải nào đang mở, không gửi `revoked`: máy con giữ hình cuối và tự nối lại khi được mở lại, không ghép lại.
- **Máy chủ báo máy con:** `config` có `"link":"far"`, gửi lúc nối mới và mỗi khi đường đổi (máy con về mạng nội bộ thì `config` không còn khoá này). Máy chưa từng ở đường xa nhận đúng từng byte như trước.
- **Máy con báo máy chủ:** khi `link` là `far`, `NodeReport` thêm khoá `link`, ví dụ `{"jitter":0.01,"lossPercent":0,"lostInRow":0,"lostRecent":0,"roundTrip":0.04,"stalls":0}`: khứ hồi (trung vị 16 lượt đo đồng hồ, giây), dao động (trung bình chênh giữa hai lượt liền nhau, giây), phần trăm và số lượt không trả lời trong 2 giây (60 lượt gần nhất; `lostRecent`), số lượt mất liền nhau tính tới lượt mới nhất (`lostInRow`), số lần luồng hình hay tiếng đứng quá 500 ms trong 60 giây. Vắng là chưa đo; số không hữu hạn về 0.
- **Xếp hạng đường** (`NodeLinkGrading`): yếu khi khứ hồi quá 250 ms, dao động quá 60 ms, mất từ 3 lượt trong 60 lượt gần nhất hay 2 lượt liền nhau, đứng từ 3 lần (một lượt mất đơn lẻ không bao giờ làm đường thành yếu); tốt lại sau 20 giây liền không còn dấu hiệu nào. Yếu sinh cảnh báo nhẹ `NodeWarning.linkWeak`.

| Ngưỡng | Nội bộ | Đường xa |
| --- | --- | --- |
| Chậm (chấm vàng) | 3 giây | 5 giây |
| Mất liên lạc (chấm đỏ) | 10 giây | 15 giây |
| Hạn yêu cầu ngắn của máy con (`NodeClient.requestTimeout`) | 5 giây | 8 giây |
| Im lặng thì nối lại, nhịp nối lại | 35 giây; 0,5, 1, 2, 4, 5 giây | như nội bộ |
| Chép media khi không chiếu | 3 lượt | 1 lượt, mặc định 16 Mb/s (4, 8, 16, 32 hay không giới hạn) |
| Chép media khi LIVE | 1 lượt, 8 MB/giây | 1 lượt, 250 KB/giây; đường yếu thì dừng |

Bộ hãm chép media tính riêng từng máy con đường xa (`NodeFarMediaThrottle`), không chung với máy nội bộ.

### Mốc phát chung (TM.16)

Việc xảy ra ở máy chủ lúc T thì lên màn và ra loa của máy con lúc T + D, D là "Độ trễ phát" của máy con đó (`NodePlayout`, đặc tả `plans/giai-doan-2b/TM.16-moc-phat-chung.md`). Mạng nội bộ: D = 0, không có sự kiện `playout`, mọi hành vi như trước. Đường xa: 500 đến 3000 ms, mặc định 1000, để dao động mạng không làm hình giật và hình, tiếng, phụ đề đi cùng nhau.

- **Máy chủ:** `NodeHub.setPlayout(_:for:)` theo từng máy con, chỉ có hiệu lực khi máy nối bằng đường xa. `NodePlayoutAdvisor` đề nghị D theo khứ hồi và dao động; đang LIVE thì chỉ tăng, mỗi lần tối đa 500 ms, cách nhau ít nhất 30 giây. `programAudio` gửi máy có độ trễ mang `delayMs` bằng D. "Đổi đồng khung" chỉ hoãn đầu ra máy chủ khi có máy con mạng nội bộ đang nối. Máy chủ xét lại mỗi 5 giây và lưu mức theo từng máy con, lần mở sau gửi ngay lúc nối.
- **Cảnh:** mốc là `applyAt`, không có thì `sentAt`, cộng D. Mỗi kênh một hàng có thứ tự, tối đa 64 cảnh, mỗi cảnh lên đúng mốc của nó. Tới muộn hơn mốc hay đồng hồ chưa đủ 4 mẫu thì áp ngay.
- **Phụ đề, nhạc nền** không mang giờ máy chủ nên lấy lúc nhận trừ nửa khứ hồi. Vị trí nhạc nền và video tính lùi D.
- **Nguồn vào:** khung còn nén chờ tới `pts` + D (trần 3,5 giây hoặc 120 khung), giải nén sớm 80 ms. Muộn dưới 100 ms thì trình ngay, muộn hơn thì chỉ giải nén để giữ chuỗi khung. Khoá tuỳ chọn `offsetMs` của một mục `inputs` (−1000 đến 1000, vắng là 0) cộng vào `pts` của nguồn đó. Máy con mở luồng ngay khi nhận cảnh còn đang chờ mốc; nguồn rời `inputs` thì giữ luồng thêm D giây để trình nốt. Bỏ hàng chờ (`resync`, `bye`, ngủ dậy) thì mở lại luồng để có khung khoá.
- **Đổi D:** chênh tới 300 ms thì trượt 5 ms mỗi giây, lớn hơn thì nhảy; tối đa một lần mỗi 2 giây.
- **Mất máy chủ:** phần đã nhận chạy nốt đúng mốc rồi mới giữ hình cuối. `resync`, `bye`, bị gỡ, máy chủ mở lại, máy ngủ dậy (quá 5 giây không chạy): bản mới nhất lên ngay. Máy chủ mở lại thì D về 0 tới khi nhận `playout` mới.
- **Vào ngay, không chờ D:** Ảnh thử, danh sách nguồn, tuỳ chọn, `uplinks`, công tắc `programAudio`, Danh sách cần có.
- **Độ chính xác:** lệch mốc bằng sai số ước lượng đồng hồ, không quá nửa độ dao động một chiều của đường truyền.
- **Tương thích ngược:** không tăng `proto`. Máy con bản cũ bỏ sự kiện `playout` và phát ngay (riêng tiếng chương trình vẫn trễ theo `delayMs`).

### Trang chờ và nhật ký phòng phụ (TM.18)

Chỉ cho máy con đường xa. Máy con mạng nội bộ không nhận khoá mới, không gửi trường mới và vẽ đúng như trước.

- **`config.holding`:** `mediaID` là ảnh hay video máy chủ chọn, `afterSeconds` là số giây mất liên lạc trước khi hiện (kẹp 10 đến 120, vắng là 30, 0 là không bao giờ). Vắng cả khoá `holding`: máy con đường xa dùng **ảnh cấp sẵn sau 30 giây**, máy con mạng nội bộ không bao giờ hiện. Thiếu `mediaID` hay mã hỏng thì dùng ảnh cấp sẵn: nền tối, dòng "Đang nối lại với hội trường chính", máy con tự vẽ nên không cần chép tệp. Tệp đứng đầu nhóm ưu tiên cao nhất của Danh sách cần có để luôn có sẵn trên đĩa. Danh sách này chung cho mọi máy con nên máy nội bộ cũng chép tệp đó.
- **Khi đứt đường:** chạy nốt phần đã nhận (tới D), giữ khung cuối, đủ `afterSeconds` thì hiện Trang chờ (ảnh, hoặc video lặp không tiếng). Chưa chọn tệp, tệp chưa có trên đĩa hay hỏng thì hiện ảnh cấp sẵn, không bao giờ đen. `afterSeconds` bằng 0 thì giữ khung cuối. Máy chủ chủ động gửi `bye` thì theo `onMasterExit`, không hiện Trang chờ.
- **Nối lại:** cảnh đầu tiên áp ngay, không chờ D; các cảnh sau theo D. Nối lại 1 giây mà chưa có cảnh mới thì vẽ lại cảnh đang giữ. Máy con đã từng thấy nhiệm kỳ (TM.11) thì tính từ `hello` đạt nhiệm kỳ, hay từ sự kiện hoặc dòng giữ kết nối đầu tiên khi nối tiếp; máy chủ nhiệm kỳ thấp trả lời thì vẫn giữ Trang chờ.
- **Trường thêm của báo cáo** (đều tuỳ chọn, chỉ máy đường xa gửi): `awake` (giữ được máy thức), `holding` (đang hiện Trang chờ, giữ `true` thêm 3 giây sau khi thoát để máy chủ kịp thấy), `presenting` (`video` chiều cao nguồn chính, `lateFrames`, `audio` là `playing`, `waiting` hay `off`). Vắng thì máy chủ coi là "Chưa có số liệu", không phải lỗi.
- **Tương thích ngược:** không tăng `proto`; máy con bản cũ bỏ `holding` và giữ khung cuối.
- **Nhật ký:** `NodeServiceJournal` so hai ảnh chụp tình trạng liên tiếp ở máy chủ, không gửi qua mạng và không chứa địa chỉ.
- **`node-replay`:** bước `latency`, `holding`, `live` và `journal` (in nhật ký buổi nhóm), kịch bản `kich-ban-buoi-nhom-phong-phu.jsonl`.

### Hình đường xa (TM.17)

Đặc tả `plans/giai-doan-2b/TM.17-nguon-vao-duong-xa.md`. Mỗi Nguồn vào có thể có thêm một bộ nén `far` cho máy con đường xa, tới 1080p, tốc độ tự lên xuống. Máy con mạng nội bộ nhận, gửi đúng từng byte như trước. **Mọi con số tốc độ là giả định, chờ xác nhận**, nằm một chỗ ở `NodeFarAssumptions` (`NodeFarLadder.swift`).

```text
event: inputs
data: {"items":[{"far":{"bitrate":6000000,"codec":"hevc","fps":30,"height":1080,"paused":false,"width":1920},"fps":30,"height":720,"id":"camera-a","width":1280}]}

GET /node/input/camera-a?profile=far   Authorization: Bearer <mã>
```

- **Khoá `far` của một mục `inputs`:** `width`, `height`, `fps`, `codec` (`hevc`, `h264`), `bitrate` (bit/giây, 0 khi tạm dừng), `paused`. Hub chỉ gửi cho máy con đường xa đã báo `decode` và giải nén được (`NodeInputs.visible`). Đổi bậc thì gửi lại `inputs` cho riêng các máy đó. `far` hỏng hay `codec` lạ thì chỉ mất khoá này, máy con dùng hồ sơ `lan`.
- **Máy con** (`NodeInputProfileBook`): có `far` thì mở `?profile=far`; gặp `409` thì mở `lan` và 30 giây sau thử lại. `paused` thì đóng luồng, giữ khung cuối, không tính là thiếu nguồn. Mỗi máy con một kết nối mỗi nguồn: mở hồ sơ kia thì kết nối cũ đóng.
- **Báo cáo** (tuỳ chọn, chỉ máy đường xa gửi): `decode` là `{"hevc":true,"maxHeight":1080}`; `inputs` là danh sách `{"id","profile","height","lateFrames"}` đang nhận (tối đa 16). Không có `decode` thì không bao giờ được cấp `far`.
- **Trên Mac:** máy chủ `NodeFarInputRelay` (bộ nén thứ hai, HEVC, không dựng được thì H.264 và nhịp sau `inputs` ghi `codec` mới; lỗi thì `409` ngay), máy con `NodeInputReceiver` (hai lượt `far` liền không ra hình thì tự về `lan` 30 giây như gặp `409`). Khoá thử `TCNodeFarMaxMbps` ở máy chủ.
- **Bậc** (`NodeFarLadder`): 0 là 540p15 0,6 Mb/s; 1 là 540p30 1; 2 là 720p30 1,5; 3 là 720p30 2,5; 4, 5, 6 là 1080p30 4, 6, 8 Mb/s. H.264 cùng cỡ thì nhân 1,5. Không phóng to nguồn.
- **Chia tốc độ** (`NodeFarBudget`): trừ tiếng trước; nguồn lớn nhất trên màn là nguồn chính, không bao giờ tạm dừng; nguồn phụ nhường trước, thiếu nữa thì tạm dừng. Tối đa hai nguồn 1080p; không đổi bậc quá một lần mỗi 2 giây, trừ vào tạm dừng thì ngay. Ra tạm dừng khi trần đủ cho nguồn chính ở bậc đang chạy cộng 1,3 lần bậc 0 của nguồn phụ, liền 20 giây; trong lúc chờ nguồn chính không được nâng quá bậc 3. Trần leo lên thì nguồn chính chỉ lên bậc còn chừa chỗ cho mọi nguồn phụ đang chạy, không thì giữ bậc; trần giảm thì nguồn phụ vẫn nhường trước. Nhiều máy con đường xa thì chung một bộ nén, theo máy yếu nhất.
- **Trần tốc độ** (`NodeFarRateController`): bắt đầu 6,5 Mb/s; hàng chờ bỏ dữ liệu hay luồng đứng (dấu hiệu cứng) thì về nhỏ hơn giữa 0,7 lần trần và 0,85 lần tốc độ của giây gửi được ít hơn trong 2 giây gần nhất; vừa mất thêm lượt đo mà đang mất từ 3 trong 60 lượt hay 2 lượt liền nhau, hay khứ hồi vượt 1,5 lần mức nền 60 giây của chính đường đó (dấu hiệu mềm) thì nhân 0,7; giữ 5 giây sau mỗi lần giảm (hàng chờ còn bỏ dữ liệu thì giảm tiếp sau 2 giây), không dưới 1 Mb/s. Khứ hồi cao mà đều không phải nghẽn. 30 giây sạch thì cộng 0,5 mỗi 5 giây khi còn dưới 85% mức tốt gần nhất (trần cao nhất từng giữ được 60 giây không giảm; hạ còn 85% khi leo lại gần tới mà bị giảm trong 60 giây; nối lại thì đặt lại), mỗi 10 giây khi đã trên, tới 9 Mb/s (12 khi có từ hai nguồn). Vừa giảm thì ngưng chép media sang máy đó 30 giây.
- **Tương thích ngược:** không tăng `proto`, không có sự kiện mới. Máy con bản cũ không báo `decode` nên nhận như TM.9; máy chủ bản cũ bỏ tham số `profile`.
- **`node-replay`:** bước `far-cap` (sức chứa đường, Mb/s), `congest` (hàng chờ bỏ dữ liệu trong n giây), lớp `pip:<id>` (ô nhỏ), kịch bản `kich-ban-hinh-duong-xa.jsonl`, `kich-ban-duong-khu-hoi-cao.jsonl`.

### Máy dự phòng (TM.11)

Một máy con được máy chủ đánh dấu làm **máy dự phòng** (tối đa một) giữ sẵn bản sao thư viện, trạng thái buổi nhóm, cài đặt và danh sách máy con để nhận điều khiển khi máy chính hỏng (đặc tả `plans/giai-doan-2b/TM.11-may-du-phong-nong.md`). Mã ở `NodeSync/Standby/`.

- **Đánh dấu:** `NodeHub.setStandby(_:)` gửi lại `assign` có `"standby":true` (vắng là `false`), rồi `standby` và `standbyState` đang có. Lời chào của máy dự phòng cũng có hai sự kiện này sau `uplinks`, kèm `handover` còn hạn. Máy con không phải máy dự phòng không nhận gì, và nếu nhận thì bỏ qua.
- **Bản mới nhất thắng:** bốn sự kiện của máy dự phòng thay bản cùng loại còn chờ gửi, nên máy chậm không ứ hàng. Sau `resync`, `GET /node/scene` của máy dự phòng có thêm khoá `standby` và `standbyState`; máy con khác nhận thân như cũ.
- **Nhiệm kỳ `term`:** tăng một mỗi lần quyền điều khiển đổi máy, không bao giờ lùi, ghi xuống đĩa trước mọi việc khác. Có trong `hello` và TXT Bonjour, chỉ ghi khi lớn hơn 0; vắng là 0 (máy chủ bản cũ). Máy con nhớ số cao nhất từng thấy ở `hello` của máy chủ đã ghép (việc `.termRaised`, ứng dụng ghi đĩa rồi đưa lại ở `.start`), từ chối `hello` có số thấp hơn, không áp gì của máy đó và tìm máy khác. Thấy trong Bonjour một máy cùng `masterID` có `term` cao hơn thì sang ngay, không chờ đường cũ đứt; nối không được sau 3 lần thì chịu lại máy còn sống.
- **Tiêu đề `X-Node-Term`** của `GET /node/events`: số cao nhất máy con từng thấy, chỉ gửi khi lớn hơn 0. Máy chủ có số thấp hơn nhờ đó biết đã có máy khác nhận quyền (`NodeHub.higherTermSeen`), kể cả khi máy kia đang tắt, để hỏi người trực.
- **Phát hiện** (`MasterLossDetector`): không có nhịp từ 2 giây, hay `uiAge` từ 2 giây, là nghi ngờ; không có nhịp từ 4 giây hay 3 lần kết nối bị từ chối liên tiếp là mất; `uiAge` từ 5 giây, hay `frameAge` từ 5 giây khi LIVE, là đứng. Đủ 3 nhịp tốt liên tiếp mới về bình thường. Không dùng giờ trong tin.
- **Nhận quyền** (`TakeoverPolicy`): mặc định chỉ hỏi. "Tự nhận sau" chỉ chạy khi máy chủ bật và bản sao đã đủ. Máy chính còn sống mà bấm nhận thì phải xác nhận.
- **Chuyển quyền có chủ ý:** `NodeHub.handOver(_:now:)` gửi `handover` với `term` cộng một, hạn 10 giây. Máy dự phòng gửi `ack` có `term` đó và `ready` là `true`; máy chính trả `200` thì mới được nhận quyền, `409` thì thôi. Mất trả lời thì gửi lại, máy chính đã nhận vẫn trả `200`.
- **Lấy lại quyền điều khiển:** máy chính cũ làm máy dự phòng của máy đang điều khiển, chép đủ bản sao rồi gửi `request-handover`, gửi lại **cùng `id`** mỗi 2 giây để hỏi thăm (không kéo dài hạn 60 giây). `NodeHub.pendingHandoverRequest(now:)` chỉ ghi nhận để hỏi người trực, không bao giờ tự giao; người trực đồng ý thì chạy đúng `handOver` ở trên. Yêu cầu đã đóng không sống lại: "Gửi lại" dùng `id` mới. Máy chủ bản cũ trả `404`, người trực chuyển quyền bằng tay từ máy đó.
- **Máy con đặt "Về đen"** ("Khi máy chủ thoát"): lúc chuyển quyền hay dựng lại máy chủ với nhiệm kỳ mới, máy chính không gửi `bye` cho máy đó mà gửi `config` có `onMasterExit` là `hold` rồi đóng luồng; máy con giữ hình cuối và nối lại.
- **Máy chính mở lại** (`MasterStartup.decide`): dò 2 giây, thấy máy cùng `masterID` có `term` cao hơn thì không làm máy chủ mà hỏi.
- **Thư viện:** danh sách tối đa 100 000 tệp, bỏ tệp tạm, bản sao cũ, bản xung đột, thùng rác và bộ đệm (trừ ảnh nhỏ). Đường dẫn tương đối, không `..`, không ký tự điều khiển, tối đa 512 ký tự và 1900 byte sau mã hoá. Danh sách rỗng, bị cắt hay có mục hỏng thì máy dự phòng không chuyển tệp nào vào thùng rác.
- **`StandbyAck`** ngoài `term`, `seq`, `ready`, `library` có bốn trường tuỳ chọn: `apiKeys` (đã có khoá API), `zoomBridge` (Cầu nối Zoom đã cài và đã đăng nhập), `stateUnreadable` (không đọc được ảnh chụp mới nhất), `app` (phiên bản Hệ thống, tối đa 32 ký tự). Vắng hay sai kiểu là chưa biết, máy chính không báo động. Chỉ báo có hay không, không bao giờ gửi giá trị khoá.
- **Danh sách máy con gửi đi** bỏ chính máy dự phòng và thêm một mục cho **máy chính**: mã máy con của máy chính, tên, vai các màn đang cắm ở nó, và một mã thiết bị riêng 32 byte (sinh một lần, cất Keychain của máy chính). Nhờ vậy máy chính cũ mở lại là vào làm máy con của máy vừa nhận quyền, không phải gõ mã 6 số.
- **Số thứ tự và số phiên bản** (`seq` của `standbyState`, `library`, `settings`, `registry` của `standby`) bắt đầu từ giờ hiện tại tính bằng mili giây chứ không từ 1: máy chính mở lại cùng nhiệm kỳ thì số mới vẫn lớn hơn số máy dự phòng đang giữ.
- **Gói cài đặt** có thể kèm mục `standby.deviceSteps` (`{"devices":[…],"steps":[{"command","device"}]}`): lệnh thiết bị gửi khi nhận quyền và các thiết bị liên quan. Mục này không có trong tệp `.tccfg`.
- **Bảo vệ:** `GET /node/standby/registry` chở mã thiết bị của mọi máy con trên HTTP không mã hoá; chỉ máy dự phòng lấy được, không ghi nhật ký thân.
- **Tương thích ngược:** không tăng `proto`. Không đặt máy dự phòng và `term` là 0 thì mọi tin giữ nguyên từng byte. Máy chủ bản cũ trả `404` cho các đường trên: máy con chạy như máy con thường.

## Mức bảo vệ

Bằng remote web hiện nay: HTTP không mã hoá trong mạng nội bộ, **chưa có TLS**. Mã thiết bị đi trong tiêu đề `Authorization` dạng văn bản; ai nghe lén được mạng có thể lấy mã và nhận cảnh (chính thứ đang chiếu công khai) hay gửi báo cáo giả, nhưng không điều khiển được buổi nhóm. Giữ trong mạng nội bộ bằng `PeerPolicy` ở tầng ứng dụng; nên nối máy con bằng dây hoặc Wi-Fi riêng của ban kỹ thuật. Mã 6 số chỉ hiện trên màn của máy con và chỉ dùng được một lần trong 5 phút, sai 3 lần là huỷ; `POST /node/pair` bị giới hạn 6 lần mỗi phút mỗi địa chỉ. Kênh TLS là việc để sau (kế hoạch giai đoạn 2b mục 4.4 và 7; đề xuất 56 ở `docs/de-xuat.md`). Máy con xác minh máy chủ trước khi gửi mã thiết bị (mục "Xác minh máy chủ", C1).

## Xác minh máy chủ (`POST /node/prove`, C1, TM.19)

Đặc tả: `plans/giai-doan-2b/TM.19-xac-minh-may-chu.md` mục 4. Không tăng `proto`.

- **Câu hỏi:** máy con gửi `nodeID` và `nonce` (32 byte ngẫu nhiên, base64url không đệm, 43 ký tự), không kèm `Authorization`.
- **Câu trả lời:** `proof` = base64url(HMAC-SHA256(khoá = byte UTF-8 của mã thiết bị 43 ký tự, tin)), tin là 8 dòng nối bằng `\n`: `trinhchieu-node-prove-v1`, `status`, `nodeID` chữ thường, `nonce`, `masterID` chữ thường, `term`, `epoch` chữ thường, `addr`. `status` là `paired`, hoặc `revoked` khi máy chủ vừa gỡ máy con đó (máy chủ giữ mã đã gỡ tối đa 16 máy, 30 ngày, khoá `revoked` trong `NodeRegistryArchive`; ghép lại thì xoá dấu). `addr` là địa chỉ cục bộ của kết nối phía máy chủ, chuẩn hoá: IPv4 dạng chấm, IPv6 mở rộng chữ thường bỏ vùng, `::ffff:a.b.c.d` thành IPv4.
- **Vector cố định** (test `NodeProofTests`): mã `"A"×43`, `nonce` `"B"×43`, `nodeID` `AAAAAAAA-0000-0000-0000-00000000000A`, `masterID` `DDDDDDDD-0000-0000-0000-000000000004`, `term` 3, `epoch` `AAAAAAAA-0000-0000-0000-000000000001`, `addr` `192.168.1.10`, `status` `paired` → `proof` `g79XH_GO2vJ4Z9nYyeHuTlyYDwbjBqdYC8X3r8r50u8`.
- **Máy con hợp lệ khi:** `proof` đúng (so thời gian hằng), `nonce` là số vừa gửi, `masterID` bằng mã đã lưu, `term` hợp lệ, `addr` bằng địa chỉ đã hỏi khi tìm qua Bonjour (địa chỉ nhập tay thì không so). Chỉ sau đó máy con mới gửi mã thiết bị tới đúng địa chỉ, cổng đó, nâng nhiệm kỳ và đổi máy chủ; `term` trong TXT Bonjour không còn được đọc.
- **Sai hay `unknown-node`:** bỏ qua địa chỉ đó 30 giây, giữ mã, giữ hình, thử lại sau 5, 10, 30 giây; báo cáo có `unverifiedMasters` (1 đến 99), máy chủ hiện cảnh báo "thấy một máy khác tự nhận là máy chủ". `status: revoked` có chữ ký đúng thì máy con bỏ ghép như sự kiện `revoked`.
- **`hello`** trên luồng phải khớp `masterID`, `term`, `epoch` vừa chứng minh; lệch thì đóng luồng, không áp cảnh nào, chứng minh lại.
- **`401` hay luồng bị từ chối** khi đã chứng minh: chứng minh lại, không xoá mã.
- **Máy chủ bản cũ** (`404 not-found`): máy con chưa từng xác minh (`secured` tắt) chạy chế độ cũ (gửi mã, `401` xoá mã như trước) và báo "Máy chủ đang chạy bản cũ…"; máy con đã xác minh thì không hạ cấp, coi như chưa xác minh được.

Máy con đường xa (TM.14) cũng đi HTTP không mã hoá, nên bí mật trên đường dài do lớp VPN giữ: không mở cổng của máy chủ ra Internet, không chuyển tiếp cổng trên bộ định tuyến. Dải VPN mặc định tắt, chỉ mở `/node/…`.

## Danh sách cần có (`GET /node/manifest`)

Máy chủ dựng bằng `MediaManifestBuilder` từ ba nhóm mã media: đang lên màn (`MediaManifestBuilder.mediaIDs(in:)` của các cảnh trong `ScenePublication`), mục kế tiếp trong chương trình buổi nhóm, phần còn lại (chương trình đang mở, Bảng bấm nhanh, danh sách phát đang ghim; cả thư viện khi bật "Chép cả thư viện media"). Từ TM.13: nhạc đang ở lớp Âm thanh đứng đầu nhóm đang lên màn, nhạc của mục chương trình theo nhóm của mục, hàng chờ nhạc vào phần còn lại. Trùng thì giữ nhóm ưu tiên cao nhất; trong nhóm giữ thứ tự gặp. Media không tra được tệp bị bỏ và đếm. Đợt đầu mọi máy con dùng chung một danh sách (`NodeHub.setManifest`).

```text
200 {"fonts":["BeVietnamPro-Bold"],"items":[{"byteCount":1048576,"etag":"1048576-1","fileExtension":"mp4","id":"a1b2c3d4e5f6","priority":"onAir"},{"byteCount":20,"etag":"20-1","fileExtension":"mp4","id":"l-0a1b2c3d4e","priority":"rest"}],"truncated":false,"version":3,"wholeLibrary":false}
```

| Trường | Nghĩa |
| --- | --- |
| `version` | Số tự nhiên, tăng một mỗi lần nội dung đổi (so mọi trường trừ `version`), giữ nguyên khi dựng lại mà không đổi. Sự kiện `manifest` mang số này |
| `items` | Theo thứ tự ưu tiên tải. Tối đa 20 000 mục; thừa thì cắt và `truncated` bật |
| `items[].id` | `MediaID`; chỉ chữ cái, chữ số ASCII, `-`, `_`, 1 đến 128 ký tự |
| `items[].fileExtension` | Như trên, 1 đến 10 ký tự, không phải `part`, `tmp` |
| `items[].byteCount` | Số byte của tệp, không âm |
| `items[].etag` | Dấu phiên bản `"<số byte>-<mili giây sửa đổi>"`; đổi khi tệp đổi. Máy con chỉ so bằng, không tách nghĩa |
| `items[].priority` | `onAir` (đang lên màn), `next` (mục kế tiếp), `rest`; giá trị lạ đọc là `rest` |
| `fonts` | Tên PostScript các phông đang dùng, tối đa 500. Máy con báo phông thiếu trong `missingFonts` |
| `wholeLibrary` | Máy chủ đang bật "Chép cả thư viện media" |
| `truncated` | Có mục hay phông bị cắt vì vượt trần |

Máy con đọc khoan dung: mục hỏng (thiếu `id`, `byteCount` âm, mã hay phần mở rộng có ký tự lạ) bị bỏ riêng mục đó; thiếu `version` hay không phải JSON thì giữ danh sách cũ.

## Tải media (`GET /node/media/<MediaID>`)

Bảng đường chỉ trả mô tả `NodeResponse.media(nodeID, NodeMediaRequest)` mang mã media và các tiêu đề `Range`, `If-Range`, `If-None-Match` thô; tầng ứng dụng (TM.5) gọi `NodeMediaResponse.plan` với mục của Danh sách cần có (`NodeHub.manifestItem`) rồi đọc đúng đoạn byte ở nền.

| Trường hợp | Trả |
| --- | --- |
| Mã không có trong Danh sách cần có | `404 {"error":"not-in-manifest"}`: máy con không được tải tệp ngoài danh sách |
| `If-None-Match` khớp `etag` (hoặc `*`, so yếu, bỏ `W/`) | `304`, không thân |
| Không có `Range`, `Range` không hiểu hay nhiều dải, hoặc `If-Range` khác `etag` | `200` cả tệp |
| `Range: bytes=a-b`, `bytes=a-`, `bytes=-n` trong tệp (cuối dải quá cuối tệp thì cắt về cuối) | `206` kèm `Content-Range: bytes a-b/tổng` |
| Dải ngoài tệp (`a` từ tổng trở lên, tệp rỗng, `bytes=-0`) | `416` kèm `Content-Range: bytes */tổng` |
| Máy con đường xa (TM.14) đang có đường yếu lúc LIVE bật | `503 {"error":"busy"}` kèm `Retry-After: 30`; lượt đang chép dừng giữa chừng, máy con nối tiếp sau |
| Máy chủ đang chép đủ số lượt (khi rảnh 3 lượt cùng lúc; khi LIVE bật 1 lượt, 8 MB/giây) | `503 {"error":"busy"}` kèm `Retry-After: 5` |
| Tệp trên máy chủ mất, đổi cỡ hay không đọc được so với Danh sách cần có | `503 {"error":"stale"}` kèm `Retry-After: 5`; máy chủ lập lại danh sách (phiên bản mới, sự kiện `manifest`) |

Mọi trả lời tệp mang `ETag: "<etag>"` (trong ngoặc kép), `Accept-Ranges: bytes`, `Content-Length`, `Content-Type: application/octet-stream` và hai tiêu đề chung. Ví dụ (test `NodeMediaLoopTests`):

```text
GET /node/media/a1b2c3   Range: bytes=400-   If-Range: "1000-5"
206  Accept-Ranges: bytes; Content-Length: 600; Content-Range: bytes 400-999/1000; ETag: "1000-5"
```

**Phía máy con:** `MediaSyncPlanner` lập kế hoạch từ Danh sách cần có, ảnh chụp bộ đệm (`NodeMediaStore.snapshot()`), media cảnh đang vẽ còn thiếu (`NodeSceneGate.missingMedia`, tải trước hết) và mã bị chặn. Tệp đủ cùng `etag`, cùng số byte thì không tải; khác thì tải lại từ 0, bản cũ vẫn phát tới khi bản mới đủ. Tệp dở cùng `etag` thì nối tiếp bằng `Range: bytes=<số byte đã có>-` kèm `If-Range: "<etag>"` (máy chủ đã đổi tệp thì nhận `200` cả tệp: máy con bỏ tệp dở, ghi lại từ đầu). Tải vào `<id>.part`, đủ đúng số byte mới đổi tên thành `<id>.<ext>`; không bao giờ phát tệp dở. Bộ đệm trần 50 GB: dọn tệp không có trong danh sách, lâu không dùng nhất trước; không bao giờ dọn tệp đang cần; riêng danh sách đã vượt trần thì phần `rest` không vừa bị để lại (`overBudgetCount`). Tệp giải mã hỏng: xoá và tải lại một lần mỗi `etag`, hỏng lần hai thì thôi tải tới khi máy chủ có phiên bản khác.

## Trường `media` của báo cáo

Tuỳ chọn, thêm ở TM.3 (máy chủ bản cũ bỏ qua, máy con bản cũ không gửi): tiến độ chép media của máy con. Thiếu thì máy chủ dùng số mục `missingMedia` như trước; có thì cảnh báo "thiếu N media" dùng `missingCount`. Trường hỏng chỉ bỏ riêng trường này.

```text
"media":{"bytesRemaining":1048576,"manifestVersion":4,"missingCount":3,"overBudgetCount":1}
```

| Trường | Nghĩa |
| --- | --- |
| `manifestVersion` | `version` của Danh sách cần có máy con đang theo |
| `bytesRemaining` | Số byte còn phải tải theo kế hoạch hiện tại |
| `missingCount` | Số mục của danh sách chưa có bản đủ đúng phiên bản (đang chờ tải, vượt trần, bị chặn vì hỏng) |
| `overBudgetCount` | Số mục để lại vì bộ đệm đã chạm trần |
| `brokenCount` (TM.7, tuỳ chọn) | Số mục bị chặn vì tệp giải mã hỏng; chỉ ghi khi lớn hơn 0. Máy chủ hiện "Tệp hỏng" ở dòng Media của máy con đó |
