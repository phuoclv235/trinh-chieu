# Kết quả đo CPU lúc đứng yên (T1.16) và dưới tải Zoom (TR.7)

Đặc tả: `plans/do-ben/T1.16-toi-uu-cpu-luc-dung-yen.md`, `plans/do-ben/TR.7-muot-khi-zoom-dang-hop.md`. Ngưỡng đã duyệt: CPU của tiến trình lúc cảnh tĩnh **không quá 3%** (trung bình 5 phút, cả hai tư thế cửa sổ). Số cũ (T1.12, MacBook Pro M1 Pro): 12,8% cửa sổ ở trước, 16,1% cửa sổ ở sau.

## 1. Rà mã trước khi đo (2026-12-22)

Đặc tả nói đo trước, sửa sau. Công cụ đo (công tắc `TC_DIAG_*`, `scripts/do-cpu-canh-tinh.sh`) đã có từ PR 369 nhưng chưa có lượt đo nào. Rà mã tìm được bốn chỗ tốn chắc chắn, sửa luôn vì không đổi hình hay hành vi; đợt đo trên Mac so bản `main` với bản sửa để biết phần còn lại.

| Chỗ | Trước | Sau |
| --- | --- | --- |
| Dải sóng của dòng đang chiếu ở khung Chương trình (thêm 20/12, PR 391) | Hoạt ảnh lặp của SwiftUI: tiến trình tính lại khung nhìn mỗi khung hình màn điều khiển (60 đến 120 lần mỗi giây) suốt buổi nhóm | Core Animation (`LiveRowWaveView`): bộ ghép hình của macOS dời lớp, tiến trình gần như không tốn. Hình giữ nguyên: cùng 17 điểm màu, 7 giây một vòng, cùng mặt nạ nhạt về phải |
| Ô xem trước (2 vai, 15 khung mỗi giây) | Mỗi nhịp dựng lại cả cảnh (`LayerCompositor.update`) dù cảnh không đổi | Vẫn vẽ và đưa lên màn mỗi nhịp (lớp giữ nhịp, `docs/kien-truc.md` mục 4.1, không đổi) nhưng chỉ dựng lại khi cảnh đổi hoặc đang động, cùng luật với đầu ra LED |
| Hơn 20 đồng hồ, chỉ báo của giao diện (`TimelineView` mỗi 1 giây, 0,5 giây, 0,25 giây) | Mỗi cái bắt đầu từ lúc hiện, lệch nhau: hơn 20 lần thức máy mỗi giây | `AlignedSchedule`: khớp mốc giây chung, cùng đổi trong một lần cập nhật giao diện |
| Hình gửi Zoom qua Cầu nối, camera ảo, ghi hình (`SurfaceLoop`, 30 khung mỗi giây) | Mỗi nhịp dựng lại cảnh và chờ GPU dù cảnh đứng yên | Cảnh đứng yên thì giao lại đúng đệm đã dựng, mỗi giây dựng lại một lần cho chắc; bên nhận vẫn đủ nhịp. Tắt để so: `TC_DIAG_NO_SURFACE_REUSE=1` |

Không làm (giữ đúng đặc tả và kiến trúc):

- **Dừng ô xem trước khi cửa sổ bị che:** đặc tả T1.16 đề xuất, nhưng trái quy tắc lớp giữ nhịp (`docs/kien-truc.md` mục 4.1, đo ở bản thử T0.4 lần chạy 6: thiếu lớp vẽ đều trên màn điều khiển thì LED rớt 7 đến 45 khung mỗi phút). Chỉ xét lại nếu đợt đo cho thấy ô xem trước vẫn là phần lớn.
- **Giảm nhịp giữ ấm của đầu ra (15 lần mỗi giây):** chỉ được làm khi lặp phép đo T0.6; cảnh đứng yên đã không dựng lại cảnh, chỉ vẽ lại vài lớp.

## 2. Đợt đo trên Mac (chưa chạy)

Bản đo: build Release của `main` (trước) và của nhánh PR (sau), cùng thư viện, cùng trang Kinh Thánh, hai đầu ra ngoài.

```
scripts/do-cpu-truoc-sau.sh
```

Một lệnh: dựng bản ngay trước PR 421 và bản `main` mới nhất trong `~/TrinhChieuDo/do-cpu/`, đo mỗi bản ở hai tư thế
cửa sổ (khoảng 25 phút), bạn chỉ chiếu một trang Kinh Thánh và bấm Enter khi được hỏi; bảng gộp ghi ra
`~/TrinhChieuDo/do-cpu/ket-qua-*.md`. Đo riêng từng bản: `scripts/do-cpu-canh-tinh.sh <TrinhChieu.app> --tu-the truoc`.

Dán hai bảng (trước, sau) vào mục 3. Nếu bản sau vẫn quá 3% thì đọc bảng tách phần (cấu hình `khong-xem-truoc`, `khong-giu-am`, `khong-dong-ho`, `khong-dau-ra`) để chọn chỗ sửa kế, kèm một lượt Time Profiler 60 giây.

## 3. Số đo

| Bản | Cấu hình | Tư thế cửa sổ | CPU trung bình (%) | CPU p95 (%) | Đánh thức mỗi giây | Số mẫu |
| --- | --- | --- | --- | --- | --- | --- |
| (chưa đo) | | | | | | |

## 4. Dưới tải Zoom (TR.7)

Công cụ: `scripts/do-zoom-tai.sh <app> --nhan <cấu hình>` (mở Hệ thống với `TC_DIAG_FRAME_CSV`, ghi từng đầu ra mỗi giây: khung không lên, khung trễ, GPU p95, lần gọi vẽ p50/p95; cùng CPU của Hệ thống, `WindowServer`, `zoom.us`). Ma trận rút gọn cho một buổi đo 10 phút mỗi dòng, bài hát có video nền, tự bấm mỗi 5 giây:

| Cấu hình (`--nhan`) | Dựng |
| --- | --- |
| `khong-zoom` | Zoom không chạy |
| `zoom-camera` | Zoom họp có camera, không chia sẻ, Cầu nối tắt |
| `zoom-cau-noi` | Như trên, Cầu nối gửi hình (đường chính hiện nay) |
| `zoom-cau-noi-khong-dung-lai` | Như trên, thêm `--env TC_DIAG_NO_SURFACE_REUSE=1` |
| `zoom-cua-so-phat-1080` | Chia sẻ Cửa sổ phát 1920×1080 (đường dự phòng) |
| `zoom-cua-so-phat-720` | Chia sẻ Cửa sổ phát 1280×720 |

| Cấu hình | Đầu ra | Khung/giây | Rớt/phút (không lên / trễ) | GPU p95 (ms) | Gọi vẽ p95 (ms) | CPU Hệ thống (%) | CPU WindowServer (%) | CPU zoom.us (%) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| (chưa đo) | | | | | | | | |

Kết luận trên Mac mini M4 (máy chiếu buổi nhóm) ở buổi đo hội trường, như đặc tả TR.7 mục 5.
