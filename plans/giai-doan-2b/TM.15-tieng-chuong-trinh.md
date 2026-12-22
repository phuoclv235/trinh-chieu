# TM.15 Tiếng chương trình trên máy con (gửi tiếng Wing đi, có công tắc)

Fable 5.2, 2026-12-22. **Nguồn:** Phuoc 2026-12-22 07:02 giờ VN "Chức năng on off gửi tiếng wing đi"; Phuoc 2026-12-22 07:03 chọn phương án B của [phong-nhom-phu-tu-xa.md](phong-nhom-phu-tu-xa.md) (máy con từ xa, tiếng chương trình từ bàn Wing). **Code:** Opus 5.5. **Đọc trước:** [TM.9](TM.9-chuyen-tiep-nguon-vao.md) (khuôn luồng bản ghi), [TM.13](TM.13-nhac-nen-tren-may-con.md) (nhạc nền tự phát), `Packages/TrinhChieuCore/Sources/NodeSync/CLAUDE.md`, `App/TrinhChieu/Outputs/RecordingAudioCapture.swift` (khuôn bộ thu), `plans/do-ben/README.md` mục 5.

Một đặc tả dùng chung cho máy con trong mạng nội bộ và phòng phụ ở xa. Không thêm thư viện ngoài. Không sửa `ShowState.swift`, `ShowCommand.swift`, `RenderScene.swift`, `CoreModel/Document/*`. Không tăng `NodeProtocolVersion.current`.

## 1. Việc cần giải

Máy con hiện chỉ tự phát tiếng của video, clip và nhạc nền (TM.13) từ tệp đã chép. Tiếng micro giảng, MC, ban nhạc, tiếng Zoom về đều nằm trên bàn Wing và không sang máy con. Việc này: máy chủ thu **một cặp kênh của Wing** (bản trộn chương trình), nén, gửi liên tục cho máy con; máy con phát ra loa. Có **một công tắc bật tắt ở máy chủ** để người điều khiển chủ động gửi hay ngừng gửi.

Ba cách đã cân:

| Cách | Ưu | Khuyết |
| --- | --- | --- |
| **A. Luồng AAC riêng qua `/node/`, máy con phát theo mốc giờ máy chủ (chọn)** | Dùng lại khuôn bản ghi và hàng chờ của TM.9; một bộ nén cho mọi máy con; có mốc giờ nên sau này khớp được với hình và chữ (TM.16); 256 kb/s, mạng nào cũng chịu được | Trễ 0,2 giây trong mạng nội bộ; phải tự bù trôi đồng hồ giữa hai máy |
| B. PCM không nén | Trễ thấp hơn khoảng 60 ms, không lo trễ bộ nén | 1,5 Mb/s mỗi máy con; qua VPN dễ hụt; hai định dạng phải bảo trì |
| C. Ghép tiếng vào luồng hình của TM.9 | Một kết nối | Hình nghẽn kéo tiếng nghẽn theo; không có hình thì không có tiếng; trái nguyên tắc "tiếng được ưu tiên" |

## 2. Hành vi nhìn từ người dùng

- **Công tắc chính ở máy chủ: "Gửi tiếng chương trình"** (mặc định tắt). Tắt: máy chủ không thu, không nén, không gửi gì. Bật: gửi cho những máy con được đặt nhận. Bật tắt bằng: Cài đặt › Máy con, lệnh ⌘K "Gửi tiếng chương trình: bật / tắt", và một hành động gán được phím tắt (`ControlAction`, an toàn cho remote web). Nút bấm nhanh trên thanh công cụ theo mẫu TM.14m (`design/nodes.html` trạng thái `toolbar-audio`, chờ Phuoc duyệt). Phím gợi ý `⌃⌘G`.
- **Nguồn tiếng** chọn ở máy chủ: thiết bị + cặp kênh. Mặc định lấy đúng thiết bị và cặp kênh của "Tiếng gửi lên Zoom" (bus "ZOOM DI" của Wing), nên bật là có tiếng mà chưa phải chỉnh gì trên bàn. Khi có bus riêng cho phòng phụ thì đổi cặp kênh ở đây.
- **"Tiếng trên máy con"** đổi từ công tắc thành ba lựa chọn: **Tắt** · **Tự phát tiếng clip và nhạc nền** (hành vi TM.7, TM.13 hôm nay) · **Tiếng chương trình từ máy chủ**. Hai lựa chọn sau loại trừ nhau: máy con nhận tiếng chương trình thì không tự phát tiếng clip, nhạc nền (tiếng đó đã nằm trong bản trộn Wing; phát cả hai là nghe hai lần).
  - PR đầu: một lựa chọn chung cho mọi máy con (thay đúng chỗ công tắc cũ). Giao thức đã mang lựa chọn **theo từng máy con**; giao diện chọn riêng từng máy chờ mẫu TM.14m.
- Máy con phát ra thiết bị tiếng mặc định của máy. Chọn thiết bị ra ở cửa sổ máy con chờ mẫu TM.14m; trước đó có khoá `UserDefaults` `TCNodeProgramAudioDevice` (UID thiết bị).
- Dòng tình trạng ở máy chủ (cùng khối Cài đặt): "Đang gửi tới N máy con" · "Chưa có tín hiệu từ Wing" · "Không thấy thiết bị tiếng" · "Đã bật, chưa máy con nào nhận". Thiết bị mất là một cảnh báo nhẹ ở thanh cảnh báo (qua `NodeWarningGate`, ân hạn 15 giây).
- Cảnh báo cố định cạnh lựa chọn: "Phòng nghe được loa hội trường thì đừng bật: tiếng tới chậm khoảng 0,2 giây sẽ thành tiếng vọng."

## 3. Giao thức (lõi `NodeSync`, tệp mới `NodeProgramAudio.swift`, tệp nguy hiểm)

### 3.1 Tuỳ chọn theo máy con

- `NodeOptions` thêm trường tuỳ chọn `audioSource`: `"off"`, `"local"`, `"program"` (`NodeAudioSource`). Giữ nguyên trường `audio` cũ: máy chủ mới luôn ghi `audio = (audioSource == .local)` để máy con bản cũ chạy như trước. Máy con mới đọc `audioSource` nếu có, thiếu thì suy từ `audio`. Giá trị lạ về `off`.
- `NodeHub` cho đặt tuỳ chọn riêng từng máy con: `setOptions(_:for: NodeID?)` (`nil` là mặc định chung; máy có bản riêng nhận bản riêng). Sự kiện `config` gửi riêng theo máy khi bản của máy đó đổi; lời chào dùng bản của máy đó.
- `NodeAudioSync.shouldPlay` (TM.13) và tiếng video đọc `audioSource == .local`.

### 3.2 Sự kiện `programAudio`

- Thân `NodeProgramAudio { on: Bool, codec: "aac", sampleRate: 48000, channels: 2, bitrate: 256000, delayMs: Int }`. `on == false` hay thiếu sự kiện: không có luồng.
- `NodeHub.setProgramAudio(_:)`: giữ bản mới nhất, bỏ bản trùng, phát mọi máy con, có trong lời chào (sau `audio`) và trong `GET /node/scene` (`NodeSceneSnapshot.programAudio`, tuỳ chọn). Máy con bản cũ bỏ qua sự kiện lạ.
- `delayMs` là độ trễ phát máy chủ đề nghị (mục 4.2). Trong mạng nội bộ mặc định 200. TM.16 sẽ đặt riêng theo máy con cho đường xa; PR này để sẵn trường, một giá trị chung.

### 3.3 Đường `GET /node/program-audio`

- Cần mã thiết bị, kiểm như `GET /node/input/<id>`. Trả `200`, `Content-Type: application/x-trinhchieu-audio`, thân là luồng bản ghi vô hạn. Công tắc tắt hay nguồn chưa chạy: `404`. Máy con này không ở chế độ `program`: `409`. Quá 2 kết nối cho một máy con hay quá 16 kết nối cả hệ thống: `503` kèm `Retry-After`. Kết nối mới của cùng máy con thay kết nối cũ.
- Bản ghi dùng lại đúng phần đầu 14 byte của TM.9 (`NodeInputRecord`: loại, cờ, `pts` mili giây theo giờ máy chủ, độ dài) và bộ đọc `NodeInputRecordParser`. Thân theo loại:
  - `type 1` **cấu hình**: `version` (1 byte, = 1) · `sampleRate` (4 byte) · `channels` (1 byte) · `frameSamples` (2 byte, 1024) · `codecDelaySamples` (2 byte) · độ dài (2 byte) + AudioSpecificConfig của AAC. Đứng đầu luồng và mỗi khi bộ nén mở lại.
  - `type 2` **khung**: `sampleIndex` (8 byte, số thứ tự mẫu đầu tiên của khung, đếm liên tục từ lúc bộ nén mở) + một gói AAC thô. `pts` là giờ máy chủ lúc mẫu đầu tiên của khung được thu.
  - `type 3` **nhịp**: không thân, mỗi 2 giây khi không có khung (nguồn mất).
  - `type 4` **đứt quãng**: không thân. Máy chủ vừa bỏ khung (hàng chờ đầy) hay bộ thu vừa chạy lại; máy con xoá bộ đệm, neo lại mốc.
- Trần thân 64 KB (khung AAC thật dưới 2 KB); quá là luồng hỏng, đóng và nối lại.
- `NodeProgramAudioFanout` (khuôn `NodeInputFanout`): giữ cấu hình mới nhất cho kết nối mới; mỗi kết nối một hàng chờ; hàng chờ quá 1,5 giây tiếng hay 256 KB thì **bỏ sạch hàng chờ, chèn `đứt quãng`** rồi gửi tiếp từ khung mới nhất (tiếng cũ không có giá trị; không bao giờ để trễ cộng dồn).

## 4. Phần thuần của việc phát (lõi, test trên Linux)

### 4.1 Neo mốc

`NodeProgramAudioClock`: từ các cặp (`sampleIndex`, `pts`) nhận được, ước lượng giờ máy chủ của mẫu 0 bằng trung vị 32 khung gần nhất của `pts − sampleIndex / sampleRate` (khử làm tròn mili giây và rung của bộ thu). Giờ phát của mẫu n theo đồng hồ máy con = `ClockEstimator.toLocal(giờ máy chủ của mẫu n) + delay − codecDelay`. Chưa có đồng hồ (dưới 4 mẫu đo): phát theo giờ nhận của khung đầu + `delay`, chuyển sang mốc thật khi đồng hồ sẵn sàng (một lần neo lại có mờ).

### 4.2 Độ trễ phát

`delay` = `delayMs` máy chủ gửi, kẹp trong 80 đến 3000 ms. Mặc định mạng nội bộ 200 ms. Đây là chỗ TM.16 gắn độ trễ phát chung D.

### 4.3 Quyết định mỗi lần bộ phát xin mẫu

`NodeProgramAudioPlanner.next(now:bufferedFrom:bufferedTo:outputPosition:)` trả một trong:

- **phát** kèm tỉ lệ tốc độ: sai lệch giữa vị trí đang phát và vị trí phải phát dưới 5 ms thì 1,0; 5 đến 80 ms thì chỉnh tốc độ tối đa ±0,5% (không nghe ra) cho tới khi dưới 2 ms. Đây là cách bù trôi đồng hồ giữa card tiếng hai máy.
- **neo lại**: lệch quá 80 ms, hay nhận `đứt quãng`. Mờ xuống 20 ms, nhảy tới đúng vị trí, mờ lên 20 ms.
- **im**: bộ đệm hết (khung chưa tới hay tới muộn hơn mốc phát). Mờ xuống 20 ms rồi phát im lặng. Có lại thì neo lại.
- Khung có giờ phát đã qua bị bỏ, đếm vào `lateFrames`.

### 4.4 Sức khoẻ luồng

`NodeProgramAudioHealth`: số lần hết đệm, khung muộn, lần neo lại trong 60 giây gần nhất; mức đệm hiện tại (ms). Máy con đưa vào `NodeReport` (trường tuỳ chọn `programAudio`: `state` `playing` · `silent` · `off` · `noDevice`, `bufferMs`, `underruns`), máy chủ hiện ở dòng máy con và dùng cho cảnh báo "Máy con X không nhận được tiếng" (ân hạn 15 giây).

### 4.5 Máy trạng thái phía máy con

`NodeClient` ra việc `.programAudio(NodeProgramAudio?)` (chỉ bản cuối mỗi khối byte). `NodeProgramAudioSubscription` (thuần): mở đường khi `audioSource == .program` và `on == true` và pha `online`; đóng ngay khi một trong ba điều kiện hết; lỗi nối lại theo `NodeReconnectPolicy`; im quá 6 giây (không khung, không nhịp) là đứt.

## 5. Máy chủ (Mac, `App/TrinhChieu/Nodes`)

- `NodeProgramAudioCapture`: một `AVAudioEngine` riêng trên thiết bị và cặp kênh đã chọn, theo khuôn `RecordingAudioCapture` (không sửa `ZoomAudioCapture`, không dùng chung engine với nó). Lấy stereo 48 kHz float; thiết bị chạy tần số khác thì đổi bằng `AVAudioConverter`. Bộ đệm thu 256 hoặc 512 mẫu. Mốc giờ của mỗi khối lấy từ `AVAudioTime.hostTime` đổi sang giờ máy chủ (cùng đồng hồ mà `/node/clock` trả).
- `NodeProgramAudioEncoder`: `AVAudioConverter` sang AAC-LC 48 kHz stereo 256 kb/s, chạy ở hàng đợi riêng, không trên luồng thu thời gian thực (luồng thu chỉ chép vào vòng đệm không khoá). Ghi `codecDelaySamples` thật của bộ nén vào bản ghi cấu hình (đọc `primeInfo`; không đọc được thì 2112).
- **Chỉ chạy khi cần:** công tắc bật **và** có ít nhất một máy con đang nối ở chế độ `program`. Không thì engine dừng hẳn (không giữ thiết bị, không tốn CPU). Điều kiện đổi thì mở hay đóng trong 0,5 giây, có chống rung 2 giây khi đóng.
- Thiết bị theo định danh (UID), như các bộ thu khác: rút ra thì báo `on: false` cho máy con, giữ công tắc ở trạng thái bật; cắm lại thì tự chạy tiếp, không cần bấm gì. Dùng `DeviceIncidentTracker` sẵn có.
- Tín hiệu im dưới −70 dBFS quá 10 giây: dòng tình trạng "Chưa có tín hiệu từ Wing" (vẫn gửi; không tự tắt).
- Công tắc, thiết bị, cặp kênh lưu trong `NodeHostSettings` (trường mới tuỳ chọn, đọc khoan dung; cài đặt cũ đọc được): `programAudioOn`, `programAudioDeviceUID`, `programAudioPair` (`ChannelPair?`, `nil` là theo "Tiếng gửi lên Zoom"), `audioSource` (thay `nodeAudio`; đọc cài đặt cũ: `nodeAudio == true` thành `.local`), `audioSourceByNode` (`[NodeID: NodeAudioSource]`).
- Tập dượt không ảnh hưởng: đây là tiếng thật từ bàn trộn, không phải tiếng của ứng dụng.
- Nhật ký: mã module `node`.

## 6. Máy con (Mac, `App/TrinhChieu/NodeMode`)

- `NodeProgramAudioPlayer`: mở đường bằng `URLSession` (luồng byte, khuôn `NodeInputReceiver`), giải mã AAC bằng `AVAudioConverter` ở hàng đợi riêng, đẩy vào vòng đệm; phát bằng `AVAudioEngine` với `AVAudioSourceNode` kéo mẫu từ vòng đệm theo quyết định của `NodeProgramAudioPlanner` (đổi tốc độ nhỏ bằng nội suy tuyến tính trong khối kéo mẫu là đủ ở ±0,5%).
- Chế độ `program`: tắt tiếng video, clip và dừng nhạc nền tự phát (TM.13) trên máy con đó. Về `local` hay `off`: dừng bộ phát, đóng đường.
- Mất máy chủ hay đứt đường: mờ xuống rồi im; nối lại tự phát tiếp. Không bao giờ phát lặp khối cuối.
- Thiết bị ra rút ra: im, báo `noDevice`; cắm lại phát tiếp (theo UID nếu đã chọn, không thì thiết bị mặc định mới của hệ thống).
- Cửa sổ máy con thêm một dòng chữ (không cần mẫu mới, cùng kiểu dòng "Đang nhận N nguồn hình"): "Tiếng chương trình: đang phát" · "đang chờ tín hiệu" · "máy chủ đang tắt gửi".

## 7. Độ bền (theo `plans/do-ben/README.md` mục 5)

- Lỗi của đường tiếng chỉ làm im tiếng chương trình trên máy con đó. Cảnh, hình, máy chủ không bị ảnh hưởng. Máy chủ không bao giờ chờ máy con (hàng chờ có trần, bỏ sạch khi đầy).
- Mở thiết bị, mở bộ nén, giải mã đều ở nền có thời hạn 8 giây; quá hạn là lỗi của lớp tiếng, thử lại theo nhịp `NodeReconnectPolicy`.
- Không `try!`, `fatalError`, ép mở. Luồng thu và luồng kéo mẫu thời gian thực không cấp phát, không khoá, không ghi nhật ký.
- Bản ghi hỏng, loại lạ, cắt giữa chừng: bộ đọc của TM.9 đã chịu; thêm test cho thân cấu hình tiếng hỏng.

## 8. Test

- **Lõi (Linux):** mã hoá và đọc khoan dung `NodeProgramAudio`, `audioSource` (máy chủ cũ với máy con mới, máy chủ mới với máy con cũ); `setOptions(_:for:)` gửi đúng máy; lời chào và `GET /node/scene` có `programAudio`; bảng mã trạng thái của đường mới (401, 404, 409, 503); bản ghi cấu hình và khung qua lại, cắt byte mọi vị trí; hàng chờ bỏ sạch và chèn `đứt quãng`; neo mốc với nhiễu hạt giống cố định (rung 0 đến 30 ms, làm tròn mili giây); planner: trôi +200 ppm trong 10 phút không neo lại lần nào và lệch giữ dưới 5 ms, hết đệm thì im rồi phát lại đúng vị trí, khung muộn bị bỏ, lệch 100 ms thì neo lại; máy trạng thái mở đóng đường; `node-replay` thêm bước `program-audio` và tệp mẫu.
- **Mac:** bộ nén rồi bộ giải mã vòng kín trên tín hiệu sin (đủ mẫu, lệch đúng `codecDelaySamples`); bộ thu dừng khi không còn máy con `program`; cài đặt cũ có `nodeAudio` đọc thành `.local`.
- **Đo tay hai máy (ghi số vào PR):** tiếng gõ một phát vào micro, thu loa máy chủ và loa máy con bằng một điện thoại, đo lệch (đích 200 ms ± 15 ms trong mạng nội bộ); chạy 30 phút đếm số lần hết đệm và neo lại (đích 0).

## 9. Chia PR

| PR | Nội dung | Nơi chạy |
| --- | --- | --- |
| **PR 1** | Lõi: `NodeProgramAudio.swift` (sự kiện, bản ghi, fanout, neo mốc, planner, sức khoẻ, máy trạng thái), `NodeOptions.audioSource`, `NodeHub.setOptions(_:for:)`, `setProgramAudio`, đường trong `NodeRouter` và `NodeConnection`, `NodeClient`, `NodeReport`, `node-replay`, `docs/giao-thuc-may-con.md`, bản đồ mã | Linux |
| **PR 2** | Mac: bộ thu, bộ nén, phục vụ đường; bộ phát ở máy con; cài đặt (công tắc, nguồn, ba lựa chọn chung), lệnh ⌘K, `ControlAction`; dòng tình trạng; danh sách thử tay và số đo | Mac |
| **PR 3** | Giao diện theo mẫu TM.14m sau khi Phuoc duyệt: lựa chọn tiếng riêng từng máy con, nút bấm nhanh ở màn Trực tiếp, chọn thiết bị ra và đồng hồ mức ở cửa sổ máy con | Mac |

Danh sách thử tay của PR 2 (trên hai máy): bật công tắc khi chưa có máy con (không thu); máy con chọn Tiếng chương trình, nghe tiếng Wing sau khoảng 0,2 giây; tắt công tắc, máy con im trong 0,5 giây; phát một clip có tiếng, máy con chỉ nghe một lần; rút cáp USB Wing rồi cắm lại, tiếng tự về; rút dây mạng máy con 10 giây rồi cắm lại, tiếng tự về không lặp; đổi cặp kênh nguồn khi đang gửi; thoát máy chủ, máy con im không rè.

## 10. Giới hạn đã biết và việc để sau

- Trễ khoảng 0,2 giây: không dùng cho phòng nghe được loa hội trường chính.
- Hình camera qua TM.9 hiện ngay khi nhận còn tiếng trễ theo `delayMs`: trong mạng nội bộ lệch môi khoảng 50 đến 120 ms (tiếng chậm hơn hình, dạng lệch tai người dễ chấp nhận). Khớp hẳn là việc của TM.16 (mốc phát chung).
- Một bản trộn stereo. Nhiều kênh để phòng phụ tự trộn: để sau khi có nhu cầu thật.
- Giảm trễ bằng AAC-ELD hay PCM cho mạng nội bộ: để sau, khi có số đo.
- Số trễ của bộ nén AAC trên macOS (`codecDelaySamples`) phải đo ở PR 2; con số 2112 là giá trị quen dùng, cần xác nhận.
