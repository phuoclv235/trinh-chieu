# Bảng tiêu chí kiểm giao diện

Phuoc dặn 2026-12-30 (qua cuộc gọi): "lập một cái bảng tiêu chí chung đi. Rồi bổ sung các tiêu chí của tôi vào... nhìn để giao diện không có bị bể, không có bị lỗi viền, không có những cái ừm, giống như là bị xô lệch, hoặc là nó quá rối mắt, nó bị thừa thông tin hoặc là bố cục nằm chưa có hợp lý, chưa có theo cái thói quen [UX] của người dùng."

Dùng cho **mọi PR đụng giao diện** màn điều khiển: phiên Mac (Mac Studio, `scripts/check.sh --full`) chụp app thật, rồi chấm từng dòng ở mục 3 trên ảnh hoặc bằng một thao tác. Mã tiêu chí lấy theo bộ QC chung của Oneway (skill `oneway-design-qc`: UI, UX, A11Y, HS, TH), thêm chữ cái cho phần riêng của dự án. Màu, cỡ, bo góc đúng là gì thì xem `docs/ui-rules.md`; góp ý từng khu vực ở `docs/gop-y-giao-dien.md`.

**Gọi skill QC:** người chấm (thread hay phiên Mac) tải skill `oneway-design-qc` trước khi chấm, dùng mức lỗi, cách ghi bằng chứng và mẫu báo cáo của skill, nhưng chấm theo bảng ở mục 3 thay cho bộ đầy đủ của skill: bảng này là phần skill áp cho app Mac của dự án (cỡ 1180 đến 1920, chỉ nền tối), "Chặn" trùng mức Chặn của skill, "Ghi nhận" gộp Nên sửa và Gợi ý. Công cụ đo trang web của skill (`do-giao-dien.mjs`) không chạy được trên app Mac, nên UI-13 chấm bằng mắt trên ảnh. Theo skill, chấm độc lập: giao cho agent phụ chưa xem quá trình làm nếu được, không thì ghi "tự chấm". Phiên nào không có skill (ví dụ phiên Remote Control trên Mac Studio chưa cài bộ skill Oneway) thì chấm thẳng theo tệp này và ghi "không có skill QC" trong kết quả. `scripts/check.sh --full` là kịch bản, không gọi skill nào: nó chỉ dựng app và chạy test, phần xem ảnh luôn do người chấm làm theo bảng.

## 1. Hai mức

| Mức | Nghĩa | Xử lý |
| --- | --- | --- |
| **Chặn** | Người điều khiển không làm được việc, thấy rõ giao diện bể, hoặc làm ngược quy tắc Phuoc đã chốt | Không merge. Sửa trong PR đó, chụp lại |
| **Ghi nhận** | Chưa gọn, chưa đẹp, nhưng vẫn dùng được | Được merge. Ghi mã vào mô tả PR, thêm việc vào `docs/gop-y-giao-dien.md` mục 0 nếu chưa có |

Lỗi có sẵn từ trước PR và nằm ngoài phần PR sửa: Ghi nhận, kể cả khi đáng Chặn, trừ khi PR làm nó nặng hơn.

## 2. Chụp gì

**Cỡ cửa sổ:** 1180, 1280, 1512, 1920 điểm, chỉ giao diện tối. 1180 là cỡ hẹp nhất Phuoc dùng (MacBook), 1920 là màn điều khiển buổi nhóm.

**Ba bộ dữ liệu** cho mỗi khu vực PR đụng tới. Dữ liệu ngắn che mất lỗi, nên không chụp chỉ bằng dữ liệu đẹp:

| Bộ | Gồm |
| --- | --- |
| Thường | Một buổi nhóm điển hình: 6 đến 10 mục chương trình, bài hát 8 đến 12 trang |
| Khó | Tên bài, tên mục, tên tệp dài khoảng 60 ký tự có dấu (ví dụ "Ngợi Khen Đấng Christ, Vua Bình An Muôn Đời (bản hòa âm Giáng Sinh 2026)"); 12 chip thứ tự hát; 40 trang trong một bài; 30 media; đủ sáu lớp cùng lên màn |
| Trống | Chương trình trống, thư viện trống, khung Media trống, chưa cắm màn ngoài, chưa vào Zoom |

**Nạp dữ liệu:** `scripts/du-lieu-thu.sh nap` dựng sẵn ba bộ vào một thư viện thử riêng và trỏ app sang đó, `scripts/du-lieu-thu.sh go` trả lại thư viện thật (`scripts/du-lieu-thu/README.md`, PR 657).

**Trạng thái:** mặc định, rê chuột, đang lên màn, có cảnh báo. Mọi thay đổi có chuyển động thì chụp thêm một khung **giữa lúc chuyển** (hoặc quay màn hình ngắn).

**Tiếng Anh:** chụp thêm cỡ 1180 khi bật English, vì chữ Anh thường dài hơn.

**Repo công khai:** ảnh chỉ dùng dữ liệu bịa, không tên người thật, không tên Hội Thánh thật, không mã phòng Zoom (`docs/bao-mat-repo-cong-khai.md` mục 2).

Số ảnh tối thiểu cho một khu vực: 4 cỡ ở bộ Khó, cộng 1920 bộ Thường, 1280 bộ Trống, 1180 English. Một PR đụng nhiều khu vực thì chụp mỗi khu vực một lượt.

## 3. Bảng tiêu chí

Mỗi dòng chấm **Đạt**, **Không đạt** (ghi ảnh và chỗ) hoặc **Không áp dụng**. Cột "Cách chấm" là thứ nhìn thấy được trên ảnh hay làm được bằng một thao tác.

### A. Không bể

| Mã | Tiêu chí | Cách chấm | Mức |
| --- | --- | --- | --- |
| UI-13a | Chữ không bị cắt | Ở cả 4 cỡ và English, mọi chữ do app đặt (tên nút, tên khay, nhãn) đọc trọn. Chỗ hẹp thì bớt theo bậc: chữ đủ, chữ gọn, chỉ biểu tượng có chú giải. Dấu "…" chỉ cho chữ người dùng nhập (tên bài, tên tệp) và rê vào phải thấy đủ | Chặn |
| UI-13b | Nút không đè, khuất, mất | Đếm nút của khu vực ở 1920 và ở 1180: bằng nhau, hoặc nút vắng đã vào menu "…" có tên. Không nút nào bị che một phần hay chồng lên chữ | Chặn |
| UI-13c | Không tràn khung | Không phần tử nào vượt mép khay hay mép cửa sổ. Ở bộ Khó, tên dài không đẩy khay bên cạnh, không đẩy nút ra ngoài | Chặn |
| UI-13d | Viền liền bốn góc | Phóng ảnh 4 lần ở bốn góc của mọi viền màu, viền chọn, viền đang lên màn: viền chạy liền theo bo góc, không hở, không đứt, không dày mỏng khác nhau giữa các cạnh | Chặn |
| UI-13e | Không xô lệch | Kẻ thước dọc và ngang qua các hàng cùng loại (tên lớp, ô bấm nhanh, thẻ trang, chip): mép trái, đường chân chữ, chiều cao thẳng nhau. Lệch thấy được ở cỡ ảnh thường là Chặn; chỉ thấy khi phóng to là Ghi nhận | Chặn |
| HS-02 | Không nhảy bố cục | Chụp trước và sau khi rê, bấm, lên màn, xoá lớp, có cảnh báo: chỉ màu và độ mờ đổi, không hàng hay khay nào dịch chỗ, không đổi cỡ | Chặn |
| HS-02a | Chuyển cảnh không chồng mờ | Ở khung giữa lúc chuyển: không có hai nội dung cùng hiện mờ đè lên nhau. Cái cũ mờ đi trước, cái mới hiện sau. Hiệu ứng chỉ ở màn điều khiển, LED đổi ngay | Chặn |

### B. Đúng mẫu và quy tắc đã chốt

| Mã | Tiêu chí | Cách chấm | Mức |
| --- | --- | --- | --- |
| TH-04a | Đúng mẫu Phuoc duyệt | Đặt ảnh app cạnh mẫu đã duyệt cùng cỡ, liệt kê mọi chỗ khác. Chỗ khác không có lý do ghi trong PR là Chặn. Giao diện mới chưa có mẫu duyệt thì chưa được code (`CLAUDE.md` mục 1) | Chặn |
| UI-02a | Quy tắc hình khối | Không viền ở nút và ô nhập, không gạch hay vạch màu ở đầu nút, đầu dòng, đầu chip; bo đúng thang 3, 6, 8, 10; bóng chỉ ở lớp nổi (`docs/ui-rules.md` mục Hình khối) | Chặn |
| UX-15a | Một màu một nghĩa | Cam đất chỉ ở thứ đang lên màn, đang hoạt động, mục đang chọn trong nhóm nút và tab, phần đã kéo của thanh kéo (Phuoc chọn "Cam hết" 2027-01-01), hoặc nút chính duy nhất của màn. Thứ đang lên màn ở mọi khay cùng màu và nhịp thở với dòng đang chạy ở Chương trình | Chặn |
| UI-09a | Đủ hai thứ tiếng | Chữ mới có bản Anh; ảnh 1180 English đạt UI-13a đến UI-13c | Chặn |

### C. Gọn, không rối mắt

"Rối mắt" và "thừa thông tin" chấm bằng các dấu hiệu dưới, không chấm theo cảm giác.

| Mã | Tiêu chí | Cách chấm | Mức |
| --- | --- | --- | --- |
| UI-12a | Không dòng chữ mô tả chức năng | Trong khay làm việc không có câu giải thích ("Bấm để…", "Kéo tệp vào đây để…"). Giải thích để ở chú giải khi rê, tối đa khoảng 8 chữ. Nút đủ rõ bằng biểu tượng thì không kèm chữ. PR thêm câu mới là Chặn; câu có sẵn là Ghi nhận | Chặn |
| UI-12b | Không lặp thông tin | Trong một khay, mỗi thông tin (tên, trạng thái, giờ, số trang) hiện đúng một chỗ. Hai chỗ cùng báo một trạng thái trong một khay là không đạt | Ghi nhận |
| UI-01a | Không rối mắt | Đếm trong một khay: tối đa 3 cỡ chữ; tối đa 1 thứ thở hay nhấp nháy ngoài thứ đang lên màn; tối đa 2 màu nhấn đang sáng cùng lúc (cam đang lên màn không tính); nhóm nút có rãnh hoặc khoảng cách rõ, không quá 7 nút đứng liền. Vượt 1 dấu hiệu là Ghi nhận; vượt từ 3 dấu hiệu trong cùng một khay là Chặn | Ghi nhận |
| UI-03a | Khoảng cách đều | Đệm trong của nút và khay bằng nhau ở bốn cạnh (nút xoá cạnh nút lớp, chữ trong ô bấm nhanh); khe giữa khay 8; cùng loại phần tử thì cùng đệm ở mọi khay | Ghi nhận |
| UX-09a | Ô trống có nhãn | Mỗi ô, khung, khay trống có một dòng mờ ngắn nói đó là gì hoặc phím để làm đầy (ví dụ "Chưa có lớp · F2"). Ô trống không chữ nào là không đạt | Chặn |

### D. Bố cục theo thói quen người dùng

"Bố cục chưa hợp lý" chấm bằng các thói quen dưới, lấy từ macOS và các app trình chiếu quen (ProPresenter, OBS, vMix). Mỗi ý không đạt ghi rõ khác thói quen nào.

| Mã | Tiêu chí | Cách chấm | Mức |
| --- | --- | --- | --- |
| UX-12a | Dùng đủ bằng chuột thường | Không thao tác nào chỉ làm được bằng vuốt ngang hay cuộn ngang. Hàng dài hơn khung phải có nút "+N" hoặc khung nổi; lăn bánh xe dọc dùng được. Thử bằng chuột không có cuộn ngang | Chặn |
| UX-14a | Hay dùng thì lớn và gần | Lệnh dùng khi đang chiếu (Kế tiếp, Xoá lớp, LIVE, bấm nhanh) bấm thẳng được, không nằm trong menu. Nút xoá, nút nguy hiểm không đứng sát nút hay bấm và khác kiểu nút | Chặn |
| UX-07a | Cùng việc cùng chỗ | Cùng một hành động có cùng biểu tượng, cùng vị trí ở mọi khay: nút thêm (+) cùng một chỗ trong các danh sách, ô tìm ở đầu danh sách, chuột phải trên một mục luôn có menu, kéo thả có vạch đích. Hộp thoại theo macOS: nút chính bên phải, Huỷ bên trái, Esc đóng | Ghi nhận |
| UX-11a | Nhìn 3 giây thấy ngay | Đưa ảnh 1920 bộ Thường cho người chưa xem PR: trong 3 giây chỉ ra được thứ đang lên màn và nút Kế tiếp. Chấm bởi agent phụ chưa xem quá trình làm | Ghi nhận |
| UX-02a | Bấm là thấy phản hồi | Bấm, kéo, rê đều đổi được nhìn thấy ngay (nền, viền chọn, con trỏ); thao tác mất trên 1 giây có vòng chờ tại chỗ | Ghi nhận |
| A11Y-01a | Đọc rõ | Chạy `node design/tools/contrast.cjs`: chữ thường từ 4,5:1, chữ lớn và biểu tượng từ 3:1, kể cả chữ trên nền cam. Chữ không đọc được ở cỡ ảnh thường là Chặn | Ghi nhận |
| A11Y-05a | Nút biểu tượng có chú giải | Rê vào mỗi nút chỉ có biểu tượng: có chú giải ngắn kèm phím tắt | Ghi nhận |

## 4. Kết luận và ghi vào PR

- Còn một dòng **Chặn** không đạt: không merge.
- Còn **Ghi nhận**: được merge, mỗi dòng có việc ở `docs/gop-y-giao-dien.md` mục 0.
- Một dòng Chặn chưa chấm được (thiếu ảnh, chưa có mẫu): ghi "Cần xác nhận", chưa merge.

Mục "Ảnh chụp" của mẫu PR dán khối này:

```
Kiểm giao diện (docs/tieu-chi-kiem-giao-dien.md): Đạt | Không đạt
Máy, bản build: Mac Studio, <mã commit>
Khu vực: <tên khu vực>
Ảnh: 1180 · 1280 · 1512 · 1920 (bộ Khó) · 1920 Thường · 1280 Trống · 1180 English · <khung giữa chuyển, nếu có>
Chặn không đạt: <mã, ảnh, chỗ> | Không
Ghi nhận: <mã, chỗ, việc ở gop-y mục 0> | Không
Không áp dụng: <mã, lý do>
```

## 5. Sửa bảng

Phuoc nêu một lỗi giao diện mới mà bảng không bắt được: thêm dòng vào nhóm khớp nhất trong cùng PR sửa lỗi đó, chép câu nguyên văn kèm ngày vào `plans/CHECKLIST.md` mục 1. Giữ bảng ngắn: ý mới gần một dòng có sẵn thì sửa cách chấm của dòng đó, không thêm dòng.
