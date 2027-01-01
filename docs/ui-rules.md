# Quy tắc giao diện

Chốt theo mẫu T0.3, hướng **Bàn trộn** (Phuoc tạm chọn 2026-11-27, cho tự duyệt khi xong). Nguồn sự thật cho màu, cỡ, bo góc: `design/tokens.css`; thành phần: `design/ui.css` và `design/components.html`. Ứng dụng Swift đọc lại các giá trị này (Asset Catalog, hằng số), không tự đặt giá trị mới.

## Màu và nghĩa

| Nghĩa | Biến | Tối | Sáng |
| --- | --- | --- | --- |
| Đang hoạt động, đang lên màn (màu chủ đạo) | `--accent` | #F0814A | #9E4317 |
| Tập dượt | `--warn` | #E6699D | #B3326B |
| Đóng băng | `--freeze` | #8FD4F4 | #1B78A3 |
| Đang khoá khi đang nhóm | `--lock` | #B9A5FF | #5B43C9 |
| Trễ giờ, mục thiếu tệp | `--late` | #E8CF55 | #8A6D00 |
| Đúng giờ, khung hình đều | `--ok` | #6FCF86 | #1D7F45 |
| Xoá | `--danger-fill` | #C93A3A | #C22F2F |

- Đèn trạng thái cạnh tên khối và tab (đầu ra đang gắn màn, lớp đang ra LED, Zoom đang nhận, Phiên dịch đang chạy hay đang gửi tiếng) sáng xanh lá `--ok` khi đang online (Phuoc 2026-12-31 "những cái indicator của những cái tab nào mà nó đang online thì để màu xanh lá thay vì màu cam"). Chấm cam cạnh tên khung chỉ còn nghĩa "khung đang nhận phím" (`PaneKeyDot`); cam vẫn dùng cho nút LIVE, trang và media đang lên màn trên lưới.
- Một màu một nghĩa. Không dùng cam đất cho trang trí hay nút không liên quan tới trạng thái "đang hoạt động", trừ nút chính duy nhất của một màn, mục đang chọn trong nhóm nút và tab, và phần đã kéo của thanh kéo.
- Chỉ có giao diện tối (Phuoc chốt 2026-11-28): không có tuỳ chọn sáng, không theo chế độ sáng của macOS.
- Tầng nền "không viền" (Phuoc duyệt mẫu `design/khong-vien/` 2026-12-30): mặt bàn đen `--bg-desk` làm khe giữa các khay; mọi khay một màu `--bg-window` = `--bg-panel` (#17181D, "màu nền đồng nhất"); giếng chìm `--bg-stage` cho rãnh nhóm nút, khung hình thu nhỏ, vùng soạn chữ; nút và ô nhập `--bg-raised` xám sáng hơn khay; rê `--bg-hover`, bấm và phiến chọn `--bg-pressed`.
- Không quầng tím, gradient hào nhoáng, kính mờ, biểu tượng hoạt hình. Chỉ nền mẫu trình bày trên trang chiếu được có ánh ấm.

- Phần đã kéo của mọi thanh kéo màu cam `--accent`, núm trắng (Phuoc 2027-01-01: "Thanh kéo trượt thì vẫn có màu cam"); riêng thanh Sắc trắng của đèn giữ màu ánh sáng. `Slider` mới phải có `.tint(Palette.accent)`, không thì theo màu nhấn của máy.

## Hình khối

- Điều khiển không viền, không bóng (Phuoc 2026-12-30: "không dùng cái viền trắng", "nút bo ít lại, phẳng hơn"): phân biệt bằng tầng màu. `--line-strong` trùng màu nút nên viền cũ còn sót chìm vào nền; mã mới không vẽ viền điều khiển. Chia vùng: khe đen giữa khay, hoặc 1 px `--line` (gần đen).
- Nút đổi trạng thái chỉ bằng màu nền, không viền ở mọi trạng thái (Phuoc 2026-12-30 23:53: "không muốn viền, chỉ đổi màu nút khi hover và khi active chứ không có viền tất cả các nút"; duyệt mẫu `design/nut-khong-vien-hover.html`): thường `--bg-raised`, rê `--bg-hover`, bật nhuộm màu trạng thái (`--accent-soft`, `--warn-soft`, `--freeze-soft`…) với chữ và đèn cùng màu, bật + rê thêm lớp `hoverLift`. Không vạch đáy, không viền màu khi bật. Giữ vòng focus cam khi đi bằng phím Tab (Phuoc chọn giữ). Viền chọn của thẻ trang chiếu, thẻ media, dòng danh sách không phải nút nên giữ.
- Mọi nút đổi màu khi rê (Phuoc 2026-12-31: "Tất cả các nút bấm phải có chuyển màu hover"): nút khối dùng `ControlButtonStyle` (nút cam, đỏ sáng lên khi rê, tối đi khi bấm), nút tự vẽ dùng `.buttonStyle(.hoverPlain)` (phủ `hoverLift` khi rê). `.plain` chỉ dùng khi nút tự vẽ màu rê và dòng đó ghi `// tự đổi màu khi rê`; `Menu` hiện như nút thêm `.menuHover()` ngay sau `.fixedSize()` (trên macOS `Menu` không chạy thân `ButtonStyle` tự viết khi rê; trừ menu dùng `.hoverPlain`). Nút bị khoá (mờ) không đổi màu khi rê. `scripts/kiem-nut-re.py` (trong `check.sh`) chặn chỗ thiếu.
- Bo góc: 3 px (`--r-ctl`, `Metrics.radiusControl`) cho nút, ô nhập, nhóm nút; 6 px cho thẻ trang chiếu, nút lớp, khung hình; 8 px cho phiến chọn trong danh sách và nhóm biểu mẫu; 10 px cho khay, hộp thoại, bảng lệnh.
- Màn Trực tiếp là các khay bo 10 trên mặt bàn đen, khe 8 px (vạch kéo đổi cỡ nằm trong khe, có tay nắm): từng ô của dải màn hình (Phiên dịch, Đèn, Zoom, Màn hình nhắc, Cảnh, Lớp, khung LED), cột trái, Trang chiếu, Media, Bảng Zoom, ngăn kéo dưới. Thanh công cụ trên cùng không phải khay: nút đứng thẳng trên mặt bàn đen (Phuoc 2026-12-30 19:49, thay khay của PR 638). Khung đang nhận phím có chấm cam 6 px cạnh tên khung, không vạch cam ngang.
- Nhóm nút phân đoạn và tab (Phuoc 2027-01-01: "Vì indicator các nút bấm có màu cam nên dễ nhìn hơn"; chọn "Kết hợp" cho Soạn thảo và "Cam hết" cho màn Trực tiếp; mẫu `design/editor-lean.html`): nhóm nền `--bg-raised`, mục đang chọn là phiến `--bg-pressed` có vạch cam 2 px ở đáy, trượt "kéo giãn" sang mục mới (cạnh đi trước 230 ms, cạnh theo sau 430 ms, `cubic-bezier(0.22, 0.9, 0.24, 1)`, như Slate). Tab gạch chân dùng vạch cam 2,5 px, kể cả tab Thư viện. Nút Lời / Thiết kế và chip lọc Thư viện: nền cam nhạt, chữ cam. Ô Zoom và Bảng bấm nhanh theo mẫu riêng. "Giảm chuyển động" thì phiến nhảy thẳng.
- Không dùng gạch, vạch màu ở đầu nút, đầu dòng hay đầu chip (Phuoc 2026-12-30 "Không dùng gạch đầu nút"): màu đoạn tô chữ chip, dòng chọn chỉ đổi nền.
- Phiến chọn trong danh sách: nền `--accent-soft` và viền 1 px `--accent-line`. Không dùng vạch trái hay kiểu nổi cho hàng, nút (Phuoc 2026-12-15). Vòng focus 2 px cam đất vẽ vào trong.
- Cột trái Trực tiếp (Phuoc chọn A 2026-12-30, `design/plan-library-split.html`): Chương trình và Thư viện là hai khay bo góc 10 trên mặt bàn `--bg-desk`, cách nhau khe 8 px có tay nắm (kéo đổi chiều cao). Mọi điểm nhấn của khung Thư viện (viền ô tìm khi gõ, dòng đang mở, thanh gập) dùng tím nguồn Thư viện, không dùng cam đất; chấm cam ở dòng vẫn nghĩa bài đang lên màn. Khay Thư viện có tên chữ nhỏ in hoa đậm 10 "THƯ VIỆN" tím; khay Chương trình bỏ nhãn "CHƯƠNG TRÌNH" từ 30/12 (đầu khung gọn tối đa, dòng dưới).
- Nút Kiểm tra và đầu khung gọn (Phuoc chọn A + gọn tối đa 2026-12-30, `design/status-check-button.html`): không có dải cảnh báo ngang dưới thanh công cụ. Mọi cảnh báo nằm trong bảng nổi Kiểm tra neo ngay dưới nút, mũi nhọn chỉ vào nút (Phuoc 2026-12-30 23:49 chọn A, `design/status-popover.html`: giữ mở khi làm việc ở cửa sổ chính, không nuốt cú bấm; đóng bằng nút, Esc, ×) mở bằng nút Kiểm tra đứng ngay trước nút LIVE (Phuoc 2026-12-30 19:49); thanh công cụ liền mặt bàn đen, không khay nền; biểu tượng trước chữ: vòng xoay khi đang kiểm, tích xanh sẵn sàng, chấm than vàng nên sửa, nút đỏ đặc khi có sự cố nặng (mất màn, mất tiếng, mất hình hay tiếng Zoom, mất ổ thư viện) kèm số; không có thẻ báo nổi (Phuoc 2026-12-30 22:07: "Không có thẻ này, chỉ có khung nổi khi bấm vô ô kiểm tra thôi"), lời sự cố chỉ ở cửa sổ Kiểm tra. Cửa sổ Kiểm tra là một danh sách (`design/status-window-merge.html`): "Cần xử lý ngay · đang xảy ra" (tên ngắn đậm, lời nhỏ tối đa 2 dòng, nút sửa) rồi Chặn, Nên sửa, Biết thôi; kết quả trùng với sự cố đang xảy ra không hiện, không đếm; cao theo nội dung tới 640 mới cuộn; đầu bảng một hàng: "Kiểm tra", giờ kiểm, Kiểm lại, ×. Dải hỏi khôi phục, dải Khoá, dải "Đã tới giờ nhóm" vẫn là dải riêng. Đầu khung Chương trình một dòng tên 15 đậm, số giờ hai đầu vạch thời gian; đầu khung Trang chiếu tên 18 đậm, chip thứ tự hát cùng hàng, thông tin bài ở nút ⓘ.
- Nhãn lớp (T1.25): mỗi lớp một biểu tượng riêng mang màu lớp `--ly-*` (Lớp phủ tím nhạt, Clip xanh ngọc, Zoom hồng, Trang chiếu trắng ngà, Nền xanh lam, Âm thanh xanh rêu; dùng lại màu đoạn). Màu lớp chỉ tô biểu tượng nhỏ, không tô nền hay viền. Cam đất vẫn chỉ là "đang lên màn". Cùng một bộ biểu tượng ở ô Lớp, Bảng bấm nhanh, Media.
- Hàng ô Lớp (phương án C "hai cỡ hàng", Phuoc 2026-12-16): hàng có nội dung cao 34, một dòng, hình 48 × 27, nền `--bg-window` viền `--line-strong`; hàng trống cao 20, không nền không viền, một dòng mờ kèm phím. "Xoá tất cả F1" ở đầu ô. Lớp đang được dải tua điều khiển: viền mảnh `--accent-line`.
- Thẻ trang chiếu: vạch màu đoạn ở đáy thẻ; rê chuột viền mảnh `--accent-line`; kế tiếp viền 1 px cam đất; đang lên màn viền 2 px và quầng thở.
- Bóng chỉ cho lớp nổi (hộp thoại, bảng lệnh, chú giải, thanh chọn); nút và khay không có bóng.

## Chữ

- Phông hệ thống (SF Pro Text, SF Pro Display); số, giờ, phím tắt dùng SF Mono.
- Cỡ: 11, 12, 12.5 cho chữ nhỏ; 13 chữ thân; 15 tiêu đề khối; 16 tiêu đề cột; 26 tiêu đề nguồn; 40 đồng hồ. Tên khối, tên khay in hoa đậm 11, giãn chữ nhẹ, màu `--text-2` sáng (Phuoc chấp nhận 2026-12-30 để biết đâu là tiêu đề); ngoài tên khối không dùng chữ in hoa nhỏ. Không biểu tượng ⓘ đứng riêng.
- Bớt chữ mô tả (Phuoc 2026-12-30: "Giảm thiểu các dòng text mô tả chức năng trên giao diện để không bị rườm rà, rối mắt"): nút, khối, ngăn, bảng nổi không kèm câu giải thích cách dùng ("Bấm là…", "Kéo để…", "Giữ ⇧…", "Lưu theo máy…"). Giải thích nằm ở chú giải khi rê (`.help`) và bài Hướng dẫn. Giữ chữ khi đó là trạng thái ("Chưa gắn màn LED"), cảnh báo, lỗi kèm cách sửa, hay hậu quả trước khi xoá, ghi đè. Ô trống chỉ một dòng ngắn nói đang trống, kèm nút làm việc đầu tiên nếu có; không kể cách dùng. Nút thêm chỉ có dấu cộng kèm chú giải, không kèm chữ mô tả.

## Đèn trạng thái và chuyển động

- Đèn 7 px. Thở nhịp 2,6 giây chỉ ở chỗ đang hoạt động: trang đang lên màn, mục đang chiếu, lớp đang có nội dung, đầu ra đang nhận hình, đồng hồ khung hình. Không thở ở khối lớn hay nút thường.
- Hiệu ứng giao diện 120 đến 200 ms, đường cong `cubic-bezier(0.2, 0.8, 0.2, 1)`. Tôn trọng "Giảm chuyển động": tắt thở và dòng chảy, giữ quầng tĩnh.

## Điều khiển

- Nút chính dùng động từ ("Lên màn", "Lưu thay đổi", "Chuyển vào Thùng rác"); không "OK".
- Nút biểu tượng luôn có chú giải kèm phím tắt và nhãn trợ năng.
- Chú giải ngắn gọn: một cụm từ, tối đa khoảng 8 chữ, không giải thích dài (Phuoc 2026-12-19 "Tooltip ngắn gọn thôi"). Giải thích dài để ở chữ phụ trong khung hoặc hướng dẫn.
- Xoá luôn hỏi xác nhận nêu tên đối tượng, có Hoàn tác (⌘Z). Riêng xoá mục khỏi chương trình không hỏi, có Hoàn tác.
- Khối Luồng tín hiệu: lớp là nút bên trái, đầu ra là nút bên phải, dây cam đất có dòng chảy khi lớp đang ra đầu ra; bấm nút lớp là xoá lớp.

## Kiểm bắt buộc cho mọi màn

Chấm theo `docs/tieu-chi-kiem-giao-dien.md`: cửa sổ 1180, 1280, 1512, 1920 px, giao diện tối, dữ liệu Thường, Khó, Trống; không cắt chữ, không tràn, viền liền góc, không xô lệch; tương phản chữ đạt WCAG AA (`node design/tools/contrast.cjs`).
