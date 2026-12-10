# Kết quả bản thử Zoom Meeting SDK (TZ.5)

**Ngày thử:** 2026-12-09, trên MacBook của Phuoc, phòng Zoom thật do Phuoc làm chủ. Đặc tả: `plans/giai-doan-1b/TZ.5-tach-luong-zoom-meeting-sdk.md` mục 4.3 và 7, `plans/giai-doan-1b/TZ.10-san-khau-zoom.md` mục 5.

## 1. Bối cảnh thử

| Mục | Giá trị |
| --- | --- |
| Máy | MacBook Pro M1 Pro 32 GB, macOS 27.2.1, Xcode 27.2 |
| SDK | Zoom Meeting SDK macOS **7.2.6 (90625)**, tải từ Marketplace 2026-12-09 |
| Tài khoản Zoom | Gói **Zoom Workplace Pro** của Phuoc; app General (User-managed) chưa Submit; "Record to computer files" bật, "Auto approve" chưa bật |
| Phòng thử | Chủ phòng: ứng dụng Zoom trên chính MacBook. Người dự: điện thoại của Phuoc (camera bật), tới 25 người dự ảo do công cụ tạo, một hoặc hai người dự phụ "Oneway Studio" nhận luồng |
| Công cụ | `Tools/zoom-probe` (Objective-C, ngoài ứng dụng): `build.sh` dựng `ZoomProbe.app`; `nhieu-nguoi-gui.sh` mở N người dự ảo gửi hình giả có mã thời gian; lệnh lúc chạy qua `~/TrinhChieuDo/zoom-probe/lenh.txt` |
| Số đo thô | `~/TrinhChieuDo/zoom-probe/*.csv` và `logs/` trên MacBook |

## 2. Kích thước, đóng gói, vòng đời

| Mục | Kết quả |
| --- | --- |
| Tệp zip tải về | 299 MB |
| `ZoomSDK/` giải nén | 87 mục (framework, bundle, dylib, 3 app con), 649 MB |
| `ZoomProbe.app` sau khi chép SDK | 633 MB. Bản cài Hệ thống sẽ to thêm chừng này nếu mang SDK theo; nên tải SDK riêng khi người dùng bật tính năng (TZ.7 quyết) |
| Cảnh báo khi nạp | `Class NSTaskLauncher is implemented in both nydus.framework and aomagent.bundle` (lỗi đóng gói của Zoom, không thấy ảnh hưởng) |
| Thoát tiến trình | `exit()` sau khi rời phòng làm SDK crash trong bộ huỷ tĩnh (mã 139). Thoát bằng `_exit` thì sạch. Cầu nối Zoom phải thoát bằng `_exit` |
| Nhiều tiến trình SDK trên một máy | Được. Đã chạy cùng lúc 1 chủ phòng (ứng dụng Zoom), 2 người nhận, 26 người gửi trên một MacBook |
| Keychain | SDK tự tạo mục Keychain riêng. Chạy SDK với `HOME` khác thì macOS hiện hộp "Keychain Not Found" (không được bấm Reset). Mỗi lần đổi chữ ký ứng dụng, macOS hỏi lại quyền đọc khoá: phải ký ổn định bằng Developer ID |
| Đăng ký luồng | `unSubscribe`, `destroyRender` chạy không đồng bộ: đăng ký lại ngay thì `WrongUsage`; thử lại sau 5 giây thì được. Một người đăng ký lúc chưa bật hình thì đôi khi không tự có hình khi bật: phải đăng ký lại khi luồng im quá vài giây |

## 3. Mười hai câu hỏi

| # | Câu hỏi | Kết quả | Số đo, bằng chứng |
| --- | --- | --- | --- |
| 1 | Cần Zoom bật riêng quyền raw data không | **Đạt** | `hasRawDataLicense` trả `NoLicense`, nhưng sau khi chủ phòng cho quyền ghi, `startRawRecording` thành công và nhận được hình, tiếng thô. Gói Workplace Pro, không cần xin Zoom gì thêm |
| 2 | Cỡ hình, số luồng nhận cùng lúc | **Đạt có giới hạn lớn** | Mỗi tiến trình nhận có một "ngân sách" luồng. Vượt thì `subscribe` trả `WrongUsage`. Đo được: **720p khoảng 3 luồng; 360p 5 luồng (26 khung/giây); 180p 17 luồng (15 khung/giây); 90p 24 luồng trở lên (12 khung/giây)**. Tiến trình nhận thứ hai cũng được 5 luồng 360p: ngân sách tính theo tiến trình. CPU tiến trình nhận (đã gồm đổi YUV sang BGRA bằng vImage) 10 đến 15% một nhân, RAM 200 đến 340 MB. Cỡ thật nhận được bị giới hạn bởi cỡ người gửi: điện thoại 360×640, người ảo 640×360 |
| 3 | Lấy tiếng thô mà không phát ra loa | **Đạt, bằng loa ảo** | Tiếng thô từng người và tiếng trộn tới đủ, 48 kHz một kênh, khoảng 768 kbps mỗi luồng. Khi đã nối tiếng, SDK **tự phát tiếng ra loa** (Phuoc rời tiếng trong ứng dụng Zoom mà vẫn nghe giọng người ảo). Ba cách tắt đã thử: (a) `setAudioDeviceVolume:NO Volume:0` **hạ âm lượng cả máy về 0 và tắt tiếng hệ thống**, không dùng được; (b) `stopIncomingAudio:YES` tắt luôn tiếng thô (rms về 0), không dùng được; (c) **chọn loa của SDK là một thiết bị ra ảo** (`selectAudioDevice` với "NDI Audio"): loa MacBook im (Phuoc xác nhận "im"), tiếng thô vẫn tới (rms 0,133), âm lượng máy giữ nguyên 56. Cách (c) là cách dùng được |
| 4 | SDK chạy trong tiến trình phụ không cửa sổ | **Đạt** | `LSUIElement`, `NSApplicationActivationPolicyAccessory`, `needCustomizedUI`: khởi tạo, vào phòng, nhận và gửi hình tiếng không mở cửa sổ nào, không có biểu tượng Dock |
| 5 | Ứng dụng Zoom và SDK trên cùng một Mac có tranh thiết bị không | **Đạt** | Chủ phòng là ứng dụng Zoom trên cùng MacBook, người dự phụ không mở camera, micro: không tranh thiết bị. Tiếng phát hai lần (ứng dụng Zoom và SDK) tránh được bằng loa ảo cho SDK (câu 3) |
| 6 | Ký và notarize dưới hardened runtime | **Ký đạt**, notarize chưa thử | Ký lại cả 87 mục bằng Developer ID, hardened runtime, dấu thời gian: `codesign --verify --deep --strict` đạt và bản ký chạy được. Quyền chỉ cần `device.audio-input`, `device.camera`, không cần tắt kiểm thư viện. Notarize làm ở TZ.7 qua CI (khoá notarize nằm trên CI) |
| 7 | Độ trễ | **Đạt** | Người gửi ảo gắn giờ gửi (ms) vào hình, người nhận trên cùng máy đọc lại: **155 đến 190 ms ở 360p, 200 đến 250 ms ở 180p và 90p**. Đã gồm mã hoá, máy chủ Zoom, giải mã. Chụp cửa sổ (TZ.3) phải cộng thêm bước ứng dụng Zoom vẽ rồi chụp lại |
| 8 | Đọc tiêu điểm, thứ tự lưới của chủ phòng | **Đạt** | `onSpotlightVideoUserChange` báo ngay khi Phuoc đặt và bỏ tiêu điểm cho "Ảo 03"; `getSpotlightedUserList` đọc được. Thứ tự lưới (`onHostVideoOrderUpdated`) chưa thử vì chủ phòng chưa dùng "Follow host's video order" |
| 9 | Gửi hình thô | **Đạt, 720p sau khi bật HD** | `setExternalVideoSource` **phải gọi sau khi vào phòng** (gọi trước thì không bao giờ có `onStartSend`). Trước khi bật HD: Zoom chỉ cho 320×180 và 640×480 ở 25 khung/giây, gửi cỡ khác danh sách thì Zoom bỏ khung. **Sau khi Phuoc bật HD video (2026-12-09)**: Zoom cho thêm 1280×720@25 và gợi ý cỡ này; người nhận thấy đúng **1280×720, 27 đến 28 khung/giây, trễ 165 đến 195 ms**; CPU người gửi 12 đến 15% một nhân. Điện thoại cũng lên 720×1280. 1080p chưa có (phải nhờ Zoom mở) |
| 10 | Gửi tiếng thô | **Đạt một phần** | `setExternalAudioSource` sau khi vào phòng, gửi 48 kHz một kênh mỗi 10 ms: giọng nói tới nơi (người nhận đọc được, rms 0,12). Sóng sin đều bị bộ khử ồn của Zoom xoá sạch: tiếng gửi đi đi qua xử lý của Zoom. Muốn gửi nhạc nguyên vẹn phải tìm cách bật "âm thanh gốc" cho người gửi (TZ.13b) |
| 11 | Đồng chủ phòng có nhận luồng mà không hiện báo ghi không | **Không** | Làm đồng chủ phòng thì `canStartRawRecording` thành công ngay, không cần xin. Nhưng Zoom vẫn hiện báo đang ghi cho mọi người (Phuoc xác nhận) |
| 12 | Máy không có ứng dụng Zoom: SDK có phát tiếng ra loa không, tắt được không | **Có phát; tắt được bằng loa ảo** | Như câu 3: SDK phát tiếng người dự ra loa mặc định. Tắt bằng cách chọn loa của SDK là một thiết bị ra không nối loa thật (thiết bị ảo như BlackHole, NDI Audio, hoặc một ngõ ra không dùng). Không được dùng hàm hạ âm lượng của SDK (đụng âm lượng hệ thống). Cầu nối Zoom phải tự chọn thiết bị này lúc vào phòng và kiểm lại khi thiết bị thay đổi |

## 4. Kết luận

**Làm tiếp (đi), có sửa thiết kế.** Meeting SDK tách được hình, tiếng từng người dự và màn chia sẻ trên gói Zoom Workplace Pro của Phuoc, chạy nền không cửa sổ, ký Developer ID được, độ trễ 155 đến 250 ms. Không có điểm chặn. Nhưng các con số giả định trong TZ.5 đến TZ.14 phải sửa như sau.

### 4.1. Những gì phải đổi trong kế hoạch

| Giả định cũ | Số đo | Đổi thành |
| --- | --- | --- |
| Một người dự phụ nhận 4 luồng 720p (TZ.5 đến TZ.9) | Khoảng 3 luồng 720p, 5 luồng 360p mỗi tiến trình; bật HD không đổi ngân sách (đo lại: 720p vẫn 2 đến 3 luồng tính cả chủ phòng không bật hình, 360p vẫn 5) | Khe 1 đến 4 nhận **360p** mặc định; 720p chỉ cho 1 đến 2 khe quan trọng (người nói, tiêu điểm). Kế hoạch đăng ký luồng (TZ.6) phải tính theo ngân sách mỗi tiến trình và tự hạ cỡ khi `subscribe` trả `WrongUsage` |
| Lưới 25 ô nhận 180p, tiêu điểm 720p, trong một người dự (TZ.10) | 180p: 17 luồng mỗi tiến trình; 90p: 24 trở lên | Hai cách: (a) lưới 25 ô ở **90p** trong một tiến trình, tiêu điểm 720p ở tiến trình thứ hai; (b) lưới 180p chia **2 tiến trình** (13 + 12), tiêu điểm ở tiến trình thứ ba. Mỗi tiến trình là một người dự riêng trong phòng và cần quyền ghi riêng. Tổ hợp trộn cỡ (1×720p + N×180p) trong một tiến trình **chưa đo**: TZ.6 đo trước khi chốt |
| Tiếng thô lấy được, không phát ra loa | SDK tự phát ra loa mặc định; hàm hạ âm lượng làm tắt tiếng cả máy | Cầu nối Zoom chọn loa của SDK là **thiết bị ra ảo** (BlackHole hoặc tương đương) hoặc một ngõ ra không nối loa. Cần chọn thiết bị cụ thể cho Mac mini buổi nhóm (xem 4.3) |
| Gửi hình dạng camera 720p hoặc 1080p (TZ.12) | Chưa bật HD: tối đa 640×480. Đã bật HD: 1280×720@25 tới nơi đủ cỡ | Gửi **1280×720 ở 25 khung/giây**; 1080p bỏ khỏi phạm vi trừ khi Zoom mở. Cầu nối đọc danh sách cỡ Zoom cho lúc `onInitialize` và hạ cỡ nếu tài khoản tắt HD |
| Gửi tiếng thô là tiếng gốc (TZ.13) | Tiếng gửi đi qua khử ồn của Zoom, sóng sin bị xoá | Phải tìm cách bật "âm thanh gốc" cho người dự gửi trước khi dùng gửi nhạc; giọng nói thì dùng được ngay |
| Báo đang ghi có thể tránh khi làm đồng chủ phòng | Đồng chủ phòng không cần xin quyền, nhưng vẫn hiện báo ghi | Chấp nhận báo ghi; Hội Thánh nên thông báo trước. Đặt người dự phụ làm đồng chủ phòng (hoặc bật Auto approve) để khỏi bấm cho phép mỗi lần |
| SDK đóng gói trong bản cài | `ZoomProbe.app` 633 MB | Tải SDK riêng khi người dùng bật tính năng (TZ.7) |

### 4.2. Quy tắc kỹ thuật cho Cầu nối Zoom (TZ.7)

1. `setExternalVideoSource` và `setExternalAudioSource` gọi **sau khi vào phòng**.
2. Thoát tiến trình bằng `_exit` sau khi rời phòng; `exit()` làm SDK crash (mã 139).
3. Đăng ký lại luồng phải đợi lần huỷ trước xong (thử lại sau vài giây); đăng ký lại luồng nào im quá 6 giây.
4. Ký ổn định bằng Developer ID; không đổi `HOME` của tiến trình SDK.
5. Không gọi `setAudioDeviceVolume` của SDK; không gọi `stopIncomingAudio`.
6. Lỗi, rớt mạng hay crash của tiến trình SDK chỉ làm mất nguồn Zoom (khung cuối giữ nguyên), theo `plans/do-ben/README.md` mục 5.

### 4.3. Việc còn treo, không chặn TZ.6

- ~~Thử tổ hợp trộn cỡ trong một tiến trình (TZ.6).~~ Đã đo 2026-12-10, xem mục 5.
- Notarize bản có SDK qua CI (TZ.7).
- Loa ảo: **Phuoc chọn BlackHole** và đã cài (2026-12-09). Cầu nối Zoom chọn "BlackHole 2ch" làm loa của SDK; thiếu thiết bị này thì cảnh báo nhẹ ở màn điều khiển, không phát ra loa thật.
- Thứ tự lưới của chủ phòng (`onHostVideoOrderUpdated`) chưa thử.

## 5. Buổi đo ngắn trước TZ.7 (2026-12-10)

Phòng thử thứ hai của Phuoc (921 7281 6505), 24 người dự ảo gửi 640×480, một người dự ảo "Ảo HD" gửi 1280×720 (HD đã bật), một tiến trình nhận. Công cụ thêm lệnh `setres <tên> <cỡ>` (đổi cỡ trên bộ nhận đang có), `defres`, `page`, `reuse` và dòng "Khung đầu" (thời gian từ lúc đăng ký đến khung hình đầu tiên).

### 5.1. Trộn cỡ trong một tiến trình

| Thử | Kết quả |
| --- | --- |
| 25 luồng 90p | Đạt cả 25 (12 khung/giây). Sức chứa 90p ít nhất 25 |
| Từ 25 luồng 90p, nâng tất cả lên 180p bằng `setResolution` | 10 luồng lên 180p, 15 luồng bị `WrongUsage` và **vẫn chạy 90p** (không mất hình) |
| Thêm nâng 1 luồng lên 720p | Đạt: **1 × 720p + 9 × 180p + 15 × 90p = 25 luồng** trong một tiến trình |
| Nâng luồng thứ hai lên 720p | Đạt (2 × 720p + 9 × 180p + 14 × 90p). Luồng thứ ba: `WrongUsage` |
| Hạ hết về 90p rồi xin 3 × 720p và 3 × 360p | 2 × 720p đạt, cái thứ ba bị từ chối; 2 × 360p đạt, cái thứ ba bị từ chối (cùng 21 × 90p) |
| Chỉ giữ 4 luồng, xin cả 4 lên 720p | Vẫn chỉ 2 luồng 720p; 2 luồng còn lại bị từ chối và giữ cỡ cũ |

Kết luận cho `ZoomStreamBudget` (TZ.6):

1. **720p có trần riêng là 2 luồng mỗi tiến trình**, kể cả khi tiến trình gần như trống. Con số "khoảng 3" ở câu 2 là do tính cả chủ phòng không bật hình.
2. 720p **không ăn nhiều ngân sách chung**: thêm 2 luồng 720p vào 9 × 180p + 15 × 90p vẫn vừa. Mô hình cộng tuyến tính với 720p = 1/3 ngân sách là sai. Nên coi 720p là một trần riêng (2), còn 360p, 180p, 90p dùng chung một ngân sách.
3. Ngân sách chung đo được (các tổ hợp đạt): 5 × 360p; 17 × 180p; 25 × 90p trở lên; 10 × 180p + 15 × 90p; 2 × 360p + 21 × 90p. Bị từ chối: 11 × 180p + 14 × 90p; 3 × 360p + 20 × 90p. Gần đúng với chi phí 360p = 1/5, 180p = 1/17, 90p = 1/38 ngân sách (sai lệch nằm trong một luồng).
4. **Đổi cỡ bằng `setResolution` trên bộ nhận đang có**: hạ cỡ luôn được và giải phóng ngân sách ngay; nâng cỡ có thể bị `WrongUsage`, khi đó luồng **giữ cỡ cũ, không mất hình**. Bộ lập kế hoạch nên đổi cỡ bằng `setResolution` thay vì huỷ rồi đăng ký lại, và nâng cỡ theo thứ tự ưu tiên rồi dừng ở lần bị từ chối đầu tiên.
5. CPU tiến trình nhận với 25 luồng (gồm 1 luồng 720p, đã đổi sang BGRA) 14 đến 21% một nhân, RAM khoảng 300 MB.

### 5.2. Lướt trang và đổi người

| Thử | Kết quả |
| --- | --- |
| Người dự mới vào phòng, đăng ký luồng của họ | Khung đầu sau 0,5 đến 0,8 giây |
| Lướt trang 12 ô 180p, huỷ bộ nhận cũ rồi tạo bộ nhận mới | Không có `WrongUsage`; **cả 12 ô có khung đầu sau 0,13 đến 0,15 giây** |
| Lướt trang 12 ô, đổi người trên cùng bộ nhận (`unSubscribe` rồi `subscribe` người khác) | Cả hai lệnh chạy dưới 1 ms; cả 12 ô có khung đầu sau 0,12 đến 0,27 giây |
| Lướt trang 13 ô 180p (cỡ của Lưới 1 khi có ba Cầu nối), huỷ rồi tạo | Cả 13 ô có khung đầu sau 0,13 đến 0,21 giây |

Kết luận: **lướt trang gần như tức thì** (dưới 0,3 giây), không cần hiện ảnh đại diện chờ lâu như dự kiến ở `TZ.10-san-khau-zoom.md` mục 8.3. Hai cách đổi người nhanh như nhau. Nên dùng cách đổi trên cùng bộ nhận vì không tạo, huỷ đối tượng và không vướng `WrongUsage` khi huỷ chưa xong (TZ.5 từng gặp khi huỷ rồi đăng ký lại ngay cùng một người). Hiệu ứng trôi trang 0,5 giây che được thời gian chờ này.

### 5.3. Còn chưa đo

- Thứ tự lưới của chủ phòng (`onHostVideoOrderUpdated`): cần chủ phòng bật "Follow host's video order" và kéo đổi chỗ. Để lại cho buổi thử TZ.7.
