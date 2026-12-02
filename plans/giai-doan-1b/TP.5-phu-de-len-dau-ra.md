# TP.5 Phụ đề lên đầu ra

**Model:** Opus 5.5 · **Phụ thuộc:** TP.1 PR 2 (lớp phụ đề trong `SceneResolver`, đã merge), TP.4 PR 2 (bảng Phiên dịch), TZ.1 PR 2 (Cửa sổ phát, đã merge), TP.3b PR 1b (sửa dòng tại chỗ) · **Ước lượng:** PR 1 lõi 1 ngày, PR 2 Mac 2 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt 4), đo lại trên Mac mini ở đợt hội trường · **Chia PR:** hai PR. Không thêm thư viện.

Lõi đã vẽ được phụ đề (ba kiểu Dải ngang, Chữ viền, Khối; bật theo từng đầu ra; mỗi đầu ra một ngôn ngữ). Task này lo phần còn lại để phụ đề **chạy thật suốt một buổi nhóm**: chữ đổi vài lần mỗi giây mà đầu ra không rớt khung, dòng bị sửa không làm chữ nhảy, và người trực chọn kiểu cho từng nơi.

## 1. Vấn đề và phương án

Chữ bài hát đổi vài chục lần mỗi buổi. Phụ đề đổi **2 đến 4 lần mỗi giây, liên tục cả giờ**. Mỗi lần đổi là dàn chữ lại và vẽ chữ thành hình. Trên Mac mini M4 base đang gánh ba màn, Zoom và Chrome, đây là nguồn rớt khung mới lớn nhất của phiên dịch.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Giữ nguyên: mỗi khung phụ đề mới dựng lại cả lớp chữ | Không thêm mã | Mỗi lần sửa một từ là vẽ lại mọi dòng; dễ vượt ngân sách khung dưới tải |
| **B. Vẽ theo dòng, có bộ nhớ đệm: mỗi dòng phụ đề là một hình riêng, khoá theo (chữ, kiểu, bề rộng, cỡ); dòng không đổi thì dùng lại; vẽ ở nền, vòng dựng hình chỉ đổi hình khi dòng mới đã sẵn** | Chi phí mỗi lần cập nhật chỉ còn một dòng; dòng cũ trượt lên không phải vẽ lại; vòng dựng hình không bao giờ chờ chữ | Thêm một bộ nhớ đệm phải có trần và dọn |
| C. Bản đồ ký tự (glyph atlas) vẽ chữ ngay trên GPU | Nhanh nhất về lâu dài | Dấu tiếng Việt chồng tầng cần dàn chữ đầy đủ; viết lại đường chữ đang chạy tốt; 5 ngày trở lên |

**Chọn B.** C chỉ xét lại nếu số đo của B không đạt.

## 2. PR 1 (Linux): lõi

- **Dòng ổn định:** `SceneResolver` cho mỗi dòng phụ đề một `RenderItem` riêng với định danh bền lấy từ `CaptionLine.id` (kiểm lại hiện trạng; nếu đang gộp các dòng thành một mục chữ thì tách). Dòng bị sửa (`revise`) giữ nguyên định danh và vị trí; dòng mới đẩy các dòng cũ lên đúng một bậc. Không đổi hợp đồng `RenderScene` nếu định danh mục đã đủ; nếu buộc phải thêm trường thì dừng và báo (tệp nguy hiểm).
- **Nhịp cập nhật ra đầu ra:** `CaptionOutputPacer` (kiểu giá trị): gộp các khung phụ đề tới dồn dập thành tối đa 4 lần đổi cảnh mỗi giây cho mỗi đầu ra (đặt được 2 đến 8); dòng mới hoàn toàn được đi ngay, chỉ các lần sửa liên tiếp của cùng một dòng mới bị gộp. Lý do: mắt đọc không kịp hơn thế, còn vòng dựng hình thì đỡ việc.
- **Chuyển cảnh của phụ đề:** dòng mới hiện bằng mờ dần 120 ms, dòng bị sửa đổi chữ tức thì (không mờ, để không nháy), dòng hết hạn mờ đi 300 ms. Phụ đề không bao giờ dùng hiệu ứng chuyển cảnh của trang chiếu và không bao giờ kích hoạt lại hiệu ứng đó (test: đổi phụ đề khi trang đang đứng yên, cảnh của trang không có `transition` mới).
- **Tự xoá:** dòng cuối giữ trên màn tối đa 6 giây sau khi không còn chữ mới (đã có trong lõi phụ đề; thêm test nối với `CaptionOutputPacer`); Tắt và Tạm dừng xoá ngay.
- **Ngân sách dòng theo kiểu và cỡ vùng:** Dải ngang và Chữ viền 2 dòng; Khối lấy số dòng theo chiều cao vùng `captions` của Cảnh đầu ra (đã có ở TP.1 PR 2: kiểm và thêm test biên với vùng rất thấp, rất hẹp, cỡ 0).
- Test: 1.000 khung phụ đề ngẫu nhiên có hạt giống (thêm, sửa, hết hạn) cho ra định danh ổn định, không dòng nào đổi vị trí trừ khi có dòng mới; bộ gộp nhịp không bao giờ làm mất dòng mới và không để dòng cuối cùng kẹt ở bản cũ; ảnh chụp cảnh cho ba kiểu ở 1920×1080 và một khung LED dị hình. Ảnh chụp cảnh hiện có của trang chiếu không đổi.

## 3. PR 2 (Mac): dựng hình, đo, nối giao diện

- **Bộ đệm hình dòng chữ** trong lõi dựng hình: khoá (chữ, kiểu, cỡ, bề rộng, tỉ lệ điểm ảnh); trần 64 dòng hoặc 48 MB cho mỗi đầu ra, bỏ theo thứ tự lâu không dùng; xoá sạch khi Tắt phiên dịch. Vẽ dòng ở hàng đợi nền ưu tiên thấp hơn vòng dựng hình; **vòng dựng hình không bao giờ chờ**: dòng chưa vẽ xong thì khung đó chưa có dòng ấy, khung sau có.
- **Thời hạn:** một dòng vẽ quá 100 ms thì bỏ, ghi cảnh báo một lần mỗi phút (không dồn cảnh báo); chữ lạ không có trong font dùng font dự phòng của hệ thống, không sập.
- **Kiểu theo từng nơi:** bảng Phiên dịch và tab Cài đặt chọn kiểu cho từng đầu ra theo `design/captions-output.html` và mẫu Cài đặt đã duyệt (gọi `setCaptionStyle`); kiểu Khối đặt vị trí ở trình soạn Cảnh đầu ra (TB.2, không thuộc task này: chưa có TB.2 thì Khối dùng vùng mặc định). Chỗ nào mẫu chưa có thì dừng và hỏi.
- **Cửa sổ phát và camera ảo:** phụ đề trên Cửa sổ phát theo ngôn ngữ của "Cửa sổ phát và Zoom"; khi TZ.2 có, camera ảo dùng cùng cảnh của Cửa sổ phát nên không cần mã riêng (ghi một test tay khi TZ.2 xong).
- **Màn hình nhắc:** phụ đề ở vùng riêng theo Cảnh đầu ra của màn nhắc, không che dòng kế tiếp và đồng hồ.
- **Bỏ menu "Gỡ lỗi" phụ đề thử** khỏi đường mặc định: giữ lại sau biến môi trường, vì đã có phiên dịch thật.
- **Đo (bắt buộc, ghi vào mô tả PR và `docs/ket-qua-ban-thu-phien-dich.md`):** dùng `caption-replay` phát hai bản ghi của Phuoc ở tốc độ thật trong 10 phút, video nền đang chạy, Zoom đang họp và chia sẻ Cửa sổ phát, Chrome mở:
  1. Khung rớt mỗi phút của đầu ra chính, so với cùng tải khi tắt phụ đề.
  2. Thời gian vẽ một dòng (p50, p95).
  3. Trễ từ lệnh `updateCaptions` tới khung có chữ trên màn (p50, p95).
  4. Bộ nhớ đầu và cuối 10 phút.

### Danh sách thử tay trên Mac

1. Bật phụ đề trên Đầu ra chính kiểu Dải ngang, phát bản ghi tiếng Anh: chữ tiếng Việt lên từng cụm, dòng cũ trượt lên một bậc, không nháy.
2. Một cụm bị sửa: chữ của đúng dòng đó đổi, các dòng khác đứng yên.
3. Đổi sang Chữ viền rồi Khối khi đang chạy: đổi ở câu kế, không khựng video nền.
4. Bật phụ đề tiếng Anh trên Cửa sổ phát và tiếng Việt trên Đầu ra chính cùng lúc: mỗi nơi đúng ngôn ngữ.
5. Đang chiếu bài hát có hiệu ứng hoà tan, phụ đề vẫn chạy: sang trang hoà tan bình thường, phụ đề không hoà tan theo.
6. Tạm dừng: phụ đề biến mất ngay ở mọi nơi; Tiếp tục: có lại ở câu kế.
7. Ngừng nói 10 giây: dòng cuối tự mờ đi sau khoảng 6 giây.
8. Đưa vào một dòng có chữ Hán, biểu tượng cảm xúc và dấu tiếng Việt chồng tầng (từ menu thử): không sập, không ô vuông trừ ký tự thật sự không có font.
9. Rút màn LED khi phụ đề đang chạy rồi cắm lại: phụ đề trở lại cùng hình trong 2 giây.
10. Chạy 30 phút: bộ nhớ tăng không quá 30 MB.

## 4. Tiêu chí nghiệm thu

1. Test PR 1 xanh ở `core` và `tsan`; ảnh chụp cảnh cũ không đổi.
2. Dưới tải nêu ở mục 3, bật phụ đề **không làm khung rớt của đầu ra chính tăng quá 1 khung mỗi phút** so với khi tắt (đề xuất của đặc tả này; ngưỡng tuyệt đối vẫn là tiêu chí hai mức Phuoc đã duyệt, không đổi). Vẽ một dòng p95 dưới 8 ms; trễ `updateCaptions` tới màn p95 không quá 3 khung.
3. Mười bước thử tay đạt trên MacBook; số đo lặp lại trên Mac mini M4 ở đợt hội trường (không chặn merge).
4. `plans/CHECKLIST.md`; `.changes/tp5-loi-nhip-phu-de.md`, `.changes/tp5-phu-de-len-dau-ra.md` (`minor`).

## 5. Không làm trong task này

Bản đồ ký tự trên GPU, phụ đề hai ngôn ngữ chồng nhau trên cùng một đầu ra, chữ chạy ngang kiểu bản tin, kéo đặt Khối (TB.2), thẻ mã QR trên đầu ra (TP.7 PR 2), phụ đề gốc của Zoom (TP.6).
