# TP.1m Mẫu giao diện phiên dịch

**Model:** Opus 5.5 · **Phụ thuộc:** không · **Ước lượng:** 3 ngày · **Chạy:** Linux (Playwright có sẵn)

## Mục tiêu

Mẫu HTML cho mọi giao diện của phiên dịch trực tiếp, theo hệ thiết kế "Bàn trộn" đã chốt (`docs/ui-rules.md`, `design/tokens.css`, `design/ui.css`). Chỉ giao diện tối. Không thêm màu, cỡ chữ hay bo góc mới; nếu thật sự thiếu thì nêu trong `design/README.md` để Phuoc quyết. Phuoc không muốn giao diện "kiểu AI": không biểu tượng lấp lánh, không gradient tím, không chữ "AI" làm nhãn. Tên tính năng là "Phiên dịch".

HTML tĩnh, không framework, không tải tài nguyên ngoài, dữ liệu mẫu là lời giảng Tin Lành thật về hình thức (tự viết, không chép bản dịch Kinh Thánh còn bản quyền; câu Kinh Thánh mẫu lấy từ Bản Truyền Thống 1925 và một bản tiếng Anh phạm vi công cộng).

## Các màn

### 1. Bảng Phiên dịch trong chế độ Trực tiếp (`design/live.html`, thêm trạng thái; và `design/translation.html` cho các trạng thái riêng)

Vị trí: một khối trong cột phải (320 px), dưới khối Luồng tín hiệu, thu gọn được thành một dòng. Khi thu gọn chỉ còn: đèn trạng thái, "Phiên dịch", mức âm dạng vạch mảnh, nút Bật hoặc Tạm dừng.

Khi mở:

```
┌ Phiên dịch ────────────────── ● Đang nghe ┐
│ Nguồn tiếng: Bàn trộn (USB)   ▁▃▅▂ mức âm │
│ ──────────────────────────────────────────│
│ EN  For God so loved the world, that he   │  lời gốc, có nhãn ngôn ngữ, dòng nháp mờ hơn
│     gave his only begotten Son…           │
│ VI  Vì Đức Chúa Trời yêu thương thế gian… │  bản dịch; dòng lấy từ Kinh Thánh có dấu sách
│ ──────────────────────────────────────────│
│ Ra: [Đầu ra chính] [Cửa sổ phát] [Zoom]   │  nút bật tắt từng nơi, kèm ngôn ngữ đích
│     [Điện thoại · 12 người]               │
│ [Tạm dừng  ⌥P]          [Chặn dòng  ⌥⌫]  │
└───────────────────────────────────────────┘
```

Trạng thái phải có mẫu: Tắt; Đang nghe (đèn `--ok`, thở); Tạm dừng (không thở, nhãn "Tạm dừng, không gửi tiếng đi"); Tự nghỉ vì đang hát ("Đang hát, phiên dịch nghỉ"); Mất mạng (đèn `--late`, "Mất kết nối, đang nối lại"); Chưa cài đặt (trạng thái rỗng có nút "Thiết lập phiên dịch" mở tab Cài đặt); Dòng đang giữ lại chờ N giây (thanh đếm mảnh dưới dòng, bấm Chặn dòng thì dòng gạch mờ và không lên màn).

Phím đề nghị (chốt ở TP.4 sau khi kiểm xung đột): bật tắt `⌥T`, tạm dừng `⌥P`, chặn dòng `⌥⌫`.

### 2. Tab Cài đặt "Phiên dịch" (`design/settings-translation.html`)

Nhóm theo thứ tự: **Nguồn tiếng** (thiết bị vào hoặc "Tiếng của Zoom", đồng hồ mức âm, nút "Nghe thử 5 giây"); **Ngôn ngữ** (cặp Anh và Việt, ngôn ngữ đích cho từng nơi hiển thị; "Khi lời gốc đã đúng ngôn ngữ: hiện lời gốc / để trống"); **Dịch vụ** (tên dịch vụ, ô khoá API dạng ẩn, nút "Kiểm tra kết nối", dòng ước chi phí mỗi giờ); **An toàn** (công tắc "Tự nghỉ khi đang chiếu bài hát", "Giữ dòng lại trước khi lên màn" 0 đến 5 giây, "Câu Kinh Thánh lấy từ bản dịch" kèm chọn bản dịch tiếng Việt và tiếng Anh); **Bảng thuật ngữ dịch** (bảng hai cột Việt và Anh, tìm, thêm, sửa tại chỗ, xoá có hỏi và Hoàn tác, nút "Khôi phục mặc định").

### 3. Vùng phụ đề trên đầu ra (`design/captions-output.html`)

Trên nền một trang chiếu mẫu và trên nền video: dải dưới, tối đa 2 dòng, căn giữa, chữ theo phông của mẫu trình bày, có nền mờ đục phía sau chữ để đọc được trên mọi nền. Ba kiểu để Phuoc chọn (công tắc A/B/C như T0.3): **A** dải nền than chì mờ 70% rộng theo chữ; **B** dải ngang suốt chiều rộng, cao cố định; **C** không dải, chữ có viền và bóng. Mỗi kiểu chụp ở khung 1920×1080 với câu tiếng Việt dài (dấu chồng "ễ", "ặ") và câu tiếng Anh dài. Cho thấy cả trường hợp trang chiếu đang có chữ ở nửa dưới (phụ đề không được đè chữ bài: nêu cách xử lý, ví dụ đẩy vùng chữ của trang lên theo vùng an toàn).

### 4. Phụ đề trên màn hình nhắc (`design/stage.html`, thêm trạng thái)

Một vùng "Phụ đề" tuỳ chọn thay vùng ghi chú: người giảng nước ngoài đọc được bản dịch câu hỏi từ hội chúng hoặc từ Zoom.

### 5. Trang phụ đề trên điện thoại (`design/captions-phone.html`)

Kiểm ở 390, 820, 1280 px. Nền tối. Trên cùng: tên buổi nhóm, chọn ngôn ngữ (Tiếng Việt, English, Lời gốc), cỡ chữ (A−, A+). Giữa: dòng chảy phụ đề, dòng mới nhất sáng, dòng cũ mờ dần, tự cuộn, chạm để dừng cuộn và hiện nút "Về dòng mới nhất". Trạng thái: đang chờ buổi nhóm, đang tạm dừng, mất kết nối. Không quảng cáo, không yêu cầu đăng nhập. Kèm mẫu **thẻ mã QR** hiện trên đầu ra (góc dưới phải, kèm một dòng "Quét để xem phụ đề") và nút bật tắt thẻ này trong bảng Phiên dịch.

## Đầu ra

- Các tệp HTML trên, ảnh chụp trong `design/screenshots/` (bảng và cài đặt: 1280, 1512, 1920 px; điện thoại: 390, 820, 1280 px; đầu ra: 1920×1080), cập nhật `design/README.md` với danh sách màn và **các điểm cần Phuoc chọn** (kiểu phụ đề A/B/C, vị trí bảng).
- `node design/tools/contrast.cjs` đạt WCAG AA cho mọi cặp chữ và nền mới.
- `.changes/tp1m-mau-phien-dich.md`.

## Tiêu chí nghiệm thu

1. Đủ 5 nhóm màn và mọi trạng thái đã liệt kê; không tràn ngang ở cỡ nào.
2. Không biến màu, cỡ chữ, bo góc nào ngoài `tokens.css` (hoặc đã nêu rõ trong `design/README.md`).
3. Mọi chữ đúng `docs/thuat-ngu.md` và bảng tên ở `plans/giai-doan-1b/README.md` mục 6; xưng "Hệ thống" và "bạn"; thuật ngữ Tin Lành.
4. Ảnh chụp đủ; tương phản đạt.
5. Gửi Phuoc đường dẫn ảnh và 3 câu hỏi chọn. TP.4 không chuyển Ready khi Phuoc chưa chọn kiểu phụ đề.
