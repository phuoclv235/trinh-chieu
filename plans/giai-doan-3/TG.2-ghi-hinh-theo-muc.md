# TG.2 Bắt đầu, dừng ghi hình theo mục chương trình

**Trạng thái:** Phuoc chọn hướng A (2026-12-22 23:17 UTC). PR 1 lõi đang làm; mẫu giao diện chờ duyệt. Hai câu ở mục 8 đang theo mặc định.
**Model:** đặc tả Fable 5.2, code Opus 5.5.
**Nguồn:** TG.1 mục 5 ghi "tự bắt đầu ghi theo giờ nhóm (làm được sau bằng Hành động của mục, TD.9)". Coordinator giao 2026-12-22.
**Phụ thuộc:** TG.1 (bộ ghi, đã xong), TD.9 (hành động khi vào mục, đã xong), TD.4 (hành động theo trang, Thao tác nhanh).
**Tệp nguy hiểm:** `Document/SlideAction.swift` (định dạng tệp). Không sửa `ShowCommand.swift`, `ShowState.swift`, `RenderScene.swift`.

## 1. Vấn đề

Buổi nhóm thật thường chỉ cần ghi một đoạn (bài giảng, hoặc từ lúc khai mạc tới chúc phước). Hiện người điều khiển phải nhớ bấm Ghi đúng lúc và nhớ dừng. Quên bấm thì mất bản ghi. Quên dừng thì ghi tiếp hàng giờ, tốn ổ.

Các phần mềm hàng đầu làm cùng việc này:
- ProPresenter: hành động "Capture" gắn vào trang hay cue, có bắt đầu và dừng.
- vMix: "Triggers" theo input.
- OBS: dùng plugin Advanced Scene Switcher.

Hệ thống đã có sẵn khung cho việc này: hành động khi vào mục (TD.9) và theo trang (TD.4).

## 2. Ba phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Hai hành động "Bắt đầu ghi hình" và "Dừng ghi hình" (khuyến nghị)** | Dùng chung khung hành động có sẵn (mục, trang, Thao tác nhanh, Bảng bấm nhanh). Ghi được một đoạn trải qua nhiều mục. Thêm loại hành động mới mà không đổi phiên bản tệp | Có thể quên đặt hành động Dừng: cần các lớp chặn ở mục 4 |
| B. Cờ "Ghi khi đang ở mục này" trên từng mục | Không bao giờ quên dừng: rời mục là dừng | Bài giảng hay đi liền với cầu nguyện, đáp ứng: mỗi lần sang mục lại cắt ra một tệp riêng, hoặc phải bật cờ ở nhiều mục. Thêm trường mới vào cả ba loại mục |
| C. Hẹn giờ (bắt đầu lúc 9:00, dừng lúc 11:30) | Không phụ thuộc người bấm mục | Buổi nhóm hay trễ giờ. Thêm một bộ hẹn giờ riêng chưa có trong app |

Khuyến nghị A, kèm các lớp chặn quên dừng ở mục 4. Lý do: rẻ nhất, giống cách ProPresenter làm, và người điều khiển đã quen đặt hành động cho mục.

## 3. Định dạng tệp và tương thích ngược

Thêm hai trường hợp vào `SlideAction`:

```json
{ "type": "startRecording", "maxMinutes": 150 }
{ "type": "stopRecording" }
```

- `maxMinutes` là trần thời lượng của lần ghi do hành động này mở. Giá trị từ 10 đến 480, mặc định 180. Thiếu hoặc sai thì lấy mặc định.
- Theo `docs/dinh-dang-tep.md` mục 14, đây là **thay đổi cộng thêm**:
  - Không tăng `schemaVersion` và không có bước chuyển đổi.
  - Tệp cũ đọc ra y nguyên.
- Bản Hệ thống cũ đọc tệp mới thì hành động lạ bị `LossyAction` bỏ qua: mục và trang vẫn chiếu bình thường, chỉ không ghi.
  - Nếu bản cũ lưu lại tệp đó thì hai hành động bị mất, giống mọi trường tương lai khác. Mục 14 đã ghi sẵn trường hợp này.
- Dùng được ở cả ba nơi: hành động khi vào mục, hành động theo trang, và bước của Thao tác nhanh.
  - Trần số hành động mỗi chỗ giữ nguyên.
  - Hai hành động không phải điều hướng nên không tạo vòng lặp.
- **"Trả lại khi rời mục" (`restoreOnLeave`) không đụng tới ghi hình.** Rời mục không tự dừng bản ghi mục đó mở, vì dừng ghi là việc không đảo ngược được. Muốn dừng thì đặt hành động Dừng.
- Hành động chỉ chạy khi mục hay trang lên Màn LED thật, và khi công tắc "Chạy hành động" đang bật, như mọi hành động khác. Bấm thẻ để xem trước không ghi.

## 4. Chặn quên dừng và các tình huống khó

| Tình huống | Cách xử lý |
| --- | --- |
| Quên đặt hành động Dừng | Có ba lớp chặn: (1) trần `maxMinutes`, tới trần thì dừng sạch và báo một dòng ở thanh cảnh báo; (2) báo trước 5 phút khi còn 5 phút tới trần, có nút "Ghi thêm 30 phút"; (3) Kiểm trước buổi có phép kiểm mới `recordingStartWithoutStop` (mức Nên sửa): chương trình có Bắt đầu mà không có Dừng ở mục hay trang nào phía sau |
| Đóng chương trình hoặc mở chương trình khác khi đang ghi do hành động | Không tự dừng. Thanh cảnh báo hiện "Vẫn đang ghi hình (tự bắt đầu ở mục …)" kèm nút Dừng. Tự dừng ở đây dễ cắt nhầm buổi đang chạy |
| Người điều khiển đã bấm Ghi tay trước đó | Hành động Bắt đầu không làm gì. Hành động Dừng **không dừng bản ghi bấm tay**, chỉ dừng bản ghi do hành động mở, để tránh cắt ngang việc người điều khiển chủ động làm. Nhật ký ghi một dòng `rec` |
| Quay lại mục có Bắt đầu khi đang ghi | Không làm gì, không mở tệp mới |
| Bắt đầu khi ổ đầy, thiếu thư mục, đang có bản ghi dở | Theo luật sẵn có của TG.1 (`RecordingMachine`, phép kiểm `recordingFolderUnavailable`, `recordingSpaceLow`): không ghi được thì báo nhẹ, buổi chiếu không bị ảnh hưởng |
| Hỏi lại khi dừng | Dừng do hành động hay do chạm trần thì **không hỏi lại**: buổi đang chạy không được bật hộp thoại lên màn điều khiển. Dừng bấm tay vẫn hỏi lại như TG.1 |
| Thoát app khi đang ghi do hành động | Hỏi lại như TG.1 |
| Máy dự phòng nóng (TM.11) nhận điều khiển | Hành động chạy ở máy đang điều khiển. Máy dự phòng không tự ghi trùng |

## 5. Lõi và chỗ nối

- `SlideAction.startRecording(maxMinutes:)`, `.stopRecording`: thêm vào `validated` (kẹp `maxMinutes`), mã hoá, giải mã khoan dung, và nhãn tiếng Việt cho Bảng lệnh và danh sách hành động.
- `RecordingActionGuard` (CoreModel/Recording, thuần, test trên Linux):
  - Theo dõi lần ghi do hành động mở: `startedByAction`, mục mở, trần, mốc báo trước 5 phút, nút "Ghi thêm".
  - Quyết định có dừng hay không khi nhận Dừng.
  - Test 10.000 chuỗi sự kiện ngẫu nhiên giống `RecordingMachine`.
- `ShowController` gọi nơi nhận mới `RecordingActionSink` (đặt qua thuộc tính `recordingSink`; tên `RecordingSink` đã có trong test) (cùng kiểu `DeviceCommandSink`, `LightingSink`). Nơi nhận không đổi `ShowState` và không vào Sổ trạng thái, đúng quyết định của TG.1 là ghi hình nằm ngoài `ShowState`. App nối `RecordingActionSink` vào `RecordingController`.
- Phép kiểm `recordingStartWithoutStop` trong `PreflightChecks` (`RecordingActionCheck`, đọc `PreflightContent.Item.recordingMarks`).
- Ghi thêm: mỗi lần 30 phút, tổng một lần tự ghi tối đa 720 phút (`RecordingActionGuard.maxTotalMinutes`).

## 6. Giao diện (cần mẫu, Phuoc duyệt trước khi code)

- Danh sách "Thêm hành động" (mục, trang, Thao tác nhanh) có thêm hai dòng:
  - "Bắt đầu ghi hình", kèm ô "Tối đa … phút".
  - "Dừng ghi hình".
- Nút Ghi trên thanh công cụ hiện thêm nhãn nhỏ "Tự ghi" khi bản ghi do hành động mở. Bảng chi tiết ghi "Bắt đầu ở mục …, tự dừng lúc …".
- Thanh cảnh báo: báo trước 5 phút (có nút "Ghi thêm 30 phút"), đã chạm trần, vẫn đang ghi sau khi đóng chương trình.
- Mẫu: bổ sung `design/recording.html` (trạng thái `auto`, `auto-cap`) và mẫu hành động của TD.9.

## 7. Thứ tự PR

| PR | Nội dung | Chạy | Cần duyệt |
| --- | --- | --- | --- |
| 1 | Lõi: hai hành động, `RecordingActionGuard`, `RecordingSink`, phép kiểm, `docs/dinh-dang-tep.md` mục 14 | Linux | Hướng A (thẻ này) |
| 2 | Mẫu artifact giao diện mục 6 | Linux | Có |
| 3 | Mac: nối `RecordingController`, giao diện, thanh cảnh báo, bài trợ giúp | Mac | Sau PR 2 |

## 8. Câu chờ Phuoc

- Chọn hướng A, B hay C. Mặc định theo khuyến nghị A.
- Trần mặc định 180 phút có hợp không? Buổi nhóm dài nhất thường bao lâu? (Cần xác nhận)
- Hành động Dừng có nên dừng luôn cả bản ghi bấm tay không? Mặc định là không.
