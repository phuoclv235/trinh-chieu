# TM.9: Zoom và camera hiện trên máy con (chuyển tiếp Nguồn vào)

Fable 5.2, 2026-12-18. Phuoc trả lời câu "máy con cần bố cục riêng trước hay cần hiện Zoom và camera trước?": **"Cần hết"** (2026-12-18 09:52 giờ VN). Thứ tự: TM.9 trước (không cần mẫu mới để chạy), TM.8 sau khi mẫu bổ sung được duyệt ([đặc tả TM.8](TM.8-bo-cuc-rieng.md)).

## 1. Việc cần giải

Cảnh gửi cho máy con có mục `.input(InputRef, …)` (ô Zoom, Sân khấu Zoom, camera, chụp cửa sổ). Nguồn chỉ có ở máy chủ, nên máy con đang bỏ qua mục đó (`NodeSceneGate` soát mục `input`): màn máy con thiếu hình Zoom, camera so với màn LED. Trái quy tắc "máy con chiếu lại màn LED thì giống hệt màn LED".

## 2. Ba cách

| Cách | Ưu | Khuyết |
| --- | --- | --- |
| **A. Nén H.264 từng Nguồn vào đang lên màn, máy con giải nén thành Nguồn vào cùng mã (chọn)** | Bố cục, cắt, bo góc, chữ vẫn do máy con tự dựng sắc nét; chỉ phần hình động bị nén; dùng bộ nén phần cứng có sẵn (VideoToolbox), không thư viện ngoài; máy con dùng lại nguyên đường `InputFrameHub` | Trễ hình nguồn 80 đến 150 ms so với máy chủ; tốn bộ nén phần cứng của máy chủ |
| B. Nén cả đầu ra thành một luồng video | Giống tuyệt đối, một luồng | Chữ bị nén mờ, trễ cả chữ, mất lợi thế đồng bộ cảnh; Phuoc đã bỏ ở vòng chọn phương án |
| C. Máy con tự vào Zoom, tự cắm camera | Không tốn máy chủ | Mỗi máy con một tài khoản Zoom, một Cầu nối; camera không chia được; cấu hình nặng |

## 3. Thiết kế

### 3.1 Phạm vi và ngân sách

- Chỉ chuyển tiếp nguồn **đang nằm trong cảnh hiện tại của ít nhất một máy con đang nối** (theo vai được gán). Không máy con nào cần thì không nén gì.
- Mỗi nguồn: tối đa 1280×720 (giữ tỉ lệ, không phóng to), 30 khung/giây, H.264 High, chế độ thời gian thực, không khung B, khung khoá mỗi 2 giây và ngay khi có máy con mới xin; tốc độ bit đích 4 Mb/s (Sân khấu Zoom ghép sẵn: 6 Mb/s).
- Tối đa **4 nguồn** cùng lúc. Quá 4: ưu tiên nguồn có diện tích lớn nhất trên cảnh; nguồn bị bỏ thì máy con giữ khung cuối của lớp và máy chủ báo một cảnh báo nhẹ.
- Chỉ dùng bộ nén phần cứng; không có (hoặc tạo phiên lỗi) thì tắt chuyển tiếp nguồn đó, không rơi về nén phần mềm (bảo vệ máy chủ đang chạy Zoom và web).
- Bật mặc định khi "Cho máy con nối vào" bật. Công tắc và dòng tình trạng trên giao diện thuộc mẫu bổ sung (mục 6); trước khi mẫu được duyệt chỉ có khoá `UserDefaults` `TCNodeRelayInputs` (mặc định bật) để tắt khi cần.

### 3.2 Giao thức (tương thích ngược, không đổi `proto`)

- Sự kiện SSE mới **`inputs`**: `{"items":[{"id":"…","width":1280,"height":720,"fps":30}]}`: các nguồn máy chủ đang sẵn sàng chuyển tiếp. Gửi khi danh sách đổi và trong lời chào.
- Đường mới **`GET /node/input/<InputSourceID>`** (cần mã thiết bị, qua `Takeover`): trả `200`, `Content-Type: application/x-trinhchieu-input`, thân là luồng bản ghi vô hạn. Nguồn không chuyển tiếp: `404`. Quá ngân sách kết nối: `503` kèm `Retry-After`.
- Bản ghi (số nguyên big-endian): `type` (1 byte) · `flags` (1 byte, bit 0 = khung khoá) · `pts` (8 byte, mili giây theo đồng hồ máy chủ) · `length` (4 byte) · `payload`.
  - `type 1` **cấu hình**: bộ tham số H.264 (SPS, PPS) dạng độ dài 2 byte + dữ liệu, kèm rộng, cao. Luôn đứng trước khung khoá đầu tiên và mỗi khi cỡ hình đổi.
  - `type 2` **khung**: một đơn vị truy cập dạng AVCC (NAL có tiền tố độ dài 4 byte).
  - `type 3` **nhịp**: không thân, mỗi 2 giây khi nguồn đứng hình, để máy con biết đường còn sống.
  - Loại lạ: bỏ qua theo `length`. `length` quá 4 MB: coi là hỏng, đóng và nối lại.
- Máy con chỉ mở đường cho nguồn có trong cảnh đang chiếu của mình và có trong `inputs`; cảnh hết dùng nguồn thì đóng sau 5 giây (tránh mở đóng liên tục khi chuyển cảnh qua lại).

### 3.3 Máy chủ

- `NodeInputRelay` (App, ngoài luồng chính và ngoài vòng dựng hình): mỗi nguồn một phiên `VTCompressionSession` và một hẹn giờ 30 Hz đọc `InputFrameHub.source(id)?.latestFrame()`; khung có `IOSurface` (camera, Zoom, chụp cửa sổ đều có) bọc thành `CVPixelBuffer` không chép; khung trùng mốc giờ thì bỏ. Cỡ lớn hơn 720p: để bộ nén thu nhỏ (phiên tạo ở cỡ đích, dùng `VTPixelTransferSession` hoặc thuộc tính thu phóng của phiên).
- Mỗi kết nối máy con có hàng chờ riêng; **chậm thì bỏ khung**: hàng chờ quá 1 giây dữ liệu hoặc 2 MB thì bỏ hết tới khung khoá kế và xin bộ nén ra khung khoá ngay. Không bao giờ để một máy con chậm làm chậm bộ nén hay máy con khác.
- Hãm khi đang LIVE không áp cho luồng này (khác tải tệp media).
- Lỗi bộ nén, nguồn biến mất: đóng phiên của nguồn đó, gỡ khỏi `inputs`; nguồn có lại thì tự mở lại. Không ảnh hưởng đầu ra của máy chủ.

### 3.4 Máy con

- `NodeInputReceiver` (App): mỗi nguồn một tác vụ `URLSession` đọc luồng, bộ tách bản ghi thuần, `VTDecompressionSession` (phần cứng) ra `CVPixelBuffer` Metal dùng được, bọc thành `InputFrame`, đăng ký vào `InputFrameHub` bằng một `InputFrameSource` mang **đúng mã nguồn** của máy chủ. Từ đó `RenderEngine` vẽ như nguồn tại chỗ: cắt, vùng nguồn, bo góc, Sân khấu đều như máy chủ.
- `NodeSceneGate`: mục `input` có nguồn đang nhận hình thì giữ; chưa có khung thì bỏ qua như hiện nay (lớp dưới lộ ra, không tô đen).
- Đứt luồng: giữ khung cuối (hành vi sẵn có của `InputFrameHub`), nối lại theo `NodeReconnectPolicy`; quá 10 giây không có khung và không có nhịp thì đóng, nối lại. Luồng hỏng (bản ghi sai, giải nén lỗi 3 khung liền) thì đóng và chờ khung khoá mới.
- Tách nền (`InputRef.cutout`): máy con chưa có mặt nạ, vẽ nguyên khung (đúng lời chú ở `InputRef`); ghi là việc để lại.
- Tiếng của Zoom và camera **không** sang máy con (tiếng đi đường bàn trộn).

### 3.5 Phần thuần ở lõi `NodeSync` (test trên Linux)

- `NodeInputRecord`, `NodeInputRecordWriter`, `NodeInputRecordParser`: ghi, đọc bản ghi; bộ đọc chịu cắt byte ở mọi vị trí, loại lạ, độ dài quá trần.
- `NodeInputPlanner`: từ các cảnh đang gửi cho máy con đang nối (và vai) ra danh sách nguồn cần chuyển tiếp, xếp ưu tiên theo diện tích, cắt ở ngân sách 4; ổn định (không đổi thứ tự vô cớ).
- `NodeInputBacklog`: quyết định giữ, bỏ tới khung khoá, xin khung khoá theo số byte và tuổi hàng chờ.
- `NodeInputSubscriptions` (phía máy con): từ cảnh hiện tại + `inputs` ra việc mở, giữ, đóng trễ 5 giây.
- `NodeInputs` (sự kiện `inputs`, Codable), thêm vào `NodeHub` (giữ bản mới nhất, phát trong lời chào), `NodeClient` (sự kiện ra tầng ứng dụng), `NodeRouter` (đường `/node/input/…` trả lời qua một giao thức `NodeInputServing` do App cài).
- H.264: hàm thuần tách bộ tham số và đổi Annex B ↔ AVCC nếu cần (VideoToolbox cho ra AVCC sẵn; chỉ cần đóng gói SPS, PPS).

## 4. Độ bền

| Sự cố | Hành vi |
| --- | --- |
| Máy con chậm, Wi-Fi yếu | Bỏ khung tới khung khoá kế; chữ và ảnh của cảnh không bị ảnh hưởng (đi đường SSE riêng) |
| Bộ nén phần cứng bận hay lỗi | Tắt chuyển tiếp nguồn đó, cảnh báo nhẹ ở Cài đặt › Máy con; đầu ra máy chủ không đổi |
| Nguồn rớt rồi cắm lại | Phiên nén đóng rồi tự mở lại; máy con giữ khung cuối rồi có hình lại |
| Máy chủ quá tải (vòng dựng hình rớt khung) | Chuyển tiếp tự hạ xuống 15 khung/giây cho tới khi hết rớt (đọc số rớt khung sẵn có của `OutputStatistics`) |
| Máy con bản cũ | Bỏ qua sự kiện `inputs`, không mở đường mới; như trước TM.9 |

## 5. Chia PR

| PR | Nơi chạy | Nội dung | Nghiệm thu |
| --- | --- | --- | --- |
| TM.9 PR 1 | Linux | Mục 3.5 cả, tài liệu giao thức | Test: bản ghi vòng kín và cắt byte; kế hoạch ưu tiên và ngân sách; bỏ khung; mở đóng trễ; máy con cũ bỏ qua |
| TM.9 PR 2 | Mac | `NodeInputRelay` (nén, hàng chờ, đường `/node/input/`), `NodeInputReceiver` (giải nén, đăng ký `InputFrameHub`), nối `NodeSceneGate` | Thử tay hai máy: ô Zoom và camera lên màn máy con; rút mạng, tắt camera, 5 nguồn cùng lúc |

Hai PR có thể gộp một nếu CI macOS xanh ngay; lõi đi trước trong cùng nhánh.

## 6. Mẫu bổ sung (gom với TM.8, chờ Phuoc duyệt)

`design/nodes.html`, trạng thái mới: dòng "Zoom và camera trên máy con: Bật | Tắt" dưới "Khi có máy con"; dòng tình trạng từng máy con "Đang nhận 2 nguồn hình"; cảnh báo "Quá 4 nguồn hình, nguồn nhỏ nhất giữ hình cũ trên máy con".

## 7. Đo sau khi có bản cài (cần hai máy của Phuoc)

Tải CPU, GPU của Mac mini khi chuyển tiếp 1, 2, 4 nguồn lúc Zoom đang họp; độ trễ hình nguồn trên máy con (quay chậm 240 khung/giây); số khung rớt của đầu ra chính phải không tăng.
