# TZ.15 Nhận đủ luồng hình Zoom: ai bật camera cũng có hình

Lập 2026-12-11 (Fable 5.2). Trạng thái: **đề xuất, chờ Phuoc duyệt rồi mới code** (Phuoc: "Chưa xử lý liền nhưng tìm hướng xử lý đủ luồng video trước"). Người code: Opus 5.5.

## 1. Hiện tượng

Buổi nhóm 2026-12-11, bản 0.9.3, Sân khấu Zoom kiểu Lưới: phòng 12 người, 7 người bật camera, chỉ 4 ô có hình (Thái An, Mai Phạm, Brim, Hang's iPhone). Leon Nguyen, QAnh, Giàng Văn Chồng bật camera nhưng ô chỉ hiện tên.

## 2. Nguyên nhân

Kết luận từ đọc mã và tài liệu Zoom. **Chưa đối chiếu nhật ký của buổi 11/12** (Phuoc đang trình chiếu, không chạm máy); bước 0 của mục 5 là đối chiếu.

Zoom không chặn 7 luồng. Một Cầu nối nhận được 17 luồng 180p, hoặc 2 luồng 720p cùng 5 luồng 360p (số đo 2026-12-10, `docs/ket-qua-ban-thu-zoom-sdk.md` mục 5.1; bảng chính thức của Zoom: 1080p 1, 720p 2, 360p 4, 180p 17, 90p 34 cho mỗi phiên SDK). Hệ thống tự chia sai ngân sách đó, do bốn lỗi cộng lại:

| # | Lỗi | Chỗ trong mã | Hậu quả |
| --- | --- | --- | --- |
| N1 | Cỡ luồng **làm tròn lên** theo chiều cao ô: ô lưới 12 người cao 254 điểm thì xin 360p. Zoom khuyên làm tròn xuống (ô cao từ 180 đến dưới 360 thì 180p) | `ZoomResolution.fitting(height:)` trong `ZoomStreamBudget.swift` | Lưới từ 6 đến khoảng 20 ô đều xin 360p cho mọi ô, trong khi cả Cầu nối chỉ chứa 5 luồng 360p |
| N2 | Chia ngân sách kiểu **ai đứng trước lấy trước**: 5 ô đầu lấy hết ngân sách ở 360p, ô thứ 6 trở đi thử 180p, 90p đều không còn chỗ nên bị từ chối, thay vì mọi ô cùng hạ một bậc | `ZoomSubscriptionPlanner.plan` | Chỉ người nói (720p) và 5 ô đầu theo thứ tự Sân khấu có luồng |
| N3 | Ô của **người tắt camera vẫn xin luồng** và vẫn chiếm chỗ (bộ lọc `hasVideo` có ở `ZoomSubscriptionPlanner.demands` nhưng Sân khấu đi đường khác) | `StageFrame.streamDemands`, `ZoomMeetingController.pickStreams` | Trong 6 chỗ có luồng, chỗ nào rơi vào người tắt camera là mất trắng. 12 người, 7 bật camera: 4 hình là khớp khi 2 trong 6 người đứng đầu tắt camera |
| N4 | Luồng bị từ chối **không được báo về và không thử lại**: Cầu nối phát tin `stream failed` nhưng ứng dụng không đọc; `recordRejection` chưa nơi nào gọi; `denied`, `degraded` không lên giao diện; nâng cỡ thất bại bị nuốt im | `ZBEngine.applySubscriptions`, `ZBStream.setResolution`, `ZoomBridgeClient` | Người trực không biết thiếu hình vì đâu; trần thật của Zoom thấp hơn số đo thì không tự hạ |

Đã loại: quyền ghi (có quyền thì mới có 4 hình, quyền là chung cho mọi luồng), gói Workplace Pro (không giới hạn riêng số luồng), CPU (25 luồng chỉ tốn 14 đến 21% một nhân).

## 3. Phương án

| | A. Chia đều ngân sách trong Cầu nối Chính | B. Thêm Cầu nối Lưới 1 (người dự thứ hai) | C. Thiếu luồng thì lùi về chụp cửa sổ Zoom |
| --- | --- | --- | --- |
| Cách làm | Sửa N1 đến N4: ai bật camera cũng được ít nhất một luồng, phần dư mới dùng để nâng nét theo ưu tiên | Bật `gridBridgeCount = 1` (TZ.7 đã thiết kế): thêm "Oneway Studio 2" vào phòng, gấp đôi ngân sách | Dùng nguồn chụp cửa sổ TZ.3 cho lưới của ứng dụng Zoom |
| Sức chứa | 17 người bật camera ở 180p, tới 38 ở 90p. 7 người: 2 × 720p + 5 × 360p | 4 × 720p + 10 × 360p, hoặc 34 × 180p | Theo ứng dụng Zoom (25 hoặc 49 ô) |
| Ưu | Sửa đúng gốc; không thêm người vào phòng; phần lớn là Swift thuần, test được trên Linux; 1,5 đến 2 ngày | Nét hơn khi đông; đủ lưới 25 ô ở 180p | Không dính giới hạn SDK |
| Khuyết | Từ 8 người bật camera trở lên, một số ô chỉ 180p (hơi mềm trên LED 4K); trên 17 người thì 90p | Thêm một người dự trong phòng, chủ phòng phải cho quyền ghi thêm một lần; thêm khoảng 300 MB RAM và 15 đến 20% một nhân; chỉ làm và thử được trên Mac, 4 đến 5 ngày; **không sửa N2 đến N4** nên vẫn có thể thiếu hình | Mất từng khung riêng, mất chuyển động và tiêu điểm của Sân khấu; phải mở ứng dụng Zoom trên máy chiếu |
| Khi nào dùng | Luôn luôn | Khi thường có trên 12 người bật camera, hoặc cần lưới 25 ô nét | Chỉ là đường lùi lúc Cầu nối hỏng (đã có) |

**Khuyến nghị: A ngay, B làm sau trên nền A** (B vốn nằm trong TZ.7; khi A xong, B chỉ còn là bật thêm Cầu nối vì bộ chia đã đúng). Không làm C.

## 4. Thiết kế phương án A

### 4.1 Quy tắc chia mới (thay vòng lặp của `ZoomSubscriptionPlanner.plan`)

Vào: `demands` đã gộp (`merge`), theo thứ tự ưu tiên. Ra: `ZoomSubscriptionPlan` như cũ. Ba lượt, tất định:

1. **Lượt sàn.** Tính `floor` = cỡ lớn nhất trong 180p, 90p mà mọi nhu cầu cùng nhận cỡ đó vẫn vừa tổng ngân sách các Cầu nối của `config` (17 người trở xuống trên một Cầu nối: 180p; 18 đến 38: 90p). Xếp từng nhu cầu ở `min(cỡ mong muốn, floor)` theo `bridgeOrder` hiện có (giữ Cầu nối cũ, tránh cặp `cooling`). Không vừa cả ở 90p mới vào `denied`.
2. **Lượt nâng.** Lặp theo bậc 360p rồi 720p (rồi 1080p nếu ngân sách có): duyệt nhu cầu theo thứ tự ưu tiên, nhu cầu nào mong muốn từ bậc đó trở lên và Cầu nối của nó còn chỗ thì nâng lên bậc đó (`fits` với số đếm đã đổi). Nâng theo từng bậc cho mọi người trước khi sang bậc cao hơn, nên không ai lên 720p khi người khác còn chưa có 360p mà ngân sách còn cho phép. Riêng nhu cầu `prominent` (tiêu điểm, người nói, màn chia sẻ) được nâng **trước** lượt của các ô lưới ở mỗi bậc.
3. **Ghi nhận.** `degraded` = nhu cầu có cỡ cuối thấp hơn `supportedResolution(atMost: mong muốn)`.

Màn chia sẻ: giữ nguyên cách tính hiện tại (xin 1080p, không có trong ngân sách thì về 720p); được xếp trước người nói ở lượt nâng 720p để chữ trên màn chia sẻ luôn nét. Hệ quả cần ghi trong chú thích: có màn chia sẻ và một người nói thì hết trần 720p, tiêu điểm thứ hai dừng ở 360p.

Bất biến phải có test (Linux, `ZoomSubscriptionPlannerTests`):

- Số nhu cầu không quá sức chứa 90p thì `denied` rỗng, với mọi tổ hợp cỡ mong muốn (test sinh ngẫu nhiên có hạt cố định; không đặt `#expect` trong vòng lặp lớn, gom kết quả rồi kiểm một lần).
- 11 ô mong muốn 360p cùng một người nói 720p, một Cầu nối: không ai bị từ chối; người nói 720p; số ô 360p đúng bằng mức ngân sách còn cho.
- 7 người: 2 × 720p + 5 × 360p khi hai người đầu là `prominent`; 1 × 720p + 5 × 360p + 1 × 180p khi chỉ có người nói.
- Thứ tự ưu tiên đổi thì chỉ đổi ai được nâng, không đổi ai có hình.
- Kế hoạch của bộ nhu cầu không đổi thì ổn định qua các lần gọi liên tiếp với `previous` (không nhấp nháy cỡ).
- Sau `recordRejection` kế hoạch mới vẫn không từ chối ai khi còn vừa ở 90p.

### 4.2 Bỏ nhu cầu của người tắt camera

`ZoomMeetingController.pickStreams`: lọc `demands` của Sân khấu, bỏ `.participant(id)` khi `roster[id]?.hasVideo != true` (giữ `.share`). Tách thành hàm thuần `ZoomSubscriptionPlanner.droppingVideoOff(_:roster:)` ở CoreModel để test trên Linux. Người vừa bật camera: nhịp 250 ms kế tiếp tự xin luồng (khung đầu sau 0,5 đến 0,8 giây theo số đo).

### 4.3 Cỡ theo chiều cao ô

`ZoomResolution.fitting(height:)` giữ làm tròn lên (đó là cỡ **mong muốn**, lượt nâng sẽ cho nếu còn chỗ). Không đổi hàm; quy tắc chia mới làm việc hạ bậc công bằng. Thêm một dòng chú thích nêu rõ điều này để khỏi ai "sửa" lại.

### 4.4 Cầu nối báo kết quả thật (Mac: `ZBEngine.m`, `ZBStream.m`, `ZoomBridgeWire`, `ZoomBridgeClient`)

- `applySubscriptions` áp theo thứ tự của `ZoomSubscriptionChanges`: huỷ bộ nhận thừa, hạ cỡ, tạo mới, nâng cỡ sau cùng theo thứ tự `_wanted` (ứng dụng gửi `_wanted` theo thứ tự ưu tiên của kế hoạch, không sắp theo mã như hiện nay ở `sendSubscriptions`).
- Sau mỗi lần áp, phát một tin `streams`: mỗi luồng `{key, res (cỡ đang chạy thật), state: ok | failed}`. `ZBStream.setResolution` trả kết quả để biết nâng cỡ bị từ chối.
- `ZoomBridgeClient`: thêm `actual: [ZoomStreamTarget: ZoomResolution]` và `failed: Set<ZoomStreamTarget>`; tin hỏng hay thiếu trường thì bỏ qua (giải mã khoan dung như các tin khác).
- `ZoomMeetingController`: luồng `failed` hoặc chạy thấp hơn kế hoạch thì gọi `budgets.recordRejection(on: .main, applying: plan, resolution:)` rồi lập lại kế hoạch ngay (tối đa một lần mỗi nhịp 250 ms; sau 3 lần liên tiếp không đổi thì thôi tới khi danh sách người dự đổi, để không lặp vô hạn).
- Độ bền: mọi lời gọi SDK vẫn trên hàng đợi của Kit, không thêm việc trên luồng chính của ứng dụng; Cầu nối chết thì Hub giữ khung cuối như cũ.

### 4.5 Cho người trực thấy

Không thêm thành phần giao diện mới (không cần mẫu `design/`): dùng dòng trạng thái sẵn có của ô Zoom.

- Còn người bật camera mà không có luồng: "Đang hiện N trên M người bật camera" (màu cảnh báo nhẹ).
- Có luồng bị hạ: chú thích nhỏ "Đang hạ độ nét vì đông người".
- Ghi nhật ký mỗi lần kế hoạch đổi: số luồng mỗi cỡ, ai bị hạ, ai bị từ chối (`Logger` hạng `ZoomMeeting`), để lần sau đối chiếu được ngay.

### 4.6 Lưới 16 ô mỗi trang (Phuoc 2026-12-11: "Vậy cho layout mỗi trang 16 video đc ko")

Được, và là mức hợp nhất với một Cầu nối: 16 ô 180p dùng 16 trên 17 chỗ của ngân sách chung, còn 1 chỗ dự phòng; hai luồng 720p (người nói, tiêu điểm hoặc màn chia sẻ) có trần riêng nên không tranh chỗ với lưới. Lưới 4 × 4 trong vùng xem chính 1920 × 900 cho ô cao khoảng 202 điểm, gần khớp 180p nên hình không bị kéo giãn nhiều.

- Mặc định khi chỉ có Cầu nối Chính: `ZoomMeetingController.receive` dùng `maxGridTiles: 16` (hiện 25), và `StageLayoutParameters.maxGridTiles` của `StageDirector` lấy cùng con số đó (một nguồn sự thật: đọc từ `ZoomReceiveConfig`). Quá 16 người lên Sân khấu thì chia trang; lướt trang bằng `⌥←`, `⌥→` đã có, đổi trang dưới 0,3 giây theo số đo.
- Người tắt camera vẫn giữ ô (hiện tên) nhưng không xin luồng (mục 4.2), nên trang 16 ô không bao giờ vượt ngân sách.
- Người đang nói ở trang khác vẫn được kéo vào ô cuối của trang đang xem (hành vi sẵn có của `StageLayoutSolver`), tính trong 16 ô.
- Lưới 25 ô mỗi trang (Phuoc chọn 2026-12-09) trở lại khi có Cầu nối Lưới 1 (PR 3); con số là tham số nên không phải sửa mã lần nữa.
- Test thêm (Linux): 40 người bật camera thì trang 1 có 16 ô, 3 trang; kế hoạch của mỗi trang không từ chối, không hạ ai dưới 180p; có thêm tiêu điểm 720p và màn chia sẻ vẫn vừa.
- Chưa đo trực tiếp tổ hợp 16 × 180p + 2 × 720p (đã đo 2 × 720p + 9 × 180p + 14 × 90p). Nếu Zoom từ chối, mục 4.4 tự hạ và báo; thêm bước đo này vào danh sách thử tay.

## 5. Chia PR (giao Opus 5.5)

| PR | Nơi làm | Nội dung | Ước lượng |
| --- | --- | --- | --- |
| 0 | Mac, sau buổi nhóm | Đối chiếu nhật ký buổi 11/12: `log show --last 6h --predicate 'subsystem == "app.trinhchieu.ZoomBridgeHost"'`, đếm tin `stream failed` và thứ tự người trên Sân khấu. Nếu **không** khớp mục 2 thì dừng, báo lại | 15 phút |
| 1 | Linux | Mục 4.1, 4.2, 4.3, 4.6 ở `CoreModel/Zoom/` kèm test; `pickStreams` gọi hàm lọc. Không đụng tệp nguy hiểm | 1 ngày |
| 2 | Mac | Mục 4.4, 4.5; test `ZoomBridgeClientTests` với cầu nối giả (tin `streams`, tin hỏng), `ZoomMeetingControllerTests` (bị từ chối thì lập lại, không lặp vô hạn) | 1 ngày |
| 3 (sau, tuỳ Phuoc) | Mac | Phương án B: Cầu nối Lưới 1, theo TZ.7 | 4 đến 5 ngày |

Sau PR 1 riêng nó, buổi như 11/12 đã đủ 7 hình (N1 đến N3 hết); PR 2 lo trường hợp trần thật của Zoom thấp hơn số đo.

Danh sách thử tay cho PR 2 (phòng thử, 8 người dự ảo của `Tools/zoom-probe` hoặc người thật):

1. Vào phòng 8 người, 3 người tắt camera, F5 đưa Sân khấu Lưới lên: cả 5 người bật camera có hình, 3 ô còn lại hiện tên.
2. Một người tắt camera bật lên: ô có hình trong khoảng 1 giây.
3. Bật camera cả 8 người: đủ 8 hình, dòng trạng thái không báo thiếu.
4. Bấm một người lên Tiêu điểm: khung lớn nét (720p) trong khoảng 1 giây, dải nhỏ vẫn đủ hình.
5. Một người chia sẻ màn hình: màn chia sẻ nét, không ô nào mất hình.
6. Thêm người dự ảo tới 20 người bật camera: đủ 20 hình (mềm hơn), dòng "Đang hạ độ nét vì đông người" hiện.
7. Phòng 20 người bật camera, Lưới: trang 1 có 16 ô đủ hình, `⌥→` sang trang 2 có 4 ô, hình hiện trong khoảng nửa giây; bấm một người lên Tiêu điểm vẫn nét.
8. Thu hồi quyền ghi rồi cho lại: hình về đủ, không phải rời phòng.
9. Tắt tiến trình Cầu nối (Giám sát hoạt động): LED giữ khung cuối, Cầu nối tự mở lại, hình về đủ.

## 6. Câu hỏi cho Phuoc

1. Duyệt phương án A kèm lưới 16 ô mỗi trang (làm PR 1, PR 2)?
2. Buổi nhóm thường có bao nhiêu người bật camera cùng lúc? Trên 12 thì nên làm luôn B sau A.
