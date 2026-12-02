# Ưu tiên lại lộ trình: chốt chức năng chính, Zoom, phiên dịch trực tiếp bằng AI

Lập ngày 2026-12-01 (Fable 5.2) theo lời Phuoc: "Ưu tiên làm các chức năng chính trước, với Zoom và chức năng tích hợp phiên dịch trực tiếp AI".

> **Thứ tự việc và tiến độ hiện hành nằm ở [`plans/CHECKLIST.md`](../CHECKLIST.md)** (2026-12-01: thêm T1.15, T1.16, TZ.4, chặng 1c từ ĐC1 đến ĐC8; xếp theo nguyên tắc nền tảng, dùng thường xuyên và AI trước, nâng cao sau). Tệp này giữ lập luận và thiết kế của chặng 1b.

**Trạng thái: Phuoc đã duyệt ngày 2026-12-01.** Phuoc cũng đã trả lời bốn câu hỏi và xác nhận phần âm thanh (mục 8). Đặc tả từng task nằm cùng thư mục này; task chưa có tệp đặc tả thì chưa được code.

## 1. Tóm tắt

Cách tôi hiểu yêu cầu: (a) dồn sức đóng cho xong phần lõi để chiếu được một buổi nhóm thật, gác các việc trau chuốt và mở rộng; (b) kéo Zoom (giai đoạn 4 cũ) và phiên dịch trực tiếp (một phần giai đoạn 7 cũ) lên làm ngay sau phần lõi, trước đa đầu ra LED (2), đồng bộ nhiều máy (2b) và trộn nguồn vào (3).

Ba khuyến nghị chính:

1. **Chức năng chính:** code MVP gần như đã đủ. Thứ còn thiếu để dùng thật không phải là code mới mà là **dữ liệu Kinh Thánh thật, một phiên kiểm gộp trên Mac và một buổi nhóm thật**. Gộp mọi việc "chờ Mac" của T1.6 đến T1.10 thành một task (T1.12), tách 9 bài hướng dẫn ra làm sau.
2. **Zoom hai chiều** (Phuoc chốt): chiều đi làm **cửa sổ phát** trước (chữ nét, 3 ngày) rồi **camera ảo** ngay sau (Phuoc đã có tài khoản Apple Developer). Chiều về làm **nguồn Zoom**: chụp cửa sổ Zoom đưa lên màn hội trường. Tiếng hai chiều tạm đi qua bàn trộn âm của hội trường, chưa viết thiết bị âm thanh ảo.
3. **Phiên dịch trực tiếp Anh và Việt qua lại, dùng API đám mây** (Phuoc chốt): kiến trúc bộ máy thay được, và **đo trước khi chọn nhà cung cấp** (task TP.0, như bản thử Metal). Không làm bộ máy trên máy ở chặng này. Phụ đề đi ra bốn nơi: vùng phụ đề trên đầu ra, cửa sổ phát cho Zoom, phụ đề gốc của Zoom, và trang phụ đề trên điện thoại (quét mã QR, mỗi người tự chọn ngôn ngữ).

Tổng công ước lượng: chốt lõi 6 đến 8 ngày, Zoom 15 ngày, phiên dịch 27 đến 30 ngày. Với 2 chuỗi song song là khoảng 6 đến 7 tuần lịch.

## 2. Chức năng chính của MVP

### 2.1 Định nghĩa

"Chức năng chính" là những gì cần để **một người trực chiếu trọn một buổi nhóm Chúa Nhật bằng Hệ thống, không phải mở phần mềm khác**:

| # | Chức năng | Trạng thái (đối chiếu `main` ngày 2026-12-01) |
| --- | --- | --- |
| 1 | Thư viện bài hát và media, tìm không dấu | Code xong (T1.1, T1.3) |
| 2 | Kinh Thánh gõ địa chỉ là ra | Code xong (T1.2, T1.10). **Chưa có bản dịch thật nào trong thư viện** |
| 3 | Chương trình buổi nhóm có giờ dự kiến và giờ thật | Code xong (T1.8) |
| 4 | Lưới trực tiếp, phím, xoá lớp, Tập dượt, Đóng băng | Code xong (T1.8). Chờ đo và thử tay trên Mac |
| 5 | Trình soạn lời và trang chiếu | Code xong (T1.9), thử Mac đạt 5/6, đang tạm dừng |
| 6 | Bảng lệnh ⌘K | Code xong (T1.10). Chờ đo tiêu chí 1, 4 |
| 7 | Một đầu ra chính và một màn hình nhắc, không bao giờ đen màn | Code xong (T1.6, T1.7). Chờ ảnh chuẩn và số đo trên Mac mini |
| 8 | Nhập lời bài hát, PDF, ảnh, video | Code xong (T1.4) |
| 9 | Sao lưu, gói mang đi | Code xong (T1.3) |

### 2.2 Phần còn thiếu

| Việc | Vì sao là lõi | Ai chặn |
| --- | --- | --- |
| Nhập Bản Truyền Thống 1925 (xác minh giấy phép, mã băm, đối chiếu tên 66 sách) | Không có bản dịch thì chức năng 2 không dùng được | Làm được trên Mac của Phuoc, không cần Phuoc gửi gì |
| Nhập Bản Hiệu Đính 2010 | Bản Phuoc cần cho buổi nhóm | **Chờ Phuoc gửi tệp** (định dạng nào cũng được, tôi đọc tệp rồi viết bộ nhập nếu cần) |
| Phiên kiểm gộp trên Mac: kịch bản `docs/kich-ban-thu-mvp.md`, số đo và ảnh chụp còn nợ của T1.6 đến T1.10, 3 bước thử PR #33 | Chưa chạy trọn kịch bản lần nào trên máy thật | Cần Mac của Phuoc bật, khoảng nửa ngày |
| Đo trên Mac mini M4 với 3 màn, có Zoom và Chrome | Tiêu chí bắt buộc Phuoc duyệt 2026-11-27 | Cần Phuoc ở hội trường |
| Một buổi nhóm thật | Cổng hoàn thành giai đoạn 1 | Phuoc |

### 2.3 Thứ gác lại (không phải chức năng chính)

| Việc | Xếp vào |
| --- | --- |
| 9 bài hướng dẫn trong ứng dụng (phần 1 của T1.11) | Sau chặng phiên dịch, vì giao diện còn thêm bảng mới; viết sớm phải viết lại. Sonnet 5.5 |
| ĐC1 đến ĐC19 (`docs/doi-chieu-tinh-nang.md`) | **Cập nhật 2026-12-01: đã gộp vào lộ trình theo lời Phuoc, xem `plans/CHECKLIST.md` mục 4.3 đến 4.5.** Nội dung cũ: giữ nguyên trạng thái "chờ duyệt", xếp sau chặng phiên dịch. Hai câu hỏi 1 và 2 của tài liệu đó vì vậy chưa cần trả lời. Câu 3 (phát YouTube, Facebook) và câu 4 (bàn trộn hình, camera quay quét) không chặn việc nào ở đây |
| Ký số, notarize, tự cập nhật | Giữ ở giai đoạn 8. Riêng camera ảo cần ký sớm (mục 3) |
| Đa đầu ra LED (2), đồng bộ nhiều máy (2b), trộn nguồn vào và lõi âm thanh (3), remote (5), nhập nâng cao (6) | Sau chặng phiên dịch, thứ tự cũ |

Ưu: buổi nhóm thật đến sớm nhất, góp ý thật định hướng phần sau. Khuyết: đa đầu ra LED lùi khoảng 5 đến 6 tuần; nếu màn LED cần khung vẽ riêng ngay buổi đầu (đề xuất 4 ở `docs/de-xuat.md`) thì phải kéo phần đó lên.

## 3. Tích hợp Zoom

### 3.1 Bài toán

Buổi nhóm lai: người trên Zoom cần thấy lời bài hát, câu Kinh Thánh, video và (sau này) phụ đề dịch, đồng thời vẫn thấy người giảng qua camera. Máy đích là Mac mini M4 base đã dùng hết 3 cổng màn và đang chạy Zoom cùng Chrome.

### 3.2 Phương án đưa hình lên Zoom

| Phương án | Ưu | Khuyết | Công |
| --- | --- | --- | --- |
| **A. Chia sẻ thẳng màn LED trong Zoom** (không code) | Dùng được hôm nay | Hình Zoom buộc giống màn LED. Khi LED có khung vẽ dị hình (giai đoạn 2) thì người trên Zoom thấy hình méo hoặc dải dài. Không đặt được phụ đề riêng cho Zoom | 0 |
| **B. Cửa sổ phát.** Hệ thống mở thêm một đầu ra dạng cửa sổ 16:9 (1920x1080), Zoom chọn "Chia sẻ, Cửa sổ" | Không cần tài khoản Apple Developer, không cài tiện ích hệ thống. Zoom nén màn hình chia sẻ nhẹ tay hơn hình webcam nên **chữ nét**. Camera thật vẫn là hình webcam của Zoom, người xem thấy cả hai. Cửa sổ có thể nằm khuất sau cửa sổ chính trên màn điều khiển | Người trực bấm 3 lần trong Zoom mỗi buổi. Video chuyển động cần bật "Tối ưu cho video" trong Zoom, khi đó Zoom mã hoá 1080p tốn thêm CPU (phải đo dưới tải). Thu nhỏ cửa sổ xuống Dock thì Zoom mất hình: Hệ thống phải chặn thu nhỏ và cảnh báo | 3 ngày |
| **C. Camera ảo** (Camera Extension của CoreMediaIO) | Zoom, Meet, Teams thấy như một webcam. Chọn một lần, các buổi sau tự nhớ. Dùng được ở "Chia sẻ, Nâng cao, Nội dung từ camera thứ hai" để vẫn giữ camera thật | Là tiện ích hệ thống: cần **tài khoản Apple Developer trả phí** để ký, ứng dụng phải nằm trong `/Applications`, người dùng cho phép một lần trong Cài đặt hệ thống (theo phiên WWDC22 10022). Nếu dùng làm webcam chính thì Zoom nén mạnh, chữ nhỏ bị nhoè, và mất chỗ của camera thật cho tới khi Hệ thống tự ghép camera với chữ (giai đoạn 3) | 6 ngày |
| D. NDI ra | Chất lượng cao trong mạng nội bộ, dùng lại cho giai đoạn 3 | Zoom trên Mac không nhận NDI trực tiếp, phải chạy thêm công cụ chuyển NDI thành webcam: thêm một phần mềm, thêm tải | 4 ngày |
| E. Syphon sang OBS rồi camera ảo của OBS | Không cần tài khoản | Thêm OBS chạy thường trực trên máy đã nặng tải; thư viện ngoài chưa duyệt | 3 ngày |
| F. Zoom Meeting SDK nhúng vào Hệ thống | Điều khiển Zoom từ trong Hệ thống, lấy hình từng người | SDK nhị phân lớn, điều khoản riêng, phải đăng ký ứng dụng với Zoom, công rất lớn, lệ thuộc lịch cập nhật của Zoom | 3 tuần trở lên |
| G. Cổng HDMI ra card thu hình | Ổn định kiểu truyền thống | Mac mini đã hết cổng màn; tốn phần cứng | 0 code |

**Khuyến nghị: B trước, C ngay sau.** Kế hoạch gốc ghi "camera ảo là chính, kèm cửa sổ phát khi cần chữ nét". Phuoc đã có tài khoản Apple Developer (2026-12-01) nên C không còn bị chặn; tôi vẫn đặt B trước vì hai lý do: việc chính trên Zoom là chữ, mà chữ cần nét; và camera thật vẫn cần chỗ webcam cho tới giai đoạn 3. B cũng là bước nền của C (cùng một đầu ra 16:9, chỉ khác đích nhận). C làm liền sau, vì nó là đường duy nhất cho Meet, Teams và là nền cho "hình ghép camera với chữ" về sau. A dùng tạm ngay từ hôm nay trong lúc chờ. D để giai đoạn 3 như cũ. E, F, G không làm.

Cả B và C lấy chung texture của bộ trộn, đúng thiết kế "một hình dùng cho mọi đầu ra". Cửa sổ phát phải được vẽ đều theo display link (quy tắc "lớp giữ nhịp" ở `docs/kien-truc.md` mục 4.1), nên đặt nó trên màn điều khiển còn giúp giữ nhịp cho các đầu ra khác.

### 3.3 Tiếng lên Zoom

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **Qua bàn trộn âm của hội trường:** tiếng media của Hệ thống ra bàn trộn như đang làm, bàn trộn trả một đường tổng hợp về Mac làm micro của Zoom | Không code. Người trên Zoom nghe đúng thứ hội trường nghe | Cần bàn trộn có đường ra phụ (aux hoặc USB) |
| Thiết bị âm thanh ảo có sẵn (BlackHole) | Miễn phí, không cần bàn trộn | Cài thêm phần mềm ngoài; người trực phải hiểu định tuyến |
| Tự viết thiết bị âm thanh ảo | Trọn vẹn | Chạy trong dịch vụ âm thanh của hệ thống, lỗi là ảnh hưởng cả máy; công lớn |

**Khuyến nghị:** dùng đường bàn trộn ở chặng này. Thiết bị âm thanh ảo và mix-minus bằng phần mềm giữ ở giai đoạn 3 và 4 như kế hoạch gốc.

**Phuoc xác nhận (2026-12-01): bàn trộn là Behringer Wing 48 kênh.** Theo hiểu biết của tôi (chưa đối chiếu sách hướng dẫn, kiểm lại ở TZ.3), Wing có sẵn giao tiếp âm thanh USB 48 vào 48 ra, nên một sợi USB từ Wing vào Mac mini là đủ, không cần mua thêm thiết bị. Sơ đồ đề nghị:

| Đường | Từ | Tới | Ghi chú |
| --- | --- | --- | --- |
| Tiếng buổi nhóm lên Zoom | Wing: một bus riêng "Gửi Zoom" gồm mọi thứ **trừ** kênh tiếng Zoom về | Wing USB ra 1 và 2, Zoom chọn Wing làm micro | Mix-minus làm ngay trên Wing. Zoom chỉ đọc hai kênh đầu của thiết bị |
| Tiếng media của Hệ thống | Hệ thống phát ra thiết bị Wing (USB vào Wing 1 và 2) | Một cặp kênh trên Wing | Dùng cài đặt thiết bị âm thanh đã có ở T1.7 |
| Tiếng người trên Zoom về hội trường | Zoom chọn loa là **cổng tai nghe 3,5 mm của Mac mini** | Cổng Aux của Wing, thành một kênh riêng | Phải tách khỏi tiếng media: Zoom và Hệ thống đều phát vào hai kênh đầu của một thiết bị, nếu cùng chọn Wing thì hai tiếng trộn vào nhau và không làm mix-minus được |
| Tiếng cho phiên dịch | Wing: một bus "Lời nói" chỉ gồm micro người giảng và người thông dịch, không nhạc, không vang | Wing USB ra 3 | Tiếng khô, sạch nhạc là yếu tố cải thiện nhận dạng nhiều nhất. Vì vậy TP.2 phải cho chọn **kênh** của thiết bị nhiều kênh, không chỉ chọn thiết bị |

Ưu: không thêm phần cứng, không viết thiết bị âm thanh ảo, tiếng phiên dịch sạch. Khuyết: cần người phụ trách âm thanh cài hai bus trên Wing một lần và lưu vào cảnh của bàn; tiếng Zoom về đi đường analog. Cho Hệ thống chọn cặp kênh phát (để Zoom và media cùng đi USB) là đề xuất 21 ở `docs/de-xuat.md`.

### 3.4 Đưa người trên Zoom lên màn hội trường (Phuoc chốt cần, 2026-12-01)

| Phương án | Ưu | Khuyết | Công |
| --- | --- | --- | --- |
| **Chụp cửa sổ Zoom** bằng ScreenCaptureKit, cắt lấy vùng hình, đưa vào bộ trộn như một lớp video trực tiếp | Khung của Apple, không thêm thư viện, không cần phần cứng. Lấy được cả tiếng của riêng ứng dụng Zoom (dùng cho phiên dịch, mục 4) | Chụp cả viền và nút của Zoom nên phải cắt vùng; người trực phải để Zoom ở chế độ hiện người nói (hoặc ghim một người). macOS hỏi quyền "Ghi màn hình" một lần và nhắc lại định kỳ. Trễ thêm vài khung | 6 ngày |
| Zoom xuất NDI (tính năng của Zoom Rooms và một số gói) rồi Hệ thống nhận NDI | Hình sạch từng người, không viền | Phụ thuộc gói Zoom; cần NDI SDK (đã duyệt cho giai đoạn 3) | 5 ngày, nếu gói Zoom có |
| Zoom Meeting SDK | Hình từng người, điều khiển trọn | Như phương án F ở mục 3.2 | 3 tuần trở lên |
| Cắm thêm màn ảo hoặc card thu hình để Zoom chiếu toàn màn ra | Hình sạch | Mac mini hết cổng; thêm phần cứng | 0 code |

**Khuyến nghị: chụp cửa sổ Zoom** (task TZ.3). Đây là lát đầu tiên của hạ tầng "nguồn vào" giai đoạn 3, làm đúng hợp đồng để camera và NDI sau này dùng lại. Cần thêm một loại `RenderItem` cho nguồn trực tiếp (tệp nguy hiểm `RenderScene.swift`): nguồn chỉ có trên máy chủ, đúng "đường phụ" đã ghi ở `docs/kien-truc.md` mục 7.

Tiếng hai chiều: theo sơ đồ Wing ở mục 3.3 (tiếng Zoom về qua cổng tai nghe vào Aux của Wing; bus "Gửi Zoom" không chứa kênh đó nên người trên Zoom không nghe vọng). Mix-minus bằng phần mềm giữ ở giai đoạn 3 và 4. Trễ hình của nguồn Zoom lên màn (ước 3 đến 5 khung) phải đo ở TZ.3 để khớp miệng với tiếng.

## 4. Phiên dịch trực tiếp bằng AI

### 4.1 Đường đi

```
Tiếng (bàn trộn, micro, hoặc tiếng của Zoom) ─► Nhận biết ngôn ngữ và nhận dạng giọng nói ─► Lời gốc (chữ) ─► Dịch ─► Ghép dòng phụ đề ─► Nơi hiển thị
                                                          │
                              Biết trước nội dung: câu Kinh Thánh, lời bài hát ─► dùng bản văn có sẵn, không dịch máy
```

Độ trễ chấp nhận được cho phụ đề đọc: 2 đến 4 giây từ lúc nói tới lúc dòng dịch đứng yên trên màn. Dòng đã lên màn LED thì **không sửa lại** (chữ nhảy trên màn lớn rất khó chịu); bản nháp đang đổi chỉ hiện trên màn điều khiển.

Phuoc chốt (2026-12-01): **dịch Anh và Việt qua lại**. Hệ quả: bộ nhận dạng phải nghe được cả hai tiếng và tự biết người nói đang dùng tiếng nào (diễn giả nước ngoài nói tiếng Anh có người thông dịch chen tiếng Việt, hoặc người trên Zoom nói tiếng Anh). Mỗi đoạn lời gốc mang nhãn ngôn ngữ; đoạn tiếng Anh dịch sang Việt, đoạn tiếng Việt dịch sang Anh. Mỗi nơi hiển thị chọn một ngôn ngữ đích: màn hội trường thường là tiếng Việt, Zoom và điện thoại tuỳ người xem. Khi lời gốc đã đúng ngôn ngữ đích của nơi đó thì hiện lời gốc (làm phụ đề cho người khiếm thính) hoặc để trống, tuỳ cài đặt.

### 4.2 Nhận dạng giọng nói

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **Dịch vụ đám mây, truyền trực tiếp** (ứng viên: Soniox, Google, Deepgram, Azure) | Chất lượng tiếng Việt cao nhất hiện có, trễ khoảng 0,3 đến 1 giây, gần như không tốn CPU, GPU, RAM của Mac mini. Nhận danh sách từ riêng (tên sách, tên người trong Kinh Thánh). Gọi bằng `URLSession` WebSocket, không thêm thư viện | Tiếng buổi nhóm rời khỏi hội trường. Cần mạng ổn định trong lúc mạng còn gánh Zoom. Tốn phí theo giờ: Soniox ghi 0,12 USD, Google 0,54, Deepgram 0,75, Azure 1,00 đến 1,60 USD mỗi giờ (số từ trang so sánh của chính Soniox, cập nhật 2026-09-23, chưa kiểm chéo). Lệ thuộc nhà cung cấp |
| **Bộ nhận dạng của Apple** (`SpeechTranscriber`, macOS 26 trở lên) | Miễn phí, riêng tư, chạy trên chip thần kinh nên ít tranh GPU với phần dựng hình, không thêm thư viện | **Chưa chắc có tiếng Việt:** danh sách lúc ra mắt gồm Quảng Đông, Hoa, Anh, Pháp, Đức, Ý, Nhật, Hàn, Bồ, Tây Ban Nha, không có tiếng Việt; phải hỏi máy thật bằng `supportedLocales`. Cần macOS 26, trong khi Hệ thống hỗ trợ từ macOS 15 |
| **Whisper trên máy** (WhisperKit, đã có trong danh sách thư viện duyệt cho giai đoạn 7; mô hình large-v3-turbo hoặc PhoWhisper chuyên tiếng Việt) | Riêng tư, không phí, không cần mạng | Trễ 3 đến 6 giây. Hay "bịa chữ" khi im lặng hoặc có nhạc. Tốn khoảng 1,5 đến 2 GB RAM và tranh tài nguyên với Zoom, Chrome và phần dựng hình trên máy 16 GB: đúng rủi ro Phuoc đã nêu ngày 2026-11-27. Số này là ước lượng của tôi, phải đo |
| **Whisper trên máy thứ hai trong mạng nội bộ** (MacBook Pro M1 Pro 32 GB làm "máy phiên dịch", gửi chữ về máy chiếu) | Riêng tư mà không đụng tải máy chiếu. Hợp hướng nhiều máy của giai đoạn 2b | Thêm một máy phải bật và nối mạng mỗi buổi; trễ vẫn 3 đến 6 giây |

### 4.3 Dịch

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **Mô hình ngôn ngữ lớn qua API** (ứng viên: Claude Haiku 5.5), kèm bảng thuật ngữ Tin Lành và vài câu ngữ cảnh trước đó | Hiểu ngữ cảnh bài giảng, giữ đúng thuật ngữ ("Đức Chúa Trời", "Hội Thánh", "sự xưng công bình"), sửa được lỗi nhận dạng nhỏ nhờ ngữ cảnh. Bảng thuật ngữ do Phuoc chỉnh được | Cần mạng. Phí ước 1 đến 2 USD cho buổi 2 giờ (ước lượng của tôi, chưa đo). Thêm 0,5 đến 1,5 giây trễ |
| Dịch kèm sẵn của dịch vụ nhận dạng (Soniox, Azure) | Một kết nối cho cả hai việc, trễ thấp nhất | Không ép được bảng thuật ngữ sâu; chất lượng văn phong thần học chưa biết |
| Dịch máy trên máy của Apple (khung Translation, có tiếng Việt) | Miễn phí, riêng tư, nhẹ | Dịch từng câu rời, không ngữ cảnh, không bảng thuật ngữ: thuật ngữ thần học dễ sai |
| Mô hình ngôn ngữ chạy trên máy | Riêng tư | Quá nặng cho Mac mini 16 GB đang chạy Zoom |

### 4.4 Khuyến nghị: API đám mây, chọn nhà cung cấp bằng số đo

Phuoc chốt (2026-12-01): **dùng API**. Vì vậy:

- **Một đường duy nhất ở chặng này:** nhận dạng đám mây truyền trực tiếp (tự nhận biết Anh hay Việt), dịch bằng mô hình ngôn ngữ lớn có bảng thuật ngữ hai chiều.
- **Không làm bộ máy trên máy ở chặng này** (bỏ Whisper và bộ của Apple khỏi lộ trình; WhisperKit giữ nguyên ở giai đoạn 7). Ưu: bớt khoảng 4 ngày công, không rủi ro tải máy. Khuyết: mất mạng thì phiên dịch dừng; Hệ thống báo rõ trên màn điều khiển, phụ đề đang hiện tự mờ đi, buổi chiếu không bị ảnh hưởng. Bộ máy dự phòng trên máy là đề xuất 20 ở `docs/de-xuat.md`.
- **Nút Tạm dừng phiên dịch** luôn trong tầm tay (lời làm chứng, lời cầu nguyện riêng); khi tạm dừng không có tiếng nào rời máy.
- Kế hoạch gốc ghi "nhận dạng trên máy, dịch đám mây"; quyết định của Phuoc thay điều này.
- **Chưa chốt nhà cung cấp.** Task TP.0 đo trên bản ghi âm thật (một đoạn giảng tiếng Việt, một đoạn tiếng Anh, một đoạn có thông dịch xen kẽ): tỉ lệ sai chữ mỗi tiếng (riêng cả nhóm từ Kinh Thánh), nhận đúng ngôn ngữ khi đổi tiếng, điểm bản dịch hai chiều, độ trễ, chi phí, khung rớt dưới tải chuẩn. Quyết định ghi vào `docs/ket-qua-ban-thu-phien-dich.md` kèm ưu khuyết.

Kiến trúc để không bị khoá vào một nhà cung cấp: hai giao thức `SpeechTranscribing` và `TextTranslating`, mỗi bộ máy là một bộ chuyển đổi. Dịch vụ phiên dịch nằm ở **tầng điều khiển** (đúng chỗ `docs/kien-truc.md` mục 2 đã dành cho AI): nó gửi `ShowCommand`, không gọi thẳng `RenderEngine`. Khoá API lưu trong Keychain, không ghi vào tệp thư viện.

### 4.5 Nơi phụ đề hiện ra

| Nơi | Ưu | Khuyết | Khuyến nghị |
| --- | --- | --- | --- |
| Vùng phụ đề trên đầu ra chính (2 dòng, dải dưới) | Ai cũng thấy, không cần thiết bị. Là nơi chính khi diễn giả nói tiếng Anh và hội chúng cần tiếng Việt | Che một phần trang chiếu, làm phân tâm khi không cần; bản dịch sai lên thẳng màn lớn | Có, **mặc định tắt**, bật bằng một phím cho từng đầu ra |
| Cửa sổ phát cho Zoom (mục 3) | Người trên Zoom thấy ngay, không phải bật gì | Dính cứng vào hình | Có, mặc định bật khi đang phiên dịch |
| Phụ đề gốc của Zoom (chủ phòng lấy "mã API phụ đề bên thứ ba", Hệ thống gửi chữ vào) | Từng người trên Zoom tự bật tắt, không che hình | Mỗi buổi chủ phòng phải chép mã một lần; một dòng chảy một ngôn ngữ; định dạng yêu cầu và giới hạn phải đọc lại tài liệu Zoom khi viết đặc tả (tôi mới xác minh được qua diễn đàn nhà phát triển Zoom, bài 2025-09) | Có, sau |
| **Trang phụ đề trên điện thoại:** quét mã QR trên màn, mở trang web trong mạng nội bộ, chọn ngôn ngữ | Không làm phiền ai, nhiều ngôn ngữ cùng lúc, cỡ chữ tuỳ người, người khiếm thính đọc được lời gốc tiếng Việt | Cần Wi-Fi hội trường cho khách; phải viết máy chủ web nhỏ trong ứng dụng (một lát của giai đoạn 5) | Có, đây là nơi tôi cho là hợp nhất với buổi nhóm |

### 4.6 An toàn nội dung trên màn chiếu

Bản dịch sai một câu thần học trên màn LED là lỗi nặng hơn màn đen. Các chốt chặn:

1. Phụ đề lên đầu ra chính phải bật có chủ ý; mặc định chỉ ra Zoom và điện thoại.
2. Tuỳ chọn "giữ lại N giây": dòng dịch hiện trên màn điều khiển trước, người trực bấm một phím để chặn dòng đó.
3. Khi mục đang chiếu là **bài hát**, phiên dịch tự nghỉ (nhạc làm bộ nhận dạng bịa chữ).
4. Khi người giảng đọc **câu Kinh Thánh** mà Hệ thống nhận ra địa chỉ (nói bằng tiếng Việt hay tiếng Anh), phụ đề lấy nguyên văn từ bản dịch Kinh Thánh của ngôn ngữ đích trong thư viện, không dịch máy Lời Chúa. Cần một bản tiếng Anh trong thư viện; bản nào do Phuoc chọn, tôi sẽ nêu các bản phạm vi công cộng kèm nguồn ở TP.3.
5. Đoạn nhận dạng có độ tin cậy thấp không lên màn.

## 5. Lộ trình task

Mã: `T1.x` nối tiếp giai đoạn 1; `TZ` là Zoom; `TP` là phiên dịch. Code = Opus 5.5, đặc tả và rà soát = Fable 5.2, bài viết = Sonnet 5.5. Tối đa 2 chuỗi song song.

### 5.1 Chặng 1: chốt chức năng chính

| Mã | Việc | Phụ thuộc | Model | Chạy | Công |
| --- | --- | --- | --- | --- | --- |
| T1.12 | **Phiên kiểm gộp trên Mac.** Một phiên Remote Control làm hết: nhập Bản Truyền Thống 1925 theo `docs/nguon-kinh-thanh.md`; 3 bước thử PR #33; đo lần mở đầu ⌘K và ba trường hợp xoá mục (việc T1.10 nhờ); chạy `docs/kich-ban-thu-mvp.md`; chụp ảnh 3 cỡ cửa sổ cho T1.7 đến T1.10; dựng ảnh chuẩn T1.6. Lỗi gặp phải ghi `plans/feedback-queue.md`, lỗi chặn buổi nhóm sửa ngay | Mac của Phuoc bật | Opus 5.5 | Mac | 2 ngày |
| T1.13 | **Nhập Bản Hiệu Đính 2010** từ tệp Phuoc gửi (viết bộ nhập nếu định dạng chưa hỗ trợ). Không đưa tệp vào repo | Tệp của Phuoc | Opus 5.5 | Linux và Mac | 1 đến 2 ngày |
| T1.11a | **Nghiệm thu MVP** (phần 2 của T1.11): đo trên Mac mini M4 với 3 màn, có Zoom và Chrome; một buổi nhóm thật; biên bản `docs/nghiem-thu-mvp.md` | T1.12 | Opus 5.5 (sửa lỗi) | Mac mini | 2 ngày và buổi nhóm |
| T1.11b | 9 bài hướng dẫn trong ứng dụng (phần 1 của T1.11) | Sau TP.5 | Sonnet 5.5 | Mac | 2 ngày |

### 5.2 Chặng 2: Zoom hai chiều

| Mã | Việc | Phụ thuộc | Model | Chạy | Công |
| --- | --- | --- | --- | --- | --- |
| TZ.1 | **Cửa sổ phát.** Đầu ra dạng cửa sổ 16:9 lấy cảnh của đầu ra chính; bật tắt trong Cài đặt, Đầu ra; không cho thu nhỏ; đèn trạng thái trên thanh công cụ; bài hướng dẫn 6 bước chia sẻ trong Zoom. Đo: CPU của Zoom và khung rớt của đầu ra chính khi đang chia sẻ, theo tiêu chí hai mức | T1.12 | Opus 5.5 | Mac | 3 ngày |
| TZ.2 | **Camera ảo.** Tiện ích Camera Extension nhận khung từ bộ trộn qua IOSurface; cài và gỡ trong Cài đặt; hướng dẫn cho phép từng bước; ký Developer ID bằng tài khoản của Phuoc (cần chứng chỉ Developer ID và mã nhóm trong Xcode trên Mac của Phuoc) | TZ.1 | Opus 5.5 | Mac | 6 ngày |
| TZ.3 | **Nguồn Zoom.** Chụp cửa sổ Zoom (ScreenCaptureKit), chọn và cắt vùng hình, đưa lên đầu ra làm lớp nền bật tắt bằng một phím (thêm vào chương trình như một mục: đề xuất 22, để giai đoạn 3 vì đổi định dạng tệp); xin quyền "Ghi màn hình" có hướng dẫn; mất cửa sổ thì giữ khung cuối, không đen màn; đo trễ hình và khung rớt dưới tải. Thêm loại `RenderItem` cho nguồn trực tiếp (tệp nguy hiểm) | TZ.1 | Opus 5.5 | Mac | 6 ngày |

Mẫu giao diện cho "Cửa sổ phát", "Camera ảo" trong `design/settings-outputs.html` và nút, mục "Nguồn Zoom" trong `design/live.html` làm trong TZ.1, trước khi code giao diện. Bài hướng dẫn nối tiếng hai chiều qua Wing (mục 3.3) viết cùng TZ.3, sau khi đối chiếu sách hướng dẫn của Wing.

### 5.3 Chặng 3: phiên dịch trực tiếp Anh và Việt

| Mã | Việc | Phụ thuộc | Model | Chạy | Công |
| --- | --- | --- | --- | --- | --- |
| TP.0 | **Bản thử đo.** Công cụ dòng lệnh trong `ProbeApp` chạy các bản ghi âm (Việt, Anh, xen kẽ) qua 3 dịch vụ nhận dạng và 2 đến 3 cách dịch ở mục 4.2, 4.3; đo dưới tải chuẩn (Zoom và Chrome). Kết quả và khuyến nghị chọn nhà cung cấp: `docs/ket-qua-ban-thu-phien-dich.md` | Bản ghi âm và khoá API dùng thử | Opus 5.5 đo, Fable 5.2 kết luận | Mac | 4 ngày |
| TP.1m | **Mẫu giao diện** trong `design/`: bảng Phiên dịch ở cột phải chế độ Trực tiếp (mức âm, nguồn tiếng, lời gốc kèm nhãn ngôn ngữ, bản dịch, Bật, Tạm dừng, chặn dòng), tab Cài đặt "Phiên dịch", kiểu vùng phụ đề trên đầu ra, trang phụ đề điện thoại. Gửi Phuoc xem | Không | Opus 5.5 | Linux | 3 ngày |
| TP.1 | **Lõi phụ đề** (target mới `LiveCaption` trong `TrinhChieuCore`, test trên Linux): mô hình đoạn phụ đề có nhãn ngôn ngữ, định tuyến ngôn ngữ đích theo từng nơi hiển thị, bộ ghép dòng (2 dòng, ngắt theo cụm từ tiếng Việt bằng `VietText`, theo từ với tiếng Anh, quy tắc "đã lên thì không sửa"), bảng thuật ngữ hai chiều, nhận địa chỉ câu Kinh Thánh trong lời nói tiếng Việt và tiếng Anh (dùng lại `Scripture`), hai giao thức bộ máy, lệnh và trạng thái mới trong `ShowCommand`, `ShowState` (tệp nguy hiểm), lớp phụ đề trong `SceneResolver` (dùng `LayerKind.message` đã có) | Duyệt kế hoạch | Opus 5.5 | Linux | 6 ngày |
| TP.2 | **Thu tiếng và nhận dạng** (target mới phía Mac): chọn nguồn tiếng (thiết bị vào **và kênh** của thiết bị nhiều kênh như Wing USB, hoặc tiếng của ứng dụng Zoom qua ScreenCaptureKit), đồng hồ mức âm, phát hiện có tiếng nói, bộ chuyển đổi cho dịch vụ đã chọn ở TP.0, nối lại khi rớt mạng, báo trạng thái | TP.0, TP.1 | Opus 5.5 | Mac | 4 ngày |
| TP.3 | **Dịch hai chiều:** bộ chuyển đổi cho bộ dịch đã chọn, bảng thuật ngữ Tin Lành Anh và Việt mặc định, cửa sổ ngữ cảnh, khoá API trong Keychain, thay nguyên văn câu Kinh Thánh | TP.0, TP.1 | Opus 5.5 | Linux phần lớn | 4 ngày |
| TP.4 | **Giao diện phiên dịch** theo mẫu TP.1m: bảng ở chế độ Trực tiếp, tab Cài đặt, phím bật tắt, tự nghỉ khi chiếu bài hát | TP.1m đã xem, TP.2, TP.3 | Opus 5.5 | Mac | 5 ngày |
| TP.5 | **Phụ đề lên đầu ra:** bật theo từng đầu ra (chính, cửa sổ phát và camera ảo, màn hình nhắc), mỗi đầu ra một ngôn ngữ đích, đo dựng lại chữ mỗi giây không ăn ngân sách khung dưới tải | TP.4, TZ.1 | Opus 5.5 | Mac | 3 ngày |
| TP.6 | **Phụ đề gốc của Zoom:** dán mã API phụ đề, gửi từng dòng, thử lại khi lỗi | TP.3 | Opus 5.5 | Linux phần lớn | 2 ngày |
| TP.7 | **Trang phụ đề trên điện thoại:** máy chủ web nhỏ trong mạng nội bộ (`Network.framework`, không thêm thư viện), mã QR, chọn tiếng Anh, tiếng Việt hoặc lời gốc, cỡ chữ; kiểm ở 390, 820, 1280 px | TP.3, TP.1m | Opus 5.5 | Mac | 5 ngày |

Cổng của chặng 3: một bài giảng thật 30 phút (có cả đoạn tiếng Anh và tiếng Việt) có phụ đề dịch trên màn, trên Zoom và trên điện thoại, trễ dưới 4 giây, đầu ra chính không rớt khung quá tiêu chí hai mức, Phuoc chấm bản dịch đạt.

### 5.4 Thứ tự và hai chuỗi

```
Chuỗi B (Mac):    T1.12 ─► T1.11a ─► TZ.1 ─► TZ.2 ─► TZ.3 ─► TP.2 ─► TP.4 ─► TP.5 ─► T1.11b
                  T1.13 (khi có tệp)   TP.0 chen vào ngay khi có bản ghi âm và khoá API (4 ngày)

Chuỗi A (Linux):  TP.1m ─► TP.1 ─► TP.3 (cần TP.0) ─► TP.6 ─► TP.7
```

- T1.12 đi đầu tiên và không chờ gì ngoài Mac bật.
- TP.1m và TP.1 không phụ thuộc nhà cung cấp nên chạy song song với chặng 1 ngay khi kế hoạch được duyệt.
- TP.1 sửa `ShowCommand.swift`, `ShowState.swift`; TZ.3 sửa `RenderScene.swift`, `ShowCommand.swift`: hai task này **không chạy cùng lúc** (TP.1 xong trước khi TZ.3 bắt đầu, hoặc ngược lại).
- TP.2 và TP.3 chỉ bắt đầu sau khi TP.0 có kết luận. TP.0 nên chạy sớm vì nó chặn nửa sau của cả hai chuỗi.

## 6. Thay đổi kiến trúc và thuật ngữ dự kiến

Chưa sửa tệp nào trong PR này; các thay đổi dưới đây vào cùng PR với task tương ứng.

| Tệp | Thay đổi | Task |
| --- | --- | --- |
| `docs/kien-truc.md` mục 3 | Thêm target `LiveCaption` (lõi), `SpeechCapture` (Mac), thư mục `App/TrinhChieu/Captions`, `Extensions/VirtualCamera` | TP.1, TP.2, TZ.2 |
| `docs/kien-truc.md` mục 6 | Không thêm thư viện: dịch vụ đám mây gọi bằng `URLSession`; ScreenCaptureKit và CoreMediaIO là khung của Apple. WhisperKit giữ ở giai đoạn 7 | TP.0 |
| `ShowCommand.swift`, `ShowState.swift` (tệp nguy hiểm) | Lệnh bật, tạm dừng, xoá phụ đề, đặt dòng phụ đề; trạng thái phiên dịch | TP.1 |
| `RenderScene.swift` (tệp nguy hiểm) | Phụ đề không đổi hợp đồng: là một `RenderLayer` loại `message` chứa `text`. Nguồn Zoom thêm một loại `RenderItem` cho nguồn trực tiếp (chỉ mang mã nguồn, không mang dữ liệu hình) | TP.1, TZ.3 |
| Định dạng tệp | Thêm `glossary.json` trong thư viện (bảng thuật ngữ dịch). Tệp mới, không cần migration | TP.3 |
| `docs/thuat-ngu.md` (tệp nguy hiểm) | Thêm các tên dưới đây | TP.1, TZ.1 |

Tên đề nghị:

| Khái niệm | Tên trên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Tính năng nghe, chép và dịch lời nói khi đang nhóm | Phiên dịch trực tiếp | `LiveTranslation` | Dịch thuật, thông dịch AI |
| Dòng chữ lời nói hiện theo thời gian | Phụ đề | `Caption` | Sub, caption |
| Chữ nhận dạng được bằng ngôn ngữ người nói | Lời gốc | `Transcript` | Transcript, bản ghi |
| Danh sách cách dịch cố định cho thuật ngữ | Bảng thuật ngữ dịch | `Glossary` | Từ điển |
| Đầu ra dạng cửa sổ để phần mềm họp chia sẻ | Cửa sổ phát | `BroadcastWindow` | Cửa sổ Zoom |
| Đầu ra mà phần mềm họp thấy như webcam | Camera ảo | `VirtualCamera` | Webcam ảo |
| Hình người trên Zoom đưa vào bộ trộn (một loại Nguồn vào) | Nguồn Zoom | `InputSource` loại `.windowCapture` | Zoom feed |

## 7. Tự đánh giá theo bốn tiêu chí

1. **Tham khảo ứng dụng tương tự.** Theo bảng đối chiếu ngày 2026-11-28 (`docs/doi-chieu-tinh-nang.md` mục 5.5), trong sáu phần mềm đã rà chỉ QLab có "mục chữ" làm phụ đề tay; không cái nào có phiên dịch trực tiếp. vMix và OBS có camera ảo (lấy), vMix nhúng Zoom bằng SDK (bỏ, quá nặng). Các dịch vụ phiên dịch cho Hội Thánh chạy riêng trên web và trả phí theo giờ (tôi nêu theo hiểu biết chung, **chưa đọc lại nguồn**); ta làm khác ở chỗ phiên dịch biết buổi nhóm đang ở mục nào. Chỗ chưa đạt: chưa đối chiếu chi tiết từng dịch vụ phiên dịch; nên làm khi viết đặc tả TP.4.
2. **Tiêu chí chất lượng và thiết kế.** Mọi giao diện mới qua mẫu `design/` trước (TP.1m, TZ.1), chỉ giao diện tối, thuật ngữ đã đề nghị ở mục 6. Chỗ chưa đạt: mẫu chưa có trong PR này.
3. **Điểm vượt trội.**
   - Không dịch máy Lời Chúa: câu Kinh Thánh được trích lấy nguyên văn từ bản dịch của ngôn ngữ đích. Ưu: đúng tuyệt đối ở chỗ quan trọng nhất. Khuyết: cần một bản dịch Kinh Thánh của ngôn ngữ đích trong thư viện (tiếng Anh có bản phạm vi công cộng).
   - Phiên dịch theo dòng chảy buổi nhóm: tự nghỉ khi hát, bảng thuật ngữ Tin Lành. Khuyết: phụ thuộc người trực chiếu đúng mục.
   - Trang phụ đề trên điện thoại nhiều ngôn ngữ, không che màn chiếu. Khuyết: cần Wi-Fi cho khách.
4. **Gọn nhẹ, ít thao tác.** Bật phiên dịch: 1 phím. Tạm dừng: 1 phím. Chặn một dòng sai: 1 phím. Zoom qua cửa sổ phát: 3 lần bấm trong Zoom mỗi buổi; qua camera ảo: 0 lần sau lần chọn đầu. Đưa người trên Zoom lên màn: 1 phím, sau một lần chọn vùng cửa sổ. Phụ đề gốc của Zoom: chép và dán mã 1 lần mỗi buổi (chỗ còn vướng).

Khu bị ảnh hưởng: `CoreModel` (lệnh, trạng thái, `SceneResolver`), `Scripture` (nhận địa chỉ trong lời nói), `VietText` (ngắt dòng), `RenderEngine` (cửa sổ phát, nguồn trực tiếp), `RenderScene` (loại mục mới), `App` (Cài đặt, chế độ Trực tiếp, thanh công cụ), hai target mới và một tiện ích hệ thống.

## 8. Quyết định của Phuoc và việc còn cần

Phuoc trả lời ngày 2026-12-01: "Dịch Anh Việt qua lại, nên dùng API, đã có acc Apple Dev, Zoom 2 chiều".

| Câu hỏi | Phuoc chốt | Đã đưa vào |
| --- | --- | --- |
| Dịch chiều nào, tiếng gì | Anh và Việt, hai chiều | Mục 4, TP.0 đến TP.7 |
| Gửi tiếng lên dịch vụ đám mây | Dùng API | Mục 4.4; bỏ bộ máy trên máy khỏi chặng này |
| Tài khoản Apple Developer | Đã có | TZ.2 hết bị chặn, làm ngay sau TZ.1 |
| Zoom một hay hai chiều | Hai chiều | Mục 3.4, task TZ.3 |

Phuoc xác nhận thêm cùng ngày: hội trường có bàn trộn âm **Behringer Wing 48 kênh**; Zoom là **bản họp thường**; và ghi **"duyệt"** cho kế hoạch.

Còn cần Phuoc:

1. Gửi tệp Bản Hiệu Đính 2010 (cho T1.13).
2. Cho TP.0: ba bản ghi âm 10 đến 15 phút (giảng tiếng Việt, giảng tiếng Anh, có thông dịch xen kẽ), tốt nhất thu từ Wing qua USB; sửa giúp bản chép chuẩn 3 phút mỗi bản; tạo khoá API dùng thử theo hướng dẫn thread code gửi.
3. Trước TZ.2: Xcode trên Mac đã đăng nhập tài khoản Apple Developer và có chứng chỉ Developer ID.
4. Xem mẫu giao diện phiên dịch (TP.1m) và chọn kiểu phụ đề.

## 9. Đề xuất thêm

Đã ghi vào `docs/de-xuat.md` (số 17 đến 22): lưu lời gốc và bản dịch của buổi nhóm kèm Nhật ký buổi nhóm; nghe lời giảng và gợi ý câu Kinh Thánh lên màn điều khiển (dùng lại gần hết TP.1 và TP.2); phụ đề song ngữ soạn sẵn cho bài hát; bộ máy phiên dịch dự phòng trên máy khi mất mạng.

## 10. Bổ sung 2026-12-01: tự dàn vị trí các thành phần trên màn LED

Phuoc (2026-12-01): "tôi có thể custom vị trí các thành phần trên màn LED, tham khảo OBS". **Phần này chưa duyệt**; chờ Phuoc chọn phương án ở mục 10.4.

### 10.1 Cách hiểu

Người dùng tự đặt **chỗ và cỡ** của từng thành phần trên một đầu ra: Trang chiếu (chữ bài hát, Kinh Thánh), Nền, Nguồn Zoom, Phụ đề, và sau này camera, đồng hồ, logo. Ví dụ: Nguồn Zoom chiếm hai phần ba bên trái, chữ Kinh Thánh ở cột phải, phụ đề thành dải dưới cùng. Lưu thành nhiều bố cục và đổi bằng một lần bấm. Đây chính là khái niệm **Cảnh đầu ra** (`OutputLook`) đã có trong `docs/thuat-ngu.md` và nằm ở giai đoạn 2 của kế hoạch gốc; yêu cầu này kéo một lát của giai đoạn 2 lên sớm và mở rộng định nghĩa: Cảnh đầu ra không chỉ chọn lớp nào ra đầu ra nào mà còn giữ **vùng** của từng lớp.

### 10.2 Đối chiếu OBS (học chức năng, không chép giao diện hay tên gọi)

| | Nội dung |
| --- | --- |
| Lấy | Kéo để dời, kéo tay nắm để đổi cỡ, giữ phím để cắt; hút vào mép, tâm và thành phần khác; danh sách thành phần có thứ tự trên dưới, ẩn hiện, khoá; nhập số chính xác; nhiều bố cục đổi nhanh |
| Bỏ | Bố cục lồng trong bố cục, chuỗi bộ lọc trên từng nguồn, xoay tự do, chế độ hai màn "xem trước và phát" của OBS (ta đã có Tập dượt) |
| Làm khác | Thành phần là **vai** chứ không phải tệp: vùng "Trang chiếu" nhận bất cứ bài nào đang chiếu và chữ tự co theo vùng. Mỗi đầu ra một bố cục riêng (LED, cửa sổ phát cho Zoom, màn hình nhắc). **Sửa mà hội chúng không thấy**: chỉnh trên bản nháp, bấm "Áp dụng" mới lên màn. Vùng an toàn và cảnh báo khi phụ đề đè lên chữ |

### 10.3 Phương án

| Phương án | Ưu | Khuyết | Công thêm |
| --- | --- | --- | --- |
| **A. Lõi bố cục làm ngay, trình soạn kéo thả làm liền sau.** TB.1: mô hình Cảnh đầu ra có vùng, 4 bố cục dựng sẵn, đổi bố cục bằng lệnh, `SceneResolver` dàn theo vùng. TB.2: trình soạn kéo thả (mẫu `design/` trước) | TP.1 (phụ đề) và TZ.3 (Nguồn Zoom) cắm thẳng vào vùng, không phải làm lại. Có bố cục dùng được sớm, trình soạn đến sau vài ngày | Chặng này dài thêm; `SceneResolver` phức tạp hơn; thêm một loại tệp trong thư viện | TB.1 5 ngày, TB.2 3 ngày mẫu và 6 ngày code: khoảng 14 ngày công, ước thêm 1,5 đến 2 tuần lịch |
| B. Chỉ bố cục dựng sẵn ở chặng này, trình soạn để giai đoạn 2 | Thêm ít công (5 ngày) | Chưa "tự dàn" được như yêu cầu; chỉ chọn trong 4 đến 6 kiểu có sẵn | 5 ngày |
| C. Giữ nguyên, làm cả ở giai đoạn 2 | Không đổi lộ trình | Phụ đề và Nguồn Zoom làm với vị trí cố định rồi phải sửa lại khi có bố cục; trái yêu cầu vừa nêu | 0 bây giờ, khoảng 4 ngày làm lại về sau |

**Phuoc chọn A (2026-12-01).** Màn LED của hội trường: **4K (3840×2160), 16:9** (Phuoc cho biết 2026-12-01).

Hệ quả của màn 4K: các số đo trễ và khung hình ở T1.12 và T1.11a phải đo ở đầu ra 3840×2160 trên Mac mini M4 (trước giờ đo ở 1080p); nếu bộ xử lý LED chỉ nhận 4K 30 Hz qua HDMI thì ghi lại để chỉnh tiêu chí. Chưa đo, chưa biết kết quả.

**Khuyến nghị: A.** Phụ đề và Nguồn Zoom là hai thành phần đầu tiên cần đặt chỗ, nên làm lõi bố cục trước chúng là rẻ nhất. `RenderEngine` và hợp đồng `RenderScene` không phải đổi: `SceneResolver` đã là nơi tính toạ độ mọi mục, chỉ cần tính theo vùng.

### 10.4 Thiết kế dự kiến (phương án A)

- **Mô hình** (`CoreModel`, tệp mới trong `Document/`, thuộc nhóm tệp nguy hiểm vì là định dạng tệp): `OutputLook { id, name, canvasSize, regions }`; `LookRegion { component, frame (toạ độ chuẩn hoá 0...1), order, visible, locked, fit, opacity }`; `component`: `slide`, `background`, `captions`, `input(InputSourceID)`. Lưu `looks/<id>.json` trong thư viện, `schemaVersion` 1 (tệp mới, không cần migration; ghi vào `docs/dinh-dang-tep.md`).
- **Khung vẽ theo đầu ra:** `canvasSize` của Cảnh đầu ra là cỡ điểm ảnh thật của đầu ra đó (LED dị hình thì nhập số). Việc này đóng luôn đề xuất 4 ("khung vẽ kích thước tuỳ ý").
- **Dàn trang chiếu vào vùng:** trang soạn trên khung vẽ của mẫu (ví dụ 1920×1080) được co đều vào vùng "Trang chiếu" (giữ tỉ lệ, căn giữa), cỡ chữ co theo cùng hệ số; nền của trang phủ vùng "Nền".
- **Lệnh:** `setLook(CaptionTarget..., lookID)` cho từng đầu ra (tên kiểu đích sẽ đổi thành tên chung cho cả phụ đề lẫn bố cục khi viết đặc tả). Đổi bố cục khi đang chiếu: hoà tan theo thời lượng của mẫu.
- **Bố cục dựng sẵn:** Toàn màn; Nguồn bên trái, chữ bên phải; Nguồn toàn màn, chữ dải dưới; Chữ toàn màn, phụ đề dải dưới.
- **Trình soạn (TB.2):** một thẻ mới trong Cài đặt, Đầu ra (hoặc màn riêng, quyết ở mẫu): khung vẽ đúng tỉ lệ đầu ra, kéo, đổi cỡ, hút (dùng lại `CanvasSnapping` của trình soạn trang T1.9), danh sách thành phần có ẩn hiện và khoá, ô số X, Y, Rộng, Cao theo điểm ảnh, hình đang chiếu thật làm nền để nhìn, "Áp dụng" và "Hoàn tác".
- **Ảnh hưởng tới task đã có đặc tả:** TP.1 PR 2 lấy vùng phụ đề từ Cảnh đầu ra thay cho `CaptionRegion` cố định; TZ.3 PR 1 vẽ Nguồn Zoom vào vùng `input` của Cảnh đầu ra (không có vùng thì phủ kín như đặc tả hiện tại). Hai đặc tả đã ghi sẵn điểm nối này để làm trước hay sau TB.1 đều không phải viết lại. TP.1m thêm một màn mẫu cho trình soạn bố cục.
- **Thứ tự mới của chuỗi Linux:** TP.1m, TP.1 PR 1, **TB.1**, TP.1 PR 2, TZ.3 PR 1, TP.3... Chuỗi Mac: sau TZ.3 PR 2 là **TB.2**.

### 10.5 Kiểu phụ đề (Phuoc chốt 2026-12-01)

Lời Phuoc: "B&C, thêm option là 1 block để tôi sắp xếp trên LED theo kiểu module". Ba kiểu, chọn riêng cho từng đầu ra: **Dải ngang** (B, mặc định), **Chữ viền** (C), **Khối** (một khối có nền riêng, đặt và đổi cỡ tự do như các thành phần khác của Cảnh đầu ra). Kiểu A của mẫu bỏ. Chi tiết dựng hình ở `TP.1-loi-phu-de.md` (PR 2); nơi chọn kiểu là bảng Phiên dịch và Cài đặt (TP.4), kéo đặt khối ở trình soạn Cảnh đầu ra (TB.2). Không thêm ngày công đáng kể: kiểu Khối dùng lại vùng `captions` của TB.1 (ước thêm 0,5 ngày ở TP.1 PR 2 cho ngân sách dòng theo cỡ khối).

## 11. Sửa nội dung ở cửa sổ riêng khi đang chiếu (Phuoc yêu cầu và chọn phương án A 2026-12-01)

Lời Phuoc: "Phần sửa lời, nội dung slide... cũng nên bật cửa sổ riêng để tiện edit khi đang chiếu".

### 11.1 Hiện trạng

Trình soạn (T1.9) là một **chế độ** của cửa sổ chính: bấm sang Soạn thảo thì lưới trang, chương trình và xem trước của chế độ Trực tiếp biến mất. Người điều khiển không thể vừa sửa vừa theo dõi buổi nhóm. Thêm nữa, sửa bài đang lên màn thì đầu ra đổi theo **ngay từng chữ** (đặc tả T1.9), nên hội chúng thấy cả lúc gõ dở.

### 11.2 Phương án

| Phương án | Ưu | Khuyết | Công thêm |
| --- | --- | --- | --- |
| **A. Cửa sổ Soạn thảo riêng, đủ tính năng, kèm "sửa nháp rồi Áp dụng" cho bài đang lên màn.** Mở bằng nút trên trang, mục chương trình hoặc `⌘E`; cửa sổ chính giữ nguyên chế độ Trực tiếp. Bài đang lên màn thì sửa trên bản nháp, bấm "Áp dụng" (`⌘↩`) mới lên màn, có "Bỏ nháp" | Vừa sửa vừa điều khiển; hội chúng không thấy chữ gõ dở; dùng lại toàn bộ trình soạn T1.9; cùng cách làm với trình soạn Cảnh đầu ra | Phải tách trạng thái trình soạn theo từng cửa sổ, phân phím giữa hai cửa sổ (phím `→`, `Space` chỉ điều khiển khi cửa sổ chính đang nhận phím); đổi hành vi "sửa là lên ngay" đã duyệt ở T1.9 | Mẫu 1 ngày, code 5 ngày (Mac) |
| B. Bảng "Sửa nhanh" nổi, chỉ sửa chữ của trang đang chọn | Nhẹ, nhanh làm; đủ cho sửa lỗi chính tả | Không đổi được bố cục, kiểu chữ, thứ tự hát; vẫn phải sang chế độ Soạn thảo cho việc lớn | Mẫu 0,5 ngày, code 2 ngày |
| C. Giữ chế độ như hiện nay | Không tốn công | Không đáp ứng yêu cầu | 0 |

**Phuoc chọn A (2026-12-01).** Khuyến nghị ban đầu: A, làm ngay sau T1.12 (lúc đó trình soạn vừa được kiểm gộp trên Mac) và trước buổi nhóm thật T1.11a. Chuỗi Mac dài thêm khoảng 1 tuần lịch; chuỗi Linux (phụ đề, bố cục) không bị ảnh hưởng.

### 11.3 Thiết kế dự kiến (phương án A, mã task T1.14)

- Mỗi cửa sổ Soạn thảo sửa **một** bộ trình chiếu; mở lại bài đang mở thì đưa cửa sổ đó lên trước. Tối đa 3 cửa sổ cùng lúc. Chế độ Soạn thảo trong cửa sổ chính vẫn còn cho lúc chuẩn bị trước buổi nhóm.
- Trạng thái `PresentationEditing` và `UndoManager` tách theo cửa sổ. Phím điều khiển buổi nhóm (`LiveKeyMonitor`) chỉ nhận khi cửa sổ chính là cửa sổ nhận phím; riêng các phím Xoá lớp nhận ở mọi cửa sổ của Hệ thống (danh sách phím chốt ở đặc tả).
- **Sửa nháp:** khi bộ trình chiếu đang lên màn hoặc nằm trong chương trình đang chạy, cửa sổ hiện dải "Đang lên màn: sửa trên bản nháp" với nút "Áp dụng" và "Bỏ nháp". Bản nháp tự lưu ra `.cache/drafts/` để không mất khi sập. Áp dụng thì lớp chữ hoà tan, nền không nháy, trang đang chiếu giữ nguyên vị trí (theo mã trang; nếu trang đó bị xoá thì giữ trang gần nhất phía trước). Bài không lên màn thì lưu thẳng như cũ.
- Không đổi định dạng tệp, không đổi `ShowCommand` (dùng `contentDidChange` đã có). Có tuỳ chọn Cài đặt "Sửa bài đang lên màn: Áp dụng thủ công (mặc định) hoặc Cập nhật ngay".
- Mẫu HTML trong `design/` phải được Phuoc duyệt trước khi code (dải nháp, nút mở cửa sổ ở lưới trang).

## Trạng thái

| Mã | Đặc tả | Trạng thái | PR |
| --- | --- | --- | --- |
| T1.12 | [T1.12-phien-kiem-gop-tren-mac.md](T1.12-phien-kiem-gop-tren-mac.md) | Xong (`docs/nghiem-thu-mvp.md`); Phuoc duyệt clip Dissolve 2026-12-01 | #54, #55, #56 |
| T1.15 | [T1.15-sua-sau-nghiem-thu.md](T1.15-sua-sau-nghiem-thu.md) | PR 1 (lõi) đã merge; PR 2 đợt Mac 1 | #58 |
| T1.16 | Chưa viết (Fable 5.2): tối ưu CPU lúc đứng yên | Chờ đặc tả | |
| T1.17 | [T1.17-khung-media-song-song.md](T1.17-khung-media-song-song.md) | PR 1 (mẫu) sẵn sàng; PR 2, PR 3 chờ Phuoc duyệt mẫu | |
| T1.18 | [T1.18-lop-am-thanh.md](T1.18-lop-am-thanh.md) | PR 1 (lõi) sẵn sàng, chạy sau T1.17 PR 1; PR 2 chờ Phuoc duyệt mẫu T1.17 | |
| T1.13 | Viết khi có tệp của Phuoc | Chờ tệp Bản Hiệu Đính 2010 | |
| T1.11a | `../giai-doan-0-1/T1.11-tro-giup-nghiem-thu.md` mục 2 | Chờ T1.12 | |
| T1.11b | `../giai-doan-0-1/T1.11-tro-giup-nghiem-thu.md` mục 1 | Chờ TP.5 | |
| T1.14 | [T1.14-cua-so-soan-thao.md](T1.14-cua-so-soan-thao.md) | PR 1 (mẫu) đã merge; PR 2, PR 3 sẵn sàng (đợt Mac 2) | #45 |
| T1.14a | [T1.14a-loi-ban-nhap.md](T1.14a-loi-ban-nhap.md) | Đã merge | #53 |
| TZ.1 | [TZ.1-cua-so-phat.md](TZ.1-cua-so-phat.md) | PR 1 (mẫu) đã merge; PR 2 sẵn sàng (đợt Mac 1) | #36 |
| TZ.2 | [TZ.2-camera-ao.md](TZ.2-camera-ao.md) | Chờ TZ.1 PR 2 (Mac) | |
| TZ.3 | [TZ.3-nguon-zoom.md](TZ.3-nguon-zoom.md) | PR 1 (lõi) đã merge; PR 2 chờ TZ.1 PR 2 (Mac) | #47 |
| TZ.4 | [TZ.4-nguon-bat-hinh-chung.md](TZ.4-nguon-bat-hinh-chung.md) | PR 1 (lõi) sẵn sàng; PR 2 sau TZ.3 PR 2 | |
| TB.1 | [TB.1-loi-bo-cuc-dau-ra.md](TB.1-loi-bo-cuc-dau-ra.md) | Đã merge | #41, #44 |
| TB.2a | [TB.2a-loi-soan-canh-dau-ra.md](TB.2a-loi-soan-canh-dau-ra.md) | Đã merge | #52 |
| TB.2 | [TB.2-trinh-soan-canh-dau-ra.md](TB.2-trinh-soan-canh-dau-ra.md) | Sẵn sàng (đợt Mac 2); Phuoc duyệt mẫu 2026-12-01 | |
| TB.3 | [TB.3-nhieu-lop-va-bo-loc.md](TB.3-nhieu-lop-va-bo-loc.md) | Sẵn sàng (PR 1, PR 2 Linux; PR 3 Mac) | |
| TP.0 | [TP.0-ban-thu-phien-dich.md](TP.0-ban-thu-phien-dich.md) | Chờ bản ghi âm và khoá API | |
| TP.1m | [TP.1m-mau-giao-dien-phien-dich.md](TP.1m-mau-giao-dien-phien-dich.md) | Đã merge; Phuoc chốt ba kiểu phụ đề (mục 10.5) | #37, #39 |
| TP.1 | [TP.1-loi-phu-de.md](TP.1-loi-phu-de.md) | Đã merge | #40, #46 |
| TP.3a | [TP.3a-phien-phu-de.md](TP.3a-phien-phu-de.md) | Đã merge | #49, #50 |
| TP.7 | [TP.7-trang-phu-de-dien-thoai.md](TP.7-trang-phu-de-dien-thoai.md) | PR 1 (lõi) sẵn sàng | |
| TP.2, TP.3b, TP.4 đến TP.6 | Chưa viết (Fable 5.2, sau kết luận TP.0) | | |

Mỗi task xong: cập nhật bảng này trong cùng PR.

## Nguồn đã đọc (2026-12-01)

- Kế hoạch gốc mục 5.8, 5.9 và bảng AI: [Kế hoạch kiến trúc](https://claude.ai/artifact/AdLpn5X4dR9YjvBy6C2mYu).
- Apple: [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber), [phiên WWDC22 10022 về Camera Extension](https://developer.apple.com/videos/play/wwdc2022-10022). Danh sách ngôn ngữ lúc ra mắt: [bài của Pipe](https://blog.addpipe.com/apple-speechanalyzer-api/).
- Giá nhận dạng: [trang so sánh của Soniox](https://soniox.com/compare/stt/pricing) (trang của nhà cung cấp, cần kiểm chéo ở TP.0).
- Phụ đề Zoom: [diễn đàn nhà phát triển Zoom](https://devforum.zoom.us/t/how-to-programatically-get-closedcaption-url/137230), [bài hướng dẫn của HappyScribe](https://www.happyscribe.com/blog/how-to-integrate-subtitling-service-into-zoom-meeting).
- Chưa xác minh từ nguồn: Zoom trên Mac không nhận NDI trực tiếp; yêu cầu ký Developer ID cho Camera Extension phân phối ngoài App Store; số RAM và độ trễ của Whisper; giá dịch bằng mô hình ngôn ngữ. Các điểm này được kiểm lại trong đặc tả của task liên quan.
