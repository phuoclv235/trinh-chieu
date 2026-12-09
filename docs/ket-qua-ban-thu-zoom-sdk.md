# Kết quả bản thử Zoom Meeting SDK (TZ.5)

**Trạng thái:** đang thử (bắt đầu 2026-12-09). Đặc tả: `plans/giai-doan-1b/TZ.5-tach-luong-zoom-meeting-sdk.md` mục 4.3 và 7, `plans/giai-doan-1b/TZ.10-san-khau-zoom.md` mục 5.

## 1. Bối cảnh thử

| Mục | Giá trị |
| --- | --- |
| Máy | MacBook Pro M1 Pro 32 GB, macOS 27.2.1, Xcode 27.2 |
| SDK | Zoom Meeting SDK macOS **7.2.6 (90625)**, tải từ Marketplace 2026-12-09 |
| Tài khoản Zoom | Gói **Zoom Workplace Pro** của Phuoc; app General (User-managed) chưa Submit; "Record to computer files" bật, "Auto approve" chưa bật |
| Công cụ | `Tools/zoom-probe` (Objective-C, ngoài ứng dụng): `build.sh` dựng `ZoomProbe.app`, `nhieu-nguoi-gui.sh` mở N người dự ảo |
| Số đo thô | `~/TrinhChieuDo/zoom-probe/*.csv` trên MacBook |

## 2. Kích thước và đóng gói

| Mục | Số đo |
| --- | --- |
| Tệp zip tải về | 299 MB |
| Thư mục `ZoomSDK/` giải nén | 87 mục (framework, bundle, dylib, 3 app con) |
| `ZoomProbe.app` sau khi chép SDK | 633 MB |
| Ghi chú | Nạp SDK in cảnh báo `Class NSTaskLauncher is implemented in both nydus.framework and aomagent.bundle` (lỗi đóng gói của Zoom, không ảnh hưởng tới giờ) |
| Thoát tiến trình | `exit()` sau khi rời phòng làm SDK crash trong bộ huỷ tĩnh (mã 139), cả bản ký tạm lẫn bản Developer ID. Thoát bằng `_exit` thì sạch. Cầu nối Zoom (TZ.7) phải thoát bằng `_exit` sau khi rời phòng |

## 3. Mười hai câu hỏi

| # | Câu hỏi | Kết quả | Số đo, bằng chứng |
| --- | --- | --- | --- |
| 1 | Cần Zoom bật riêng quyền raw data không | Đang thử | |
| 2 | Cỡ hình tối đa, số luồng nhận cùng lúc (9, 16, 25) | Đang thử | |
| 3 | Lấy tiếng thô mà không phát ra loa | Đang thử | |
| 4 | SDK chạy trong tiến trình phụ không cửa sổ | Một phần đạt | Chạy với `LSUIElement`, `NSApplicationActivationPolicyAccessory`, giao diện tuỳ biến (`needCustomizedUI`): khởi tạo, xác thực JWT, vào phòng không mở cửa sổ nào. Chờ thử nhận khung |
| 5 | Ứng dụng Zoom và SDK trên cùng một Mac có tranh thiết bị không | Đang thử | |
| 6 | Ký và notarize dưới hardened runtime | Một phần đạt | Ký lại cả 87 mục bằng Developer ID, hardened runtime, dấu thời gian: `codesign --verify --deep --strict` đạt, bản ký Developer ID chạy được (khởi tạo, xác thực, vào phòng); quyền chỉ cần `device.audio-input`, `device.camera`. Chưa notarize (cần khoá notarize, làm qua CI) |
| 7 | Độ trễ so với chụp cửa sổ | Đang thử | Người dự ảo gắn mã thời gian vào hình; người nhận trên cùng máy đọc lại |
| 8 | Đọc tiêu điểm, thứ tự lưới của chủ phòng | Đang thử | SDK có `onSpotlightVideoUserChange`, `getSpotlightedUserList`, `onHostVideoOrderUpdated` |
| 9 | Gửi hình thô (camera ảo, cỡ tối đa) | Đang thử | |
| 10 | Gửi tiếng thô (tần số mẫu, khử vọng, trễ) | Đang thử | |
| 11 | Đồng chủ phòng có đủ quyền nhận luồng mà không hiện báo ghi không | Đang thử | |
| 12 | Máy không chạy ứng dụng Zoom: SDK có phát tiếng ra loa không, tắt được không | Đang thử | |

Điều đã chắc: nhiều tiến trình SDK chạy cùng lúc trên một máy được (đã mở 3 bản song song, mỗi bản tự khởi tạo và xác thực).

## 4. Kết luận

Chưa có.
