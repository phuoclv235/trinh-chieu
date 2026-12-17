# Mẫu T1.19 "Khi phát hết" và TB.3 "Thêm lớp, Bộ lọc": các điểm cần bạn chọn

Mẫu: `design/end-action.html` (T1.19 mục 6.1) và các trạng thái "TB.3 ·" của `design/looks.html` (TB.3 mục 4.2). Ảnh ở `design/screenshots/end-action-*` và `looks-*` (danh sách trong `design/README.md`, hai mục cuối). Mỗi câu có khuyến nghị; bạn trả lời "theo khuyến nghị" là đủ, hoặc ghi số câu muốn đổi.

## A. T1.19 Khi phát hết

### 1. Biểu tượng chế độ trên thẻ video: luôn hiện hay chỉ hiện khi khác tự chọn

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Luôn hiện (mẫu chính, khuyến nghị)** | Nhìn thẻ là biết hết clip thì chuyện gì xảy ra, kể cả clip Hệ thống tự chọn; không phải nhớ quy tắc "có tiếng thì dừng, không tiếng ngắn thì lặp" | Mỗi thẻ thêm một biểu tượng nhỏ cạnh thời lượng |
| B. Chỉ hiện khi bạn đã đặt khác tự chọn (trạng thái "Phương án: chỉ hiện khi khác tự chọn") | Lưới thẻ thoáng hơn | Thẻ không có biểu tượng có thể là Lặp hoặc Dừng tuỳ loại tệp: người trực phải đoán, đúng lúc đang chiếu |

Khuyến nghị A. Điều cần biết trước khi bấm một clip lên màn LED chính là nó có tự lặp hay không.

### 2. Phím bật tắt Lặp cho thẻ đang chọn

Đặc tả ghi phím `L`. Tra mã thì `L` và `⇧L` đã được dải tua dưới khung LED dùng (tới 10 giây, tới 30 giây, T1.24), nên không dùng lại được.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. `⌥L` khi khung Media nhận phím (mẫu vẽ, khuyến nghị)** | Có phím cho việc hay làm nhất (bật tắt Lặp); phải giữ `⌥` nên khó lỡ tay; không đụng J K L | Thêm một phím phải nhớ |
| B. Không có phím, chỉ trình đơn và chuột phải | Không thể lỡ tay sửa thiết lập lưu trong thư viện khi đang chiếu | Mỗi lần đổi phải hai lần bấm chuột |
| C. Giữ `L` cho Lặp, dời tua tới sang phím khác | Đúng nguyên văn đặc tả | Phá bộ J K L quen tay của dân dựng phim; dải tua đã phát hành |

Khuyến nghị A. Nếu bạn thấy ít khi đổi chế độ lúc đang nhóm thì B cũng ổn và an toàn hơn.

### 3. Báo trước mười giây cuối ở Màn hình nhắc

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Chỉ báo ở màn điều khiển (mẫu chính) | Màn hình nhắc không thêm gì, người trên bục không bị phân tâm | Người đang nói không biết hình sau lưng sắp đổi |
| **B. Thêm ô nhỏ ở Màn hình nhắc, mặc định tắt, bật trong Cài đặt Màn hình nhắc (trạng thái "Phương án: báo trước ở Màn hình nhắc"; khuyến nghị)** | Mục sư biết clip còn mấy giây và sau đó là gì, để canh lời; ai không cần thì không thấy | Thêm một tuỳ chọn; thêm việc cho T1.19 PR 3 (khoảng nửa ngày) |
| C. Luôn hiện ở Màn hình nhắc | Không cần cài đặt | Ô nhảy ra mỗi lần có clip, kể cả clip nền không liên quan tới người trên bục |

Khuyến nghị B. Chữ động `{{video}}` (TD.5) đã cho đặt giờ còn lại của video vào bố cục màn hình nhắc; ô này chỉ thêm phần "rồi sẽ là gì".

### 4. Hai điểm mẫu làm khác đặc tả, cần bạn gật

| Điểm | Mẫu làm | Lý do | Nếu không đồng ý |
| --- | --- | --- | --- |
| Lớp Clip | Ô Clip có biểu tượng chế độ, đổi ý tại chỗ và báo trước mười giây như ô Nền, Lớp phủ | Đặc tả viết trước khi có lớp Clip (T1.25); lõi đã gửi `setLayerEndAction(.clip, …)` | Clip chỉ hiện giờ còn lại như hiện nay |
| Dòng báo trước | "rồi" kèm biểu tượng và tên đích ("rồi → Nền chào mừng"), câu đầy đủ ở chú giải | Hàng ô Lớp bạn đã chọn (phương án C) chỉ một dòng cao 34 px; câu "rồi phát tiếp …" bị cắt ở cửa sổ 1280 | Cho hàng cao thêm một dòng trong mười giây cuối: đủ chữ nhưng các hàng dưới bị đẩy xuống rồi nhảy lên, dễ bấm trượt |

Khuyến nghị: giữ như mẫu cả hai.

## B. TB.3 Thêm lớp và Bộ lọc

### 5. Gọi là "Lớp" hay "Vùng" trong trình soạn Cảnh đầu ra

Đặc tả TB.3 và lời bạn dùng "lớp" (layer). Ứng dụng đang chạy và `docs/thuat-ngu.md` gọi "Vùng" ("Thêm vùng", "Nhân bản vùng", "Vùng Clip", "Vùng Lớp phủ"). Màn Trực tiếp đã có "Lớp đang lên màn" với sáu lớp cố định.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Đổi sang "Lớp" ("Thêm lớp"; mẫu chính vẽ theo đặc tả) | Đúng chữ bạn dùng; quen với người biết OBS | Trùng tên với sáu lớp của màn Trực tiếp, sinh ra "lớp Lớp phủ", "lớp Clip" trong trình soạn; phải đổi chữ đang có trong ứng dụng và thuật ngữ |
| **B. Giữ "Vùng" ("Thêm vùng"; trạng thái "Phương án tên: Vùng"; khuyến nghị)** | Một khái niệm một tên: "Lớp" là sáu lớp khi chiếu, "Vùng" là ô đặt chúng trên màn; "Vùng Lớp phủ" đọc rõ nghĩa; không phải đổi chữ đã phát hành | Khác chữ trong đặc tả; người quen OBS phải làm quen |

Khuyến nghị B. Chức năng y hệt, chỉ khác chữ; mẫu đổi qua lại bằng một trạng thái để bạn so.

### 6. Mục "Bộ lọc" gộp luôn mục "Hiệu ứng" đang có, hay để hai mục

Ứng dụng đã có mục "Hiệu ứng" (bốn kiểu Phẳng, Kính, Viền mảnh, Nổi; Bo góc; Viền; Đổ bóng mềm; Màu; Làm mờ). TB.3 thêm Cắt, Lật ngang, Độ mờ và ô số cho từng thông số.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Một mục "Bộ lọc" chứa tất cả (mẫu vẽ, khuyến nghị)** | Một nút "Đặt lại", một số đếm "n đang bật"; khớp thuật ngữ (Bộ lọc gồm cả bo góc); chép và dán bộ lọc giữa các lớp có nghĩa rõ | Mục dài, ở cửa sổ 1280 phải cuộn mới thấy Làm mờ và Lật ngang |
| B. Hai mục: "Hiệu ứng" (kiểu, bo góc, viền, bóng) và "Bộ lọc" (cắt, màu, làm mờ, lật) | Mỗi mục ngắn; phần đang có không đổi chỗ | Hai nút đặt lại; người dùng phải nhớ bo góc nằm bên nào; hai tên cho cùng một kiểu `LookFilters` |

Khuyến nghị A, và cho mỗi nhóm con (Khung, Cắt, Màu) gập lại được nếu khi dùng thật thấy dài.

### 7. Cột thuộc tính gọn lại để đủ chỗ cho Bộ lọc

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Gọn như mẫu (khuyến nghị):** X, Y, Rộng, Cao một hàng; "Hiện" và "Khoá chỗ" một hàng; bỏ hàng sáu nút căn | Ở cửa sổ 1512 thấy trọn Bộ lọc không cần cuộn | Mất nút căn trong cột (vẫn căn được bằng hút vào mép, tâm và phím mũi tên); khác mẫu `looks.html` đã duyệt |
| B. Giữ nguyên bố cục đã duyệt, Bộ lọc nối xuống dưới | Không đổi gì đã duyệt | Luôn phải cuộn để tới Bộ lọc; kéo thanh trượt mà không thấy đầu cột |

Khuyến nghị A. Nếu bạn hay dùng nút căn thì giữ hàng đó và cho gập nhóm Màu.

### 8. Ba thứ mẫu thêm ngoài đặc tả

| Thứ thêm | Ưu | Khuyết | Khuyến nghị |
| --- | --- | --- | --- |
| "Chép bộ lọc", "Dán bộ lọc" trong chuột phải lớp | Làm hai nguồn vào trông giống nhau trong hai lần bấm | Thêm việc nhỏ cho PR 3 | Làm |
| Dòng "Lớp phủ" trong trình đơn Thêm lớp (đặt chỗ Lớp phủ của màn Trực tiếp hiện ra, lõi đã có `foreground`) | Bố cục cột hẹp đặt được logo, khung tên đúng chỗ | Thêm một khái niệm trong trình đơn | Làm, xếp ở nhóm "Chỉ có một" |
| Bảng chọn ảnh mở sẵn ngăn Lớp phủ | Logo và khung trang trí thường nằm ở ngăn này | Ảnh nền nằm ở ngăn Nền phải bấm sang | Làm |

### 9. Giới hạn 16 lớp và 2 lớp làm mờ: báo thế nào

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Chặn tại chỗ (mẫu vẽ, khuyến nghị):** nút "Thêm lớp" tắt và số đếm đổi vàng chanh khi đủ 16; thanh Làm mờ của lớp thứ ba tắt, dòng báo ngay dưới nêu tên hai lớp đang mờ | Không bao giờ có bố cục vượt giới hạn; biết ngay phải tắt ở lớp nào | Không thử được "lớp thứ ba" dù chỉ để xem |
| B. Cho bật, cảnh báo ở "Kiểm tra bố cục", chặn lúc "Áp dụng lên màn" | Tự do thử trên bản nháp | Tới lúc áp dụng mới bị chặn, đúng lúc đang vội |

Khuyến nghị A.
