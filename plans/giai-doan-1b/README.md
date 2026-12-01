# Ưu tiên lại lộ trình: chốt chức năng chính, Zoom, phiên dịch trực tiếp bằng AI

Lập ngày 2026-12-01 (Fable 5.2) theo lời Phuoc: "Ưu tiên làm các chức năng chính trước, với Zoom và chức năng tích hợp phiên dịch trực tiếp AI".

**Trạng thái: chờ Phuoc duyệt.** Đây là bản kế hoạch, chưa phải đặc tả để code. Không task nào ở đây được code cho tới khi Phuoc ghi "Duyệt". Sau khi duyệt, mỗi task Zoom và phiên dịch được viết thành một tệp đặc tả riêng trong thư mục này (Fable 5.2 viết, Opus 5.5 code), giống cách làm ở `plans/giai-doan-0-1/`.

## 1. Tóm tắt

Cách tôi hiểu yêu cầu: (a) dồn sức đóng cho xong phần lõi để chiếu được một buổi nhóm thật, gác các việc trau chuốt và mở rộng; (b) kéo Zoom (giai đoạn 4 cũ) và phiên dịch trực tiếp (một phần giai đoạn 7 cũ) lên làm ngay sau phần lõi, trước đa đầu ra LED (2), đồng bộ nhiều máy (2b) và trộn nguồn vào (3).

Ba khuyến nghị chính:

1. **Chức năng chính:** code MVP gần như đã đủ. Thứ còn thiếu để dùng thật không phải là code mới mà là **dữ liệu Kinh Thánh thật, một phiên kiểm gộp trên Mac và một buổi nhóm thật**. Gộp mọi việc "chờ Mac" của T1.6 đến T1.10 thành một task (T1.12), tách 9 bài hướng dẫn ra làm sau.
2. **Zoom:** làm **cửa sổ phát** trước (Zoom chia sẻ cửa sổ này, chữ nét, không cần tài khoản Apple Developer, 3 ngày), **camera ảo** làm sau khi có tài khoản. Tiếng lên Zoom tạm đi qua bàn trộn âm của hội trường, chưa viết thiết bị âm thanh ảo.
3. **Phiên dịch trực tiếp:** kiến trúc bộ máy thay được, và **đo trước khi chọn** (task TP.0, như bản thử Metal). Giả thuyết khuyến nghị là phương án **lai**: nhận dạng và dịch bằng dịch vụ đám mây làm đường chính (chất lượng cao, gần như không tốn tải máy), bộ máy trên máy làm đường dự phòng khi mất mạng hoặc cần riêng tư. Phụ đề đi ra bốn nơi: vùng phụ đề trên đầu ra, cửa sổ phát cho Zoom, phụ đề gốc của Zoom, và trang phụ đề trên điện thoại (quét mã QR, mỗi người tự chọn ngôn ngữ).

Tổng công ước lượng: chốt lõi 6 đến 8 ngày, Zoom 3 ngày (cộng 6 ngày camera ảo khi có tài khoản), phiên dịch 27 đến 32 ngày. Với 2 chuỗi song song là khoảng 5 đến 6 tuần lịch.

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
| ĐC1 đến ĐC19 (`docs/doi-chieu-tinh-nang.md`) | Giữ nguyên trạng thái "chờ duyệt", xếp sau chặng phiên dịch. Hai câu hỏi 1 và 2 của tài liệu đó vì vậy chưa cần trả lời. Câu 3 (phát YouTube, Facebook) và câu 4 (bàn trộn hình, camera quay quét) không chặn việc nào ở đây |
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

**Khuyến nghị: B trước, C sau.** Kế hoạch gốc ghi "camera ảo là chính, kèm cửa sổ phát khi cần chữ nét". Tôi đảo thứ tự vì ba điều đã rõ hơn từ đó: Phuoc chưa có tài khoản Apple Developer (giả định 2 còn treo); việc chính trên Zoom là chữ, mà chữ cần nét; và camera thật vẫn cần chỗ webcam cho tới giai đoạn 3. C vẫn làm, vì nó là đường duy nhất cho Meet, Teams và là nền cho "hình ghép camera với chữ" về sau. A dùng tạm ngay từ hôm nay trong lúc chờ. D để giai đoạn 3 như cũ. E, F, G không làm.

Cả B và C lấy chung texture của bộ trộn, đúng thiết kế "một hình dùng cho mọi đầu ra". Cửa sổ phát phải được vẽ đều theo display link (quy tắc "lớp giữ nhịp" ở `docs/kien-truc.md` mục 4.1), nên đặt nó trên màn điều khiển còn giúp giữ nhịp cho các đầu ra khác.

### 3.3 Tiếng lên Zoom

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **Qua bàn trộn âm của hội trường:** tiếng media của Hệ thống ra bàn trộn như đang làm, bàn trộn trả một đường tổng hợp về Mac làm micro của Zoom | Không code. Người trên Zoom nghe đúng thứ hội trường nghe | Cần bàn trộn có đường ra phụ (aux hoặc USB) |
| Thiết bị âm thanh ảo có sẵn (BlackHole) | Miễn phí, không cần bàn trộn | Cài thêm phần mềm ngoài; người trực phải hiểu định tuyến |
| Tự viết thiết bị âm thanh ảo | Trọn vẹn | Chạy trong dịch vụ âm thanh của hệ thống, lỗi là ảnh hưởng cả máy; công lớn |

**Khuyến nghị:** dùng đường bàn trộn ở chặng này (giả định hội trường có bàn trộn âm). Thiết bị âm thanh ảo và mix-minus giữ ở giai đoạn 3 và 4 như kế hoạch gốc.

### 3.4 Đưa người trên Zoom lên màn hội trường (chiều ngược lại)

Cần hạ tầng "nguồn vào" (chụp cửa sổ Zoom bằng ScreenCaptureKit, lớp video trực tiếp, mix-minus để không vọng tiếng). Đây là việc của giai đoạn 3 và 4. **Khuyến nghị giữ nguyên chỗ**, trừ khi Phuoc cần ngay (câu hỏi 4 ở mục 8): khi đó kéo riêng phần chụp cửa sổ Zoom lên, khoảng 5 ngày, chưa có mix-minus.

## 4. Phiên dịch trực tiếp bằng AI

### 4.1 Đường đi

```
Tiếng (bàn trộn hoặc micro) ─► Nhận dạng giọng nói ─► Lời gốc (chữ) ─► Dịch ─► Ghép dòng phụ đề ─► Nơi hiển thị
                                                          │
                              Biết trước nội dung: câu Kinh Thánh, lời bài hát ─► dùng bản văn có sẵn, không dịch máy
```

Độ trễ chấp nhận được cho phụ đề đọc: 2 đến 4 giây từ lúc nói tới lúc dòng dịch đứng yên trên màn. Dòng đã lên màn LED thì **không sửa lại** (chữ nhảy trên màn lớn rất khó chịu); bản nháp đang đổi chỉ hiện trên màn điều khiển.

### 4.2 Nhận dạng giọng nói tiếng Việt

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

### 4.4 Khuyến nghị: lai, chọn bằng số đo

- **Đường chính "Chất lượng cao":** nhận dạng đám mây truyền trực tiếp, dịch bằng mô hình ngôn ngữ lớn có bảng thuật ngữ.
- **Đường dự phòng "Trên máy":** tự chuyển sang khi mất mạng, hoặc bật tay khi nội dung cần riêng tư (lời làm chứng, lời cầu nguyện riêng). Dùng bộ của Apple nếu máy có tiếng Việt, nếu không thì Whisper.
- **Nút Tạm dừng phiên dịch** luôn trong tầm tay; khi tạm dừng không có tiếng nào rời máy.
- Kế hoạch gốc ghi "nhận dạng trên máy, dịch đám mây". Tôi đổi khuyến nghị vì nhận dạng tiếng Việt trên Mac mini 16 GB dưới tải Zoom là mắt xích rủi ro nhất, còn bài giảng vốn là nội dung công khai.
- **Chưa chốt nhà cung cấp.** Task TP.0 đo trên bản ghi âm bài giảng thật của Hội Thánh: tỉ lệ sai chữ (riêng cả nhóm từ Kinh Thánh), điểm bản dịch, độ trễ, tải máy và khung rớt dưới tải chuẩn, chi phí. Quyết định ghi vào `docs/ket-qua-ban-thu-phien-dich.md` kèm ưu khuyết.

Kiến trúc để không bị khoá vào một nhà cung cấp: hai giao thức `SpeechTranscribing` và `TextTranslating`, mỗi bộ máy là một bộ chuyển đổi. Dịch vụ phiên dịch nằm ở **tầng điều khiển** (đúng chỗ `docs/kien-truc.md` mục 2 đã dành cho AI): nó gửi `ShowCommand`, không gọi thẳng `RenderEngine`. Khoá API lưu trong Keychain, không ghi vào tệp thư viện.

### 4.5 Nơi phụ đề hiện ra

| Nơi | Ưu | Khuyết | Khuyến nghị |
| --- | --- | --- | --- |
| Vùng phụ đề trên đầu ra chính (2 dòng, dải dưới) | Ai cũng thấy, không cần thiết bị | Che một phần trang chiếu, làm phân tâm người không cần; bản dịch sai lên thẳng màn lớn | Có, **mặc định tắt**, bật có chủ ý cho từng đầu ra |
| Cửa sổ phát cho Zoom (mục 3) | Người trên Zoom thấy ngay, không phải bật gì | Dính cứng vào hình | Có, mặc định bật khi đang phiên dịch |
| Phụ đề gốc của Zoom (chủ phòng lấy "mã API phụ đề bên thứ ba", Hệ thống gửi chữ vào) | Từng người trên Zoom tự bật tắt, không che hình | Mỗi buổi chủ phòng phải chép mã một lần; một dòng chảy một ngôn ngữ; định dạng yêu cầu và giới hạn phải đọc lại tài liệu Zoom khi viết đặc tả (tôi mới xác minh được qua diễn đàn nhà phát triển Zoom, bài 2025-09) | Có, sau |
| **Trang phụ đề trên điện thoại:** quét mã QR trên màn, mở trang web trong mạng nội bộ, chọn ngôn ngữ | Không làm phiền ai, nhiều ngôn ngữ cùng lúc, cỡ chữ tuỳ người, người khiếm thính đọc được lời gốc tiếng Việt | Cần Wi-Fi hội trường cho khách; phải viết máy chủ web nhỏ trong ứng dụng (một lát của giai đoạn 5) | Có, đây là nơi tôi cho là hợp nhất với buổi nhóm |

### 4.6 An toàn nội dung trên màn chiếu

Bản dịch sai một câu thần học trên màn LED là lỗi nặng hơn màn đen. Các chốt chặn:

1. Phụ đề lên đầu ra chính phải bật có chủ ý; mặc định chỉ ra Zoom và điện thoại.
2. Tuỳ chọn "giữ lại N giây": dòng dịch hiện trên màn điều khiển trước, người trực bấm một phím để chặn dòng đó.
3. Khi mục đang chiếu là **bài hát**, phiên dịch tự nghỉ (nhạc làm bộ nhận dạng bịa chữ).
4. Khi người giảng đọc **câu Kinh Thánh** mà Hệ thống nhận ra địa chỉ, phụ đề lấy nguyên văn từ bản dịch Kinh Thánh của ngôn ngữ đích trong thư viện, không dịch máy Lời Chúa.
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

### 5.2 Chặng 2: Zoom

| Mã | Việc | Phụ thuộc | Model | Chạy | Công |
| --- | --- | --- | --- | --- | --- |
| TZ.1 | **Cửa sổ phát.** Đầu ra dạng cửa sổ 16:9 lấy cảnh của đầu ra chính; bật tắt trong Cài đặt, Đầu ra; không cho thu nhỏ; đèn trạng thái trên thanh công cụ; bài hướng dẫn 6 bước chia sẻ trong Zoom. Đo: CPU của Zoom và khung rớt của đầu ra chính khi đang chia sẻ, theo tiêu chí hai mức | T1.12 | Opus 5.5 | Mac | 3 ngày |
| TZ.2 | **Camera ảo.** Tiện ích Camera Extension nhận khung từ bộ trộn qua IOSurface; cài và gỡ trong Cài đặt; hướng dẫn cho phép từng bước; ký Developer ID | TZ.1, **tài khoản Apple Developer** | Opus 5.5 | Mac | 6 ngày |

Mẫu giao diện cho dòng "Cửa sổ phát" và "Camera ảo" trong `design/settings-outputs.html` làm trong TZ.1, trước khi code giao diện.

### 5.3 Chặng 3: phiên dịch trực tiếp

| Mã | Việc | Phụ thuộc | Model | Chạy | Công |
| --- | --- | --- | --- | --- | --- |
| TP.0 | **Bản thử đo.** Công cụ dòng lệnh trong `ProbeApp` chạy bản ghi âm bài giảng qua các ứng viên ở mục 4.2 và 4.3; kiểm `supportedLocales` của Apple trên máy thật; đo dưới tải chuẩn (Zoom và Chrome). Kết quả và khuyến nghị chọn bộ máy: `docs/ket-qua-ban-thu-phien-dich.md` | Bản ghi âm 10 đến 15 phút và khoá dùng thử của 2 dịch vụ | Opus 5.5 đo, Fable 5.2 kết luận | Mac | 4 ngày |
| TP.1m | **Mẫu giao diện** trong `design/`: bảng Phiên dịch ở cột phải chế độ Trực tiếp (mức âm, lời gốc, bản dịch, Bật, Tạm dừng, chặn dòng), tab Cài đặt "Phiên dịch", kiểu vùng phụ đề trên đầu ra, trang phụ đề điện thoại. Gửi Phuoc xem | Không | Opus 5.5 | Linux | 3 ngày |
| TP.1 | **Lõi phụ đề** (target mới `LiveCaption` trong `TrinhChieuCore`, test trên Linux): mô hình đoạn phụ đề, bộ ghép dòng (2 dòng, ngắt theo cụm từ tiếng Việt bằng `VietText`, quy tắc "đã lên thì không sửa"), bảng thuật ngữ, nhận địa chỉ câu Kinh Thánh trong lời nói (dùng lại `Scripture`), hai giao thức bộ máy, lệnh và trạng thái mới trong `ShowCommand`, `ShowState` (tệp nguy hiểm), lớp phụ đề trong `SceneResolver` (dùng `LayerKind.message` đã có, không đổi hợp đồng `RenderScene`) | Duyệt kế hoạch | Opus 5.5 | Linux | 5 ngày |
| TP.2 | **Thu tiếng và nhận dạng** (target mới phía Mac): chọn thiết bị vào, đồng hồ mức âm, phát hiện có tiếng nói, bộ chuyển đổi cho bộ máy chính và bộ máy dự phòng đã chọn ở TP.0, tự chuyển khi mất mạng | TP.0, TP.1 | Opus 5.5 | Mac | 5 ngày |
| TP.3 | **Dịch:** bộ chuyển đổi cho bộ dịch đã chọn, bảng thuật ngữ Tin Lành mặc định, cửa sổ ngữ cảnh, khoá API trong Keychain, thay nguyên văn câu Kinh Thánh | TP.0, TP.1 | Opus 5.5 | Linux phần lớn | 3 ngày |
| TP.4 | **Giao diện phiên dịch** theo mẫu TP.1m: bảng ở chế độ Trực tiếp, tab Cài đặt, phím bật tắt, tự nghỉ khi chiếu bài hát | TP.1m đã xem, TP.2, TP.3 | Opus 5.5 | Mac | 5 ngày |
| TP.5 | **Phụ đề lên đầu ra:** bật theo từng đầu ra (chính, cửa sổ phát, màn hình nhắc), đo dựng lại chữ mỗi giây không ăn ngân sách khung dưới tải | TP.4, TZ.1 | Opus 5.5 | Mac | 3 ngày |
| TP.6 | **Phụ đề gốc của Zoom:** dán mã API phụ đề, gửi từng dòng, thử lại khi lỗi | TP.3 | Opus 5.5 | Linux phần lớn | 2 ngày |
| TP.7 | **Trang phụ đề trên điện thoại:** máy chủ web nhỏ trong mạng nội bộ (`Network.framework`, không thêm thư viện), mã QR, chọn ngôn ngữ, cỡ chữ; kiểm ở 390, 820, 1280 px | TP.3, TP.1m | Opus 5.5 | Mac | 5 ngày |

Cổng của chặng 3: một bài giảng thật 30 phút có phụ đề dịch trên Zoom và trên điện thoại, trễ dưới 4 giây, đầu ra chính không rớt khung quá tiêu chí hai mức, Phuoc chấm bản dịch đạt.

### 5.4 Thứ tự và hai chuỗi

```
Chuỗi B (Mac):    T1.12 ─► T1.11a ─► TZ.1 ─► TP.0 ─► TP.2 ─► TP.4 ─► TP.5 ─► T1.11b
                  T1.13 (khi có tệp)          TZ.2 (khi có tài khoản Apple Developer)

Chuỗi A (Linux):  TP.1m ─► TP.1 ─► TP.3 (cần TP.0) ─► TP.6 ─► TP.7
```

- T1.12 đi đầu tiên và không chờ gì ngoài Mac bật.
- TP.1m và TP.1 không phụ thuộc bộ máy nên chạy song song với chặng 1 ngay khi kế hoạch được duyệt.
- TP.1 sửa `ShowCommand.swift` và `ShowState.swift`: không chạy cùng lúc với task nào khác sửa hai tệp này.
- TP.2 và TP.3 chỉ bắt đầu sau khi TP.0 có kết luận.

## 6. Thay đổi kiến trúc và thuật ngữ dự kiến

Chưa sửa tệp nào trong PR này; các thay đổi dưới đây vào cùng PR với task tương ứng.

| Tệp | Thay đổi | Task |
| --- | --- | --- |
| `docs/kien-truc.md` mục 3 | Thêm target `LiveCaption` (lõi), `SpeechCapture` (Mac), thư mục `App/TrinhChieu/Captions`, `Extensions/VirtualCamera` | TP.1, TP.2, TZ.2 |
| `docs/kien-truc.md` mục 6 | WhisperKit chuyển từ giai đoạn 7 sang giai đoạn 1b, **chỉ khi TP.0 chọn nó**. Dịch vụ đám mây gọi bằng `URLSession`, không thêm thư viện | TP.0 |
| `ShowCommand.swift`, `ShowState.swift` (tệp nguy hiểm) | Lệnh bật, tạm dừng, xoá phụ đề, đặt dòng phụ đề; trạng thái phiên dịch | TP.1 |
| `RenderScene.swift` (tệp nguy hiểm) | Không đổi: lớp phụ đề là một `RenderLayer` loại `message` chứa `text` | TP.1 |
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

## 7. Tự đánh giá theo bốn tiêu chí

1. **Tham khảo ứng dụng tương tự.** Theo bảng đối chiếu ngày 2026-11-28 (`docs/doi-chieu-tinh-nang.md` mục 5.5), trong sáu phần mềm đã rà chỉ QLab có "mục chữ" làm phụ đề tay; không cái nào có phiên dịch trực tiếp. vMix và OBS có camera ảo (lấy), vMix nhúng Zoom bằng SDK (bỏ, quá nặng). Các dịch vụ phiên dịch cho Hội Thánh chạy riêng trên web và trả phí theo giờ (tôi nêu theo hiểu biết chung, **chưa đọc lại nguồn**); ta làm khác ở chỗ phiên dịch biết buổi nhóm đang ở mục nào. Chỗ chưa đạt: chưa đối chiếu chi tiết từng dịch vụ phiên dịch; nên làm khi viết đặc tả TP.4.
2. **Tiêu chí chất lượng và thiết kế.** Mọi giao diện mới qua mẫu `design/` trước (TP.1m, TZ.1), chỉ giao diện tối, thuật ngữ đã đề nghị ở mục 6. Chỗ chưa đạt: mẫu chưa có trong PR này.
3. **Điểm vượt trội.**
   - Không dịch máy Lời Chúa: câu Kinh Thánh được trích lấy nguyên văn từ bản dịch của ngôn ngữ đích. Ưu: đúng tuyệt đối ở chỗ quan trọng nhất. Khuyết: cần một bản dịch Kinh Thánh của ngôn ngữ đích trong thư viện (tiếng Anh có bản phạm vi công cộng).
   - Phiên dịch theo dòng chảy buổi nhóm: tự nghỉ khi hát, bảng thuật ngữ Tin Lành. Khuyết: phụ thuộc người trực chiếu đúng mục.
   - Trang phụ đề trên điện thoại nhiều ngôn ngữ, không che màn chiếu. Khuyết: cần Wi-Fi cho khách.
4. **Gọn nhẹ, ít thao tác.** Bật phiên dịch: 1 phím. Tạm dừng: 1 phím. Chặn một dòng sai: 1 phím. Zoom qua cửa sổ phát: 3 lần bấm trong Zoom mỗi buổi; qua camera ảo: 0 lần sau lần chọn đầu. Phụ đề gốc của Zoom: chép và dán mã 1 lần mỗi buổi (chỗ còn vướng).

Khu bị ảnh hưởng: `CoreModel` (lệnh, trạng thái, `SceneResolver`), `Scripture` (nhận địa chỉ trong lời nói), `VietText` (ngắt dòng), `RenderEngine` (cửa sổ phát), `App` (Cài đặt, chế độ Trực tiếp, thanh công cụ), hai target mới và một tiện ích hệ thống.

## 8. Việc cần Phuoc quyết

Mỗi câu có giả định tôi dùng nếu chưa có trả lời; chỉ câu 1 và 2 ảnh hưởng tới việc bắt đầu TP.0.

1. **Dịch chiều nào, sang tiếng gì, ai đọc?** Giả định: người giảng nói tiếng Việt, dịch sang tiếng Anh, cho cả người trên Zoom lẫn khách tại chỗ. (Nếu có diễn giả nước ngoài cần dịch sang tiếng Việt, hoặc cần tiếng Hàn, tiếng Hoa, cho tôi biết.)
2. **Có cho gửi tiếng buổi nhóm lên dịch vụ đám mây trả phí không?** Giả định: có, kèm đường dự phòng trên máy và nút Tạm dừng. Nếu không thì chỉ còn phương án trên máy, chất lượng và độ trễ kém hơn, và nên dùng máy thứ hai.
3. **Bạn đã có tài khoản Apple Developer chưa?** Giả định: chưa, nên TZ.2 (camera ảo) chờ; cửa sổ phát không cần.
4. **Zoom hiện dùng một chiều (đưa buổi nhóm lên Zoom) hay cần đưa người trên Zoom lên màn hội trường ngay?** Giả định: một chiều trước.

Cần Phuoc gửi (không phải quyết định): tệp Bản Hiệu Đính 2010; một bản ghi âm 10 đến 15 phút bài giảng thật để đo.

## 9. Đề xuất thêm

Đã ghi vào `docs/de-xuat.md` (số 17 đến 19): lưu lời gốc và bản dịch của buổi nhóm kèm Nhật ký buổi nhóm; nghe lời giảng và gợi ý câu Kinh Thánh lên màn điều khiển (dùng lại gần hết TP.1 và TP.2); phụ đề song ngữ soạn sẵn cho bài hát.

## Nguồn đã đọc (2026-12-01)

- Kế hoạch gốc mục 5.8, 5.9 và bảng AI: [Kế hoạch kiến trúc](https://claude.ai/artifact/AdLpn5X4dR9YjvBy6C2mYu).
- Apple: [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber), [phiên WWDC22 10022 về Camera Extension](https://developer.apple.com/videos/play/wwdc2022-10022). Danh sách ngôn ngữ lúc ra mắt: [bài của Pipe](https://blog.addpipe.com/apple-speechanalyzer-api/).
- Giá nhận dạng: [trang so sánh của Soniox](https://soniox.com/compare/stt/pricing) (trang của nhà cung cấp, cần kiểm chéo ở TP.0).
- Phụ đề Zoom: [diễn đàn nhà phát triển Zoom](https://devforum.zoom.us/t/how-to-programatically-get-closedcaption-url/137230), [bài hướng dẫn của HappyScribe](https://www.happyscribe.com/blog/how-to-integrate-subtitling-service-into-zoom-meeting).
- Chưa xác minh từ nguồn: Zoom trên Mac không nhận NDI trực tiếp; yêu cầu ký Developer ID cho Camera Extension phân phối ngoài App Store; số RAM và độ trễ của Whisper; giá dịch bằng mô hình ngôn ngữ. Các điểm này được kiểm lại trong đặc tả của task liên quan.
