# Quy tắc viết bài hướng dẫn

Áp cho các bài trong `App/Resources/Help/`.

## Tệp

- Tên tệp viết thường, không dấu, các từ nối bằng gạch: `soan-bai-hat.md`.
- Dòng đầu là `# Tiêu đề`.
- Dòng thứ hai là một câu tóm tắt, dùng làm mô tả ở thanh bên.

## Nội dung

- Bài ngắn, dưới 60 dòng. Dài hơn thì tách bài.
- Mở đầu bằng việc người dùng muốn làm, không mở đầu bằng tên chức năng.
- Chia mục `##` theo việc.
- Mỗi bước một câu.
- Không có ảnh trang trí. Chỉ thêm ảnh chụp từ bản thật khi chữ không đủ.
- Cuối bài có dòng `Xem thêm:`, trỏ bài liên quan bằng tên bài.

## Chữ

- Xưng "Hệ thống" và "bạn".
- Dùng thuật ngữ Tin Lành: Hội Thánh, buổi nhóm, Chúa Nhật, Mục sư, thánh ca.
- Thuật ngữ sản phẩm theo `docs/thuat-ngu.md`.
- Tên nút, mục menu ghi đúng chữ tiếng Việt trên giao diện và in đậm: **Lên màn**.
- Đường đi trong menu hay Cài đặt viết bằng dấu `›`: **Cài đặt** › **Đầu ra**.
- Phím tắt viết dạng ⌘K, ⇧F3, F1.

## Kiểm trước khi gửi

- Mọi tên nút, phím tắt, hành vi đã đối chiếu trong mã hoặc thử trên bản thật.
- Đổi giao diện thì sửa bài liên quan trong cùng PR.
- Không đưa tên người thật, khoá hay thông tin bí mật vào bài.

## Bản tiếng Anh (TQ.1)

- Mỗi bài có bản `<mã bài>.en.md` cạnh bản Việt, cùng mục, cùng bước. Giao diện tiếng Anh đọc bản này; thiếu thì hiện bản Việt.
- Tên nút, mục Cài đặt viết đúng chữ tiếng Anh trên giao diện (bảng chuỗi `App/Resources/Localizable.xcstrings`), thuật ngữ theo bảng "Tên tiếng Anh trên giao diện" ở `docs/thuat-ngu.md`.
- Dòng cuối là `See also:`, trỏ bằng tiêu đề tiếng Anh của bài.
- Sửa bài Việt thì sửa luôn bản Anh trong cùng PR. Bài mới thiếu `.en.md` thì `scripts/ngon-ngu.py --check --strict` (trong `check.sh`) báo đỏ.
