# TB.2 Trình soạn Cảnh đầu ra

**Model:** Opus 5.5 · **Phụ thuộc:** TB.1, TB.2a (đã merge). Không còn phụ thuộc TZ.3 PR 2: khi chưa có Nguồn Zoom thật, vùng nguồn vào hiện ô giữ chỗ · **Ước lượng:** 6 ngày · **Chạy:** Mac (đợt Mac 2) · **Chia PR:** hai PR

**Mẫu:** `design/looks.html`. **Phuoc duyệt ngày 2026-12-01** ("duyệt look, cho phép thêm nhiều layer và thêm filter cho layer..."). Phần nhiều lớp và bộ lọc là task [TB.3](TB.3-nhieu-lop-va-bo-loc.md); task này dựng trình soạn đúng theo mẫu đã duyệt, và chừa sẵn chỗ để TB.3 PR 3 cắm vào.

Không sửa tệp nguy hiểm. Mọi phép tính dùng `LookEditing` (TB.2a); nếu thiếu hàm thì thêm vào gói lõi kèm test, không tính lại trong tầng App.

## 1. Phạm vi

Một cửa sổ riêng "Cảnh đầu ra" (mở từ Cài đặt › Đầu ra, từ Bảng lệnh ⌘K, và phím `⌥⌘L`), cửa sổ chính giữ nguyên chế độ đang chạy. Theo đúng mẫu, cửa sổ có:

| Khu | Nội dung | Lõi dùng |
| --- | --- | --- |
| Thanh trên | Thẻ chọn đầu ra đang soạn (LED hội trường, Cửa sổ phát; Màn hình nhắc mờ, chưa hỗ trợ ở bản này), Hoàn tác, Làm lại, "Bỏ thay đổi", "Áp dụng lên màn" | `OutputTarget`, `ShowCommand.setLook` |
| Cột trái trên | Danh sách bố cục: bốn bố cục dựng sẵn (chỉ đọc, có "Nhân bản") và bố cục của thư viện; "Bố cục mới", đổi tên, xoá vào thùng rác | `OutputLook.builtIns`, `duplicated`, `LibraryStore` |
| Cột trái dưới | Thành phần theo thứ tự vẽ: kéo đổi thứ tự, ẩn hiện, khoá chỗ | `move`, `setVisible`, `setLocked` |
| Giữa | Khung vẽ đúng tỉ lệ đầu ra: kéo để dời, tay nắm để đổi cỡ, hút vào mép, tâm và thành phần khác; lưới; vùng an toàn; thu phóng; nền là "Hình đang chiếu" hoặc "Chỉ khung" | `snapMove`, `snapResize`, `resized`, `nudge` |
| Cột phải | Thuộc tính vùng: X, Y, Rộng, Cao theo điểm ảnh; căn ngang và dọc; "Vừa khung" hoặc "Phủ kín"; độ mờ; kiểu phụ đề khi chọn vùng Phụ đề; "Đổi cỡ khung vẽ…"; danh sách cảnh báo bố cục có nút sửa nhanh | `setPixelFrame`, `align`, `setFit`, `setCanvasSize`, `check`, `ShowCommand.setCaptionStyle` |

## 2. Hành vi

- **Bản nháp:** mọi chỉnh sửa nằm trên một bản sao trong bộ nhớ của bố cục đang chọn; khung vẽ của trình soạn hiện bản nháp. Đầu ra thật **không đổi** cho tới khi bấm "Áp dụng lên màn" (`⌘↩`): lúc đó ghi bố cục vào thư viện và gửi `setLook(target, lookID:)`; đầu ra hoà tan theo thời lượng của mẫu trình bày. "Bỏ thay đổi" trở về bản đã lưu.
- **Bố cục dựng sẵn** không sửa được: mọi điều khiển sửa mờ đi, dải trên khung vẽ ghi "Bố cục dựng sẵn. Nhân bản để chỉnh" kèm nút "Nhân bản".
- **Hình đang chiếu:** khung vẽ lấy cảnh hiện tại của đầu ra đang soạn, dựng theo bản nháp, qua cùng đường xem trước mà chế độ Trực tiếp đang dùng (không mở thêm đầu ra, không thêm display link riêng: dùng lớp xem trước 15 khung mỗi giây sẵn có). Chưa chiếu gì thì hiện nội dung mẫu của `design/data.js` tương đương (một trang lời bài hát, một câu phụ đề mẫu).
- **Vùng nguồn vào** khi nguồn chưa bật: ô giữ chỗ có tên nguồn.
- **Hoàn tác:** `UndoManager` riêng của cửa sổ, một bước cho một lần kéo (không phải mỗi điểm ảnh).
- **Phím:** mũi tên dời 1 điểm ảnh, `⇧` là 10; `⌘D` nhân bản bố cục; `⌫` xoá vùng đang chọn (không áp cho vùng bị khoá); `⌘Z`, `⇧⌘Z`; `Esc` bỏ chọn. Phím điều khiển buổi nhóm (`→`, `Space`, F1 đến F4) theo quy tắc của T1.14: phím xoá lớp nhận ở mọi cửa sổ của Hệ thống, phím sang trang chỉ khi cửa sổ chính nhận phím.
- **Cảnh báo bố cục** lấy từ `LookEditing.check`, cập nhật khi thả tay; "Dời phụ đề xuống dưới chữ" là sửa nhanh cho `captionsOverSlide`.
- **Đang đóng băng hoặc tập dượt:** "Áp dụng lên màn" vẫn ghi thư viện; lệnh `setLook` theo đúng kết quả của `ShowController` (bị bỏ qua thì hiện một dòng "Đang đóng băng, bố cục sẽ lên màn khi bỏ đóng băng" và gửi lại khi trạng thái đổi).
- Mỗi đầu ra nhớ bố cục đang áp (`ShowState.looks`); thẻ đầu ra có chấm báo bố cục nào đang lên màn.
- Chữ trên giao diện lấy đúng từ mẫu. Chỉ giao diện tối. Kiểm ở cửa sổ 1280, 1512, 1920.

## 3. Chia PR

- **PR 1:** cửa sổ, danh sách bố cục và thành phần, khung vẽ với kéo, đổi cỡ, hút, cột thuộc tính, bản nháp và "Áp dụng lên màn" với nền "Chỉ khung".
- **PR 2:** nền "Hình đang chiếu", cảnh báo bố cục và sửa nhanh, kiểu phụ đề, đổi cỡ khung vẽ, lệnh trong Bảng lệnh, bài hướng dẫn ngắn trong `docs/`.

Chừa cho TB.3 PR 3: danh sách thành phần dựng từ `look.regions` (không viết cứng bốn vai), và cột thuộc tính chia mục để thêm mục "Bộ lọc".

## 4. Tiêu chí nghiệm thu

1. Kéo một vùng trên khung vẽ 4K: số X, Y khớp `pixelFrame` sau khi thả; hút đúng ngưỡng của `LookEditing.snapThreshold`.
2. Trong lúc kéo, đầu ra thật không đổi (so ảnh chụp đầu ra trước và sau khi kéo, trước khi Áp dụng).
3. "Áp dụng lên màn" khi đang chiếu: hoà tan, không khung đen, video nền không phát lại từ đầu.
4. CPU của Hệ thống khi cửa sổ trình soạn mở và không thao tác: không tăng quá 2 điểm phần trăm so với khi đóng (đo `top` 60 giây, ghi số).
5. Thoát và mở lại ứng dụng: bố cục tự tạo và bố cục đang áp cho từng đầu ra còn nguyên.
6. Ảnh chụp ba cỡ cửa sổ, so với mẫu.
7. Cập nhật `plans/CHECKLIST.md` và bảng Trạng thái của `plans/giai-doan-1b/README.md`.

## 5. Danh sách thử tay trên Mac

1. Mở "Cảnh đầu ra", chọn "Nguồn bên trái, chữ bên phải": điều khiển sửa mờ, có nút "Nhân bản".
2. Nhân bản, đổi tên thành "Chúa Nhật".
3. Kéo vùng Phụ đề lên giữa màn: thấy đường hút, có cảnh báo đè chữ; bấm sửa nhanh.
4. Gõ Rộng 1920 cho vùng Trang chiếu trên khung vẽ 3840×2160: vùng còn nửa màn.
5. Nhìn màn LED: chưa đổi. Bấm "Áp dụng lên màn": hoà tan sang bố cục mới.
6. `⌘Z` ba lần rồi "Bỏ thay đổi".
7. Chuyển thẻ sang "Cửa sổ phát", áp một bố cục khác: LED không đổi.
8. Thoát, mở lại: hai đầu ra giữ đúng bố cục.
