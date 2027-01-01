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
| `settings-window.html` | Khung cửa sổ Cài đặt (21/12): A thanh bên đủ 14 mục + nội dung 2 cột (Phuoc chọn 21/12), B tab trên 2 hàng, C thanh bên + 1 cột + mục lục; đổi ở thanh mẫu, ô Tìm lọc mục |
| `ui-language.html` | Giao diện song ngữ Anh Việt (24/12): A chọn một ngôn ngữ ở Cài đặt › Chung (đề xuất), B nhãn hai thứ tiếng, C = A + gợi ý tiếng kia khi rê chuột; bấm Tiếng Việt / English trong A, C để đổi cả màn |
| `settings-pages.html` | Làm đẹp 14 trang Cài đặt (21/12): khuôn chung (dải trạng thái, khối có mô tả, cột điều khiển 200, 2 cột cân đối); A thêm mục Zoom riêng (đề xuất), B giữ chỗ cũ, so với bản hiện tại |
| `settings-claude.html` | TY.1 Kết nối Claude (22/12): Cài đặt › Claude, thang quyền 4 bậc có vạch "Hội chúng thấy" (A, đề xuất), B hai công tắc, C từng công cụ; thẻ "Claude muốn kết nối"; **Phuoc duyệt A như mẫu 2026-12-23** (giữ bậc Lên Màn LED, tên mục "Claude") |
| `live-leftovers.html` | T1.27, T1.28, T1.29, TB.7 (23/12): ô Xem thử khi `⌥` bấm (A ô nổi cạnh thẻ, đề xuất; B khay cố định), thả thẻ lên thẻ trang và ba trình đơn chuột phải, khối màn nhắc trong trình soạn Cảnh (A kéo thả, đề xuất; B ba bố cục dựng sẵn); trang đứng một mình, ba mục theo `#xem-thu`, `#gan-vao-trang`, `#khoi-man-nhac`; mục 1 và 3 chờ duyệt |
| `look-attach.html` | T1.31 Cảnh đi kèm (27/12): kéo nút Cảnh lên thẻ clip, dòng bài ở Thư viện; kéo thẻ lên nút Cảnh; lúc chiếu tự đổi và trả Cảnh, bảng thứ tự thắng; dấu trên thẻ A sơ đồ Cảnh thu nhỏ kèm tên (đề xuất), B chỉ sơ đồ; trình đơn "Cảnh đi kèm". Trang đứng một mình, bốn mục theo `#keo-canh`, `#keo-the`, `#khi-chieu`, `#dau-va-go`; **Phuoc duyệt 2026-12-27, chọn dấu A** |
| `web-source.html` | TH.1 Nguồn trang web (24/12): thẻ trang web ở ngăn Nguồn vào, hộp Trang web, cửa sổ điều khiển trang (A cửa sổ rời, đề xuất; B khung gắn ở ngăn kéo), nút Giữ hình, năm dòng báo trục trặc, menu chuột phải. Trang đứng một mình, chờ Phuoc duyệt |
| `chroma-key.html` | TV.7 Khoá màu (24/12): nhóm Tách nền trong hộp Thiết lập nguồn (ba nấc Không tách, Tách người, Khoá màu), màu phông và Lấy màu, ba thanh, Xem mặt nạ, bốn bước nhìn thấy, hai dòng báo trục trặc. Trang đứng một mình, Phuoc duyệt 24/12 |
| `ptz.html` | TV.4 Điều khiển camera PTZ (24/12): hàng vị trí nhớ dưới thẻ camera (a, đề xuất) so với chỉ trong bảng (b), bảng Điều khiển camera, Lưu vào vị trí, thêm Camera PTZ ở Cài đặt › Thiết bị, nhánh Camera của hành động Gửi lệnh ra thiết bị, camera không trả lời. Trang đứng một mình, Phuoc duyệt 24/12 (chọn a) |
| `diagnostics.html` | TR.9 Bảng Tình trạng và gói chẩn đoán (25/12): A cửa sổ Tình trạng có dải nhịp 10 phút từng thiết bị, sức khoẻ máy, dòng thời gian của buổi (đề xuất); B ô gọn bật ra từ đèn khung; cảnh báo gộp khi thiết bị chập chờn; hộp Xuất gói chẩn đoán có xem trước và số chỗ đã che. Trang đứng một mình, Phuoc duyệt 25/12 (chọn A) |
| `media-trash.html` | Thùng rác ở khung Media (29/12, Phuoc chọn A; **duyệt A1 29/12, nút chỉ biểu tượng**): nút thùng rác có số tệp ở đầu khung Media, ngăn Thùng rác nhóm theo lần xoá (thẻ ảnh mờ, tên, ngăn cũ, vạch còn bao nhiêu ngày), khôi phục từng tệp, chọn nhiều, xoá hẳn hỏi lại, thùng rác trống, thông báo sau khi xoá, chuột phải thẻ "Tệp đã mất"; A1 ngăn trong khung (đề xuất), A2 ô nổi để so. Trang đứng một mình |
| `plan-library-split.html` | Tách khung Chương trình với Thư viện ở cột trái Trực tiếp (30/12): hiện trạng, A hai khay riêng (đề xuất), B chỉ đổi màu và thêm tên, C ngăn chìm. Trang đứng một mình, thu nhỏ nguyên khối, Phuoc chọn A 30/12 |
| `stage.html` | Màn hình nhắc (hình ra đầu ra, luôn nền đen) |
| `stage-message-flash.html` | Lời nhắn màn hình nhắc nhấp nháy (30/12): nút tia chớp cạnh ô lời nhắn, A dải đảo màu (đề xuất), B viền màn chớp, C cả hai; chớp thật 1 lần/giây trong 10 giây. **Phuoc chọn A 2026-12-30** |
| `theme-edit.html` | Thêm, sửa, xoá Mẫu trình bày (Sửa mẫu trong trình soạn, quản lý ở Cài đặt › Thư viện) và ô Mẫu chữ khi chiếu ở màn Trực tiếp (Phuoc duyệt như mẫu 2026-12-20) |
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

## TP.4m Bổ sung mẫu phiên dịch (năm điểm của TP.4)

Theo `plans/giai-doan-1b/TP.4-giao-dien-phien-dich.md` mục 2. Chỉ đổi `translation.html` (qua `translation.js`) và `settings-translation.html`; không thêm màu, cỡ chữ, bo góc.

1. **Cài đặt, nhóm Dịch vụ:** tách hai khung "Nhận dạng tiếng nói" và "Dịch", mỗi khung một dịch vụ, một khoá, một nút Kiểm tra kết nối, một dòng ước chi phí; dòng cộng hai dịch vụ ở dưới. Khoá đã lưu chỉ hiện "Đã lưu" và nút "Thay khoá", không hiện lại khoá (theo PR 3). Trạng thái mẫu: "Khoá không đúng" (khoá dịch), "Chưa có khoá".
2. **Cài đặt, nhóm Zoom:** ô dán mã API phụ đề, nút Dán, đèn trạng thái (chưa dán, đang kiểm, đã nối, bị từ chối kèm lý do), dòng giải thích mã không được lưu. Gõ hoặc dán địa chỉ thử: địa chỉ `…zoom.us` thì "đã nối", địa chỉ khác thì bị từ chối.
3. **Bảng, dòng vừa sửa:** dòng bản dịch đã chốt sớm rồi được sửa nháy nền một lần (màu `--accent-soft` có sẵn, keyframe `fix-flash` mới nhưng chỉ dùng token cũ), giữ nhãn "Đã sửa" kèm biểu tượng bút. Ảnh chụp tĩnh nên ảnh hiện luôn nền nháy.
4. **Bảng, chi phí:** dòng "Buổi này: khoảng 0,04 USD" khi bảng mở rộng (ẩn ở trạng thái Tắt và Chưa thiết lập).
5. **Bảng, đèn gửi tiếng:** cạnh mức âm, chấm cam đất thở kèm chữ "Đang gửi" chỉ khi tiếng thật sự rời máy (Đang nghe, Dòng đang giữ lại); mọi trạng thái khác là vòng rỗng "Không gửi". Khi thu gọn chỉ còn chấm.

Ảnh: `translation-*`, `live-phien-dich-*`, `live-phien-dich-dang-nghe-*`, `settings-translation-dich-vu-*`, `-khoa-loi-*`, `-zoom-*`, `-zoom-loi-*` ở 1280, 1512, 1920.

**Phuoc duyệt cả ba đề xuất (2026-12-02, "đồng ý 3").** Ba điểm đã quyết:
- Tên nhà cung cấp hiện trong danh sách (Gemini, Speechmatics, Claude): đề xuất giữ vì Phuoc cần biết tiếng đi đâu; nhược điểm là đổi nhà cung cấp phải sửa chữ.
- Đèn gửi tiếng dùng cam đất có chữ (đề xuất) hay chỉ chấm không chữ: chữ rõ hơn cho người trực nhưng chiếm chỗ nên tên nguồn tiếng bị cắt, có chú giải khi rê chuột.
- Nhãn "Đã sửa" tự mất sau bao lâu: đề xuất 10 giây, nháy nền chỉ một lần.

## TD.7 Bảng bấm nhanh và TD.6 Vòng trước giờ nhóm (mẫu bổ sung vào `live.html`)

Theo mục 4 của `plans/giai-doan-1c/TD.7-bang-bam-nhanh.md` và `TD.6-vong-truoc-gio-nhom.md`. Chỉ đổi `live.html` (dùng lại token, thẻ `mcard`, hộp thoại, menu có sẵn; chỉ thêm lớp CSS riêng và hai hình thu nhỏ `art-doc`). Mở bằng thanh duyệt mẫu ở góc dưới trái.

**Bảng bấm nhanh** thay hàng "Hay dùng" ở cả hai bố trí (A: lưới trong khung Media; B: bộ lọc đầu tiên của dải Media).
- Bốn loại ô: media (kèm lớp đích: Phủ, Nền, loa), trang chiếu (nhãn "Trang"), bài (nhãn "Bài"), Thao tác nhanh (nhãn "Thao tác", hình đồng hồ). Ô ghim có biểu tượng ghim cạnh tên và đứng yên; ô tự lấp không có.
- Chín ô đầu giữ nhãn phím `⌃1` đến `⌃9`. Trạng thái "Bấm nhanh: ô đang lên": logo trên Lớp phủ, nhạc đang phát, trang đang chiếu và thao tác đang chạy sáng viền cam.
- "Mất đích": ô mờ, tên gạch, nhãn "Mất đích", bấm chỉ báo nhẹ, không tự gỡ.
- "Mở rộng": nút ở đầu khung mở ra tối đa 27 ô (mẫu 18), phần từ ô 10 có dải phân cách "chưa có phím"; ở bố trí B hiện ba hàng.
- Chuột phải thẻ media: "Ghim vào Bảng bấm nhanh" mở menu con chọn lớp đích. Chuột phải ô ghim: đổi tên, đổi lớp đích, dời ô, gỡ.

**Vòng trước giờ nhóm** (trạng thái "Vòng: …")
- Hộp thoại "Tạo Vòng trước giờ nhóm": tên, danh sách media kéo đổi thứ tự (thời lượng từng trang, media thiếu tệp có nhãn và vẫn đúng nhịp), số giây mỗi ảnh, công tắc và góc đồng hồ đếm ngược, ba lựa chọn "Khi tới giờ bắt đầu", dòng tóm tắt thời lượng một vòng.
- Dấu vòng trên mục chương trình: biểu tượng lặp, dòng phụ "Lặp 6 trang · tới 8:50 thì chờ bấm", nhãn "Vòng" bên phải; đầu cột Chương trình hiện "còn 05:12".
- Cảnh báo "Đã tới giờ nhóm" (thanh cảnh báo nhẹ, nút "Sang mục kế"); đầu cột đổi thành "đã tới giờ nhóm".
- Không vẽ riêng lưới trang của vòng: vòng là bộ trình chiếu thường nên lưới đã có.

Ảnh: `live-bam-nhanh-*`, `live-vong-*` ở 1280, 1512, 1920 (một số trạng thái chỉ chụp một hai cỡ). Ảnh `live-*` cũ chụp lại vì hàng "Hay dùng" đổi thành Bảng bấm nhanh.

**Phuoc duyệt cả năm điểm (2026-12-02, "Đồng ý 5"); điểm 5 mở rộng: số giây chỉnh riêng được từng ảnh (mẫu: ô số giây ở mỗi dòng, ô đã chỉnh riêng chữ cam đất).** Năm điểm đã quyết:
1. Tên trên giao diện: "Bảng bấm nhanh" thay hẳn "Hay dùng" (đề xuất, theo đặc tả). Khuyết: dài hơn trên chip bộ lọc.
2. Ô ghim và ô tự lấp: đề xuất chỉ phân biệt bằng biểu tượng ghim nhỏ cạnh tên (ít nhiễu). Phương án khác: viền nét đứt cho ô tự lấp, rõ hơn nhưng nhiều đường trên màn.
3. Mở rộng thế nào: đề xuất nút "Mở rộng · N ô" ở đầu khung. Phương án khác: kéo cạnh dưới khung, linh hoạt hơn nhưng khó khám phá.
4. Tới giờ nhóm: đề xuất giữ "Chờ bấm" làm mặc định và cảnh báo vàng nhẹ ở đầu màn, không có âm thanh. Phương án khác: kèm tiếng chuông ở màn điều khiển, dễ nhận hơn nhưng dễ làm phiền người trực.
5. Vòng mặc định mỗi ảnh 8 giây (theo đặc tả): ổn cho thông báo chữ; ảnh ít chữ có thể muốn 5 giây.

## TP.1m bổ sung: trình soạn Cảnh đầu ra (mẫu cho TB.2)

Phuoc (2026-12-01) muốn tự dàn vị trí các thành phần trên màn LED, tham khảo OBS, và đã chọn phương án A (`plans/giai-doan-1b/README.md` mục 10). Màn LED của hội trường là 4K (3840 × 2160). Mẫu này là cơ sở để viết đặc tả TB.2.

- `looks.html`: cửa sổ riêng **Cảnh đầu ra**. Bên trái là danh sách bố cục, gồm 4 bố cục dựng sẵn có khoá và các bố cục của Hội Thánh, cùng danh sách thành phần theo thứ tự trên dưới, có nút ẩn hiện và khoá chỗ. Ở giữa là khung vẽ đúng tỉ lệ đầu ra, có thước đo theo điểm ảnh thật và vùng an toàn 3%. Bên phải là ô X, Y, Rộng, Cao theo điểm ảnh, nút căn, cách nội dung lấp vùng, phần Kiểm tra bố cục và khung vẽ.
- `look-strip-compact.html`: so sánh cách thu gọn ô Cảnh ở dải màn hình (20/12): bản cũ lưới ba cột 290 và ba phương án; Phuoc chọn B lưới hai cột ô ngang 260 (2026-12-20).
- Kéo thả chạy thật trong mẫu: kéo để dời, kéo tay nắm để đổi cỡ (giữ ⇧ để giữ tỉ lệ), hút vào mép, tâm, vùng an toàn và mép vùng khác với ngưỡng 1%; giữ ⌘ để tắt hút tạm; phím mũi tên dời 1 điểm ảnh, thêm ⇧ để dời 10.
- **Sửa mà hội chúng không thấy:** mọi chỉnh sửa nằm trên bản nháp. Thanh trên cùng ghi "Trên màn: …" (đèn cam) và "Bản nháp · n thay đổi". Bấm "Áp dụng lên màn" (⌘↵) thì hoà tan sang bố cục mới, và có Hoàn tác trong 4 giây.
- Mỗi vùng hiện **nội dung thật**: hình Zoom, chữ Kinh Thánh co vào vùng kèm hệ số ("co 0,60×"), phụ đề theo kiểu của đầu ra. "Chỉ khung" ẩn nội dung để dễ canh.
- Phần Kiểm tra cảnh báo (vàng chanh) khi phụ đề đè lên ô chữ của trang chiếu, và có nút sửa một lần bấm. Vùng sát mép màn chỉ được báo trung tính, vì được phép.
- Cửa sổ phát có bố cục riêng. Vùng Nguồn Zoom ở đó luôn trống để không gửi ngược hình Zoom vào Zoom.
- `settings-outputs.html` thêm mục "Cảnh đầu ra": menu chọn bố cục cho màn LED và cho Cửa sổ phát, ô Khung vẽ (rộng × cao), nút mở trình soạn. Đây là điều khiển tạm của TB.1. Màn LED đổi sang 3840 × 2160.
- Trạng thái mẫu: Bố cục dựng sẵn (chỉ xem, nút Nhân bản), Phụ đề đè chữ, Đã áp dụng, Dải LED dài (3840 × 1152), Cửa sổ phát.
- **TB.4 Vùng xem chính** (`plans/giai-doan-1b/TB.4-vung-xem-chinh.md` mục 4, 5): khung vẽ trong `looks.html` hiện cả khung đầu ra, dải 1/6 dưới cùng là "Phần khuất · 0,5 m" kẻ sọc mờ (cửa sổ phát không có). Nền tràn xuống dải sọc; mảng màu dải dưới có công tắc "Tràn xuống phần khuất" ở bảng vùng (chỉ nền, mảng màu, ảnh, nguồn vào). Bảng cảnh có "Dùng cả phần khuất" và cảnh báo "Chữ có thể bị che ở phần khuất". Trạng thái mẫu: Mảng màu tràn phần khuất, Dùng cả phần khuất. `settings-outputs.html` có mục "Phần khuất của màn" (Chiều cao màn, Phần khuất phía dưới, đơn vị mét, dấu phẩy). `live.html`: vạch nét đứt ở ô xem trước, bật tắt bằng chuột phải ("Hiện vạch phần khuất"; trạng thái "Xem trước: chuột phải, vạch phần khuất").

| Câu hỏi cho bạn | Đề xuất | Ưu | Khuyết |
| --- | --- | --- | --- |
| Trình soạn đặt ở đâu | **Cửa sổ riêng** (mẫu này), mở từ Cài đặt, Đầu ra và từ ⌘K | Khung vẽ đủ lớn để canh 4K; mở song song với màn Trực tiếp trên màn điều khiển | Thêm một cửa sổ phải quản lý |
| | Thẻ trong Cài đặt, Đầu ra | Gọn, ít cửa sổ | Cửa sổ Cài đặt rộng 780 px, khung vẽ chỉ còn khoảng 600 px, khó kéo chính xác |
| Chữ trang chiếu trong cột hẹp | Co đều (hệ số như mẫu), chữ dựng lại ở cỡ thật | Đúng thiết kế của mẫu trình bày, không vỡ dòng | Cột 30% màn 4K cho hệ số 0,6, chữ nhỏ; mẫu trình bày riêng cho cột là việc sau |

Điểm lệch: thước, tay nắm, đường hút dùng lại kiểu của màn Soạn thảo. Màn hình nhắc chưa có bố cục ở bản này (TB.1), nên nút của nó bị tắt kèm chú giải. Độ mờ của vùng hiện nhưng bị tắt ("Có ở bản sau"). Không có cắt vùng và xoay (TB.1 mục "Không làm").

## T1.17 Khung Media song song khung Trang chiếu, dải lớp (mẫu, PR 1)

Đặc tả `plans/giai-doan-1b/T1.17-khung-media-song-song.md` (mục 1a ba lớp) và ô Âm thanh của `T1.18-lop-am-thanh.md`. Mở `live.html`; thêm `?layout=a` hoặc `?layout=b` để ép bố trí; các trạng thái "Media: …" ở thanh mẫu.

### Bố cục vùng giữa

- **Dải lớp** ngay dưới thanh công cụ: Lớp phủ, Trang chiếu, Nền xếp đúng thứ tự trên dưới của hình ra (trái là trên cùng; hình ba vạch cạnh tên cho biết vị trí trong chồng hình), rồi một vạch, rồi Âm thanh. Mỗi ô: thứ đang lên màn, đèn thở khi có nội dung, nút xoá kèm phím (`F6`, `F2`, `F3`, `F4`). Video và nhạc có thanh tiến độ mảnh ở đáy ô. Ô Nền có nút ghim: sáng là đang ghim, bấm (hoặc `⇧F3`) để nền trở về theo trang. Ô Âm thanh có tạm dừng (`⌥Space`), lặp, và "Kế tiếp" của hàng chờ.
- **A, hai khung cạnh nhau** (mặc định khi cửa sổ từ 1512): Trang chiếu trái, Media phải, vạch chia kéo được. Ở cửa sổ hẹp hơn 1500, cột Đầu ra thu còn 232 px (xem trước đầu ra, màn hình nhắc, giờ); khối Luồng tín hiệu ẩn vì dải lớp đã làm đúng việc đó.
- **B, Trang chiếu trên, dải Media dưới** (mặc định dưới 1512): dải Media một hàng cuộn ngang, bộ lọc mặc định "Hay dùng".
- Nút đổi bố trí và nút ẩn khung (`⌥⌘M`) ở đầu khung Media; Hệ thống nhớ bố trí theo từng cỡ cửa sổ. Ẩn khung thì thẻ Media trở lại Thư viện ở cột trái.

### Khung Media

- **Công tắc đích "Nền | Lớp phủ"** (`B`, `O` khi khung Media nhận phím). Bật Lớp phủ thì có dải nhắc màu cam nhạt; sau một lần lên Lớp phủ công tắc tự về Nền. `⇧` bấm là lên lớp còn lại.
- **Hàng Hay dùng** `⌃1` đến `⌃8`: media của chương trình hôm nay rồi mục gắn sao. Mỗi ô nhớ lớp đích của nó (ô ghi "Phủ" luôn lên Lớp phủ, ô âm thanh luôn lên lớp Âm thanh), không phụ thuộc công tắc. Nguồn Zoom và Máy quay giữa là thẻ trong khung này (bộ lọc "Nguồn vào").
- **Thẻ media:** "Trên nền", "Trên lớp phủ", "Đang phát" là nhãn cam như "Trên màn" của thẻ trang; video có thanh thời gian và "còn 1:42"; rê chuột hiện nút lặp và tắt tiếng; tệp thiếu bị gạch và có nhãn "Thiếu tệp", bấm vào thì màn không đổi.
- **`⌥` bấm:** ô Xem trước ghép đúng chữ của trang đang chiếu trên media đó (kiểm chữ có dễ đọc không), có "Lên Nền ↩" và "Lên Lớp phủ ⇧↩". `⌥` bấm tệp âm thanh thì xếp vào hàng chờ (T1.18).
- **Kéo thả:** thả thẻ Nền lên thẻ trang là đặt nền riêng của trang đó, giữ `⌥` là hành động ghim nền; thẻ Lớp phủ, Âm thanh, Cảnh thành hành động của trang; lưu ngay hay giữ ở bản nháp theo T1.29 mục 4.2; thả lên ô Nền hoặc Lớp phủ của dải lớp là lên lớp đó. Khi đang kéo, hai ô này có viền đứt.
- **Nền ghim hiện trên hình thu nhỏ** của mọi thẻ trang; trang có nền riêng có góc nhỏ biểu tượng ảnh (mờ đi khi nền ghim đang thay nó).
- **Phím:** `Tab` chuyển khung nhận phím (vạch cam ở đầu khung). Trong khung Media, mũi tên chỉ dời ô chọn, `↩` mới lên màn. `Space`, `PageDown`, `PageUp` luôn đổi trang dù khung nào nhận phím.
- Lớp phủ trên xem trước đầu ra nằm dưới phụ đề; khung tên diễn giả tự lùi lên khi phụ đề đang hiện.

### Co giãn bề rộng (Phuoc duyệt A 2026-12-02, "giao diện có thể co giãn bề rộng các khung")

- Ba vạch kéo được: giữa hai khung (A: mỗi khung tối thiểu 340, hút về 50%; B: chiều cao dải Media 190 đến 460, từ 340 hiện hai hàng), mép cột Chương trình (240 đến 400), mép cột Đầu ra (260 đến 440).
- Đang kéo thì vạch thành cam và có số đo nhỏ; bấm đúp về mặc định; nhớ theo bố trí và cỡ cửa sổ. Trạng thái mẫu "Media: đang kéo vạch chia", ảnh `live-media-co-gian-{a-1920,b-1280}-toi.png`.

### Đề xuất thêm so với đặc tả (làm theo khuyến nghị, Phuoc không phản đối)

| # | Đề xuất | Ưu | Khuyết |
| --- | --- | --- | --- |
| 1 | **Tệp có nền trong suốt (PNG) mặc định lên Lớp phủ**, thẻ có nhãn "Phủ"; `⇧` để lên Nền. Mẫu đang làm theo cách này | Khung tên, biểu trưng, "Xin tắt chuông" gần như luôn là lớp phủ: bớt một lần bật công tắc mỗi lần | Thêm một ngoại lệ cho quy tắc "công tắc quyết lớp"; nhãn "Phủ" phải luôn thấy |
| 2 | **Dải lớp thay khối Luồng tín hiệu khi cột phải hẹp** (đã làm ở A 1280) | Không lặp thông tin, nhường chỗ cho hai khung | Mất hình dây nối tới từng đầu ra ở cỡ đó |
| 3 | **Nền ghim tự nhả khi sang mục có nền riêng** (bài giảng, thông báo, video), kèm thông báo "Ghim lại" một lần bấm. Chưa dựng trong mẫu | Không lỡ để nền sóng biển đè lên trang bài giảng | Khó đoán hơn "ghim tới khi bỏ"; cần quyết trước PR 2 lõi |

### Điểm lệch

- Đặc tả mục 3 điểm 9 ghi "`→` luôn là sang trang"; nhưng cũng ghi "trong khung Media mũi tên chỉ dời ô chọn". Mẫu chọn: khi khung Media nhận phím thì mũi tên dời ô chọn, còn `Space`, `PageDown` vẫn sang trang.
- Thêm vào `ui.css`: `.layerbar`, `.lcell`, `.lvl`, `.mcard*`, `.art-*` (hình thu nhỏ vẽ bằng CSS, là hình ra nên không tính là màu giao diện), `.ov-*` (lớp phủ trên hình ra), `.slide-card__bg`, `.slide-card__drop`, `.peek`, `.drag-ghost`. Thêm biểu tượng `pin`, `star`, `mute`, `cols`, `rows`, `fade`, `people`. Không thêm màu, cỡ chữ hay bo góc mới.
- Lưới trang tính số cột theo bề rộng khung (container query) thay vì theo cửa sổ, nên ảnh `live-*.png` cũ được chụp lại.
- Tên diễn giả, biểu trưng Mùa Vọng, tên tệp media là dữ liệu mẫu.

Ảnh: `live-media-{a,b}-{1280,1512,1920}-toi.png` và các trạng thái `live-media-*-toi.png`.

## T1.14 Cửa sổ Soạn thảo riêng và bản nháp (mẫu, PR 1)

Đặc tả `plans/giai-doan-1b/T1.14-cua-so-soan-thao.md`. Mở `editor.html` rồi chọn các trạng thái "Cửa sổ riêng" ở thanh mẫu.

- **Cửa sổ Soạn thảo** (`editor.html?state=win`): cùng bố cục trình soạn, bỏ nút Trực tiếp/Soạn thảo, thanh công cụ mang tên bài và chữ "Cửa sổ Soạn thảo". Lên màn trong cửa sổ là `⇧⌘↩`.
- **Dải nháp** cao 36 px dưới thanh công cụ, ba trạng thái: đang lên màn chưa sửa (`win`); có bản nháp kèm "Bỏ nháp" và "Áp dụng ⌘↩" (`win-draft`, `win-restored` thêm dòng khôi phục lúc 9:41); bài vừa được sửa ở nơi khác kèm "Lấy bản mới" và "Giữ bản nháp của tôi" (`win-conflict`).
- Có bản nháp thì "Áp dụng" là nút chính duy nhất; "Lên màn" thành nút thường (áp dụng rồi mới lên màn). Khung vẽ có nhãn viền đứt "Bản nháp" ở góc trên phải.
- Hộp "Bỏ 3 thay đổi chưa lên màn?" (nút mặc định Giữ lại) và hộp đóng cửa sổ ba nút (mặc định Giữ bản nháp).
- Cửa sổ hẹp dưới 1100 px (nhỏ nhất 960×600): bảng thuộc tính thu thành nút ở góc phải thanh công cụ, bấm thì mở ngăn (`win-drawer`); nút thêm phần tử chỉ còn biểu tượng.
- `live.html`: nút Soạn ở lưới trang thành biểu tượng tách cửa sổ, chú giải "Soạn ở cửa sổ riêng ⌘E"; trạng thái `editing` hiện chấm nhỏ cạnh tên bài đang mở ở cửa sổ riêng và nhãn viền đứt "Có bản nháp" (chương trình và thư viện).
- Cài đặt, thẻ Trực tiếp: dòng "Sửa bài đang lên màn" (Áp dụng thủ công, Cập nhật ngay từng thay đổi), xem ở cuối `components.html`.

**Bổ sung 2026-12-15 (kế hoạch `plans/giai-doan-1b/TB.2-T1.14-phan-con-lai.md`, Q1: Phuoc chọn "Nháp mặc định, giữ nút Live"):** công tắc **Live** (Phuoc xin 2026-12-03, đang ở thanh công cụ của app) chuyển vào dải nháp, chỉ hiện khi bài đang lên màn. Live tắt là mặc định: sửa vào bản nháp, "Áp dụng" mới lên màn. Live bật (`editor.html?state=win-live`): dải có vạch cam bên trái, chữ "Live bật: mỗi thay đổi lên màn ngay, hội chúng thấy chữ đang gõ.", không có Bỏ nháp, Áp dụng; bật Live khi đang có nháp là áp dụng nháp rồi lên màn ngay. Ảnh `editor-live-bat-*-toi.png`, chụp lại `editor-ban-nhap-*`, `editor-cua-so-rieng-*`. **Phuoc duyệt như mẫu 2026-12-16** (cả mục T1.14 này, kể cả mẫu #45).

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

Theo `plans/giai-doan-1b/TZ.3-nguon-zoom.md`. `zoom-source.html`: hộp chọn cửa sổ Zoom, khung cắt (bốn cạnh kéo được, "Bỏ thanh trên và dưới của Zoom" đặt sẵn 8% trên, 10% dưới, khoá 16:9), xin quyền Ghi màn hình, quyền bị từ chối, Zoom chưa mở. Ảnh `zoom-source-{chon,cat,quyen,tu-choi,chua-mo}-1280-toi.png` chụp bằng Chrome không giao diện trên Mac. Nút lớp "Nguồn Zoom" trong Luồng tín hiệu theo mẫu `live.html` của T1.17 (Nguồn Zoom là một mục trong khung Media, trạng thái "Media: Nguồn Zoom trên nền").

## T1.20 Sắp xếp lại màn Trực tiếp (mẫu, PR 1)

Theo `plans/giai-doan-1b/T1.20-sap-xep-man-truc-tiep.md`. `live.html?bt=b` (Tường màn hình, **Phuoc chọn 2026-12-03**; `&focus=lib` xem lúc Thư viện mở rộng), `?bt=a` (Cột phát), `?bt=c` (Ngăn dưới): `bo-tri.js` xếp lại các khối sẵn có của mẫu, `bo-tri.css` chỉ dùng biến ở `tokens.css`. Không có `?bt` thì mẫu như cũ. Ảnh: `screenshots/live-bo-tri-*`.
Mẫu `?bt=b` còn có: khung LED lớn nhất dải, hai khung nhỏ Màn hình nhắc và Zoom (Nhận về, Gửi đi), cột trái bấm đâu cao đó, cột Danh sách phát trong khung Media (T1.21, `plans/giai-doan-1b/T1.21-danh-sach-phat-media.md`).

## TZ.4 Nguồn bắt hình (mẫu, Phuoc duyệt như mẫu 2026-12-10)

Theo `plans/giai-doan-1b/TZ.4-nguon-bat-hinh-chung.md` mục 4. Tệp `input-sources.html`; ảnh `input-sources-*-toi.png`.

- **Khung Media, bộ lọc Nguồn vào** (bộ lọc đã có ở T1.17): mỗi nguồn một thẻ `.mcard` như ảnh, video; thêm dòng trạng thái dưới tên (đèn cam đất thở: đang lên màn; xanh lá: sẵn sàng; vàng chanh: chờ cửa sổ, mất hình, chưa được phép, hết lượt). Góc dưới trái thẻ ghi tần số ("30 k/g"); nguồn cả màn hình có nhãn vàng chanh "Cả màn". Hình thu nhỏ sống 5 khung mỗi giây chỉ khi bộ lọc này đang mở.
- **Thêm nguồn**: thẻ viền đứt cuối lưới; bấm ra thực đơn ba loại (một cửa sổ, mọi cửa sổ của một ứng dụng, cả màn hình), mỗi loại mở bảng chọn của macOS (`SCContentSharingPicker`), rồi tới hộp **Thiết lập nguồn**: tên, khung cắt (dùng lại khung cắt của Nguồn Zoom), tần số 15/30/60, con trỏ chuột, cỡ hình ra. Cả màn hình có khung cảnh báo "Mọi thứ trên màn này sẽ lên màn chiếu".
- **Sự cố của cả nhóm** (chưa có quyền Ghi màn hình, dùng hết 2 nguồn): một dòng ngay dưới đầu khung, biểu tượng vàng chanh, không dùng hồng Tập dượt. Mất cửa sổ: thẻ vẫn ghi đang lên màn, vạch vàng chanh đếm 5 giây giữ khung cuối.
- Chuột phải thẻ: Lên Nền, Lên Lớp phủ, Thiết lập, Đổi cửa sổ, Ghim vào Bảng bấm nhanh, Xoá nguồn (hỏi xác nhận nêu tên).
- Không thêm màu, cỡ chữ, bo góc mới; ba hình giả (`art-web`, `art-key`, `art-desk`) chỉ là hình ra.

## TA.1 Gợi ý câu Kinh Thánh (mẫu, PR 2, chờ Phuoc duyệt)

Theo `plans/giai-doan-1b/TA.1-goi-y-cau-kinh-thanh.md` mục 5. Tệp `live.html`, trạng thái `sg-strip`, `sg-preview`, `sg-dot`, `sg-listen`, `sg-panel`; ảnh `live-goi-y-cau-*-toi.png`.

- **A (khuyến nghị):** dải "Gợi ý câu" ngay dưới ô địa chỉ của tab Kinh Thánh, mới nhất trên cùng, tối đa 4 thẻ. Mỗi thẻ: địa chỉ, cách nghe được, tuổi, vài chữ đầu của câu theo bản dịch mặc định, nút "Bỏ". Thẻ "Chưa chắc" (lời đọc nguyên văn mức `likely`) có vạch trái nét đứt và chữ nhạt hơn. Đang ở tab khác thì nhãn "Kinh Thánh" có một chấm cam. Màn thấp (≤ 900 điểm) dải chỉ cao khoảng hai thẻ, cuộn được, để danh sách câu vẫn thấy.
- **B:** cùng thẻ đó nằm trong khối Phiên dịch ở cột phải, dưới lời gốc.
- **Thao tác (Phuoc chọn 2026-12-10):** bấm thẻ là mở câu trong tab Kinh Thánh để xem trước, màn LED không đổi, dòng nhắc "Xem trước, LED chưa đổi · ↩ Lên màn"; `↩` hoặc bấm đúp là lên màn và thẻ mất; `⌥G` mở gợi ý mới nhất, bấm lần nữa để lên màn; "Bỏ" thì không gợi ý lại câu đó trong 10 phút. Không có hẹn giờ nào tự lên màn.
- **Chỉ nghe để gợi ý câu:** công tắc trong khối Phiên dịch khi phiên dịch Tắt; bật thì trạng thái ghi "Chỉ nghe để gợi ý", đèn gửi tiếng sáng, chú thích nói rõ tiếng vẫn được gửi đi để nhận dạng, không dịch, không có phụ đề.
- Lệch đặc tả: nhãn thẻ rút gọn cho vừa cột 288 điểm ("Nghe địa chỉ", "Nói tiếp", "Chưa chắc"); câu đầy đủ "Nghe được địa chỉ…", "Nghe đọc nguyên văn…" nằm ở chú giải khi rê chuột. Không thêm màu, cỡ chữ, bo góc mới.

## TZ.8 + TZ.12 Zoom trong app và Bảng Sân khấu (mẫu, Phuoc duyệt theo khuyến nghị 2026-12-10)

Theo `plans/giai-doan-1b/TZ.8-TZ.12-giao-som.md`. Tệp `zoom-stage.html`; ảnh `zoom-stage-*-toi.png`. Trang mẫu chỉ vẽ ô Zoom, khung Đầu ra chính và vùng giữa của bố trí B; các ô khác để mờ. Nhãn "Đợt 1", "Đợt 2" chỉ có trong mẫu.

- **Ô Zoom (đợt 1):** nút phòng ở đầu ô mở lớp nổi **Phòng Zoom**: phòng đã lưu (tên, số phòng 3-4-4, "mật khẩu đã cất", Vào hoặc Rời phòng), phòng tạm (dán cả lời mời, Hệ thống tự tách số phòng và mật khẩu, lưu với tên gợi nhớ), Lưới tối đa 16 hoặc 25 kèm đèn từng Cầu nối. Khung ô hiện Sân khấu thu nhỏ, bấm người là tiêu điểm, bấm lại về lưới; hàng bố cục; "Trên LED F5". Trạng thái chưa thiết lập, chưa vào, đang vào, chờ quyền hiện ngay trong khung. Rời phòng lúc Sân khấu đang trên LED thì hỏi một lần.
- **Bảng Sân khấu (đợt 2, `⌥S`, ở vùng giữa):** bốn bố cục (phím `1` đến `4`), Tự theo người nói, Ẩn người tắt camera, Khoá; khung Sân khấu lớn đúng như LED kèm vạch phần khuất 1/6 dưới, số thứ tự từng khung; bấm, chuột phải, kéo đổi chỗ, `←` `→` lướt trang; cột Người dự (trên sân khấu, đang ẩn, mới vào chờ mở khoá) có nút tiêu điểm và ẩn; hàng Bố cục đã lưu `⌥1` đến `⌥9`.
- Khung Sân khấu ở ô Zoom, Bảng và Đầu ra chính dựng bằng cùng một hàm (xem trước = LED). Bấm thật được trong mẫu: đổi bố cục, bấm người, ẩn hiện, kéo, lướt trang, F5; chuyển động CSS 0,45 giây chỉ để cảm nhịp.
- Không thêm màu, cỡ chữ, bo góc mới. Người nói: phóng 104%, viền trắng mảnh, ô khác sáng 82% (mục 3.3b).

## TA.2 Trợ lý soạn (mẫu, PR 2, chờ Phuoc duyệt)

Theo `plans/giai-doan-1b/TA.2-tro-ly-soan.md` mục 5 và yêu cầu Phuoc 2026-12-10 ("Trình soạn AI để tự chia dòng, ngắt câu và tự đưa về song song Anh Việt. Khung soạn lời to dễ thao tác"). Tệp `compose-assistant.html`; ảnh `tro-ly-soan-*-toi.png`.

- **Cửa sổ lớn riêng**, không phải hộp thoại nhỏ. Trái: lời gốc, chữ 15 điểm, hai ô "Tiếng Việt, lời chính" và "Tiếng Anh, lời dịch" (hoặc một ô dán lẫn hai thứ tiếng). Phải: bản nháp, mỗi trang vẽ như màn LED (lời Việt đậm ở trên, lời Anh nhạt ở dưới, vạch đứt phần khuất 1/6 dưới), nhóm theo Câu, Điệp khúc, Kết.
- **Luật chạy ngay khi dán**, miễn phí; trang cần xem lại có viền vàng chanh và lý do ("Tiếng Anh ngắt khác chỗ", "Dòng quá dài").
- **Nút "Sắp song ngữ bằng AI"** (Phuoc chọn 2026-12-10: bấm tay, Claude Sonnet 5.5, khoảng 500 đồng một lần): AI ngắt câu theo ý và ghép từng cặp Việt, Anh; không đổi chữ của lời. Đang chạy có nút Dừng; xong thì báo số trang AI đã sửa, có "Về bản theo luật"; lỗi mạng thì giữ bản theo luật, không tốn tiền.
- **Sửa một trang**: bấm trang, ô sửa hai cột Việt, Anh ở dưới, có Tách trang, Gộp với trang sau.
- **Chương trình**: tab thứ hai, dán tin nhắn chương trình; mỗi mục có chấm Đã khớp, Chưa chắc (mở danh sách ứng viên), Chưa khớp.
- Bài hát và chương trình chưa đổi cho tới khi bấm Áp dụng (`⌘↩`). Không thêm màu, cỡ chữ, bo góc mới.

## T1.23 Ngăn media theo lớp (mẫu, Phuoc duyệt phương án A 2026-12-11)

Theo `plans/giai-doan-1b/T1.23-ngan-media-theo-lop.md` và yêu cầu Phuoc 2026-12-11 ("phân loại ra Nền, Clip, Lớp phủ riêng luôn, mỗi Media chỉ thuộc 1 trong 3 loại thôi"). Tệp `media-roles.html`; ảnh `media-ngan-*-toi.png`. Chỉ vẽ khung Media, khung Trang chiếu bên trái giữ nguyên.

- **Một hàng đầu khung:** bốn ngăn Nền B, Clip C, Lớp phủ O, Âm thanh A (biểu tượng tầng như dải lớp, chấm cam khi lớp đang có trên màn), Tìm mọi ngăn, Nhập, Ẩn. Bỏ công tắc "Bấm để lên" và bộ lọc Ảnh / Video / Nguồn vào.
- **Bảng bấm nhanh** thành dải 9 ô gọn chung cho mọi ngăn, ô có biểu tượng lớp.
- **Ngăn Nền** có Nguồn vào ở đầu; **ngăn Lớp phủ** vẽ nền ô cờ; thẻ video có nhãn Khi phát hết.
- Chuyển ngăn bằng chuột phải › Chuyển sang, hoặc kéo thẻ lên tên ngăn; thả tệp khi mở ngăn nào thì vào ngăn đó.
- Không thêm màu, cỡ chữ, bo góc mới.

## Chặng 1c: dòng chảy buổi nhóm (mẫu, chờ Phuoc duyệt)

Một lần duyệt cho năm giao diện, theo thứ tự Phuoc đồng ý 2026-12-08. Tệp `service-flow.html` (`?state=lock|check|templates|actions|timers` mở từng phần); ảnh `screenshots/dong-chay-*-1920-toi.png`.

| Phần | Đặc tả | Nơi đặt |
| --- | --- | --- |
| Khoá khi đang nhóm | `plans/giai-doan-1c/TD.2-khoa-khi-dang-nhom.md` | Nút trên thanh công cụ cạnh Tập dượt, Đóng băng (`⌘L`); dải nhắc tới giờ nhóm; dòng giải thích khi bị chặn; menu mục mờ đi |
| Kiểm tra trước buổi nhóm | `plans/giai-doan-1c/TD.8-kiem-tra-truoc-buoi-nhom.md` | Nút đầu khung Chương trình (`⌥⌘P`), đèn cạnh tên; tấm kết quả ba mức Chặn, Nên sửa, Biết thôi |
| Chương trình mẫu | `plans/giai-doan-1c/TD.1-chuong-trinh-mau.md` | Nút + khung Chương trình: Chương trình trống, mẫu dựng sẵn, mẫu của bạn; hộp "Lưu thành mẫu…" |
| Hành động theo trang | `plans/giai-doan-1c/TD.4-hanh-dong-theo-trang.md` | Dấu số hành động và vòng đếm trên thẻ; khối Tự chạy ở cột phải (`⌘.` tạm dừng); mục Hành động trong Soạn thảo |
| Đồng hồ và chữ động | `plans/giai-doan-1c/TD.5-chu-dong-va-bo-dong-ho.md` | Khối Đồng hồ bốn khe ở cột phải; "Chèn giá trị" trong Soạn thảo, thẻ hiện như viên thuốc |
| Thao tác nhanh (TD.4 PR 2b, thêm và Phuoc duyệt như mẫu 2026-12-15) | `plans/giai-doan-1c/TD.4-hanh-dong-theo-trang.md` | Hộp thoại riêng (⌥⌘M, ⌘K, chuột phải ô trên Bảng bấm nhanh): danh sách bên trái, tên và các bước bên phải (dời lên xuống, xoá), Thêm bước dùng chung danh sách với Hành động theo trang trừ lệnh sang trang và chạy Thao tác nhanh; Chạy thử, ghim, xoá vào thùng rác; khi Khoá chỉ xem và chạy. `?state=macros` |

Không thêm màu, cỡ chữ, bo góc mới. Đang khoá nhuộm tím khoá `--lock` (đèn, chữ, nền nhạt như Freeze; Phuoc 2026-12-31, `mau-nut-khoa`), không cam đất (cam đất chỉ nghĩa "đang lên màn"). Bốn điểm cần quyết ở cuối trang mẫu, mỗi điểm có khuyến nghị.

## T1.24 Tua clip khi đang chiếu (mẫu)

Theo `plans/giai-doan-1b/T1.24-tua-clip.md` và yêu cầu Phuoc 2026-12-15 ("Chức năng tua clip khi đang chiếu"). Tệp `clip-seek.html`; ảnh `screenshots/clip-seek-*-1920-toi.png` (cắt 1920 × 560, chỉ dải màn hình phía trên, các khối không đổi để mờ). Ba phương án chỗ đặt: A tua trên dòng lớp, B dải tua dưới khung Đầu ra chính (khuyến nghị), C ô tua bật lên; trạng thái của B: rê chuột (hình điểm tới), đang kéo (LED chưa đổi), vừa bấm L ba lần, dừng để chuẩn bị điểm, hai lớp video, chưa tua được, không có clip. Không thêm màu, cỡ chữ, bo góc mới.

## T1.25 Lớp đang lên màn, Bảng bấm nhanh, Thư viện, nút Live (mẫu `live-glance.html`)

Theo `plans/giai-doan-1b/T1.25-lop-bam-nhanh-thu-vien.md` (Phuoc 2026-12-15). Vẽ cả màn Trực tiếp; khối mờ là phần không đổi. Trạng thái: A hàng có hình, Live tắt, Clip tạm dừng, B ô bàn trộn, không màu lớp, Bảng bấm nhanh cỡ Vừa, Tìm mọi thứ. Ảnh `glance-*.png`. Thêm năm biến `--ly-*` (nhãn lớp, dùng lại màu đoạn) ngay trong tệp mẫu; chỉ chuyển vào `tokens.css` và `docs/ui-rules.md` khi Phuoc duyệt. Chưa duyệt.

## Giai đoạn 5 M1: remote web và phím tắt gán được (Phuoc duyệt như mẫu 2026-12-16)

Theo `plans/giai-doan-5/remote-web-va-phim-gan.md`, làm theo khuyến nghị của 4 câu hỏi (hai quyền; Wi-Fi riêng của ban kỹ thuật; mọi phím Trực tiếp sửa được, phím menu cố định; bảng phím lưu theo máy).

| Màn | Tệp | Trạng thái (thanh duyệt mẫu) | Ảnh |
| --- | --- | --- | --- |
| Trang điều khiển trên điện thoại, máy tính bảng | `remote-web.html` (390, 820, 1280) | Ghép, mã sai, Chỉ sang trang, thẻ Chương trình, Bấm nhanh, Lớp, mất kết nối, đang Khoá, bị gỡ | `remote-web-*.png` |
| Cài đặt › Từ xa | `settings-remote.html` | Đang tắt, hộp Ghép thiết bị (QR + mã 6 số đổi sau 2 phút), vừa ghép, hỏi trước khi gỡ, chưa ghép, cổng bận, không có mạng | `settings-remote-*.png` |
| Cài đặt › Phím tắt | `settings-shortcuts.html` | Đang ghi phím, trùng (hỏi chuyển), phím macOS, phím menu, phím sinh chữ, đè Bảng Sân khấu, gỡ phím bấm chuyển trang, đích không còn, tìm, trả mặc định có Hoàn tác | `settings-shortcuts-*.png` |

- **Điện thoại:** trên cùng là trang đang lên màn (khung viền cam đất, nhãn đoạn, số trang) và dòng "Kế". Dưới cùng cố định hai nút Trước (1/3) và Trang kế (2/3), cao 88 px. Giữa là bốn thẻ Trang, Chương trình, Bấm nhanh, Lớp; mọi vùng chạm từ 48 px. Từ 700 px chia hai cột: trái trang đang lên và hai nút lớn, phải các thẻ.
- **Quyền "Chỉ sang trang":** ẩn các thẻ; nút Trang kế chiếm nửa dưới màn, nút Trước là dải ngang phía trên nó.
- **Mất kết nối:** khung vàng chanh, mọi nút mờ, không dồn lệnh. **Đang Khoá:** vẫn sang trang, chọn trang được; đổi mục, bấm nhanh, xoá lớp mờ. **Bị gỡ:** về màn ghép.
- **Phím tắt:** mỗi việc một dòng, phím là các ô phím bấm vào để đổi, "+" gán thêm, nút trả mặc định từng dòng. Phím bạn gán viền cam nhạt. Báo trùng hiện ngay dưới dòng: vàng chanh là hỏi (trùng, đè Bảng Sân khấu, gỡ phím bấm chuyển trang), đỏ là từ chối (phím macOS, phím menu). Thao tác nhanh đã xoá thì dòng mờ, phím không làm gì.
- Không thêm màu, cỡ chữ, bo góc mới; thêm tab "Từ xa" và "Phím tắt" vào thanh tab Cài đặt (rộng 84 px để đủ 7 tab).

## TV.0m Camera, ghi hình, "Chữ dàn theo vùng" (mẫu, Phuoc duyệt như mẫu 2026-12-16: giữ màu `--rec` và bấm nút Ghi mở bảng chi tiết)

Theo `plans/giai-doan-3/README.md` mục 4 và đặc tả TV.1 mục 4, TV.2 mục 3, TG.1 mục 4, TK.1 mục 5. Ảnh ở `screenshots/` (1280, 1512, 1920, giao diện tối).

| Màn | Tệp, trạng thái | Ảnh |
| --- | --- | --- |
| Camera trong khung Media › Nguồn vào: nhóm "Camera" riêng (ngân sách 2 camera, không tính vào 2 nguồn bắt hình), dấu "Chính", định dạng trên thẻ, chưa cắm, chưa được phép, bị ứng dụng khác dùng, chuột phải | `input-sources.html` `cam-unplugged`, `cam-denied`, `cam-busy`, `cam-menu` | `input-sources-camera-*.png`, `input-sources-*.png` |
| Hộp Thêm camera: danh sách thiết bị có hình sống (chỉ khi hộp mở), đặt tên, định dạng (chỉ từ 24 khung, dòng "Tự chọn"), lật gương, Camera chính; camera ảo của Hệ thống không có trong danh sách | `input-sources.html` `cam-setup` | `input-sources-camera-them-*.png` |
| Nút Ghi trên thanh công cụ, bốn trạng thái và bảng chi tiết khi bấm | `recording.html` `ready`, `rec`, `warn`, `warn-audio`, `error` | `recording-*.png` |
| Hỏi lại khi dừng, khi thoát; dải báo sau khi sập | `recording.html` `stop`, `quit`, `crash` | `recording-hoi-*.png`, `recording-sau-khi-sap-*.png` |
| Cài đặt › Ghi hình (tab mới giữa Âm thanh và Thư viện) | `recording.html` `settings`, `settings-own` (tiếng riêng, ổ mạng) | `settings-recording-*.png` |
| Cài đặt › Âm thanh: dòng "Kênh" cho tiếng clip và nhạc (TK.1), loa chỉ 2 kênh | `recording.html` `audio`, `audio-2ch` | `settings-audio-*.png` |
| Cảnh đầu ra: vùng "Camera chính" luôn hiện, "Thêm vùng › Nguồn vào", công tắc "Chữ dàn theo vùng", hai bố cục dựng sẵn "Camera, chữ dải dưới", "Chỉ camera", máy chưa có camera | `looks.html` `cam-send`, `cam-add`, `cam-none` | `looks-camera-*.png` |

### Điểm lệch và điều cần bạn quyết

1. **Màu mới `--rec` (#FF5A52, đỏ ghi)** chỉ cho chấm "đang ghi" và viền nút Ghi. Không dùng `--danger` vì đó là nghĩa "xoá"; không dùng cam đất vì đó là "đang lên màn". Cảnh báo khi đang ghi dùng vàng chanh như mọi cảnh báo thiết bị; lỗi đã dừng dùng `--danger` (chữ, viền).
2. **Bấm nút Ghi mở bảng chi tiết, không ghi ngay** (khuyến nghị). Ưu: không lỡ tay, thấy trước ghi gì, ở đâu, còn bao nhiêu giờ. Khuyết: bắt đầu ghi mất hai lần bấm; người cần một chạm gán phím cho "Bắt đầu / Dừng ghi hình" ở Phím tắt hoặc bấm trên remote web. Cách khác: bấm là ghi ngay (một chạm, dễ ghi nhầm hay ghi khi ổ sắp đầy mà không biết).
3. **Biểu tượng Nguồn Zoom trong Cảnh đầu ra đổi từ máy quay sang người** (giống khung Media) để máy quay chỉ còn nghĩa camera thật.
4. Biểu tượng mới trong `ui.js`: `rec`, `drive`, `flip`. Không thêm cỡ chữ, bo góc mới.
5. Tên, số trong mẫu là ví dụ (Sony FX30, Elgato Cam Link 4K, ổ Samsung T7, dung lượng ước theo TG.1: H.264 khoảng 5,5 GB mỗi giờ, HEVC khoảng 3,7 GB).

## M-N LED nâng cao và điều khiển ngoài (mẫu gom) · Phuoc duyệt 2026-12-17

Theo `plans/giai-doan-2/README-led-nang-cao-dieu-khien-ngoai.md` và đặc tả N7 mục 6, N3 mục 7, N11 mục 5, N8 mục 6. Ảnh ở `screenshots/` (1280, 1512, 1920, giao diện tối).

| Màn | Tệp, trạng thái | Ảnh |
| --- | --- | --- |
| Phím tắt: gán nút MIDI hay lệnh OSC cho từng việc ("Gán nút" hiện khi rê dòng), chờ nhấn nút, gán xong, trùng nút, bàn của nút đang vắng | `settings-shortcuts.html` `midi-listen`, `midi-assigned`, `midi-dup`, `midi-away` | `settings-shortcuts-cho-nut-*.png`, `-da-gan-nut`, `-trung-nut`, `-nut-vang` |
| Cài đặt › Thiết bị (tab mới): bàn MIDI đang cắm, Nhận lệnh OSC (cổng 9300, chỉ nhận từ), Bộ điều khiển (Stream Deck qua Companion, mã hiện một lần), Thiết bị ngoài (PJLink, OSC, Gửi thử) | `settings-control-devices.html` `token`, `add`, `test-ok`, `test-fail`, `midi-away`, `osc-off`, `port`, `empty` | `settings-control-devices*.png` |
| Hành động "Gửi lệnh ra thiết bị": menu, hộp máy chiếu (Bật, Tắt, Che hình, Bỏ che), hộp OSC (địa chỉ, tham số), dòng hỏng, cảnh báo khi gửi không được | `service-flow.html` `device-cmd` | `service-flow-lenh-thiet-bi-*.png` |
| Nền chuyển động trong ngăn Nền (dấu "∿ Chuyển động", "Dựng sẵn"), chuột phải, hộp sửa (kiểu, bộ màu, Tốc độ, Độ tối, Hạt mịn, Lấy màu theo Mẫu trình bày, Đứng yên trên hình gửi Zoom), đang lên LED, sửa nền dựng sẵn tạo bản sao, chữ khó đọc, tệp hỏng | `generated-backgrounds.html` `menu`, `edit`, `live`, `builtin`, `warn`, `broken` | `generated-backgrounds*.png` |
| Chỉnh hình nguồn trong hộp Thiết lập nguồn camera: 5 thanh trượt, Lấy trắng (ống hút), giữ So với gốc, Xoay 180°, Chép sang nguồn khác; ô Trễ tiếng, Đo trễ vẽ sẵn ở trạng thái chưa dùng | `input-sources.html` `adjust`, `adjust-pick`, `adjust-compare`, `adjust-copy` | `input-sources-chinh-hinh-*.png`, `-lay-trang`, `-so-voi-goc`, `-chep-sang` |
| Mốc trên clip: vạch mốc trên dải tua (chưa tới, đã chạy, hỏng), rê chuột, nút "+ Mốc", bảng Mốc của clip (có mốc, trống, mốc hỏng) | `clip-seek.html` `m-marks`, `m-hover`, `m-panel`, `m-empty`, `m-broken` | `clip-seek-moc*.png` |
| Ảnh thử (N6 PR 2): menu Đầu ra › Ảnh thử › [đầu ra] › Lưới, Dải màu, Viền khung, Toàn trắng, Tắt; nhãn đỏ "Ảnh thử" và nút Tắt trên ô xem trước; hỏi khi LED đang chiếu | `test-patterns.html` `on`, `confirm`, `kinds` | `test-patterns-*.png` |
| Kéo góc và mặt nạ: nút "Kéo góc…" trên dòng mỗi màn (chấm khi bật), bảng chỉnh (bốn tay nắm, che mép, ô che, mép mềm, Ảnh thử Lưới), đang kéo (toạ độ), góc sai vừa được sửa lại, hỏi khi màn đang chiếu | `settings-outputs.html` `warp`, `warp-drag`, `warp-repaired`, `warp-confirm` | `settings-outputs-keo-goc*.png` |

### Điểm lệch và điều cần bạn quyết

1. **Tab mới "Thiết bị"** trong Cài đặt (8 tab). Gom bàn MIDI, OSC, Stream Deck và thiết bị nhận lệnh vào một chỗ; gán nút cho từng việc vẫn ở tab Phím tắt để mọi cách bấm của một việc nằm chung một dòng.
2. **OSC chỉ nhận việc an toàn như remote** (sang trang, xoá lớp, Cảnh, Thao tác nhanh), không nhận Khoá hay đổi đầu ra, vì OSC không có mật khẩu. Stream Deck đi qua mã riêng (`/api/v1`) nên tính vào trần 8 thiết bị của tab Từ xa.
3. **Nền chuyển động không có thời lượng** trên thẻ (thay bằng chữ "lặp") và luôn lặp; mặc định đứng yên trên hình gửi Zoom vì Zoom nén hình chuyển động kém.
4. **Hình trong mẫu chỉ gợi ý**: nền chuyển động vẽ bằng canvas, chỉnh hình bằng bộ lọc CSS; app vẽ bằng Metal qua cùng bộ trộn.
5. Không thêm màu, cỡ chữ, bo góc, biểu tượng mới.
## T1.19 Khi phát hết (mẫu bổ sung, PR 2) · Phuoc duyệt 2026-12-17

Theo `plans/giai-doan-1b/T1.19-khi-phat-het.md` mục 6.1 và mục 5. Tệp mới `end-action.html`, dùng chung `tokens.css`, `ui.css`, `ui.js`; không thêm màu, cỡ chữ, bo góc, chỉ thêm bốn biểu tượng. Mẫu vẽ hai khối liên quan của màn Trực tiếp đúng theo mẫu đã duyệt: ô "Lớp đang lên màn" hai cỡ hàng (`layer-compact.html` phương án C) ở trái, khung Media ba ngăn (`media-roles.html`) kèm Bảng bấm nhanh ở phải. Câu hỏi cần chọn: `plans/giai-doan-1b/mau-t119-tb3-cau-hoi.md`.

| Điểm của mục 6.1 | Trạng thái trên thanh mẫu | Ảnh |
| --- | --- | --- |
| 1. Nút Khi phát hết trên thẻ video, bốn biểu tượng luôn hiện, bấm mở trình đơn, "tự chọn" | (mặc định), "Trình đơn Khi phát hết" | `end-action-*`, `end-action-trinh-don-*` |
| 2. "Phát tiếp…" mở ô chọn media trong trình đơn; thẻ có chuỗi có vạch nối và tên đích | "Phát tiếp: chọn đích", "Thẻ có chuỗi", "Đích đã mất" | `end-action-chon-dich-*`, `-chuoi-`, `-mat-dich-` |
| 3. Phím bật tắt Lặp (mẫu vẽ `⌥L`, vì `L` và `⇧L` đã là tua tới 10 và 30 giây của dải tua T1.24), chuột phải "Khi phát hết" | "Chuột phải thẻ, phím ⌥L" | `end-action-chuot-phai-1512-toi.png` |
| 4. Ô Nền, Clip, Lớp phủ: biểu tượng cạnh giờ còn lại, đổi ý tại chỗ, mười giây cuối, "Đã hết", "Phát lại" | "Dải lớp: mười giây cuối", "Dải lớp: đã hết", "Đổi ý tại chỗ", "Đã đổi ý: dừng sau vòng này" | `end-action-muoi-giay-cuoi-*`, `-da-het-*`, `-doi-y-*`, `-da-doi-y-` |
| 5. Bảng bấm nhanh: cùng biểu tượng, chuột phải, bấm lại ô đã hết là phát lại | "Bảng bấm nhanh" | `end-action-bam-nhanh-1512-toi.png` |
| 6. Soạn thảo: "Tự sang trang: sau … giây, khi video của trang phát hết" | "Soạn thảo: Tự sang trang" | `end-action-tu-sang-trang-1512-toi.png` |
| 7. Mục media trong chương trình: "Dừng ở khung cuối, Sang mục kế" | "Mục media trong chương trình" | `end-action-muc-chuong-trinh-1512-toi.png` |

- **Biểu tượng:** Lặp là vòng mũi tên (biểu tượng `loop` sẵn có); Dừng ở khung cuối là tam giác phát chạm vạch chặn; Trả lớp là mũi tên xuống đáy; Phát tiếp là mũi tên nối sang ô nhỏ. Đích đã mất: biểu tượng cảnh báo màu `--late`, dòng phụ "Mất đích · giữ khung cuối".
- **Mặc định (mục 5):** trình đơn ghi "tự chọn" ở dòng đang là mặc định gợi ý và nói lý do ở chân ("Hệ thống tự chọn vì clip có tiếng").
- **Đổi ý tại chỗ** dùng lời theo ngữ cảnh ("Dừng sau vòng này", "Trả lớp sau vòng này"); nút có chấm trắng nhỏ khi đang khác thiết lập của media. Không dùng cam đất cho dấu này (cam đất là "đang lên màn"); riêng số đếm mười giây cuối dùng cam đất vì là việc sắp xảy ra trên màn.
- **Điểm lệch so với đặc tả:** (a) Lớp Clip (T1.25) có sau đặc tả, mẫu coi Clip như Nền và Lớp phủ: có biểu tượng, đổi ý tại chỗ, báo trước. (b) Hàng ô Lớp chỉ một dòng 34 px, nên dòng báo trước rút còn "rồi" kèm biểu tượng và tên đích; câu đầy đủ ở chú giải. (c) Ở ô Lớp hẹp (cửa sổ 1280) nút "Phát lại" chỉ còn biểu tượng. (d) Tên media hiện theo tên trong thư viện, không theo tên tệp.
- Hai trạng thái "Phương án: …" chỉ để so sánh cho câu hỏi 1 và 3, không phải đề xuất chính.

## TB.3 PR 3 "Thêm lớp" và "Bộ lọc" (mẫu bổ sung vào `looks.html`) · Phuoc duyệt 2026-12-17

Theo `plans/giai-doan-1b/TB.3-nhieu-lop-va-bo-loc.md` mục 4.2. Các trạng thái mới có tiền tố "TB.3 ·" trên thanh mẫu; các trạng thái đã duyệt không đổi (ảnh cũ so từng điểm ảnh vẫn khớp). Ảnh: `looks-nhieu-lop-*`, `looks-them-lop-*`, `looks-chon-anh-`, `looks-mang-mau-`, `looks-lam-mo-nen-`, `looks-chinh-mau-`, `looks-cat-`, `looks-doi-ten-lop-`, `looks-chuot-phai-lop-`, `looks-bo-loc-chu-`, `looks-lop-mo-thu-ba-`, `looks-du-16-lop-`, `looks-thieu-anh-`, `looks-pa-ten-vung-`.

- **Bố cục mẫu** "Giáng Sinh · logo và hai nguồn": 7 lớp, có logo (ảnh PNG trong suốt), tấm nền đen 60% dưới phụ đề, hai nguồn vào (Nguồn Zoom, Camera bục giảng). Mọi lớp nằm trong vùng xem chính, chỉ Nền và tấm nền tràn xuống phần khuất.
- **Thêm lớp:** trình đơn chia hai nhóm. "Thêm được nhiều lần": Ảnh, logo… (mở bảng chọn media, ngăn Lớp phủ trước), Mảng màu, Nguồn vào (trình đơn con liệt kê nguồn, nguồn đã có vẫn thêm được). "Chỉ có một": Trang chiếu, Phụ đề, Nền theo trang (đã có thì mờ), Lớp phủ. Chân trình đơn ghi "7 / 16 lớp".
- **Danh sách lớp:** tên sửa tại chỗ (bấm đúp hoặc ↩), dấu ba thanh trượt khi lớp có bộ lọc, dấu cảnh báo khi thiếu ảnh. Chuột phải: Đổi tên, Nhân bản (⌘D), Chép và Dán bộ lọc, Đặt lại bộ lọc, lên xuống một bậc, Xoá lớp.
- **Mục "Bộ lọc"** trong cột thuộc tính, gộp mục "Hiệu ứng" đang có trong ứng dụng (bốn kiểu Phẳng, Kính, Viền mảnh, Nổi; Bo góc; Viền; Đổ bóng mềm; nút "Nền tối", "Màu gốc") với phần mới: Cắt (bốn ô số, hoặc giữ ⌥ kéo tay nắm), Độ sáng, Tương phản, Bão hoà, Làm mờ, Lật ngang. Mỗi thông số một thanh trượt kèm ô số; "Đặt lại" và số phép lọc đang bật ở đầu mục. Độ mờ nằm ngay trên, nay chỉnh được. Thanh trượt chạy thật trong mẫu: kéo là khung vẽ đổi theo.
- **Giới hạn:** đủ 16 lớp thì nút "Thêm lớp" tắt, số đếm vàng chanh, có dòng báo. Đã có 2 lớp làm mờ thì thanh Làm mờ của lớp thứ ba tắt, dòng báo nằm ngay dưới thanh và nêu tên hai lớp đang mờ. Trang chiếu và Phụ đề: Làm mờ và Lật ngang tắt, có câu giải thích.
- **Thiếu ảnh:** vùng trên khung vẽ chỉ còn khung nét đứt vàng chanh (đầu ra bỏ qua lớp, không hiện ô lỗi), danh sách có dấu cảnh báo, cột thuộc tính có nút "Chọn ảnh khác…".
- **Điểm lệch:** cột thuộc tính của các trạng thái TB.3 gọn hơn mẫu đã duyệt để đủ chỗ cho Bộ lọc: X, Y, Rộng, Cao một hàng; "Hiện" và "Khoá chỗ" một hàng; bỏ hàng nút căn (vẫn có bằng hút và phím). Tên gọi "Lớp" theo đặc tả; ứng dụng và `docs/thuat-ngu.md` hiện gọi "Vùng": xem câu hỏi 4 và trạng thái "Phương án tên: Vùng".
## TL.4m Đèn bản gọn (Phuoc duyệt 2026-12-17)

Theo `plans/den/README.md` mục 0 và `plans/den/TL.3-loi-canh-den-theo-nhom.md`. Một tệp `lighting.html`, ba màn chọn bằng `?view=`:

| Màn | Địa chỉ | Ảnh |
| --- | --- | --- |
| Ô Đèn ở cột phải màn Trực tiếp, dưới Phiên dịch | `lighting.html?view=live` | `lighting-live-*.png` (chuyển cảnh, chồng, Tắt đèn, cần tổng, rớt dây, chưa có đường xuất, mời chạy lại, cột hẹp) |
| Cửa sổ Cảnh đèn (soạn) | `lighting.html?view=scenes` | `lighting-scenes-*.png` (Xem thử trên đèn, nhóm giữ nguyên, sửa riêng đèn, Cảnh đèn chồng, tên trùng, tối hẳn) |
| Cài đặt › Đèn | `lighting.html?view=settings` | `lighting-settings-*.png` (chưa thấy dây, rớt dây, chồng địa chỉ, thử kênh, vừa gom nhóm) |

- **Ô Đèn:** lưới 2 cột các Cảnh đèn, mỗi ô một dải màu hai nửa (nhóm RGB, nhóm Hai màu) vẽ đúng màu và độ sáng ra đèn. Cảnh đang sáng: nền `--accent-soft`, viền `--accent-line`, đèn thở. Đang chuyển: ô đích viền cam đất và thanh tiến độ. Cảnh đèn chồng ghi "Chồng", đang bật ghi "Nhả". Cuối khối: cần tổng, Tắt đèn (bật thì nút đỏ "Bật lại đèn"), Soạn cảnh. Cột phải hẹp (232) chỉ còn ô chọn cảnh nền và Tắt đèn.
- **Cảnh đèn:** trái danh sách chia Cảnh đèn nền, Cảnh đèn chồng; giữa một hàng mỗi Nhóm đèn (công tắc "Đổi nhóm này", tắt là giữ nguyên), độ sáng, màu (8 màu sẵn + chọn màu) hoặc Sắc trắng (thanh ấm, trung tính, lạnh), sửa riêng từng đèn; phải sơ đồ 18 đèn vẽ đúng màu ra đèn, bấm chấm để sửa riêng, công tắc Xem thử trên đèn.
- **Cài đặt › Đèn:** tab mới giữa Phiên dịch và Từ xa. Dây USB-DMX (cắm vào là tự nhận), Thử kênh, bảng Giàn đèn (số, tên, loại, chế độ, địa chỉ, nhóm, giữ khi Tắt đèn), Nhóm đèn và Gom nhóm tự động, cách xử lý khi mở lại và khi thoát.
- **Công tắc mảng Đèn (Phuoc 2026-12-16 "Ẩn toggle module đèn"):** dòng đầu Cài đặt › Đèn "Dùng điều khiển đèn", **mặc định tắt**. Tắt: ẩn mọi phần còn lại của tab, màn Trực tiếp không có ô Đèn, không mở dây USB-DMX, không gửi gì (bàn đèn cũ chạy như thường). Ảnh `lighting-*-tat-mang-den-*`.
- Màu chấm đèn và dải màu là màu ánh sáng thật ra đèn (như nền mẫu trình bày), không phải màu giao diện. Không thêm biến màu, cỡ chữ, bo góc mới vào `tokens.css`, `ui.css`.

## Giai đoạn 7: mẫu M1 đến M6 (Phuoc duyệt 2026-12-17)

Theo `plans/giai-doan-7/README.md` mục 5. Mỗi tệp có thanh duyệt mẫu ở góc dưới để chuyển trạng thái; ảnh trong `screenshots/` mang cùng tên. Không thêm màu, cỡ chữ hay bo góc mới; cam đất vẫn chỉ cho "đang lên màn" và nút chính.

| Mẫu | Tệp | Cho task | Điểm cần duyệt |
| --- | --- | --- | --- |
| M1 | `service-log.html` | TS.1 PR 2, TA.3 PR 2 | Mục "Nhật ký buổi nhóm" trong Thư viện: danh sách buổi, bốn ô số, dòng thời gian dự kiến và thực tế (lố hơn 2 phút tô vàng chanh, sự cố là vạch đỏ), bài hát đã dùng, sự cố. Hộp Xuất bốn loại, "Bản chép buổi nhóm" có định dạng, ngôn ngữ, mốc gốc. Nhật ký hỏng hiện phần đọc được |
| M2 | `library-care.html` | TS.3, TS.2, TS.4 PR 2 | Thư viện › Bảo trì: Dọn media (dòng được bảo vệ mờ kèm lý do, dải chặn khi có tệp chưa đọc được, thanh tổng dung lượng, Hoàn tác, thùng rác theo lần dọn); Xử lý xung đột hai cột theo đoạn, ba lựa chọn mỗi đoạn, bộ đang lên màn thì áp dụng thành bản nháp; Cài đặt › Sao lưu (lịch, thư mục, số bản, quá lịch thì báo vàng chanh) |
| M3 | `audience-web.html` (390, 820, 1280) và `audience-control.html` | TI.1 PR 3, PR 4 | Trang người dự: chữ lớn giữa màn, ba thẻ dưới (Đang chiếu, Chương trình, Lời nhắn) trên điện thoại, cột phải trên máy tính bảng và máy tính. Màn điều khiển: khối "Lời nhắn hội chúng" ở cột phải (không có nút đưa lên LED), Cài đặt › Tương tác (mã QR, hiện gì, nhận lời nhắn), mã QR trên LED tránh vùng khuất |
| M4 | `library-meaning.html` | TA.5 PR 3, TN.4 PR 2 | Công tắc "Theo nghĩa" trong ô tìm, nhóm "Gần nghĩa" có nhãn và lý do, dải đang dựng chỉ mục; hộp Tờ lời và Tờ chương trình có bản xem trước khổ giấy; hộp Ảnh các trang |
| M5 | `live-follow.html` | TA.6 PR 3, TA.7 PR 2 | Dải "Tự chuyển theo nhịp" trên khung Trang chiếu (vạch tới trang kế, nút dừng), "Đã dừng nhịp vì bạn bấm tay" + "Theo lại nhịp"; viền gợi ý trang kế khi dò theo lời hát (mảnh, nháy 3 giây, tĩnh khi giảm chuyển động); dòng nhắc khi chưa có bộ nghe; mục Nhịp trang trong Soạn thảo; Cài đặt › Trực tiếp |
| M6 | `settings-speakers.html` | TA.4 PR 2, TA.1 PR 4, TA.3 PR 2 | Cài đặt › Phiên dịch thêm bảng Người nói (vai, kênh, ngôn ngữ, ghi chú, đèn mức tiếng từng kênh), công tắc diễn ý dùng AI mặc định tắt kèm chi phí, Lưu lời buổi nhóm; bảng Phiên dịch hiện tên người đang nói và thẻ "Diễn ý" |

Lệch so với kế hoạch: M3 phần màn điều khiển, M4, M5, M6 là tệp riêng thay vì sửa thẳng `live.html`, `library.html`, `settings-translation.html` (các tệp đó đã dài, sửa chung dễ đè việc của thread khác). Sau khi duyệt, PR Mac của từng task ghép phần tương ứng vào tệp gốc.

## TM.0m Máy con (mẫu `nodes.html`, chờ Phuoc duyệt)

Theo `plans/giai-doan-2b/README.md` mục 4.4, 4.5, 5, 6. Một tệp, trạng thái chọn bằng `?state=` hoặc thanh duyệt mẫu. Ảnh `screenshots/nodes-*-toi.png`.

| Màn | Trạng thái | Ảnh |
| --- | --- | --- |
| Cài đặt › Máy con (tab mới giữa Từ xa và Phím tắt) | `settings` (hai máy đang nối, một máy đang chép media), `settings-pair` (có máy muốn ghép, ô mã đang gõ), `settings-pair-wrong`, `settings-issues` (mất liên lạc, khác phiên bản, màn đã rút, thiếu phông, chưa hiện được Zoom, máy chậm), `settings-empty` | `nodes-settings-{1280,1512,1920}`, `nodes-settings-pair-1512`, `-pair-wrong-1512`, `-issues-1512`, `-empty-1280` |
| Cụm máy con trên thanh công cụ, bảng nhỏ khi bấm, thanh cảnh báo | `toolbar` | `nodes-toolbar-1512` |
| Màn chào trên máy mới: Dùng đầy đủ / Làm máy con | `node-welcome` | `nodes-node-welcome-1280` |
| Cửa sổ của máy con | `node-window`, `node-window-pair`, `node-window-lost`, `node-window-version`, `node-window-leave` | `nodes-node-window-*-1280` |
| Màn ghép trên đầu ra của máy con (1920 × 1080) | `node-pairing`, `node-pairing-search`, `node-paired-waiting` | `nodes-node-pairing-1920`, `nodes-node-pairing-search-1920`, `nodes-node-paired-waiting-1920` |

- **Màu:** xanh lá đang nối; vàng chanh chậm, thiếu media, thiếu phông, khác phiên bản; đỏ chữ (`--danger`) mất liên lạc và mã sai. Cam đất chỉ ở vai đang chiếu trên cửa sổ máy con, tiến độ chép, công tắc và nút chính.
- **Mỗi máy con một khối mở ra được:** dòng đầu (chấm, tên đổi được, vai đang chiếu của từng màn, độ lệch đồng hồ, phiên bản, lần cuối thấy, Gỡ) đủ để nhìn một giây khi thu gọn. Mở ra: từng màn một dòng với điều khiển phân đoạn bốn vai và nút Ảnh thử; Media, Phông, Nguồn vào.
- **Ghép:** ô 6 số tách 3 + 3, gõ đủ 6 số là ghép luôn (nút Ghép chỉ để bấm lại); sai thì chữ và viền ô đỏ, báo số lần còn lại.
- **Mất liên lạc không có màn riêng trên đầu ra:** màn giữ nguyên hình đang chiếu, không hiện chữ; chỉ cửa sổ máy con và máy chủ báo. Màn ghép trên đầu ra tránh 1/6 dưới (phần khuất của LED); vạch đứt trong ảnh chỉ có trong mẫu.
- Thêm biểu tượng `nodes` vào `ui.js`. Không thêm biến màu, cỡ chữ, bo góc mới. Chấm điện thoại của remote chưa được vẽ ở mẫu nào trước đây; mẫu này đặt nó (biểu tượng điện thoại + số) ngay trái cụm máy con, sau chỉ báo Phát.

### TM.8m bổ sung 2026-12-18 (Phuoc duyệt 2026-12-18)

Theo `plans/giai-doan-2b/TM.8-bo-cuc-rieng.md` mục 3.4, `TM.9-chuyen-tiep-nguon-vao.md` mục 6 và phần "Để lại" của TM.7 (ô nhập địa chỉ máy chủ, "Đổi đồng khung"). Chỉ thêm trạng thái vào `nodes.html`, không đổi trạng thái đã duyệt 2026-12-17. Ảnh `screenshots/nodes-<trạng thái>-{1280,1512,1920}-toi.png`.

| Trạng thái | Nội dung |
| --- | --- |
| `settings-look` | Dòng từng màn của máy con có ảnh nhỏ xem trước (vẽ đúng cảnh màn đó đang chiếu), ô chọn vai, Ảnh thử, dưới đó ô "Cảnh đầu ra" (Theo máy chủ hoặc Cảnh đã lưu) và "Sửa Cảnh…". Mac mini sảnh: Tivi sảnh theo máy chủ (giống LED), Màn quầy đón tiếp Cảnh "Chỉ lời, nền đen" |
| `settings-look-menu` | Ô "Cảnh đầu ra" đang mở: Theo máy chủ (kèm tên Cảnh máy chủ đang dùng cho vai đó), Cảnh đã lưu (kèm tỉ lệ khung), đường kẻ, Tạo Cảnh mới…, dòng "Đang dùng 1 / 4 Cảnh riêng trên mọi máy con" |
| `settings-look-missing` | Cảnh riêng đã bị xoá: ô hiện tên Cảnh gạch ngang, viền vàng chanh; ảnh nhỏ vẽ cảnh của máy chủ; dòng cảnh báo nhẹ ngay dưới màn đó kèm nút "Chọn Cảnh khác" |
| `settings-inputs` | Nhóm "Khi có máy con" thêm "Zoom và camera trên máy con" (Tắt \| Bật, mặc định Bật) và "Đổi đồng khung"; máy con có dòng "Nguồn vào: Đang nhận 2 nguồn hình · tên nguồn" |
| `settings-inputs-over` | Biến thể quá 4 nguồn: dòng cảnh báo trong nhóm ngay dưới công tắc, dòng Nguồn vào của máy con vàng chanh nêu nguồn đang giữ hình cũ |
| `settings-sync` | "Đổi đồng khung" (Tắt \| Bật, mặc định Tắt) dưới "Zoom và camera trên máy con" |
| `node-pairing-manual` | Cửa sổ máy con đang tìm máy chủ: mã ghép, khối "Nhập địa chỉ máy chủ…" mở ra ô `địa chỉ:cổng` (ví dụ dải tài liệu `192.0.2.10:8717`), nút Nối, báo lỗi "Không nối được máy chủ ở địa chỉ này." kèm cách gỡ |
| `node-window-look` | Cửa sổ máy con: tên Cảnh riêng dưới tên vai ("Cảnh: Chỉ lời, nền đen"), ảnh nhỏ vẽ đúng Cảnh riêng, dòng "Đang nhận 2 nguồn hình · tên nguồn" |

- **Đặt ô Cảnh đầu ra ở hàng thứ hai của dòng màn**, thẳng dưới ô chọn vai; "Sửa Cảnh…" thẳng dưới "Ảnh thử". Một hàng không đủ chỗ ở cửa sổ Cài đặt 900 px. Độ phân giải chuyển xuống dòng phụ dưới tên màn để nhường chỗ cho ảnh nhỏ.
- **"Sửa Cảnh…" tắt khi đang Theo máy chủ:** sửa Cảnh của máy chủ là đổi cả màn LED, nên chỉ cho sửa Cảnh riêng. Ô Cảnh và nút tắt khi màn "Không dùng".
- **Trần 4 Cảnh riêng** (TM.8 mục 3.1) hiện ở chân danh sách để người điều khiển biết trước khi chọn.
- Tóm tắt vai ở dòng đầu máy con thêm tên Cảnh riêng sau vai (", Chỉ lời, nền đen"); bị cắt thì có chú giải.
- Hai dòng mới chỉ hiện ở các trạng thái TM.8m để ảnh đã duyệt không đổi; bản code hiện cả hai dòng ở mọi trạng thái.
- Không thêm biến màu, cỡ chữ, bo góc, biểu tượng mới.

### TM.12m bổ sung 2026-12-18 (Phuoc duyệt 2026-12-18)

Theo `plans/giai-doan-2b/TM.12-camera-cua-may-con.md` mục 3.6 (và 3.1, 3.4, 3.5 cho chữ): camera cắm ở máy con gửi hình về máy chủ thành một camera thường. Chỉ thêm trạng thái, không đổi trạng thái đã duyệt. Ảnh ở `screenshots/` (1280, 1512, 1920, giao diện tối).

| Trạng thái | Tệp | Nội dung | Ảnh |
| --- | --- | --- | --- |
| `node-window-camera-off` | `nodes.html` | Cửa sổ máy con “MacBook Pro phòng phụ”, khối “Camera của máy này”: công tắc “Cho máy chủ dùng camera của máy này” tắt (mặc định), chữ phụ “Bật thì máy chủ mới thấy và dùng được camera của máy này. Camera chỉ mở khi máy chủ đang cần; tiếng không gửi đi.” | `nodes-node-window-camera-off-*` |
| `node-window-camera-on` | `nodes.html` | Công tắc bật; dải nền đỏ nhạt có chấm đỏ thở “Đang gửi camera: Elgato Cam Link 4K · 720p 30 · máy chủ đang dùng”; danh sách camera thấy được: Elgato Cam Link 4K “Đang gửi”, Camera FaceTime HD “Tắt · máy chủ chưa cần” | `nodes-node-window-camera-on-*` |
| `node-window-camera-denied` | `nodes.html` | Công tắc bật, macOS từ chối: “macOS chưa cho Hệ thống dùng camera. Máy chủ chưa thấy camera nào của máy này. Cho phép ở Quyền riêng tư › Camera.” và nút “Mở Cài đặt hệ thống” | `nodes-node-window-camera-denied-*` |
| `settings-node-camera` | `nodes.html` | Cài đặt › Máy con ở máy chủ: dòng “Camera” trong phần mở ra của từng máy con. MacBook Pro phòng phụ: chấm đỏ “2 camera · đang gửi 1: Elgato Cam Link 4K, dùng làm “Camera phòng phụ” · Camera FaceTime HD chưa thêm”. Mac mini phòng trẻ: “Chưa cho dùng camera. Bật ở cửa sổ Chế độ máy con trên máy đó.” | `nodes-settings-node-camera-*` |
| `camera-add-node` | `input-sources.html` | Hộp Thêm camera: nhóm “Máy này” rồi nhóm “Camera trên máy con”; mỗi dòng camera máy con có tên camera, loại, dòng tên máy con (biểu tượng máy con) và nhãn “trễ khoảng 0,1 đến 0,2 giây”. Xem trước 1280 × 720 · 30, ghi chú trễ và khi nào nên dùng camera cắm máy chủ; Định dạng khoá 1280 × 720 · 30; “Luôn sẵn sàng” mặc định tắt | `input-sources-camera-may-con-them-*` |
| `camera-node-lost` | `input-sources.html` | Khung Media: “Camera phòng phụ” (Camera chính, đang gửi Zoom) khi máy con mất liên lạc: giữ khung cuối (hình mờ như thẻ camera bị chiếm), trạng thái “Máy con mất liên lạc · giữ khung cuối”, dòng cảnh báo đầu khung kèm “Mở Cài đặt › Máy con” | `input-sources-camera-may-con-mat-lien-lac-*` |
| `camera-switch` | `input-sources.html` | Khung Media: Camera bục giảng (cắm máy chủ, “Chính”) và Camera phòng phụ (qua máy con, có dòng tên máy con) đang rê chuột, hiện nút “Đặt làm chính” ở đúng chỗ dấu “Chính”; ghi chú mẫu bên trái giải thích một lần bấm | `input-sources-camera-doi-chinh-*` |

- **Ba trạng thái ở máy chủ đặt trong `input-sources.html`, không ở `nodes.html` như mục 3.6 ghi:** thẻ camera, hộp Thêm camera, dấu “Chính”, dòng cảnh báo đầu khung đã có sẵn ở đó (đã duyệt TV.0m); thêm ngay tại chỗ dùng lại hàm `card()` và CSS, không phải chép sang `nodes.html`. Hộp Thêm camera có máy con là hàm riêng `camSetupNode()` để trạng thái `cam-setup` đã duyệt không đổi.
- **Đổi Camera chính một lần bấm:** rê chuột lên thẻ camera chưa là chính thì hiện nút nhỏ “Đặt làm chính” ở góc trên trái, đúng chỗ dấu “Chính” sẽ hiện. Bấm là dấu chuyển sang, mọi bố cục có vùng Camera chính đổi theo. Chuột phải › Camera chính (đã có) vẫn dùng được. Lý do: đổi khi đang chiếu cần nhanh, không mở hộp thiết lập. Đây là thêm so với mẫu TV.0m (trước chỉ có chuột phải và công tắc trong hộp), bản code áp cho mọi thẻ camera.
- **Tên máy con là một dòng riêng dưới tên camera** (biểu tượng máy con + tên đầy đủ), không là nhãn trên ảnh: ảnh đã có 3 nhãn (Chính, Gửi Zoom, định dạng), tên máy con dài bị cắt nếu đặt trên ảnh. Thẻ có dòng này cao hơn một dòng; thẻ cùng hàng giữ dòng trạng thái ở chỗ cũ (`align-content: start`).
- **Nhãn trễ ở từng dòng hộp Thêm camera** (khung viền mảnh, biểu tượng đồng hồ), thêm ghi chú dưới hình xem trước trả lời câu Phuoc hỏi “gửi về trễ lâu không?”: hợp gửi Zoom, ghi hình, toàn cảnh; chiếu cận người nói lên LED cùng phòng thì nên dùng camera cắm máy chủ. Nhóm Camera trong khung Media thêm “· 1 qua máy con” ở dòng tiêu đề.
- **Chấm đỏ “đang gửi camera” dùng `--rec`** (đỏ ghi, có sẵn), thở như chấm đang ghi; dải chứa nó nền `--rec-soft`. Ý nghĩa gần “đang ghi”: camera đang lên hình. Không dùng `--danger` (lỗi, xoá) hay cam đất (đang lên màn).
- **Mất liên lạc: không có vạch đếm giữ hình** như thẻ camera bị chiếm, vì camera máy con giữ khung cuối tới khi nối lại (TM.12 mục 3.5), không trống sau 5 giây.
- Ở máy chủ, trạng thái “máy con chưa có quyền Camera” chưa vẽ riêng: dòng Camera sẽ ghi “macOS chưa cho dùng camera trên máy đó” màu vàng chanh, cùng kiểu dòng Phông thiếu.
- Mẫu chỉ có `.rec-dot`, `.nw-cam*`, `.mcard__node`, `.mcard__setmain`, `.devs__h`, `.dev__node`, `.dev__lag` mới (CSS trong trang). Không thêm biến màu, cỡ chữ, bo góc, biểu tượng mới.
- Ba ảnh cũ (`input-sources-camera-them-*`, `nodes-settings-look-menu-*`, `nodes-settings-look-missing-*`) chụp lại ra khác vài điểm ảnh cả khi chưa sửa trang (chấm thở chụp ở nhịp khác); giữ nguyên ảnh đã duyệt.

## TB.5 Đếm ngược trên màn LED (mẫu) · Phuoc duyệt 2026-12-18

Theo `plans/giai-doan-2/TB.5-dem-nguoc-tren-led.md`. Tệp `countdown-led.html` tự chứa (không nạp `tokens.css`, `ui.css`) để đăng được thành một trang cho Phuoc xem; giá trị màu, cỡ, bo góc chép từ `tokens.css`.

- Khung LED 16:9 bên trái chạy thật: bấm "Lên LED", "Chạy"; "15 giây" để xem 10 giây cuối và lúc hết giờ. Nền thử: Video, Trang chiếu, Nền sáng, Đen.
- Dải dưới khung LED mô phỏng một khe của khối Đồng hồ (TD.5) có thêm nút "Lên LED".
- Cột phải là bảng "Kiểu đếm ngược": ba kiểu dựng sẵn, Chữ (phông, độ đậm, cỡ theo % chiều cao màn, màu, dòng chữ, nền chữ), Vị trí (neo 3 x 3, hàng dưới tự tránh phần khuất), Chuyển động (Số đổi, Hiện ẩn, 10 giây cuối, Đổi màu), Khi hết giờ.
- Chỉ có chuyển động làm được trong vòng Metal: mờ, trượt, phóng. Không có lật 3D.


## T1.26 Khung Thư viện trong trình soạn (mẫu, chờ duyệt)

Đặc tả `plans/giai-doan-1b/T1.26-thu-vien-trong-trinh-soan.md`. Mở `editor.html` rồi chọn trạng thái "Thư viện …" ở thanh mẫu, hoặc `editor.html?state=lib`.

| Trạng thái | Nội dung | Ảnh |
| --- | --- | --- |
| `lib` | A: cột Thư viện riêng, kệ Bài hát. Cửa sổ 1280 là ngăn trượt đè lên cột Đoạn và trang | `editor-thu-vien-a-*-toi.png` |
| `lib-content` | A: kệ Nội dung, nhóm theo tuần, đang mở một bộ Thông báo (không có ô lời, thanh thứ tự hát) | `editor-thu-vien-a-noi-dung-*-toi.png` |
| `lib-new`, `lib-row-menu` | Menu Mới; menu chuột phải của một dòng Nội dung | `editor-thu-vien-a-moi-1512-toi.png`, `editor-thu-vien-a-menu-dong-1512-toi.png` |
| `lib-b` | B: hai thẻ "Thư viện", "Đoạn và trang" trong cột trái | `editor-thu-vien-b-1512-toi.png` |
| `lib-c` | C: bảng mở nhanh thả từ tên bài | `editor-thu-vien-c-1512-toi.png` |

- Dòng, ô tìm, bộ lọc lấy đúng kiểu Thư viện màn Trực tiếp đã duyệt ở T1.25 (`live-glance.html`). Không thêm màu: loại nội dung phân biệt bằng biểu tượng (loa: Thông báo, micro: Bài giảng, màn chiếu: Trình bày).
- Phiến chọn nền `--accent-soft`, viền `--accent-line`, không vạch trái. Chấm cam đất chỉ dùng cho "đang lên màn".

## TB.6 Dải Zoom dưới màn LED (mẫu) · Phuoc chọn A 2026-12-20

Theo `plans/giai-doan-2/TB.6-dai-zoom-duoi-led.md`. Tệp `zoom-ribbon.html` tự chứa (artifact cho Phuoc xem); màu chép từ `tokens.css`.

- Khung LED 16:9 chạy thật: dải người dự trôi hay đứng yên trên phần khuất 0,5 m (vạch sọc), chữ trang co lên trên dải ở phương án A, B.
- Cột phải: nút lên LED (`⌃⌘U`), chọn phương án A/B/C để so, Trôi/Tĩnh, tốc độ, số người, ẩn người tắt camera, viền cam người nói.
- Phuoc chọn A ("Lớp riêng, dùng chung lớp Zoom hiện tại") và thêm sau mẫu: cỡ khung chỉnh được, công tắc tràn xuống phần khuất. Hai điều khiển này làm ở PR 2 theo cùng kiểu thanh trượt, công tắc của mẫu.

## Đồng hồ không che xem trước (`timers-dock.html`)

Phuoc 2026-12-20: "Bố cục lại nút Đồng hồ đếm ngược vì đang bị che Preview". Mẫu tự chứa, ba phương án A (khối trong cột trái), B (cửa sổ nổi kéo được), C (tấm mở sang phải). Phuoc chọn **B** cùng ngày: nút Đồng hồ mở cửa sổ nhỏ nổi trên cùng, kéo đi đâu cũng được, macOS nhớ vị trí; nút Lên LED gọn thành "LED". Xem bằng `?state=b`.

## Ô Zoom: sắp lại nút bấm (`zoom-cell-tidy.html`)

Phuoc 2026-12-20: "Làm lại layout các nút bấm ở đây cho ngăn nắp, chuẩn chỉnh" (ảnh ô Zoom). Mẫu tự chứa ở cỡ thật (ô 322, dải cao 290): Hiện tại, A "Lưới thẳng hàng" (đề xuất), B "Gọn ba hàng" (Tiếng thu thành công tắc Tự/Bật/Tắt cuối hàng Dải, khung xem trước lớn hơn khoảng 30%), và chế độ Gửi đi theo A. Phuoc chốt cùng ngày "3 hàng, Dải Zoom xuống hàng 3": giữ hàng Tiếng riêng như A, nút Dải (kèm bánh răng) xuống hàng cuối cạnh LED F4 và Màn nhắc; mẫu có thêm khung "Đã chốt". Quy tắc chung: mọi hàng rộng 290, cao 24; cột biểu tượng 16 đầu hàng; nút phụ ô vuông 24 ở mép phải; khung xem trước đứng giữa; vạch mảnh `--line` trước hai nút lên màn.

## Thu gọn Nguồn vào và khung Thư viện (`input-sources-compact.html`)

Phuoc 2026-12-20: "Không gian này đang chiếm chỗ vì không phải lúc nào cũng dùng, và giao diện cũng xô lệch" (khu Camera, Zoom và bắt hình ở ngăn Nền); "Cho phép toogle Khung Bài hát để có thể tập trung vào rundown". Mẫu tự chứa (artifact cho Phuoc xem). Phần 1 so ba cách: A dải "Nguồn vào" gập được (gập là một hàng chip, mở là lưới chung, hai ô Thêm cùng cỡ thẳng trái), B ngăn riêng, C hàng thẻ nhỏ. Phuoc chọn **A** lúc đầu, rồi đổi sang **B** (21:09 giờ VN: "Phương án B ngăn riêng nguồn vào, thư viện phương án A"). Phần 2: gập khung Thư viện về thanh 46 điểm ở đáy cột trái, chữ "Thư viện" cỡ tên chương trình (Phuoc góp ý "Chữ lớn như chữ chương trình"), phím `⌥⌘B`. Mục đang chiếu: chữ cam đậm, nền dải gradient chạy liên tục, không viền trái (Phuoc góp ý trên mẫu).

## Dải màn hình trên cùng (`top-band-layout.html`)

Phuoc 2026-12-20: "Tối ưu lại bố cục toàn phần trên này", "Cho không gian chỗ Zoom rộng chiều ngang hơn". Mẫu ở cỡ thật (cửa sổ 1920, dải 300): Hiện tại, A (đệm 12 đều, Zoom rộng hơn), B (A + dải tua clip xuống đáy ô Lớp để khung LED cao hết ô, 414 × 233). Phuoc chỉnh trên mẫu B bằng bình luận rồi chốt "Đã chỉnh xong, code đi": ô Zoom 420 (khung 292 trái, cột Lên màn 96 thẳng mép trên dưới khung, nút to Bảng ⌥S, dòng trạng thái phòng dồn trái, hàng Bố cục + Tiếng bề rộng tự nhiên); ⚙ ở ô Màn nhắc (7 khối) và khung LED (bảng Màn LED); ô Cảnh hình 50 × 28 tô màu theo loại vùng, số góc phải; ô Lớp hàng tách, hàng trống chỉ vạch, nút "✕ F5" to; nút Bắt đầu đếm bỏ màu cam; mũi tên ô chọn theo chuẩn macOS.

## TM.14m Phòng nhóm phụ ở xa và tiếng chương trình (bổ sung `nodes.html`, Phuoc duyệt 2026-12-22 18:09 giờ VN "Duyệt như mẫu", đã code)

Theo `plans/giai-doan-2b/TM.15-tieng-chuong-trinh.md` mục 2 và `plans/giai-doan-2b/phong-nhom-phu-tu-xa.md` mục 5 đến 7. Chỉ thêm trạng thái vào `nodes.html`, không đổi trạng thái đã duyệt. Ảnh `screenshots/nodes-<trạng thái>-<cỡ>-toi.png`. Bản xem được: artifact https://claude.ai/artifact/Nm7FDvhrZwej99ovGbEejV (bản chép ở `/mnt/project-files/mau-may-con/tm14m/`).

| Trạng thái | Nội dung |
| --- | --- |
| `settings-audio` | Khối mới "Tiếng chương trình" giữa "Máy chủ" và "Máy con đã ghép": công tắc "Gửi tiếng chương trình" kèm dòng tình trạng và phím gợi ý `⌃⌘G`; dòng "Lấy tiếng từ" có đồng hồ mức hai kênh và ô chọn thiết bị, cặp kênh; dòng nhắc tiếng vọng. Mỗi máy con có dòng "Tiếng" ba lựa chọn Tắt · Tự phát · Tiếng chương trình. Dòng chung "Tiếng trên máy con" đổi thành "Tiếng cho máy con mới ghép" |
| `settings-audio-off` | Công tắc tắt; máy con đặt Tiếng chương trình ghi "Máy chủ đang tắt gửi" |
| `settings-audio-nodevice` | Mất thiết bị tiếng: tình trạng đỏ "Không thấy thiết bị tiếng", dòng nguồn ghi cắm lại là tự gửi tiếp |
| `settings-remote` | Dòng mới "Cho nối từ xa qua VPN" (ô dải địa chỉ) ở khối Máy chủ. Máy con có nhãn "Đường xa"; thêm dòng "Mạng" (khứ hồi, mất gói, tốc độ đang gửi) và "Độ trễ phát" (thanh trượt 0,5 đến 3 giây, nút "Tự chỉnh") |
| `settings-remote-weak` | Đường yếu: đèn vàng, "Đường yếu", độ trễ tự tăng, hình tự hạ tốc độ bit và tạm bỏ camera thứ hai; chữ và tiếng không đổi |
| `toolbar-audio` | Nút trạng thái "Gửi tiếng" trên thanh công cụ (viền xanh lá khi đang gửi), đặt trước Tập dượt; bảng nhỏ Máy con ghi chế độ tiếng từng máy |
| `node-window-audio` | Cửa sổ máy con: dòng tình trạng đường xa; khối "Tiếng của máy này" có đồng hồ mức, nhãn Đang phát, ô chọn thiết bị phát, nút "Thử loa" |
| `node-window-audio-wait` | Máy chủ đang tắt gửi: nhãn "Đang chờ", không cần bấm gì ở máy con |

Ghi chú: không thêm biến màu, cỡ chữ, bo góc vào `tokens.css`; lớp mới chỉ trong `nodes.html` (`.lvl`, `.far`, `.autob`, `.state-btn--send`, `.nw-aud__row`). Xanh lá = đang gửi, có tín hiệu; vàng chanh = đường yếu; đỏ chữ = mất thiết bị. Phím `⌃⌘G` là gợi ý, gán lại được (`⌃⌘T` đã dùng cho đếm ngược màn nhắc).

Lệch mẫu khi code (PR 3 của TM.14, TM.15, TM.16):

- **Đã xong ở TM.17 (2026-12-22):** đường yếu ghi "Hình hạ còn … Mb/s, đã tạm bỏ …" ở dòng "Nguồn vào". Cửa sổ máy con không ghi tên mạng ("mạng dây …"): báo cáo chưa có dữ liệu này.
- Thêm các tình trạng mẫu chưa vẽ: đang mở thiết bị, chưa máy nào nhận, không có tín hiệu, chưa chọn thiết bị, thử loa không được; dùng lại màu đèn đã có.
- Bỏ dải VPN khi còn máy con đường xa đang nối thì hỏi trước (theo đặc tả TM.14). Ô dải để trống là tắt như mẫu, không có công tắc riêng.
- Thiết bị đã rút chỉ gọi đúng tên khi đã thấy nó từ lúc mở trang, không thì ghi "Bàn trộn". Bàn Wing ghi "USB 25–26", thiết bị khác ghi "kênh 1–2".
- Cửa sổ chính hẹp hơn 1400 px: nút "Gửi tiếng" bỏ chữ phím và ô mở Bảng lệnh được co thêm để thanh công cụ không tràn.
- Khối "Tiếng của máy này" chỉ hiện khi máy chủ đặt máy đó nhận tiếng chương trình. Thanh mức ở máy chủ rỗng khi chưa máy nào nhận, vì lúc đó Hệ thống không giữ thiết bị.

## T1.11b Hướng dẫn sử dụng trong app (mẫu `help-window.html`, Phuoc chọn A 2026-12-22)

Năm trạng thái: A cửa sổ riêng (thanh bên 9 bài theo ba nhóm Làm quen, Trong buổi nhóm, Khi cần; ô tìm toàn văn tô chữ khớp; vùng đọc một cột 620), A đang tìm, A tìm từ ô Tìm của menu Trợ giúp macOS; B ngăn trượt 440 mở từ Bảng lệnh ⌘K; C sổ trợ giúp Help Viewer của macOS. Đề xuất A. Tên nút trong bài hiện như nút thật (khung mảnh, chữ đậm), phím tắt dạng phím. Không thêm màu, cỡ chữ, bo góc mới.

## TE.1 Hiệu ứng chữ và TV.6 Mờ phông camera (mẫu) · chờ Phuoc duyệt

Theo `plans/giai-doan-2/TE.1-TV.6-hieu-ung-chu-va-mo-phong.md`. Tệp `text-motion.html` tự chứa (artifact cho Phuoc xem); màu chép từ `tokens.css`.

`text-motion-out.html`: chữ trang cũ đi ra thế nào (Phuoc 2026-12-28), so hiện trạng với ba phương án; Phuoc chọn A "Ra theo dòng, nối nhau".

- Khung LED và khung xem trước chạy cùng một phép tính (`pose()` trong tệp khớp bảng nhịp ở đặc tả mục 3.1); đèn "Đang vẽ / Đứng yên" cho thấy chỉ vẽ trong lúc chuyển.
- Cột phải: Mờ chéo, Nổi từng dòng, Nhoè rõ, Quét sáng, Hiện từng từ (chỉ phương án B), Nhịp, Trang kế, Bấm nhanh 3 lần, công tắc song ngữ.
- Camera: Giữ nguyên, Làm mờ, Bỏ phông; ba mức mờ; giả lập máy bận (lùi về nguyên phông, thanh cảnh báo vàng).

## TM.18m Giám sát phòng nhóm phụ (bổ sung `nodes.html`, Phuoc duyệt 2026-12-22 18:21 giờ VN, kèm "Trang chờ mặc định bật", đã code; dòng "Hình gửi đi" xong ở TM.17)

Theo `plans/giai-doan-2b/TM.18-do-ben-giam-sat-phong-phu.md` mục 2 và `TM.17-nguon-vao-duong-xa.md` mục 2. Chỉ thêm trạng thái, không đổi trạng thái đã duyệt. Ảnh `screenshots/nodes-<trạng thái>-1512-toi.png`. Bản xem được: artifact https://claude.ai/artifact/B8o94BnaUhjM3BZF1W6HVh (bản chép ở `/mnt/project-files/mau-may-con/tm18m/`).

| Trạng thái | Nội dung |
| --- | --- |
| `settings-remote-watch` | Thẻ máy con đường xa thêm bốn dòng: "Đang phát" (hình, tiếng, chữ), "Hình gửi đi" (ô chọn Tự động hoặc trần tốc độ, kèm bậc đang chạy), "Trang chờ" (ảnh nhỏ, thời gian chờ, nút "Chọn ảnh…"), "Gần đây" (5 việc mới nhất có giờ, nút "Nhật ký phòng phụ…") |
| `settings-remote-lost` | Phòng phụ mất liên lạc 42 giây: khung cảnh báo trên thẻ kèm nút "Xem hướng dẫn dự phòng", dòng Trang chờ ghi đang hiện trên màn phòng phụ |
| `settings-remote-journal` | Khối "Nhật ký phòng phụ": chọn buổi, nút "Chép", danh sách việc theo giờ, dòng tổng kết buổi |
| `preflight-remote` | Kiểm tra trước buổi nhóm, mục "Phòng phụ": 11 dòng Đạt, Lưu ý, Lỗi; dòng Lỗi có nút sửa ngay; nút "Thử phòng phụ" |
| `node-window-audio-status` | Cửa sổ máy con: khối tình trạng lớn "Đang nhận từ hội trường chính" |
| `node-window-audio-status-weak` | Khối vàng chanh "Đường yếu, Hệ thống đang tự chỉnh" |
| `node-window-audio-status-lost` | Khối đỏ "Mất liên lạc 01:12, đang tự nối lại", màn ghi đang hiện Trang chờ, tiếng ghi đang im |

Ghi chú: không thêm biến vào `tokens.css`; lớp mới chỉ trong `nodes.html` (`.evts`, `.stby`, `.bigst`, `.pf`, `.pf__row`, `.pf__lv`). Ba trạng thái Cài đặt tự cuộn tới phần mới vì cửa sổ Cài đặt cao cố định.

Lệch mẫu khi code (PR 3 của TM.18):

- **Đã xong ở TM.17 (2026-12-22):** dòng "Hình gửi đi" (ô chọn sáu mức, bậc đang gửi của từng nguồn) và câu "Hình tạm hạ độ nét." ở khối vàng chanh. Câu này chỉ hiện khi hình thật sự bị hạ so với mức tốt nhất của lần nối đó.
- "Hình gửi đi" thêm lời mẫu chưa vẽ: "… tạm dừng" cho nguồn đang nhường đường, "Không có camera hay Zoom" khi cảnh không có nguồn. Nhãn "tạm dừng" trên ô xem trước ở màn điều khiển (đặc tả TM.17 mục 2) chưa có mẫu nên chưa làm.
- Nhật ký ghi "Đã nối lại", không ghi tiếng lên lại sau mấy giây: máy chủ chưa có số này. "Gần đây" chỉ có việc từ lúc bật LIVE; chưa có thì ghi "Chưa có việc nào trong buổi này".
- Mất liên lạc thì máy con không báo được: "Đang hiện Trang chờ" và "Giữ hình cuối" ở máy chủ suy từ số giây im lặng. Trước mốc của Trang chờ, khung đỏ ghi "Màn phòng phụ giữ hình cuối". Câu nhắc Zoom ở máy con chỉ hiện sau 60 giây.
- Ảnh Trang chờ cấp sẵn nền một màu (cảnh dựng hình không có nền chuyển màu); ảnh nhỏ trên thẻ giữ nền chuyển màu như mẫu. Thêm nút "Dùng ảnh cấp sẵn" khi đã chọn ảnh riêng. "Chọn ảnh…" chỉ chọn ảnh, video lặp vẫn đặt được bằng khoá thử.
- Kiểm tra trước buổi nhóm là tấm mở dưới nút như cũ, rộng 760 khi có phòng phụ, không phải cửa sổ riêng. Các điểm khác của buổi nhóm nằm trên mục "Phòng phụ".
- "Xem hướng dẫn dự phòng" mở bảng năm bước ngay tại chỗ, rút từ `docs/huong-dan-phong-nhom-phu.md` mục 7.
- Khối "Nhật ký phòng phụ" chỉ hiện sau khi bấm "Nhật ký phòng phụ…"; quá 16 dòng thì cuộn riêng.


## G2: hộp Mở gói mang đi (2026-12-23, Phuoc chọn A)

Theo `plans/CHECKLIST.md` mục 4.10 gói G2. Tệp `bundle-open.html`; bản xem được: artifact https://claude.ai/artifact/L8MtPxMPgRkUC6bLePDyVK (bản chép ở `/mnt/project-files/mau-goi-mang-di/`). Dữ liệu theo `LibraryStore.inspectBundle` và `importBundle(at:resolutions:)`: ba ô số (sẽ thêm, giống hệt bỏ qua, trùng khác nội dung), mục trùng chọn từng dòng Giữ cả hai (mặc định), Thay bản này, Bỏ qua; mục đang lên màn không thay được; media đã có không chép lại; bản Kinh Thánh thiếu báo vàng chanh. Ba phương án: A một hộp xem trước (đề xuất), B hai bước, C hỏi chung một lần. Trạng thái: không trùng, mục trùng đang lên màn, đang nhập, đã nhập, gói hỏng. Chưa code giao diện tới khi Phuoc chọn.

## TP.7: ô Tên Hội Thánh (2026-12-23, Phuoc chọn A Cài đặt › Tương tác)

Tệp `settings-church-name.html`; bản xem được: artifact https://claude.ai/artifact/Emyuv39WHDR8FToQ6BG6tz. Một tên cho đầu trang phụ đề điện thoại và trang hội chúng, lưu theo máy; để trống thì chỉ hiện tên buổi nhóm; quá 48 ký tự thì đếm vàng chanh và gợi ý rút gọn. Ba chỗ đặt: A Cài đặt › Tương tác (đề xuất), B Cài đặt › Phiên dịch, C mục Chung mới. Không có ô đổi cổng (máy chủ web chung cố định 8717).

## T1.32: cửa sổ Soạn thảo hai chế độ Lời / Thiết kế (2026-12-30, Phuoc chọn C)

Tệp `editor-modes.html` (một tệp tự đứng, không dùng `tokens.css` để mở được trên điện thoại; màu lấy đúng bộ Bàn trộn); bản xem được: artifact https://claude.ai/artifact/537dAgHJX646UXmacjMmoP (bản chép ở `/mnt/project-files/soan-thao-gon/`). Đặc tả: `plans/giai-doan-1c/T1.32-soan-thao-hai-che-do.md`.

- Thanh trên cùng chọn "Hiện tại", A, B, C và bề rộng cửa sổ 1280 / 1512 / 1920; khối cửa sổ dựng ở bề rộng thật rồi thu nhỏ nguyên khối ("Vừa màn", "100%"). "Hiện tại" dựng lại từ mã ở `28bfcd4`, có nút "Chỉ chỗ lệch".
- C là phương án code: nút "Lời | Thiết kế" giữa thanh công cụ, cụm gập Thư viện và Thuộc tính nhớ riêng từng chế độ, bấm đúp thẻ trang ở lưới để sang Thiết kế. A và B giữ lại để đối chiếu, không code.
- Dòng đo dưới khối cửa sổ ghi cỡ khung vẽ và mức tăng so với hiện tại; số trong đặc tả lấy từ đó.
- Bảng "Không bỏ chức năng nào: dời đi đâu" trong mẫu là danh sách đối chiếu khi code.
- Cỡ thật khi code theo đặc tả mục 3 (đầu cột 40, lề 16, công tắc 26 × 15); mẫu chỉ minh hoạ bố cục, không phải nguồn số đo cho chữ và màu (theo `docs/ui-rules.md`).

## Ô Lớp kiểu nút pad (2026-12-30, Phuoc duyệt "Đặc tới cuối nút, nút pad")

Tệp `layer-pads.html`; bản xem được: artifact https://claude.ai/artifact/62Q1FsafnuFuGfTtK3MXkJ. Nút pad #2C2C30 không viền (trống #222225, chữ chìm), màu và sóng của dòng đang chạy ở Chương trình đặc tới cuối nút, tiến độ phát là phần màu lấp từ trái, kéo ngang để tua, F1 hết bề ngang, dòng Âm thanh có vạch sóng. Mẫu có so hai kiểu đuôi; bản code theo kiểu đặc. Phần Khoá trong mẫu (tắt nút xoá) không làm: Khoá chỉ chặn sửa chương trình.


## Đồng hồ thành bảng nổi dưới nút (`timers-popover.html`, 2026-12-30, Phuoc chọn A)

Phuoc 2026-12-30: "Bảng nổi cho đồng hồ đếm ngược luôn" (cùng kiểu bảng Kiểm tra, PR 670). Bản xem được: artifact https://claude.ai/artifact/SsHXi1asQajGeaMdfWgzmp. Ba phương án: A bảng nổi neo dưới nút, kéo đầu bảng ra thì tách thành cửa sổ nổi (đề xuất); B chỉ bảng nổi; C giữ cửa sổ nổi của `timers-dock.html`. Bảng rộng 380 nằm dưới nút Đồng hồ nên che ô Zoom ở dải màn hình (khổ 1180 che thêm nửa ô Màn nhắc), không che ô LED.

Phuoc chọn **A** cùng ngày (00:22 giờ VN 31/12): bảng nổi dưới nút, kéo đầu bảng ra thành cửa sổ nổi trên cùng.
