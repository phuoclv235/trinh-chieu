# Gửi nhiều luồng hình lên Zoom (TZ.18) và chồng người đã tách nền lên trang chiếu (TV.5)

Lập bằng Fable 5.2 ngày 2026-12-16 theo lời Phuoc (19:40 giờ VN): "App có thể đẩy lên 3 luồng video (3 user) zoom không, 1 để chiếu, 2 cho camera, và có thêm chức năng chồng người, xóa phông người đó lên trang chiếu trên zoom".

**Đặc tả code (2026-12-17):** [TZ.18](TZ.18-nhieu-luong-gui-zoom.md) và [TV.5](TV.5-tach-nen-nguoi.md).

Đây là bản đánh giá khả thi và phương án, **chưa phải đặc tả code**. Cả hai việc đều mở đầu bằng một bản thử ngắn trên Mac vì còn điểm chưa đo. Số nào ghi "đã đo" là số của bản thử Zoom SDK ngày 2026-12-09 (`plans/giai-doan-1b/TZ.10-san-khau-zoom.md` mục 8.1); còn lại là ước lượng.

## 1. Trả lời ngắn

| Câu hỏi | Trả lời |
| --- | --- |
| Gửi 3 luồng hình lên Zoom? | **Làm được về kiến trúc.** Cầu nối Zoom vốn thiết kế nhiều tiến trình, mỗi tiến trình là một người dự (đã đo: nhiều tiến trình SDK chạy cùng máy được). Hôm nay app mới chạy một Cầu nối ("Oneway Studio") gửi một luồng 1280×720. Chưa đo: ba luồng gửi cùng lúc trên Mac mini M4 base, và cách người dự thứ hai, thứ ba vào phòng |
| Chồng người đã xoá phông lên trang chiếu gửi Zoom? | **Làm được bằng bộ tách người có sẵn của macOS** (Vision, không cần thư viện ngoài). Chất lượng viền và tải máy trên cảnh sân khấu thật chưa đo; phải thử với camera của bạn rồi mới hứa mức đẹp |

## 2. TZ.18: nhiều luồng hình gửi Zoom

### 2.1 Hiện có

- Cầu nối Chính gửi "hình gửi Zoom" (đầu ra `broadcast`) làm hình camera của người dự "Oneway Studio", 1280×720, 25 khung mỗi giây (`ZoomSendController`, TZ.14). Đã đo: máy gửi tốn 12 đến 15% CPU cho một luồng.
- `ZoomBridgeRole` đã có `main` và `grid(n)`; Cầu nối lưới mới ở thiết kế, app chưa chạy.
- TV.2 (đang làm) cho ghép camera và lời trong **một** hình gửi đi.

### 2.2 Phương án

| | A. Ba người dự, mỗi người một luồng | B. Hai người dự: trang chiếu đi đường "chia sẻ màn hình" | C. Một luồng đã ghép, đổi bố cục bằng nút (TV.2) |
| --- | --- | --- | --- |
| Trong phòng thấy | "Oneway Studio" (trang chiếu), "… Camera 1", "… Camera 2" | "Oneway Studio" gửi camera 1 **và** chia sẻ trang chiếu; "… Camera 2" | Một người dự |
| Ưu | Dùng lại đúng đường gửi đã chạy thật, nhân ba; chủ phòng ghim, làm tiêu điểm tới 9 người nên tự dàn được; bản ghi của Zoom có đủ ba hình; không chiếm quyền chia sẻ | Trang chiếu được Zoom coi là nội dung chia sẻ: nét hơn, to nhất với người xem, người xem tự chọn xem cạnh nhau; ít người dự phụ hơn | Nhẹ máy nhất; bố cục do bạn kiểm soát, đẹp và đồng nhất; không thêm người dự |
| Khuyết | Ba tiến trình mã hoá hình cùng lúc (ước 40 đến 45% một nhân chỉ riêng phần gửi, chưa đo); ba tên trong danh sách; mỗi luồng tối đa 720p; cần băng thông tải lên ổn định (ước 8 đến 10 Mbps) | Chiếm chỗ chia sẻ của phòng: diễn giả từ xa chia sẻ thì trang chiếu của bạn bị thay; đường gửi chia sẻ thô của SDK có trong tài liệu Zoom nhưng ta **chưa thử**; vẫn cần Cầu nối thứ hai cho camera 2 | Người xem không tự chọn được góc; chỉ một hình một lúc |
| Rủi ro phải thử | Người dự thứ hai, thứ ba vào phòng bằng cách nào (cùng tài khoản qua ZAK có bị Zoom đẩy bên kia ra không, hay vào như khách rồi được cho vào); tải Mac mini | Như A, cộng cỡ và tần số khung thật của đường chia sẻ | Không |

**Khuyến nghị: C là nền (đã nằm trong TV.2), thêm A theo kiểu "Cầu nối gửi thêm" tuỳ chọn, B là lựa chọn bật riêng cho trang chiếu.** Cụ thể: mỗi Cầu nối gửi là một dòng trong ô Zoom tab Gửi đi, có tên trong phòng và một nguồn hình chọn được (một Cảnh đầu ra hoặc thẳng một camera). Mặc định một dòng như hôm nay. Bạn thêm dòng thứ hai, thứ ba khi buổi đó cần. Số Cầu nối chốt lúc nối phòng, không đổi giữa buổi (quy tắc đã có ở TZ.10). Như vậy buổi nhóm thường vẫn nhẹ, buổi lớn mới trả giá ba luồng.

Vì sao không lấy B làm mặc định: phòng của Hội Thánh thường có diễn giả từ xa chia sẻ, và đường chia sẻ thô chưa được thử; nhưng nếu bản thử cho thấy nét hơn hẳn thì đáng bật cho trang chiếu.

### 2.3 Việc và thứ tự (ước lượng)

| # | Việc | Nơi làm | Ước lượng |
| --- | --- | --- | --- |
| PR 0 | **Bản thử** bằng `Tools/zoom-probe`: (a) hai rồi ba tiến trình cùng vào một phòng và cùng gửi 720p, đo CPU, GPU, khung rớt của LED, cỡ bên nhận thấy; (b) cách vào phòng của tiến trình thứ hai: ZAK cùng tài khoản, và vào như khách; (c) gửi chia sẻ thô (`ZoomSDKRawDataShareSourceController`) cùng lúc với hình camera từ một tiến trình. Kết luận ghi vào `docs/ket-qua-ban-thu-zoom-sdk.md` | Mac, cần phòng Zoom thử | 1 ngày |
| PR 1 | Lõi: danh sách "Cầu nối gửi" (tên, nguồn hình, bật tắt) trong cài đặt, vai `ZoomBridgeRole.send(n)`, ngân sách (tối đa 3 luồng gửi; khi máy quá tải thì hạ tần số khung luồng phụ trước, không đụng LED) | Linux | 1,5 ngày |
| PR 2 | Mac: chạy thêm Cầu nối gửi, mỗi cái một đầu ra bề mặt riêng; sập một cái không ảnh hưởng cái khác; mẫu giao diện tab Gửi đi cần Phuoc duyệt trước | Mac | 3 đến 4 ngày |
| PR 3 (tuỳ kết quả thử) | Trang chiếu đi đường chia sẻ | Mac, đổi mã Kit nên phải đóng gói lại Cầu nối | 2 ngày |

Phụ thuộc: TV.1 PR 2 (có camera trên Mac). Đổi mã trong `Extensions/ZoomBridge/Kit/` thì phải đóng gói lại Kit trước khi phát hành.

## 3. TV.5: tách nền người, chồng lên trang chiếu

### 3.1 Ý tưởng

Trên hình gửi Zoom (và bản ghi), người giảng hiện ra **không có phông**, đứng cạnh hoặc trước trang chiếu, như người dẫn bản tin thời tiết. Chỉ dùng cho hình gửi đi và bản ghi; màn LED trong hội trường không cần vì người thật đang đứng đó.

### 3.2 Phương án

| | A. Tách người bằng Vision của macOS | B. Phông xanh và khoá màu | C. Không tách: camera trong khung bo góc cạnh chữ (TV.2) |
| --- | --- | --- | --- |
| Ưu | Không cần dựng gì trong hội trường; có sẵn trong macOS, không thêm thư viện | Viền sạch nhất, nhẹ máy (làm trong shader) | Đã có trong kế hoạch; luôn sạch, không rủi ro |
| Khuyết | Viền tóc, bàn tay, micro, bục giảng dễ rung hoặc bị cắt; người đứng nhỏ trong khung (camera cách 10 m, phải zoom vào) thì kém; phông là màn LED đang chiếu hình người khác có thể bị nhận nhầm; nhiều người trên sân khấu đều bị giữ lại; tốn máy, chưa đo | Phải căng phông xanh sau lưng người giảng, không hợp với nhà nguyện | Không có hiệu ứng "người đứng trong trang chiếu" |

**Khuyến nghị: A, làm thành công tắc "Tách nền" của từng camera, mặc định tắt, C vẫn là mặc định.** Điều kiện để ra mắt: bản thử trên camera thật của bạn đạt mức nhìn được. Cách làm dự kiến:

- Chạy `VNGeneratePersonSegmentationRequest` trên bản thu nhỏ của khung camera (khoảng 512 điểm bề ngang), ở hàng đợi riêng, không bao giờ trong vòng dựng hình. Mặt nạ được làm mềm viền, làm mượt theo thời gian (trộn với mặt nạ khung trước) để viền không nhấp nháy, rồi phóng lên trong shader.
- Tách nền chạy chậm hơn camera thì dùng lại mặt nạ cũ (viền trễ vài khung, hình người vẫn mượt). Chậm quá ngưỡng trong 2 giây thì **tự về kiểu C** (camera nguyên khung trong vùng) và cảnh báo nhẹ; không bao giờ để hình gửi đi đứng.
- Trong Cảnh đầu ra: vùng camera có thêm kiểu "Người không phông", chữ của trang tự dồn sang phần còn lại (dùng lại "Chữ dàn theo vùng" của TV.2). Thêm một bố cục dựng sẵn "Người cạnh chữ".
- Xem trước giống hệt hình gửi đi (quy tắc Xem trước = LED).

### 3.3 Việc và thứ tự (ước lượng)

| # | Việc | Nơi làm | Ước lượng |
| --- | --- | --- | --- |
| PR 0 | **Bản thử:** quay 2 phút bằng FX30 đúng chỗ đặt thật (người giảng trước màn LED, có đi lại, giơ tay, cầm micro); chạy ba mức chất lượng của Vision trên tệp đó, xuất video kết quả cho Phuoc xem và ghi tốc độ, CPU, GPU trên MacBook M1 Pro (và Mac mini khi có dịp) | Mac, cần đoạn quay của Phuoc | 1 ngày |
| PR 1 | Lõi: cờ `cutout` của camera, kiểu vùng "Người không phông", quy tắc lùi về khung thường, bố cục dựng sẵn; kiểm `RenderScene` có mang được kênh trong suốt cho Nguồn vào không (tệp nguy hiểm: cần thêm trường thì báo coordinator trước) | Linux | 1,5 ngày |
| PR 2 | Mac: bộ tách người, shader trộn mặt nạ, đo tải khi Zoom đang họp và đang ghi | Mac | 3 ngày |
| PR 3 | Giao diện (mẫu cần Phuoc duyệt) | Mac | 1 ngày |

Phụ thuộc: TV.1 PR 2, TV.2.

### 3.4 Số đo bản thử tải (2026-12-17, MacBook Pro M1 Pro)

Đo `VNGeneratePersonSegmentationRequest` trên 120 khung đầu của một video 1080p30 có một người (khung trung), mỗi khung một lần gọi, chạy hai lượt. Chưa có đoạn quay FX30 nên **chưa kết luận về chất lượng viền**, chỉ có số đo tải.

| Mức chất lượng | Trung bình | p95 | Mặt nạ ra |
| --- | --- | --- | --- |
| fast | 10 đến 15 ms | 10 đến 19 ms | 256 × 192 |
| balanced | 20 đến 22 ms | 26 đến 27 ms | 512 × 384 |
| accurate | 56 ms | 67 đến 68 ms | 2016 × 1512 |

- CPU của tiến trình gần như không đổi trong lúc tách (dưới 20% một nhân, user + sys khoảng 3,4 s trong 11,6 s chạy, gồm cả biên dịch): việc tách chạy trên GPU hoặc Neural Engine. Chưa đo bằng powermetrics nên chưa biết GPU bị chiếm bao nhiêu, phải đo lại cùng vòng dựng hình LED ở PR 2.
- **Kết luận cho PR 1, PR 2:** mặc định mức **balanced** (đủ cho camera 30 khung, mặt nạ 512 × 384 vừa với bản thu nhỏ 512 điểm đã định ở 3.2), chạy tách cách khung khi máy bận; quá ngưỡng thì lùi xuống **fast**, rồi mới về khung thường. Không dùng **accurate** khi trực tiếp (không kịp 30 khung).
- **Mac mini M4 (máy chiếu buổi nhóm, đo 2026-12-19, máy rảnh, không LED, không Zoom):** cùng cách đo (120 khung, hai lượt mỗi mức, bỏ lần gọi đầu vì khởi tạo mô hình mất 0,6 đến 1 giây), video phỏng vấn 1920 × 1080 một người (người chiếm 28% và 64% khung ở hai đoạn), đối chiếu thêm một video 1080p30 cho số gần như y hệt.

| Mức chất lượng | Trung bình | p95 | CPU mỗi khung | MacBook M1 Pro (trung bình / p95) |
| --- | --- | --- | --- | --- |
| fast | 6,7 đến 6,8 ms | 7,1 ms | khoảng 3,7 ms | 10–15 / 10–19 ms |
| balanced | 17,3 đến 18,0 ms | 18,5 đến 21,8 ms | khoảng 5,2 ms | 20–22 / 26–27 ms |
| accurate | 36,8 đến 37,8 ms | 37,8 đến 43,4 ms | khoảng 6,4 ms | 56 / 67–68 ms |

  Mặt nạ ra cùng cỡ với MacBook. Balanced ở 30 khung chiếm khoảng 16% một nhân CPU, phần còn lại chạy trên GPU hoặc Neural Engine. **Giữ kết luận:** balanced mặc định (p95 dưới 22 ms trong ngân sách 33 ms), fast làm bậc lùi; accurate vẫn quá ngân sách 30 khung nên không dùng khi trực tiếp. Bài học cho `PersonMatteEngine`: lần gọi đầu chậm, nên làm nóng mô hình lúc camera được phép tách nền chứ không đợi lúc cảnh lên.
- Còn chờ: đoạn quay 2 phút FX30 tại chỗ đặt thật để chấm viền tóc, tay, micro, bục giảng; đo trên Mac mini M4 **cùng lúc** LED 4K, Zoom gửi hình và ghi hình (kèm `powermetrics` cho GPU).

## 4. Tải máy: điều phải nói thẳng

Mac mini M4 base trong buổi nhóm đã chạy: LED 4K, màn hình nhắc, Zoom nhận nhiều luồng, phiên dịch AI, và sắp có camera cùng ghi hình. Thêm ba luồng gửi và tách nền người cùng lúc là mức tải chưa từng đo. Vì vậy cả hai task đều có bản thử đo trước, có ngân sách và có bậc lùi tự động; thứ tự ưu tiên khi quá tải luôn là: màn LED, rồi hình gửi chính, rồi bản ghi, rồi luồng gửi phụ, rồi tách nền.

## 5. Câu hỏi cho Phuoc (không chặn bản thử)

1. Ba luồng là để **người xem tự chọn** góc trên Zoom, hay để **chủ phòng hoặc người dựng** chọn và ghim? Nếu là vế sau và việc chọn làm ngay trong app được thì một luồng đã ghép (C) có thể đã đủ, nhẹ máy hơn nhiều.
2. Trong phòng có chấp nhận thêm hai tên người dự phụ ("Oneway Studio Camera 1, 2") không?
3. Tách nền: người giảng thường đứng yên ở bục hay đi lại; sau lưng là màn LED hay phông tường?

### Phuoc trả lời 2026-12-16 (19:45 giờ VN)

"3 luồng có thể cho người xem tự chọn hoặc đc ghim", "Thêm tên phụ trong phòng", "Đoạn clip chưa có".

- **TZ.18 chốt hướng A:** ba người dự riêng, mỗi người một luồng, để người xem tự ghim và chủ phòng làm tiêu điểm được. Thêm tên người dự phụ là chấp nhận. Luồng đã ghép (C) vẫn là một trong các nguồn chọn được cho mỗi Cầu nối gửi. B (trang chiếu qua đường chia sẻ) chỉ thử trong PR 0, làm hay không tuỳ kết quả.
- **TV.5:** bản thử PR 0 chờ đoạn quay 2 phút bằng FX30 đúng chỗ đặt thật; chưa có thì thread Mac thử tạm bằng camera sẵn của máy để lấy số đo tải, chưa kết luận về chất lượng viền.
- Câu 3 (người giảng đứng yên hay đi lại, phông sau lưng) còn mở.

## 6. Nguồn đã tra (2026-12-16)

- Zoom Meeting SDK cho macOS, `ZoomSDKRawDataShareSourceController` (`setExternalShareSource:shareAudioSource:`): <https://marketplacefront.zoom.us/sdk/meeting/macos/interface_zoom_s_d_k_raw_data_share_source_controller.html>
- Diễn đàn Zoom, nhiều bản SDK cùng máy trên Windows bị chặn từ 5.16 và Zoom gọi là "không hỗ trợ": <https://devforum.zoom.us/t/meetingsdk-v5-16-0-is-now-unable-to-run-more-than-one-instance-in-the-same-user-session/95631> (trên macOS ta đã đo chạy được nhiều tiến trình ngày 2026-12-09, nhưng đây là rủi ro khi nâng SDK)
- Diễn đàn Zoom, vào cùng phòng hai lần cùng thông tin thì chỉ bên đầu có hình, chưa có lời giải: <https://devforum.zoom.us/t/no-video-when-joining-a-meeting-twice-using-the-same-app-credentials/136664>
- Apple, `VNGeneratePersonSegmentationRequest`: <https://developer.apple.com/documentation/vision/vngeneratepersonsegmentationrequest>
- Diễn đàn Apple, tách người làm trễ hình trong tiện ích camera, chưa có lời giải: <https://developer.apple.com/forums/thread/760473>
