# Hướng dẫn lắp đặt máy cho buổi nhóm

Bản ngắn để làm theo tại hội trường. Tên menu lấy từ mã nguồn ngày 2026-12-10 (bản sau 0.9.0). Chỗ ghi **[kiểm tại chỗ]** là điều chưa thử trên Mac mini ở hội trường.

Thứ tự nên làm: **C** (cài app, nếu dùng Mac mini mới) → **A** (màn hình) → **B** (âm thanh) → **D** (thử trọn trước giờ nhóm).

---

## A. Nối màn hình

Mac mini M4 bản base nối tối đa **3 màn**: 2 màn qua cổng Thunderbolt (USB-C) phía sau, 1 màn qua cổng HDMI. Màn tích hợp không có, nên cả 3 đều là màn ngoài.

| Màn | Cổng nên cắm | Độ phân giải |
| --- | --- | --- |
| LED (qua bộ xử lý LED) | **HDMI** của Mac mini | 3840 × 2160, 60 Hz (hoặc 30 Hz nếu bộ xử lý chỉ nhận vậy) |
| Màn điều khiển | Thunderbolt 1 (cáp USB-C sang HDMI hoặc DisplayPort) | 1920 × 1080 |
| Màn hình nhắc (sân khấu) | Thunderbolt 2 | Tuỳ màn |

Máy chiếu phụ: lặp hình LED bằng bộ chia HDMI đặt **sau** cổng HDMI của Mac mini. Không dùng bộ chuyển DisplayLink cho màn hội chúng nhìn.

### Các bước

1. Cắm cả 3 màn trước khi mở Hệ thống.
2. **Cài đặt hệ thống › Màn hình**:
   - Bấm **Sắp xếp…**, kéo thanh menu (vạch trắng trên cùng) sang **màn điều khiển**. Cửa sổ chính của Hệ thống phải nằm ở màn này.
   - Chọn từng màn, đặt **Sử dụng như: Màn hình mở rộng** (không chọn Phản chiếu).
   - Chọn màn LED, đặt độ phân giải **3840 × 2160**. Nếu danh sách không có, bấm **Nâng cao…** bật "Hiển thị độ phân giải dưới dạng danh sách". **[kiểm tại chỗ]** bộ xử lý LED có báo 4K cho Mac không.
3. Mở Hệ thống, vào **Cài đặt** (`⌘,`) › thẻ **Đầu ra** › mục **Màn hình đang cắm**:
   - Bấm **Hiện số trên từng màn**: mỗi màn hiện số lớn 3 giây để biết màn nào là màn nào.
   - Màn LED: chọn **Đầu ra chính**.
   - Màn sân khấu: chọn **Màn hình nhắc**.
   - Màn điều khiển: để **Không dùng** (màn đang chứa cửa sổ chính thì báo "Không gán được", đúng như vậy).
4. Cùng thẻ **Đầu ra**, mục **Cảnh đầu ra**: dòng **Khung vẽ** phải hiện 3840 × 2160 (đi theo màn đang gắn). Màn LED dị hình thì gõ số điểm ảnh thật vào đây.
5. **Vùng khuất của LED:** màn cao 3 m, 0,5 m dưới cùng (1/6 chiều cao, khoảng **360 px dưới đáy** ở 4K) dễ bị đầu người che. Không đặt chữ, phụ đề, khung Zoom trong vùng này. Mở **Trình soạn cảnh** (mục Cảnh đầu ra) để soát các vùng; Bảng Sân khấu Zoom có ghi chú "Phần khuất của LED, chỉ có nền".
6. Cắm lại khi rớt: rút cáp một màn rồi cắm lại, Hệ thống tự gắn đúng vai cũ (danh sách hiện "đã bị rút, cắm lại thì tự gắn lại"). Nên thử một lần trước giờ nhóm.

---

## B. Âm thanh (bàn trộn Behringer Wing 48 qua USB)

### B1. Sơ đồ dùng cho buổi nhóm

| Đường | Từ | Tới | Cài ở đâu |
| --- | --- | --- | --- |
| Tiếng video, nhạc của Hệ thống | Hệ thống | **Wing USB vào 1–2** (một cặp kênh trên Wing) | Hệ thống: **Cài đặt › Âm thanh › Âm thanh media › Thiết bị ra** = Wing |
| Tiếng hội trường lên Zoom | Bus **"Gửi Zoom"** trên Wing: mọi thứ **trừ** kênh tiếng Zoom về | **Wing USB ra 1–2** | App Zoom: Cài đặt › Âm thanh › Micro = Wing |
| Tiếng người trên Zoom về hội trường | App Zoom | **Cổng tai nghe 3,5 mm** ở mặt trước Mac mini → một kênh Aux riêng trên Wing | App Zoom: Cài đặt › Âm thanh › Loa = tai nghe ngoài |
| Tiếng cho phiên dịch | Bus **"Lời nói"** trên Wing | **Wing USB ra 3** | Hệ thống: **Cài đặt › Phiên dịch › Nguồn tiếng** (B3) |

Vì sao tiếng Zoom về còn đi dây 3,5 mm và khi nào bỏ được: xem B5.

### B2. Các bước

1. Cắm cáp USB từ Wing vào Mac mini. **Cài đặt hệ thống › Âm thanh**: thấy thiết bị Wing ở cả **Đầu ra** và **Đầu vào**. **[kiểm tại chỗ]** tên thiết bị hiện trong danh sách.
2. **Cài đặt hệ thống › Âm thanh › Đầu vào**: chọn **Wing** (làm dự phòng; phiên dịch chọn thiết bị và kênh riêng ở B3).
3. **Cài đặt hệ thống › Âm thanh › Đầu ra**: chọn **tai nghe ngoài** (cổng 3,5 mm), không chọn Wing, để tiếng báo của macOS không lọt vào Wing.
4. Hệ thống: **Cài đặt › Âm thanh › Thiết bị ra** = Wing. Thiết bị đã chọn mà đang rút thì danh sách hiện "(đang không cắm)" và giữ lựa chọn; cắm lại là chạy tiếp.
5. App Zoom: **Micro** = Wing; **Loa** = tai nghe ngoài. Tắt "Tự điều chỉnh âm lượng micro". Nếu phát nhạc lên Zoom nhiều, bật **Âm thanh gốc** (Original Sound) cho đỡ bị nén. **[kiểm tại chỗ]** tên mục trong bản Zoom đang cài.
6. Trên Wing (người phụ trách âm thanh làm một lần, lưu vào cảnh của bàn):
   - Bus "Gửi Zoom" ra USB 1–2, **không** có kênh Aux tiếng Zoom về.
   - Bus "Lời nói" (micro người giảng, người thông dịch; không nhạc, không vang) ra USB ra 3.
7. Chia sẻ Cửa sổ phát qua Zoom (đường lùi khi không dùng camera ảo): **không** đánh dấu "Chia sẻ âm thanh", tiếng đi qua bàn trộn.

### B3. Phiên dịch nghe kênh nào

Cần **bản 0.9.1 trở lên** (có mục Nguồn tiếng, PR 189). Bản 0.9.0 chỉ nghe kênh 1 của micro mặc định.

1. Trên Wing: bus **"Lời nói"** (micro người giảng, người thông dịch; không nhạc, không vang) ra **USB ra 3**.
2. Hệ thống: **Cài đặt › Phiên dịch › Nguồn tiếng**:
   - **Thiết bị** = Wing.
   - **Kênh** = **Kênh 3** (danh sách có thể hiện "Kênh 3 · Lời nói" nếu Wing đặt tên kênh).
3. Rút USB của Wing thì phiên dịch tạm nghe micro mặc định; cắm lại là tự nghe lại Wing kênh 3.

Nếu micro không có tiếng, Hệ thống báo "chọn lại thiết bị và kênh trong Cài đặt › Phiên dịch".

### B4. BlackHole (chỉ cần cho Cầu nối Zoom)

Cầu nối Zoom (Hệ thống vào phòng với tên "Oneway Studio" để lấy hình từng người) có phát tiếng của SDK. Nó chọn loa ảo **BlackHole 2ch** để tiếng này câm, không lọt ra loa hội trường. Mac mini mới phải cài BlackHole 2ch một lần (từ trang của Existential Audio, bản 2 kênh). Không chọn BlackHole ở chỗ nào khác. Thiếu BlackHole thì màn điều khiển báo nhẹ.

Từ **bản có PR 192**, Hệ thống nhận và gửi tiếng Zoom qua Cầu nối (B5). Bản cũ hơn: tiếng Zoom hai chiều vẫn đi qua app Zoom. Không chọn BlackHole làm thiết bị ở mục "Tiếng gửi lên Zoom": đó là loa câm của Cầu nối, tiếng phòng sẽ vòng lại Zoom.

### B5. Dây 3,5 mm: vì sao còn cần, khi nào bỏ

**Bản 0.9.x (trước PR 192) cần.** Tiếng người trên Zoom do **app Zoom** phát. Một thiết bị USB như Wing chỉ nhận tiếng phát vào **hai kênh đầu** (USB vào 1–2), mà Hệ thống cũng phát video, nhạc vào đúng hai kênh đó. Nếu chọn Wing làm loa của Zoom thì tiếng Zoom và tiếng media trộn vào một cặp kênh: bàn trộn không tách được, nên bus "Gửi Zoom" sẽ gửi lại tiếng Zoom cho chính người trên Zoom (họ nghe vọng lại mình). Dây 3,5 mm là đường riêng để tiếng Zoom vào một kênh Aux riêng của Wing.

**Từ bản có PR 192 thì bỏ được dây.** Cài đặt như sau:

1. Hệ thống: **Cài đặt › Âm thanh › Tiếng Zoom về**: **Thiết bị** = Wing, **Kênh** = **Kênh 3–4**. Trên Wing, USB vào 3–4 thành một kênh riêng "Zoom về".
2. Hệ thống: **Cài đặt › Âm thanh › Tiếng gửi lên Zoom**: **Thiết bị** = Wing, **Kênh** = cặp kênh mang bus "Gửi Zoom" (ví dụ **Kênh 1–2** của USB ra). Bus này **không** có kênh "Zoom về".
3. Ô Zoom › **Gửi đi** › bật **Gửi lên phòng**: hình và tiếng cùng lên phòng.
4. Ô Zoom › **Nhận về** › hàng **Tiếng**: **Theo hình** (có tiếng khi Zoom trên LED), **Bật** (luôn có tiếng, kể cả khi LED không có hình Zoom) hoặc **Tắt**.
5. **[kiểm tại chỗ]** người trên Zoom nghe rõ hội trường và không nghe vọng tiếng mình. Giữ dây 3,5 mm và app Zoom làm đường lùi cho tới khi chạy thử trọn một buổi.

Nguyên lý: **TZ.13a** (Hệ thống nhận tiếng Zoom qua Cầu nối và tự phát ra Wing ở **cặp kênh riêng**, ví dụ USB vào 3–4, nhờ lõi âm thanh chọn được kênh) và **TZ.13b** (Hệ thống gửi tiếng hội trường lên Zoom, không cần app Zoom), mọi tiếng đi chung một sợi USB.

| | Bản 0.9.x | Bản có PR 192 (TZ.13a, TZ.13b) |
| --- | --- | --- |
| Tiếng media → Wing | USB vào 1–2 | USB vào 1–2 |
| Tiếng Zoom về → Wing | App Zoom → **dây 3,5 mm** → Aux | Hệ thống → **USB vào 3–4** (chọn trong Cài đặt) |
| Tiếng hội trường lên Zoom | Wing USB ra 1–2 → micro của app Zoom | Wing USB ra 1–2 → Hệ thống → Cầu nối → Zoom |
| Phiên dịch | Wing USB ra 3 | Wing USB ra 3 |
| App Zoom trên máy trình chiếu | Cần | Bỏ được, sau một buổi chạy thử trọn |
| Dây phụ | USB + **dây 3,5 mm** | **Chỉ một sợi USB** |

---

## C. Cài app trên một Mac mini khác

**Làm được.** Bản phát hành đã ký Developer ID và notarize, cài trên Mac nào cũng mở được. Cần mang theo: tệp cấu hình `.tccfg` cùng mật khẩu, thư mục thư viện, và (nếu dùng Sân khấu Zoom) thành phần Cầu nối Zoom.

> **Lưu ý phiên bản:** `TrinhChieu-0.9.0.dmg` (phát hành 2026-12-10 20:08 giờ VN) **chưa có** các sửa Zoom sau đó (Cầu nối nối lại oan, hình gửi Zoom riêng với LED, màn nhắc chọn bố cục, nền Zoom không còn đen…). Muốn máy mới có đủ thì gõ "Deploy" để phát hành bản mới (ví dụ 0.9.1) rồi tải bản đó.

### C1. Trên máy cũ (MacBook)

1. Hệ thống: menu **Tệp › Xuất cấu hình…**, đặt mật khẩu (nhập hai lần), chọn nơi lưu, được tệp `.tccfg`.
   - Tệp gồm: **khoá API** (Gemini, Anthropic, **Client ID và Client Secret của Zoom**), bối cảnh buổi nhóm theo chương trình, thiết lập phiên dịch, Nguồn Zoom, Cửa sổ phát, mẫu chữ, bản Kinh Thánh mặc định và song ngữ, cỡ chữ màn hình nhắc.
   - Tệp **không** gồm phần gắn với máy: màn gán vai, thư mục thư viện, thiết bị âm thanh, vị trí cửa sổ, **danh sách phòng Zoom đã lưu** và mật khẩu phòng.
   - Tệp mã hoá bằng mật khẩu. Giữ tệp và mật khẩu ở hai nơi khác nhau; quên mật khẩu là không mở được.
2. Chép **thư mục thư viện** sang ổ USB. Xem vị trí ở **Cài đặt › Thư viện › Thư mục thư viện › Vị trí** (mặc định `~/Documents/TrinhChieu`). Chép nguyên thư mục. **[kiểm tại chỗ]** video, ảnh nằm ngoài thư mục này (liên kết tới ổ khác) thì phải chép cả và kiểm lại đường dẫn.
3. Cầu nối Zoom (chỉ khi dùng Sân khấu Zoom, nguồn `zoom-stage`): thành phần này **không có trong tệp .dmg** (SDK nặng 633 MB). Chép thư mục `~/Library/Application Support/TrinhChieu/ZoomBridge/` (có `ZoomBridgeHost.app`) sang ổ USB.
   - **[kiểm tại chỗ]** thành phần phải ký cùng Team ID với app (E79BN6L7M2). Kiểm trên MacBook: `codesign -dv ~/Library/Application\ Support/TrinhChieu/ZoomBridge/ZoomBridgeHost.app 2>&1 | grep TeamIdentifier`. Nếu ra `not set` (bản ký ad hoc khi thử) thì dựng lại bằng `SIGN_IDENTITY="Developer ID Application: …" scripts/dung-zoom-bridge-kit.sh` trước khi chép.

### C2. Trên Mac mini mới

1. Tải `TrinhChieu-<phiên bản>.dmg` từ **GitHub › phuoclv235/trinh-chieu › Releases**. Mở tệp, kéo Hệ thống vào thư mục **Ứng dụng** (bắt buộc: camera ảo chỉ cài được khi app nằm trong Ứng dụng).
2. Mở Hệ thống lần đầu. Thư viện trống được tạo ở `~/Documents/TrinhChieu`.
3. Thư viện: chép thư mục từ USB vào máy, rồi **Cài đặt › Thư viện › Đổi thư mục…** chọn thư mục vừa chép. (Hoặc thoát app, chép đè đúng `~/Documents/TrinhChieu` rồi mở lại.) Nếu tìm kiếm có vẻ sai, bấm **Dựng lại chỉ mục tìm kiếm**.
4. Cấu hình: **Tệp › Nhập cấu hình…**, chọn tệp `.tccfg`, gõ mật khẩu, xem danh sách rồi đồng ý. Hệ thống tự giữ bản sao cấu hình cũ của máy mới; muốn trả lại thì nhập tệp sao lưu đó.
   - **Khoá API không phải gõ lại**: Nhập cấu hình ghi thẳng khoá Gemini, Anthropic, Zoom vào Keychain của máy mới. Nếu macOS hỏi quyền Keychain, chọn **Luôn cho phép**.
   - Khi cần đặt tay: menu **Phiên dịch › Đặt khoá Gemini…** và **Đặt khoá Anthropic…**; khoá Zoom ở ô Zoom của màn Trực tiếp, nút **Thiết lập** (Client ID, Client Secret).
5. Cầu nối Zoom: chép thư mục `ZoomBridge` từ USB vào `~/Library/Application Support/TrinhChieu/` (Finder: **Đi › Đi tới thư mục…**, gõ đường dẫn). Nếu chép qua AirDrop hay tải mạng, gỡ cờ cách ly: `xattr -dr com.apple.quarantine ~/Library/Application\ Support/TrinhChieu/ZoomBridge`. **[kiểm tại chỗ]**
6. Cài **BlackHole 2ch** (mục B4).
7. Lưu phòng Zoom (danh sách phòng không theo tệp cấu hình): màn Trực tiếp, ô Zoom, nút **Chọn phòng** › mục **Phòng tạm**, dán số phòng hoặc lời mời ở ô **Số phòng hoặc lời mời**, đánh dấu **Lưu**. Phòng có mật khẩu thì mật khẩu cất vào Keychain.
8. Gán màn hình và âm thanh lại theo mục A và B (các mục này gắn với máy).

### C3. Quyền macOS cần bật

| Quyền | Khi nào hỏi | Dùng cho | Bật ở |
| --- | --- | --- | --- |
| **Micro** | Lần đầu bật phiên dịch hoặc "Chỉ nghe để gợi ý câu" | Phiên dịch, gợi ý câu Kinh Thánh | Cài đặt hệ thống › Quyền riêng tư và bảo mật › Micrô |
| **Ghi màn hình và âm thanh hệ thống** | Lần đầu thêm Nguồn Zoom kiểu chụp cửa sổ | Đưa cửa sổ Zoom lên LED (đường lùi khi Cầu nối Zoom không chạy) | … › Ghi màn hình và âm thanh hệ thống. Bật xong phải **thoát hẳn và mở lại** Hệ thống |
| **Phần mở rộng camera** | Bấm **Cài camera ảo…** ở Cài đặt › Đầu ra › Camera ảo | Zoom thấy "Hệ thống: Camera ảo" như webcam | Cài đặt hệ thống › Chung › Mục đăng nhập và Phần mở rộng › **Phần mở rộng camera**, bật Hệ thống. Sau đó bấm **Mở lại Hệ thống** |
| Keychain | Lần đầu đọc khoá sau khi nhập | Khoá API | Chọn **Luôn cho phép** |
| Camera (cho app Zoom) | Lần đầu Zoom mở camera | Zoom đọc camera ảo | Cài đặt hệ thống › Quyền riêng tư và bảo mật › Camera › zoom.us |

Trong app Zoom: **Video › Camera** = **Hệ thống: Camera ảo** (hình gửi Zoom). **[kiểm tại chỗ]** tên camera hiện trong danh sách của Zoom.

Cầu nối Zoom lấy hình từng người qua quyền ghi: tài khoản chủ phòng phải bật **ghi cục bộ** (đã bật trên gói Workplace Pro), và khi "Oneway Studio" vào phòng, chủ phòng **cho phép ghi** hoặc đặt làm đồng chủ trì. Mọi người trong phòng sẽ thấy báo đang ghi.

---

## D. Thử trọn trước giờ nhóm (10 phút)

1. Bật chế độ **Tập dượt**, đi qua vài mục chương trình: LED đúng màn, không chữ nào nằm trong 360 px dưới đáy.
2. Màn hình nhắc hiện đúng trang kế, đồng hồ.
3. Phát một video có tiếng: tiếng ra Wing, đồng hồ kênh USB 1–2 trên Wing nhảy.
4. Vào phòng Zoom bằng máy khác: nghe rõ tiếng hội trường, **không** nghe lại chính mình (kiểm mix-minus).
5. Người trên Zoom nói: tiếng ra loa hội trường qua kênh Aux.
6. Bật phiên dịch, nói thử một câu tiếng Việt và một câu tiếng Anh: phụ đề hiện trên LED và trên khung xem trước.
7. Rút cáp màn hình nhắc rồi cắm lại: tự gắn lại, LED không giật.
8. Rút USB của Wing 5 giây rồi cắm lại: tiếng media chạy tiếp. **[kiểm tại chỗ]** app Zoom có tự chọn lại Wing không; nếu không, chọn lại trong Zoom.

**Đường lùi:** phiên dịch trục trặc thì tắt phiên dịch; Cầu nối Zoom không lên hình thì dùng Nguồn Zoom chụp cửa sổ; camera ảo lỗi thì chia sẻ **Cửa sổ phát** trong Zoom (Chia sẻ › thẻ Cửa sổ › "Hệ thống: Cửa sổ phát"; đừng ẩn app bằng `⌘H` khi đang chia sẻ).
