# TZ.8 + TZ.12 giao sớm: vào phòng Zoom trong app và đưa Sân khấu lên LED theo đợt

Phuoc 2026-12-10: "Lâu quá, đẩy nhanh tiến độ lên" (về ước lượng khoảng 2 tuần cho TZ.8, TZ.11, TZ.12).
Mẫu: `design/zoom-stage.html` (ảnh `design/screenshots/zoom-stage-*.png`). Kế hoạch gốc: `TZ.10-san-khau-zoom.md`.

## 1. Vì sao rút ngắn được

Phần lõi khó đã xong: Cầu nối vào phòng thật và nhận hình (TZ.7, #173), `StageState`, `StageLayoutSolver`,
`StageTransition` là hàm thuần của thời gian, Bố cục sân khấu đã lưu (TZ.10, #161, #162, #164). Hình người nói và màn
chia sẻ đã vào `InputFrameHub` thành Nguồn vào `zoom-speaker`, `zoom-share`. Việc còn lại chủ yếu là **nối dây và
giao diện**, nên chia nhỏ để có thứ dùng được sau từng ngày, thay vì giao một cục sau 2 tuần.

## 2. Phương án đề xuất: ô Zoom làm điều khiển chính, Bảng Sân khấu ở vùng giữa

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Nâng cấp ô Zoom sẵn có ở Tường màn hình (đợt 1), Bảng Sân khấu mở ở vùng giữa bằng `⌥S` (đợt 2). Khuyến nghị** | Không thêm cửa sổ; vị trí và nút "Lên LED F5" Phuoc đã quen; vùng giữa đủ rộng cho 25 người, kéo thả, cột Người dự; khung Sân khấu ở ba nơi (ô Zoom, Bảng, Đầu ra chính) dùng chung một hàm dựng nên xem trước = LED | Khi Bảng mở thì che nội dung mục đang chiếu ở vùng giữa (một phím `⌥S` trả lại) |
| B. Cửa sổ Sân khấu riêng | Kéo sang màn khác được | Máy buổi nhóm có 3 màn đã dùng hết (điều khiển, LED, nhắc); quản lý cửa sổ giữa buổi dễ lạc |
| C. Chỉ dùng ô Zoom, không có Bảng | Nhanh nhất | Ô 380 điểm quá nhỏ cho 25 người, kéo đổi chỗ, ẩn, tên |

Điểm chọn trong mẫu (tự quyết, đổi được khi Phuoc duyệt):

- **Phòng đã lưu**: tên gợi nhớ, số phòng hiện nhóm 3-4-4, mật khẩu cất Keychain (danh sách chỉ ghi "mật khẩu đã cất"). Phòng tạm: **dán cả lời mời Zoom**, Hệ thống tự tách số phòng và mật khẩu; ô "Lưu vào danh sách với tên".
- **Lưới tối đa 16 hoặc 25** chọn trước khi vào, kèm số người dự "Oneway Studio" và đèn từng Cầu nối (theo mục 8.2 kế hoạch gốc).
- **Rời phòng khi Sân khấu đang trên LED** thì hỏi một lần (LED giữ khung cuối 5 giây rồi về lớp dưới). Đây là thao tác duy nhất có hỏi lại.
- **Bấm khung người = tiêu điểm, bấm lại = về lưới** (một chạm, đúng mục 5 kế hoạch gốc), cả trong ô Zoom lẫn Bảng. Chuột phải: Tiêu điểm, Thêm vào tiêu điểm, Cạnh nhau với…, Ẩn (`H`), Đổi tên hiện, Giữ chỗ. Kéo để đổi chỗ. Phím `1` đến `4` đổi bố cục, `←` `→` lướt trang.
- Thao tác áp **ngay** lên LED khi Sân khấu đang trên LED (chuyển động là thứ Phuoc muốn khán giả thấy). Chế độ "sửa trước rồi mới lên" để dành, chưa làm.
- Bố cục đã lưu là hàng chip dưới Bảng, phím `⌥1` đến `⌥9`.

## 3. Các đợt

| Đợt | Phuoc dùng được gì | Việc | Ai, máy | Công |
| --- | --- | --- | --- | --- |
| **1a** | Chọn phòng đã lưu hoặc dán lời mời, Vào, Rời; trạng thái vào phòng, chờ quyền; "Lên LED F5" đưa **Người đang nói** (đổi người tự động) hoặc Màn chia sẻ lên LED | L1 (Linux) + M1 (Mac) | song song | 1 ngày |
| **1b** | "Lên LED F5" đưa **Sân khấu Lưới / Tiêu điểm kèm dải** có chuyển động; bấm người trong ô Zoom để tiêu điểm | M2 (Mac) dùng L2 | Mac | 1,5 đến 2 ngày |
| **2** | Bảng Sân khấu đầy đủ: bốn bố cục, kéo đổi chỗ, ẩn hiện, khoá, đổi tên hiện, trang, Bố cục đã lưu, mất Cầu nối giữ khung cuối | L3 + M3 | song song | 3 ngày |
| 3 | Tiếng (TZ.13a), gửi hình (TZ.14) | như kế hoạch gốc | | |

Từ 2 tuần còn khoảng 5 đến 6 ngày cho tới hết đợt 2, nhờ chạy song song Linux và Mac và vì lõi đã xong.

### L1 Lõi phòng Zoom (Linux, nửa ngày, làm ngay)

- `CoreModel/Zoom/ZoomRoom.swift`: `ZoomRoom` (id, name, meetingNumber chỉ chữ số 9 đến 11 số, `hasPasscode`, `lastJoined`), `ZoomRoomBook` (thêm, sửa, xoá, sắp theo lần vào gần nhất; tên trùng tự thêm số; tối đa 50; giải mã khoan dung). Mật khẩu **không** nằm trong tệp: khoá Keychain `zoom.room.<id>`.
- `ZoomInvite.parse(_ text:)`: đọc số phòng từ đường dẫn `zoom.us/j/<số>` hoặc dòng "Meeting ID", mật khẩu từ dòng "Passcode"/"Mật mã"; định dạng hiển thị 3-4-4. Tham số `pwd=` trong đường dẫn là mã băm, không phải mật khẩu: bỏ qua, chỉ dùng khi không có dòng Passcode và báo "Chưa chắc mật khẩu".
- Lưu ở cài đặt máy (`zoom-rooms.json` trong Application Support), không vào thư viện, có trong Xuất / Nhập cấu hình TC.1 (không kèm mật khẩu). Tệp hỏng giữ `.bak`.
- Test: dán lời mời tiếng Anh, tiếng Việt, chỉ đường dẫn, số có dấu cách, rác; tệp hỏng, thiếu, phiên bản lạ.

### L2 Người điều Sân khấu (Linux, nửa ngày, làm ngay sau L1)

- `CoreModel/Stage/StageDirector.swift`: nhận `ZoomRoster` và người nói từ Cầu nối, giữ `StageState`, nhận lệnh (đổi bố cục, bấm khung, ẩn, kéo, trang, khoá, áp bố cục đã lưu), trả `StageFrame` và `StageTransition` mới tại thời điểm lệnh, cùng **nhu cầu luồng** đưa vào `ZoomSubscriptionPlanner` (đăng ký luồng nét ngay khi bắt đầu phóng, mục 8.3).
- Hàm thuần, đồng hồ giả, test chuỗi lệnh ngẫu nhiên có hạt giống: không chồng lấn, không vào phần khuất, nhu cầu luồng không vượt ngân sách từng Cầu nối.

### M1 Ô Zoom vào phòng thật (Mac, 1 ngày)

- Bỏ đường thử bằng tham số `-zoomBridgeJoin` khỏi luồng chính (giữ cho công cụ thử). `ZoomMeetingController` (@MainActor) giữ 1 đến 3 `ZoomBridgeClient` theo "Lưới tối đa", trạng thái chung `ZoomSessionStatus.combined`.
- Đầu ô Zoom: nút phòng mở lớp nổi Phòng Zoom như mẫu; khung hiện trạng thái (chưa thiết lập, chưa vào, đang vào kèm đèn từng Cầu nối, chờ quyền, đang nhận). Cài đặt Zoom: dán Client ID, Client Secret vào Keychain, sửa danh sách phòng.
- "Lên LED F5": khi đã vào phòng bằng SDK thì đưa `zoom-speaker` (đợt 1a), sau M2 là `zoom-stage`; chưa vào bằng SDK thì giữ đường chụp cửa sổ cũ (TZ.3) làm đường lùi.
- Độ bền: vào phòng có thời hạn; Cầu nối chết thì ô hiện "đang nối lại", LED giữ khung cuối; không chặn luồng chính.

### M2 Bộ dựng Sân khấu tối thiểu (Mac, 1,5 đến 2 ngày; phần lõi của TZ.11)

- `RenderEngine/StageRenderer`: vẽ `StageTransition.sample(at: targetPresentationTimestamp)` thành một texture 1920 × 900 (vùng xem chính), khung bo góc, viền người nói, sáng 82% ô khác, nhãn tên đơn giản, thẻ tên khi tắt camera; nguồn `zoom-stage` đăng ký vào `InputFrameHub`. Không ai dùng thì không dựng.
- Ô Zoom hiện khung `zoom-stage` thu nhỏ, bấm người để tiêu điểm; hàng Lưới, Tiêu điểm, Người nói.
- Hoà từ hình 180p sang 720p khi tiêu điểm: làm ở đợt 2 nếu M2 bị kéo dài.

### L3 + M3 Bảng Sân khấu (đợt 2)

- L3 (Linux): lệnh kéo đổi chỗ, giữ chỗ, đổi tên hiện (`StageState.displayNames`, lưu cùng Bố cục sân khấu theo tên), phím tắt; test.
- M3 (Mac): Bảng ở vùng giữa theo mẫu, cột Người dự, menu chuột phải, khoá, trang, hàng Bố cục đã lưu, thanh báo mất Cầu nối, phím `⌥S`.

## 4. Rủi ro

- Ba người dự "Oneway Studio" cần làm đồng chủ phòng mỗi buổi (máy quản lý phòng). Đợt 1a chỉ cần Cầu nối Chính; Lưới 1, Lưới 2 vào ở đợt 1b khi lưới quá 3 người cần hình.
- M2 là phần Metal mới: nếu trễ, đợt 1a vẫn dùng được (Người đang nói lên LED).
- Mẫu chuyển động trong `zoom-stage.html` chỉ minh hoạ nhịp 0,45 giây bằng CSS; bất biến không chồng lấn do lõi TZ.10 bảo đảm, không do mẫu.
