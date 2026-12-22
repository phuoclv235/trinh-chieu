# Phòng nhóm phụ ở thành phố khác (máy con từ xa, mảng TM đợt ba)

**Model:** kế hoạch Fable 5.2; code Opus 5.5 · **Nguồn:** Phuoc 2026-12-21 21:17 giờ VN "Để setup phòng nhóm phụ, ở thành phố khác, thông qua mạng VPN, làm sao để họ trải nghiệm tốt nhất, về hình ảnh, âm thanh"; 21:18 "Tức là họ cũng thấy MC, người ở Hội trường, âm thanh... Tốt nhất" · **Đọc trước:** [README.md](README.md) (máy con), [TM.9](TM.9-chuyen-tiep-nguon-vao.md), [TM.7b](TM.7b-doi-dong-khung.md), [TM.12](TM.12-camera-cua-may-con.md), `plans/giai-doan-3/README.md` (camera), `plans/do-ben/README.md` mục 5 · **Trạng thái:** **Phuoc chọn B 2026-12-22 07:03 giờ VN** (thẻ "B: máy con từ xa, Zoom dự phòng"). Đặc tả code đầu tiên: [TM.15 tiếng chương trình](TM.15-tieng-chuong-trinh.md) (dùng chung cho máy con trong mạng nội bộ). Số task dời một bậc so với bản đầu vì TM.13 đã là nhạc nền trên máy con. Mục 11 còn chờ trả lời.

Tệp này chỉ là kế hoạch. Không thêm thư viện ngoài. Không sửa tệp nguy hiểm.

## 1. Kết luận

Trải nghiệm tốt nhất cho phòng phụ đến từ việc **tách ba thứ và ghép lại đúng nhịp ở phòng phụ**: chữ và nền do máy con tự dựng (sắc nét như màn LED chính, chỉ tốn vài KB), hình camera hội trường đi bằng luồng video nén, tiếng đi bằng một bản trộn riêng từ bàn Wing. Cả ba phát theo cùng một mốc trễ (khoảng 1 giây) để khớp môi và không giật khi mạng chập chờn. Đó là phương án B ở mục 4. Trong lúc B chưa code xong, phòng phụ dùng Zoom (phương án A, chạy được ngay) và sau này giữ Zoom làm đường dự phòng.

Hai điều phải có ở hội trường chính, phần mềm không thay được:

1. **Camera.** Muốn phòng phụ thấy MC và hội chúng thì hội trường chính phải có ít nhất một camera sân khấu, nên có thêm một camera toàn cảnh. Việc này nằm ở kế hoạch camera (chặng K3), đang chờ card thu HDMI.
2. **Một bản trộn tiếng riêng cho phòng phụ.** Tiếng ra loa hội trường không dùng thẳng được (thiếu tiếng nhạc cụ vốn đã to sẵn trong phòng, không có tiếng hội chúng). Cần một bus riêng trên Wing, kèm hai micro thu tiếng hội chúng. Không có micro hội chúng thì phòng phụ nghe như nghe đài: rõ nhưng không có cảm giác "đang ở trong buổi nhóm".

## 2. Hiện trạng: thứ gì đã chạy được qua VPN, thứ gì chưa

Soát theo mã trên `main` ngày 2026-12-21. Chưa thử thật qua VPN, mọi dòng "chạy được" là theo mã.

| Thành phần | Qua VPN hôm nay | Ghi chú |
| --- | --- | --- |
| Nối máy con tới máy chủ | Được nếu VPN dùng địa chỉ mạng riêng (10.x, 172.16 đến 172.31, 192.168.x) | `PeerPolicy` chặn mọi địa chỉ khác, **kể cả dải 100.64.x mà Tailscale dùng**. Tìm tự động (Bonjour) không qua VPN; dùng ô nhập địa chỉ máy chủ đã có |
| Chữ, nền, ảnh, bố cục, phụ đề | Được, sắc nét | Đồng bộ cảnh, vài KB mỗi lần đổi trang |
| Video, clip | Được nếu tệp chép xong trước buổi nhóm | Chép qua VPN chậm hơn mạng nội bộ nhiều; tệp vài GB phải chép từ hôm trước |
| Hình camera, Zoom (TM.9) | Chạy nhưng dễ giật | 720p 4 Mb/s, thiết kế cho mạng nội bộ: không có bộ đệm chống rung, không tự hạ tốc độ bit |
| Tiếng micro, ban nhạc, tiếng Zoom | **Chưa có** | Máy con hiện chỉ phát tiếng của video, clip ("Tiếng trên máy con") |
| Khớp hình và tiếng | **Chưa có** | Cảnh áp ngay khi nhận, hình camera trễ 0,1 đến 0,2 giây, chưa có mốc phát chung |
| Bảo mật | Dựa hoàn toàn vào VPN | Giao thức máy con là HTTP không mã hoá, mã thiết bị đi dạng văn bản (`docs/giao-thuc-may-con.md` mục bảo mật) |
| Hình phòng phụ về hội trường chính | Có sẵn theo mã (TM.12, camera cắm ở máy con) | 720p, chưa thử đường xa; chưa có tiếng chiều về |

## 3. Cách các hệ thống hàng đầu làm

| Hệ thống | Cách làm | Bài học lấy về |
| --- | --- | --- |
| Resi Multisite (Hội Thánh nhiều điểm nhóm ở Mỹ dùng nhiều nhất) | Bộ mã hoá ở điểm chính, bộ giải mã ở từng điểm phụ. Giao thức riêng kiểm từng gói và gửi lại gói mất **trước khi hiện**, đổi lại là trễ theo cửa sổ đệm. Một luồng 4K30 hoặc hai luồng 1080p60, tiếng 16 kênh. Có mốc cue, đếm ngược, giữ các điểm phụ khớp nhau. Tự chuyển đường mạng riêng sang đám mây khi đứt | Đường một chiều thì **chấp nhận trễ để đổi lấy hình tiếng không lỗi**. Hai kênh hình (người và chữ) tách riêng. Tiếng nhiều kênh để điểm phụ tự trộn |
| SRT (chuẩn mở, Haivision; vMix, OBS, bộ mã hoá phần cứng đều có) | UDP có gửi lại gói mất, mã hoá AES. Trễ đặt tay 20 đến 8000 ms; khuyến nghị bằng 4 lần thời gian khứ hồi khi mất gói 0,1 đến 0,2% | Bộ đệm phải tính theo độ trễ và độ mất gói đo được của đường truyền, không đặt cứng |
| NDI Bridge | Nối hai mạng NDI qua Internet, nén lại thành NDI HX, có mã hoá. Máy làm cầu **chỉ chạy Windows**, cần mở cổng 5990 | Không hợp dự án (chỉ macOS; NDI SDK mới được duyệt có điều kiện) |
| ProPresenter Network Link | Các máy cùng một mạng bấm cue theo số thứ tự; mỗi máy phải có sẵn đúng nội dung ở đúng vị trí. Không mang hình camera hay tiếng | Máy con của Hệ thống đã hơn ở điểm này: gửi chính cảnh và tự chép media, không cần soạn hai nơi |
| Resolume, vMix, OBS | Không có đồng bộ nhiều điểm riêng; dựa vào NDI hoặc SRT để gửi cả khung hình đã ghép | Gửi cả khung hình thì chữ bị nén. Đó là phương án C dưới đây |
| Zoom | Trễ thấp (0,2 đến 0,4 giây), hai chiều, tự hạ chất lượng khi mạng yếu | Tốt nhất cho tương tác hai chiều, yếu nhất về độ nét và tiếng nhạc |

Nguồn: [Resi Multisite](https://resi.io/multisite), [Haivision SRT latency](https://doc.haivision.com/SRT/1.5.4/Haivision/latency), [NDI Bridge deployment](https://docs.ndi.video/all/developing-with-ndi/developer-guides/ndi-bridge-deployment), [ProPresenter Network Link](https://support.renewedvision.com/hc/en-us/articles/4412193892627-Network-Link). Số trễ của Zoom là ước lượng của tôi, chưa đo.

## 4. Ba phương án

| | A. Phòng phụ vào Zoom | B. Máy con từ xa + tiếng chương trình (khuyến nghị) | C. Bộ mã hoá và giải mã SRT phần cứng |
| --- | --- | --- | --- |
| Cách chạy | Phòng phụ dùng một máy tính vào phòng Zoom, nối tivi hoặc máy chiếu và loa. Hệ thống gửi cảnh "camera + lời" và tiếng bus Wing lên Zoom như đang làm | Phòng phụ đặt một Mac chạy chế độ máy con, nối VPN về máy chủ. Chữ và nền tự dựng tại chỗ; hình camera và tiếng chương trình đi bằng luồng nén; tất cả phát theo một mốc trễ chung | Lấy một đường HDMI hình đã ghép + tiếng Wing đưa vào hộp mã hoá; phòng phụ có hộp giải mã ra HDMI. Ngoài ứng dụng |
| Độ nét chữ, lời bài hát | Thấp nhất: Zoom nén mạnh, chữ nhoè khi nền động | Cao nhất: như màn LED chính, tới 4K | Khá: 1080p 8 đến 10 Mb/s, chữ nhỏ hơi mềm |
| Hình MC, hội trường | 720p (1080p tuỳ gói và cài đặt Zoom, cần xác nhận), khung hình tụt khi mạng yếu | 1080p 6 đến 8 Mb/s cho camera chính, thêm camera thứ hai 720p; phòng phụ tự chọn bố cục | 1080p nhưng chỉ một khung đã ghép sẵn |
| Tiếng | Tốt cho tiếng nói; tiếng nhạc bị xử lý dù đã bật chế độ nhạc (PR 357) | Stereo 48 kHz, nén nhẹ, không qua xử lý tiếng nói | Như B |
| Trễ | 0,2 đến 0,4 giây | 0,8 đến 2 giây (đặt được), hình tiếng chữ khớp nhau | 0,5 đến 2 giây |
| Mạng chập chờn | Zoom tự xoay xở, chất lượng tụt | Chữ không bao giờ hỏng; hình giữ khung cuối; tiếng được ưu tiên giữ; tự nối lại | Hộp tốt thì bền; đứt là đen cả hình lẫn chữ |
| Tương tác hai chiều | Có sẵn | Hình chiều về có (TM.12); tiếng chiều về dùng Zoom | Không |
| Bố cục riêng cho phòng phụ | Không | Có (Cảnh riêng từng màn TM.8): ví dụ màn giữa là lời, màn bên là MC | Không |
| Thiết bị phòng phụ | Máy tính bất kỳ | Mac Apple Silicon (Mac mini M4 base là đủ) | Hộp giải mã |
| Chi phí thêm | Không | Một máy Mac ở phòng phụ | Hai hộp, mỗi hộp khoảng 10 đến 25 triệu (ước lượng, cần xác nhận giá ở VN), và một cổng hình ra thứ tư mà Mac mini M4 base không còn |
| Công code | Không | Lõi Linux khoảng 8 ngày, Mac khoảng 10 ngày, mẫu giao diện 1,5 ngày | Không (chỉ lắp đặt) |
| Khuyết điểm chính | Chất lượng hình và tiếng nhạc không đạt mức "tốt nhất" | Phải code và thử trên đường truyền thật; phòng phụ cần máy Mac cùng bản Hệ thống | Tốn thiết bị, chữ bị nén, hết cổng ra trên Mac mini, không tận dụng được gì đã làm |

**Khuyến nghị: B là đích, A dùng ngay và giữ làm dự phòng, C không làm.**

- B cho đúng điều bạn hỏi ("tốt nhất về hình ảnh, âm thanh") và phần khó nhất đã có sẵn: đồng bộ cảnh, chép media, chuyển tiếp Nguồn vào (TM.9), mốc áp cảnh `applyAt` (TM.7b), đồng hồ chung (`ClockEstimator`), camera chiều về (TM.12). Phần còn thiếu là tiếng chương trình, mốc phát chung và độ bền đường xa.
- A không tốn công, dùng được Chúa Nhật này. Khi B chạy, một máy ở phòng phụ vẫn ở trong phòng Zoom (tắt tiếng) để chuyển sang trong vài giây nếu đường chính đứt, và để phòng phụ nói về hội trường chính khi cần.
- C chỉ đáng cân nhắc nếu phòng phụ không thể có máy Mac. Khi đó nên xem lại ý "máy con là trang web" hơn là mua hộp.

Phản biện cần nói thẳng: **B không sửa được việc thiếu camera và thiếu bản trộn tiếng.** Nếu hội trường chính chưa có camera và micro hội chúng thì B chỉ hơn A ở chữ và tiếng nhạc; phần "thấy MC, người ở hội trường" phụ thuộc thiết bị ở mục 9.

## 5. Thiết kế phương án B

### 5.1 Sơ đồ

```
HỘI TRƯỜNG CHÍNH                                   PHÒNG PHỤ (thành phố khác)
Camera ─► Máy chủ (Mac mini M4) ══ VPN ══► Máy con (Mac) ─► màn LED hoặc máy chiếu, tivi bên
Wing bus "PHÒNG PHỤ" ─USB─► Máy chủ          │               └► loa (qua bàn trộn nhỏ)
                                              │
   cảnh (vài KB)  ───────────────────────────►│  áp tại mốc T + D
   camera H.264 hoặc HEVC, có mốc giờ ───────►│  hiện tại mốc T + D
   tiếng AAC stereo, có mốc giờ ─────────────►│  phát tại mốc T + D
   vị trí video, clip (tệp đã chép trước) ───►│  khớp vị trí tại mốc T + D
```

T là giờ theo đồng hồ máy chủ. D là **độ trễ phát** của máy con đó.

### 5.2 Mốc phát chung (phần quan trọng nhất)

- Mỗi máy con có một độ trễ phát D. Máy con trong mạng nội bộ giữ D = 0 như hiện nay. Máy con "đường xa" mặc định D = 1,0 giây, chỉnh được 0,5 đến 3 giây, và có chế độ tự chỉnh theo độ rung của mạng đo được (nguyên tắc của SRT: D ít nhất bằng 4 lần thời gian khứ hồi cộng độ rung).
- Mọi thứ máy con nhận đều đã mang mốc giờ máy chủ: bản ghi của TM.9 có `pts`, cảnh có số thứ tự và (khi bật) `applyAt`, vị trí video có `startedAt`. Việc mới: máy con **giữ lại rồi mới áp** theo T + D, thay vì áp ngay.
- Kết quả: MC nói câu nào thì môi, tiếng và trang chiếu ở phòng phụ khớp nhau như ở hội trường chính, chỉ chậm hơn 1 giây. Phòng phụ không nhận ra độ chậm này vì không có gì để so.
- Ngoại lệ: đồng hồ giờ thật và đếm ngược tới một giờ cố định không trễ theo D (vẫn đúng giờ thật).
- Hệ quả: phòng phụ **không hát chung trực tiếp** với hội trường chính theo nghĩa nghe lẫn nhau. Chiều về (mục 5.6) chỉ hợp cho chào hỏi, cầu nguyện, làm chứng, không hợp cho hát.

### 5.3 Tiếng chương trình

- Trên Wing tạo một bus stereo mới cho phòng phụ (tên gợi ý "PHÒNG PHỤ"), đưa ra một cặp kênh USB còn trống. Bus nhận: micro giảng và MC, ban nhạc, tiếng clip (kênh 25 "RETURN"), tiếng Zoom về (khi có khách Zoom nói), và **hai micro hội chúng**. Dùng bus "ZOOM DI" (B2) sẵn có cũng được ở đợt đầu, nhưng bus đó đang không nhận tiếng Zoom về và được cân cho người nghe bằng tai nghe; phòng có loa lớn cần cân khác. Kênh và tên bus: cần bạn xác nhận trên bàn thật.
- Máy chủ thu cặp kênh đó bằng bộ thu riêng (cùng cách `RecordingAudioCapture`, không đụng đường tiếng gửi Zoom), nén AAC stereo 48 kHz khoảng 256 kb/s bằng bộ nén có sẵn của macOS, gắn mốc giờ máy chủ, gửi qua một đường mới dưới `/node/`.
- Máy con phát ra thiết bị tiếng chọn được (cổng 3,5 mm, HDMI hoặc giao diện USB), theo mốc T + D. Thiếu dữ liệu thì mờ tiếng xuống trong 50 ms rồi im, có lại thì mờ lên; không phát tiếng rè hay lặp.
- **Loại trừ với tiếng tự phát:** khi một máy con bật "Tiếng chương trình từ máy chủ" thì máy con đó phải tắt tự phát tiếng video, clip và nhạc nền. Nếu không, phòng phụ nghe hai lần cùng một tiếng, lệch nhau D giây. Xem mục 8.

### 5.4 Hình camera và Zoom cho đường xa

Mở rộng TM.9, không làm đường mới:

- Camera chính: tới 1920×1080, 30 khung/giây, HEVC khi cả hai máy hỗ trợ (Apple Silicon đều có), tốc độ bit đích 6 đến 8 Mb/s. Camera thứ hai và ô Zoom: 720p, 3 đến 4 Mb/s.
- Tự hạ tốc độ bit theo thang 8, 5, 3, 1,5 Mb/s khi hàng chờ gửi đầy; tự nâng lại sau 20 giây ổn định. Xin khung khoá ngay sau khi nối lại.
- Giữ ngân sách của TM.9 (tối đa 4 nguồn, chỉ bộ nén phần cứng). Với đường xa, mặc định chỉ chuyển tiếp 2 nguồn.
- Phòng phụ chọn bố cục bằng Cảnh riêng từng màn (TM.8). Hai bố cục gợi ý: một màn "camera lớn, lời ở dải dưới" (dùng cảnh camera + lời của TV.2); hai màn "màn giữa lời và nền như LED chính, màn bên camera MC".

### 5.5 Đường truyền

- **Đợt đầu giữ HTTP trên TCP như hiện nay.** Với D khoảng 1 giây, TCP gửi lại gói mất kịp trước mốc phát trong phần lớn trường hợp (đây cũng là cách HLS, RTMP chạy). Lợi: không thêm mã mạng mới trên đường trình chiếu, không thêm thư viện.
- Ba luồng dùng ba kết nối riêng (cảnh, tiếng, hình) để hình nghẽn không kéo tiếng và chữ nghẽn theo.
- Nếu số đo trên đường thật cho thấy TCP không giữ nổi (mất gói trên 2% kéo dài), đợt sau chuyển riêng luồng hình và tiếng sang QUIC của `Network.framework` (có sẵn trong macOS, không phải thư viện ngoài). Chưa làm trước khi có số đo.
- Chép media: thêm "Chép trước cho máy con đường xa" chạy được từ hôm trước, có giới hạn băng thông và báo còn bao lâu. Tệp chưa chép xong lúc chiếu: máy con giữ khung cuối của lớp đó và báo máy chủ (hành vi sẵn có).

### 5.6 Chiều về (phòng phụ lên hội trường chính), tuỳ chọn

- Hình: camera cắm ở máy con (TM.12) đã thành Nguồn vào ở máy chủ, đưa lên màn LED hội trường chính được.
- Tiếng: đợt đầu dùng Zoom (phòng phụ bật micro trong phòng Zoom khi tới phần tương tác; tiếng về đã có đường vào Wing). Lý do: tiếng hai chiều cần trễ dưới 0,3 giây và khử vọng, Zoom làm tốt việc này, tự làm thì lớn và rủi ro.
- Khi phòng phụ đang nói qua Zoom, bus "PHÒNG PHỤ" không được chứa tiếng Zoom về của chính họ (trộn trừ), nếu không họ nghe lại tiếng mình sau D giây. Cách gọn: người vận hành Wing tắt gửi kênh "ZOOM VỀ" vào bus phòng phụ trong lúc phòng phụ nói. Tự động hoá việc này để sau.

## 6. Độ bền khi mạng chập chờn

Theo `plans/do-ben/README.md` mục 5: lỗi của đường xa chỉ làm hỏng lớp của nó; máy chủ không bao giờ chờ máy con.

| Tình huống | Phòng phụ thấy và nghe | Hệ thống làm |
| --- | --- | --- |
| Mạng rung, mất gói lẻ | Không thấy gì | Bộ đệm D hấp thụ; D tự tăng nếu rung kéo dài, tự giảm dần khi ổn |
| Băng thông tụt | Hình camera mềm đi, chữ vẫn sắc, tiếng vẫn đủ | Hạ tốc độ bit hình theo thang; bỏ camera thứ hai trước; **tiếng luôn được ưu tiên** |
| Đứt dưới 10 giây | Camera đứng ở khung cuối, tiếng mờ xuống rồi im, chữ đứng ở trang cuối | Tự nối lại, nhảy thẳng về hiện tại (không phát bù phần đã lỡ), xin khung khoá |
| Đứt trên 10 giây | Thêm dải báo nhẹ ở màn điều khiển của máy con; màn chiếu vẫn giữ hình cuối, hoặc chuyển "Trang chờ" nếu bạn chọn | Máy chủ báo nhẹ "Phòng phụ mất liên lạc"; người phụ trách phòng phụ chuyển sang Zoom dự phòng |
| Máy chủ thoát hoặc khởi động lại | Theo cài đặt "Khi máy chủ thoát" đã có | Máy con tự nối lại khi máy chủ lên |
| Máy con khởi động lại | Màn chắn, rồi tự vào lại đúng vai | Đã có (ghép theo mã thiết bị) |
| Tệp video chưa chép xong | Lớp đó giữ khung cuối, phần còn lại chạy | Báo ở máy chủ trước buổi nhóm trong "Kiểm tra trước buổi nhóm" |

Bổ sung nên làm cùng đợt:

- Dòng tình trạng đường xa ở cả hai đầu: thời gian khứ hồi, mất gói, tốc độ bit đang dùng, D hiện tại, tiếng đang có hay im.
- Mục "Phòng phụ" trong Kiểm tra trước buổi nhóm: nối được chưa, media chép đủ chưa, tiếng có tín hiệu chưa, đo đường truyền 30 giây.
- Đường mạng dự phòng ở cả hai đầu (bộ phát 4G hoặc 5G tự chuyển) là việc của thiết bị mạng, không phải của ứng dụng.

## 7. Bảo mật

Hiện trạng: giao thức máy con là HTTP không mã hoá, giữ trong mạng nội bộ. Ra khỏi toà nhà thì VPN là lớp bảo vệ duy nhất.

Làm ngay trong đợt B:

- Chỉ nhận máy con đường xa qua **dải địa chỉ VPN mà bạn khai báo** trong Cài đặt › Máy con (ví dụ `10.8.0.0/24`). Không mở cổng 8717 ra Internet, không chuyển tiếp cổng trên bộ định tuyến. `PeerPolicy` vẫn chặn mọi địa chỉ công khai.
- Nếu bạn dùng Tailscale (dải 100.64.x): thêm đúng dải đó vào danh sách cho phép khi bạn bật, mặc định vẫn chặn.
- Mã ghép 6 số và mã thiết bị giữ nguyên; thêm giới hạn số lần thử sai theo địa chỉ cho đường xa (đã có nền ở `PeerPolicy`).
- Camera chiều về (TM.12) mặc định tắt như hiện nay; phòng phụ tự bật.

Đề xuất làm sau (không chặn B): kênh TLS ghim khoá khi ghép máy (đã ghi là đề xuất ở README mục 7), để dữ liệu vẫn được mã hoá cả khi VPN cấu hình sai hoặc trong mạng nội bộ của hai đầu.

Về loại VPN: nối hai bộ định tuyến bằng WireGuard (site to site) là hợp nhất, vì trễ thấp, dùng địa chỉ mạng riêng nên chạy được với mã hôm nay, và máy con không phải cài gì. Tránh loại VPN đi vòng qua máy chủ trung gian ở nước ngoài: trễ và mất gói tăng mạnh. Loại VPN bạn đang có: cần xác nhận (mục 11).

## 8. Ảnh hưởng tới việc đang làm (máy con tự phát nhạc nền đồng bộ)

Bạn vừa chọn "máy con tự phát nhạc nền đồng bộ" (đang làm ở thread máy con). **Không cần dừng.** Việc đó đúng cho máy con trong cùng toà nhà (sảnh, phòng trẻ), nơi không có tiếng Wing. Hai chỗ cần chỉnh để không vướng phòng phụ:

1. **Tiếng phải chọn theo từng máy con, không phải một công tắc chung.** Hiện "Tiếng trên máy con" là tuỳ chọn chung (`NodeHostSettings.nodeAudio`). Phòng phụ sẽ cần chế độ thứ ba, nên dữ liệu nên là một lựa chọn theo từng máy con: Tắt · Tự phát tiếng clip và nhạc nền · Tiếng chương trình từ máy chủ (chế độ thứ ba thêm ở đợt B). Việc đang làm chỉ cần để ngỏ chỗ cho giá trị thứ ba và không giả định "bật là bật cho mọi máy con".
2. **Mốc giờ của nhạc nền dùng cùng cơ chế với video** (`VideoSyncController`, đồng hồ máy chủ), để sau này trễ theo D được mà không viết lại.

Đã báo thread máy con hai điểm này.

## 9. Thiết bị

### 9.1 Phòng phụ

| Hạng mục | Cần | Ghi chú |
| --- | --- | --- |
| Máy con | Mac Apple Silicon, macOS 15 trở lên, cùng bản Hệ thống với máy chủ | Mac mini M4 base là đủ (tới 3 màn) |
| Hình | Máy chiếu hoặc màn LED hoặc tivi lớn; nên thêm một màn bên cho camera MC | Một màn vẫn chạy được với bố cục "camera lớn, lời dải dưới" |
| Tiếng | Bàn trộn nhỏ + loa phù hợp phòng; nối từ Mac bằng giao diện tiếng USB (tốt hơn cổng 3,5 mm) | Cần micro tại chỗ cho người dẫn ở phòng phụ |
| Mạng | Cáp quang, **nối dây** tới máy con, tải xuống ổn định từ 30 Mb/s | Không dùng Wi-Fi cho máy con |
| VPN | Bộ định tuyến hỗ trợ WireGuard ở cả hai đầu | Cần xác nhận thiết bị hiện có |
| Dự phòng | Bộ lưu điện cho máy con và bộ định tuyến; một máy tính hoặc điện thoại vào Zoom sẵn; nên có 4G hoặc 5G dự phòng | |
| Chiều về (tuỳ chọn) | Một camera USB hoặc qua card thu, hướng về hội chúng phòng phụ | TM.12 |
| Người | Một người phụ trách có mặt | Bật máy, chỉnh âm lượng, chuyển Zoom khi đứt. Không cần biết điều khiển trình chiếu |

### 9.2 Hội trường chính (thêm so với hiện nay)

| Hạng mục | Cần | Ghi chú |
| --- | --- | --- |
| Camera sân khấu | FX30 hoặc PTZ + card thu HDMI | Kế hoạch K3, đang chờ mua card thu |
| Camera toàn cảnh | Một camera thứ hai nhìn thấy hội chúng và sân khấu | Có thể là camera cắm ở một máy con trong hội trường (TM.12) |
| Micro hội chúng | Hai micro condenser treo hoặc đặt hai bên, hướng về hội chúng | Đưa vào bus phòng phụ, không ra loa hội trường |
| Bus Wing "PHÒNG PHỤ" | Một bus stereo + một cặp kênh USB | Cần người phụ trách âm thanh cân riêng |
| Mạng | Tải lên ổn định từ 20 Mb/s cho một phòng phụ; máy chủ nối dây | Thêm mỗi phòng phụ khoảng 10 đến 12 Mb/s |

Băng thông là ước lượng: camera chính 6 đến 8, camera thứ hai 3, tiếng 0,3, dư 30%. Phải đo trên đường thật (mục 11).

## 10. Chia việc (Phuoc đã chọn B)

Thứ tự để mỗi bước đều dùng được ngay. Đặc tả code từng task do Fable viết khi tới lượt.

| Task | Nội dung | Nơi chạy | Phụ thuộc |
| --- | --- | --- | --- |
| **TM.14** | Máy con đường xa: khai báo dải VPN, chế độ "đường xa" theo từng máy con, nhịp và thời hạn nối lại hợp đường xa, đo thời gian khứ hồi và mất gói, chép media trước có giới hạn băng thông | Lõi Linux + Mac | Không. Xong là phòng phụ có chữ, nền, video sắc nét |
| **TM.15** | Tiếng chương trình: bộ thu cặp kênh Wing ở máy chủ, nén AAC, đường `/node/` mới, bộ phát ở máy con, chọn thiết bị ra, lựa chọn tiếng theo từng máy con (mục 8) | Lõi Linux (khung bản ghi, hàng chờ) + Mac | TM.14; bus Wing |
| **TM.16** | Mốc phát chung: độ trễ phát D theo từng máy con cho cảnh, Nguồn vào, tiếng, vị trí video; tự chỉnh D | Lõi Linux (phần lớn) + Mac | TM.14, TM.15 |
| **TM.17** | Nguồn vào chất lượng đường xa: 1080p, HEVC, thang tốc độ bit, ưu tiên tiếng | Mac + lõi | TM.16; camera ở hội trường chính |
| **TM.18** | Độ bền và giám sát: bảng tình trạng hai đầu, mục "Phòng phụ" trong Kiểm tra trước buổi nhóm, Trang chờ khi đứt lâu | Lõi + Mac | TM.14 đến TM.17 |
| **TM.14m** | Mẫu giao diện (artifact) cho TM.14 đến TM.18: thẻ máy con đường xa, lựa chọn tiếng, thanh D, bảng tình trạng | Mẫu HTML | Bạn duyệt trước khi code giao diện |
| Đợt sau | Kênh TLS; QUIC nếu số đo cần; tiếng chiều về không qua Zoom; trộn trừ tự động | | Số đo thật |

Lõi Linux của TM.14, TM.15, TM.16 làm được ngay mà không cần thiết bị. Phần Mac cần hai máy và một đường VPN thật để thử; trước khi có phòng phụ thật có thể giả lập đường xa giữa MacBook và Mac mini bằng công cụ làm trễ và làm mất gói của macOS.

## 11. Cần xác nhận

- Tốc độ mạng hai đầu: tải lên ở hội trường chính, tải xuống ở phòng phụ, nhà mạng, có nối dây tới máy không.
- Loại VPN đang dùng hoặc định dùng (WireGuard trên bộ định tuyến, Tailscale, loại khác) và dải địa chỉ.
- Phòng phụ có người phụ trách kỹ thuật tại chỗ không, và có sẵn máy Mac Apple Silicon không.
- Phòng phụ có cần tương tác hai chiều không (hội trường chính thấy và nghe phòng phụ), thường xuyên hay chỉ vài phút mỗi buổi.
- Phòng phụ có mấy màn, khoảng bao nhiêu người, đã có loa và bàn trộn chưa.
- Sẽ có một phòng phụ hay nhiều phòng (ảnh hưởng băng thông tải lên và ngân sách bộ nén của Mac mini).
- Wing còn bus stereo và cặp kênh USB trống không; có thể thêm hai micro hội chúng không.
- Camera ở hội trường chính: khi nào có card thu HDMI (K3)? Trước đó phần "thấy MC" chưa làm được dù chọn phương án nào ngoài A với webcam.
- Giá hộp mã hoá SRT ở VN (chỉ cần nếu bạn muốn cân nhắc C).
