# Mẫu giao diện TrinhChieu (T0.3)

Hướng thẩm mỹ: **Hướng 5 · Bàn trộn**. Phuoc tạm chọn ngày 2026-11-27 ("Tạm dùng") và cho tự duyệt khi xong ("Xong thì tự duyệt làm tiếp"). Quy tắc rút ra ở `docs/ui-rules.md`.

## Cách mở

Mở trực tiếp bằng trình duyệt, không cần máy chủ, không tải tài nguyên ngoài. Thanh nhỏ ở góc dưới trái (chỉ có trong mẫu) dùng để chuyển màn, đổi sáng tối, đổi phông A/B và xem các trạng thái (Tập dượt, Đóng băng, Bảng lệnh, hộp xoá, thư viện rỗng…). Thêm `?theme=light`, `?font=b`, `?state=rehearsal` vào địa chỉ để mở thẳng một trạng thái.

| Tệp | Màn |
| --- | --- |
| `components.html` | Bảng thành phần dùng chung |
| `live.html` | Trực tiếp. Bấm thẻ để lên màn; `→ ← Space`, `F1` đến `F3`, `⌘K`, `⌘R`, `⌘⇧F` chạy được |
| `editor.html` | Soạn thảo |
| `library.html` | Thư viện (cửa sổ riêng, quản lý) |
| `settings-outputs.html` | Cài đặt đầu ra, âm thanh media, thư mục thư viện |
| `stage.html` | Màn hình nhắc (hình ra đầu ra, luôn nền đen) |
| `tokens.css`, `ui.css`, `ui.js`, `data.js` | Biến thiết kế, thành phần, biểu tượng và thanh duyệt, dữ liệu mẫu |
| `translation.html` | Bảng Phiên dịch: mọi trạng thái cạnh nhau, đúng bề rộng cột phải (TP.1m) |
| `settings-translation.html` | Cài đặt, tab Phiên dịch (TP.1m) |
| `captions-output.html` | Phụ đề trên đầu ra 1920×1080, ba kiểu Dải ngang, Chữ viền, Khối, thẻ mã QR (TP.1m). Tham số `?style=b|c|khoi&pos=phai|duoi&bg=slide|video|lower|module&lang=vi|en&qr=1&guides=1` |
| `captions-phone.html` | Trang phụ đề trên điện thoại, máy tính bảng (TP.1m, làm thật ở TP.7) |
| `translation.js` | Dựng khối Phiên dịch, dùng chung cho `live.html` và `translation.html` |
| `huong/` | Năm hướng thẩm mỹ đã đưa Phuoc chọn ở bước 1 (lưu để tham khảo) |
| `tools/screenshots.cjs`, `tools/contrast.cjs` | Chụp ảnh mọi màn (danh sách `SHOTS`) và kiểm tràn, lỗi console, chữ bị cắt; kiểm tương phản |
| `screenshots/` | `<màn>-<rộng>-toi.png`, 1280×800, 1512×945, 1920×1080, `deviceScaleFactor: 2`. Chỉ giao diện tối (Phuoc bỏ giao diện sáng 2026-11-28); ảnh sáng cũ đã xoá |

Chạy lại: `node design/tools/screenshots.cjs` và `node design/tools/contrast.cjs` (cần Playwright, có sẵn trong container).

## TZ.1 Cửa sổ phát (mẫu, PR 1)

Theo `plans/giai-doan-1b/TZ.1-cua-so-phat.md`. Ảnh: `settings-outputs-phat-*.png`, `live-phat-nho-*.png`, cùng `live-*.png` (đèn Phát ở trạng thái đang mở).

- **Cài đặt, Đầu ra:** nhóm mới "Phát cho Zoom và phần mềm họp" dưới danh sách màn. Dòng "Cửa sổ phát" có đèn xanh lá khi đang mở, chọn cỡ hình (1920 × 1080 mặc định, 1280 × 720) và công tắc; tắt công tắc thì chọn cỡ mờ đi. Dòng "Cách chia sẻ" tóm một câu và nút "Xem cách chia sẻ trong Zoom" mở hộp 6 bước (nội dung bài trợ giúp `phat-len-zoom.md` của PR 2). Dòng "Camera ảo" để sẵn ở trạng thái "Chưa cài" cho TZ.2.
- **Thanh công cụ Trực tiếp:** chỉ báo "Phát" cạnh chỉ báo khung hình. Tắt thì không hiện; đang mở thì đèn `--ok` thở; có vấn đề thì đèn, viền và chữ `--late`, chú giải nêu lý do ("Cửa sổ phát nhỏ hơn 1280×720, chữ trên Zoom sẽ mờ", "Hệ thống đang bị ẩn, Zoom có thể mất hình"). Khi Hệ thống bị ẩn còn có thanh cảnh báo với nút "Hiện lại Hệ thống".
- Không dùng cam đất cho chỉ báo này (cam đất là "đang lên màn"). Thêm vào `ui.css` hai lớp nhỏ dùng biến sẵn có: `.lamp.is-late` và `.meter--text`. Không thêm màu, cỡ chữ, bo góc mới.
- Thanh duyệt mẫu có thêm trạng thái: "Cửa sổ phát tắt", "Cửa sổ phát nhỏ", "Hệ thống bị ẩn" (Trực tiếp); "Cửa sổ phát tắt", "Cách chia sẻ trong Zoom" (Cài đặt).

## TP.1m Phiên dịch trực tiếp (mẫu)

Theo `plans/giai-doan-1b/TP.1m-mau-giao-dien-phien-dich.md`. Không có biểu tượng lấp lánh, không gradient, không chữ "AI": tên tính năng là "Phiên dịch".

### Các màn

| Màn | Ở đâu | Ảnh |
| --- | --- | --- |
| Bảng Phiên dịch ở cột phải màn Trực tiếp | `live.html` (trạng thái "Phiên dịch: …" trên thanh duyệt mẫu; `⌥T`, `⌥P`, `⌥⌫` chạy được) và `translation.html` (8 trạng thái cạnh nhau) | `live-*-toi.png`, `live-phien-dich-*-toi.png`, `translation-*-toi.png` |
| Cài đặt, tab Phiên dịch | `settings-translation.html` (trạng thái: nghe thử, khoá sai, sửa một mục, hỏi trước khi xoá, Hoàn tác) | `settings-translation-*-toi.png` |
| Phụ đề trên đầu ra | `captions-output.html` | `captions-output-{a,b,c}-{trang-vi,video-en,chu-duoi-vi}-1920.png`, `captions-output-vung-1920.png`, `captions-output-qr-1920.png` |
| Phụ đề trên màn hình nhắc | `stage.html`, trạng thái "Phụ đề thay ghi chú" | `stage-phu-de-*-toi.png` |
| Trang phụ đề trên điện thoại | `captions-phone.html` (chờ buổi nhóm, tạm dừng, mất kết nối, đã dừng cuộn) | `captions-phone-{390,820,1280}.png`, `captions-phone-*-390.png` |

### Cách đọc bảng Phiên dịch

- Đèn trạng thái: xanh lá thở là **đang nghe** (tiếng vào, chưa phải "đang lên màn" nên không dùng cam đất); xám là tạm dừng hoặc đang hát; vàng chanh là mất kết nối; vòng rỗng là chưa thiết lập.
- Lời gốc ở trên, bản dịch ở dưới, nhãn `EN`, `VI` ở dòng đầu mỗi nhóm. Dòng nháp mờ hơn. Dòng lấy nguyên văn Kinh Thánh có dấu sách kèm địa chỉ và bản dịch. Dòng nghe chưa rõ mờ, ghi "không lên màn".
- Dòng đang giữ lại có thanh đếm mảnh và "Lên màn sau 1,2 giây"; bấm Chặn dòng (`⌥⌫`) thì dòng bị gạch và ghi "Đã chặn, không lên màn".
- "Phụ đề lên": mỗi nơi một nút bật tắt kèm ngôn ngữ đích (Đầu ra chính, Cửa sổ phát, Zoom, Màn hình nhắc, Điện thoại kèm số người đang xem). Bật là nền cam đất nhạt: phụ đề đang lên nơi đó. Công tắc "Thẻ mã QR trên đầu ra" ở cuối.
- Thu gọn: bấm mũi tên đầu khối, còn một dòng gồm đèn, "Phiên dịch", mức âm và nút Tạm dừng (hoặc Bật, Tiếp tục).
- Xem trước Đầu ra chính trên màn Trực tiếp hiện luôn dải phụ đề (kiểu Dải ngang) khi phụ đề đang lên đầu ra chính; Tập dượt thì không hiện, theo TP.1.

### Phụ đề trên đầu ra

Toạ độ theo TP.1: ngang cách mép 5%, đáy cách mép dưới 5%, cao tối đa 18%, chữ 4,2% chiều cao khung (45 px ở 1080), phông của mẫu trình bày, căn giữa, tối đa 2 dòng.

**Phuoc chốt 2026-12-01:** làm B và C, thêm kiểu Khối; bỏ A. Kiểu chọn riêng cho từng đầu ra (ô "Kiểu phụ đề trên đầu ra này" trong trình soạn Cảnh đầu ra, trạng thái mẫu "Phụ đề dạng khối"). Cả ba nằm trong vùng Phụ đề của Cảnh đầu ra (TB.1).

- **Dải ngang (B, mặc định):** dải than chì 70% suốt bề rộng khung vẽ, cao bằng vùng Phụ đề, chữ căn giữa. Vững, mép luôn thẳng, giống phụ đề truyền hình; che nhiều hình nhất.
- **Chữ viền (C):** không dải, chữ viền đen và bóng. Thoáng nhất, hợp video; trên nền sáng nhiều chi tiết kém rõ hơn B.
- **Khối:** một ô nền than chì 85% phủ đúng vùng Phụ đề, lề 4%, chữ căn giữa, dòng mới nhất ở đáy, dòng cũ trôi lên và khuất mềm ở mép trên. Kéo thả, đổi cỡ trong Cảnh đầu ra để ghép trên LED như một mô-đun (ví dụ cột phải cạnh hình Zoom). Chữ 4,2% chiều cao khung, nhỏ lại cho vừa bề ngang khối, tối thiểu 70%. Mẫu: `captions-output.html?style=khoi&bg=module`.
- **Trang có chữ ở nửa dưới:** khi phụ đề đang hiện, vùng chữ của trang lùi lên trên vùng phụ đề (thêm lề dưới 14% bề rộng), nên phụ đề không bao giờ đè chữ bài. Xem `captions-output-vung-1920.png` (đường gạch: vùng chữ của trang và vùng phụ đề).
- **Thẻ mã QR:** góc dưới phải, cùng hàng với phụ đề; khi có thẻ, phụ đề chừa lề hai bên 14% để vẫn căn giữa và không chạm thẻ. Mã trong mẫu là mã giả (ba ô định vị thật, phần giữa ngẫu nhiên); ứng dụng sinh mã thật.

### Điểm lệch và điều cần bạn quyết

1. **Cỡ chữ mới trên trang điện thoại:** phụ đề cần chữ lớn hơn thang hiện có. Dùng 16, 20, 26, 32 px (A− A+), trong đó **20 và 32 là cỡ mới**, chỉ cho trang phụ đề điện thoại. Mặc định 20.
2. **Màu dải phụ đề** là than chì `rgb(18 19 24 / 0.7)` (chính `--bg-panel` với độ mờ 70%, như TP.1 ghi) và chữ trắng: là hình ra đầu ra, không phải màu giao diện, giống nền mẫu trình bày. Tương phản chữ trắng trên dải này tối thiểu **6,9:1** kể cả khi nền phía sau trắng hoàn toàn (Dải ngang; Khối 85% còn cao hơn). Kiểu C không có dải nên không bảo đảm được con số này.
3. **Tên dịch vụ** "Google Cloud" trong Cài đặt chỉ là ví dụ; dịch vụ thật chốt ở TP.0.
4. **Ngôn ngữ của màn hình nhắc** để Tiếng Việt như mặc định ở TP.1; ảnh mẫu `stage-phu-de` cho thấy trường hợp người giảng nói tiếng Anh, đổi sang Tiếng Anh.
5. Thêm vào `ui.css` các lớp `.tr*`, `.level`, `.cap-row`, `.lang`, `.cap-ref`, `.hold`, `.tog`, `.cap*`, `.qr-card`, `.stage-render__cap`, và chuyển khung cửa sổ Cài đặt (`.settings*`) từ `settings-outputs.html` vào `ui.css` để hai tab dùng chung. Không thêm màu hay bo góc mới.

## TP.1m bổ sung: trình soạn Cảnh đầu ra (mẫu cho TB.2)

Phuoc (2026-12-01) muốn tự dàn vị trí các thành phần trên màn LED, tham khảo OBS, và đã chọn phương án A (`plans/giai-doan-1b/README.md` mục 10). Màn LED của hội trường là 4K (3840 × 2160). Mẫu này là cơ sở để viết đặc tả TB.2.

- `looks.html`: cửa sổ riêng **Cảnh đầu ra**. Bên trái là danh sách bố cục, gồm 4 bố cục dựng sẵn có khoá và các bố cục của Hội Thánh, cùng danh sách thành phần theo thứ tự trên dưới, có nút ẩn hiện và khoá chỗ. Ở giữa là khung vẽ đúng tỉ lệ đầu ra, có thước đo theo điểm ảnh thật và vùng an toàn 3%. Bên phải là ô X, Y, Rộng, Cao theo điểm ảnh, nút căn, cách nội dung lấp vùng, phần Kiểm tra bố cục và khung vẽ.
- Kéo thả chạy thật trong mẫu: kéo để dời, kéo tay nắm để đổi cỡ (giữ ⇧ để giữ tỉ lệ), hút vào mép, tâm, vùng an toàn và mép vùng khác với ngưỡng 1%; giữ ⌘ để tắt hút tạm; phím mũi tên dời 1 điểm ảnh, thêm ⇧ để dời 10.
- **Sửa mà hội chúng không thấy:** mọi chỉnh sửa nằm trên bản nháp. Thanh trên cùng ghi "Trên màn: …" (đèn cam) và "Bản nháp · n thay đổi". Bấm "Áp dụng lên màn" (⌘↵) thì hoà tan sang bố cục mới, và có Hoàn tác trong 4 giây.
- Mỗi vùng hiện **nội dung thật**: hình Zoom, chữ Kinh Thánh co vào vùng kèm hệ số ("co 0,60×"), phụ đề theo kiểu của đầu ra. "Chỉ khung" ẩn nội dung để dễ canh.
- Phần Kiểm tra cảnh báo (vàng chanh) khi phụ đề đè lên ô chữ của trang chiếu, và có nút sửa một lần bấm. Vùng sát mép màn chỉ được báo trung tính, vì được phép.
- Cửa sổ phát có bố cục riêng. Vùng Nguồn Zoom ở đó luôn trống để không gửi ngược hình Zoom vào Zoom.
- `settings-outputs.html` thêm mục "Cảnh đầu ra": menu chọn bố cục cho màn LED và cho Cửa sổ phát, ô Khung vẽ (rộng × cao), nút mở trình soạn. Đây là điều khiển tạm của TB.1. Màn LED đổi sang 3840 × 2160.
- Trạng thái mẫu: Bố cục dựng sẵn (chỉ xem, nút Nhân bản), Phụ đề đè chữ, Đã áp dụng, Dải LED dài (3840 × 1152), Cửa sổ phát.

| Câu hỏi cho bạn | Đề xuất | Ưu | Khuyết |
| --- | --- | --- | --- |
| Trình soạn đặt ở đâu | **Cửa sổ riêng** (mẫu này), mở từ Cài đặt, Đầu ra và từ ⌘K | Khung vẽ đủ lớn để canh 4K; mở song song với màn Trực tiếp trên màn điều khiển | Thêm một cửa sổ phải quản lý |
| | Thẻ trong Cài đặt, Đầu ra | Gọn, ít cửa sổ | Cửa sổ Cài đặt rộng 780 px, khung vẽ chỉ còn khoảng 600 px, khó kéo chính xác |
| Chữ trang chiếu trong cột hẹp | Co đều (hệ số như mẫu), chữ dựng lại ở cỡ thật | Đúng thiết kế của mẫu trình bày, không vỡ dòng | Cột 30% màn 4K cho hệ số 0,6, chữ nhỏ; mẫu trình bày riêng cho cột là việc sau |

Điểm lệch: thước, tay nắm, đường hút dùng lại kiểu của màn Soạn thảo. Màn hình nhắc chưa có bố cục ở bản này (TB.1), nên nút của nó bị tắt kèm chú giải. Độ mờ của vùng hiện nhưng bị tắt ("Có ở bản sau"). Không có cắt vùng và xoay (TB.1 mục "Không làm").

## T1.14 Cửa sổ Soạn thảo riêng và bản nháp (mẫu, PR 1)

Đặc tả `plans/giai-doan-1b/T1.14-cua-so-soan-thao.md`. Mở `editor.html` rồi chọn các trạng thái "Cửa sổ riêng" ở thanh mẫu.

- **Cửa sổ Soạn thảo** (`editor.html?state=win`): cùng bố cục trình soạn, bỏ nút Trực tiếp/Soạn thảo, thanh công cụ mang tên bài và chữ "Cửa sổ Soạn thảo". Lên màn trong cửa sổ là `⇧⌘↩`.
- **Dải nháp** cao 36 px dưới thanh công cụ, ba trạng thái: đang lên màn chưa sửa (`win`); có bản nháp kèm "Bỏ nháp" và "Áp dụng ⌘↩" (`win-draft`, `win-restored` thêm dòng khôi phục lúc 9:41); bài vừa được sửa ở nơi khác kèm "Lấy bản mới" và "Giữ bản nháp của tôi" (`win-conflict`).
- Có bản nháp thì "Áp dụng" là nút chính duy nhất; "Lên màn" thành nút thường (áp dụng rồi mới lên màn). Khung vẽ có nhãn viền đứt "Bản nháp" ở góc trên phải.
- Hộp "Bỏ 3 thay đổi chưa lên màn?" (nút mặc định Giữ lại) và hộp đóng cửa sổ ba nút (mặc định Giữ bản nháp).
- Cửa sổ hẹp dưới 1100 px (nhỏ nhất 960×600): bảng thuộc tính thu thành nút ở góc phải thanh công cụ, bấm thì mở ngăn (`win-drawer`); nút thêm phần tử chỉ còn biểu tượng.
- `live.html`: nút Soạn ở lưới trang thành biểu tượng tách cửa sổ, chú giải "Soạn ở cửa sổ riêng ⌘E"; trạng thái `editing` hiện chấm nhỏ cạnh tên bài đang mở ở cửa sổ riêng và nhãn viền đứt "Có bản nháp" (chương trình và thư viện).
- Cài đặt, thẻ Trực tiếp: dòng "Sửa bài đang lên màn" (Áp dụng thủ công, Cập nhật ngay từng thay đổi), xem ở cuối `components.html`.

Lệch đặc tả: đặc tả ghi "chấm đỏ đang chiếu"; `docs/ui-rules.md` quy định đang lên màn là màu cam đất `--accent`, nên dải nháp dùng đèn cam đất thở như ở mọi chỗ khác. Màu đỏ chỉ dành cho Xoá.

## Hướng 5 · Bàn trộn

- Tối chuyên nghiệp, nút là khối rõ ràng, viền mọi điều khiển 1 px cùng một màu, bo 6 px.
- Cam đất là màu duy nhất mang nghĩa "đang hoạt động, đang lên màn". Tập dượt hồng sen, Đóng băng xanh băng, trễ giờ vàng chanh, đúng giờ xanh lá.
- Đèn trạng thái thở nhẹ (nhịp 2,6 giây) chỉ ở chỗ đang hoạt động: trang đang lên màn, mục đang chiếu, lớp đang có nội dung, đầu ra đang nhận hình. Tắt khi bật "Giảm chuyển động".
- Khối **Luồng tín hiệu** ở cột phải màn Trực tiếp: mỗi lớp là một nút nối dây tới đầu ra đang nhận nó; bấm nút lớp là xoá lớp đó (cùng phím F2, F3, F4). Đây là nền cho nhiều đầu ra, camera, NDI ở giai đoạn sau.
- Giờ, phím tắt, bộ đếm dùng chữ số đều cột (SF Mono trên Mac).

## Quyết định

| # | Quyết định | Trạng thái |
| --- | --- | --- |
| 1 | Phông giao diện: (A) San Francisco của hệ thống hoặc (B) Inter đóng gói | **Theo khuyến nghị A** (tự duyệt). A đúng chất Mac, dấu tiếng Việt chuẩn, không phải đóng gói. Bật B trên thanh mẫu để so; Inter rút gọn ở `fonts/` (OFL) chỉ dùng cho mẫu |
| 2 | Màu chủ đạo | **Cam đất** `#F0814A` (tối), `#9E4317` (sáng), theo ảnh tham khảo Phuoc gửi. Khác hẳn hồng sen của Tập dượt |
| 3 | Chế độ mặc định | **Tối**. Bản sáng đầy đủ cho soạn bài ban ngày |

## Số thao tác

| Tình huống | Mục tiêu | Trong mẫu |
| --- | --- | --- |
| Chiếu một câu Kinh Thánh | 3 | **3**: `⌘K`, gõ "gi 3 16", `Enter` |
| Chuyển trang kế | 1 | **1**: `→` (hoặc `Space`, `↓`, `PageDown`) |
| Đưa một bài hát từ thư viện vào chương trình rồi lên màn | 4 | **4**: `⌘F` vào ô tìm thư viện, gõ tên, bấm đúp bài (thêm vào cuối chương trình **và chọn luôn mục mới**), bấm thẻ trang |
| Xoá chữ khỏi màn khẩn cấp | 1 | **1**: `F2` (hoặc bấm nút Chữ trong Luồng tín hiệu; `F1` xoá tất cả) |

## Tương phản WCAG AA

Tính từ `tokens.css` bằng `tools/contrast.cjs`, chỉ giao diện tối. Chữ thường cần 4,5:1. Dòng cuối là mục tiêu riêng cho viền điều khiển.

| Cặp | Tỉ lệ | Tối thiểu | Kết quả |
| --- | --- | --- | --- |
| `--text` trên `--bg-panel` | 15.57 | 4.5 | Đạt |
| `--text-2` trên `--bg-panel` | 7.67 | 4.5 | Đạt |
| `--text-3` trên `--bg-panel` | 5.71 | 4.5 | Đạt |
| `--text-3` trên `--bg-window` | 5.90 | 4.5 | Đạt |
| `--text-3` trên `--bg-stage` | 6.13 | 4.5 | Đạt |
| `--text-3` trên `--bg-raised` | 5.24 | 4.5 | Đạt |
| `--text-2` trên `--bg-raised` | 7.04 | 4.5 | Đạt |
| `--accent` trên `--bg-panel` | 7.02 | 4.5 | Đạt |
| `--accent` trên `--bg-stage` | 7.54 | 4.5 | Đạt |
| `--on-accent` trên `--accent-fill` | 7.13 | 4.5 | Đạt |
| `--warn` trên `--bg-panel` | 6.07 | 4.5 | Đạt |
| `--late` trên `--bg-panel` | 11.91 | 4.5 | Đạt |
| `--late` trên `--bg-window` | 12.30 | 4.5 | Đạt |
| `--late-ink` trên `--late` | 11.64 | 4.5 | Đạt |
| `--freeze` trên `--bg-panel` | 11.39 | 4.5 | Đạt |
| `--ok` trên `--bg-panel` | 9.67 | 4.5 | Đạt |
| `--danger` trên `--bg-overlay` | 6.28 | 4.5 | Đạt |
| `--on-danger` trên `--danger-fill` | 5.06 | 4.5 | Đạt |
| `--line-strong` trên `--bg-panel` | 1.61 | 1.5 | Đạt |

Chữ của điều khiển bị tắt (`--text-disabled`) không tính, theo miễn trừ của WCAG.

## Điểm lệch so với đặc tả T0.3

1. Làm hai bước theo yêu cầu của Phuoc: bước 1 đưa 5 hướng thẩm mỹ (`huong/`), bước 2 làm chi tiết hướng được chọn.
2. Khối "Lớp: Chữ, Nền, Âm thanh" ở cột phải thành sơ đồ Luồng tín hiệu dạng nút (theo tiêu chí "kết hợp node và layer" của Phuoc). Phím F1 đến F4 giữ nguyên.
3. Tập dượt dùng hồng sen thay hổ phách, vì hổ phách gần cam đất. Viền cửa sổ 2 px khi tập dượt giữ nguyên.
4. Bảng thuộc tính của Soạn thảo có 4 tab theo T1.9 (Chữ, Bố cục, Nền trang, Bộ trình chiếu), không phải 3.
5. Trang Cài đặt đầu ra gộp cả mục Âm thanh media và Thư mục thư viện vì đặc tả T0.3 yêu cầu trên cùng trang; ứng dụng thật vẫn chia 4 tab như T1.7.
6. Đề xuất cho T1.8: bấm đúp bài trong thư viện thì thêm vào cuối chương trình **và chọn mục mới**, để đạt 4 bước.
7. Tên trong `docs/thuat-ngu.md` được giữ nguyên trên mọi màn.

## Ghi chú về nội dung mẫu

- Ảnh chụp trên Linux nên phông A hiện thành Inter; trên Mac là San Francisco.
- Ảnh chụp là khung tĩnh (tắt hiệu ứng); mở tệp HTML để thấy đèn thở và dòng chảy trên dây.
- Lời "Đấng Chăn Giữ Tôi" là văn bản mẫu phỏng theo Thi Thiên 23, không trích sách Thánh Ca. Câu Kinh Thánh trích Bản Truyền Thống 1925. Số thánh ca là số mẫu, chưa đối chiếu sách Thánh Ca. Bản Hiệu Đính 2010 chỉ xuất hiện tên, không có chữ.

## TZ.3 Nguồn Zoom (mẫu, PR 2)

Theo `plans/giai-doan-1b/TZ.3-nguon-zoom.md`. Ảnh: `live-nguon-zoom-*.png` (3 cỡ), `live-nguon-zoom-mat-hinh-1280-toi.png`, `zoom-source-{chon,cat,quyen,tu-choi,chua-mo}-1280-toi.png`. Ảnh lần này chụp bằng Chrome không giao diện trên Mac (máy không có Playwright), cùng cỡ và `deviceScaleFactor` 2.

- **Luồng tín hiệu:** thêm nút lớp thứ tư "Nguồn Zoom" với phím `F5` (không trùng `F1` đến `F4`). Tắt: đèn rỗng, dòng phụ "Sẵn sàng · Cuộc họp Zoom". Đang lên màn: đèn cam đất như các lớp khác, dây chảy tới Đầu ra chính, nút Nền tắt (nguồn thay nền). Mất hình: đèn và dòng phụ màu muộn "Mất hình · giữ hình cuối", thanh cảnh báo "Mất hình từ Zoom, đang giữ hình cuối" kèm nút "Chọn lại cửa sổ". Rê chuột lên nút: ảnh xem trước nhỏ 16:9 bên trái nút, có cả khi chưa lên màn.
- Khối Luồng tín hiệu cao thêm một hàng (`.flow` 200 px, bốn hàng 44 px) trong `ui.css`; thêm `.node__peek` và `.node.is-late`. Không thêm màu, cỡ chữ, bo góc mới.
- **`zoom-source.html`:** hộp chọn cửa sổ Zoom (ảnh thu nhỏ, tiêu đề, cỡ, mô tả lưới), khung cắt (bốn cạnh kéo được, nút "Bỏ thanh trên và dưới của Zoom" đặt sẵn 8% trên, 10% dưới, "Toàn cửa sổ", nút khoá tỉ lệ 16:9), xin quyền Ghi màn hình (một câu giải thích trước khi macOS hỏi), quyền bị từ chối (nút mở Cài đặt hệ thống), Zoom chưa mở.
