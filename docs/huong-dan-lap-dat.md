# Hướng dẫn lắp đặt máy cho buổi nhóm (Mac mini M4)

Bản ngắn để làm theo tại hội trường, cập nhật 2026-12-11 theo app **0.9.6** và định tuyến Wing đã chạy thật ở buổi nhóm 11/12. Chỗ ghi **[kiểm tại chỗ]** là điều chưa thử trên Mac mini.

Thứ tự làm: **A** cài app và chuyển dữ liệu từ MacBook → **B** nối màn hình → **C** âm thanh Wing → **D** quyền macOS → **E** thử trọn trước giờ nhóm.

---

## A. Cài app trên Mac mini M4 và chuyển dữ liệu từ MacBook

Cần mang từ MacBook sang (ổ USB): tệp cấu hình `.tccfg` cùng mật khẩu, thư mục thư viện; tệp gói Cầu nối Zoom chỉ khi hội trường không có mạng.

### A1. Trên MacBook (máy cũ)

1. **Xuất cấu hình:** menu **Tệp › Xuất cấu hình…**, đặt mật khẩu (gõ hai lần), chọn nơi lưu, được tệp `.tccfg`.
   - Có trong tệp: khoá API (Gemini, Anthropic, Client ID và Client Secret của Zoom), bối cảnh buổi nhóm, thiết lập phiên dịch, Nguồn Zoom, Cửa sổ phát, mẫu chữ, bản Kinh Thánh mặc định và song ngữ, cỡ chữ màn hình nhắc.
   - **Không** có trong tệp (gắn với máy, phải làm lại ở Mac mini): màn gán vai, thư mục thư viện, thiết bị và kênh âm thanh, vị trí cửa sổ, danh sách phòng Zoom đã lưu.
   - Tệp mã hoá bằng mật khẩu. Giữ tệp và mật khẩu ở hai nơi; quên mật khẩu là không mở được.
2. **Thư viện:** xem vị trí ở **Cài đặt (`⌘,`) › Thư viện › Thư mục thư viện › Vị trí** (mặc định `~/Documents/TrinhChieu`). Chép nguyên thư mục. Ảnh đại diện video tự chọn nằm trong thư mục này (`media-thumbs`), nên đi theo. **[kiểm tại chỗ]** video, ảnh liên kết từ ổ khác thì chép cả và kiểm đường dẫn.
3. **Cầu nối Zoom** (lấy hình từng người lên Sân khấu, đưa tiếng Zoom qua app): thành phần này **không có trong tệp .dmg** (SDK nặng 633 MB, không được phát hành công khai). Từ bản có TZ.16, Mac mini tự tải ngay trong app (bước A2.5), không cần chép tay. Chỉ cần chuẩn bị một lần trên MacBook:
   - Mã truy cập kho Cầu nối đã dán ở **Cài đặt › Trực tiếp › Cầu nối Zoom** (mã nằm trong Keychain nên đi theo tệp `.tccfg` ở bước 1).
   - Kho đã có gói khớp bản app: `cd /Volumes/DATA/Projects/Claude/TrinhChieu && git pull && scripts/dong-goi-zoom-bridge-kit.sh` (tự bỏ qua khi kho đã có).
   - Phòng khi hội trường không có mạng: thêm `NO_UPLOAD=1` vào đầu lệnh trên để có tệp `dist/ZoomBridgeKit-<bản>.zip`, chép ra ổ USB. **[kiểm tại chỗ]**

### A2. Trên Mac mini M4

1. Tải **`TrinhChieu-0.9.6.dmg`** ở GitHub › phuoclv235/trinh-chieu › **Releases**. Mở, kéo Hệ thống vào thư mục **Ứng dụng** (bắt buộc: camera ảo chỉ cài được khi app nằm trong Ứng dụng). Các bản sau tự cập nhật.
2. Mở Hệ thống lần đầu. Nếu macOS hỏi quyền **Keychain**, bấm **Luôn cho phép** ngay (để hộp thoại chờ lâu có thể làm app đứng).
3. **Thư viện:** chép thư mục từ USB vào máy, rồi **Cài đặt › Thư viện › Đổi thư mục…** chọn nó. Kết quả tìm kiếm có vẻ sai thì bấm **Dựng lại chỉ mục tìm kiếm**.
4. **Cấu hình:** **Tệp › Nhập cấu hình…**, chọn tệp `.tccfg`, gõ mật khẩu, xem danh sách rồi đồng ý. Khoá API vào thẳng Keychain của Mac mini, **không phải gõ lại**. Hệ thống tự giữ bản sao cấu hình cũ của máy; muốn trả lại thì nhập tệp sao lưu đó.
   - Cần đặt tay khoá: menu **Phiên dịch › Đặt khoá Gemini…**, **Đặt khoá Anthropic…**; khoá Zoom ở ô Zoom của màn Trực tiếp, nút **Thiết lập**.
5. **Cầu nối Zoom:** **Cài đặt (`⌘,`) › Trực tiếp › Cầu nối Zoom › Cài Cầu nối Zoom** (khoảng 250 MB, có thanh tiến độ, bấm Huỷ được; app vẫn dùng bình thường trong lúc tải). Không có mạng thì bấm **Chọn tệp gói…** và chọn tệp .zip trên ổ USB. Xong hiện "Đã cài". Sau này cập nhật app mà dòng này báo **Cần cập nhật** thì bấm **Cập nhật Cầu nối Zoom** (phải rời phòng Zoom trước). Hệ thống tự kiểm chữ ký và gỡ cờ cách ly, không phải gõ lệnh.
6. **BlackHole 2ch:** cài một lần (Existential Audio, bản 2 kênh). Cầu nối dùng nó làm loa câm cho SDK để tiếng phòng Zoom không lọt ra loa lần thứ hai. Không chọn BlackHole ở chỗ nào khác. Thiếu thì màn điều khiển báo nhẹ.
7. **Phòng Zoom** (không theo tệp cấu hình): ô Zoom › **Chọn phòng** › **Phòng tạm**, dán số phòng hoặc lời mời, đánh dấu **Lưu**.
8. Làm tiếp B, C, D (phần gắn với máy).

---

## B. Nối màn hình

Mac mini M4 nối tối đa **3 màn**: 2 qua Thunderbolt (USB-C) phía sau, 1 qua HDMI. Cả 3 đều là màn ngoài.

| Màn | Cổng | Độ phân giải | Vai ở Cài đặt › Đầu ra |
| --- | --- | --- | --- |
| LED (qua bộ xử lý LED) | **HDMI** | 3840 × 2160 | **Đầu ra chính** |
| Màn điều khiển | Thunderbolt 1 (USB-C sang HDMI hoặc DisplayPort) | 1920 × 1080 | **Không dùng** (chứa cửa sổ chính) |
| Màn hình nhắc | Thunderbolt 2 | Tuỳ màn | **Màn hình nhắc** |

Máy chiếu phụ lặp hình LED bằng bộ chia HDMI đặt sau cổng HDMI. Không dùng DisplayLink cho màn hội chúng nhìn.

1. Cắm cả 3 màn trước khi mở Hệ thống.
2. **Cài đặt hệ thống › Màn hình › Sắp xếp…**: kéo thanh menu sang màn điều khiển; mỗi màn là **Màn hình mở rộng** (không Phản chiếu); màn LED đặt 3840 × 2160 (không thấy thì **Nâng cao…**, hiện dạng danh sách). **[kiểm tại chỗ]** bộ xử lý LED có báo 4K không.
3. Hệ thống: **Cài đặt › Đầu ra › Màn hình đang cắm**: bấm **Hiện số trên từng màn**, rồi gán vai theo bảng.
4. **Cài đặt › Đầu ra › Cảnh đầu ra**: dòng **Khung vẽ** phải là 3840 × 2160. Màn hình nhắc và hình gửi lên Zoom chọn bố cục riêng (ví dụ "Chỉ nền" cho Zoom).
5. **Vùng khuất của LED:** 1/6 dưới (khoảng **360 px dưới đáy** ở 4K) dễ bị đầu người che. Không đặt chữ, phụ đề, khung Zoom ở đó; Bảng Sân khấu ghi "Phần khuất của LED, chỉ có nền".
6. Rút một màn rồi cắm lại: Hệ thống tự gắn đúng vai cũ.

---

## C. Âm thanh: Behringer Wing qua một sợi USB

Một sợi USB từ Wing vào Mac mini lo hết: tiếng clip ra hội trường, tiếng hội trường lên Zoom, tiếng Zoom về, tiếng cho phiên dịch. App Zoom trên máy chiếu không còn bắt buộc; app Zoom và dây 3,5 mm giữ làm dự phòng (C4).

### C1. Trên Wing (định tuyến đã chạy ở buổi 11/12)

1. **Chế độ USB 48 kênh:** Wing đặt giao tiếp âm thanh USB **48 × 48** để Mac thấy tới kênh 25–26. **[kiểm tại chỗ]** tên mục trong menu Wing.
2. **Kênh 25 "RETURN"**: nguồn **USB 1/2** = tiếng clip, video, nhạc từ app. Fader kênh này là âm lượng clip ra hội trường.
3. **Bus B2 "ZOOM DI"** (post-fader): nhận micro, nhạc cụ và **kênh 25 RETURN**. **USB OUT 25–26 = B2 L/R**.
4. **Kênh "ZOOM VỀ"**: nguồn USB 25/26 (tiếng người trên Zoom do app phát ra), ra loa hội trường, **không gửi vào B2**. Lỡ gửi vào B2 thì người trên Zoom nghe lại chính mình (vọng).
5. **Bus "Lời nói"** cho phiên dịch: micro người giảng, người thông dịch; không nhạc, không vang; ra một kênh USB OUT riêng (ví dụ USB 3).
6. Lưu tất cả vào một cảnh (snapshot) của bàn.

### C2. Trong Hệ thống

| Mục ở Cài đặt | Thiết bị | Kênh |
| --- | --- | --- |
| **Âm thanh › Âm thanh media › Thiết bị ra** | WING | Chọn ngay dưới đó ở dòng **Kênh** (mặc định 1–2). Muốn tách tiếng clip khỏi âm báo của macOS thì chọn **Kênh 3–4** và đổi nguồn kênh 25 RETURN trên Wing sang **USB 3/4**. Rút Wing thì tiếng tạm ra loa khác; cắm lại là tự về cặp đã chọn |
| **Âm thanh › Tiếng Zoom về** | WING | **Kênh 25–26** → kênh ZOOM VỀ trên Wing |
| **Âm thanh › Tiếng gửi lên Zoom** | WING | **Kênh 25–26** (= bus B2 ZOOM DI) |
| **Phiên dịch › Nguồn tiếng** | WING | Kênh mang bus "Lời nói" (ví dụ **Kênh 3**); vạch mức phải nhảy khi nói, có nút **Thử 5 giây** |

Dùng chung 25–26 cho hai chiều là đúng: USB vào và USB ra là hai đường riêng. Bản 0.9.6 đã sửa lỗi chỉ thu kênh 1 khi chọn Wing (PR 209, 210): chọn xong kênh 25–26 là Zoom có tiếng; đổi thiết bị không còn đưa kênh về 1–2.

Thêm ở **Cài đặt hệ thống › Âm thanh**: **Đầu ra** chọn loa trong hoặc tai nghe, **không** chọn Wing (tiếng báo của macOS khỏi lọt vào bàn); **Đầu vào** chọn Wing (dự phòng).

### C3. Ở màn Trực tiếp, ô Zoom

- **Gửi lên phòng**: bật thì gửi hình (bố cục riêng của hình gửi Zoom) và tiếng bus B2 lên Zoom.
- Nút loa (tiếng Zoom về): **Theo hình** (mặc định: chỉ phát khi hình Zoom đang trên LED), **Bật** (luôn phát khi đang trong phòng, ví dụ người trên Zoom cầu nguyện mà LED vẫn chiếu lời), **Tắt**. Khi Tập dượt thì không phát.
- Nếu vẫn mở app Zoom trên Mac mini (làm chủ phòng chẳng hạn): trong app Zoom **tắt micro** và chọn loa không nối ra hội trường, kẻo tiếng đi hai lần.

### C4. Dự phòng: app Zoom và dây 3,5 mm

Khi Cầu nối không vào được phòng hoặc tiếng qua Cầu nối trục trặc:

1. Ô Zoom: tắt **Gửi lên phòng**, tiếng Zoom về đặt **Tắt**.
2. App Zoom: **Micro** = WING. Zoom chỉ đọc kênh 1–2, nên trên Wing đưa B2 ra thêm USB OUT 1–2. **Loa** = tai nghe ngoài → dây 3,5 mm (cổng tai nghe mặt trước Mac mini) → một kênh Aux trên Wing, **không** vào B2. **[kiểm tại chỗ]**
3. Hình: app Zoom chọn camera **Hệ thống: Camera ảo**, hoặc chia sẻ **Cửa sổ phát** (không đánh dấu "Chia sẻ âm thanh"; đừng ẩn app bằng `⌘H`).

### C5. Đèn qua dây USB-DMX (khi đã mua dây)

Mảng Đèn tắt sẵn; bàn đèn cũ chạy như thường. Khi dùng Hệ thống điều khiển đèn:

1. Cắm dây USB-DMX (loại có chip, kiểu ENTTEC DMX USB Pro) vào Mac, đầu DMX nối vào bộ chia tín hiệu đèn thay cho dây từ bàn đèn cũ.
2. Cài đặt › Đèn: bật "Dùng điều khiển đèn". Trong 2 giây dòng "Dây USB-DMX" hiện tên dây và số máy. Nếu hiện "Thấy cổng … nhưng chưa chắc là dây USB-DMX" thì bấm "Dùng dây này" (Hệ thống không ghi gì vào cổng lạ cho tới khi bạn bấm).
3. Bật công tắc không làm đèn đổi; đèn chỉ đổi khi bạn chạy một Cảnh đèn. Tắt công tắc, rút dây hay thoát Hệ thống thì đèn giữ nguyên cảnh cuối, không tắt phụt.

---

## D. Quyền macOS

| Quyền | Khi nào hỏi | Dùng cho | Bật ở |
| --- | --- | --- | --- |
| **Micrô** | Lần đầu bật phiên dịch, "Chỉ nghe để gợi ý câu", hoặc Tiếng gửi lên Zoom | Thu tiếng từ Wing | Cài đặt hệ thống › Quyền riêng tư và bảo mật › Micrô |
| **Ghi màn hình và âm thanh hệ thống** | Lần đầu thêm Nguồn Zoom kiểu chụp cửa sổ hoặc Nguồn trang web (cả video YouTube) | Đường lùi khi Cầu nối không chạy; hình của Nguồn trang web | … › Ghi màn hình và âm thanh hệ thống, rồi **thoát hẳn và mở lại** Hệ thống |
| **Phần mở rộng camera** | Bấm **Cài camera ảo…** ở Cài đặt › Đầu ra › Camera ảo | Zoom thấy "Hệ thống: Camera ảo" | Cài đặt hệ thống › Chung › Mục đăng nhập và Phần mở rộng › Phần mở rộng camera, bật Hệ thống, rồi **Mở lại Hệ thống** |
| **Keychain** | Lần đầu đọc khoá | Khoá API | **Luôn cho phép** |

**Hộp nhắc định kỳ của macOS 15:** "TrinhChieu is requesting to bypass the system private window picker and directly access your screen and audio". Đây là cách macOS 15 nhắc lại quyền Ghi màn hình sau một thời gian (chu kỳ cần xác nhận trên máy, thường khoảng một tháng), không phải lỗi của Hệ thống. Bấm **Cho phép**. Để hộp không bật ra giữa giờ nhóm, làm bước 1 ở mục E trước mỗi buổi. Hệ thống không bỏ được hộp này: thử chụp cửa sổ trang của chính app mà không cần quyền (PR 706, 02/01/2027) thì macOS báo lỗi `SCStreamErrorDomain -3812` và LED đen, nên đã bỏ hướng đó.

Cầu nối lấy hình từng người qua quyền ghi: tài khoản chủ phòng bật **ghi cục bộ** (đã bật ở gói Workplace Pro); khi "Oneway Studio" vào phòng, chủ phòng **cho phép ghi** hoặc đặt làm đồng chủ trì. Mọi người thấy báo đang ghi.

---

## E. Thử trọn trước giờ nhóm (10 phút)

1. Mở Hệ thống và đưa một Nguồn trang web hay video YouTube lên lớp một lần. Nếu macOS hiện hộp "bypass the system private window picker" thì bấm **Cho phép** ngay lúc này, để hộp không hiện giữa giờ nhóm.
2. **Tập dượt**, đi qua vài mục: LED đúng màn, không chữ nào trong 360 px dưới đáy; màn hình nhắc đúng trang kế.
3. Phát một clip có tiếng: kênh 25 RETURN trên Wing nhảy, ra loa hội trường. Ảnh đại diện thẻ video lấy khung giây thứ 3; muốn đổi: chuột phải thẻ › **Ảnh đại diện**.
4. Vào phòng Zoom bằng điện thoại, bật **Gửi lên phòng**: điện thoại thấy hình, nghe rõ tiếng hội trường và clip, **không** nghe lại chính mình.
5. Người trên điện thoại nói, tiếng Zoom về đặt **Bật**: tiếng ra kênh ZOOM VỀ.
6. **F4** đưa Sân khấu Zoom lên LED: lưới tối đa **16 ô mỗi trang**, quá 16 người thì lướt trang; người tắt camera thành **hàng thẻ tên** dưới lưới. **[kiểm tại chỗ]** đủ hình mọi người bật camera.
7. Bật phiên dịch, nói thử tiếng Việt và tiếng Anh: phụ đề hiện trên LED và khung xem trước.
8. Rút cáp màn hình nhắc rồi cắm lại; rút USB của Wing 5 giây rồi cắm lại: tự chạy tiếp, LED không giật.
9. Thử dự phòng C4 một lần (2 phút).

---

## F. Máy dự phòng (máy Mac thứ hai)

Máy Mac thứ hai chạy ở Chế độ máy con, giữ sẵn thư viện và buổi nhóm đang chiếu. Máy chính hỏng thì máy này nhận điều khiển.

**Chuẩn bị (một lần):**

1. Hai máy cài cùng phiên bản Hệ thống, cùng mạng dây nội bộ. Máy thứ hai chọn Chế độ máy con và ghép với máy chính.
2. Trên máy chính: **Cài đặt › Máy con**, chọn máy đó làm **Máy dự phòng**. Chờ tới khi báo sẵn sàng (lần đầu phải chép cả thư viện).
3. Trên máy dự phòng: nhập khoá API, cài Cầu nối và đăng nhập Zoom sẵn. Khoá API không tự chép sang.
4. Để **Màn chắn** bật ở cả hai máy, nhờ đó màn giữ hình trong lúc Hệ thống mở lại.

**Dây hình ra LED, chọn một cách:**

| Cách | Khi chuyển |
| --- | --- |
| **H1.** Bộ xử lý LED có hai cổng vào: máy chính cổng 1, máy dự phòng cổng 2 | Đổi cổng trên bộ xử lý. Máy chính **đứng** thì HDMI vẫn có tín hiệu, bộ xử lý không tự đổi, phải bấm. **[kiểm tại chỗ]** bộ xử lý có mục nguồn dự phòng không |
| **H2.** Bộ chuyển HDMI 2 vào 1 ra | Bấm nút trên hộp |
| **H3.** Rút dây cắm sang máy dự phòng | Mất 15 đến 30 giây không hình, chỉ là đường cùng |

**Để Hệ thống tự đổi nguồn LED (H1, H2 khi bộ xử lý hay bộ chuyển nhận lệnh qua OSC, PJLink hay MIDI):** khai thiết bị ở **Cài đặt › Thiết bị**, rồi ở **Cài đặt › Máy con**, thẻ máy dự phòng, bấm **Sửa lệnh…**, thêm lệnh chọn cổng của máy dự phòng, đặt khoảng chờ nếu cần, bấm **Lưu lệnh**. Trước buổi nhóm bấm **Gửi thử** và nhìn màn LED: đây là lệnh thật, thử xong nhớ đổi lại cổng cũ. Gửi thử đi từ máy chính, còn khi nhận quyền thì lệnh đi từ máy dự phòng: thiết bị phải cùng mạng dây với máy đó, thiết bị MIDI cắm thẳng vào máy đó, mật khẩu PJLink (nếu có) nhập riêng ở máy đó. Vì vậy nên diễn tập chuyển máy một lần. Muốn tự đổi cổng về khi trả quyền cho máy chính thì sau khi chuyển, đặt lệnh ngược lại ở máy đang điều khiển.

**Khi máy chính hỏng:** máy dự phòng hiện bảng báo, bấm **⏎** để nhận điều khiển, rồi chuyển dây hình theo cách đã chọn. Sau đó làm tay:

- **Wing:** chuyển dây USB của Wing sang máy dự phòng, Hệ thống tự nhận. Trước khi chuyển thì clip và Zoom chưa có tiếng ra bàn trộn.
- **Zoom:** bấm **Vào phòng Zoom** trên dải nhắc.
- **Phiên dịch:** bấm **Bật phiên dịch** (cần khoá API và tiếng từ Wing).
- Remote web phải ghép lại; Stream Deck, MIDI, dây đèn USB phải chuyển dây.

Máy chính cũ mở lại thì Hệ thống hỏi: chọn **Làm máy dự phòng cho máy đó** để buổi nhóm không bị ngắt.

**Lấy lại quyền cho máy chính cũ:** chọn **Lấy lại quyền điều khiển**. Máy này chép buổi nhóm từ máy kia về trước, rồi máy kia hiện hộp hỏi; người trực ở đó bấm **Giao quyền** (đang khoá khi đang nhóm thì giữ ⌥) trong 60 giây. Chưa giao thì bấm **Gửi lại**. Nên làm lúc không có video đang phát. **Giành quyền ngay** chỉ hiện khi không nối được tới máy kia, và những gì sửa ở máy kia sẽ không về.

---

## G. Khi app đứng hoặc có sự cố

- Hệ thống tự ghi nhật ký sự cố; khi luồng chính đứng quá 2 giây thì tự chụp tệp **`treo-….txt`**. Dữ liệu chỉ nằm trên máy.
- Menu **Trợ giúp › Mở thư mục chẩn đoán** (`~/Library/Application Support/TrinhChieu/Diagnostics`), hoặc **Xuất gói chẩn đoán…** để gom thành tệp ZIP gửi cho Claude.
- Đứng hẳn mà phải thoát: `⌘Q` rồi mở lại.
- Đường lùi: phiên dịch trục trặc thì tắt phiên dịch; Cầu nối không lên hình thì dùng Nguồn Zoom chụp cửa sổ; tiếng qua Cầu nối hỏng thì làm C4.
