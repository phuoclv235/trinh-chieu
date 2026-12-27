# TR.9 Công cụ chẩn đoán, nhật ký rõ ràng và độ bền khi thiết bị chập chờn

**Lập kế hoạch:** Fable 5.2 · **Code:** Opus 5.5 (sau khi Phuoc duyệt) · **Ngày:** 2026-12-25 · **Trạng thái:** Phuoc duyệt cả ba phần theo đề xuất (A, A, A) và mẫu `design/diagnostics.html` ngày 2026-12-25, 21:57 giờ VN. Sẵn sàng code.

Lời Phuoc (2026-12-25, 21:48 giờ VN): "Bổ sung công cụ chẩn đoán lỗi và log rõ ràng, cũng như độ bền khi các thiết bị chập chờn".

Kết luận ngắn: phần lõi chẩn đoán đã có nhiều (nhật ký sự cố, chụp stack khi treo, Màn chắn, canh khung đứng). Ba chỗ còn hở là: (1) người trực không có một chỗ nhìn thấy tình trạng thiết bị và sức khoẻ máy; (2) nhiều lỗi vẫn im lặng và nhật ký của lần chạy trước không nằm trong gói chẩn đoán; (3) mỗi loại thiết bị tự nối lại theo cách riêng, chưa có luật chung cho trường hợp rớt rồi có lại nhiều lần liên tiếp. Kế hoạch này bổ sung ba thứ đó, không làm lại phần đã có.

## 1. Hiện trạng (rà mã ngày 25/12, main `7a4fc35`)

| Mảng | Đang có | Còn hở |
| --- | --- | --- |
| Nhật ký hệ thống | `Logger(.module, "Tên")` cho 27 mã module (`docs/ban-do-ma.md` mục 3), đọc bằng `/usr/bin/log` qua Remote Control | Chỉ đọc được bằng dòng lệnh; không nằm trong gói chẩn đoán; không lưu qua lần chạy; dòng nhật ký không có mã sự kiện để tra |
| Nhật ký sự cố | `incidents.jsonl` (`hitch`, `stall`, `renderStall`, `uncleanExit`, `crashReport`, `hangReport`, `deviceLost`), `treo-*.txt`, MetricKit, 20 lệnh gần nhất | `deviceLost` chỉ có ba vai (loa, màn, camera); không có ổ ngoài, mạng, Zoom, MIDI, dây DMX, máy con; không có số lần rớt liên tiếp |
| Gói chẩn đoán | Trợ giúp › Xuất gói chẩn đoán: ZIP của thư mục `Diagnostics` | Không có bản tóm tắt đọc được, không có nhật ký module, không có số đo bộ nhớ và khung hình theo thời gian, không có ảnh chụp cấu hình (đã che), không có bước xem trước |
| Cảnh báo | `WarningCenter` với 23 loại, thanh cảnh báo ở màn điều khiển | Mỗi lần rớt một cảnh báo, chập chờn thì nhấp nháy; không có chỗ xem lại "vừa nãy có gì"; nhiều lỗi không tới được đây (mục 1.1) |
| Sức khoẻ máy | `FrameHealth` (đèn khung), `RenderStallMonitor`, `MainThreadWatchdog`, `ProcessLoadSampler` trong Kiểm tra trước buổi nhóm | Không ai đo bộ nhớ theo thời gian khi đang chạy; không có cảnh báo xu hướng |
| Thiết bị rớt, có lại | Màn: `OutputRouter` gắn lại theo UUID. Loa: `DeviceWatcher` gộp 500 ms + `AudioOutputGuard` theo `uniqueID`. Camera, chụp cửa sổ: `CaptureSupervisor` thử lại 1, 2, 5 giây. MIDI: nối lại khi `setupChanged`. Web nội bộ: nghe lại trong 2 giây. Zoom: Kit gắn lại micro ảo (PR 347). Dây DMX: `DMXCableMonitor`. Máy con: `NodeReconnectPolicy` | Mỗi nơi một luật; chưa nơi nào nhận ra "chập chờn" (rớt và có lại nhiều lần trong thời gian ngắn); chưa có bộ thử rớt nhiều lần; ổ thư viện đang được sửa ở đợt 3 dò lỗi |

### 1.1 Sự cố thật làm căn cứ

| Ngày | Chuyện gì | Công cụ hiện có đã thiếu gì |
| --- | --- | --- |
| 11/12 | App đứng 39,6 giây khi đang chiếu | Lúc đó chưa có stack; nay đã có `HangSampler` |
| 14/12 | Wing rớt USB do cổng bộ chia | App chỉ báo lỗi -66680; phải đọc nhật ký kernel qua Remote Control mới biết là cổng bộ chia |
| 15/12 | Loa Wing vắng làm clip báo "không giải mã được" | Lời báo sai nguyên nhân; người trực không thấy "loa đã chọn đang vắng" ở một chỗ chung |
| 16 và 17/12 | Zoom mất tiếng 7 phút và 66 giây | Không có dòng thời gian cho thấy "SDK ngừng nhận gói từ 09:06" |
| 22 và 23/12 | Tắt LED và Wing thì màn hình đứng, con trỏ không chạy | Phải viết bộ ghi riêng (`ghi-do.sh`) để đo nhịp từng màn; nguyên nhân gốc vẫn chưa rõ |
| 24/12 | App văng ở hàng đợi Metal | Không có số đo tài nguyên theo thời gian quanh lúc văng |
| 25/12 | Mất ổ thư viện không cảnh báo; tệp nhạc hỏng không báo; remote và trang hội chúng tắt im lặng khi ổ chưa gắn; bộ nhớ tăng khoảng 5,3 MB mỗi phút không ai thấy; Kết nối Claude quá trần bị đóng im lặng | Năm lỗi im lặng trong một ngày dò. Đây là lý do chính của phần "không nuốt lỗi" ở mục 3 |

Các lỗi cụ thể của ngày 25/12 do các thread sửa lỗi đợt 1 đến 4 làm. TR.9 chỉ làm công cụ và cơ chế chung, và là nơi các bản sửa đó gắn vào.

## 2. Phần A: công cụ chẩn đoán trong app

### 2.1 Ba phương án

| Phương án | Ưu | Khuyết | Công |
| --- | --- | --- | --- |
| **A. Bảng Tình trạng: một cửa sổ riêng** (`⌥⌘T`, hoặc bấm đèn khung ở thanh công cụ) gồm thiết bị và kết nối, sức khoẻ máy, dòng thời gian của buổi, nút Xuất gói chẩn đoán | Một chỗ nhìn là biết cái gì đang hỏng và từ lúc nào; người trực không cần biết dòng lệnh; dữ liệu nằm ở lõi nên dùng lại cho remote web và Kết nối Claude | Thêm một cửa sổ phải duyệt mẫu và thử tay | 4,5 ngày (lõi 2, Mac 2,5) |
| B. Chỉ làm giàu thanh cảnh báo và gói chẩn đoán, không có cửa sổ mới | Rẻ, không thêm giao diện | Không có cái nhìn toàn cảnh; chập chờn vẫn chỉ là các dòng cảnh báo đến rồi đi; không xem lại được chuyện vừa xảy ra | 2 ngày |
| C. Trang tình trạng trên web nội bộ (xem bằng điện thoại, từ phòng điều khiển khác) | Xem từ xa, không chiếm màn điều khiển | Phụ thuộc mạng, đúng thứ hay hỏng lúc cần chẩn đoán; vẫn phải có dữ liệu lõi của A | 3 ngày sau khi có lõi của A |

**Khuyến nghị: A.** Lý do: bảy sự cố ở mục 1.1 đều cần câu trả lời "cái gì rớt, lúc nào, mấy lần", và chỉ A trả lời tại chỗ. B giữ lại làm phần gọn của A (ô bật ra khi bấm đèn khung, xem mẫu). C để thành đề xuất thêm, làm sau bằng chính dữ liệu của A.

Tham khảo cách làm của ứng dụng cùng loại (theo hiểu biết của mình, chưa tra lại hôm nay): OBS có bảng Stats (khung rớt, CPU, bộ nhớ) và Help › Log Files; QLab có Workspace Status với tab Warnings và Logs; Bitfocus Companion có trang Connections kèm trạng thái từng kết nối và trang Log. Bảng Tình trạng gom ba ý đó vào một cửa sổ.

### 2.2 Nội dung Bảng Tình trạng (phương án A)

1. **Thiết bị và kết nối.** Mỗi vai một dòng: Màn LED, Màn hình nhắc, Thiết bị âm thanh ra, Nguồn tiếng phiên dịch, Camera, Ổ thư viện, Mạng, Zoom (Cầu nối), Điều khiển ngoài (MIDI, OSC, Stream Deck), Dây USB-DMX, Máy con. Vai không dùng thì ẩn. Mỗi dòng có: đèn trạng thái kèm chữ (Ổn, Vắng, Đang nối lại, Chập chờn), **dải nhịp 10 phút** cho thấy các quãng vắng, số lần rớt trong buổi, và một câu "nên làm gì" khi không ổn.
2. **Sức khoẻ máy.** Khung hình từng đầu ra (rớt trong 1 phút), luồng chính (lần nghẽn gần nhất), bộ nhớ kèm xu hướng 30 phút, CPU của app, nhiệt, đĩa trống của ổ thư viện và ổ ghi hình.
3. **Dòng thời gian của buổi.** Mỗi sự kiện một dòng: giờ, mã, câu tiếng Việt thường ngày, việc nên làm. Lọc theo mức (Lỗi, Cảnh báo, Tất cả) và theo module. Nút **Đánh dấu lúc này** (`⌃⌘M`) ghi một mốc vào dòng thời gian để sau buổi tìm lại đúng chỗ ("lúc này thấy hình giật").
4. **Xuất gói chẩn đoán…** mở hộp ở mục 2.3.

Bảng chỉ đọc số đã đo sẵn, tự làm mới mỗi giây khi cửa sổ đang mở, không đo gì khi đóng. Không vẽ lên đầu ra.

### 2.3 Gói chẩn đoán mới

| Tệp trong gói | Nội dung | Mới |
| --- | --- | --- |
| `TOM-TAT.md` | Đọc được ngay: phiên bản, máy, macOS, thời gian buổi, bảng sự cố nghiêm trọng, thiết bị rớt mấy lần, xu hướng bộ nhớ, 10 mã sự kiện nhiều nhất | Có |
| `su-kien/*.jsonl` | Sổ sự kiện (mục 3) của khoảng thời gian đã chọn | Có |
| `suc-khoe.jsonl` | Số đo mỗi 10 giây: bộ nhớ, CPU, khung rớt từng đầu ra, nhiệt, đĩa trống | Có |
| `thiet-bi.json` | Vai nào đang gắn, loại và độ phân giải màn, định dạng âm thanh, cây USB (chỉ hãng và loại, không số máy) | Có |
| `cau-hinh.json` | Cài đặt theo danh sách cho phép | Có |
| `incidents.jsonl`, `treo-*.txt`, MetricKit | Như hiện nay | Không |

**Riêng tư và repo công khai.** Gói làm theo danh sách cho phép, không phải danh sách cấm: chỉ trường được khai tên mới vào gói. Không bao giờ có: khoá API, token, mã và mật khẩu phòng Zoom, ZAK, mã ghép thiết bị, lời bài hát, câu Kinh Thánh, tên bài, tên tệp, lời phiên dịch, tên người dự Zoom, tên Hội Thánh. Đường dẫn thư mục người dùng đổi thành `~`, tên máy và địa chỉ IP đổi thành nhãn (`máy-1`, `mạng-nội-bộ`). Trước khi ghi ZIP, một bộ quét chạy lại trên mọi tệp chữ của gói (mẫu khoá `sk-…`, `AIza…`, chuỗi JWT, số 9 đến 11 chữ số đứng cạnh chữ "zoom", địa chỉ email); thấy thì che và ghi số lần che vào `TOM-TAT.md`. Hộp xuất có bước **xem trước**: liệt kê tệp, dung lượng, số chỗ đã che, và chọn khoảng thời gian (Buổi này, 24 giờ, 7 ngày). Gói vẫn chỉ lưu ra máy; Hệ thống không gửi đi đâu.

## 3. Phần B: nhật ký rõ ràng

### 3.1 Ba phương án

| Phương án | Ưu | Khuyết | Công |
| --- | --- | --- | --- |
| **A. Sổ sự kiện có cấu trúc, lưu tệp theo buổi**, đặt trên `Logger` hiện có | Còn nguyên sau khi app sập hay máy khởi động lại; có mã để tra; cấp dữ liệu cho Bảng Tình trạng, thanh cảnh báo và gói chẩn đoán; không thêm thư viện | Phải gắn dần vào các module (không cần một lần) | 2 ngày lõi, gắn dần |
| B. Lúc xuất gói mới đọc nhật ký hệ thống bằng `OSLogStore` | Rất rẻ, không đổi chỗ ghi | Theo hiểu biết của mình, app không có quyền quản trị chỉ đọc được nhật ký của lần chạy hiện tại, nên mất đúng phần cần nhất sau khi sập (**Cần xác nhận** bằng tài liệu Apple hiện hành khi viết mã); chuỗi động bị macOS che thành `<private>`; không có mã sự kiện | 0,5 ngày |
| C. Thư viện ghi nhật ký ngoài (Pulse, CocoaLumberjack, swift-log) | Có sẵn bộ xoay tệp, màn xem nhật ký (Pulse) | Thêm thư viện ngoài danh sách đã duyệt cho việc Foundation làm được trong vài trăm dòng; Pulse thiên về soi mạng; vẫn phải tự làm mã sự kiện và che dữ liệu | 1,5 ngày + xin duyệt thư viện |

**Khuyến nghị: A**, kèm phần rẻ của B (đính nhật ký hệ thống của lần chạy hiện tại vào gói, nếu đọc được). Không cần mã nguồn mở: đã cân nhắc ba thư viện ở C, không thư viện nào thay được phần chính (mã sự kiện, che dữ liệu, luật chập chờn), và quy tắc dự án hạn chế thư viện ngoài.

### 3.2 Sổ sự kiện

- Một sự kiện gồm: giờ, **mã** dạng `<module>-<số>` (ví dụ `audio-012`), mức (`lỗi`, `cảnh báo`, `tin`), vai thiết bị nếu có, vài con số (thời lượng, số lần, mã lỗi hệ thống). Không có chuỗi tự do: mọi chữ hiển thị tra từ bảng mã, nên sổ không thể vô tình chứa tên bài hay tên tệp.
- Bảng mã nằm ở lõi (`CoreModel/Diagnostics/EventCatalog.swift`): mỗi mã có câu tiếng Việt, câu tiếng Anh, và câu "nên làm gì". `docs/ma-su-kien.md` sinh từ bảng này bằng kịch bản và được CI kiểm, giống cách giữ bản đồ mã. `docs/ban-do-ma.md` thêm cột mã sự kiện cho dòng triệu chứng liên quan.
- Ghi ở nền, gộp 250 ms, tệp theo ngày `Diagnostics/su-kien/2026-12-25.jsonl`, giữ 14 ngày hoặc 20 MB. Ghi nguyên tử từng dòng; sổ hỏng thì bỏ dòng hỏng, không bỏ cả tệp (đọc khoan dung như `incidents.jsonl`).
- Giới hạn tần suất dùng lại `IncidentThrottle`: cùng mã lặp trong 10 giây thì gộp, tăng `count`.
- Mỗi sự kiện vẫn ghi một dòng qua `Logger` của module, nên `/usr/bin/log` thấy cùng mã.

### 3.3 Luật "không nuốt lỗi im lặng"

- Thêm vào `scripts/lint-do-ben.sh`: khối `catch { }` rỗng và `try?` bỏ kết quả trong mã chạy khi trình chiếu phải ghi sự kiện, hoặc mang chú thích `// im-lang: <lý do>`. Số chỗ hiện có lưu thành mốc trong `scripts/lint-do-ben-moc-im-lang.txt`, chỉ được hạ (cùng cách với mốc `Int(Double)` của đợt 2).
- Quy tắc code thêm vào `plans/do-ben/README.md` mục 5: dịch vụ nền tự tắt, tự đóng kết nối hay bỏ qua một tệp thì phải ghi một sự kiện có mã và, nếu người trực cần biết, đưa lên `WarningCenter`. Năm lỗi im lặng ngày 25/12 là ví dụ kèm theo.

### 3.4 Bộ đo sức khoẻ

- Mỗi 10 giây, ở nền: bộ nhớ của tiến trình (`phys_footprint`), CPU, khung rớt từng đầu ra (lấy từ `FrameHealth`), trạng thái nhiệt, đĩa trống. Ghi `suc-khoe.jsonl`, giữ 7 ngày.
- Bộ dò xu hướng (kiểu thuần ở lõi, có test): bộ nhớ tăng đều quá 2 MB mỗi phút suốt 20 phút thì ghi sự kiện `diag-020` và hiện một cảnh báo nhẹ "Bộ nhớ đang tăng đều"; quá 80% bộ nhớ máy thì cảnh báo mạnh hơn. Ngưỡng này sẽ bắt được vụ 5,3 MB mỗi phút ngày 25/12 sau 20 phút. Ngưỡng là đề xuất, chỉnh lại sau lần chạy thử dài TR.5.

## 4. Phần C: độ bền khi thiết bị chập chờn

### 4.1 Ba phương án

| Phương án | Ưu | Khuyết | Công |
| --- | --- | --- | --- |
| **A. Một luật giữ kết nối chung ở lõi, các thiết bị chuyển sang dùng dần**, kèm bộ thử rớt nhiều lần | Một luật, một bộ test, một cách báo; sửa một chỗ lợi mọi thiết bị; chuyển từng thiết bị nên rủi ro nhỏ | Phải đụng 7 đến 8 chỗ nối thiết bị, mỗi chỗ một PR nhỏ có thử tay | 6 ngày (lõi 1,5; gắn 3,5; bộ thử 1) |
| B. Vá riêng từng thiết bị khi gặp lỗi | Nhanh cho lỗi đang thấy | Là cách đang làm: bảy luật khác nhau, không ai xử lý chập chờn, mỗi sự cố mới lại phải chẩn đoán từ đầu | Không tính trước được |
| C. Đưa việc nói chuyện với thiết bị ra tiến trình riêng (XPC) | Trình điều khiển thiết bị treo cũng không kéo app | 10 ngày trở lên, đụng đường hình và tiếng; đã xếp ở giai đoạn 8 | 10+ ngày |

**Khuyến nghị: A.** C chỉ xét lại nếu buổi ghi đo 22 và 23/12 (đang chờ) cho thấy app thật sự bị trình điều khiển chặn.

### 4.2 Luật giữ kết nối (`LinkSupervisor`, kiểu thuần ở `CoreModel/Diagnostics`)

Hàm thuần của thời gian, cùng kiểu với `CaptureSupervisor`: bên gọi báo "thấy thiết bị", "mất thiết bị", "gắn xong", "gắn hỏng"; bộ luật trả về việc cần làm. Không đọc đồng hồ, không đụng thiết bị, chạy test được trên Linux.

| Luật | Nội dung | Vì sao |
| --- | --- | --- |
| Chờ đứng yên | Thiết bị có lại phải có mặt liên tục một quãng (mặc định 1 giây; màn hình 1,5 giây vì macOS xếp lại màn nhiều đợt) rồi mới gắn lại | Bộ chia USB và HDMI khai báo nhiều đợt; gắn giữa chừng là gắn hỏng |
| Nhận ra chập chờn | Rớt từ 3 lần trong 60 giây thì vai chuyển sang "Chập chờn": giữ trạng thái an toàn (đầu ra giữ khung cuối, tiếng im, nguồn vào giữ hình cuối), quãng chờ đứng yên tăng lên 5 giây, rồi 15 giây nếu còn rớt | Dừng việc gắn, gỡ liên tục, thứ dễ làm treo trình điều khiển và làm hình tiếng giật theo |
| Một cảnh báo | Chập chờn chỉ sinh một cảnh báo có số lần ("rớt 4 lần trong 2 phút") và một bản ghi sự cố gộp, thay cho từng cặp rớt và có lại | Thanh cảnh báo không nhấp nháy, sổ không bị ngập |
| Việc mới thay việc cũ | Mỗi vai một hàng đợi nối tiếp ở nền; yêu cầu gắn mới huỷ yêu cầu đang chờ | Rớt 20 lần không xếp 20 lần gắn |
| Có thời hạn | Mỗi lần gắn có hạn (mặc định 5 giây); quá hạn tính là hỏng và giãn theo `1, 2, 5` giây (dùng lại `RetrySchedule`) | Không để một lần gắn treo giữ cả vai |
| Đúng vai cũ | Chỉ gắn lại theo định danh bền; không tự chuyển vai sang thiết bị khác | Quy tắc 0b đã có, nay kiểm bằng test chung |
| Không đụng luồng chính | Mọi việc mở, đóng thiết bị chạy ở hàng đợi của vai; luồng chính chỉ nhận trạng thái | Bài học PR 413 (AVAudioEngine) |
| Về lại bình thường | Đứng yên 2 phút thì thôi "Chập chờn", quãng chờ về mặc định | Không phạt mãi một lần lỏng dây |

Số trong bảng là mặc định đề xuất, chỉnh theo từng loại thiết bị khi viết đặc tả từng PR.

### 4.3 Từng loại thiết bị

| Thiết bị | Đang có | Việc của TR.9 | Ai làm phần sửa riêng |
| --- | --- | --- | --- |
| Màn LED, màn hình nhắc | Gắn lại theo UUID màn; `CursorRescue`; dời màn nhắc thay vì dựng lại (PR 479) | Chuyển sang luật chung; đo nhịp từng màn vào `suc-khoe.jsonl` (thay `ghi-do.sh`); thử tắt bật 10 lần | Nguyên nhân gốc vụ 22 và 23/12 vẫn thuộc thread đang theo |
| Thiết bị âm thanh ra (Wing) | `DeviceWatcher` gộp 500 ms, `AudioOutputGuard`, vòng đời engine ở `engineQueue` | Chuyển sang luật chung; sự kiện có mã lỗi Core Audio; nhận ra cổng bộ chia chập chờn | TR.9 |
| Tiếng vào (phiên dịch, tiếng gửi Zoom) | **Cần rà** khi viết đặc tả PR: mình chưa đọc phần này | Cùng luật với tiếng ra | TR.9 |
| Camera | `CameraCaptureSupervisor` 1, 2, 5 giây, `CameraMatcher` | Thêm chờ đứng yên và nhận ra chập chờn vào `CaptureSupervisor` | TR.9 |
| Ổ thư viện, ổ ghi hình, NAS | Đợt 2 đã sửa "thư mục mất không phải đã xoá"; đợt 3 đang làm theo dõi lại và cảnh báo mất ổ | Chỉ cấp luật chung, mã sự kiện và dòng ở Bảng Tình trạng; **không đụng `LibraryStore+Watching`** | Thread đợt 3 dò lỗi |
| Mạng (remote web, trang hội chúng, phụ đề, phiên dịch, Kết nối Claude) | `NWPathMonitor` ở ba nơi; web nghe lại trong 2 giây | Một bộ nghe mạng dùng chung báo vào sổ; mỗi dịch vụ ghi sự kiện khi tự tắt, tự nối lại | E1 và trần Kết nối Claude thuộc thread đợt 3, 4 |
| Zoom (Cầu nối) | App tự chạy lại Cầu nối; Kit gắn lại micro ảo (PR 347), `ZoomAudioSendWatch` | Trạng thái Cầu nối, số lần chạy lại, gói tiếng đứng yên hiện ở Bảng Tình trạng; không đổi Kit | TR.9 (phần app) |
| MIDI, OSC, Stream Deck | MIDI nối lại khi `setupChanged`; `GrandMA2Link` có giãn | Sự kiện có mã; chờ đứng yên cho MIDI (bàn USB khai báo hai đợt) | TR.9 |
| Dây USB-DMX | `DMXCableMonitor`, `LightingSession` | Chỉ nối trạng thái vào sổ và Bảng Tình trạng | TR.9 |
| Máy con, máy dự phòng | `NodeReconnectPolicy`, nhịp tim | Chỉ nối trạng thái vào sổ và Bảng Tình trạng | TR.9 |

### 4.4 Bộ thử rớt nhiều lần

- **Lõi (Linux, CI):** 10.000 chuỗi ngẫu nhiên có hạt giống cho `LinkSupervisor` (rớt, có lại, gắn hỏng, gắn chậm, xen kẽ), kiểm các bất biến: không bao giờ có hai lần gắn cùng lúc cho một vai; không gắn vào thiết bị khác định danh; số cảnh báo không vượt số quãng chập chờn; sau khi đứng yên đủ lâu luôn về "Ổn".
- **Mac (bản dựng thử):** menu ẩn "Thử: giả rớt thiết bị" (chỉ khi có `TRINHCHIEU_DIAGNOSTICS_TEST=1`, như hai lệnh chặn luồng chính đang có) phát chuỗi rớt và có lại giả cho từng vai, để kiểm giao diện và cảnh báo mà không cần rút dây.
- **Thử tay trên máy chiếu:** mỗi PR gắn thiết bị có danh sách rút và cắm thật 10 lần trong 1 phút cho đúng thiết bị đó, xem Bảng Tình trạng và gửi gói chẩn đoán.

## 5. Chia PR (Opus 5.5)

| PR | Việc | Chạy | Công | Cần trước |
| --- | --- | --- | --- | --- |
| 1 | Sổ sự kiện, bảng mã, `docs/ma-su-kien.md` và kịch bản kiểm, bộ che dữ liệu của gói, bộ dò xu hướng bộ nhớ, lint "không nuốt lỗi" kèm mốc | Linux | 2 ngày | Phuoc duyệt kế hoạch |
| 2 | `LinkSupervisor` và bộ thử ngẫu nhiên; mở rộng `DeviceRole` (ổ, mạng, Zoom, điều khiển ngoài, dây DMX, máy con) và bản ghi chập chờn | Linux | 1,5 ngày | PR 1 |
| 3 | Bộ đo sức khoẻ, ghi sổ ra tệp, gói chẩn đoán mới và hộp xem trước | Mac | 2 ngày | PR 1, mẫu hộp xuất được duyệt |
| 4 | Bảng Tình trạng, cảnh báo gộp "chập chờn", nút Đánh dấu lúc này | Mac | 2,5 ngày | PR 2, 3, mẫu được duyệt |
| 5 | Chuyển màn hình và thiết bị âm thanh (ra, vào) sang luật chung | Mac | 1,5 ngày | PR 2 |
| 6 | Camera, MIDI, dây DMX, Zoom | Mac | 1,5 ngày | PR 2 |
| 7 | Mạng dùng chung; nối ổ thư viện và máy con vào sổ (sau khi đợt 3 merge) | Mac | 1 ngày | PR 2, đợt 3 dò lỗi |
| 8 | Menu giả rớt thiết bị, bài Hướng dẫn "Đọc Bảng Tình trạng", cập nhật bản đồ mã | Mac | 1 ngày | PR 4 đến 7 |

Tổng khoảng 13 ngày công. PR 1 và 2 chạy ngay trên Linux, song song với việc duyệt mẫu. PR 5 đến 7 đụng các tệp mà thread sửa lỗi đang sửa (`OutputRouter`, `DeviceWatcher`, `LibraryStore+Watching`), nên chạy nối tiếp sau các đợt đó và hỏi coordinator trước khi mở từng PR. Không PR nào đổi định dạng tệp tài liệu, `ShowCommand`, `ShowState` hay `RenderScene`. Không thêm thư viện ngoài.

Mỗi PR theo `plans/do-ben/README.md` mục 5 và có: test với sổ hỏng, tệp cụt, đĩa đầy; số đo bộ nhớ và CPU của chính bộ đo (ngân sách: dưới 0,3% CPU, dưới 5 MB); danh sách thử tay có bước rút thiết bị.

## 6. Đề xuất thêm (không nằm trong 13 ngày, chờ Phuoc chọn)

| Đề xuất | Lợi | Công |
| --- | --- | --- |
| Tình trạng trên remote web (phương án C mục 2.1) | Xem từ điện thoại khi đứng ở sân khấu | 1,5 ngày |
| Công cụ đọc chẩn đoán cho Kết nối Claude | Claude đọc Bảng Tình trạng và sổ sự kiện qua ổ cắm sẵn có, khỏi cần Remote Control cho việc chẩn đoán | 1 ngày |
| Tờ tổng kết sau buổi | Thoát app sau buổi nhóm thì có một trang: mấy lần rớt, khung rớt, bộ nhớ đỉnh, việc nên sửa trước buổi sau | 1 ngày |
| Kiểm tra trước buổi nhóm đọc sổ 7 ngày | "Wing đã rớt 6 lần trong tuần" hiện ngay lúc kiểm tra | 0,5 ngày |

## 7. Cần xác nhận

- Phím tắt `⌥⌘T` cho Bảng Tình trạng và `⌃⌘M` cho Đánh dấu lúc này: cần soát trùng với `KeyBindingDefaults` khi viết mã.
- `OSLogStore` có đọc được nhật ký của lần chạy trước hay không: tra tài liệu Apple hiện hành ở PR 3. **Đã chốt ở PR 8:** app không có quyền quản trị chỉ mở được phạm vi `.currentProcessIdentifier` (nhật ký của tiến trình đang chạy); gói lấy phần đó (`nhat-ky-he-thong.txt`, chỉ dòng `app.trinhchieu`, trần 5.000 dòng, 3 giây đọc). Lần chạy trước dựa vào sổ sự kiện và nhật ký sự cố như đã định ở mục 3.1.
- Phần tiếng vào (phiên dịch, gửi Zoom) hiện nối lại thế nào: rà ở đặc tả PR 5.
- Tên gọi "Bảng Tình trạng", "Sổ sự kiện", "Chập chờn": nếu duyệt thì thêm vào `docs/thuat-ngu.md` ở PR 1 (tên trong code: `HealthBoard`, `EventJournal`, `flapping`).
