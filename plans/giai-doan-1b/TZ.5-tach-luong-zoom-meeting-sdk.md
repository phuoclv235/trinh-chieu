# TZ.5 đến TZ.9 Tách luồng Zoom bằng Meeting SDK

> **Bản thử đã chạy 2026-12-09:** kết quả ở `docs/ket-qua-ban-thu-zoom-sdk.md`, kết luận làm tiếp có sửa. Thiết kế đã sửa theo số đo nằm ở `TZ.10-san-khau-zoom.md` mục 8 (nhiều Cầu nối, ngân sách luồng, loa câm, SDK tải riêng); mục đó thắng tệp này khi lệch.

**Lập kế hoạch:** Fable 5.2 · **Code:** Opus 5.5 · **Ngày:** 2026-12-03 · **Trạng thái:** **Phuoc duyệt phương án B ngày 2026-12-03** (thẻ quyết định). Làm **sau sự kiện 3/12**. TZ.5 (bản thử) được mở; TZ.6 đến TZ.9 chỉ code sau khi bản thử kết luận đi tiếp.

**Mở rộng 2026-12-09:** Phuoc muốn Hệ thống tự dựng lưới, tiêu điểm, thứ tự, nguồn âm thanh và hiệu ứng cho người dự. Xem `TZ.10-san-khau-zoom.md`: thêm TZ.10 đến TZ.13, TZ.8 gộp vào TZ.12, TZ.9 gộp vào TZ.13, bản thử TZ.5 thêm câu 8 (đọc tiêu điểm của chủ phòng) và đo 9, 16 luồng.

Lời Phuoc (2026-12-03): "Zoom có cách nào tách luồng nhận của từng participants, hoặc tách nhận màn share screen và gallery riêng ko", rồi chọn hướng: "Zoom sdk".

Tệp này gồm: phương án và khuyến nghị (mục 1 đến 3), điều đã kiểm bằng nguồn chính thức và điều còn phải thử thật (mục 4), kiến trúc (mục 5), hướng dẫn đăng ký ứng dụng trên Zoom Marketplace cho Phuoc (mục 6), các task TZ.5 đến TZ.9 (mục 7 đến 11), tự đánh giá bốn tiêu chí (mục 12), nguồn (mục 13).

## 1. Hiện trạng và chỗ thiếu

| Đang có | Cách làm | Giới hạn |
| --- | --- | --- |
| Nguồn Zoom (TZ.3, `ZoomSourceController`) | Chụp **một cửa sổ** của ứng dụng Zoom bằng ScreenCaptureKit, cắt bỏ thanh trên dưới | Chỉ lấy được thứ Zoom đang bày trong cửa sổ đó. Muốn đổi người thì phải thao tác ghim, spotlight ngay trong Zoom. Dính viền, tên, biểu tượng của Zoom. Cửa sổ bị che, thu nhỏ là mất hình. Tốn WindowServer (số đo TZ.1: máy đã căng khi Zoom đang họp) |
| Nguồn bắt hình chung (TZ.4, lõi xong) | Như trên cho mọi cửa sổ | Như trên |
| Camera ảo, Cửa sổ phát (TZ.1, TZ.2) | Chiều **gửi đi**: hình của Hệ thống lên Zoom | Không liên quan chiều nhận |

Thứ Phuoc cần mà chụp cửa sổ không cho: hình **từng người dự** là một nguồn riêng, sạch, chọn ai lên LED ngay trong Hệ thống; **màn chia sẻ** là một nguồn riêng, tách khỏi lưới người dự; về sau là **tiếng riêng từng người**.

## 2. Phương án

| Phương án | Ưu | Khuyết | Công |
| --- | --- | --- | --- |
| A. Giữ chụp cửa sổ, bật "Dùng hai màn hình" trong Zoom để màn chia sẻ và lưới người dự thành hai cửa sổ, mỗi cửa sổ một Nguồn bắt hình (TZ.4) | Không thêm thư viện, không đăng ký gì với Zoom; dùng được với **mọi** phòng, kể cả phòng của Hội Thánh khác; gần như đã có | Không tách được từng người; chọn người vẫn phải ghim trong Zoom; dính giao diện Zoom; hai luồng chụp thêm tải WindowServer | 0 ngày thêm (TZ.4 PR 2) |
| **B. Meeting SDK: Hệ thống vào phòng như một người dự phụ chỉ để nhận** (tên hiện ví dụ "Oneway Studio"), ứng dụng Zoom vẫn chạy như cũ cho tiếng và chiều gửi | Hình từng người và màn chia sẻ là nguồn riêng, sạch, tới 720p (1080p tuỳ tài khoản); chọn người ngay trong Hệ thống; không qua WindowServer nên nhẹ hơn chụp cửa sổ; không cần quyền Ghi màn hình; không đụng luồng tiếng đã chạy ổn qua bàn trộn | Thêm một thư viện đóng của Zoom (lớn, phải cập nhật định kỳ); chủ phòng phải cho người dự phụ quyền ghi cục bộ, mọi người thấy báo "đang ghi"; **chỉ vào được phòng thuộc chính tài khoản Zoom đã đăng ký ứng dụng** (mục 4.2); phòng có thêm một người dự | 15 đến 17 ngày (TZ.5 đến TZ.8) |
| C. Meeting SDK thay hẳn ứng dụng Zoom: Hệ thống là máy trạm Zoom duy nhất, gửi cả hình và tiếng | Một phần mềm; bỏ camera ảo; kiểm soát trọn | Viết lại gần hết một ứng dụng họp (trò chuyện, phòng chờ, quyền chủ phòng, thiết bị tiếng, chia sẻ); mọi lỗi Zoom thành lỗi của ta giữa buổi nhóm; mất đường tiếng đã ổn | Trên 40 ngày |
| D. Zoom Realtime Media Streams (RTMS): Zoom đẩy luồng từng người qua WebSocket tới máy chủ của ta | Không có người dự phụ; không phải lo cập nhật SDK | Cần máy chủ (dự án không có); trả tiền theo phút; đi vòng qua đám mây nên trễ hơn; dành cho ghi chép AI hơn là trình chiếu | Không khuyến nghị |
| E. Phần mềm ngoài (ZoomISO) hoặc Zoom Rooms xuất NDI, Hệ thống nhận NDI | Có sẵn, chuyên cho việc này | Tốn phí thuê bao riêng; cần NDI vào (giai đoạn 3, chưa có); thêm một phần mềm phải trực | Chờ giai đoạn 3 |

## 3. Khuyến nghị

**Chọn B, giữ A làm đường lùi.** Lý do:

1. B trả lời đúng câu hỏi của Phuoc (từng người, màn chia sẻ riêng) với công vừa phải, và không phá thứ đang chạy: tiếng hai chiều qua bàn trộn Wing, camera ảo, Cửa sổ phát giữ nguyên.
2. B vào hợp đồng `InputSourceID` sẵn có: mỗi luồng Zoom là một Nguồn vào, nên ghim nền (`setInputLive`), vùng trong Cảnh đầu ra (TB.1, TB.3), màn hình nhắc đều dùng được ngay. **Không sửa `RenderScene.swift`, `ShowCommand.swift`, `ShowState.swift`, định dạng tệp.**
3. A phải giữ vì B không vào được phòng của tài khoản khác. Khi Phuoc dự phòng do Hội Thánh bạn mở, Hệ thống tự dùng chụp cửa sổ. Hai đường dùng chung một giao diện chọn nguồn.
4. C và phần "phòng của tài khoản khác" (cần Zoom duyệt ứng dụng và mã OBF) để ngoài phạm vi; ghi thành đề xuất 30 và 31 ở `docs/de-xuat.md`.

**Bản thử TZ.5 là cổng.** Có ba điều tài liệu Zoom không nói rõ hoặc mâu thuẫn (mục 4.3). Hai ngày thử trên Mac trả lời hết, trước khi bỏ 13 ngày còn lại. Nếu bản thử không đạt thì dừng ở A và báo Phuoc.

## 4. Điều đã kiểm và điều phải thử thật

### 4.1 Đã kiểm bằng tài liệu chính thức của Zoom (đọc 2026-12-03)

| Điều | Kết quả | Nguồn |
| --- | --- | --- |
| Lấy hình thô từng người | Có. Tạo `ZoomSDKRenderer`, gắn `ZoomSDKRendererDelegate`, gọi `subscribe:rawDataType:` với mã người dự; khung tới là `ZoomSDKYUVRawDataI420` (YUV420p). Đặt cỡ bằng `setResolution:` | [1], [4] |
| Lấy màn chia sẻ riêng | Có. Cùng lớp `ZoomSDKRenderer`, `rawDataType` loại chia sẻ, mã là mã nguồn chia sẻ (từ bản 6.3.0 hỗ trợ nhiều người chia sẻ cùng lúc) | [4], [5] |
| Lấy tiếng thô | Có. `ZoomSDKAudioRawDataDelegate`: `onMixedAudioRawDataReceived` (cả phòng) và `onOneWayAudioRawDataReceived` (từng người, không có người gọi điện thoại); PCM | [1] |
| Điều kiện để lấy dữ liệu thô | Phòng bật ghi cục bộ, **và** người dự phụ là chủ phòng, đồng chủ phòng, hoặc được chủ phòng cho quyền ghi cục bộ. Sau đó gọi `startRawRecording`; Zoom hiện hộp báo ghi cho mọi người | [1] |
| Chi phí | SDK miễn phí. Không có phí theo phút | [7] |
| Phòng thuộc chính tài khoản đã đăng ký ứng dụng | Chỉ cần mã JWT ký bằng Client ID và Client Secret. **Không cần** đưa ứng dụng lên Marketplace, không cần Zoom duyệt, người dự phụ không cần đăng nhập Zoom | [3], [7] |
| Phòng của tài khoản khác | Từ 2026-03-02 phải: ứng dụng được Zoom duyệt, **và** có mã OBF hoặc ZAK của một người đã cấp phép và đang có mặt trong phòng; người đó rời phòng thì phiên SDK kết thúc | [2], [3], [6] |
| Yêu cầu hệ thống | macOS 10.15 trở lên; Xcode 26 cho SDK 7.x; **không chạy được trong sandbox**; phải ký lại mọi tệp của SDK; SDK có vòng đời bản tối thiểu như ứng dụng Zoom nên phải cập nhật định kỳ | [3] |

### 4.2 Hệ quả phải nói thẳng

- **Chỉ dùng được với phòng do tài khoản Zoom của Phuoc (tài khoản đăng ký ứng dụng) mở.** Phòng của người khác: dùng đường A. Mở rộng ra tài khoản khác là việc lớn (Zoom duyệt, OAuth, OBF) và phụ thuộc quyết định của Zoom.
- **Mọi người trong phòng thấy báo đang ghi** khi Hệ thống bắt đầu nhận luồng. Đây là yêu cầu của Zoom, không tắt được bằng mã. Bản thử phải xem báo trông thế nào, có lời nhắc bằng tiếng không, và mục nào trong cài đặt tài khoản Zoom tắt được lời nhắc tiếng.
- **Phòng có thêm một người dự** tên "Oneway Studio". Người này không gửi hình, không gửi tiếng.
- Nếu sau này Hệ thống được bán cho Hội Thánh khác: mỗi nơi phải tự đăng ký ứng dụng Zoom của mình (như Phuoc làm ở mục 6), hoặc ta đưa một ứng dụng lên Marketplace cho Zoom duyệt. Chưa cần quyết bây giờ.

### 4.3 Chưa rõ, phải thử thật (việc của TZ.5)

| # | Câu hỏi | Vì sao chưa rõ | Cách thử |
| --- | --- | --- | --- |
| 1 | Có cần Zoom bật riêng quyền "raw data" cho tài khoản không | Tài liệu hiện hành không nhắc giấy phép nào; nhân viên Zoom trả lời năm 2023 "không còn cần" [8]; nhưng một bên thứ ba viết năm 2025 rằng chủ phòng phải có gói trả tiền [9], và diễn đàn tháng 7/2026 còn bài "HasRawdataLicense returns false" (chưa đọc được nội dung) | Sau khi được cho quyền ghi, gọi `startRawRecording` và `subscribe`, ghi mã lỗi trả về. Thử với đúng tài khoản và gói Zoom Phuoc đang dùng |
| 2 | Cỡ hình tối đa và số luồng nhận cùng lúc | Tài liệu macOS không ghi con số | Đăng ký 1, 2, 4, 6 người ở 720p và thêm 8 người ở 180p; ghi cỡ khung thật nhận được, số khung mỗi giây, CPU, GPU, băng thông |
| 3 | Lấy tiếng thô mà không phát ra loa máy | Tài liệu không nói. Muốn nhận tiếng thì người dự phụ phải nối tiếng, mà nối tiếng thì SDK phát ra loa: phát lần hai sẽ gây vọng trong hội trường | Nối tiếng, đặt âm lượng loa của SDK về 0 hoặc chọn thiết bị ra không dùng; kiểm `onOneWayAudioRawDataReceived` vẫn tới. Không được thì TZ.9 đổi hướng |
| 4 | SDK chạy được trong một tiến trình phụ không có cửa sổ không | Thiết kế mục 5 dựa vào điều này | Dựng tiến trình phụ `LSUIElement`, vào phòng, nhận khung |
| 5 | Hai máy trạm trên cùng một Mac (ứng dụng Zoom và người dự phụ) có tranh camera, micro, loa không | Chưa có nguồn | Vào cùng phòng, người dự phụ không mở camera và micro; nghe thử có vọng không |
| 6 | Ký và notarize với khoảng 10 thư viện động của Zoom dưới hardened runtime | Tài liệu chỉ nói "phải ký lại" | `scripts/cai-app.sh` với bản thử; ghi quyền (entitlement) phải thêm |
| 7 | Độ trễ so với chụp cửa sổ | Chưa có số | Quay chậm 240 khung/giây một đồng hồ bấm giờ, như tiêu chí 5 của TZ.3 |

## 5. Kiến trúc

### 5.1 Tiến trình riêng cho SDK (quy tắc độ bền)

SDK của Zoom là mã đóng, lớn, có luồng và bộ nhớ riêng. Theo `plans/do-ben/README.md` mục 5 điểm 0, lỗi của nó chỉ được làm hỏng lớp của nó. Hai cách:

| Cách | Ưu | Khuyết |
| --- | --- | --- |
| Nạp SDK thẳng vào ứng dụng | Ít mã hơn khoảng 2 ngày | SDK crash, treo, rò bộ nhớ là Hệ thống chết theo, màn LED lộ màn nền giữa buổi nhóm. Trái yêu cầu "chống treo, crash" |
| **Tiến trình phụ "Cầu nối Zoom"** (`TrinhChieuZoomBridge`, XPC), khung hình chuyển qua IOSurface | SDK crash thì chỉ mất hình Zoom: lớp giữ khung cuối, Hệ thống tự mở lại cầu nối và vào lại phòng; ứng dụng chính không nạp thư viện nào của Zoom; không dùng Zoom thì không tốn gì | Thêm một target phải ký; thêm giao thức XPC |

**Chọn tiến trình phụ.** Nó cũng là bước tập cho việc tách tiến trình dựng hình ở giai đoạn 8.

```
Ứng dụng Zoom (như cũ: tiếng qua Wing, camera ảo, trò chuyện)
        │ cùng phòng họp
Cầu nối Zoom (tiến trình phụ, nạp ZoomSDK.framework)
   vào phòng tên "Oneway Studio" · không camera, không micro
   ZoomSDKRenderer mỗi luồng đang cần ─► YUV420p ─► BGRA vào IOSurface (vImage)
        │ XPC: danh sách người dự, trạng thái, IOSurface mới nhất của từng khe
        ▼
Hệ thống: ZoomMeetingController (@MainActor) ─► ZoomFeedHub (InputFrameProvider)
        │ InputSourceID "zoom-speaker", "zoom-share", "zoom-slot-1…4"
        ▼
RenderEngine (không đổi): vẽ như mọi Nguồn vào
```

- Đổi màu YUV sang BGRA làm trong cầu nối bằng Accelerate (của Apple), để `InputFrame` và bộ trộn không đổi. Nếu số đo TZ.5 cho thấy tốn CPU thì TZ.7 chuyển sang IOSurface hai mặt phẳng và đổi màu trong shader.
- Hàm gọi lại của SDK chỉ chép khung vào IOSurface rồi trả về ngay (Zoom dặn không làm việc nặng trong hàm gọi lại).

### 5.2 Khe, không phải người

Mã người dự của Zoom đổi theo từng cuộc họp, nên Cảnh đầu ra không thể trỏ vào một người. Cảnh trỏ vào **khe** cố định; người trực gán người vào khe lúc đang nhóm. Cùng cách làm của các bàn trộn hình có Zoom.

| Nguồn vào | Mã | Nội dung |
| --- | --- | --- |
| Người đang nói | `zoom-speaker` | Tự theo người đang nói. Có quán tính: người mới phải nói liên tục 1,5 giây mới đổi, để tiếng ho không làm nhảy hình. Không bao giờ chọn chính máy hội trường |
| Màn chia sẻ | `zoom-share` | Màn đang được chia sẻ; nhiều người chia sẻ thì lấy người mới nhất, đổi được bằng tay |
| Khe 1 đến 4 | `zoom-slot-1` … `zoom-slot-4` | Người do người trực gán. Người đó rời phòng: khe giữ khung cuối 5 giây rồi trống, có cảnh báo; vào lại (khớp tên hiện) thì tự gán lại |

- Cảnh đầu ra mẫu dựng sẵn (sau khi TB.2 có): "Một người", "Hai người cạnh nhau", "Chia sẻ lớn, người nói góc".
- Gán người vào khe là **trạng thái của máy** (như vùng cắt của Nguồn Zoom hôm nay), không phải `ShowCommand`: không vào tệp chương trình, không sang nút trình chiếu. Lưu trong cài đặt ứng dụng theo tên hiện để mở lại sau crash thì gán lại. Bật, tắt một khe lên LED vẫn là lệnh sẵn có (`setInputLive`, vùng của Cảnh đầu ra).
- Cầu nối chỉ đăng ký luồng **đang cần**: khe đang có mặt trong cảnh lên màn hoặc xem trước thì 720p; ảnh nhỏ trong bảng chọn người thì 180p ở 5 khung mỗi giây và chỉ khi bảng đang mở. Dùng lại `InputDemand` của TZ.4.
- Nguồn Zoom cũ (`zoom-window`, chụp cửa sổ) giữ nguyên, là đường lùi và là đường cho phòng của tài khoản khác.

### 5.3 Khoá bí mật

- Client ID và Client Secret do Phuoc dán vào Cài đặt, lưu Keychain qua `SecretProviding` (như khoá Gemini, Anthropic). Không vào repo, nhật ký, thông báo lỗi.
- Mã JWT (HS256) ký tại chỗ bằng CryptoKit của Apple, hạn 2 giờ, tạo mỗi lần vào phòng. Không thêm thư viện JWT.
- Mật khẩu phòng chỉ giữ trong bộ nhớ của phiên; số phòng thì nhớ được.

### 5.4 Bảng chịu lỗi (bắt buộc, theo `plans/do-ben/README.md` mục 5)

| Sự cố | Hành vi |
| --- | --- |
| Cầu nối crash hoặc treo (không trả lời XPC 3 giây) | Mọi khe giữ khung cuối 5 giây rồi trống; cảnh báo "Mất kết nối Zoom, đang nối lại"; mở lại cầu nối và vào lại phòng theo nhịp 1, 2, 5 giây rồi mỗi 5 giây; quá 3 lần crash trong 60 giây thì dừng, mời dùng chụp cửa sổ |
| Mất mạng, Zoom đá khỏi phòng, phòng kết thúc | Như trên, không crash; phòng kết thúc thì không tự vào lại |
| Chủ phòng thu hồi quyền ghi | Dừng nhận ngay (Zoom yêu cầu), khe giữ khung cuối 5 giây rồi trống, cảnh báo "Chủ phòng đã tắt quyền ghi" |
| Sai Client Secret, JWT hết hạn, số phòng sai, sai mật khẩu, kẹt phòng chờ | Lời báo riêng cho từng trường hợp ở bảng Zoom; mọi lời gọi có thời hạn 15 giây |
| SDK quá cũ bị Zoom chặn | Cảnh báo "Cần cập nhật Hệ thống để tiếp tục nhận luồng Zoom"; tự dùng chụp cửa sổ |
| Một người tắt camera | Khe hiện thẻ tên người đó trên nền tối (vẽ bằng lớp chữ của ta), không đen trơ |
| Hệ thống crash | Cầu nối tự thoát khi mất XPC (không để người dự ma trong phòng); Hệ thống mở lại thì vào lại phòng và gán lại khe (Sổ trạng thái TR.2 không cần trường mới: gán khe nằm ở cài đặt) |

Không lời gọi nào tới cầu nối chạy trên luồng chính mà chờ kết quả; vòng dựng hình chỉ đọc IOSurface mới nhất sau một khoá nhẹ, như `WindowCaptureSource`.

### 5.5 Quan hệ với các task khác

| Task | Quan hệ |
| --- | --- |
| TZ.1 Cửa sổ phát, TZ.2 Camera ảo | Không đổi. Vẫn là đường gửi hình lên Zoom. `SceneResolver` đã bỏ mục `.input` khỏi cảnh phát để tránh hình lồng hình: áp cho mọi mã `zoom-*` |
| TZ.3 `ZoomSourceController` | Giữ nguyên, thành đường lùi. TZ.8 gom cả hai vào một `ZoomMeetingController` cho giao diện: chế độ "Luồng riêng (SDK)" hoặc "Chụp cửa sổ" |
| TZ.4 Nguồn bắt hình chung | `InputSource.Kind` thêm một case cho luồng Zoom; `InputDemand` dùng lại. `InputFrameHub` hiện chỉ nhận `WindowCaptureSource`: TZ.7 tổng quát hoá thành nhận bất kỳ nguồn khung nào (nên làm sau TZ.4 PR 2 để không sửa cùng tệp) |
| TR.7 Mượt khi Zoom đang họp | Lợi: bỏ được luồng chụp cửa sổ, bớt tải WindowServer. Phải đo lại bằng `scripts/do-zoom-tai.sh` |
| T1.20 ô Zoom (Nhận về / Gửi đi) | TZ.8 thêm phần chọn nguồn vào ô này; cần mẫu `design/` được Phuoc duyệt trước |
| TP.2, đề xuất 29 | TZ.9: tiếng từng người đưa vào phiên dịch, tự biết ai đang nói nên tự "Người nói mới" |
| TP.6 Phụ đề gốc của Zoom | Không đổi (TP.6 đã chọn không dùng SDK cho phụ đề) |
| Giai đoạn 2b | Khe Zoom chỉ có trên máy đang chạy cầu nối; nút trình chiếu xử lý như mọi `RenderItem.input` (kiến trúc mục 7) |

### 5.6 Thuật ngữ đề xuất (TZ.6 ghi vào `docs/thuat-ngu.md`, tệp nguy hiểm)

| Khái niệm | Tên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Một người trong phòng Zoom | Người dự | `ZoomParticipant` | Participant, thành viên |
| Một luồng hình Zoom nhận riêng (người nói, chia sẻ, khe) | Luồng Zoom | `ZoomFeed` | Zoom feed, stream |
| Chỗ cố định để gán một người dự | Khe | `ZoomSlot` | Slot, ô |
| Tiến trình phụ nạp SDK | Cầu nối Zoom | `ZoomBridge` | Bot, helper |

## 6. Hướng dẫn cho Phuoc: đăng ký ứng dụng trên Zoom Marketplace

Làm một lần, khoảng 10 phút, bằng **đúng tài khoản Zoom sẽ mở phòng buổi nhóm**. Tên nút có thể khác đôi chút vì Zoom hay đổi giao diện; TZ.5 sẽ chụp lại từng bước cho bài trợ giúp.

1. Mở https://marketplace.zoom.us, đăng nhập, bấm **Develop**, chọn **Build App**.
2. Chọn **General App**, bấm **Create**. Đặt tên, ví dụ "Man hinh hoi truong".
3. Ở mục cách quản lý ứng dụng, chọn **User-managed**.
4. Ở trang **Basic Information** (App Credentials): chép **Client ID** và **Client Secret**. Ô Redirect URL điền tạm `https://localhost` nếu bị bắt buộc.
5. Ở trang **Features**, mục **Embed**: bật **Meeting SDK**.
6. **Không bấm Submit, không Publish.** Ứng dụng để ở trạng thái phát triển là đủ cho phòng của chính tài khoản bạn.
7. Vào https://zoom.us/profile/setting, tab **Recording**: bật **Local recording** (bắt buộc để cho quyền ghi). Ghi lại bạn đang dùng gói Zoom nào (Basic, Pro, Business) và báo cho tôi: câu hỏi 1 ở mục 4.3 phụ thuộc điều này.
8. Dán Client ID và Client Secret vào Cài đặt của Hệ thống khi TZ.8 xong. Trước đó, cho bản thử TZ.5: tự lưu vào Keychain trên Mac bằng lệnh mà thread Mac đưa (như cách đã lưu khoá Gemini và Anthropic). **Không** dán khoá vào cuộc trò chuyện, không đưa vào repo.

Mỗi buổi nhóm (sau khi TZ.8 xong): mở phòng trong Zoom như thường, bấm "Nối Zoom" trong Hệ thống, rồi trong Zoom bấm vào người dự "Oneway Studio", chọn **Allow to Record Local Files** (hoặc cho làm đồng chủ phòng). Đề xuất 32 bỏ được bước bấm này.

## 7. TZ.5 Bản thử Meeting SDK (cổng)

**Model:** Opus 5.5 · **Chạy:** Mac (Remote Control) · **Ước lượng:** 2 ngày · **Phụ thuộc:** Phuoc làm xong mục 6 bước 1 đến 7; có máy thứ hai (hoặc điện thoại) vào cùng phòng · **Không merge mã vào ứng dụng:** bản thử nằm ở `Packages/TrinhChieuMedia/Sources/ZoomProbe` hoặc thư mục `Tools/zoom-probe` ngoài target ứng dụng; SDK **không** đưa vào repo (thêm `Vendor/ZoomSDK/` vào `.gitignore`, tải bằng `scripts/tai-zoom-sdk.sh` từ trang tải của Zoom sau khi Phuoc đăng nhập).

Việc: một công cụ dòng lệnh hoặc ứng dụng tối thiểu nạp SDK, vào phòng bằng JWT, xin quyền ghi, `startRawRecording`, đăng ký hình người dự và màn chia sẻ, ghi số liệu. Trả lời đủ 7 câu ở mục 4.3.

Kết quả ghi vào `docs/ket-qua-ban-thu-zoom-sdk.md`: bảng 7 câu (đạt, không đạt, số đo), phiên bản SDK, kích thước SDK trên đĩa, ảnh chụp báo ghi mà người dự khác thấy, danh sách entitlement, và **kết luận đi tiếp hay dừng**.

Tiêu chí đi tiếp: câu 1 đạt với tài khoản của Phuoc; nhận được ít nhất 2 người ở 720p và màn chia sẻ cùng lúc trên MacBook M1 Pro mà đầu ra chính vẫn đạt tiêu chí hai mức (`docs/kien-truc.md` mục 4.1) khi ứng dụng Zoom cùng chạy; câu 4 và 6 đạt. Câu 3 không đạt thì chỉ TZ.9 đổi hướng, không chặn phần hình.

## 8. TZ.6 Lõi luồng Zoom (Linux)

**Model:** Opus 5.5 · **Chạy:** Linux · **Ước lượng:** 2 ngày · **Phụ thuộc:** TZ.5 kết luận đi tiếp · **Một PR.** Không thêm thư viện. Không sửa tệp nguy hiểm ngoài `docs/thuat-ngu.md`.

Thư mục mới `CoreModel/Zoom/`, mọi thứ thuần, `Sendable`, `Codable`:

```swift
public struct ZoomParticipant: Sendable, Hashable, Codable, Identifiable {
    public var id: UInt32            // mã của Zoom, chỉ có nghĩa trong cuộc họp này
    public var displayName: String   // đã làm sạch: bỏ ký tự điều khiển, cắt 80 ký tự
    public var hasVideo: Bool, isTalking: Bool, isHost: Bool, isSelf: Bool
}
public struct ZoomShareSource: Sendable, Hashable, Codable { public var id: UInt32; public var ownerID: UInt32 }
public struct ZoomRoster: Sendable, Equatable, Codable {
    public var participants: [ZoomParticipant]; public var shares: [ZoomShareSource]
}
public enum ZoomFeed: Sendable, Hashable, Codable { case speaker, share, slot(Int) }   // slot 1...4
extension InputSourceID { static func zoomFeed(_:) -> InputSourceID; var zoomFeed: ZoomFeed? }

/// Người đang nói có quán tính; không đọc đồng hồ thật (nhận `now`).
public struct ActiveSpeakerTracker: Sendable { public mutating func observe(_ roster: ZoomRoster, now: Duration) -> UInt32? }

/// Gán người vào khe; nhớ theo tên hiện để gán lại khi người đó vào lại hoặc sau crash.
public struct ZoomSlotAssignments: Sendable, Equatable, Codable {
    public mutating func assign(_ participant: ZoomParticipant, to slot: Int)
    public mutating func clear(slot: Int)
    public func resolve(with roster: ZoomRoster) -> [Int: UInt32]     // khe -> mã người đang có mặt
}

/// Luồng nào cần đăng ký, cỡ nào. Thuần, dùng InputDemand của TZ.4.
public struct ZoomSubscription: Sendable, Hashable { public var feed: ZoomFeed; public var targetID: UInt32; public var resolution: ZoomResolution }
public enum ZoomSubscriptionPlanner { public static func plan(active: [InputSourceID], pickerOpen: Bool, roster:, assignments:, speaker:, limits:) -> [ZoomSubscription] }

/// Trạng thái phiên cho giao diện, có bảng ưu tiên lời báo (như InterpretationStatus của TP.4).
public enum ZoomSessionStatus: Sendable, Equatable { case notConfigured, idle, joining, waitingRoom, needsRecordingPermission, receiving, permissionRevoked, reconnecting(attempt: Int), meetingEnded, sdkOutdated, failed(ZoomFailure) }
```

- `InputSource.Kind` thêm `case zoomFeed(ZoomFeed)`; đọc khoan dung (bản cũ gặp loại lạ bỏ từng phần tử, đã có test ở TZ.4).
- Giới hạn mặc định (sửa theo số đo TZ.5): 4 luồng 720p cùng lúc, 8 ảnh nhỏ 180p.
- Test: quán tính người nói (đổi sau 1,5 giây, không chọn mình, người nói rời phòng); gán khe (trùng tên hai người, đổi tên giữa buổi, người rời rồi vào lại với mã mới, khứ hồi JSON, JSON hỏng); kế hoạch đăng ký (không cảnh nào dùng thì rỗng; vượt giới hạn thì khe lên màn thắng ảnh nhỏ; bảng chọn đóng thì không có ảnh nhỏ); tên hiện 10.000 ký tự và ký tự điều khiển không sập; 1.000 danh sách người dự ngẫu nhiên có hạt giống.
- `docs/thuat-ngu.md` mục 5.6; `.changes/tz6-loi-luong-zoom.md` (`minor`).

## 9. TZ.7 Cầu nối Zoom và nguồn khung (Mac)

**Model:** Opus 5.5 · **Chạy:** Mac · **Ước lượng:** 5 đến 6 ngày · **Phụ thuộc:** TZ.6; TZ.4 PR 2 đã merge (cùng sửa `InputFrameHub`) · **Hai PR:** PR 1 target cầu nối, XPC, vào phòng, danh sách người dự (chưa có hình); PR 2 hình vào `RenderEngine`.

- **Đóng gói (chốt 2026-12-10, phương án A, khớp `TZ.10-san-khau-zoom.md` mục 8.6):** target mới `Extensions/ZoomBridge` (`TrinhChieuZoomBridge.xpc`, dịch vụ XPC nhỏ đóng trong ứng dụng, không sandbox, **không liên kết SDK**). Mã dùng SDK nằm trong `ZoomBridgeHost.app` (Objective-C, `Extensions/ZoomBridge/Kit`, SDK ở `Contents/Frameworks` của nó), là **thành phần tải riêng** đặt ở `~/Library/Application Support/TrinhChieu/ZoomBridge/`. Dịch vụ XPC kiểm chữ ký (cùng Team ID, hardened runtime) rồi **chuyển hẳn tiến trình sang tệp chạy của thành phần bằng `execv`**; tiến trình mới nhận kết nối XPC đang chờ như một dịch vụ XPC bình thường. Thiếu hoặc sai chữ ký thì dịch vụ ở lại chế độ dự phòng, trả lỗi `kitMissing` hay `kitInvalid` (Hệ thống báo `bridgeMissing`), ứng dụng không bị kéo theo. **Sửa 2026-12-10 sau khi thử trên Mac:** bản đầu nạp mã SDK dạng `ZoomBridgeKit.bundle` bằng `NSBundle`; SDK khởi tạo được nhưng xác thực trả `InvalidParameter`, vì SDK tìm thư viện của nó theo tệp chạy chính (`@executable_path`). Thêm rpath vào tệp chạy chính thì SDK treo khi khởi tạo. Liên kết thẳng SDK vào một app có SDK ở `Contents/Frameworks` thì xác thực đạt, nên thành phần thành một app nhỏ và dịch vụ XPC `execv` sang nó. Lý do: một ứng dụng tải riêng không thể là dịch vụ XPC trong gói, mà kênh IOSurface cần XPC; đăng ký LaunchAgent riêng (phương án B) phải ghi plist hệ thống, gỡ rối; đóng SDK trong app (C) làm bản cài nặng thêm 633 MB. Giao thức XPC ở `Extensions/ZoomBridge/Shared` (phía Swift) và `Kit/ZBEngine.h` (phía thành phần, cùng bộ chọn): `open`, `send(JSON)`, `ping`, chiều về `receive(JSON)`. Lệnh JSON: `configure`, `join`, `leave` (PR 2 thêm đăng ký luồng); sự kiện: `status`, `roster`, `spotlight` (PR 2 thêm khung IOSurface).
- Bản dựng `ZoomBridgeHost.app` bằng `scripts/dung-zoom-bridge-kit.sh` từ `Vendor/ZoomSDK/` (máy có SDK); CI và máy không có SDK vẫn build được ứng dụng và dịch vụ XPC. Phần tải và cài thành phần cho người dùng cuối làm ở PR sau (cần nơi phát hành).
- Trong cầu nối: khởi tạo, `sdkAuth` bằng JWT, vào phòng không đăng nhập với tên hiện từ cài đặt, tắt camera và micro, không nối tiếng (TZ.9 mới nối), theo dõi quyền ghi rồi `startRawRecording`, tạo và huỷ `ZoomSDKRenderer` theo `setSubscriptions`. Khung YUV420p đổi sang BGRA vào bể IOSurface (3 đệm mỗi luồng), gửi mã IOSurface qua XPC.
- Trong ứng dụng: `ZoomFeedHub` (`InputFrameProvider`) bọc IOSurface thành texture qua `CVMetalTextureCache`, giữ khung mới nhất mỗi luồng sau `OSAllocatedUnfairLock`. `InputFrameHub` tổng quát hoá thành nhận mọi nguồn khung theo giao thức `InputFrameSource`. `ZoomBridgeClient` giám sát cầu nối theo bảng 5.4.
- Lớp có `zoom-*` là nội dung động: `FramePacer` và `SceneActivity.isStatic` coi như video, như `zoom-window` hiện nay.
- Test (CI macOS, không cần SDK): cầu nối giả nói đúng giao thức XPC, gồm crash giữa chừng, treo, gửi khung cỡ lạ, cỡ 0, đổi cỡ giữa chừng, gửi dồn dập; `ZoomFeedHub` giữ khung cuối đúng 5 giây. Đo 30 phút với 2 luồng 720p: bộ nhớ, khung rớt của đầu ra chính (quy tắc độ bền điểm 6).
- `docs/kien-truc.md`: bản đồ module, mục 4 (luồng), bảng thư viện ngoài chuyển dòng Zoom sang "đã duyệt".

Danh sách thử tay trên Mac:

1. Mở phòng bằng ứng dụng Zoom, máy thứ hai vào phòng và bật camera.
2. Trong Hệ thống nối phòng: Zoom hiện thêm người dự "Oneway Studio", không có hình, không có tiếng.
3. Cho người đó quyền ghi cục bộ: bảng Zoom của Hệ thống chuyển sang "Đang nhận".
4. Ghim `zoom-speaker` làm nền (F5): hình người nói phủ kín LED, không có viền hay tên của Zoom; chiếu Giăng 3:16 đè lên.
5. Máy thứ hai chia sẻ màn hình: `zoom-share` có hình, hình người nói vẫn còn ở nguồn riêng.
6. Giết tiến trình `TrinhChieuZoomBridge` bằng Activity Monitor: LED giữ khung cuối, không lộ màn nền, có cảnh báo, hình tự trở lại trong 15 giây (có thể phải cho quyền ghi lại: ghi rõ kết quả).
7. Tắt Wi-Fi 20 giây rồi bật: như bước 6.
8. Chủ phòng thu hồi quyền ghi: hình dừng, cảnh báo đúng chữ.
9. Giết Hệ thống (`kill -9`): người dự "Oneway Studio" rời phòng trong 10 giây; mở lại Hệ thống thì vào lại.
10. Bật Cửa sổ phát và camera ảo: máy thứ hai không thấy hình lồng hình.

## 10. TZ.8 Giao diện chọn người lên LED (Mac)

**Model:** Fable 5.2 làm mẫu, Opus 5.5 code · **Ước lượng:** mẫu 1 ngày, code 3 đến 4 ngày · **Phụ thuộc:** TZ.7 PR 1 (mẫu làm song song được, trên Linux); T1.20 đã có ô Zoom · **PR 1 mẫu `design/`, chờ Phuoc duyệt; PR 2 code.**

Nội dung mẫu (bổ sung `design/live.html` ô Zoom của T1.20 và `design/settings-outputs.html`):

- **Ô Zoom, nửa "Nhận về":** hình xem trước là nguồn đang lên LED. Dưới hình là hàng chọn nguồn một chạm: Người nói, Chia sẻ, Khe 1 đến 4 (khe trống hiện mờ). Bấm một nút là nguồn đó lên vùng Zoom của Cảnh đầu ra (hoặc làm nền khi cảnh không có vùng Zoom); bấm lần nữa là tắt. F5 giữ nghĩa cũ: bật, tắt nguồn đang chọn.
- **Bảng người dự** (bật ra từ ô Zoom, hoặc ⌘K "Người dự Zoom"): lưới ảnh nhỏ sống kèm tên, viền sáng ở người đang nói, tìm theo tên không dấu (`VietText`). Bấm một người: lên Khe 1 và lên LED ngay (đường nhanh nhất, 2 lần bấm từ màn Trực tiếp). Kéo người vào khe khác để chuẩn bị trước. Phím 1 đến 4 khi bảng mở: gán người đang chọn vào khe.
- **Trạng thái:** chưa cài khoá, đang nối, kẹt phòng chờ, chờ quyền ghi (kèm một câu chỉ cách cho quyền trong Zoom), đang nhận, mất kết nối, phòng kết thúc. Mỗi trạng thái một dòng ở ô Zoom, theo `ZoomSessionStatus`.
- **Cài đặt › Zoom:** Client ID, Client Secret (ô mật khẩu, lưu Keychain), tên hiện của người dự phụ, số phòng mặc định, công tắc "Tự nối khi ứng dụng Zoom vào phòng", chọn chế độ Luồng riêng hoặc Chụp cửa sổ.
- **Nối phòng:** dán đường mời hoặc số phòng và mật khẩu; Hệ thống tự đọc số phòng từ đường mời. Đề xuất 33 bỏ bước dán.
- Xem trước = LED: bản xem trước đầu ra chính hiện đúng khe như LED, kể cả khi chưa cắm LED (quy tắc ở `CLAUDE.md` mục 1; khe là `RenderItem.input` trong cùng cảnh nên tự đúng).
- Bài trợ giúp `App/Resources/Help/zoom-luong-rieng.md`: mục 6 của tệp này kèm ảnh chụp từ TZ.5, và mục "Vì sao mọi người thấy báo đang ghi".

Kiểm ở 1280, 1512, 1920, giao diện tối. Danh sách thử tay viết khi mẫu được duyệt.

## 11. TZ.9 Tiếng từng người vào phiên dịch (sau, tuỳ kết quả câu 3)

**Ước lượng:** 3 ngày · **Phụ thuộc:** TZ.7, TP.2 PR 2 · **Chỉ làm nếu câu 3 ở mục 4.3 đạt.**

- Cầu nối nối tiếng với âm lượng ra bằng 0, nhận `onOneWayAudioRawDataReceived`, gửi PCM theo từng người qua XPC.
- Phiên dịch có thêm nguồn tiếng "Người đang nói trên Zoom": tiếng sạch của đúng một người, không lẫn tiếng hội trường, nên nhận dạng tốt hơn đường qua bàn trộn. Đổi người nói thì tự gọi "Người nói mới" (đóng đề xuất 29 cho phía Zoom).
- **Không** dùng tiếng này để phát ra hội trường: đường tiếng ra loa vẫn là ứng dụng Zoom qua Wing. Trộn tiếng từng người thuộc lõi âm thanh giai đoạn 3.

## 12. Tự đánh giá theo bốn tiêu chí

1. **Tham khảo:** vMix (Zoom là nguồn vào, gán người vào ô), ZoomISO (mỗi người một đầu ra NDI), OBS (chụp cửa sổ). Lấy: khe cố định, người nói tự theo. Bỏ: mỗi người một đầu ra vật lý (không cần trên một máy). Làm khác: khe là Nguồn vào trong Cảnh đầu ra, nên chữ bài hát, câu Kinh Thánh và phụ đề dịch đè lên hình người dự trong cùng một bộ dựng hình.
2. **Tiêu chí chất lượng:** cô lập lỗi bằng tiến trình riêng; không sửa tệp nguy hiểm về định dạng hay lệnh; khoá ở Keychain; mẫu trước khi code giao diện. **Lưu ý:** thêm một thư viện đóng (Phuoc duyệt 2026-12-03, dòng ở `docs/kien-truc.md` mục 6); phụ thuộc chính sách của Zoom, đã đổi hai lần trong hai năm (2024 và 2026).
3. **Điểm vượt trội:** lời bài hát, Kinh Thánh, phụ đề dịch hai chiều nằm cùng khung với hình người dự Zoom mà không cần phần mềm trộn hình thứ hai; tiếng từng người đi thẳng vào bộ dịch (TZ.9). Khuyết: chỉ với phòng của tài khoản mình.
4. **Ít thao tác:** đưa một người bất kỳ lên LED: 2 lần bấm (mở bảng, bấm người). Người đang nói lên LED: 1 lần bấm hoặc F5. Hôm nay với chụp cửa sổ: sang Zoom, tìm người, ghim, quay lại, khoảng 5 thao tác và rời màn điều khiển. Việc phải làm thêm mỗi buổi: 1 lần cho quyền ghi trong Zoom (đề xuất 32 bỏ được).

Khu bị ảnh hưởng: `CoreModel/Zoom` (mới), `CoreModel/Input`, `RenderEngine/InputFrames`, `App/Inputs`, `App/Live` (ô Zoom), `App/Settings`, target mới `Extensions/ZoomBridge`, `App/project.yml`, ký và đóng gói (`scripts/cai-app.sh`), `docs/kien-truc.md`, `docs/thuat-ngu.md`.

## 13. Nguồn (đọc 2026-12-03)

1. Zoom, "Raw data", Meeting SDK cho macOS: https://developers.zoom.us/docs/meeting-sdk/macos/custom-ui/advanced-features/raw-data/
2. Zoom, "Transitioning to On Behalf Of (OBF) tokens in Meeting SDK apps": https://developers.zoom.us/blog/transition-to-obf-token-meetingsdk-apps/
3. Zoom, "Get started", Meeting SDK cho macOS: https://developers.zoom.us/docs/meeting-sdk/macos/get-started/
4. Zoom, tham chiếu `ZoomSDKRenderer`: https://marketplacefront.zoom.us/sdk/meeting/macos/interface_zoom_s_d_k_renderer.html
5. Zoom, ghi chú bản 6.3.0 cho macOS: https://developers.zoom.us/changelog/meeting-sdk/macos/6.3.0/
6. Zoom, hỏi đáp về thay đổi cấp phép Meeting SDK: https://developers.zoom.us/docs/meeting-sdk/obf-faq/
7. Diễn đàn Zoom, nhân viên Zoom trả lời về phí và ứng dụng không công bố (2025-02): https://devforum.zoom.us/t/zoom-meeting-sdk-pricing-and-free-usage/126709
8. Diễn đàn Zoom, nhân viên Zoom trả lời về giấy phép raw data (2023-05): https://devforum.zoom.us/t/access-raw-data-with-meeting-sdk-requires-the-host-to-be-licensed/87871
9. Diễn đàn Zoom, bên thứ ba (không phải nhân viên Zoom) nói chủ phòng cần gói trả tiền (2025-11): https://devforum.zoom.us/t/access-to-meeting-sdk-raw-audio-without-special-enablement/138622
10. Zoom, yêu cầu duyệt tính năng Meeting SDK: https://developers.zoom.us/docs/distribute/sdk-feature-review-requirements/
11. Zoom, giới thiệu Realtime Media Streams: https://developers.zoom.us/blog/realtime-media-streams/
