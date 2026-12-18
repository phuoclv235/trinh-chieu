# TM.12: Camera cắm ở máy con gửi hình về máy chủ

Fable 5.2, 2026-12-18. Phuoc hỏi "Máy con lấy cam rồi đưa về máy chủ hay lên zoom thẳng," (10:57 giờ VN), trả lời câu "có cần cho camera cắm ở máy con gửi hình về máy chủ không": **"cần"** (19:37 giờ VN), hỏi thêm "gửi về trễ lâu không?" và dặn "Cho 2 phương án để có thể switch trong App" (Phuoc chọn trên thẻ 20:02 giờ VN: **"Cắm máy chủ hoặc qua máy con"**).

## 1. Việc cần giải

Camera đặt xa máy chủ (phòng phụ, cuối hội trường) không kéo được dây HDMI về máy chủ, nhưng ở đó có sẵn một máy con. Cần cho camera cắm vào máy con trở thành một camera của máy chủ: lên LED, ghép lời rồi gửi Zoom, ghi hình, tách nền như camera cắm thẳng.

## 2. Ba cách

| Cách | Ưu | Khuyết |
| --- | --- | --- |
| **A. Máy con nén H.264, gửi ngược về máy chủ thành một Nguồn vào camera (chọn)** | Dùng lại bộ nén, bản ghi, bộ giải nén của TM.9; ở máy chủ nó là camera thường nên mọi bố cục, Camera chính, chỉnh hình, tách nền, gửi Zoom, ghi hình dùng được ngay | Trễ thêm 0,1 đến 0,2 giây; hình 720p qua một lần nén; không hợp chiếu cận người đang nói lên LED cùng phòng |
| B. Máy con tự vào Zoom gửi thẳng | Không tốn mạng nội bộ | Không ghép được lời, phụ đề; thêm một người dự; phải cài Cầu nối Zoom trên máy con; máy chủ không dùng được hình đó cho LED hay ghi hình |
| C. Kéo dây về máy chủ (HDMI cáp quang, card thu) | Hình đẹp nhất, trễ thấp nhất | Phải kéo dây; đã là kế hoạch K3 cho camera chính |

A và C cùng tồn tại: cả hai loại camera nằm chung danh sách Nguồn vào, người điều khiển đổi "Camera chính" hay chọn camera cho từng bố cục ngay khi đang chiếu. B chỉ làm nếu Phuoc chọn trên thẻ (đặc tả riêng).

## 3. Thiết kế

### 3.1 Phạm vi và ngân sách

- Tối đa **2 camera máy con** được gửi về cùng lúc (máy chủ còn nén 4 nguồn cho TM.9, Zoom, ghi hình). Camera thứ ba trở đi: giữ khung cuối hoặc chưa có hình, cảnh báo nhẹ.
- Mỗi camera: tối đa 1280×720, 30 khung/giây, H.264 High, thời gian thực, không khung B, khung khoá mỗi 2 giây và ngay khi máy chủ xin, 6 Mb/s. Chỉ bộ nén phần cứng.
- Máy con chỉ mở camera và nén **khi máy chủ đang cần** camera đó (đang lên cảnh, đang "Luôn sẵn sàng", đang xem thử trong hộp Thêm camera). Không cần thì tắt camera (đèn camera tắt).
- Tiếng của camera không đi đường này (tiếng đi bàn trộn).
- Mặc định **tắt** ở máy con: người ở máy con phải bật "Cho máy chủ dùng camera của máy này" (quyền riêng tư; bật thì macOS mới hỏi quyền Camera).

### 3.2 Giao thức (tương thích ngược, không tăng `proto`)

- Báo cáo `POST /node/report` thêm khoá tuỳ chọn `cameras`: `[{"key":"…","name":"…","formats":[[1920,1080],[1280,720]]}]`, tối đa 8 mục; chỉ có khi máy con đã bật công tắc và có quyền. `key` là mã bền của thiết bị trên máy con (không gửi mã thiết bị thô của macOS: băm SHA-256 của `uniqueID`, 16 ký tự hex đầu). Thiếu khoá: máy con không chia sẻ camera (hoặc bản cũ). Thêm khoá `cameraShare`: `"off"`, `"denied"` (macOS từ chối quyền), `"on"`.
- Sự kiện SSE mới **`uplinks`** (máy chủ gửi riêng từng máy con): `{"items":[{"id":"camera-node-…","key":"…","width":1280,"height":720,"fps":30,"bitrate":6000000}]}`. Danh sách rỗng: dừng hết. Gửi khi đổi và trong lời chào. Máy con bản cũ bỏ qua.
- Đường mới **`POST /node/uplink/<InputSourceID>`** (cần mã thiết bị, qua `Takeover`), tiêu đề `Connection: Upgrade`, `Upgrade: trinhchieu-input`, `Content-Length: 0`. Máy chủ trả `101 Switching Protocols` rồi **đọc** luồng bản ghi `NodeInputRecord` (đúng định dạng TM.9: cấu hình, khung, nhịp) từ chính kết nối đó cho tới khi đóng. Máy chủ ghi ngược về các dòng lệnh một byte: `K` (xin khung khoá ngay). Trả `404` khi nguồn không thuộc máy con này hoặc không còn được yêu cầu, `409` khi nguồn đó đã có một kết nối đang gửi, `503` kèm `Retry-After` khi quá 2.
- Máy con chờ đủ `101` rồi mới gửi bản ghi đầu tiên (luôn là cấu hình rồi khung khoá).

### 3.3 Lõi `NodeSync` (Linux, có test)

Tệp mới `NodeUplink.swift`:

- `NodeCameraInfo` (`key`, `name`, `formats`), `NodeCameraShare` (`off`, `denied`, `on`); thêm vào `NodeReport` (giải mã khoan dung, tên qua `cleanName` như `InputSource`, cắt 8 mục).
- `NodeUplinks`, `NodeUplinkItem` (sự kiện `uplinks`, Codable); `NodeHub.setUplinks(_:for nodeID:)` giữ bản mới nhất theo máy con, bỏ gói trùng, phát trong lời chào; `NodeClient` ra hiệu ứng `.uplinks(NodeUplinks)` (rỗng khi thu hồi, mất máy chủ quá hạn hay máy chủ mở lại).
- `NodeUplinkPlanner` (thuần, phía máy chủ): vào là danh sách camera máy con đang được cần theo thứ tự ưu tiên (đang lên cảnh trước, rồi "Luôn sẵn sàng", rồi xem thử) cùng tình trạng nối và `cameras` từng máy con; ra là kế hoạch từng máy con (tối đa 2 toàn hệ thống) và danh sách bị giữ lại kèm lý do (`overBudget`, `nodeOffline`, `shareOff`, `denied`, `cameraMissing`). Ổn định: camera đang gửi không bị đổi chỗ vì một camera ngang hạng mới (dính như `NodeInputPlanner`).
- `NodeUplinkReceiverState` (thuần, phía máy chủ, một cái mỗi kết nối): ăn khúc byte vào `NodeInputRecordParser`, ra việc `.configure`, `.frame`, `.heartbeat`; quyết định `.requestKeyFrame` (lúc mới nối, sau khi giải nén báo lỗi) và `.close` (bản ghi hỏng, lỗi giải nén 3 khung liền, im quá 10 giây: dùng lại `NodeInputStreamHealth`).
- `NodeUplinkSenderState` (thuần, phía máy con): theo `uplinks` và danh sách camera tại chỗ ra việc mở, giữ, đóng; nối lại theo `NodeReconnectPolicy`; hàng chờ gửi dùng `NodeInputBacklog` (quá 1 giây hay 2 MB thì bỏ tới khung khoá).
- `NodeRouter`: nhận `POST /node/uplink/<id>`, soát mã thiết bị, soát nguồn thuộc đúng máy con và đang nằm trong `uplinks` của nó, rồi giao cho giao thức `NodeUplinkServing` do App cài (như `NodeInputServing`). `NodeConnection.serveUplink` ghi `101`, bơm `transport.receive` vào nơi nhận, ghi lệnh `K`.
- Mã nguồn: `InputSourceID.nodeCamera(node:key:)` = `camera-node-<8 ký tự đầu của mã máy con>-<key>` (tiền tố `camera-` để `isCamera` đúng). Đặt trong `NodeSync` (mở rộng), **không** sửa `Identifiers.swift` nếu không cần.
- `InputSource.Kind` thêm ca `.nodeCamera(NodeCameraRef)` với `NodeCameraRef { nodeID: String, key: String }`; `isCamera` trả `true`; mã hoá `type: "nodeCamera"`. Tệp `CoreModel/Input/InputSource.swift` không thuộc danh sách tệp nguy hiểm (đây là cài đặt ứng dụng, không phải định dạng tệp trình chiếu); cài đặt cũ không có ca này nên đọc như cũ. Soát mọi `switch` trên `Kind` trong lõi và App.
- Chữ giao diện có logic ở `NodeHostText`, `NodeModeText`.
- Mô phỏng: `node-replay` thêm kịch bản `kich-ban-camera-may-con.jsonl` (bật chia sẻ, máy chủ cần camera, gửi, máy con rớt mạng, nối lại, quá ngân sách). Hai kịch bản cũ khớp từng byte.

### 3.4 Máy con (Mac)

- `NodeModeSettings.shareCameras: Bool` (mặc định `false`).
- `NodeCameraUplink` (App/NodeMode): khi bật, xin quyền Camera (ngoài luồng chính), theo dõi thiết bị bằng `CameraCaptureSupervisor` riêng của máy con, đưa danh sách vào báo cáo. Nhận `.uplinks`: mở camera theo `key` (định dạng gần 720p30 nhất), lấy khung từ `InputFrameHub` của máy con, nén bằng `NodeInputEncoder` (chuyển tệp này cùng phần chép bề mặt của `NodeInputRelay` sang chỗ hai phía dùng chung, không chép mã), gửi qua một kết nối `NWConnection` TCP thường tới máy chủ (đầu yêu cầu HTTP viết tay, chờ `101`). Mọi việc ở hàng đợi riêng; không chạm luồng chính, không chạm vòng dựng hình của máy con.
- Camera rút ra: dừng nguồn đó, báo cáo lại; cắm lại là tự gửi tiếp (theo `key`).
- Chính máy con đó đang chiếu cảnh có camera này: dùng thẳng khung tại chỗ. `NodeCameraUplink` đăng ký nguồn tại chỗ vào `InputFrameHub` của máy con dưới **đúng mã nguồn của máy chủ**; `NodeInputSubscriptions` không mở đường TM.9 cho mã đang có tại chỗ.
- Cửa sổ máy con: công tắc, tình trạng quyền, và dòng **"Đang gửi camera: tên"** có chấm đỏ suốt lúc camera mở (người đứng gần biết camera đang lên hình).

### 3.5 Máy chủ (Mac)

- `NodeUplinkReceiver` (App/Nodes): mỗi kết nối một `VTDecompressionSession` phần cứng (dùng chung mã giải nén với `NodeInputReceiver`, tách phần giải nén ra kiểu dùng chung), ra `InputFrame`, đăng ký vào `InputFrameHub` của máy chủ dưới mã nguồn. Mất kết nối: giữ khung cuối (hành vi sẵn có), tình trạng nguồn là "Máy con mất liên lạc"; nối lại thì chạy tiếp, không cần thao tác.
- `CaptureSourcesController`: nguồn `.nodeCamera` không đi qua `CameraCaptureSupervisor`; nhu cầu của nó (cùng luật `InputDemand` của camera, nhưng **ngân sách riêng**: tối đa 2 camera máy con, không tính vào trần camera cắm máy chủ vì không dùng phần thu hình của máy chủ) chuyển cho `NodeBridge.setUplinkDemand`. Nhịp 1 giây của `NodeBridge` lập `NodeUplinkPlanner`, gửi `uplinks`.
- TM.9: camera máy con cũng được chuyển tiếp sang các máy con **khác** như mọi nguồn (nén lại ở máy chủ); máy con gốc bị loại khỏi nhu cầu của nguồn đó.
- Tách nền, chỉnh hình, "Luôn sẵn sàng", Camera chính: dùng đường camera sẵn có vì khung nằm trong `InputFrameHub`. Kiểm bằng test ở mức `SceneResolver` rằng `.nodeCamera` được coi là camera.
- Cảnh báo qua `WarningCenter`: khoá `node-uplink-budget`, `node-uplink.<mã nguồn>` (mất liên lạc quá 15 giây, quyền bị từ chối, camera không còn trên máy con).

### 3.6 Giao diện (cần mẫu, Phuoc duyệt trước khi code phần này)

Mẫu TM.12m: bốn trạng thái phía máy con và Cài đặt nằm ở `design/nodes.html`, ba trạng thái camera phía máy chủ nằm ở `design/input-sources.html` (dùng lại thẻ camera và hộp Thêm camera đã duyệt). Bản xem được: https://claude.ai/artifact/2YQqtFoRpWWU9WrYfRTuAC. Mẫu thêm nút "Đặt làm chính" khi rê chuột lên thẻ camera (đổi Camera chính một lần bấm), áp cho mọi thẻ camera.

| Trạng thái | Nội dung |
| --- | --- |
| `node-window-camera-off` | Cửa sổ máy con: dòng "Camera của máy này" với công tắc "Cho máy chủ dùng camera của máy này" đang tắt, chữ phụ giải thích |
| `node-window-camera-on` | Công tắc bật, liệt kê camera thấy được, một camera đang gửi có chấm đỏ "Đang gửi camera: …" |
| `node-window-camera-denied` | macOS chưa cho quyền Camera: dòng cảnh báo và nút "Mở Cài đặt hệ thống" |
| `settings-node-camera` | Cài đặt › Máy con ở máy chủ: dòng "Camera" của từng máy con ("2 camera · đang gửi 1", hoặc "Chưa cho dùng camera") |
| `camera-add-node` | Hộp "Thêm camera" ở máy chủ: nhóm "Camera trên máy con" dưới nhóm camera của máy này, mỗi dòng ghi tên camera, tên máy con và nhãn "trễ khoảng 0,1 đến 0,2 giây" |
| `camera-node-lost` | Thẻ camera máy con trong khung Media khi máy con mất liên lạc: giữ khung cuối, nhãn "Máy con mất liên lạc" |
| `camera-switch` | Khung Media: hai thẻ camera (một cắm máy chủ, một qua máy con có nhãn tên máy con), cho thấy đổi Camera chính bằng một lần bấm |

## 4. Chia PR

1. **PR 1 lõi Linux** (mục 3.3): làm ngay, không cần mẫu.
2. **Mẫu TM.12m** (mục 3.6): artifact, Phuoc duyệt.
3. **PR 2 Mac** (mục 3.4, 3.5 và giao diện theo mẫu đã duyệt).

## 5. Độ bền

- Máy con rớt, camera rút, bộ nén hay giải nén lỗi: chỉ lớp camera đó giữ khung cuối; đầu ra máy chủ, máy con khác, đường TM.9 không bị ảnh hưởng. Bộ nén lỗi ở máy con thử lại sau 30 giây.
- Kết nối gửi về chậm (mạng nghẽn): máy con bỏ khung tới khung khoá, không dồn bộ nhớ; trần hàng chờ 2 MB.
- Máy chủ không tin dữ liệu máy con: bản ghi quá 4 MB, cỡ hình ngoài 16 đến 4096, cấu hình hỏng thì đóng kết nối; không bao giờ ép mở.
- Mọi test với luồng cắt byte bất kỳ, bản ghi rác, máy con lạ gửi vào nguồn không phải của mình.

## 6. Đo và thử tay (Phuoc, hai máy)

1. Máy con bật công tắc: macOS hỏi quyền; máy chủ thấy camera trong hộp Thêm camera.
2. Thêm camera máy con, đặt làm Camera chính: hình lên LED và hình gửi Zoom; đèn camera ở máy con sáng, cửa sổ máy con hiện "Đang gửi camera".
3. Đổi Camera chính qua lại giữa camera cắm máy chủ và camera máy con khi đang chiếu: đổi ngay, không giật.
4. Rút mạng máy con 20 giây rồi cắm lại: LED giữ khung cuối, có cảnh báo nhẹ, hình tự chạy lại.
5. Rút camera ở máy con rồi cắm lại: tự gửi tiếp.
6. Gỡ camera khỏi mọi cảnh và tắt "Luôn sẵn sàng": đèn camera ở máy con tắt.
7. Đo trễ: quay một đồng hồ bấm giờ bằng camera máy con, chụp LED và đồng hồ thật cùng khung; ghi số (mục tiêu dưới 0,2 giây).
8. Đo tải Mac mini M4 khi nhận 2 camera máy con cùng lúc chuyển tiếp 4 nguồn.
