# Đối chiếu kế hoạch gốc với main và lộ trình kế tiếp (2026-12-16)

Lập bằng Fable 5.2 theo lời Phuoc 2026-12-16: "Fix cho xong hết các PR. Dò lại kế hoạch ban đầu và các tính năng nâng cao để tiếp tục lộ trình".

Cách dò: đọc `plans/CHECKLIST.md`, các đặc tả trong `plans/`, `docs/de-xuat.md`, `docs/doi-chieu-tinh-nang.md` (ĐC1 đến ĐC19), `plans/feedback-queue.md`; rồi đối chiếu với danh sách PR đã merge (tới #291) và tìm kiểu, tệp tương ứng trong mã trên `main` (`7f88292`). Dòng nào ghi "chưa thấy trong mã" nghĩa là tìm theo tên kiểu không ra; chưa chạy app để xác nhận. Số ngày là ước lượng, không phải số đo.

Tệp này là phần lập luận. Thứ tự và trạng thái chính thức vẫn ở `plans/CHECKLIST.md` (mục 3, 4.5, 4.7).

## 1. Kết luận ngắn

1. **Phần lớn kế hoạch gốc cho việc chiếu mỗi Chúa Nhật đã có trên main.** Giai đoạn 0, 1, phần lớn giai đoạn 4 (Zoom hai chiều qua Cầu nối, Sân khấu Zoom), phiên dịch AI, bố cục LED, dòng chảy buổi nhóm (ĐC1 đến ĐC8), remote web và phím gán được đều đã merge.
2. **Chỗ yếu nhất không phải thiếu tính năng mà là thiếu kiểm:** khoảng 40 hạng mục đã merge đang ghi "chờ thử tay" (mục 2). Mã chồng lên nhau nhanh hơn tốc độ thử.
3. **Ba việc nền tảng còn hở:** Màn chắn phía Mac (TR.3 PR 2, Phuoc đã chọn "làm ngay" 15/12 nhưng mới có lõi), CPU lúc đứng yên (T1.16, đo 12,8 đến 16,1% so với ngân sách 3%), mượt khi Zoom đang họp phần Mac (TR.7). Theo nguyên tắc Phuoc đặt 2026-12-01 (nền tảng trước, nâng cao sau), ba việc này đứng trước camera.
4. **Chưa có dòng mã nào:** camera, ghi hình, NDI, lõi âm thanh (bộ trộn), kéo góc, mặt nạ, ảnh thử, nền shader, đồng bộ nhiều máy, MIDI, OSC, Stream Deck, điều khiển đèn, trang tương tác hội chúng, tìm theo nghĩa, dò theo lời hát, nhập ProPresenter và EasyWorship, xuất PDF.

## 2. Đã merge, chỉ còn thử tay hoặc đo trên Mac

`CHECKLIST.md` mục 4 còn để `[ ]` cho các dòng này vì chưa thử tay; mã đã ở trên main.

| Nhóm | Hạng mục (PR) | Còn |
| --- | --- | --- |
| Màn Trực tiếp | T1.20 (#138, #140, #143), T1.21 (#144), T1.22 (#140), T1.23 (#223), T1.24 (#264), T1.25 (#267 đến #271, #282, #290) | Thử tay theo danh sách trong từng PR; T1.24 thiếu lệnh ⌘K cho tua |
| Dòng chảy buổi nhóm | TD.1, TD.2, TD.4, TD.5, TD.8 (#227, #236), TD.3 PR 2 (#228), TD.6 PR 2 (#229), TD.7 PR 2 (#230), TD.9 (#260, #262, #266) | Thử tay; TD.5 còn viên thuốc tên tiếng Việt và đo CPU; TD.8 còn PR 3 (mục 4) |
| Bố cục LED, soạn thảo | TB.2 PR 0, 1, 2, 4, 6 (#243, #246, #275, #277), TB.4 (#158, #226), T1.14 dải nháp (#275) | Thử tay |
| Zoom | TZ.4 PR 2 (#165, #173), TZ.7 (#173), TZ.8 và TZ.12 (#178, #180, #184), TZ.13a, TZ.13b, TZ.14 (#189, #192), TZ.15 PR 1, 2 (#211, #214), TZ.16 (#216, #235), TZ.17 (#221 đến #250), Cảnh khi bật Zoom (#276) | Thử phòng thật trọn buổi; TZ.16 cần mã truy cập chỉ đọc; đo 30 phút |
| Phiên dịch, AI | TP.2, TP.3b, TP.4, TP.8 (#107 đến #145, #195), TA.1 PR 3 (#175), TA.2 (#172) | TA.1 thử tay 10 bước và đo 30 phút; TA.2 thử tay |
| Độ bền, cài đặt | TR.2, TR.4 PR 2 (#196, #239), TR.6 PR 2 (#197, #231, #237, #238), TR.8 (#202), TC.1 (#148), TU.1 (#152, #182) | TR.6: máy ngủ rồi thức chưa thử; TU.1: thử quay về bản trước |
| Nhập, remote | TN.1 (#257), remote web và phím gán K1 đến X5 (#278 đến #289) | Thử tay; K3b đang ở PR 292 (thread khác) |

**Dòng trạng thái đã cũ trong CHECKLIST mục 4 (sửa trong cùng PR với tệp này):** TR.8 ghi "PR mở" (đã merge #202); TD.3 PR 2 ghi "PR mở" (đã merge #228); TZ.17 ghi "PR 1 (đang mở)" (đã merge #221, #245, #248, #250); TB.4 PR 2 ghi "đang ở PR" (đã vào main qua #226); TB.2 PR 6 ghi "PR mở" (đã merge #277); T1.14 dải nháp ghi "PR mở" (đã merge #275).

## 3. Mức hoàn thành theo giai đoạn gốc (ước lượng lại)

| Giai đoạn | 01/12 | 16/12 | Đã có trên main | Còn thiếu |
| --- | --- | --- | --- | --- |
| 0. Nền móng | 100% | 100% | Đủ | |
| 1. MVP | 90% | 95% | Đủ chức năng | Nghiệm thu T1.11a trên Mac mini, T1.13 (chờ tệp 2010), T1.15 PR 2, T1.16, 9 bài hướng dẫn |
| 2. Đa đầu ra và LED | 25% | 60% | Cảnh đầu ra có vùng, trình soạn kéo thả có nháp và hoàn tác, vùng xem chính, đồng hồ, lời nhắn, màn nhắc tuỳ chỉnh, lớp Clip, lớp phủ, bộ lọc vùng | Kéo góc, mặt nạ, ảnh thử, nền shader (ĐC9), thêm lớp ảnh và logo trong cảnh (TB.3 PR 3), vùng riêng của màn nhắc trong trình soạn |
| 2b. Đồng bộ nhiều máy | 5% | 5% | Hợp đồng lõi (`revision`) | Toàn bộ; ĐC12 máy dự phòng nóng |
| 3. Nguồn vào và âm thanh | 10% | 25% | Bắt cửa sổ, ứng dụng, màn hình; lớp Âm thanh cơ bản; chọn thiết bị và cặp kênh cho tiếng Zoom | Camera, card thu hình, NDI, khoá màu, lõi âm thanh (bộ trộn, cặp kênh cho tiếng clip), ghi hình, ĐC10, ĐC11 phần nguồn vào |
| 4. Zoom và tương tác | 30% | 80% | Cửa sổ phát, camera ảo, Cầu nối Meeting SDK, Sân khấu, hình và tiếng hai chiều, tự vào phòng | Trang tương tác hội chúng; Cầu nối Lưới 1 (trên 16 camera); một buổi chạy trọn để bỏ hẳn ứng dụng Zoom |
| 5. Remote | 0% | 50% | Remote web, ghép thiết bị, phím gán được (ĐC13 phần phím) | MIDI, OSC, Stream Deck, API cho bên ngoài, ĐC14 phát sự kiện và gửi lệnh ra thiết bị |
| 6. Nhập nâng cao | 0% | 30% | PPTX (lấy lời, giữ hình), loạt ảnh, OpenLyrics, PDF, lời thuần | ProPresenter, EasyWorship, SongSelect, ChordPro, ĐC19 xuất ảnh và PDF |
| 7. AI | 15% | 60% | Phiên dịch hai chiều, phụ đề LED và Zoom, dịch theo bối cảnh trang, gợi ý câu Kinh Thánh, trợ lý soạn, AI song ngữ | Trang phụ đề điện thoại phần Mac (TP.7 PR 2), tìm theo nghĩa, dò theo lời hát, ĐC17, TA.1 PR 4 |
| 8. Mở rộng và phát hành | 10% | 45% | Ký, notarize, tự cập nhật, phát hành qua CI (0.9.15) | Lớp web, kịch bản, tách tiến trình dựng hình |

## 4. Việc dở: đã có lõi hoặc đặc tả, còn phần chưa code

| # | Việc | Có rồi | Còn | Nơi làm, ước lượng |
| --- | --- | --- | --- | --- |
| D1 | **TR.3 Màn chắn** | Lõi `CurtainKit` (#244), đặc tả | PR 2 Mac: tiến trình `TrinhChieuCurtain`, vùng nhớ chung, tự mở lại. Chưa thấy trong `App/`, `Extensions/` | Mac, 3 ngày |
| D2 | **T1.16 CPU lúc đứng yên** | `SceneActivity.isStatic` (#102) | Đo tách phần, gắn vào `FramePacer` và ô xem trước | Mac, 2 đến 3 ngày |
| D3 | **TR.7 Mượt khi Zoom đang họp** | `BroadcastPacing`, `MeetingLoad` (#102) | Gắn vào vòng vẽ Cửa sổ phát và hàng đợi nền, công cụ đo, ma trận đo. `BroadcastPacing` chưa được gọi ở đâu ngoài lõi | Mac, 2 ngày + buổi đo |
| D4 | TR.5 Chạy thử dài 3 đến 4 giờ | | Toàn bộ (Phuoc dặn để sau) | Mac mini, hội trường |
| D5 | TP.7 Trang phụ đề điện thoại | Lõi `CaptionWeb` (#72); tầng mạng `LocalWebServer` vừa có từ remote web | Nối `CaptionBroadcastHub` vào app, mã QR, công tắc ở Phiên dịch. `App/` chưa dùng `CaptionWeb` | Mac, 1,5 ngày (rẻ hơn dự tính vì dùng chung tầng mạng) |
| D6 | TP.6 Phụ đề gốc của Zoom (nút CC) | Lõi `ZoomCaptionSender` (#146, #255) | Ô dán mã và công tắc trong app; thử với cuộc họp thật. Chưa thấy nối trong `App/` | Mac, 1 ngày |
| D7 | TP.5 PR 2, TP.0 phần còn lại | Phụ đề đã lên LED bằng lớp hiệu ứng | Bộ đệm hình dòng chữ và đo dưới tải; đo Soniox, Deepgram, Speechmatics | Mac 1,5 ngày; TP.0 chỉ làm nếu Gemini không đạt |
| D8 | T1.19 Khi phát hết | Lõi, tín hiệu hết video (#150) | Giao diện theo mẫu bổ sung (chờ Phuoc xem mẫu), danh sách phát video "Phát tiếp mục kế", quét bù `hasAudio`, đo nối clip không nháy đen | Mẫu 0,5 ngày; Mac 2 ngày |
| D9 | T1.18 Lớp Âm thanh | Bộ phát, hàng chờ, F4 | Thanh tiến độ; ô chọn nhạc của mục (TD.9 đã đóng phần lớn) | Mac, 1 ngày |
| D10 | TB.3 PR 3 Thêm lớp trong Cảnh đầu ra | Mô hình và dựng hình (#67, #68); bảng Hiệu ứng, Thêm vùng | Nút "Thêm lớp" ảnh, logo, mảng màu; giao diện cắt, lật. Chờ Phuoc xem mẫu bổ sung | Mẫu 0,5 ngày; Mac 2 ngày |
| D11 | T1.15 PR 2 Sửa sau nghiệm thu | Lệnh tắt tiếng (#58) | Xoá bài hát trong app (chưa thấy lệnh trong mã), chỉ báo khung hình khi đứng yên, các mục thấp ở `feedback-queue.md` | Mac, 1,5 ngày |
| D12 | TD.8 PR 3 | Kiểm tra trước buổi nhóm (#227) | Chữ tràn ô, màn sai tần số, ứng dụng khác chiếm CPU | Mac, 1,5 ngày |
| D13 | Cặp kênh cho tiếng clip trên Wing (đề xuất 21, Phuoc 11/12) | Chọn cặp kênh cho tiếng Zoom | Cần đặc tả: `AVPlayer` không chọn kênh được, phải qua `AVAudioEngine` | Đặc tả 0,5 ngày; Mac 3 ngày |
| D14 | TZ.15 PR 3 Cầu nối Lưới 1 | Ngân sách luồng, lưới 16 ô | Chỉ làm khi thường có trên 12 người bật camera (câu chờ Phuoc) | Mac, 3 ngày |
| D15 | T1.14 PR 3, PR 5; TB.2 PR 7 | Một cửa sổ soạn, dải nháp | Nhiều cửa sổ soạn (tối đa 3), nền "Hình đang chiếu". **Phuoc chọn để sau 2026-12-16** | Mac, 5 đến 6 ngày |
| D16 | Mảng TL Điều khiển đèn | Kế hoạch gọn, đặc tả TL.0 đến TL.2 | Toàn bộ mã; chờ Phuoc chọn dây USB-DMX. **Phuoc dặn xếp sau** | Linux 9,5 ngày; Mac 6,5 ngày |
| D17 | T1.11b 9 bài hướng dẫn trong app | 2 bài trợ giúp Zoom | 9 bài; làm khi giao diện thôi đổi | Sonnet 5.5, 2 ngày |

## 5. Chưa bắt đầu: phần nâng cao của kế hoạch gốc và ĐC9 đến ĐC19

Cột "Hợp với Hội Thánh" là nhận định của tôi theo thiết bị Phuoc đã cho biết (Mac mini M4 ba màn, LED qua bộ xử lý HDMI, Wing 48, Zoom Workplace Pro, camera FX30).

| # | Tính năng | Nguồn | Hợp với Hội Thánh | Ước lượng | Ghi chú |
| --- | --- | --- | --- | --- | --- |
| N1 | **Camera làm Nguồn vào** (USB, card thu HDMI) | Giai đoạn 3 | Cao: Phuoc đã nêu "ghép camera FX30 + lời lên Zoom" | 4 đến 5 ngày | `InputFrameHub` nhận mọi nguồn khung nên chỉ thêm một nguồn `AVCaptureDevice`; cắm lại tự nhận theo quy tắc độ bền |
| N2 | **Ghi hình** một đầu ra kèm tiếng | Giai đoạn 3 | Cao: lưu bài giảng, đăng lại | 5 đến 6 ngày | Mã hoá phần cứng; phải đo tải khi Zoom đang họp; tệp ghi không hỏng khi app sập |
| N3 | ĐC11 chỉnh hình từng nguồn vào, ĐC10 mốc trên video | Giai đoạn 3 | Vừa | 2 + 3 ngày | ĐC11 dùng lại bộ lọc vùng đã vẽ trong shader |
| N4 | Lõi âm thanh: bộ trộn, EQ | Giai đoạn 3 | Thấp: Wing đã lo trộn | 8 ngày trở lên | Đề nghị chỉ làm D13 và tiếng cho ghi hình, bỏ bộ trộn |
| N5 | NDI, khoá màu, ĐC15 kênh trong suốt, ĐC16 Syphon, đề xuất 12 card xuất hình | Giai đoạn 3 | Thấp: chưa có bàn trộn hình rời | | Cần thư viện ngoài chưa duyệt; giữ ngoài lộ trình tới khi có thiết bị |
| N6 | Ảnh thử (lưới, thang màu, viền khung) | Giai đoạn 2 | Cao khi lắp đặt LED | 1 ngày | Rẻ, nên gộp vào chặng độ bền |
| N7 | ĐC9 Nền sinh bằng shader | Giai đoạn 2 | Vừa: nhẹ máy hơn video nền khi Zoom đang họp | 3 ngày | |
| N8 | Kéo góc, mặt nạ | Giai đoạn 2 | Thấp: LED qua bộ xử lý, không chiếu lệch | 5 ngày | Chỉ cần khi dùng máy chiếu đặt lệch |
| N9 | Đồng bộ nhiều máy (2b), rồi ĐC12 máy dự phòng nóng | Phuoc 26/11 | Vừa: Mac mini base tối đa 3 màn | 15 đến 20 ngày | `LocalWeb` và `ControlWeb` của remote web là nền cho giao thức nút; cần kế hoạch Fable riêng |
| N10 | Trang tương tác hội chúng | Giai đoạn 4 | Vừa | 5 ngày | Dùng chung `LocalWeb`; cần mẫu `design/` cỡ 390 / 820 / 1280 |
| N11 | MIDI, OSC, Stream Deck; ĐC14 gửi lệnh ra thiết bị | Giai đoạn 5 | Vừa: bảng hành động K1 đã sẵn cho mọi loại nút | 6 ngày | ĐC14 chờ biết thiết bị (máy chiếu PJLink, camera quay quét) |
| N12 | Tìm theo nghĩa, dò theo lời hát, ĐC17 ghi nhịp chuyển trang | Giai đoạn 7 | Vừa | 4 + 6 + 3 ngày | Dò lời hát kém khi có nhạc (số đo TP.0); tìm theo nghĩa cần mô hình nhúng |
| N13 | TA.1 PR 4 diễn ý bằng AI; đề xuất 17 xuất lời và bản dịch có mốc giờ; đề xuất 29 tự nhận người nói | AI | Vừa | 2 + 2 + 4 ngày | TA.1 PR 4 chờ số đo; đề xuất 17 đã có một nửa (tệp lời tự ghi) |
| N14 | Nhập ProPresenter, EasyWorship, SongSelect, ChordPro; ĐC19 xuất ảnh, PDF | Giai đoạn 6 | Thấp, trừ khi Hội Thánh có kho bài cũ | 2 đến 3 ngày mỗi định dạng | Cần tệp mẫu thật |
| N15 | Lớp web, kịch bản, tách tiến trình dựng hình (phương án B chống crash) | Giai đoạn 8 | Thấp tới vừa | 10 ngày trở lên | Tách tiến trình chỉ xét lại nếu Màn chắn không đủ |
| N16 | Đề xuất 2 màn xem lại Nhật ký buổi nhóm; 8 màn xử lý xung đột; 9 dọn media; 10 tự xuất gói mang đi | `docs/de-xuat.md` | Vừa | 1 đến 3 ngày mỗi mục | Dữ liệu nhật ký đã ghi từ T1.3 |
| N17 | ĐC18 phát trực tiếp YouTube, Facebook | Ngoài lộ trình | Chờ Phuoc | 5 ngày | Giả định chỉ dùng Zoom (CHECKLIST mục 6 dòng 3) |

## 6. Ba phương án thứ tự

**A. Camera ngay (đúng nguyên văn thứ tự Phuoc duyệt 15/12).** Mac và Linux cùng chuyển sang camera và ghi hình.
- Ưu: có tính năng mới sớm nhất; đúng lời đã duyệt.
- Khuyết: chồng thêm mã lên khoảng 40 hạng mục chưa thử tay; Màn chắn (Phuoc chọn "làm ngay") tiếp tục dở; ghi hình và camera làm máy nặng thêm trong khi CPU lúc đứng yên còn gấp 4 đến 5 lần ngân sách.

**B. Dừng tính năng, chỉ chốt.** Thử tay hết, làm xong độ bền, rồi mới sang camera.
- Ưu: chắc nhất.
- Khuyết: chuỗi Linux đứng không khoảng một tuần (trái lời "chuỗi Linux luôn có task"); camera lùi một tuần.

**C. Hai chuỗi song song (khuyến nghị, đang làm theo).** Chuỗi Mac: nghiệm thu gộp rồi độ bền còn hở. Chuỗi Linux: kế hoạch camera và ghi hình (Fable 5.2) rồi phần lõi; khi chuỗi Mac xong độ bền thì nối camera vào app.
- Ưu: không chuỗi nào đứng; camera vẫn khởi động ngay (kế hoạch và lõi không cần Mac); phần Mac của camera đặt lên nền đã đo nhẹ máy và có Màn chắn; giữ đúng cả hai lời Phuoc (thứ tự 15/12 và "nền tảng trước" 01/12).
- Khuyết: phần camera thấy được trên màn chậm hơn A khoảng 5 đến 6 ngày Mac; hai chuỗi cùng lúc tốn hạn mức hơn B.

## 7. Thứ tự đề xuất (phương án C)

| Chặng | Chuỗi Mac | Chuỗi Linux | Xong khi |
| --- | --- | --- | --- |
| **K0** (đang chạy, thread khác) | PR 292 (K3b), PR 288 | | Không còn PR mở |
| **K1 Nghiệm thu gộp** | Trước hết lọc theo dùng thật (Phuoc 2026-12-16: "tôi đã thử nghiệm dùng app cho giờ nhóm rồi"): mục đã chạy trong buổi nhóm thật không lỗi thì ghi Đạt, căn cứ lời Phuoc, Nhật ký buổi nhóm và `incidents.jsonl`; chỉ phần chưa dùng tới mới thử. Một kịch bản thử tay gộp theo dòng chảy một buổi nhóm (thay khoảng 40 danh sách rời): phần tự chạy được qua Remote Control thì thread Mac chạy, phần cần mắt và tai thì gom thành một lần cho Phuoc (khoảng 45 phút); sửa lỗi tìm ra; D11 | Soạn kịch bản gộp từ các danh sách thử tay trong PR; sửa dòng cũ trong CHECKLIST | Mỗi hạng mục ở mục 2 có kết quả Đạt hoặc có PR sửa |
| **K2 Độ bền còn hở** | D1 Màn chắn, D2 CPU đứng yên, D3 mượt khi Zoom họp, N6 ảnh thử | Kế hoạch camera và ghi hình (Fable 5.2), gồm D13 cặp kênh tiếng clip; đặc tả; lõi (mô hình nguồn camera, kế hoạch ghi, test tệp ghi dở) | CPU đứng yên trong ngân sách hoặc có ngưỡng mới Phuoc duyệt; kill -9 mà LED không đen |
| **K3 Camera và ghi hình** | N1 camera, cảnh "camera + lời" gửi Zoom, N2 ghi hình, D13 | Lõi D5, D6 (đã có), mẫu D8, D10 cho Phuoc duyệt | Chiếu camera lên LED và Zoom, ghi trọn một buổi không rớt khung quá ngưỡng |
| **K4 Việc dở dùng hằng tuần** | D5 trang phụ đề điện thoại, D6 nút CC Zoom, D8, D9, D10, D12, D7 | N3 lõi ĐC10, ĐC11; N13 | Mục 4 hết dòng D5 đến D12 |
| **K5 AI và tiện ích** | Giao diện của N12, N13, N16 | N12 lõi, N7 nền shader (phần mô tả cảnh), N16 lõi | Theo từng đặc tả |
| **K6 Theo điều kiện** | D16 đèn (khi có dây), D15 nhiều cửa sổ soạn, D14 Lưới 1, N11 nút cứng (khi có thiết bị) | Lõi tương ứng | Phuoc mở từng mục |
| **K7 Lớn, cần kế hoạch riêng** | N9 đồng bộ nhiều máy và ĐC12, N10 trang tương tác, N15 | Kế hoạch Fable trước | |
| Ngoài lộ trình | N4 bộ trộn, N5, N8, N14, N17 | | Mở lại khi có thiết bị hoặc nhu cầu |

Xen suốt: T1.11a nghiệm thu trên Mac mini và TR.5 chạy thử dài khi Phuoc có buổi ở hội trường; T1.13 khi có tệp Bản Hiệu Đính 2010; T1.11b bài hướng dẫn sau K4.

## 8. Câu cần Phuoc trả lời (không chặn K1, K2)

Dùng cho kế hoạch camera và ghi hình; chưa trả lời thì theo khuyến nghị.

1. FX30 nối vào Mac bằng gì: USB (máy tự thành webcam) hay HDMI qua card thu? Khuyến nghị: hỗ trợ cả hai vì cùng một đường `AVCaptureDevice`; đo trễ trên máy thật rồi chọn.
2. Ghi hình cái gì: hình gửi Zoom (camera kèm lời), Màn LED, hay camera sạch? Khuyến nghị: ghi "hình gửi Zoom" trước vì đó là bản người xem từ xa thấy; một luồng ghi để nhẹ máy.
3. Ghi vào đâu: ổ trong, ổ ngoài hay NAS? Khuyến nghị: ổ trong hoặc ổ ngoài, chép sang NAS sau buổi nhóm (ghi thẳng NAS dễ rớt khung khi mạng chậm).
4. Buổi nhóm thường có bao nhiêu người bật camera trên Zoom (quyết D14)?
5. Đã chọn dây USB-DMX chưa (mở D16)?
