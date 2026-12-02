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

- **Quyết định hợp đồng (2026-12-02, sau khi luồng code rà hiện trạng):** `CaptionFrameSnapshot` chỉ mang chữ, `SceneResolver.captionLayer` đang nối các dòng thành một `RenderItem.text`, và `RenderItem` không có định danh. Ba hướng đã cân:

  | Hướng | Ưu | Khuyết |
  | --- | --- | --- |
  | Thêm định danh vào `RenderItem` | Lõi dựng hình biết đúng dòng nào mới, dòng nào bị sửa | Sửa `RenderScene.swift` (tệp nguy hiểm) và mọi ảnh chụp cảnh chỉ để phục vụ hiệu ứng mờ |
  | Thêm định danh dòng vào `CaptionFrameSnapshot` | Chỉ cộng thêm | Đổi JSON của lệnh `updateCaptions`; lõi dựng hình vẫn không thấy định danh vì nó chỉ nhận `RenderScene`, nên không giải được việc mờ theo dòng |
  | **Không đổi hợp đồng nào: tách mỗi dòng thành một `RenderItem.text`; bộ gộp nhịp đứng ở `LiveCaption`, nơi `CaptionFrame` đã có `CaptionLine.id`; bỏ hiệu ứng mờ theo dòng** | Không đụng tệp nguy hiểm, không đổi JSON của lệnh; bộ đệm hình khoá theo chữ nên dòng cũ trượt lên vẫn dùng lại hình; chữ hiện tức thì là cách phụ đề chuyên nghiệp vẫn làm và đúng mẫu `design/captions-output.html` đã duyệt (mẫu không có mờ) | Dòng mới không mờ dần vào; nếu sau này Phuoc muốn thì mở task riêng thêm định danh vào `RenderItem` |

  **Chọn hướng thứ ba.** `CaptionFrameSnapshot`, `ShowCommand`, `RenderScene` giữ nguyên.
- **Mỗi dòng một mục chữ:** với Dải ngang và Chữ viền, `captionLayer` phát mỗi dòng một `RenderItem.text` trong một ô riêng: cao `cỡ chữ × lineHeight`, rộng bằng vùng chữ, cả nhóm ô căn giữa theo chiều dọc trong vùng phụ đề (hình cho ra phải trùng cách nối dòng hiện nay trong sai số làm tròn: có test so khung của từng ô với 1, 2 dòng). Dòng đã được `CaptionComposer` cắt theo ngân sách ký tự nên mỗi ô là một hàng; ô dùng `AutoFit` thu nhỏ tới 0,7 làm lưới an toàn cho vùng hẹp. Dòng bị sửa đổi chữ tại đúng ô của nó; dòng mới làm các dòng cũ lên một ô. **Kiểu Khối giữ một mục chữ nối dòng như hiện nay** vì nó cần xuống dòng và thu nhỏ chung trong một vùng tự do; nếu số đo PR 2 cho thấy Khối vượt ngân sách thì báo, không tự đổi.
- **Nhịp cập nhật ra đầu ra:** `CaptionOutputPacer` (kiểu giá trị, ở `LiveCaption`, nhận `CaptionFrame` và giờ, trả khung được phép đi tiếp; nơi gọi đổi sang `snapshot` rồi gửi `updateCaptions` như cũ): tối đa 4 lần đổi mỗi giây (đặt được 2 đến 8); khung có `CaptionLine.id` chưa từng thấy ở bất kỳ ngôn ngữ nào thì đi ngay; khung chỉ sửa chữ của các dòng đã thấy thì bị gộp, và khung cuối cùng luôn được phát khi hết khoảng chờ (cần một lần `tick`). Khung rỗng (Tắt, Tạm dừng, tự xoá) đi ngay. Lý do: mắt đọc không kịp hơn thế, còn vòng dựng hình thì đỡ việc.
- **Chuyển cảnh của phụ đề:** chữ hiện và đổi tức thì, không mờ. `contentID` của lớp phụ đề giữ cố định theo nơi hiện như hiện nay, nên đổi chữ không bao giờ kích hoạt hiệu ứng chuyển cảnh của trang chiếu (test: đổi phụ đề khi trang đang đứng yên, `contentID` mọi lớp không đổi). Lớp phụ đề xuất hiện hay biến mất theo đúng hành vi lớp hiện có của lõi dựng hình; PR 2 ghi lại hành vi đó trong mô tả PR, không thêm hiệu ứng mới.
- **Tự xoá:** dòng cuối giữ trên màn tối đa 6 giây sau khi không còn chữ mới (đã có trong lõi phụ đề; thêm test nối với `CaptionOutputPacer`); Tắt và Tạm dừng xoá ngay.
- **Ngân sách dòng theo kiểu và cỡ vùng:** Dải ngang và Chữ viền 2 dòng; Khối lấy số dòng theo chiều cao vùng `captions` của Cảnh đầu ra (đã có ở TP.1 PR 2: kiểm và thêm test biên với vùng rất thấp, rất hẹp, cỡ 0).
- Test: 1.000 khung phụ đề ngẫu nhiên có hạt giống (thêm, sửa, hết hạn) đi qua bộ gộp nhịp rồi `SceneResolver`: số mục chữ bằng số dòng, không dòng nào đổi ô trừ khi có dòng mới hoặc dòng cũ rời khung; bộ gộp nhịp không bao giờ làm mất dòng mới và không để dòng cuối cùng kẹt ở bản cũ; ảnh chụp cảnh cho ba kiểu ở 1920×1080 và một khung LED dị hình. Ảnh chụp cảnh hiện có của trang chiếu không đổi.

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
5. Đang chiếu bài hát có hiệu ứng hoà tan, phụ đề vẫn chạy: sang trang hoà tan bình thường, phụ đề không hoà tan theo; chữ phụ đề hiện tức thì, không nháy.
6. Tạm dừng: phụ đề biến mất ngay ở mọi nơi; Tiếp tục: có lại ở câu kế.
7. Ngừng nói 10 giây: dòng cuối tự biến mất sau khoảng 6 giây.
8. Đưa vào một dòng có chữ Hán, biểu tượng cảm xúc và dấu tiếng Việt chồng tầng (từ menu thử): không sập, không ô vuông trừ ký tự thật sự không có font.
9. Rút màn LED khi phụ đề đang chạy rồi cắm lại: phụ đề trở lại cùng hình trong 2 giây.
10. Chạy 30 phút: bộ nhớ tăng không quá 30 MB.

## 4. Tiêu chí nghiệm thu

1. Test PR 1 xanh ở `core` và `tsan`; ảnh chụp cảnh cũ không đổi.
2. Dưới tải nêu ở mục 3, bật phụ đề **không làm khung rớt của đầu ra chính tăng quá 1 khung mỗi phút** so với khi tắt (đề xuất của đặc tả này; ngưỡng tuyệt đối vẫn là tiêu chí hai mức Phuoc đã duyệt, không đổi). Vẽ một dòng p95 dưới 8 ms; trễ `updateCaptions` tới màn p95 không quá 3 khung.
3. Mười bước thử tay đạt trên MacBook; số đo lặp lại trên Mac mini M4 ở đợt hội trường (không chặn merge).
4. `plans/CHECKLIST.md`; `.changes/tp5-loi-nhip-phu-de.md`, `.changes/tp5-phu-de-len-dau-ra.md` (`minor`).

## 5. Không làm trong task này

Bản đồ ký tự trên GPU, hiệu ứng mờ theo từng dòng (cần định danh trong `RenderItem`, tệp nguy hiểm), định danh dòng trong `CaptionFrameSnapshot`, phụ đề hai ngôn ngữ chồng nhau trên cùng một đầu ra, chữ chạy ngang kiểu bản tin, kéo đặt Khối (TB.2), thẻ mã QR trên đầu ra (TP.7 PR 2), phụ đề gốc của Zoom (TP.6).
