## Tóm tắt

<!-- Việc gì đã làm, một đến ba câu. -->

## Task trong `plans/`

<!-- Ví dụ: T0.1 (plans/giai-doan-0-1/T0.1-khung-repo.md) -->

## Đối chiếu tiêu chí nghiệm thu

| Tiêu chí | Tệp | Test |
| --- | --- | --- |
|  |  |  |

## Kết quả kiểm cục bộ

<!-- Lệnh đã chạy, kết quả, mã commit. -->

## Lỗi CI đã gặp

<!-- docs/nhat-ky-loi-ci.md: ghi mã CI-xx đã gặp trong PR này (tra bằng scripts/tra-loi-ci.sh <số PR>), hoặc "Không". Lỗi mới chưa có trong nhật ký thì thêm mục trong chính PR này. -->

## Điểm lệch so với đặc tả

<!-- Ghi "Không" nếu làm đúng đặc tả. -->

## Độ bền

<!-- TR.1, plans/do-ben/README.md mục 5. Đánh dấu ô đúng, hoặc ghi "không áp dụng" kèm lý do ngắn. -->

- [ ] Cô lập lỗi: media, nguồn, dịch vụ hỏng không làm treo hay sập app; đầu ra giữ khung cuối
- [ ] Không chặn luồng chính (đọc tệp, mạng, giải mã chạy nền)
- [ ] Có test tệp hỏng hoặc thiếu (nếu task đọc tệp hoặc nguồn ngoài)
- [ ] Thiết bị cắm lại thì chạy tiếp (nếu task đụng thiết bị)

## Bản đồ mã

<!-- docs/ban-do-ma.md mục 5. CI tự kiểm tên tệp, đường dẫn và kiểu chính; hai ô sau CI không kiểm được. -->

- [ ] Đã đọc lại mô tả tự sinh của tệp mới, mục "Việc" và "Kiểu chính" của module có thay đổi
- [ ] Sửa lỗi có triệu chứng mới: đã thêm dòng vào `docs/ban-do-ma.md` mục 1 (hoặc ghi "không áp dụng")

## Bản tiếng Anh

<!-- CLAUDE.md mục 1 (Phuoc dặn 2026-12-28). `scripts/check.sh` chạy `scripts/ngon-ngu.py --check --strict` và đỏ khi thiếu. -->

- [ ] Chữ giao diện mới có bản Anh trong `App/Resources/Localizable.xcstrings` (chữ cố ý giữ tiếng Việt: `scripts/ngon-ngu-giu-tieng-viet.txt` hay `// giữ tiếng Việt: <lý do>`)
- [ ] Bài Hướng dẫn mới hay sửa có bản `<mã bài>.en.md` cùng mục, cùng bước; trang remote mới có chữ trong bảng `EN` của `app.js`
- [ ] Danh sách thử tay có một bước bật English để xem chức năng mới (hoặc ghi "không có chữ giao diện")

## Danh sách thử tay trên Mac

<!-- 5 đến 10 bước nếu đụng macOS; ghi "Không đụng macOS" nếu không. -->

## Ảnh chụp

<!-- Nếu đụng giao diện: chụp app thật trên Mac Studio, chấm theo docs/tieu-chi-kiem-giao-dien.md và dán khối kết quả ở mục 4 của tệp đó (cửa sổ 1180, 1280, 1512, 1920; dữ liệu Thường, Khó, Trống; 1180 English). Còn dòng Chặn không đạt thì không merge. Không đụng giao diện: ghi "Không". -->

## Ghi chú thay đổi

- [ ] Đã thêm `.changes/<mã-task-hoặc-chủ-đề>.md`
