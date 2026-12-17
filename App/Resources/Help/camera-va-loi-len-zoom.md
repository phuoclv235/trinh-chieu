# Đưa camera và lời lên Zoom

Hệ thống ghép hình camera với lời bài hát hoặc câu Kinh Thánh thành một hình gửi lên Zoom. Người dự từ xa thấy người giảng hay ban hát, lời chạy ở dải dưới. Màn LED trong hội trường vẫn chiếu chữ to như thường.

## Nối camera

1. **Buổi nhóm thật: nối HDMI qua card thu.** Camera đặt xa máy trên 3 m thì dùng cáp HDMI quang, cắm vào card thu chuẩn UVC (ví dụ Elgato Cam Link 4K), rồi card thu cắm vào Mac. Cách này giữ 1080p 30 khung và không tốn máy.
2. **Thử nhanh: nối USB.** Sony FX30 bật chế độ phát qua USB ("USB Streaming"). Qua USB máy chỉ cho 1080p, và 4K chỉ 15 khung nên Hệ thống không tự chọn 4K.
3. Trên FX30 tắt **HDMI Info. Display** để khung chữ của máy quay không lên hình.

## Thêm camera vào Hệ thống

4. Khung Media, bộ lọc **Nguồn vào**, nhóm **Camera**, bấm **Thêm camera**. Lần đầu macOS hỏi quyền Camera, bạn cho phép.
5. Chọn thiết bị bên trái, xem hình bên giữa. Đặt tên dễ nhận, ví dụ "Camera bục giảng".
6. Bật **Camera chính** cho camera quay bục giảng. Mọi bố cục có vùng "Camera chính" dùng camera này.
7. Để **Luôn sẵn sàng** bật: bấm là lên hình ngay, không chờ camera khởi động.

## Chọn hình gửi lên Zoom

8. Ô Zoom, tab **Gửi đi**, bấm **Khác**, chọn **Camera, chữ dải dưới** (lời ở dải dưới hình camera) hoặc **Chỉ camera**.
9. Hình gửi lên Zoom không bao giờ có hình Zoom, nên bật Sân khấu Zoom trên LED không làm hình quay vòng.

## Khi có sự cố

- Rút cáp hay card thu: vùng camera giữ khung cuối 5 giây rồi để trống, lời vẫn chiếu. Cắm lại, cổng nào cũng được, hình tự về.
- Thẻ báo "Ứng dụng khác đang dùng camera": trong Zoom chọn camera khác, Hệ thống tự lấy lại hình.
- Thẻ báo "lệch hệ khung": camera đang để hệ 25 khung. Đặt camera về 30 khung (hoặc đặt Ghi hình 25 khung) để hình khỏi giật.
