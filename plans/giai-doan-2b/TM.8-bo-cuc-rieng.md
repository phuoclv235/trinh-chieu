# TM.8: máy con có bố cục riêng

Fable 5.2, 2026-12-18. Phuoc: **"Cần hết"** (2026-12-18 09:52 giờ VN) cho cả bố cục riêng lẫn Zoom, camera trên máy con. Làm sau [TM.9](TM.9-chuyen-tiep-nguon-vao.md), khi mẫu bổ sung được duyệt.

## 1. Việc cần giải

Hiện mỗi màn của máy con chỉ chiếu lại một trong ba Đầu ra đích của máy chủ (Đầu ra chính, Cửa sổ phát, Màn hình nhắc), đúng Cảnh đầu ra mà máy chủ đang dùng cho vai đó. Cần: một màn của máy con có **Cảnh đầu ra riêng**, ví dụ màn sảnh chỉ có lời trên nền đen, màn ngang dài ở hành lang, màn phòng trẻ em có lời to và đồng hồ.

## 2. Ba cách

| Cách | Ưu | Khuyết |
| --- | --- | --- |
| **A. Mỗi màn của máy con = một vai gốc + một Cảnh đầu ra đã lưu (chọn)**. Máy chủ dựng thêm cảnh bằng chính `SceneResolver` với bản chép `ShowState` đã thay Cảnh đầu ra của vai gốc | Không đổi `ShowState`, `ShowCommand`, định dạng tệp (không đụng tệp nguy hiểm, không cần migration); dùng lại nguyên trình soạn Cảnh đầu ra và thư viện Cảnh đã có; nội dung luôn đi theo vai gốc nên không thể lệch trang với màn LED | Nội dung (trang đang chiếu, phụ đề bật tắt) vẫn là của vai gốc: chưa có "máy con chiếu bài khác" |
| B. Thêm Đầu ra đích thứ tư, thứ năm vào `OutputTarget`, `ShowState.looks` | Máy con thành đầu ra ngang hàng, có nút Live, phụ đề riêng | Đụng `ShowState`, `ShowCommand`, tệp chương trình, mọi giao diện liệt kê đầu ra; cần migration; rủi ro cao cho app đang dùng thật hằng tuần |
| C. Máy con tự chọn Cảnh đầu ra ở phía nó | Không tốn máy chủ | Máy con phải có thư viện Cảnh, media của Cảnh; người điều khiển phải sang máy con chỉnh |

Cách B để dành khi thật sự cần nội dung khác nhau giữa các màn (ghi ở đề xuất).

## 3. Thiết kế

### 3.1 Mô hình

- `NodeAssignment`: mỗi màn hiện gán `OutputTarget?`. Thêm trường tuỳ chọn `look: UUID?` (mã Cảnh đầu ra đã lưu; `nil` = theo máy chủ như hôm nay). Mã hoá tương thích ngược: vắng thì `nil`; máy con cũ bỏ qua.
- **Kênh cảnh** `NodeChannel { target: OutputTarget, look: UUID? }`. `NodeHub` giữ cảnh mới nhất theo kênh thay vì theo vai; máy con nhận các kênh mà màn của nó được gán. Tiêu đề sự kiện `scene` thêm khoá tuỳ chọn `look`; `GET /node/scene` trả theo kênh.
- Tối đa 4 kênh riêng (ngoài ba vai gốc) trên cả hệ thống, để máy chủ không dựng cảnh quá nhiều lần.

### 3.2 Máy chủ dựng cảnh của kênh riêng

- `NodeLookScenes` (thuần, lõi): vào là `ShowState`, `ShowContentProvider`, danh sách kênh riêng đang được dùng; với mỗi kênh, chép `state`, đặt `looks[target] = look`, gọi `SceneResolver().resolve`, lấy cảnh của `target`. Cảnh đầu ra đã bị xoá khỏi thư viện: rơi về cảnh của vai gốc và báo cảnh báo "Cảnh đầu ra của màn … không còn".
- Gọi mỗi khi cảnh của vai gốc đổi (cùng nhịp với `NodeBridge` đang nghe `AppSceneSink`), ở nền; kết quả trùng cảnh trước thì không gửi. Đo: một lần dựng phải dưới 2 ms với chương trình mẫu (test hiệu năng tách bước, theo `docs/nhat-ky-loi-ci.md` CI-13).
- `revision` của kênh riêng đếm riêng theo kênh.
- Media của Cảnh đầu ra riêng (ảnh nền, logo) tự vào Danh sách cần có vì danh sách lập từ các cảnh đang gửi.

### 3.3 Máy con

- `NodeSceneGate` và `NodeModeController` nhận cảnh theo kênh; màn nào gán kênh nào thì dựng cảnh đó. `RenderEngine` của máy con hiện dựng theo `OutputTarget`: màn có kênh riêng dùng một vai dựng hình riêng (dùng lại cơ chế đầu ra thêm sẵn có của `OutputRouter`, hoặc ánh xạ kênh riêng vào vai còn trống trên máy con đó; người code chọn cách ít sửa lõi dựng hình nhất và ghi lại). Một máy con có tối đa 3 màn nên luôn đủ.
- Phụ đề kính mờ (TM.10), video khớp vị trí (TM.7), Zoom và camera (TM.9) đi theo vai gốc của kênh. Phụ đề kính mờ trên kênh riêng: đặt theo vùng phụ đề của Cảnh riêng (máy chủ gửi `placement` theo kênh); nếu Cảnh riêng không có vùng phụ đề thì không hiện.

### 3.4 Giao diện (cần mẫu, chờ Phuoc duyệt)

`design/nodes.html`, trạng thái mới `settings-look`: ở dòng từng màn của máy con, cạnh ô chọn vai có ô **"Cảnh đầu ra"**: "Theo máy chủ" (mặc định) hoặc một Cảnh đã lưu; nút nhỏ "Sửa Cảnh…" mở trình soạn Cảnh đầu ra sẵn có; ảnh nhỏ xem trước của màn đó vẽ đúng cảnh riêng (quy tắc xem trước = đầu ra). Trạng thái cảnh báo khi Cảnh đã bị xoá. Cửa sổ của máy con hiện tên Cảnh riêng dưới tên vai.

## 4. Độ bền

| Sự cố | Hành vi |
| --- | --- |
| Cảnh đầu ra riêng bị xoá hay hỏng | Rơi về cảnh của vai gốc, cảnh báo nhẹ; không màn nào đen |
| Dựng cảnh riêng chậm | Chạy ở nền, cảnh của vai gốc gửi trước, không chặn luồng chính hay vòng dựng hình của máy chủ |
| Máy con bản cũ | Bỏ qua `look`, chiếu vai gốc như hôm nay |
| Máy chủ bản cũ, máy con bản mới | Không có `look`, như hôm nay |

## 5. Chia PR

| PR | Nơi chạy | Nội dung | Nghiệm thu |
| --- | --- | --- | --- |
| TM.8 PR 1 | Linux | `NodeChannel`, `NodeAssignment.look`, `NodeHub` theo kênh, `NodeLookScenes`, `NodeSceneGate` theo kênh, `node-replay` thêm kịch bản kênh riêng | Test: mã hoá tương thích ngược; máy con chỉ nhận kênh được gán; Cảnh bị xoá rơi về vai gốc; hiệu năng |
| TM.8m | Mẫu | `design/nodes.html` trạng thái `settings-look` và các dòng của TM.9 mục 6 | Phuoc duyệt |
| TM.8 PR 2 | Mac | `NodeBridge` dựng và gửi kênh riêng, giao diện theo mẫu, máy con dựng theo kênh | Thử tay hai máy: màn sảnh chỉ có lời; đổi Cảnh riêng khi đang chiếu; xoá Cảnh riêng |

## 6. Để lại

Nội dung khác nhau giữa các màn (cách B); nút Live riêng cho từng màn máy con; máy con tự chọn Cảnh.
