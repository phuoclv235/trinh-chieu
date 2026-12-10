# Hướng dẫn lắp đặt máy cho buổi nhóm

Bản ngắn để làm theo tại hội trường. Tên menu lấy từ mã nguồn ngày 2026-12-10 (bản sau 0.9.0). Chỗ ghi **[kiểm tại chỗ]** là điều chưa thử trên Mac mini ở hội trường.

Buổi nhóm 11/12 dùng **MacBook Pro**: đọc **A0** trước. Thứ tự nên làm: **C** (cài app, chỉ khi chuyển sang Mac mini) → **A** (màn hình) → **B** (âm thanh) → **D** (thử trọn trước giờ nhóm).

---

## A0. Buổi nhóm 11/12 chạy trên MacBook Pro M1 Pro (chưa chuyển sang Mac mini)

MacBook Pro M1 Pro nối tối đa **2 màn ngoài**, cộng màn của chính MacBook. Nên:

| Màn | Nối vào | Vai trong Cài đặt › Đầu ra |
| --- | --- | --- |
| Màn MacBook (đã có sẵn) | | Màn điều khiển: để cửa sổ chính ở đây, **Không dùng** |
| LED (qua bộ xử lý LED) | Cổng **HDMI** của MacBook | **Đầu ra chính** |
| Màn hình nhắc | Một cổng Thunderbolt (USB-C sang HDMI) | **Màn hình nhắc** |

- Màn điều khiển là màn 14/16 inch của MacBook, nhỏ hơn màn 1920 quen dùng: có thể ẩn cột phải bằng phím tắt "Ẩn hoặc hiện cột phải" để rộng chỗ.
- Wing nối bằng cổng Thunderbolt còn lại (cáp USB-C, hoặc USB-A qua bộ chuyển). Dây 3,5 mm (dự phòng B5) cắm vào cổng tai nghe bên trái MacBook.
- **Cắm sạc suốt buổi**; Cài đặt hệ thống › Pin › Tuỳ chọn…: bật "Ngăn máy tự ngủ khi màn hình tắt".
- Không cần cài lại: app, thư viện, khoá API, phòng Zoom, Cầu nối Zoom và BlackHole đã có sẵn trên MacBook. Bỏ qua mục C. Chỉ cần bản mới nhất (0.9.1 trở lên) đã được cài.
- Mọi bước ở mục A (Cài đặt hệ thống › Màn hình, gán vai, vùng khuất) và B (âm thanh) vẫn làm như dưới, thay "Mac mini" bằng MacBook.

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

**Cách nối chính: một sợi USB từ Wing vào Mac mini, không cần app Zoom, không cần dây 3,5 mm.** Hệ thống tự nhận tiếng phòng Zoom và gửi tiếng hội trường lên Zoom qua Cầu nối. Cần bản có PR 189 và PR 192 (0.9.1 trở lên). Cách nối cũ (app Zoom + dây 3,5 mm) giữ làm **dự phòng** ở B5.

### B1. Sơ đồ (cách nối chính)

Hướng "USB vào" là từ Mac vào Wing; "USB ra" là từ Wing ra Mac.

| Đường | Trên Wing | Cổng USB | Chọn ở Hệ thống |
| --- | --- | --- | --- |
| Tiếng video, nhạc của Hệ thống | Một cặp kênh vào | **USB vào 1–2** | **Cài đặt › Âm thanh › Âm thanh media › Thiết bị ra** = Wing |
| Tiếng người trên Zoom về hội trường | Một cặp kênh vào riêng | **USB vào 5–6** | **Cài đặt › Âm thanh › Tiếng Zoom về**: Thiết bị = Wing, Kênh = **Kênh 5–6** |
| Tiếng hội trường lên Zoom | Bus **"Gửi Zoom"** | **USB ra 1–2** | **Cài đặt › Âm thanh › Tiếng gửi lên Zoom**: Thiết bị = Wing, Kênh = **Kênh 1–2** |
| Tiếng cho phiên dịch | Bus **"Lời nói"** | **USB ra 3** | **Cài đặt › Phiên dịch › Nguồn tiếng**: Thiết bị = Wing, Kênh = **Kênh 3** (B3) |

> **Quan trọng, chống vọng:** bus "Gửi Zoom" chứa mọi thứ của hội trường (micro, nhạc, tiếng media USB vào 1–2) nhưng **không được chứa kênh tiếng Zoom về** (USB vào 5–6). Nếu lỡ đưa vào, người trên Zoom nghe lại chính mình bị trễ, rất khó chịu.

Vì sao chọn "Tiếng gửi lên Zoom" ở **Kênh 1–2** (thay vì cặp khác như 7–8): bus "Gửi Zoom" giữ nguyên ở USB ra 1–2, nên khi phải chuyển sang dự phòng (app Zoom chỉ đọc kênh 1–2) thì không phải sửa gì trên Wing.

### B2. Các bước

1. Cắm cáp USB từ Wing vào Mac mini. **Cài đặt hệ thống › Âm thanh**: thấy Wing ở cả **Đầu ra** và **Đầu vào**. **[kiểm tại chỗ]** tên thiết bị hiện trong danh sách.
2. **Cài đặt hệ thống › Âm thanh › Đầu ra**: chọn **tai nghe ngoài** hoặc loa trong, **không** chọn Wing, để tiếng báo của macOS không lọt vào bàn trộn. **Đầu vào**: chọn Wing (chỉ để dự phòng).
3. Hệ thống, **Cài đặt › Âm thanh**, chọn theo bảng B1 ba mục: Âm thanh media, Tiếng Zoom về, Tiếng gửi lên Zoom. Thiết bị đã chọn mà đang rút thì danh sách hiện "(đang không cắm)" và giữ lựa chọn; cắm lại là chạy tiếp.
4. Hệ thống, **Cài đặt › Phiên dịch › Nguồn tiếng**: Wing, Kênh 3.
5. Trên Wing (người phụ trách âm thanh làm một lần, lưu vào cảnh của bàn):
   - USB vào 1–2 (media) và USB vào 5–6 (tiếng Zoom về) thành hai cặp kênh riêng, có fader riêng ra loa hội trường.
   - Bus "Gửi Zoom" ra USB ra 1–2: gồm micro, nhạc, media; **không có USB vào 5–6**.
   - Bus "Lời nói" ra USB ra 3: micro người giảng, người thông dịch; không nhạc, không vang.
6. Màn Trực tiếp, ô Zoom:
   - Nút **Gửi lên phòng**: bật thì gửi hình và tiếng hội trường lên Zoom.
   - Nút loa (công tắc tiếng Zoom về): **Theo hình** (mặc định: chỉ phát tiếng Zoom khi hình Zoom đang trên LED), **Bật** (luôn phát khi đang trong phòng, ví dụ người trên Zoom cầu nguyện mà LED vẫn chiếu lời), **Tắt**. Bật, tắt đều mờ dần 0,4 giây. Khi đang Tập dượt thì không phát.
7. Nếu vẫn mở app Zoom trên Mac mini (để làm chủ phòng chẳng hạn): trong app Zoom **tắt micro** và chọn **loa** là thiết bị không nối ra hội trường, nếu không tiếng sẽ đi hai lần.

### B3. Phiên dịch nghe kênh nào

Cần **bản 0.9.1 trở lên** (có mục Nguồn tiếng, PR 189). Bản 0.9.0 chỉ nghe kênh 1 của micro mặc định.

1. Trên Wing: bus **"Lời nói"** (micro người giảng, người thông dịch; không nhạc, không vang) ra **USB ra 3**.
2. Hệ thống: **Cài đặt › Phiên dịch › Nguồn tiếng**:
   - **Thiết bị** = Wing.
   - **Kênh** = **Kênh 3** (danh sách có thể hiện "Kênh 3 · Lời nói" nếu Wing đặt tên kênh).
3. Rút USB của Wing thì phiên dịch tạm nghe micro mặc định; cắm lại là tự nghe lại Wing kênh 3.

Nếu micro không có tiếng, Hệ thống báo "chọn lại thiết bị và kênh trong Cài đặt › Phiên dịch".

### B4. BlackHole (bắt buộc cho Cầu nối Zoom)

Ngoài đường tiếng ở B1, SDK của Zoom còn tự phát tiếng phòng ra loa mặc định. Cầu nối chọn loa ảo **BlackHole 2ch** cho phần này để nó câm, không lọt ra hội trường lần thứ hai. Mac mini mới phải cài BlackHole 2ch một lần (từ trang của Existential Audio, bản 2 kênh). Không chọn BlackHole ở chỗ nào khác. Thiếu BlackHole thì màn điều khiển báo nhẹ.

### B5. Dự phòng: app Zoom + dây 3,5 mm

Dùng khi Cầu nối Zoom không vào được phòng, hoặc tiếng qua Cầu nối trục trặc giữa buổi.

| | Cách nối chính | Dự phòng |
| --- | --- | --- |
| Tiếng media → Wing | USB vào 1–2 | USB vào 1–2 (không đổi) |
| Tiếng Zoom về → Wing | Hệ thống → USB vào 5–6 | App Zoom → **dây 3,5 mm** (cổng tai nghe mặt trước Mac mini) → một kênh Aux riêng |
| Tiếng hội trường lên Zoom | Bus "Gửi Zoom" USB ra 1–2 → Hệ thống → Cầu nối | Bus "Gửi Zoom" USB ra 1–2 → **micro của app Zoom** |
| Phiên dịch | USB ra 3 | USB ra 3 (không đổi) |
| Dây | Chỉ một sợi USB | USB + dây 3,5 mm |

Vì sao dự phòng phải có dây 3,5 mm: app Zoom chỉ phát vào hai kênh đầu (USB vào 1–2) của Wing, trùng tiếng media. Cùng một cặp kênh thì bàn trộn không tách được, bus "Gửi Zoom" sẽ gửi lại tiếng Zoom cho phòng (vọng).

Các bước chuyển sang dự phòng (nên cắm sẵn dây 3,5 mm và để kênh Aux kéo xuống từ đầu):

1. Ô Zoom của Hệ thống: tắt **Gửi lên phòng**, đặt công tắc tiếng Zoom về là **Tắt**.
2. App Zoom: **Micro** = Wing; **Loa** = tai nghe ngoài. Tắt "Tự điều chỉnh âm lượng micro"; phát nhạc nhiều thì bật **Âm thanh gốc**. **[kiểm tại chỗ]** tên mục trong bản Zoom đang cài.
3. Wing: kéo kênh Aux (dây 3,5 mm) lên, kéo USB vào 5–6 xuống. Kênh Aux cũng **không** được nằm trong bus "Gửi Zoom".
4. Hình gửi lên Zoom: app Zoom chọn camera **Hệ thống: Camera ảo**, hoặc chia sẻ **Cửa sổ phát** (không đánh dấu "Chia sẻ âm thanh").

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
6. Cài **BlackHole 2ch** (mục B4, bắt buộc khi dùng Cầu nối Zoom).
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
4. Vào phòng Zoom từ một máy khác (điện thoại), bật **Gửi lên phòng**: máy kia thấy hình và nghe rõ tiếng hội trường, **không** nghe lại chính mình (kiểm bus "Gửi Zoom" không có USB vào 5–6).
5. Người trên máy kia nói, công tắc tiếng Zoom về để **Bật**: tiếng ra loa hội trường qua USB vào 5–6. Đổi sang **Theo hình**, bỏ hình Zoom khỏi LED: tiếng mờ dần tắt.
6. Bật phiên dịch, nói thử một câu tiếng Việt và một câu tiếng Anh: phụ đề hiện trên LED và trên khung xem trước.
7. Rút cáp màn hình nhắc rồi cắm lại: tự gắn lại, LED không giật.
8. Rút USB của Wing 5 giây rồi cắm lại: tiếng media, tiếng Zoom về, tiếng gửi lên Zoom và phiên dịch tự chạy tiếp. **[kiểm tại chỗ]**
9. Thử dự phòng B5 một lần (2 phút): tiếng Zoom về qua dây 3,5 mm và kênh Aux.

**Đường lùi:** tiếng hoặc hình qua Cầu nối trục trặc thì chuyển sang dự phòng B5; phiên dịch trục trặc thì tắt phiên dịch; Cầu nối Zoom không lên hình thì dùng Nguồn Zoom chụp cửa sổ; camera ảo lỗi thì chia sẻ **Cửa sổ phát** trong Zoom (Chia sẻ › thẻ Cửa sổ › "Hệ thống: Cửa sổ phát"; đừng ẩn app bằng `⌘H` khi đang chia sẻ).
