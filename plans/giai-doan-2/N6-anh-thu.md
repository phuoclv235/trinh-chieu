# N6. Ảnh thử cho đầu ra

Chặng K2 (`plans/doi-chieu-ke-hoach-goc-2026-12-16.md`, mục N6): rẻ, cần khi lắp đặt LED, chỉnh bộ xử lý LED, máy chiếu phụ, màn hình nhắc.

## 1. Việc người trực cần

- Trước buổi nhóm hay khi lắp đặt: đưa một ảnh thử lên **một** đầu ra (LED, màn hình nhắc) để kiểm khung bị cắt, lệch tâm, méo, màu, điểm chết, mà không đụng tới chương trình đang chiếu và không làm đổi các đầu ra khác.
- Biết ngay vùng dễ bị khuất ở đáy LED (TB.4, 1/6 dưới).
- Tắt ảnh thử là đầu ra trở lại đúng cảnh đang chiếu, không nháy đen.

## 2. Thiết kế

- **Lõi (PR 1, Linux, xong trong nhánh K2):** `CoreModel/Render/TestPattern.swift`. Bốn kiểu: Lưới, Dải màu (8 dải 75% + thang xám 11 bậc), Viền khung (viền 1 điểm ảnh bốn màu, vạch mỗi 1%), Toàn trắng. Dựng chỉ bằng ô màu và chữ có sẵn trong `RenderScene`, nên không cần đường vẽ mới trong lõi dựng hình, và bản xem trước giống hệt đầu ra (quy tắc xem trước = LED). Nhãn giữa màn: tên đầu ra, cỡ khung vẽ, tên ảnh thử. Dải đỏ nhạt "Vùng dễ bị khuất" theo `ViewingArea` của đầu ra.
- **Mac (PR 2):** ảnh thử là **lớp đè theo đầu ra**, không phải lệnh trình chiếu: không vào `ShowState`, không vào sổ khôi phục, không vào nhật ký buổi nhóm. `OutputRouter` giữ `testPattern[outputID]`; khi có thì giao cảnh ảnh thử cho đầu ra đó thay cảnh thường, ô xem trước của đầu ra đó cũng hiện ảnh thử. Tắt thì giao lại cảnh đang có (cắt, không hoà tan). Màn chắn (TR.3) chụp như cảnh thường.
- **Chỗ bấm (cần mẫu duyệt trước khi code giao diện):** đề xuất menu Đầu ra > Ảnh thử > [tên đầu ra] > Lưới, Dải màu, Viền khung, Toàn trắng, Tắt; trên ô xem trước của đầu ra có nhãn đỏ "Ảnh thử" và nút tắt. Đang Live (có nội dung chương trình trên LED) thì hỏi lại trước khi bật ở đầu ra chính.

## 3. Phương án, ưu và khuyết

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Lớp đè theo đầu ra, chỉ trong app (đề xuất)** | Không đụng tệp nguy hiểm (`ShowState`, `ShowCommand`); bật cho một màn, các màn khác chạy tiếp | Remote web chưa bật được (thêm sau nếu cần) |
| B. Thêm thành nội dung chiếu (lệnh trình chiếu) | Đi qua mọi đường có sẵn (remote, phím gán) | Phải sửa tệp nguy hiểm; ảnh thử lọt vào sổ khôi phục và nhật ký buổi nhóm; khó bật cho riêng một màn |
| C. Tệp ảnh PNG dựng sẵn, nhập như media | Không code | Sai cỡ với màn không 16:9, không có tên đầu ra và vùng khuất, phải nhập tay |

## 4. Độ bền

Thuần, không đọc tệp, không mạng. Cỡ khung vẽ hỏng (0, âm) vẫn cho cảnh hợp lệ (có test). Bật ảnh thử không dừng video đang phát ở lớp dưới: video vẫn chạy, chỉ không vẽ ra đầu ra đó.

## 5. Danh sách thử tay (PR 2)

1. Bật Lưới cho LED: LED và ô xem trước LED hiện lưới, màn hình nhắc không đổi.
2. Dải màu: thang xám đủ 11 bậc phân biệt được trên LED (bậc 10% không chìm vào đen).
3. Viền khung: thấy đủ bốn viền màu; mép nào thiếu là bộ xử lý đang cắt mép đó, đọc vạch để biết bao nhiêu phần trăm.
4. Màn LED có vùng xem chính: dải "Vùng dễ bị khuất" đúng 1/6 dưới.
5. Tắt: LED về đúng trang đang chiếu, không nháy đen.
6. Đổi trang trong lúc ảnh thử đang bật: ảnh thử giữ nguyên; tắt thì thấy trang mới.
