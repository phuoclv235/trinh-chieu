patch
Về từ phòng phụ Zoom: Cầu nối gắn micro ảo khi đã vào hẳn phòng chính (trước đây gắn lúc đang chuyển phiên nên mất tiếng gửi khoảng 21 giây), canh micro chờ 4 giây thay vì 15 sau khi đổi phòng; không rời tiếng khi SDK tạm trả danh sách loa rỗng trong lúc đổi phòng; nhật ký chỉ ghi "Tiếng gửi Zoom đã chạy lại" khi micro thật sự gửi.
Nhật ký ghi mỗi phút mức tiếng Zoom nhận về (đỉnh, trung bình, số gói) và một dòng khi tiếng về có lại sau khi ngưng hơn 2 giây.
Vào phòng Zoom: thời gian chờ hộp hỏi quyền Keychain không tính vào hạn vào phòng; quá hạn thì ô Zoom giữ lời báo quá hạn, không về "Chưa vào phòng" trong khi bảng phòng còn nút Rời.
Sổ sự cố không ghi "Phòng Zoom không nhận tiếng gửi" khi Cầu nối gỡ micro ảo vì đổi phòng; chỉ ghi khi sau đó vẫn không gửi được.
