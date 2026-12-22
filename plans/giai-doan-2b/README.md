# Giai đoạn 2b: Máy con trình chiếu đồng bộ (mảng TM)

**Model:** kế hoạch và đặc tả Fable 5.2; code Opus 5.5 · **Nguồn:** Phuoc 2026-11-26 (trình chiếu đồng bộ nhiều máy, cùng mạng nội bộ, media từ NAS), Phuoc 2026-11-27 ("khi cần nhiều kiểu đầu ra khác nhau thì dùng máy con"), Phuoc 2026-12-17 "tính năng máy con... nữa" · **Đọc trước:** `docs/kien-truc.md` mục 5 và 7, `plans/giai-doan-5/remote-web-va-phim-gan.md` mục 2 (nền `LocalWeb`, `ControlWeb`), `plans/do-ben/README.md` mục 5 · **Ước lượng:** lõi Linux 8 ngày, Mac 9 ngày, mẫu 1,5 ngày; chuyển tiếp Zoom và camera sang máy con thêm khoảng 8 ngày (đặc tả riêng) · **Trạng thái:** lõi Linux (TM.1 đến TM.4) làm ngay; phần Mac chờ Phuoc duyệt mẫu TM.0m và trả lời mục 9

Không thêm thư viện ngoài. Đợt đầu không sửa tệp nguy hiểm nào ngoài `docs/thuat-ngu.md` (thêm dòng, mục 8). `RenderScene.swift`, `ShowCommand.swift`, `ShowState.swift`, `CoreModel/Document/*` giữ nguyên tới TM.8.

## 1. Việc cần giải và phạm vi

Mac mini M4 base chỉ nối được ba màn: màn điều khiển, màn LED, màn hình nhắc. Thêm một màn nữa (máy chiếu phụ có bố cục khác, tivi phòng phụ, sảnh, phòng trẻ, màn nhắc thứ hai ở cuối hội trường) thì hết cổng, và dây HDMI cũng không kéo xa được. **Máy con** là một máy Mac khác trong cùng mạng nội bộ, chạy chính Hệ thống ở chế độ máy con: nó nhận cảnh từ **máy chủ** (máy đang điều khiển buổi nhóm) rồi tự dựng hình ra các màn cắm vào nó.

**Làm ở đợt đầu (TM.0m đến TM.7):** ghép máy con bằng mã 6 số; máy con chiếu lại một trong ba Đầu ra đích có sẵn (Đầu ra chính, Cửa sổ phát, Màn hình nhắc) theo từng màn của nó; media tự chép sang máy con trước buổi nhóm; video chạy khớp vị trí với máy chủ; rớt mạng, tắt máy chủ, thiếu tệp đều không làm màn của máy con đen.

**Làm sau, có đặc tả riêng:** TM.8 đầu ra thêm có Cảnh đầu ra riêng cho máy con; TM.9 đưa Zoom, camera sang máy con; TM.10 phụ đề hiệu ứng trên máy con; TM.11 máy dự phòng nóng (ĐC12).

**Không làm:** qua Internet (Phuoc chốt 2026-11-26 chỉ mạng nội bộ; Phuoc hỏi lại 2026-12-21 về phòng nhóm phụ ở thành phố khác qua VPN, xem [phong-nhom-phu-tu-xa.md](phong-nhom-phu-tu-xa.md), chờ chọn phương án); máy con không phải máy Mac (xem phương án C mục 2); soạn hay điều khiển từ máy con (việc đó đã có remote web).

## 2. Ba phương án

Hướng "lai" đã ghi ở `docs/kien-truc.md` mục 7 từ 2026-11-26. Bảng này soát lại hướng đó với mã hiện có ngày 2026-12-17, và thêm phương án C mà lúc đó chưa có nền (`LocalWeb`).

| | A. Đồng bộ cảnh (khuyến nghị làm trước) | B. Truyền hình | C. Máy con là trang web toàn màn hình |
| --- | --- | --- | --- |
| Cách chạy | Máy chủ gửi `RenderScene` (vài KB mỗi lần đổi trang). Máy con dựng lại bằng Metal từ media đã chép sẵn | Máy chủ dựng thêm một đầu ra, nén H.264 hoặc NDI, máy con chỉ giải nén và hiện | Thiết bị bất kỳ mở một trang web của máy chủ; trang vẽ cảnh bằng HTML |
| Chất lượng | Gốc, tới 4K, chữ sắc nét như màn LED | Nén: chữ nhỏ dễ nhoè, nền chuyển màu dễ gợn | Khác màn LED: phông, co chữ, chuyển cảnh, bộ lọc do trình duyệt vẽ |
| Trễ so với máy chủ | Dưới một khung hình khi nối dây | 80 đến 200 ms (nén, gửi, giải nén) | 50 đến 150 ms, không đều |
| Tải thêm cho máy chủ | Gần như không | Mỗi máy con một lần dựng hình và nén; Mac mini đang gánh Zoom, phiên dịch, ghi hình | Gần như không |
| Mạng | Vài KB mỗi lần đổi; media chép trước | 20 đến 50 Mbps mỗi máy con, liên tục; mạng chập chờn là giật hình | Vài KB; video tải thẳng từ máy chủ |
| Zoom, camera trên máy con | Chưa có ở đợt đầu (máy con không có nguồn đó), cần TM.9 | Có ngay | Không |
| Máy con phải là | Mac Apple Silicon, macOS 15, cùng bản Hệ thống | Gì cũng được nếu dùng NDI; nếu tự nén thì vẫn cần phần mềm nhận | Gì cũng được: tivi thông minh, mini PC, máy tính bảng |
| Công | Vừa. Hợp đồng lõi đã sẵn (`RenderScene` `Codable`, `MediaLocator`, `VideoRef.startedAt`), nền web và ghép mã đã có | Lớn, và gần như toàn phần Mac. NDI SDK mới duyệt có điều kiện cho giai đoạn 3 | Lớn: viết một bộ dựng hình thứ hai, mãi không bằng bộ Metal |
| Rủi ro chính | Máy con thiếu phông chữ hay media thì hình lệch (đã có cách xử lý ở mục 5, 6) | Ăn hết phần dư của Mac mini, đúng lúc đang trình chiếu | Trái quy tắc "xem trước giống hệt LED" |

**Khuyến nghị: A làm trước; lấy đúng một phần của B cho từng Nguồn vào ở TM.9; C để ngỏ.** Lý do: A cho hình đẹp nhất mà không lấy thêm sức của máy chủ, và mọi phần khó của A đã được chuẩn bị từ giai đoạn 0. Điểm yếu thật của A là Zoom và camera: ở TM.9 máy chủ chỉ nén riêng hình của nguồn đó (một ô nhỏ, nhẹ hơn nhiều so với nén cả màn 4K), máy con ghép nó vào đúng vùng trong cảnh. C chỉ nên làm khi bạn cần màn ở sảnh bằng thiết bị rẻ và chấp nhận hình không giống hệt; nếu cần thì nó là một trang nữa trên `LocalWeb`, không vướng gì thiết kế này.

Khuyết điểm của khuyến nghị cần nói rõ: mỗi máy con phải là một máy Mac Apple Silicon (đắt hơn một hộp nhận HDMI); hai máy phải cùng bản Hệ thống; và trước TM.9 thì máy con chiếu lại màn LED sẽ thiếu ô Zoom, camera (lớp đó giữ nội dung cũ hoặc bỏ trống, phần chữ và nền vẫn đúng).

## 3. Kiến trúc

```
MÁY CHỦ                                             MÁY CON
ShowController ─► AppSceneSink ─► RenderEngine      NodeSession (URLSession, Bonjour)
                      │                                 │ byte
                      ▼                                 ▼
                 NodeBridge (App/Nodes)             NodeClient (máy trạng thái, thuần)
                      │ ScenePublication                │ NodeSceneGate ─► RenderEngine ─► OutputRouter
                      ▼                                 │ ClockEstimator ─► khớp vị trí video
   NodeHub ─ NodeRouter ─ NodeRegistry (NodeSync)       │ MediaSyncPlanner ─► bộ đệm media ─► NodeMediaLocator
                      │                                 │
              LocalWebServer (NWListener, cổng 8717…) ◄─┘  HTTP + SSE, đường /node/…
```

- **Target mới `NodeSync`** trong `Packages/TrinhChieuCore` (Linux và Mac), dùng `CoreModel` và `LocalWeb`. Viết theo lối "không đụng mạng" như `ControlWeb`: mọi thứ là máy trạng thái nhận byte, trả byte, đồng hồ truyền vào, nên test trọn trên Linux. Không dùng `ControlWeb` (hai module độc lập; phần so chuỗi trong thời gian cố định chuyển xuống `LocalWeb` nếu cần dùng chung).
- **Một cổng, một máy chủ web:** máy con nối vào chính `LocalWebServer` đang phục vụ remote web và trang phụ đề, dưới tiền tố `/node/`. Không mở thêm cổng, không thêm tiến trình.
- **Chiều kết nối:** máy con gọi sang máy chủ. Máy chủ không bao giờ phải chờ một máy con: gửi cảnh là ghi vào hàng đợi có trần của `SSEFanout`, máy con chậm chỉ nhận một `resync` rồi tự lấy cảnh mới nhất.
- **Vì sao HTTP + SSE mà không phải WebSocket hay ổ cắm riêng:** `HTTPRequestParser`, `SSEFanout` (số thứ tự, nối lại bằng `Last-Event-ID`, cắt người nghe chậm), `ConnectionPolicy`, `PeerPolicy` đã chạy thật qua remote web và trang phụ đề; dùng lại là không thêm mã mạng mới trên đường trình chiếu. Tệp media lớn tải bằng HTTP Range, nối tiếp được khi đứt. Cái giá: báo cáo của máy con đi bằng `POST` riêng (2 giây một lần, không đáng kể) và đo đồng hồ qua HTTP nhiễu hơn ổ cắm trần khoảng 1 ms, bộ lọc ở mục 4.3 bù được.
- **Chế độ máy con trong ứng dụng:** cùng một bản cài. `AppSettings.appMode` là `full` hay `node`; ở chế độ `node` ứng dụng không mở thư viện, không tạo `ShowController`, chỉ dựng `RenderEngine`, `OutputRouter`, Màn chắn và `NodeSession`. Chọn ở màn chào hoặc Cài đặt, nhớ qua các lần mở, tự mở khi đăng nhập máy.

## 4. Giao thức (hợp đồng, ghi vào `docs/giao-thuc-may-con.md` ở TM.2)

### 4.1 Đường

| Đường | Ai gọi | Việc |
| --- | --- | --- |
| `POST /node/pair` | Máy con chưa ghép | Gửi `nodeID`, tên máy, mã 6 số đang hiện trên màn của nó, phiên bản. Trả `202` kèm `requestID` |
| `GET /node/pair/<requestID>` | Máy con | `202` còn chờ; `200` kèm mã thiết bị (trả đúng một lần); `410` bị từ chối hoặc hết 5 phút |
| `GET /node/events` | Máy con đã ghép | Luồng SSE: `hello`, `assign`, `scene`, `manifest`, `resync`, `revoked`, `bye` |
| `GET /node/scene` | Máy con | Cảnh hiện tại của các Đầu ra đích được gán (sau `resync` hoặc lúc mới nối) |
| `POST /node/clock` | Máy con | Một mẫu đo đồng hồ: gửi `t1`, nhận `t1`, `t2`, `t3` |
| `POST /node/report` | Máy con | Tình trạng: cảnh đã áp, media còn thiếu, phông thiếu, khung rớt, các màn đang cắm, độ lệch đồng hồ |
| `GET /node/manifest` | Máy con | Danh sách media và phông cần có |
| `GET /node/media/<MediaID>` | Máy con | Tệp media, có `Range` và `ETag` |

Mọi đường trừ `POST /node/pair` cần tiêu đề `Authorization: Bearer <mã thiết bị>` và qua `PeerPolicy` (chỉ địa chỉ mạng nội bộ, kiểm `Host`).

### 4.2 Cảnh

Sự kiện `scene` mang `epoch` (UUID mới mỗi lần máy chủ khởi động), `target`, nguyên `RenderScene`, `sentAt`, và `applyAt` tuỳ chọn. Cảnh luôn là giá trị đầy đủ, không gửi phần chênh: mất một cảnh thì cảnh sau vẫn đúng, nối lại là nhận ngay trạng thái hiện tại.

`NodeSceneGate` (phía máy con, thuần) quyết định có áp không:

1. `epoch` khác: nhận, bắt đầu đếm `revision` lại (máy chủ vừa mở lại).
2. Cùng `epoch`, `revision` không lớn hơn cảnh đã áp: bỏ (trùng hoặc tới trễ).
3. Giải mã hỏng (hai máy khác bản, có kiểu mục lạ): giữ cảnh đang chiếu, báo "khác phiên bản" về máy chủ. Không bao giờ sập, không bao giờ đen.
4. **Thiếu media:** chữ không được chờ tệp. Lớp nào trỏ tới media chưa có thì thay bằng lớp cùng khe (`key ?? kind`) của cảnh đang chiếu, chưa từng có thì bỏ lớp đó; các lớp khác áp ngay. Tệp tới nơi thì áp lại cảnh thật nếu nó vẫn là cảnh mới nhất. Tệp đó được tải trước mọi tệp khác.
5. Mục `input` (Zoom, camera, cửa sổ): máy con không có nguồn nên lõi dựng hình giữ khung cuối hoặc bỏ mục (đã có từ TZ.3). Cổng ghi vào báo cáo để máy chủ nhắc "Máy con chưa hiện được Zoom, camera".

**Thời điểm áp:** mặc định áp ngay khi nhận. Trong mạng nối dây, cảnh tới sau 1 đến 5 ms, tức lệch máy chủ nhiều nhất một khung hình, và máy chủ không phải làm chậm màn LED của chính nó. Cách ghi ở kiến trúc cũ (mọi máy chờ thêm 100 ms rồi đổi cùng lúc) bị bỏ làm mặc định vì nó kéo cả màn LED chậm 100 ms, trái tiêu chí "bấm thẻ dưới hai khung". Trường `applyAt` vẫn nằm trong giao thức: khi hai màn đặt sát nhau cần đổi đúng cùng một khung, bật "Đổi đồng khung" (TM.7, mặc định tắt, áp cho cả máy chủ). Bản chốt ở [TM.7b-doi-dong-khung.md](TM.7b-doi-dong-khung.md) thay câu cũ "trễ 50 ms, bật cho nhóm đó": theo mẫu `settings-sync` đã duyệt đây là **một công tắc chung**, trễ **100 ms**, chỉ hoãn khi có máy con đang nối; máy chủ hoãn đầu ra của chính nó bằng tác vụ luồng chính trong `AppSceneSink`, bản xem trước không hoãn.

### 4.3 Đồng hồ

`ClockEstimator` (thuần) ước lượng độ lệch giữa đồng hồ máy chủ (`Date`) và đồng hồ đơn điệu của máy con, kiểu NTP: mỗi mẫu có bốn mốc `t1` đến `t4`; giữ 16 mẫu gần nhất; chỉ tin mẫu có thời gian khứ hồi không quá 1,5 lần mẫu nhanh nhất; lấy trung vị; sai số báo ra là nửa thời gian khứ hồi nhanh nhất. Lúc mới nối đo dồn 8 mẫu cách nhau 50 ms, sau đó 2 giây một mẫu. Độ lệch nhảy quá 50 ms chỉ được nhận khi ba mẫu liên tiếp cùng nói vậy (máy chủ vừa chỉnh giờ). Dùng đồng hồ đơn điệu ở máy con để việc máy con tự chỉnh giờ không làm video nhảy.

Đồng hồ dùng cho: vị trí phát video (`VideoRef.startedAt`, `pausedAt`, `seek`), "Đổi đồng khung", và đo độ trễ để hiện ở máy chủ.

### 4.4 Ghép máy

Máy con thường không có bàn phím, nên chiều ghép ngược với remote web: **máy con hiện mã, bạn gõ mã ở máy chủ.**

1. Máy con ở chế độ máy con tìm máy chủ bằng Bonjour (`_trinhchieu-node._tcp`); không thấy thì nhập địa chỉ tay.
2. Máy con hiện lên chính màn đầu ra của nó: tên máy và mã 6 số, rồi gửi `POST /node/pair`.
3. Ở máy chủ, Cài đặt › Máy con hiện "Máy muốn ghép: <tên>". Bạn gõ mã thấy trên màn của máy con. Sai 3 lần hoặc quá 5 phút thì yêu cầu bị huỷ, máy con hiện mã mới.
4. Đúng mã: máy chủ cấp mã thiết bị 32 byte (cất ở Keychain hai bên, không ghi nhật ký, không vào `.tccfg`). Từ đó máy con tự nối lại mỗi lần mở, kể cả khi địa chỉ máy chủ đổi (tìm lại bằng Bonjour theo `masterID`).
5. Gỡ máy con ở máy chủ: luồng của nó nhận `revoked`, máy con về màn ghép.

Tối đa 8 máy con. **Mức bảo vệ** bằng remote web hiện nay: mã thiết bị đi trong mạng nội bộ không mã hoá, giữ trong mạng bằng `PeerPolicy`. Kiến trúc cũ ghi "kênh TLS"; đợt đầu chưa làm vì nội dung gửi đi chính là thứ đang chiếu công khai, và tự cấp chứng chỉ không dùng thư viện ngoài là việc lớn. Ghi thành đề xuất ở `docs/de-xuat.md`, làm khi bạn cần.

### 4.5 Gán vai

Mỗi màn cắm vào máy con là một dòng ở máy chủ: "<tên máy con> · <tên màn>" chiếu **Đầu ra chính**, **Cửa sổ phát**, **Màn hình nhắc**, hoặc **Không dùng**. Gán lưu ở máy chủ theo `nodeID` và UUID màn (đúng cách `OutputPlanner` đang làm), nên rút cắm lại màn hay khởi động lại máy con là về đúng vai cũ. Máy con chỉ nhận cảnh của các Đầu ra đích nó được gán. Ảnh thử (N6) bật được cho từng màn của máy con từ máy chủ.

## 5. Media và phông chữ

- **Danh sách cần có (`MediaManifest`):** máy chủ dựng từ chương trình buổi nhóm đang mở, Bảng bấm nhanh, danh sách phát đang ghim và mọi thứ đang lên màn; mỗi mục có `MediaID`, phần mở rộng, số byte, `ETag`. Thứ tự tải: đang lên màn, mục kế tiếp trong chương trình, phần còn lại. Có nút "Chép cả thư viện media" cho máy con dùng lâu dài.
- **Bộ đệm của máy con:** `~/Library/Application Support/TrinhChieu/NodeCache/media/`. Tải vào tệp `.part`, nối tiếp bằng `Range` khi đứt, đủ số byte mới đổi tên (không bao giờ phát tệp dở). Trần mặc định 50 GB, dọn tệp lâu không dùng trước, không bao giờ dọn tệp đang có trong danh sách.
- **Một đường tải ở đợt đầu:** mọi tệp lấy từ máy chủ, kể cả media liên kết từ Slate (máy chủ đã có bản đệm). Máy con tải thẳng từ NAS theo `docs/kien-truc.md` mục 7 để sang TM.3b: đỡ tải cho máy chủ nhưng thêm một đường lỗi, chỉ đáng khi media rất nặng.
- **Không tranh với buổi nhóm:** khi nút LIVE đang bật, máy chủ chỉ phục vụ một lượt tải cùng lúc và giới hạn tốc độ; đọc tệp ở nền, không đụng luồng chính hay vòng dựng hình.
- **Phông chữ:** máy con dựng chữ bằng Core Text của nó, nên phông trong mẫu phải có trên máy con. Danh sách cần có kèm tên các phông đang dùng; máy con báo phông thiếu; máy chủ hiện cảnh báo trước buổi nhóm. Đợt đầu chỉ báo, bạn cài phông tay; tự chép tệp phông là đề xuất sau (vướng giấy phép của từng phông).
- **Kiểm tra trước giờ (`Preflight`):** thêm phép kiểm "Máy con <tên> còn thiếu N media", "thiếu phông", "khác phiên bản", "chưa nối".

## 6. Độ bền (theo `plans/do-ben/README.md` mục 5)

| Sự cố | Máy con | Máy chủ |
| --- | --- | --- |
| Rớt mạng, rút dây | Giữ cảnh đang chiếu, video đang phát vẫn chạy; thử nối lại 0,5, 1, 2, 4 giây rồi 5 giây một lần mãi; nối lại là lấy cảnh hiện tại | Chấm máy con chuyển vàng sau 3 giây, đỏ sau 10 giây; cảnh báo nhẹ; không gì khác bị ảnh hưởng |
| Máy chủ sập hoặc thoát | Giữ khung cuối (cùng ý với Màn chắn). `bye` có chủ ý thì theo cài đặt "Khi máy chủ thoát": giữ hình (mặc định) hoặc về đen | Mở lại: `epoch` mới, máy con tự nhận cảnh mới |
| Máy con sập | Màn chắn của chính máy con giữ khung cuối và mở lại ứng dụng; vào thẳng chế độ máy con, tự nối | Chấm đỏ rồi xanh lại |
| Máy con chậm, nghẽn | Chỉ áp cảnh mới nhất, bỏ cảnh cũ dồn lại | Hàng đợi có trần, cắt bằng `resync`; không bao giờ chờ máy con |
| Thiếu media, tệp hỏng | Mục 4.2 điều 4; tệp giải mã hỏng thì xoá khỏi bộ đệm và tải lại một lần | Hiện "thiếu 2 media" ở dòng máy con |
| Hai máy khác bản | Giữ hình, báo "khác phiên bản" | Cảnh báo, kèm nút mở hướng dẫn cập nhật |
| Rút màn của máy con | `OutputRouter` sẵn có: cắm lại là về đúng vai | Dòng màn đó chuyển "đã rút" |
| Gói tin hỏng, yêu cầu lạ | Bỏ, đếm, không ném lỗi | Trả mã HTTP, không làm hỏng máy chủ web |

Mọi bộ đệm có trần; không `try!`, `fatalError`, ép mở; test với cảnh hỏng, tệp cụt, tệp sai số byte, luồng SSE đứt giữa dòng.

## 7. Chia PR

Hai chuỗi: Linux (TM.1 đến TM.4, làm ngay, không cần Mac) và Mac (TM.5 đến TM.7, sau khi mẫu được duyệt).

| PR | Nơi chạy | Nội dung | Tiêu chí nghiệm thu chính | Ngày |
| --- | --- | --- | --- | --- |
| **TM.0** (PR này) | Tài liệu | Kế hoạch này, CHECKLIST | CI xanh | xong |
| **TM.0m** | Mẫu HTML | `design/nodes.html`: Cài đặt › Máy con (danh sách, yêu cầu ghép, gán vai từng màn, tiến độ chép media), chấm máy con trên thanh công cụ, cửa sổ của máy con, màn ghép hiện mã trên đầu ra. Cỡ 1280, 1512, 1920, giao diện tối | Phuoc duyệt | 1,5 |
| **TM.1** | Linux | Target `NodeSync`: kiểu giao thức (`NodeEvent`, `NodeReport`, `NodeAssignment`, phiên bản giao thức), `ClockEstimator`, `NodeSceneGate` (thứ tự, cảnh hỏng, thay lớp thiếu media, soát mục `input`), `NodeReconnectPolicy`; `SSEParser` (đọc luồng SSE phía khách) ở `LocalWeb` | Cảnh tới sai thứ tự, trùng, khác `epoch`, hỏng đều cho kết quả đúng; đồng hồ giả lệch 3 giây, nhiễu 20 ms: ước lượng sai dưới 2 ms sau 8 mẫu; bộ đọc SSE chịu cắt byte ở mọi vị trí | 2,5 |
| **TM.2** | Linux | Phía máy chủ: `NodeRegistry` (yêu cầu ghép, mã, giới hạn lần sai, mã thiết bị, lưu dạng `Codable`), `NodeHub` (phát cảnh theo Đầu ra đích, bảng tình trạng `NodeStatus`), `NodeRouter` (bảng đường `/node/…`); `docs/giao-thuc-may-con.md` | Ghép đúng, sai, hết hạn, thu hồi; máy con chỉ nhận cảnh của vai được gán; máy con chậm nhận `resync`; không mã thiết bị thì `401` | 2,5 |
| **TM.3** | Linux | Media: `MediaManifest`, `MediaSyncPlanner` (thứ tự tải, nối tiếp, dọn bộ đệm), `NodeMediaStore` (tệp `.part`, đổi tên khi đủ, chỉ mục), đọc tiêu đề `Range` | Tệp cụt, sai số byte, đứt giữa chừng rồi nối tiếp; không dọn tệp đang cần; 10 000 mục lập kế hoạch dưới 50 ms | 2 |
| **TM.4** | Linux | `NodeClient` (máy trạng thái phía máy con: tìm, ghép, nối, nhận, báo cáo) và công cụ `node-replay`: một máy chủ và vài máy con chạy trong bộ nhớ với đồng hồ giả, kịch bản trễ, mất gói, đứt nối; so tệp mẫu trong `scripts/check.sh` | Kịch bản mẫu (ghép, đổi 50 cảnh, đứt 5 giây, máy chủ mở lại, thu hồi) cho kết quả y tệp mẫu | 2 |
| **TM.5** | Mac | Máy chủ: gắn `NodeRouter` vào `LocalWebServer`, quảng bá Bonjour, `NodeBridge` nối `AppSceneSink` với `NodeHub`, phục vụ tệp media ở nền, cất máy con đã ghép vào Keychain, thẻ Cài đặt › Máy con và chấm trạng thái (theo mẫu), cảnh báo qua `WarningCenter`, phép kiểm trong Kiểm tra trước giờ | Thử tay: ghép, gán vai, gỡ; máy con giả lập bằng `node-replay` nối vào ứng dụng thật | 3,5 |
| **TM.6** | Mac | Chế độ máy con: `AppSettings.appMode`, `NodeSession` (Bonjour, `URLSession`), `NodeMediaLocator`, đầu ra qua `RenderEngine` và `OutputRouter`, màn ghép, cửa sổ tình trạng, Màn chắn, tự mở khi đăng nhập | Thử tay trên hai máy: MacBook làm máy con của Mac mini (hoặc ngược lại); rút dây mạng, tắt máy chủ, rút màn | 3,5 |
| **TM.7** | Mac | Video khớp vị trí theo `startedAt` và đồng hồ (chỉnh nhẹ tốc độ khi lệch quá 40 ms, tua khi lệch quá 500 ms), tiếng của máy con tắt mặc định, "Đổi đồng khung", đo hai máy quay chậm 240 khung mỗi giây | Chữ lệch không quá 1 khung; video lệch không quá 2 khung sau 10 phút | 2 |

Đợt sau, mỗi mục một đặc tả riêng trước khi code:

- **TM.8 Đầu ra thêm:** máy con có Cảnh đầu ra riêng (màn sảnh chỉ có lời, màn ngang dài). Cần `ScenePublication` và `ShowState.looks` nhận thêm đầu ra ngoài ba Đầu ra đích: đụng tệp nguy hiểm, có migration.
- **TM.9 Chuyển tiếp Nguồn vào:** máy chủ nén H.264 (VideoToolbox, không thư viện ngoài) hình của từng nguồn Zoom, camera đang lên màn; máy con giải nén thành Nguồn vào cùng mã. Đo tải trên Mac mini trước khi chốt.
- **TM.10 Phụ đề hiệu ứng trên máy con:** phụ đề hai chiều vẽ bằng lớp Core Animation ngoài `RenderScene`, nên máy con chưa có; gửi thêm khung phụ đề qua sự kiện `captions`. Cần để giữ đúng quy tắc "máy con chiếu lại màn LED thì giống hệt màn LED".
- **TM.13 Nhạc nền trên máy con:** lớp Âm thanh của máy chủ phát trên máy con, khớp vị trí, theo công tắc "Tiếng trên máy con" (Phuoc chọn "b" 2026-12-21): [TM.13-nhac-nen-tren-may-con.md](TM.13-nhac-nen-tren-may-con.md).
- **TM.11 Máy dự phòng nóng (ĐC12):** máy con được đánh dấu dự phòng giữ bản sao thư viện, trạng thái, cài đặt, nhận điều khiển khi máy chính hỏng: [TM.11-may-du-phong-nong.md](TM.11-may-du-phong-nong.md) (đặc tả 2026-12-22).
- **TM.3b** máy con tải thẳng từ NAS; **đề xuất** kênh TLS, tự chép phông, phương án C trang web toàn màn hình.

## 8. Thuật ngữ đề xuất (thêm vào `docs/thuat-ngu.md` ở TM.1; tệp nguy hiểm, chỉ thêm dòng)

| Khái niệm | Tên trên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Máy đang điều khiển buổi nhóm, phát cảnh cho các máy khác | Máy chủ | `NodeHub`, `masterID` | Server, master |
| Máy Mac nhận cảnh từ máy chủ và tự dựng hình ra màn của nó | Máy con | `Node` | Nút trình chiếu, client, slave |
| Cách chạy của ứng dụng trên máy con | Chế độ máy con | `AppMode.node` | Node mode |
| Việc nối một máy con với máy chủ bằng mã 6 số | Ghép máy con | `NodeRegistry` | Pair |
| Danh sách media và phông máy con cần có | Danh sách cần có | `MediaManifest` | Manifest |

`docs/kien-truc.md` mục 7 đang gọi "nút trình chiếu"; TM.1 sửa mục đó theo bảng này và theo các điểm đã đổi (thời điểm áp, chiều ghép, một đường tải, chưa TLS).

## 8b. Đặc tả TM.10: phụ đề hiệu ứng trên máy con (2026-12-18)

**Vì sao:** phụ đề hai chiều kiểu lớp hiệu ứng (`CaptionStyle.overlay`) vẽ bằng Core Animation ngoài `RenderScene` (`App/TrinhChieu/Interpretation/CaptionOverlay.swift`), nên máy con chiếu lại màn LED đang thiếu phụ đề. Trái quy tắc "máy con chiếu lại màn LED thì giống hệt màn LED". Các kiểu phụ đề khác (Hai cột, Khối) đã nằm trong `RenderScene` nên không cần làm gì.

**Ba cách đã cân nhắc**

| Cách | Ưu | Khuyết |
| --- | --- | --- |
| A. Gửi đúng đầu vào của `CaptionOverlay.update` qua sự kiện `captions`, máy con chạy cùng lớp `CaptionOverlay` (**chọn**) | Hình và hiệu ứng y hệt vì cùng một đoạn mã vẽ; gói tin vài trăm byte; không đổi `RenderScene` | Hiệu ứng bắt đầu trễ hơn máy chủ đúng bằng độ trễ mạng (vài ms trong mạng nội bộ) |
| B. Ở máy con đổi sang kiểu Hai cột trong `RenderScene` | Không thêm sự kiện | Hình khác màn LED (mất kính mờ, hiệu ứng), trái quy tắc |
| C. Truyền hình lớp phủ dạng video | Giống tuyệt đối | Nặng máy, cần bộ nén, thuộc TM.9 |

**Giao thức (tương thích ngược, không đổi `proto`):** sự kiện SSE mới `captions`, chỉ gửi cho máy con có màn được gán Đầu ra chính:

```json
{"vi":["…"],"en":["…"],"only":"vi","paragraph":true,
 "placement":{"frame":{"x":0,"y":0,"width":0,"height":0},"canvas":{"width":3840,"height":2160}}}
```

`only` vắng là hai chiều; `placement` vắng là ẩn lớp phủ (phụ đề đang ẩn); gói `{"off":true}` là bỏ hẳn lớp phủ (tắt phiên dịch, đổi kiểu). Máy con mới nối nhận ngay gói hiện tại (sau `scene`). `NodeHub` giữ gói mới nhất, gộp khi máy con chậm (chỉ gói cuối có nghĩa), không tính vào `revision` của cảnh. Máy con cũ bỏ qua sự kiện lạ.

**Máy chủ:** `InterpretationController.refreshOverlay` là điểm duy nhất vẽ lớp hiệu ứng; ngay tại đó (và ở mọi chỗ `overlay.clear()`) đưa cùng dữ liệu cho `NodeBridge`. Máy con tắt thì không tốn gì.

**Máy con:** `NodeModeController` giữ một `CaptionOverlay`, gọi `update(…, on: engine.overlayHosts(for: .program))` khi nhận `captions`, cho cả cửa sổ đầu ra lẫn ô xem trước trong cửa sổ máy con. Mất máy chủ: phụ đề đang hiện tự trôi mờ sau 10 giây (không để chữ cũ đứng mãi trên màn), hình nền vẫn giữ khung cuối. Nhận `bye` hay bị thu hồi: bỏ lớp phủ. Đổi vai màn khỏi Đầu ra chính: bỏ lớp phủ ở màn đó.

**Phần thuần ở lõi (`NodeSync`, test trên Linux):** kiểu `NodeCaptions` (Codable, mã hoá ổn định), chỗ giữ và gộp trong `NodeHub`, lọc theo vai, phát lại cho máy con mới nối, xử lý ở `NodeClient` (sự kiện ra tầng ứng dụng), quy tắc tự mờ khi mất máy chủ (`NodeCaptionExpiry`: vào là mốc giờ nhận gói cuối và tình trạng nối, ra là giữ hay bỏ), thêm kịch bản vào `NodeSimulation` nếu không đổi tệp mẫu hiện có.

**Nghiệm thu:** test lõi cho mã hoá, lọc vai, gộp, phát lại, tự mờ; thử tay: bật phiên dịch hai chiều trên máy chủ, màn máy con (vai Đầu ra chính) có phụ đề kính mờ y màn LED; ẩn phụ đề, đổi một chiều, đổi kiểu đoạn văn đều theo; rút mạng thì chữ mờ sau 10 giây.

**Chưa làm ở TM.10:** "Đổi đồng khung" (nay làm ở TM.7b, `TM.7b-doi-dong-khung.md`) và ô nhập địa chỉ máy chủ cần mẫu giao diện mới (mẫu đã duyệt không có), gom vào một mẫu bổ sung khi Phuoc thử xong hai máy.

## 9. Câu hỏi cần bạn (Phuoc) trả lời

Phần lõi Linux không phụ thuộc các câu này. Phần Mac và thứ tự đợt sau thì có.

1. **Máy con sẽ là máy gì, mấy máy?** **Phuoc chọn 2026-12-17: máy Mac, hình giống hệt LED (phương án A).** Số máy còn là giả định: một đến hai máy Mac Apple Silicon (MacBook Pro M1 Pro làm máy con đầu tiên để thử), nối dây mạng. Nếu bạn định dùng thiết bị rẻ không phải Mac thì phương án C phải lên trước.
2. **Máy con chiếu gì trước tiên?** Giả định: chiếu lại màn LED hoặc màn hình nhắc ở một vị trí khác. Nếu việc đầu tiên bạn cần là một màn có bố cục riêng thì TM.8 lên ngay sau TM.6.
3. **Zoom và camera có cần hiện trên máy con ngay không?** Giả định: chưa, làm ở TM.9 sau khi phần chính chạy ổn.

## 10. Việc cho coordinator khi nhận tệp này

- Mở thread mẫu TM.0m (Sonnet 5.5 hoặc Opus 5.5) khi chuỗi mẫu rảnh; Phuoc duyệt xong mới mở TM.5, TM.6.
- TM.5, TM.6 đụng `LocalWebServer`, `OutputRouter`, `AppEnvironment`: tránh chạy cùng lúc với PR khác đang sửa ba tệp đó (camera TV.1 PR 2, ảnh thử N6 PR 2).
- TM.6 cần hai máy Mac cùng lúc để thử; báo Phuoc trước một buổi.
