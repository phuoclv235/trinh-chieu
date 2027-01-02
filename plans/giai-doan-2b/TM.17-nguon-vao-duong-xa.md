# TM.17 Nguồn vào chất lượng cao cho đường xa (1080p, tốc độ tự thích ứng)

Trạng thái: đặc tả code (Fable 5.2, 2026-12-22). Thuộc phương án B của `plans/giai-doan-2b/phong-nhom-phu-tu-xa.md` mục 5.4. Dựa trên TM.9 (chuyển tiếp Nguồn vào), TM.14 (`NodeLink`, `NodeLinkStats`, `NodeSendMeter`), TM.16 (`NodeInputPlayoutQueue`). Phuoc chưa cho tốc độ mạng hai đầu (hỏi 2026-12-21, coordinator dặn 2026-12-22 không chờ): mọi con số tốc độ dưới đây là **giả định, Cần xác nhận**, và đều là cài đặt hoặc tự thích ứng, không ghi cứng.

## 1. Việc cần giải

Phòng phụ xem camera hội trường trên màn lớn. TM.9 hôm nay nén mỗi nguồn một lần cho mọi máy con: H.264 720p30, 4 Mb/s (6 Mb/s cho Sân khấu), khung khoá mỗi 2 giây, đầy hàng chờ thì bỏ. Trên mạng nội bộ là đủ. Trên đường xa có ba vấn đề:

1. 720p phóng lên màn chiếu lớn thấy mềm. Phuoc muốn "trải nghiệm tốt nhất".
2. Tốc độ cố định: đường lên của hội trường hẹp hơn tổng các luồng thì hàng chờ bỏ dữ liệu liên tục, hình đứng từng nhịp 2 giây (chờ khung khoá).
3. Một bộ nén cho mọi máy con: hạ chất lượng vì đường xa thì máy con nội bộ cũng bị hạ theo.

TM.17: thêm **hồ sơ đường xa** cho mỗi nguồn (bộ nén thứ hai, HEVC, tới 1080p), tốc độ theo bậc và tự lên xuống theo đường truyền đo được, tiếng luôn được ưu tiên, nguồn phụ nhường nguồn chính.

Không làm: đổi đường truyền sang UDP hay QUIC (để sau khi có số đo thật, kế hoạch mục 5.5); sửa lỗi bằng gửi lại ở tầng ứng dụng (TCP đã gửi lại, D của TM.16 che thời gian đó).

## 2. Hành vi nhìn từ người dùng

1. Thẻ máy con đường xa, dòng "Hình gửi đi": ô chọn "Tự động (khuyến nghị)", "Tối đa 8 Mb/s", "6", "4", "2,5", "1,5". Tự động thì dòng "Mạng" ghi bậc đang chạy: "Camera chính 1080p · 6 Mb/s; Zoom 720p · 2,5 Mb/s".
2. Đường yếu: Hệ thống hạ bậc trong 2 giây, ghi "Đã hạ hình xuống 720p vì đường yếu". Đường ổn lại 30 giây thì tự lên từng bậc. Chữ, trang chiếu, tiếng không đổi.
3. Rất yếu: nguồn phụ (ô nhỏ, camera thứ hai) đứng ở khung cuối kèm nhãn nhỏ "tạm dừng" ở góc ô trên màn điều khiển của máy chủ (không vẽ nhãn lên màn phòng phụ); nguồn chính giữ ở bậc thấp nhất. Tiếng vẫn chạy.
4. Máy con nội bộ không đổi gì: vẫn hồ sơ TM.9.
5. Máy con bản cũ (chưa hiểu hồ sơ đường xa) nhận hồ sơ TM.9 như cũ.

## 3. Giao thức (lõi `NodeSync`; tệp nguy hiểm `NodeInputs.swift`, `NodeInputRecord.swift`)

### 3.1 Hồ sơ

```swift
public enum NodeInputProfile: String, Sendable, Hashable, Codable { case lan, far }
public enum NodeInputCodec: String, Sendable, Hashable, Codable { case h264, hevc }
```

- Đường `GET /node/input/<id>?profile=far`. Thiếu tham số, tham số lạ: `lan` (máy con bản cũ không đổi). Máy chủ không có hồ sơ `far` cho nguồn đó (chưa có máy con đường xa nào, hay bộ nén thứ hai bị giữ lại): `409`, máy con xin lại `lan`.
- Sự kiện `inputs`: `NodeInputItem` thêm trường tuỳ chọn `far: { width, height, fps, codec, bitrate, paused }` (đọc khoan dung; vắng là không có hồ sơ đường xa). Máy con `link == far` và thấy `far` thì mở `?profile=far`, không thì mở như cũ. `paused == true`: máy con giữ khung cuối của nguồn đó, đóng luồng, không tính là thiếu nguồn (`NodeSceneGate` coi như đang có hình).
- Bản ghi: loại mới `configHEVC = 5`, thân như `NodeInputConfig` với ba bộ tham số theo thứ tự VPS, SPS, PPS; khung HEVC dùng loại `frame = 2` sẵn có (dạng HVCC, mỗi NAL tiền tố độ dài 4 byte). Bộ đọc cũ bỏ loại lạ, nhưng máy con cũ không bao giờ xin hồ sơ `far` nên không gặp. Không tăng `NodeProtocolVersion`.
- Máy con báo khả năng trong `NodeReport` (trường tuỳ chọn `decode: { hevc: Bool, maxHeight: Int }`); máy chủ chỉ cấp `far` dạng HEVC cho máy báo `hevc == true`, không thì `far` dùng H.264 với cùng bậc cỡ hình và tốc độ nhân 1,5 (trần theo cài đặt).

### 3.2 Bậc (`NodeFarLadder`, thuần)

| Bậc | Cỡ, nhịp | HEVC | Ghi chú |
| --- | --- | --- | --- |
| 6 | 1080p30 | 8 Mb/s | Trần mặc định của "Tự động" khi đường cho phép |
| 5 | 1080p30 | 6 Mb/s | Bậc khởi đầu của nguồn chính |
| 4 | 1080p30 | 4 Mb/s | |
| 3 | 720p30 | 2,5 Mb/s | Bậc khởi đầu của nguồn phụ |
| 2 | 720p30 | 1,5 Mb/s | |
| 1 | 540p30 | 1,0 Mb/s | |
| 0 | 540p15 | 0,6 Mb/s | Sàn của nguồn chính |
| tạm dừng | khung cuối | 0 | Chỉ nguồn phụ |

Nguồn gốc nhỏ hơn bậc (camera 720p, hình Zoom 720p) thì không phóng to: lấy bậc cao nhất có cỡ không vượt nguồn. Đổi tốc độ trong cùng cỡ hình không dựng lại bộ nén (đặt lại `AverageBitRate` và `DataRateLimits`); đổi cỡ hình thì dựng bộ nén mới, phát bản ghi cấu hình rồi khung khoá.

Khung khoá của hồ sơ `far`: mỗi 2 giây như TM.9 (giữ để máy con vào giữa chừng nhanh và hồi sau khi hàng chờ bỏ dữ liệu); khi hàng chờ vừa bỏ dữ liệu thì ép khung khoá ngay ở khung kế (không chờ đủ 2 giây), tối đa một lần mỗi 500 ms.

### 3.3 Ngân sách và ưu tiên (`NodeFarBudget`, thuần)

Đầu vào: danh sách nguồn đang được máy con đường xa cần (`NodeInputPlanner` đã xếp hạng theo diện tích trên màn), trần tổng (cài đặt hoặc ước lượng của bộ điều khiển mục 4), tốc độ tiếng chương trình (256 kb/s, luôn trừ trước cùng 15% dư cho cảnh, phụ đề, báo cáo).

Luật chia:

1. Nguồn hạng nhất là **nguồn chính**; còn lại là nguồn phụ. Tối đa 2 nguồn ở cỡ 1080p cùng lúc; nguồn thứ ba trở đi trần bậc 3.
2. Cấp cho nguồn chính trước tới bậc khởi đầu, rồi nguồn phụ tới bậc khởi đầu, rồi phần dư nâng nguồn chính, sau đó nguồn phụ.
3. Thiếu: hạ nguồn phụ trước, từng bậc, tới "tạm dừng"; rồi mới hạ nguồn chính tới bậc 0. Nguồn chính không bao giờ tạm dừng.
4. Giữ ổn định: đổi hạng nguồn chính cần chênh diện tích 10% (đúng `stickiness` của TM.9), không đổi bậc quá một lần mỗi 2 giây cho một nguồn.
5. Chống nháy "tạm dừng": vào tạm dừng thì ngay; **ra** tạm dừng chỉ khi trần đủ cho nguồn chính ở bậc đang chạy cộng 1,3 lần tốc độ bậc 0 của nguồn phụ đó, liền 20 giây. Trong 20 giây đó phần dư không dùng để nâng nguồn chính quá bậc 3 (nếu không, luật 2 nuốt hết phần dư và ô nhỏ chạy rồi dừng lặp lại khi đường hồi). Nguồn phụ đã chạy lại thì theo luật 3 như thường.
6. Không nâng nguồn chính bằng cách tạm dừng một nguồn phụ đang chạy: khi trần leo lên, nguồn chính giữ bậc tới khi trần đủ cho bậc mới của nó cùng mọi nguồn phụ đang chạy (luật này đứng trên luật 2; mô phỏng 2026-12-22 cho thấy thiếu nó thì ô phụ vừa chạy lại đã bị đẩy vào tạm dừng). Khi trần **giảm** thì vẫn theo luật 3.

Nhiều máy con đường xa: một bộ nén `far` dùng chung mỗi nguồn; bậc lấy theo máy con yếu nhất đang xin nguồn đó. Giả định một phòng phụ (**Cần xác nhận**); từ hai phòng phụ có đường chênh nhau nhiều thì cần bộ nén theo từng phòng, để TM.17b sau khi có số đo tải trên Mac mini.

## 4. Bộ điều khiển tốc độ (`NodeFarRateController`, thuần, mỗi máy con một bộ)

Gọi mỗi giây với: `NodeLinkStats` máy con báo, `NodeLinkGrade`, số lần hàng chờ gửi của máy con đó bỏ dữ liệu trong giây qua (`NodeInputOutbox`, hàng chờ tiếng), `NodeSendMeter`, trần cài đặt. Trả trần tổng (bit/giây) cho `NodeFarBudget`.

- Khởi đầu: 6,5 Mb/s (đủ nguồn chính bậc 5 và tiếng), hoặc trần cài đặt nếu thấp hơn. **Cần xác nhận** theo tốc độ lên thật của hội trường.
- Giảm (không dưới 1 Mb/s) ngay khi có một trong các dấu hiệu. Sau mỗi lần giảm giữ nguyên ít nhất 5 giây.
  - **Dấu hiệu cứng** (hàng chờ bỏ dữ liệu; `stalls` tăng): trần mới = nhỏ hơn giữa trần × 0,7 và 0,85 × tốc độ thật gửi được, lấy **giây thấp hơn** trong 2 giây gần nhất (`NodeSendMeter`; lấy trung bình thì còn lẫn dữ liệu trước lúc rớt). Thời gian giữ 5 giây không chặn dấu hiệu cứng: hàng chờ còn bỏ dữ liệu thì được giảm cứng tiếp, cách lần giảm trước ít nhất 2 giây. Chỉ "hàng chờ bỏ dữ liệu" được giảm tiếp trong lúc giữ (`stalls` do máy con báo tới trễ nên vẫn chờ hết 5 giây); khoảng cách 2 giây cũng tính từ lúc nối lại. Nhờ vậy một bước là về đúng sức đường, không phải nhân 0,7 nhiều lần (mô phỏng của thread máy con 2026-12-22: chỉ nhân 0,7 thì đường tụt còn 3 Mb/s phải 12 giây mới về 720p).
  - **Dấu hiệu mềm** (mất gói dò: **vừa có thêm gói dò mất** kể từ lần gọi trước và lúc đó `lostRecent ≥ 3` hoặc `lostInRow ≥ 2`; đây là biến cố, không phải mức, vì gói mất còn nằm trong cửa sổ 60 lần dò rất lâu sau khi đường đã sạch; khứ hồi trung vị vượt 1,5 lần mức nền 60 giây trước): trần × 0,7.
  - **Không dùng `grade == weak` nguyên khối.** Mức khứ hồi tuyệt đối (ví dụ đường luôn trên 250 ms) không phải dấu hiệu nghẽn: chỉ so với mức nền của chính đường đó. `NodeLinkGrade` vẫn dùng để hiện nhãn "Đường yếu" như TM.14, không đổi.
- Tăng khi 30 giây liền không có dấu hiệu nào và tốc độ đang gửi đạt ít nhất 80% trần hiện tại (không tăng khi chưa dùng tới, tránh trần ảo): cộng 0,5 Mb/s mỗi 5 giây khi trần còn dưới 85% **mức tốt gần nhất** (trần cao nhất từng giữ được ít nhất 60 giây không giảm; một lần giảm không kéo nó xuống. Nó chỉ hạ còn 85% khi trần đã leo lại tới 85% của nó mà bị giảm trong vòng 60 giây, tức đường không còn chịu được mức cũ; nối lại sau mất liên lạc thì đặt lại), mỗi 10 giây khi đã trên mức đó. Không vượt trần cài đặt; "Tự động" trần 9 Mb/s cho một nguồn chính, 12 Mb/s tổng. Với số này đường hồi lại thì về 1080p sau khoảng 1 phút (30 giây chờ sạch, rồi khoảng 25 giây leo từ 2,5 lên 5 Mb/s).
- Mất liên lạc: về mức khởi đầu chia đôi khi nối lại, rồi tăng dần.
- Chép media (TM.14 mục 6) dừng khi bộ điều khiển vừa giảm trong 30 giây qua.

Tiếng chương trình không bao giờ bị hạ; khi trần dưới 1 Mb/s mọi nguồn phụ tạm dừng và nguồn chính ở bậc 0.

## 5. Máy chủ (Mac, `App/TrinhChieu/Nodes`)

- `NodeInputRelay`: mỗi nguồn tối đa hai bộ nén (`lan`, `far`). Bộ `far` chỉ dựng khi có ít nhất một kết nối `?profile=far`; đóng sau 5 giây không còn ai (đúng `closeDelay`).
- `NodeInputEncoder` nhận `codec`, cỡ, tốc độ; HEVC: `kCMVideoCodecType_HEVC`, `ProfileLevel` Main AutoLevel, `RealTime` bật, `AllowFrameReordering` tắt (không khung B, giữ trễ thấp), `MaxKeyFrameIntervalDuration` 2 giây, `DataRateLimits` 1,5 lần tốc độ trung bình trên cửa sổ 1 giây. Lấy bộ tham số bằng `CMVideoFormatDescriptionGetHEVCParameterSetAtIndex`. Trước khi viết mã tra tài liệu VideoToolbox hiện hành (Context7 hoặc trang Apple) cho các khoá này.
- Khung nguồn 1080p lấy từ đường dựng hình sẵn có của nguồn (camera đã thu 1080p30 theo TV.1; Zoom theo cỡ SDK giao). Thu nhỏ bằng bộ co của VideoToolbox (`PixelTransferSession`) hoặc để bộ nén tự co theo cỡ đích; không co trên luồng chính.
- Tải máy: bộ nén phần cứng của Mac mini M4 dùng chung với ghi hình (TG.1), nén TM.9 và Zoom. Giới hạn cứng: tổng điểm ảnh mỗi giây của mọi bộ nén do máy con dùng không quá tương đương 3 luồng 1080p30; vượt thì hồ sơ `far` của nguồn hạng thấp nhất trần bậc 3. `NodeInputRateGovernor` (rớt khung dựng hình thì 15 khung/giây) áp cho cả hai hồ sơ; khi nó hạ nhịp, hồ sơ `far` hạ thêm một bậc cỡ hình.
- **Số đo PR 0 (2026-12-22, MacBook Pro M1 Pro, công cụ VideoToolbox riêng, nguồn tổng hợp 1080p30, 60 giây):** 1 bộ HEVC 1080p 8 Mb/s đủ 1800/1800 khung, trễ nén trung bình 19,8 ms, p95 21 ms; 2 bộ HEVC đủ khung, trung bình 25 đến 26 ms, p95 35 ms; 2 bộ HEVC cùng H.264 720p 4 Mb/s và H.264 1080p 12 Mb/s (giả ghi hình) đủ khung, trung bình 64 đến 72 ms, p95 75 đến 80 ms; GPU trung bình 6%, đỉnh 16%. Kết luận: giữ trần 3 luồng 1080p30 (`maxPixelRate`); khi đang ghi hình tính trễ bước nén khoảng 80 ms (nằm trong độ trễ phát D của TM.16, không cần đổi mặc định 1 giây). **Chưa đo:** khung rớt của vòng dựng hình trong ứng dụng, và Mac mini M4 (máy buổi nhóm thật).
- Lỗi bộ nén `far` (dựng không được, trả lỗi 3 khung liền): bỏ hồ sơ `far` của nguồn đó 30 giây, máy con nhận `409` và rơi về `lan`; cảnh báo nhẹ "Hình đường xa của Camera chính đang dùng bản 720p".

## 6. Máy con (Mac, `App/TrinhChieu/NodeMode`)

- `NodeInputReceiver` mở `?profile=far` theo mục 3.1; `NodeInputDecoder` dựng phiên giải nén HEVC từ `configHEVC` (`CMVideoFormatDescriptionCreateFromHEVCParameterSets`). Đổi cỡ hình giữa chừng: giữ khung cuối tới khi khung khoá mới giải xong.
- Hàng chờ phát của TM.16 không đổi (xếp khung còn nén theo `pts`).
- `paused`: giữ khung cuối; quá 60 giây vẫn tạm dừng thì ô đó mờ 40% trên màn phòng phụ để người xem không tưởng hình đứng là sự cố (**đề xuất, Cần xác nhận**: mặc định bật).
- Báo cáo thêm `decode` (mục 3.1) và theo từng nguồn: bậc đang nhận, khung bỏ vì muộn (đã có ở TM.16).

## 7. Độ bền

- Mọi quyết định bậc là hàm thuần có trần; không cấp phát theo đầu vào mạng.
- Bộ nén, bộ giải nén chạy ở hàng đợi riêng có hạn; lỗi một nguồn không đụng nguồn khác, không đụng máy con nội bộ, không đụng đầu ra của máy chủ.
- Đổi bậc không làm đen: máy con luôn giữ khung cuối tới khi có khung mới giải được.
- Không `try!`, `fatalError`, ép mở.

## 8. Test (Linux)

`NodeFarLadderTests`: chọn bậc theo cỡ nguồn, không phóng to, H.264 thay HEVC. `NodeFarBudgetTests`: bảng trần 12, 8, 6, 4, 2,5, 1 Mb/s với 1, 2, 4 nguồn; nguồn chính không tạm dừng; tối đa hai nguồn 1080p; ổn định khi diện tích dao động; tất định 20 hạt giống. `NodeFarRateControllerTests`: giảm khi hàng chờ bỏ dữ liệu, giữ 5 giây, tăng sau 30 giây sạch, không tăng khi chưa dùng 80%, trần cài đặt, nối lại. Giao thức: `far` trong `inputs` tương thích ngược so byte, `configHEVC` vòng kín và cụt ở mọi độ dài, `?profile=` lạ, `409`, máy con bản cũ. `node-replay`: bước `far-cap <máy con> <Mb/s>` và `congest <máy con> <giây>`; kịch bản `kich-ban-hinh-duong-xa.jsonl` (đường 10 Mb/s tụt 3 rồi 1 rồi hồi) in bậc từng nguồn theo thời gian; bất biến: tiếng không bị bỏ, nguồn chính không tạm dừng, số lần đổi bậc mỗi phút dưới 12; mỗi nguồn phụ vào ra "tạm dừng" không quá 2 lần mỗi phút; thêm kịch bản `kich-ban-duong-khu-hoi-cao.jsonl` (khứ hồi đều 300 ms, không mất gói, 10 Mb/s): phải lên tới 1080p và giữ.

## 9. Chia PR

| PR | Nội dung | Nơi chạy |
| --- | --- | --- |
| 1 | Lõi: hồ sơ, `configHEVC`, `NodeFarLadder`, `NodeFarBudget`, `NodeFarRateController`, hub, router, `NodeClient`, báo cáo, `node-replay`, test, tài liệu giao thức | Linux (Opus) |
| 0 | Đo trên Mac (MacBook M1 Pro, rồi Mac mini M4 khi rảnh): nén HEVC 1080p30 một và hai luồng cùng lúc với ghi hình và TM.9, ghi CPU, GPU, số khung rớt của vòng dựng hình. Kết quả ghi vào đặc tả này mục 5 | Mac, làm song song PR 1 |
| 2 | Mac: bộ nén thứ hai, HEVC, đổi bậc trực tiếp, máy con giải HEVC, khoá thử `TCNodeFarMaxMbps` | Mac, CI macOS |
| 3 | Giao diện theo mẫu TM.14m (dòng "Mạng" đã có bậc; ô "Hình gửi đi" là bổ sung nhỏ cần thêm vào mẫu trước khi code) | Mac, sau khi Phuoc duyệt mẫu |

Danh sách thử tay (PR 2; hai Mac, Network Link Conditioner trên máy chủ):

1. Máy con đường xa, một camera 1080p: nhật ký `node` ghi hồ sơ `far`, HEVC, bậc 5.
2. So hình máy con với máy chủ trên cùng cảnh: chữ nhỏ trong khung camera đọc được.
3. Đặt đường lên 3 Mb/s: trong 5 giây (một bước giảm theo tốc độ thật gửi được) hình hạ xuống 720p, không đứng quá một lần; tiếng không ngắt.
4. Thêm nguồn Zoom làm ô nhỏ, đặt đường 1 Mb/s: ô nhỏ tạm dừng, camera chính còn chạy.
5. Bỏ giới hạn: sau khoảng 1 phút về 1080p.
6. Máy con nội bộ thứ hai cùng lúc: vẫn 720p H.264 như trước, không giật theo.
7. Bật ghi hình và gửi Zoom cùng lúc 10 phút: vòng dựng hình máy chủ không rớt khung quá mức hôm nay.
8. Tắt máy con đường xa: bộ nén `far` đóng sau 5 giây (xem nhật ký).

## 10. Cần xác nhận

- Tốc độ lên của hội trường chính và tốc độ xuống của phòng phụ (đặt mức khởi đầu, trần "Tự động").
- Số phòng phụ cùng lúc (đang giả định một).
- Camera hội trường: card thu HDMI chưa có (K3); khi chưa có camera 1080p thì TM.17 chỉ có ích cho hình Zoom và camera USB.
- Hình Zoom nhận về thường 720p; 1080p tuỳ gói và cài đặt phòng Zoom.
